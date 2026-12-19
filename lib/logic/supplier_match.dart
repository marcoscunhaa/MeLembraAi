import '../data/models.dart';

const Map<String, String> _accentFold = {
  'á': 'a', 'à': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a',
  'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e',
  'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i',
  'ó': 'o', 'ò': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o',
  'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u',
  'ç': 'c', 'ñ': 'n',
};

final RegExp _spaces = RegExp(r'\s+');

/// Chave para comparar nomes de fornecedor: ignora maiúsculas, acentos e espaços repetidos.
/// "Distribuidora  São João" e "distribuidora sao joao" geram a mesma chave.
String supplierKey(String name) {
  final lower = name.trim().toLowerCase().replaceAll(_spaces, ' ');
  final out = StringBuffer();
  for (final rune in lower.runes) {
    final ch = String.fromCharCode(rune);
    out.write(_accentFold[ch] ?? ch);
  }
  return out.toString();
}

/// Fornecedor da lista com o mesmo nome (pela [supplierKey]), ou null se não houver.
Supplier? findSupplierByName(Iterable<Supplier> suppliers, String name) {
  final key = supplierKey(name);
  if (key.isEmpty) return null;
  for (final s in suppliers) {
    if (supplierKey(s.name) == key) return s;
  }
  return null;
}

/// Sugestões para o campo de fornecedor: com o campo vazio, os primeiros da lista;
/// com texto, os que contêm o que foi digitado (começando por quem começa igual).
List<Supplier> suggestSuppliers(Iterable<Supplier> suppliers, String typed, {int limit = 6}) {
  final key = supplierKey(typed);
  if (key.isEmpty) return suppliers.take(limit).toList();
  final starts = <Supplier>[];
  final contains = <Supplier>[];
  for (final s in suppliers) {
    final k = supplierKey(s.name);
    if (k.startsWith(key)) {
      starts.add(s);
    } else if (k.contains(key)) {
      contains.add(s);
    }
  }
  return [...starts, ...contains].take(limit).toList();
}
