import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../logic/analytics.dart';
import '../logic/image_signature.dart';
import '../logic/margin.dart';
import '../logic/notifier.dart';
import '../logic/supplier_match.dart';
import 'models.dart';
import 'settings.dart';

const int kSchemaVersion = 4;

/// Cada statement fica em uma única linha: o mesmo texto vai para o banco (onCreate)
/// e para o cabeçalho do data.sql.
const List<String> kSchemaStatements = [
  'CREATE TABLE IF NOT EXISTS suppliers (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, contact TEXT, phone TEXT, email TEXT, notes TEXT, created_at TEXT NOT NULL)',
  'CREATE TABLE IF NOT EXISTS products (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, category TEXT, barcode TEXT UNIQUE, description TEXT, photo_path TEXT, photo_signature TEXT, supplier_id INTEGER REFERENCES suppliers(id), sale_price REAL, created_at TEXT NOT NULL)',
  'CREATE TABLE IF NOT EXISTS supplier_discounts (id INTEGER PRIMARY KEY AUTOINCREMENT, supplier_id INTEGER NOT NULL, kind TEXT NOT NULL, payment_method TEXT, min_quantity REAL, percent REAL NOT NULL, FOREIGN KEY(supplier_id) REFERENCES suppliers(id))',
  'CREATE TABLE IF NOT EXISTS purchases (id INTEGER PRIMARY KEY AUTOINCREMENT, product_id INTEGER NOT NULL, supplier_id INTEGER NOT NULL, unit_price REAL NOT NULL, quantity REAL NOT NULL, purchased_at TEXT NOT NULL, notes TEXT, discount_pct REAL NOT NULL DEFAULT 0, payment_method TEXT, FOREIGN KEY(product_id) REFERENCES products(id), FOREIGN KEY(supplier_id) REFERENCES suppliers(id))',
  'CREATE TABLE IF NOT EXISTS app_settings (setting_key TEXT PRIMARY KEY, setting_value TEXT NOT NULL)',
  'CREATE INDEX IF NOT EXISTS idx_purchases_product_date ON purchases(product_id, purchased_at)',
];

/// Tabelas que entram no data.sql, dos pais para os filhos (ordem de INSERT).
const List<String> kDataTables = [
  'suppliers',
  'products',
  'supplier_discounts',
  'purchases',
  'app_settings',
];

/// Só estas linhas do arquivo são executadas na restauração: INSERT nas tabelas do app,
/// exatamente no formato que o próprio app grava.
final RegExp _restorableLine = RegExp(
  r'^INSERT INTO (suppliers|products|supplier_discounts|purchases|app_settings) \([a-z_, ]+\) VALUES \(.*\);$',
);

/// Banco de dados do app (SQLite) + espelho em data.sql.
///
/// O SQLite é o banco operacional. A cada alteração o app reescreve o data.sql
/// inteiro (schema + todos os registros). Se o banco estiver vazio na abertura
/// e existir um data.sql válido, os dados são restaurados a partir dele.
class AppDb extends ChangeNotifier {
  AppDb._();
  static final AppDb instance = AppDb._();

  Database? _db;
  late final String sqlPath;
  late final String photosDir;

  DateTime? lastBackupAt;
  String? lastBackupError;
  Future<void> _backupQueue = Future<void>.value();

  /// Preferências do usuário (avisos, margem desejada).
  AppSettings settings = const AppSettings();

  Database get db {
    final d = _db;
    if (d == null) throw StateError('AppDb.init() não foi chamado.');
    return d;
  }

