import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'core/theme.dart';
import 'data/database.dart';
import 'ui/dashboard_page.dart';
import 'ui/product_form_page.dart';
import 'ui/products_page.dart';
import 'ui/purchase_form_page.dart';
import 'ui/purchases_page.dart';
import 'ui/suppliers_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await initializeDateFormatting('pt_BR');
    await AppDb.instance.init();
  } catch (e) {
    runApp(StartupErrorApp(error: e));
    return;
  }
  runApp(const PrecoCertoApp());
}

class PrecoCertoApp extends StatelessWidget {
  const PrecoCertoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PreçoCerto',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      locale: const Locale('pt', 'BR'),
      supportedLocales: const [Locale('pt', 'BR')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: const HomeShell(),
    );
  }
}

/// Mostrado se o banco não abrir, em vez de deixar o app em tela preta.
class StartupErrorApp extends StatelessWidget {
  final Object error;
  const StartupErrorApp({super.key, required this.error});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Não foi possível abrir os dados do app.\n\n$error',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  // IndexedStack mantém as quatro abas vivas; cada uma recarrega sozinha quando o banco muda.
  static const List<Widget> _pages = [
    DashboardPage(),
    ProductsPage(),
    SuppliersPage(),
    PurchasesPage(),
  ];

  Widget? _fab() {
    switch (_index) {
      case 0:
      case 3:
        return FloatingActionButton.extended(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const PurchaseFormPage()),
          ),
          icon: const Icon(Icons.add_shopping_cart),
          label: const Text('Registrar compra'),
        );
      case 1:
        return FloatingActionButton.extended(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const ProductFormPage()),
          ),
          icon: const Icon(Icons.add),
          label: const Text('Novo produto'),
        );
      default:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(child: IndexedStack(index: _index, children: _pages)),
      floatingActionButton: _fab(),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.space_dashboard_outlined), label: 'Painel'),
          NavigationDestination(icon: Icon(Icons.inventory_2_outlined), label: 'Produtos'),
          NavigationDestination(icon: Icon(Icons.storefront_outlined), label: 'Fornecedores'),
          NavigationDestination(icon: Icon(Icons.receipt_long_outlined), label: 'Compras'),
        ],
      ),
    );
  }
}
