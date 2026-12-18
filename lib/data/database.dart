import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../logic/image_signature.dart';
import '../logic/supplier_match.dart';
import 'models.dart';

const int kSchemaVersion = 3;

/// Cada statement fica em uma única linha: o mesmo texto vai para o banco (onCreate)
/// e para o cabeçalho do data.sql.
const List<String> kSchemaStatements = [
  'CREATE TABLE IF NOT EXISTS suppliers (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, contact TEXT, phone TEXT, email TEXT, notes TEXT, created_at TEXT NOT NULL)',
  'CREATE TABLE IF NOT EXISTS products (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, category TEXT, barcode TEXT UNIQUE, description TEXT, photo_path TEXT, photo_signature TEXT, supplier_id INTEGER REFERENCES suppliers(id), created_at TEXT NOT NULL)',
  'CREATE TABLE IF NOT EXISTS purchases (id INTEGER PRIMARY KEY AUTOINCREMENT, product_id INTEGER NOT NULL, supplier_id INTEGER NOT NULL, unit_price REAL NOT NULL, quantity REAL NOT NULL, purchased_at TEXT NOT NULL, notes TEXT, FOREIGN KEY(product_id) REFERENCES products(id), FOREIGN KEY(supplier_id) REFERENCES suppliers(id))',
  'CREATE INDEX IF NOT EXISTS idx_purchases_product_date ON purchases(product_id, purchased_at)',
];

final RegExp _restorableLine =
    RegExp(r'^(INSERT INTO|DELETE FROM) (suppliers|products|purchases)\b');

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
      },
    );

    await _restoreIfEmpty();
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
      await importSqlText(await file.readAsString());
    } catch (e) {
      // Preserva o arquivo original para não sobrescrevê-lo com um backup vazio.
      lastBackupError = 'Não foi possível restaurar o data.sql: $e';
      try {
        await file.rename('$sqlPath.corrompido');
      } catch (_) {}
    }
  }

  /// Executa somente as linhas INSERT/DELETE das três tabelas do app.
  Future<int> importSqlText(String text) async {
    final statements = text
        .split('\n')
        .map((line) => line.trim())
        .where(_restorableLine.hasMatch)
        .toList();
    if (statements.isEmpty) return 0;
    // data.sql de versões antigas não tem o fornecedor do produto: nesse caso ele é reconstruído.
    final versionMatch = RegExp(r'^-- schema-version: (\d+)', multiLine: true).firstMatch(text);
    final fileVersion = int.tryParse(versionMatch?.group(1) ?? '') ?? 1;
    await db.transaction((txn) async {
      for (final statement in statements) {
        await txn.execute(statement);
      }
      if (fileVersion < 3) await _backfillProductSuppliers(txn);
    });
    notifyListeners();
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
      const tables = ['suppliers', 'products', 'purchases'];
      final data = await db.transaction((txn) async {
        return <String, List<Map<String, Object?>>>{
          for (final t in tables) t: await txn.query(t, orderBy: 'id'),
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
      for (final t in tables.reversed) {
        out.writeln('DELETE FROM $t;');
      }
      for (final t in tables) {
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

  static const String _productSelect = '''
SELECT p.*,
  sp.name AS supplier_name,
  sp.contact AS supplier_contact,
  (SELECT COUNT(*) FROM purchases h WHERE h.product_id = p.id) AS purchase_count,
  (SELECT h.unit_price FROM purchases h WHERE h.product_id = p.id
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

  Future<List<Supplier>> suppliers() async {
    final rows = await db.rawQuery('''
SELECT s.*,
  (SELECT COUNT(*) FROM purchases h WHERE h.supplier_id = s.id) AS purchase_count,
  (SELECT COUNT(*) FROM products p WHERE p.supplier_id = s.id) AS product_count
FROM suppliers s ORDER BY s.name COLLATE NOCASE''');
    return rows.map(Supplier.fromMap).toList();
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

  Future<int> addSupplier({
    required String name,
    String? contact,
    String? phone,
    String? email,
    String? notes,
  }) =>
      _write(() => db.insert('suppliers', {
            ..._supplierMap(name: name, contact: contact, phone: phone, email: email, notes: notes),
            'created_at': DateTime.now().toIso8601String(),
          }));

  Future<void> updateSupplier(
    int id, {
    required String name,
    String? contact,
    String? phone,
    String? email,
    String? notes,
  }) =>
      _write(() => db.update(
            'suppliers',
            _supplierMap(name: name, contact: contact, phone: phone, email: email, notes: notes),
            where: 'id = ?',
            whereArgs: [id],
          ));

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
              ),
              'created_at': DateTime.now().toIso8601String(),
            });
          }));

  /// Atualiza o produto e o vínculo com o fornecedor. Nome do fornecedor em branco
  /// remove o vínculo (o fornecedor em si continua cadastrado).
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
  }) =>
      {
        'product_id': productId,
        'supplier_id': supplierId,
        'unit_price': unitPrice,
        'quantity': quantity,
        'purchased_at':
            DateTime(purchasedAt.year, purchasedAt.month, purchasedAt.day).toIso8601String(),
        'notes': _nullIfBlank(notes),
      };

  Future<int> addPurchase({
    required int productId,
    required int supplierId,
    required double unitPrice,
    required double quantity,
    required DateTime purchasedAt,
    String? notes,
  }) =>
      _write(() => db.insert(
            'purchases',
            _purchaseMap(
              productId: productId,
              supplierId: supplierId,
              unitPrice: unitPrice,
              quantity: quantity,
              purchasedAt: purchasedAt,
              notes: notes,
            ),
          ));

  /// Lança uma compra de uma vez só, sem passar por cadastros separados: produto (existente
  /// em [productId] ou novo a partir de [productName]), fornecedor (reaproveitado pelo nome ou
  /// novo) e a compra, tudo na mesma transação. Se algo falhar, nada fica gravado.
  ///
  /// Em produto já cadastrado, completa o que faltava (fornecedor e foto) sem sobrescrever.
  /// [photoFile] deve ser um arquivo já copiado para a pasta do app (savePhotoCopy).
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
  }) =>
      _write(() => db.transaction((txn) async {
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
                ),
                'created_at': DateTime.now().toIso8601String(),
              });
            } else {
              await txn.rawUpdate(
                'UPDATE products SET supplier_id = ? WHERE id = ? AND supplier_id IS NULL',
                [supplierId, pid],
              );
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
              ),
            );
            return QuickPurchaseResult(productId: pid, purchaseId: purchaseId);
          }));

  Future<void> updatePurchase(
    int id, {
    required int productId,
    required int supplierId,
    required double unitPrice,
    required double quantity,
    required DateTime purchasedAt,
    String? notes,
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
            ),
            where: 'id = ?',
            whereArgs: [id],
          ));

  Future<void> deletePurchase(int id) =>
      _write(() => db.delete('purchases', where: 'id = ?', whereArgs: [id]));
}