  Future<void> init() async {
    final dir = await getApplicationDocumentsDirectory();
    sqlPath = p.join(dir.path, 'data.sql');
    photosDir = p.join(dir.path, 'photos');
    await Directory(photosDir).create(recursive: true);

    _db = await openDatabase(
      p.join(dir.path, 'precocerto.db'),
      version: kSchemaVersion,
      onConfigure: (d) async {
        await d.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (d, version) async {
        for (final statement in kSchemaStatements) {
          await d.execute(statement);
        }
      },
      onUpgrade: (d, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await d.execute('ALTER TABLE products ADD COLUMN photo_signature TEXT');
        }
        if (oldVersion < 3) {
          await d.execute(
              'ALTER TABLE products ADD COLUMN supplier_id INTEGER REFERENCES suppliers(id)');
          await _backfillProductSuppliers(d);
        }
        if (oldVersion < 4) {
          await d.execute('ALTER TABLE products ADD COLUMN sale_price REAL');
          await d.execute(
              'ALTER TABLE purchases ADD COLUMN discount_pct REAL NOT NULL DEFAULT 0');
          await d.execute('ALTER TABLE purchases ADD COLUMN payment_method TEXT');
          await d.execute(kSchemaStatements[2]);
          await d.execute(kSchemaStatements[4]);
        }
      },
    );

    await _restoreIfEmpty();
    await _loadSettings();
    await exportSql();
  }

  // ---------------------------------------------------------------------------
  // data.sql
  // ---------------------------------------------------------------------------

  Future<int> count(String table) async =>
      Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM $table')) ?? 0;

  /// Produtos antigos (anteriores ao fornecedor no cadastro) ficam com o fornecedor da
  /// compra mais recente, para o campo já aparecer preenchido. Só mexe em quem ainda não tem.
  Future<void> _backfillProductSuppliers(DatabaseExecutor ex) => ex.execute('''
UPDATE products SET supplier_id = (
  SELECT h.supplier_id FROM purchases h WHERE h.product_id = products.id
  ORDER BY h.purchased_at DESC, h.id DESC LIMIT 1
) WHERE supplier_id IS NULL''');

  Future<void> _restoreIfEmpty() async {
    final counts = [
      await count('suppliers'),
      await count('products'),
      await count('purchases'),
    ];
    if (counts.any((c) => c > 0)) return;

    final file = File(sqlPath);
    if (!await file.exists()) return;
    try {
      await importBackup(await file.readAsString(), keepSafetyCopy: false);
    } catch (e) {
      // Preserva o arquivo original para não sobrescrevê-lo com um backup vazio.
      lastBackupError = 'Não foi possível restaurar o data.sql: $e';
      try {
        await file.rename('$sqlPath.corrompido');
      } catch (_) {}
    }
  }

  /// Substitui TODOS os dados do app pelo conteúdo de um backup (data.sql).
  ///
  /// Tudo acontece numa única transação: se qualquer linha falhar, nada é alterado.
  /// Antes de trocar, o data.sql atual é copiado para `data.sql.antes-da-importacao`.
  /// Devolve quantos registros foram importados.
  Future<int> importBackup(String text, {bool keepSafetyCopy = true}) async {
    final statements = text
        .split('\n')
        .map((line) => line.trim())
        .where(_restorableLine.hasMatch)
        .toList();
    final looksLikeBackup = text.contains('CREATE TABLE IF NOT EXISTS suppliers') ||
        text.contains('-- schema-version:');
    if (statements.isEmpty && !looksLikeBackup) {
      throw const AppException(
        'Este arquivo não parece ser um backup do Me Lembra Aí (data.sql).',
      );
    }

    if (keepSafetyCopy) {
      try {
        final current = File(sqlPath);
        if (await current.exists()) {
          await current.copy('$sqlPath.antes-da-importacao');
        }
      } catch (_) {
        // A cópia de segurança é um extra: não impede a importação.
      }
    }

    // data.sql de versões antigas não tem o fornecedor do produto: nesse caso ele é reconstruído.
    final versionMatch = RegExp(r'^-- schema-version: (\d+)', multiLine: true).firstMatch(text);
    final fileVersion = int.tryParse(versionMatch?.group(1) ?? '') ?? 1;

    try {
      await db.transaction((txn) async {
        for (final table in kDataTables.reversed) {
          await txn.delete(table);
        }
        for (final statement in statements) {
          await txn.execute(statement);
        }
        if (fileVersion < 3) await _backfillProductSuppliers(txn);
      });
    } on DatabaseException catch (e) {
      throw AppException('O arquivo está inconsistente e nada foi alterado: $e');
    }

    await _loadSettings();
    notifyListeners();
    await exportSql();
    return statements.length;
  }

