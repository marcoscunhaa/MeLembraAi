import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'core/theme.dart';
import 'data/database.dart';
import 'logic/photo_capture.dart';
import 'ui/common.dart';
import 'ui/dashboard_page.dart';
import 'ui/find_product_page.dart';
import 'ui/product_form_page.dart';
import 'ui/products_page.dart';
import 'ui/purchases_page.dart';
import 'ui/quick_purchase.dart';
import 'ui/suppliers_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await initializeDateFormatting('pt_BR');
    await AppDb.instance.init();
    // Fotos antigas ganham a assinatura nova (recorte do produto) sem travar a abertura.
    unawaited(AppDb.instance.reindexSignatures());
  } catch (e) {
    runApp(StartupErrorApp(error: e));
    return;
  }
  runApp(const MeLembraAiApp());
}

class MeLembraAiApp extends StatelessWidget {
  const MeLembraAiApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Me Lembra Aí',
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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _recoverLostPhoto());
  }

  /// No Android, o sistema pode destruir o app enquanto a câmera está aberta. Ao reabrir,
  /// a foto tirada fica guardada pelo image_picker: aqui ela é recuperada e a tela de
  /// origem (busca por foto ou cadastro de produto) é reaberta com ela.
  Future<void> _recoverLostPhoto() async {
    final lost = await PhotoCapture.recoverLost();
    if (lost == null || !mounted) return;

    final error = lost.error;
    if (error != null) {
      showSnack(context, error);
      return;
    }
    final path = lost.path;
    if (path == null) return;

    if (lost.flow == PhotoFlow.quick) {
      await openQuickPurchase(context, photoPath: path);
      return;
    }

    if (lost.flow == PhotoFlow.form) {
      final id = lost.productId;
      final product = id == null ? null : await AppDb.instance.productById(id);
      if (!mounted) return;
      showSnack(context, 'Foto recuperada. Confira os dados do produto e salve.');
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ProductFormPage(product: product, initialPhotoPath: path),
        ),
      );
    } else {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => FindProductPage(initialPhotoPath: path)),
      );
    }
  }

  // IndexedStack mantém as quatro abas vivas; cada uma recarrega sozinha quando o banco muda.
  static const List<Widget> _pages = [
    DashboardPage(),
    ProductsPage(),
    SuppliersPage(),
    PurchasesPage(),
  ];

  /// Um único botão para lançar compras: o usuário escolhe foto ou código de barras e o app
  /// identifica o produto e abre a folha de lançamento, sem trocar de tela. Só a aba de
  /// fornecedores, que tem o próprio cadastro, fica sem ele.
  Widget? _fab() {
    if (_index == 2) return null;
    return FloatingActionButton.extended(
      onPressed: () => startQuickAdd(context),
      icon: const Icon(Icons.add),
      label: const Text('Adicionar compra'),
    );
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
