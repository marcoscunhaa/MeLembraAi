import 'package:flutter_test/flutter_test.dart';
import 'package:precocerto/data/models.dart';
import 'package:precocerto/logic/supplier_match.dart';

void main() {
  const suppliers = [
    Supplier(id: 1, name: 'Distribuidora São João', contact: '(85) 99999-0000'),
    Supplier(id: 2, name: 'Armarinho Central'),
    Supplier(id: 3, name: 'Tecidos & Cia'),
    Supplier(id: 4, name: 'São Paulo Aviamentos'),
  ];

  group('supplierKey', () {
    test('ignora maiúsculas, acentos e espaços repetidos', () {
      expect(supplierKey('  Distribuidora   SÃO  João '), 'distribuidora sao joao');
    });

    test('nomes equivalentes geram a mesma chave', () {
      expect(supplierKey('Armarinho Central'), supplierKey('armarinho  central'));
    });

    test('texto em branco gera chave vazia', () {
      expect(supplierKey('   '), '');
    });
  });

  group('findSupplierByName', () {
    test('acha o fornecedor mesmo com acento e caixa diferentes', () {
      expect(findSupplierByName(suppliers, 'distribuidora sao joao')?.id, 1);
    });

    test('não confunde nome parecido com nome igual', () {
      expect(findSupplierByName(suppliers, 'Distribuidora'), isNull);
    });

    test('nome vazio nunca encontra fornecedor', () {
      expect(findSupplierByName(suppliers, '  '), isNull);
    });

    test('lista vazia não encontra nada', () {
      expect(findSupplierByName(const [], 'Armarinho Central'), isNull);
    });
  });

  group('suggestSuppliers', () {
    test('campo vazio mostra os primeiros, respeitando o limite', () {
      final result = suggestSuppliers(suppliers, '', limit: 2);
      expect(result.map((s) => s.id), [1, 2]);
    });

    test('quem começa com o texto vem antes de quem só contém', () {
      // "sao" começa "São Paulo Aviamentos" e está dentro de "Distribuidora São João".
      final result = suggestSuppliers(suppliers, 'sao');
      expect(result.map((s) => s.id), [4, 1]);
    });

    test('sem correspondência devolve lista vazia', () {
      expect(suggestSuppliers(suppliers, 'zzz'), isEmpty);
    });
  });

  group('modelos', () {
    test('Product.fromMap lê o fornecedor ligado ao produto', () {
      final p = Product.fromMap({
        'id': 7,
        'name': 'Linha 10',
        'supplier_id': 3,
        'supplier_name': 'Tecidos & Cia',
        'supplier_contact': '  ',
      });
      expect(p.supplierId, 3);
      expect(p.supplierName, 'Tecidos & Cia');
      expect(p.supplierContact, isNull, reason: 'contato em branco vira null');
    });

    test('Product.fromMap aceita produto antigo sem fornecedor', () {
      final p = Product.fromMap({'id': 1, 'name': 'Botão'});
      expect(p.supplierId, isNull);
      expect(p.supplierName, isNull);
    });

    test('Supplier.fromMap lê a contagem de produtos', () {
      final s = Supplier.fromMap({'id': 1, 'name': 'X', 'product_count': 4, 'purchase_count': 2});
      expect(s.productCount, 4);
      expect(s.purchaseCount, 2);
    });
  });
}