  String _sqlValue(Object? v) {
    if (v == null) return 'NULL';
    if (v is num) return v.toString();
    final escaped = v.toString().replaceAll("'", "''");
    // Mantém cada statement em uma linha só.
    final oneLine = escaped
        .replaceAll('\r', "' || char(13) || '")
        .replaceAll('\n', "' || char(10) || '");
    return "'$oneLine'";
  }

  /// Reescreve o data.sql. As chamadas são enfileiradas para não se sobreporem.
  Future<void> exportSql() {
    final next = _backupQueue.then((_) => _writeSql());
    _backupQueue = next;
    return next;
  }

  Future<void> _writeSql() async {
    try {
      final data = await db.transaction((txn) async {
        return <String, List<Map<String, Object?>>>{
          for (final t in kDataTables)
            t: await txn.query(t, orderBy: t == 'app_settings' ? 'setting_key' : 'id'),
        };
      });

      final out = StringBuffer()
        ..writeln('-- Me Lembra Aí | data.sql gerado automaticamente. Não edite manualmente.')
        ..writeln('-- Atualizado em ${DateTime.now().toIso8601String()}')
        ..writeln('-- schema-version: $kSchemaVersion');
      for (final statement in kSchemaStatements) {
        out.writeln('$statement;');
      }
      out
        ..writeln('PRAGMA foreign_keys = OFF;')
        ..writeln('BEGIN TRANSACTION;');
      // Filhos antes dos pais ao apagar; pais antes dos filhos ao inserir.
      for (final t in kDataTables.reversed) {
        out.writeln('DELETE FROM $t;');
      }
      for (final t in kDataTables) {
        for (final row in data[t]!) {
          final cols = row.keys.join(', ');
          final vals = row.values.map(_sqlValue).join(', ');
          out.writeln('INSERT INTO $t ($cols) VALUES ($vals);');
        }
      }
      out
        ..writeln('COMMIT;')
        ..writeln('PRAGMA foreign_keys = ON;');

      // Escrita atômica: arquivo temporário + rename.
      final tmp = File('$sqlPath.tmp');
      await tmp.writeAsString(out.toString(), flush: true);
      await tmp.rename(sqlPath);
      lastBackupAt = DateTime.now();
      lastBackupError = null;
    } catch (e) {
      lastBackupError = e.toString();
    }
  }

  Future<T> _write<T>(Future<T> Function() action) async {
    final T result;
    try {
      result = await action();
    } on AppException {
      rethrow;
    } on DatabaseException catch (e) {
      if (e.isUniqueConstraintError()) {
        throw const AppException('Já existe um produto com este código de barras.');
      }
      throw AppException('Erro ao salvar os dados: $e');
    }
    notifyListeners();
    await exportSql();
    return result;
  }

  // ---------------------------------------------------------------------------
  // Preferências
  // ---------------------------------------------------------------------------

  Future<void> _loadSettings() async {
    final rows = await db.query('app_settings');
    settings = AppSettings.fromMap({
      for (final r in rows) r['setting_key'] as String: r['setting_value'] as String,
    });
  }

  Future<void> saveSettings(AppSettings next) => _write(() async {
        final batch = db.batch();
        for (final entry in next.toMap().entries) {
          batch.insert(
            'app_settings',
            {'setting_key': entry.key, 'setting_value': entry.value},
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        await batch.commit(noResult: true);
        settings = next;
      });

  // ---------------------------------------------------------------------------
  // Fotos
  // ---------------------------------------------------------------------------

  File photoFile(String name) => File(p.join(photosDir, name));

  /// Recalcula a assinatura das fotos cadastradas com um formato antigo (o reconhecimento agora
  /// recorta só o produto). Roda em segundo plano na abertura do app; devolve quantas atualizou.
  Future<int> reindexSignatures() async {
    final rows = await db.query(
      'products',
      columns: ['id', 'photo_path', 'photo_signature'],
      where: 'photo_path IS NOT NULL',
    );
    var updated = 0;
    for (final row in rows) {
      final current = decodeSignature(row['photo_signature']);
      if (current != null && current.length == kSignatureLength) continue;
      try {
        final file = photoFile(row['photo_path'] as String);
        if (!await file.exists()) continue;
        final signature = await computeSignature(file.path);
        if (signature.length != kSignatureLength) continue;
        await db.update(
          'products',
          {'photo_signature': encodeSignature(signature)},
          where: 'id = ?',
          whereArgs: [row['id']],
        );
        updated++;
      } catch (_) {
        // Foto ilegível: o produto continua cadastrado, só não aparece na busca por foto.
      }
    }
    if (updated > 0) await exportSql();
    return updated;
  }

  /// Copia a foto escolhida (que fica em cache) para a pasta permanente do app.
  Future<String> savePhotoCopy(String sourcePath) async {
    var ext = p.extension(sourcePath).toLowerCase();
    if (ext.isEmpty) ext = '.jpg';
    final name = 'p_${DateTime.now().microsecondsSinceEpoch}$ext';
    await File(sourcePath).copy(p.join(photosDir, name));
    return name;
  }

  /// Apaga uma foto copiada para a pasta do app que não chegou a ser usada.
  Future<void> discardPhoto(String? name) => _deletePhoto(name);

  Future<void> _deletePhoto(String? name) async {
    if (name == null || name.isEmpty) return;
    try {
      final f = photoFile(name);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  // ---------------------------------------------------------------------------
  // Consultas
  // ---------------------------------------------------------------------------

  /// last_price é o custo REAL da última compra (preço de tabela já com o desconto).
  static const String _productSelect = '''
SELECT p.*,
  sp.name AS supplier_name,
  sp.contact AS supplier_contact,
  (SELECT COUNT(*) FROM purchases h WHERE h.product_id = p.id) AS purchase_count,
  (SELECT h.unit_price * (1 - h.discount_pct / 100.0) FROM purchases h WHERE h.product_id = p.id
     ORDER BY h.purchased_at DESC, h.id DESC LIMIT 1) AS last_price
FROM products p
LEFT JOIN suppliers sp ON sp.id = p.supplier_id''';

  static const String _purchaseSelect = '''
SELECT h.*, p.name AS product_name, s.name AS supplier_name
FROM purchases h
JOIN products p ON p.id = h.product_id
JOIN suppliers s ON s.id = h.supplier_id''';

  String _escapeLike(String s) => s
      .replaceAll(r'\', r'\\')
      .replaceAll('%', r'\%')
      .replaceAll('_', r'\_');

  Future<List<Product>> products({String search = ''}) async {
    final term = search.trim();
    var where = '';
    final args = <Object?>[];
    if (term.isNotEmpty) {
      where = r"WHERE p.name LIKE ? ESCAPE '\' OR p.barcode LIKE ? ESCAPE '\' OR p.category LIKE ? ESCAPE '\' OR sp.name LIKE ? ESCAPE '\'";
      final like = '%${_escapeLike(term)}%';
      args.addAll([like, like, like, like]);
    }
    final rows = await db.rawQuery(
      '$_productSelect $where ORDER BY p.name COLLATE NOCASE',
      args,
    );
    return rows.map(Product.fromMap).toList();
  }

  Future<Product?> productById(int id) async {
    final rows = await db.rawQuery('$_productSelect WHERE p.id = ?', [id]);
    return rows.isEmpty ? null : Product.fromMap(rows.first);
  }

  Future<Product?> productByBarcode(String code) async {
    final rows = await db.rawQuery('$_productSelect WHERE p.barcode = ?', [code.trim()]);
    return rows.isEmpty ? null : Product.fromMap(rows.first);
  }

  /// Regras de desconto de todos os fornecedores, agrupadas pelo id do fornecedor.
  Future<Map<int, List<DiscountRule>>> discountRulesBySupplier() async {
    final rows = await db.query(
      'supplier_discounts',
      orderBy: 'supplier_id, kind, min_quantity, id',
    );
    final map = <int, List<DiscountRule>>{};
    for (final row in rows) {
      final rule = DiscountRule.fromMap(row);
      (map[rule.supplierId] ??= <DiscountRule>[]).add(rule);
    }
    return map;
  }

  Future<List<Supplier>> suppliers() async {
    final rows = await db.rawQuery('''
SELECT s.*,
  (SELECT COUNT(*) FROM purchases h WHERE h.supplier_id = s.id) AS purchase_count,
  (SELECT COUNT(*) FROM products p WHERE p.supplier_id = s.id) AS product_count
FROM suppliers s ORDER BY s.name COLLATE NOCASE''');
    final rules = await discountRulesBySupplier();
    return [
      for (final row in rows)
        Supplier.fromMap(row, discounts: rules[row['id'] as int] ?? const <DiscountRule>[]),
    ];
  }

  /// Histórico do produto, da compra mais recente para a mais antiga.
  Future<List<Purchase>> purchasesForProduct(int productId) async {
    final rows = await db.rawQuery(
      '$_purchaseSelect WHERE h.product_id = ? ORDER BY h.purchased_at DESC, h.id DESC',
      [productId],
    );
    return rows.map(Purchase.fromMap).toList();
  }

  Future<List<Purchase>> allPurchases() async {
    final rows = await db.rawQuery(
      '$_purchaseSelect ORDER BY h.purchased_at DESC, h.id DESC',
    );
    return rows.map(Purchase.fromMap).toList();
  }

  // ---------------------------------------------------------------------------
  // Fornecedores
  // ---------------------------------------------------------------------------

  Map<String, Object?> _supplierMap({
    required String name,
    String? contact,
    String? phone,
    String? email,
    String? notes,
  }) =>
      {
        'name': name.trim(),
        'contact': _nullIfBlank(contact),
        'phone': _nullIfBlank(phone),
        'email': _nullIfBlank(email),
        'notes': _nullIfBlank(notes),
      };

  String? _nullIfBlank(String? v) {
    final s = v?.trim();
    return (s == null || s.isEmpty) ? null : s;
  }

  /// Troca todas as regras de desconto do fornecedor pelas informadas.
  Future<void> _replaceRules(
    DatabaseExecutor ex,
    int supplierId,
    List<DiscountRule> rules,
  ) async {
    await ex.delete('supplier_discounts', where: 'supplier_id = ?', whereArgs: [supplierId]);
    for (final rule in rules) {
      await ex.insert('supplier_discounts', rule.toMap(supplierId));
    }
  }

  Future<int> addSupplier({
    required String name,
    String? contact,
    String? phone,
    String? email,
    String? notes,
    List<DiscountRule> discounts = const [],
  }) =>
      _write(() => db.transaction((txn) async {
            final id = await txn.insert('suppliers', {
              ..._supplierMap(name: name, contact: contact, phone: phone, email: email, notes: notes),
              'created_at': DateTime.now().toIso8601String(),
            });
            await _replaceRules(txn, id, discounts);
            return id;
          }));

  /// [discounts] null = não mexe nas regras; lista (mesmo vazia) = substitui todas.
  Future<void> updateSupplier(
    int id, {
    required String name,
    String? contact,
    String? phone,
    String? email,
    String? notes,
    List<DiscountRule>? discounts,
  }) =>
      _write(() => db.transaction((txn) async {
            await txn.update(
              'suppliers',
              _supplierMap(name: name, contact: contact, phone: phone, email: email, notes: notes),
              where: 'id = ?',
              whereArgs: [id],
            );
            if (discounts != null) await _replaceRules(txn, id, discounts);
          }));

  Future<void> deleteSupplier(int id) => _write(() async {
        final used = Sqflite.firstIntValue(await db
                .rawQuery('SELECT COUNT(*) FROM purchases WHERE supplier_id = ?', [id])) ??
            0;
        if (used > 0) {
          throw const AppException(
              'Este fornecedor possui compras vinculadas e não pode ser excluído.');
        }
        // Os produtos que apontavam para ele ficam sem fornecedor (e não bloqueiam a exclusão).
        await db.transaction((txn) async {
          await txn.update('products', {'supplier_id': null},
              where: 'supplier_id = ?', whereArgs: [id]);
          await txn.delete('supplier_discounts', where: 'supplier_id = ?', whereArgs: [id]);
          await txn.delete('suppliers', where: 'id = ?', whereArgs: [id]);
        });
      });

  /// Fornecedor com o mesmo nome (ignora maiúsculas, acentos e espaços repetidos) ou novo.
  /// Se [contact] vier preenchido e for diferente do atual, atualiza o contato do fornecedor.
  /// Nome em branco = produto sem fornecedor (devolve null).
  Future<int?> _resolveSupplier(DatabaseExecutor ex, String? name, String? contact) async {
    final cleanName = _nullIfBlank(name);
    if (cleanName == null) return null;
    final newContact = _nullIfBlank(contact);
    final key = supplierKey(cleanName);

    final rows = await ex.query('suppliers', columns: ['id', 'name', 'contact']);
    for (final row in rows) {
      if (supplierKey(row['name'] as String) != key) continue;
      if (newContact != null && newContact != row['contact']) {
        await ex.update('suppliers', {'contact': newContact},
            where: 'id = ?', whereArgs: [row['id']]);
      }
      return row['id'] as int;
    }
    return ex.insert('suppliers', {
      ..._supplierMap(name: cleanName, contact: newContact),
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  // ---------------------------------------------------------------------------
  // Produtos
  // ---------------------------------------------------------------------------

  Map<String, Object?> _productMap({
    required String name,
    String? category,
    String? barcode,
    String? description,
    String? photoFile,
    List<double>? photoSignature,
    int? supplierId,
    double? salePrice,
  }) =>
      {
        'name': name.trim(),
        'category': _nullIfBlank(category),
        'barcode': _nullIfBlank(barcode),
        'description': _nullIfBlank(description),
        'photo_path': photoFile,
        'photo_signature':
            (photoSignature == null || photoSignature.isEmpty) ? null : encodeSignature(photoSignature),
        'supplier_id': supplierId,
        'sale_price': (salePrice == null || salePrice <= 0) ? null : salePrice,
      };

  /// Cadastra o produto e, na mesma transação, o fornecedor informado:
  /// reaproveita um fornecedor de mesmo nome ou cria um novo. Contato é opcional.
  Future<int> addProduct({
    required String name,
    String? category,
    String? barcode,
    String? description,
    String? photoFile,
    List<double>? photoSignature,
    String? supplierName,
    String? supplierContact,
    double? salePrice,
  }) =>
      _write(() => db.transaction((txn) async {
            final supplierId = await _resolveSupplier(txn, supplierName, supplierContact);
            return txn.insert('products', {
              ..._productMap(
                name: name,
                category: category,
                barcode: barcode,
                description: description,
                photoFile: photoFile,
                photoSignature: photoSignature,
                supplierId: supplierId,
                salePrice: salePrice,
              ),
              'created_at': DateTime.now().toIso8601String(),
            });
          }));

  /// Atualiza o produto e o vínculo com o fornecedor. Nome do fornecedor em branco
  /// remove o vínculo (o fornecedor em si continua cadastrado). [salePrice] null = sem preço de venda.
  Future<void> updateProduct(
    int id, {
    required String name,
    String? category,
    String? barcode,
    String? description,
    String? photoFile,
    List<double>? photoSignature,
    String? supplierName,
    String? supplierContact,
    double? salePrice,
  }) =>
      _write(() async {
        final old = await db.query('products', columns: ['photo_path'], where: 'id = ?', whereArgs: [id]);
        await db.transaction((txn) async {
          final supplierId = await _resolveSupplier(txn, supplierName, supplierContact);
          await txn.update(
            'products',
            _productMap(
              name: name,
              category: category,
              barcode: barcode,
              description: description,
              photoFile: photoFile,
              photoSignature: photoSignature,
              supplierId: supplierId,
              salePrice: salePrice,
            ),
            where: 'id = ?',
            whereArgs: [id],
          );
        });
        final oldPhoto = old.isEmpty ? null : old.first['photo_path'] as String?;
        if (oldPhoto != null && oldPhoto != photoFile) {
          await _deletePhoto(oldPhoto);
        }
      });

  /// Só o preço de venda (edição rápida na tela do produto). Null remove o preço.
  Future<void> setSalePrice(int productId, double? salePrice) => _write(() => db.update(
        'products',
        {'sale_price': (salePrice == null || salePrice <= 0) ? null : salePrice},
        where: 'id = ?',
        whereArgs: [productId],
      ));

  Future<void> deleteProduct(int id) => _write(() async {
        final used = Sqflite.firstIntValue(await db
                .rawQuery('SELECT COUNT(*) FROM purchases WHERE product_id = ?', [id])) ??
            0;
        if (used > 0) {
          throw const AppException(
              'Este produto possui histórico de compras e não pode ser excluído.');
        }
        final old = await db.query('products', columns: ['photo_path'], where: 'id = ?', whereArgs: [id]);
        await db.delete('products', where: 'id = ?', whereArgs: [id]);
        if (old.isNotEmpty) await _deletePhoto(old.first['photo_path'] as String?);
      });

  // ---------------------------------------------------------------------------
  // Compras
  // ---------------------------------------------------------------------------

  Map<String, Object?> _purchaseMap({
    required int productId,
    required int supplierId,
    required double unitPrice,
    required double quantity,
    required DateTime purchasedAt,
    String? notes,
    double discountPct = 0,
    String? paymentMethod,
  }) =>
      {
        'product_id': productId,
        'supplier_id': supplierId,
        'unit_price': unitPrice,
        'quantity': quantity,
        'purchased_at':
            DateTime(purchasedAt.year, purchasedAt.month, purchasedAt.day).toIso8601String(),
        'notes': _nullIfBlank(notes),
        'discount_pct': discountPct.clamp(0.0, 100.0),
        'payment_method': _nullIfBlank(paymentMethod),
      };

  /// [unitPrice] é o preço de tabela; [discountPct] é o desconto total já calculado (quantidade
  /// + pagamento). O custo real da compra é unitPrice x (1 - discountPct/100).
  Future<int> addPurchase({
    required int productId,
    required int supplierId,
    required double unitPrice,
    required double quantity,
    required DateTime purchasedAt,
    String? notes,
    double discountPct = 0,
    String? paymentMethod,
  }) async {
    final id = await _write(() => db.insert(
          'purchases',
          _purchaseMap(
            productId: productId,
            supplierId: supplierId,
            unitPrice: unitPrice,
            quantity: quantity,
            purchasedAt: purchasedAt,
            notes: notes,
            discountPct: discountPct,
            paymentMethod: paymentMethod,
          ),
        ));
    unawaited(_alertAfterPurchase(productId, id));
    return id;
  }

  /// Lança uma compra de uma vez só, sem passar por cadastros separados: produto (existente
  /// em [productId] ou novo a partir de [productName]), fornecedor (reaproveitado pelo nome ou
  /// novo) e a compra, tudo na mesma transação. Se algo falhar, nada fica gravado.
  ///
  /// Em produto já cadastrado, completa o que faltava (fornecedor, foto e preço de venda) sem
  /// sobrescrever. [photoFile] deve ser um arquivo já copiado para a pasta do app (savePhotoCopy).
  Future<QuickPurchaseResult> addQuickPurchase({
    int? productId,
    String? productName,
    String? category,
    String? barcode,
    String? photoFile,
    List<double>? photoSignature,
    required String supplierName,
    String? supplierContact,
    required double unitPrice,
    required double quantity,
    required DateTime purchasedAt,
    String? notes,
    double discountPct = 0,
    String? paymentMethod,
    double? salePrice,
  }) async {
    final result = await _write(() => db.transaction((txn) async {
          final supplierId = await _resolveSupplier(txn, supplierName, supplierContact);
          if (supplierId == null) throw const AppException('Informe o fornecedor.');

          var pid = productId;
          if (pid == null) {
            final name = _nullIfBlank(productName);
            if (name == null) throw const AppException('Informe o nome do produto.');
            pid = await txn.insert('products', {
              ..._productMap(
                name: name,
                category: category,
                barcode: barcode,
                photoFile: photoFile,
                photoSignature: photoSignature,
                supplierId: supplierId,
                salePrice: salePrice,
              ),
              'created_at': DateTime.now().toIso8601String(),
            });
          } else {
            await txn.rawUpdate(
              'UPDATE products SET supplier_id = ? WHERE id = ? AND supplier_id IS NULL',
              [supplierId, pid],
            );
            if (salePrice != null && salePrice > 0) {
              await txn.update(
                'products',
                {'sale_price': salePrice},
                where: 'id = ?',
                whereArgs: [pid],
              );
            }
            if (photoFile != null) {
              await txn.update(
                'products',
                {
                  'photo_path': photoFile,
                  'photo_signature': (photoSignature == null || photoSignature.isEmpty)
                      ? null
                      : encodeSignature(photoSignature),
                },
                where: 'id = ? AND photo_path IS NULL',
                whereArgs: [pid],
              );
            }
          }

          final purchaseId = await txn.insert(
            'purchases',
            _purchaseMap(
              productId: pid,
              supplierId: supplierId,
              unitPrice: unitPrice,
              quantity: quantity,
              purchasedAt: purchasedAt,
              notes: notes,
              discountPct: discountPct,
              paymentMethod: paymentMethod,
            ),
          );
          return QuickPurchaseResult(productId: pid, purchaseId: purchaseId);
        }));
    unawaited(_alertAfterPurchase(result.productId, result.purchaseId));
    return result;
  }

  Future<void> updatePurchase(
    int id, {
    required int productId,
    required int supplierId,
    required double unitPrice,
    required double quantity,
    required DateTime purchasedAt,
    String? notes,
    double discountPct = 0,
    String? paymentMethod,
  }) =>
      _write(() => db.update(
            'purchases',
            _purchaseMap(
              productId: productId,
              supplierId: supplierId,
              unitPrice: unitPrice,
              quantity: quantity,
              purchasedAt: purchasedAt,
              notes: notes,
              discountPct: discountPct,
              paymentMethod: paymentMethod,
            ),
            where: 'id = ?',
            whereArgs: [id],
          ));

  Future<void> deletePurchase(int id) =>
      _write(() => db.delete('purchases', where: 'id = ?', whereArgs: [id]));

  // ---------------------------------------------------------------------------
  // Avisos no celular
  // ---------------------------------------------------------------------------

  /// Depois de lançar uma compra: se o custo real do produto subiu (ou caiu, se o usuário
  /// quiser) além da variação mínima, manda uma notificação para a barra do celular.
  /// Nunca atrapalha o salvamento: qualquer falha aqui é ignorada.
  Future<void> _alertAfterPurchase(int productId, int purchaseId) async {
    try {
      final s = settings;
      if (!s.notifyOnIncrease && !s.notifyOnDrop) return;

      final history = await purchasesForProduct(productId);
      final change = detectPriceChange(history, purchaseId);
      if (change == null) return;

      final up = change.pct > 0;
      if (up && !s.notifyOnIncrease) return;
      if (!up && !s.notifyOnDrop) return;
      if (change.pct.abs() < s.minChangePct) return;

      final product = await productById(productId);
      if (product == null) return;

      await PriceNotifier.instance.showPriceChange(
        productId: productId,
        productName: product.name,
        supplierName: change.current.supplierName,
        oldCost: change.previous.netUnitPrice,
        newCost: change.current.netUnitPrice,
        pct: change.pct,
        impact: marginImpact(
          salePrice: product.salePrice,
          oldCost: change.previous.netUnitPrice,
          newCost: change.current.netUnitPrice,
        ),
        supplierChanged: change.previous.supplierId != change.current.supplierId,
      );
    } catch (_) {
      // Sem permissão ou sem suporte a notificações: a compra já foi salva, seguimos.
    }
  }
}
