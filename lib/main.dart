import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

const navy = Color(0xFF101B35);
const blue = Color(0xFF3157D5);
const gold = Color(0xFFFFC857);
const bg = Color(0xFFF4F6FA);
final money = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
final dateFmt = DateFormat('dd/MM/yyyy');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppDb.instance.init();
  await initializeDateFormatting('pt_BR');
  runApp(const PrecoCertoApp());
}

class AppDb {
  AppDb._();
  static final instance = AppDb._();
  Database? _db;
  String? sqlPath;
  Database get db => _db!;

  Future<void> init() async {
    final dir = await getApplicationDocumentsDirectory();
    sqlPath = p.join(dir.path, 'data.sql');
    _db = await openDatabase(p.join(dir.path, 'precocerto.db'),
      version: 1, onCreate: (d, v) async {
        await d.execute('''CREATE TABLE suppliers(
          id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, contact TEXT,
          phone TEXT, email TEXT, notes TEXT, created_at TEXT NOT NULL)''');
        await d.execute('''CREATE TABLE products(
          id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, category TEXT,
          barcode TEXT UNIQUE, description TEXT, photo_path TEXT, created_at TEXT NOT NULL)''');
        await d.execute('''CREATE TABLE purchases(
          id INTEGER PRIMARY KEY AUTOINCREMENT, product_id INTEGER NOT NULL,
          supplier_id INTEGER NOT NULL, unit_price REAL NOT NULL, quantity REAL NOT NULL,
          purchased_at TEXT NOT NULL, notes TEXT, FOREIGN KEY(product_id) REFERENCES products(id),
          FOREIGN KEY(supplier_id) REFERENCES suppliers(id))''');
        await d.execute('CREATE INDEX idx_purchases_product_date ON purchases(product_id, purchased_at)');
      }, onOpen: (d) async { await d.execute('PRAGMA foreign_keys = ON'); });
    await exportSql();
  }

  Future<void> changed() async => exportSql();

  String q(String s) => "'${s.replaceAll("'", "''")}'";
  Future<void> exportSql() async {
    final d = db;
    final out = StringBuffer('-- PrecoCerto | Backup SQL gerado automaticamente\n')
      ..writeln('-- Atualizado em ${DateTime.now().toIso8601String()}')
      ..writeln('PRAGMA foreign_keys = ON;')
      ..writeln('BEGIN TRANSACTION;');
    for (final table in ['suppliers', 'products', 'purchases']) {
      final rows = await d.query(table);
      out.writeln('DELETE FROM $table;');
      for (final row in rows) {
        final cols = row.keys.join(', ');
        final vals = row.values.map((v) {
          if (v == null) return 'NULL';
          if (v is num) return v.toString();
          return q(v.toString());
        }).join(', ');
        out.writeln('INSERT INTO $table ($cols) VALUES ($vals);');
      }
    }
    out.writeln('COMMIT;');
    await File(sqlPath!).writeAsString(out.toString(), flush: true);
  }

  Future<List<Map<String,dynamic>>> products({String search = ''}) async {
    if (search.isEmpty) return db.rawQuery('''SELECT p.*, (SELECT COUNT(*) FROM purchases h WHERE h.product_id=p.id) purchase_count,
      (SELECT unit_price FROM purchases h WHERE h.product_id=p.id ORDER BY purchased_at DESC, id DESC LIMIT 1) last_price
      FROM products p ORDER BY p.name COLLATE NOCASE''');
    return db.rawQuery('''SELECT p.*, (SELECT COUNT(*) FROM purchases h WHERE h.product_id=p.id) purchase_count,
      (SELECT unit_price FROM purchases h WHERE h.product_id=p.id ORDER BY purchased_at DESC, id DESC LIMIT 1) last_price
      FROM products p WHERE p.name LIKE ? OR p.barcode LIKE ? OR p.category LIKE ? ORDER BY p.name''',
      ['%$search%','%$search%','%$search%']);
  }

  Future<List<Map<String,dynamic>>> suppliers() => db.query('suppliers', orderBy: 'name COLLATE NOCASE');
  Future<List<Map<String,dynamic>>> purchases(int productId) => db.rawQuery('''
    SELECT h.*, s.name supplier_name FROM purchases h JOIN suppliers s ON s.id=h.supplier_id
    WHERE h.product_id=? ORDER BY h.purchased_at DESC, h.id DESC''', [productId]);

  Future<Map<String,dynamic>?> productByBarcode(String code) async {
    final r = await db.query('products', where:'barcode=?', whereArgs:[code], limit:1);
    return r.isEmpty ? null : r.first;
  }

  Future<void> addSupplier(Map<String,dynamic> v) async {
    await db.insert('suppliers', {...v, 'created_at': DateTime.now().toIso8601String()});
    await changed();
  }
  Future<void> addProduct(Map<String,dynamic> v) async {
    await db.insert('products', {...v, 'created_at': DateTime.now().toIso8601String()});
    await changed();
  }
  Future<void> updateProduct(int id, Map<String,dynamic> v) async {
    await db.update('products', v, where:'id=?', whereArgs:[id]); await changed();
  }
  Future<void> addPurchase(Map<String,dynamic> v) async {
    await db.insert('purchases', v); await changed();
  }
  Future<void> deleteProduct(int id) async {
    final count = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM purchases WHERE product_id=?',[id])) ?? 0;
    if (count > 0) throw Exception('Este produto possui histórico de compras e não pode ser excluído.');
    await db.delete('products', where:'id=?', whereArgs:[id]); await changed();
  }
  Future<void> deleteSupplier(int id) async {
    final count = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM purchases WHERE supplier_id=?',[id])) ?? 0;
    if (count > 0) throw Exception('Este fornecedor possui compras vinculadas e não pode ser excluído.');
    await db.delete('suppliers', where:'id=?', whereArgs:[id]); await changed();
  }
  Future<List<Map<String,dynamic>>> allPurchases() => db.rawQuery('''
    SELECT h.*, p.name product_name, s.name supplier_name FROM purchases h
    JOIN products p ON p.id=h.product_id JOIN suppliers s ON s.id=h.supplier_id
    ORDER BY h.purchased_at DESC, h.id DESC''');
  Future<Map<String,dynamic>> stats() async {
    final totalProducts = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM products')) ?? 0;
    final totalSuppliers = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM suppliers')) ?? 0;
    final totalPurchases = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM purchases')) ?? 0;
    final spend = await db.rawQuery('SELECT COALESCE(SUM(unit_price*quantity),0) total FROM purchases');
    final changes = await db.rawQuery('''
      SELECT p.name, h.unit_price, h.purchased_at, s.name supplier_name FROM purchases h
      JOIN products p ON p.id=h.product_id JOIN suppliers s ON s.id=h.supplier_id
      WHERE h.id IN (SELECT MAX(id) FROM purchases GROUP BY product_id)
      ORDER BY h.purchased_at DESC LIMIT 5''');
    return {'products':totalProducts,'suppliers':totalSuppliers,'purchases':totalPurchases,
      'spend': (spend.first['total'] as num).toDouble(), 'latest':changes};
  }
}

class PrecoCertoApp extends StatelessWidget {
  const PrecoCertoApp({super.key});
  @override Widget build(BuildContext context) => MaterialApp(
    title:'PreçoCerto', debugShowCheckedModeBanner:false, locale:const Locale('pt','BR'),
    localizationsDelegates:const [GlobalMaterialLocalizations.delegate,GlobalWidgetsLocalizations.delegate,GlobalCupertinoLocalizations.delegate],
    supportedLocales:const [Locale('pt','BR')],
    theme:ThemeData(useMaterial3:true, scaffoldBackgroundColor:bg, colorScheme:ColorScheme.fromSeed(seedColor:blue),
      appBarTheme:const AppBarTheme(backgroundColor:bg, foregroundColor:navy, elevation:0, centerTitle:false),
      cardTheme:CardThemeData(color:Colors.white, elevation:0, shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(18))),
      inputDecorationTheme:InputDecorationTheme(filled:true, fillColor:bg, border:OutlineInputBorder(borderRadius:BorderRadius.circular(13),borderSide:BorderSide.none),
        contentPadding:const EdgeInsets.symmetric(horizontal:14,vertical:14))),
    home:const HomeShell());
}

class HomeShell extends StatefulWidget { const HomeShell({super.key}); @override State<HomeShell> createState()=>_HomeShellState(); }
class _HomeShellState extends State<HomeShell> {
  int index=0;
  final pages=[const DashboardPage(),const ProductsPage(),const SuppliersPage(),const PurchasesPage()];
  @override Widget build(BuildContext context)=>Scaffold(
    body:SafeArea(child:pages[index]),
    floatingActionButton:index==0||index==1?FloatingActionButton.extended(
      backgroundColor:navy, foregroundColor:Colors.white, onPressed:()=>index==0?_newPurchase():_newProduct(),
      icon:Icon(index==0?Icons.add_shopping_cart:Icons.add), label:Text(index==0?'Registrar compra':'Novo produto')):null,
    bottomNavigationBar:NavigationBar(selectedIndex:index,onDestinationSelected:(v)=>setState(()=>index=v),
      destinations:const [
        NavigationDestination(icon:Icon(Icons.space_dashboard_outlined),selectedIcon:Icon(Icons.space_dashboard),label:'Visão geral'),
        NavigationDestination(icon:Icon(Icons.inventory_2_outlined),selectedIcon:Icon(Icons.inventory_2),label:'Produtos'),
        NavigationDestination(icon:Icon(Icons.local_shipping_outlined),selectedIcon:Icon(Icons.local_shipping),label:'Fornecedores'),
        NavigationDestination(icon:Icon(Icons.receipt_long_outlined),selectedIcon:Icon(Icons.receipt_long),label:'Compras')]));
  Future<void> _newProduct() async { await Navigator.push(context,MaterialPageRoute(builder:(_)=>const ProductFormPage())); setState((){}); }
  Future<void> _newPurchase() async { await Navigator.push(context,MaterialPageRoute(builder:(_)=>const PurchaseFormPage())); setState((){}); }
}

class PageHeader extends StatelessWidget {
  final String title, subtitle; const PageHeader(this.title,this.subtitle,{super.key});
  @override Widget build(BuildContext context)=>Padding(padding:const EdgeInsets.fromLTRB(20,18,20,12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Text(title,style:const TextStyle(fontSize:26,fontWeight:FontWeight.w800,color:navy)),const SizedBox(height:4),
    Text(subtitle,style:TextStyle(color:Colors.blueGrey.shade600,fontSize:13))]));
}
class StatCard extends StatelessWidget {
  final String label,value; final IconData icon; final Color color;
  const StatCard(this.label,this.value,this.icon,this.color,{super.key});
  @override Widget build(BuildContext context)=>Container(padding:const EdgeInsets.all(15),decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(17)),
    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Container(padding:const EdgeInsets.all(9),decoration:BoxDecoration(color:color.withOpacity(.11),borderRadius:BorderRadius.circular(11)),child:Icon(icon,color:color,size:20)),
      const SizedBox(height:12),Text(value,style:const TextStyle(fontSize:21,fontWeight:FontWeight.w800,color:navy)),
      Text(label,style:TextStyle(fontSize:12,color:Colors.blueGrey.shade600))]));
}

class DashboardPage extends StatefulWidget { const DashboardPage({super.key}); @override State<DashboardPage> createState()=>_DashboardPageState(); }
class _DashboardPageState extends State<DashboardPage> {
  Map<String,dynamic>? stats; List<Map<String,dynamic>> history=[]; List<Map<String,dynamic>> monthly=[];
  @override void initState(){super.initState();load();}
  Future<void> load() async {
    final s=await AppDb.instance.stats();
    final m=await AppDb.instance.db.rawQuery('''SELECT strftime('%Y-%m',purchased_at) month, AVG(unit_price) avg_price
      FROM purchases GROUP BY month ORDER BY month DESC LIMIT 8''');
    if(mounted)setState(()=>{stats=s,monthly=m.reversed.toList()});
  }
  @override Widget build(BuildContext context){
    final s=stats??{'products':0,'suppliers':0,'purchases':0,'spend':0.0,'latest':[]};
    final latest=(s['latest'] as List).cast<Map<String,dynamic>>();
    return RefreshIndicator(onRefresh:load,child:ListView(padding:EdgeInsets.zero,children:[
      const PageHeader('PreçoCerto','Suas compras sob controle. Decisões com inteligência.'),
      Padding(padding:const EdgeInsets.symmetric(horizontal:18),child:Container(padding:const EdgeInsets.all(20),decoration:BoxDecoration(
        gradient:const LinearGradient(colors:[navy,Color(0xFF263F79)]),borderRadius:BorderRadius.circular(22)),
        child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Text('VISÃO DO NEGÓCIO',style:TextStyle(color:gold,fontSize:11,fontWeight:FontWeight.bold,letterSpacing:1.2)),
          const SizedBox(height:8),Text(money.format(s['spend']),style:const TextStyle(color:Colors.white,fontSize:29,fontWeight:FontWeight.w800)),
          const Text('Valor acumulado nas compras registradas',style:TextStyle(color:Colors.white70,fontSize:12)),
          const SizedBox(height:16),Row(children:[_heroMetric('${s['products']}','Produtos'),const SizedBox(width:24),_heroMetric('${s['suppliers']}','Fornecedores'),const SizedBox(width:24),_heroMetric('${s['purchases']}','Compras')])
        ]))),
      Padding(padding:const EdgeInsets.fromLTRB(18,20,18,8),child:Row(children:[_section('Indicadores'),const Spacer(),Text('Atualizado agora',style:TextStyle(color:Colors.blueGrey.shade400,fontSize:11))])),
      Padding(padding:const EdgeInsets.symmetric(horizontal:18),child:GridView.count(shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),crossAxisCount:2,childAspectRatio:1.55,crossAxisSpacing:10,mainAxisSpacing:10,children:[
        StatCard('Produtos cadastrados','${s['products']}',Icons.inventory_2,blue),
        StatCard('Fornecedores','${s['suppliers']}',Icons.local_shipping,Colors.teal),
        StatCard('Compras registradas','${s['purchases']}',Icons.shopping_bag,Colors.deepOrange),
        StatCard('Investimento total',money.format(s['spend']),Icons.payments,Colors.purple)
      ])),
      Padding(padding:const EdgeInsets.fromLTRB(18,22,18,8),child:_section('Tendência de preços')),
      _chartCard(monthly),
      Padding(padding:const EdgeInsets.fromLTRB(18,22,18,8),child:_section('Últimas referências de preço')),
      if(latest.isEmpty)_empty('Ainda não há compras registradas.','Registre uma compra para começar a construir seu histórico.')
      else ...latest.map((r)=>ListTile(contentPadding:const EdgeInsets.symmetric(horizontal:20,vertical:3),title:Text(r['name'],style:const TextStyle(fontWeight:FontWeight.w700)),
        subtitle:Text('${r['supplier_name']} • ${dateFmt.format(DateTime.parse(r['purchased_at']))}'),trailing:Text(money.format(r['unit_price']),style:const TextStyle(fontWeight:FontWeight.w800,color:navy)))),
      const SizedBox(height:90)
    ]));
  }
  Widget _heroMetric(String v,String l)=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(v,style:const TextStyle(color:Colors.white,fontSize:19,fontWeight:FontWeight.bold)),Text(l,style:const TextStyle(color:Colors.white70,fontSize:11))]);
  Widget _section(String t)=>Text(t,style:const TextStyle(fontSize:17,fontWeight:FontWeight.w800,color:navy));
  Widget _chartCard(List<Map<String,dynamic>> rows){
    if(rows.isEmpty)return _empty('Sem dados suficientes','O gráfico aparece quando houver compras em meses diferentes.');
    final vals=rows.map((e)=>(e['avg_price'] as num).toDouble()).toList();
    final maxY=(vals.reduce(math.max)*1.25).clamp(1,double.infinity).toDouble();
    return Padding(padding:const EdgeInsets.symmetric(horizontal:18),child:Card(child:Padding(padding:const EdgeInsets.fromLTRB(14,18,18,12),child:SizedBox(height:180,child:LineChart(LineChartData(
      minY:0,maxY:maxY,gridData:FlGridData(show:true,drawVerticalLine:false),borderData:FlBorderData(show:false),
      titlesData:FlTitlesData(leftTitles:AxisTitles(sideTitles:SideTitles(showTitles:true,reservedSize:42,getTitlesWidget:(v,m)=>Text(v.toStringAsFixed(0),style:const TextStyle(fontSize:9,color:Colors.blueGrey)))),
        bottomTitles:AxisTitles(sideTitles:SideTitles(showTitles:true,getTitlesWidget:(v,m){final i=v.toInt();if(i<0||i>=rows.length)return const SizedBox();return Padding(padding:const EdgeInsets.only(top:8),child:Text(rows[i]['month'].toString().substring(5),style:const TextStyle(fontSize:10)));})),
        topTitles:const AxisTitles(sideTitles:SideTitles(showTitles:false)),rightTitles:const AxisTitles(sideTitles:SideTitles(showTitles:false))),
      lineBarsData:[LineChartBarData(isCurved:true,barWidth:3,color:blue,dotData:FlDotData(show:true),belowBarData:BarAreaData(show:true,color:blue.withOpacity(.10)),
        spots:List.generate(vals.length,(i)=>FlSpot(i.toDouble(),vals[i]))) ]))))));
  }
}

Widget _empty(String title,String sub)=>Padding(padding:const EdgeInsets.all(24),child(Column(children:[
  Icon(Icons.insights_outlined,size:34,color:Colors.blueGrey.shade200),const SizedBox(height:8),
  Text(title,style:const TextStyle(fontWeight:FontWeight.bold,color:navy)),const SizedBox(height:4),
  Text(sub,textAlign:TextAlign.center,style:TextStyle(color:Colors.blueGrey.shade500,fontSize:12))
])));
Widget _photo(String? path,{double size=54})=>Container(width:size,height:size,decoration:BoxDecoration(color:bg,borderRadius:BorderRadius.circular(13),image:path!=null&&File(path).existsSync()?DecorationImage(image:FileImage(File(path)),fit:BoxFit.cover):null),
  child:path==null||!File(path).existsSync()?Icon(Icons.image_outlined,color:Colors.blueGrey.shade300):null);

class ProductsPage extends StatefulWidget { const ProductsPage({super.key}); @override State<ProductsPage> createState()=>_ProductsPageState(); }
class _ProductsPageState extends State<ProductsPage>{
  final search=TextEditingController(); List<Map<String,dynamic>> rows=[];
  @override void initState(){super.initState();load();}
  Future<void> load()async{final r=await AppDb.instance.products(search:search.text);if(mounted)setState(()=>rows=r);}
  @override Widget build(BuildContext context)=>Column(children:[
    const PageHeader('Produtos','Encontre itens e acompanhe seus preços.'),
    Padding(padding:const EdgeInsets.symmetric(horizontal:18),child:TextField(controller:search,onChanged:(_)=>load(),decoration:const InputDecoration(prefixIcon:Icon(Icons.search),hintText:'Buscar por nome, categoria ou código'))),
    const SizedBox(height:8),
    Expanded(child:rows.isEmpty?_empty('Nenhum produto encontrado','Cadastre um produto para começar.'):ListView.separated(padding:const EdgeInsets.fromLTRB(16,6,16,90),itemCount:rows.length,separatorBuilder:(_,__)=>const SizedBox(height:8),itemBuilder:(c,i){
      final r=rows[i];return Card(child:ListTile(contentPadding:const EdgeInsets.all(11),leading:_photo(r['photo_path']),title:Text(r['name'],style:const TextStyle(fontWeight:FontWeight.bold)),
        subtitle:Text('${r['category']??'Sem categoria'} • ${r['purchase_count']} compras'),trailing:Column(mainAxisAlignment:MainAxisAlignment.center,crossAxisAlignment:CrossAxisAlignment.end,children:[
          Text(r['last_price']==null?'Sem preço':money.format(r['last_price']),style:const TextStyle(fontWeight:FontWeight.bold,color:navy)),const Text('último preço',style:TextStyle(fontSize:10,color:Colors.blueGrey))]),
        onTap:()async{await Navigator.push(context,MaterialPageRoute(builder:(_)=>ProductDetailPage(product:r)));load();}));
    }))
  ]);
}

class ProductFormPage extends StatefulWidget { final Map<String,dynamic>? product; const ProductFormPage({super.key,this.product}); @override State<ProductFormPage> createState()=>_ProductFormPageState(); }
class _ProductFormPageState extends State<ProductFormPage>{
  final name=TextEditingController(),category=TextEditingController(),barcode=TextEditingController(),description=TextEditingController();
  String? photo; bool saving=false; final picker=ImagePicker();
  @override void initState(){super.initState();final v=widget.product;if(v!=null){name.text=v['name']??'';category.text=v['category']??'';barcode.text=v['barcode']??'';description.text=v['description']??'';photo=v['photo_path'];}}
  Future<void> pick(ImageSource source)async{final f=await picker.pickImage(source:source,imageQuality:82,maxWidth:1600);if(f!=null)setState(()=>photo=f.path);}
  Future<void> scan()async{final code=await Navigator.push<String>(context,MaterialPageRoute(builder:(_)=>const ScanPage()));if(code!=null){barcode.text=code;final existing=await AppDb.instance.productByBarcode(code);if(existing!=null&&mounted){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Este código já está cadastrado.')));}}}
  Future<void> save()async{
    if(name.text.trim().isEmpty){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Informe o nome do produto.')));return;}
    setState(()=>saving=true);
    final v={'name':name.text.trim(),'category':category.text.trim(),'barcode':barcode.text.trim().isEmpty?null:barcode.text.trim(),'description':description.text.trim(),'photo_path':photo};
    try{if(widget.product==null){await AppDb.instance.addProduct(v);}else{await AppDb.instance.updateProduct(widget.product!['id'],v);}if(mounted)Navigator.pop(context);}
    catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Não foi possível salvar: $e')));}
    if(mounted)setState(()=>saving=false);
  }
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text(widget.product==null?'Novo produto':'Editar produto')),body:ListView(padding:const EdgeInsets.all(20),children:[
    GestureDetector(onTap:()=>showModalBottomSheet(context:context,builder:(_)=>SafeArea(child:Wrap(children:[
      ListTile(leading:const Icon(Icons.camera_alt),title:const Text('Tirar foto'),onTap:(){Navigator.pop(context);pick(ImageSource.camera);}),
      ListTile(leading:const Icon(Icons.photo_library),title:const Text('Escolher da galeria'),onTap:(){Navigator.pop(context);pick(ImageSource.gallery);})]))),
      child:Container(height:170,decoration:BoxDecoration(color:Colors.white,borderRadius:BorderRadius.circular(18)),child:photo!=null&&File(photo!).existsSync()?ClipRRect(borderRadius:BorderRadius.circular(18),child:Image.file(File(photo!),fit:BoxFit.cover)):const Column(mainAxisAlignment:MainAxisAlignment.center,children:[Icon(Icons.add_a_photo_outlined,size:36,color:blue),SizedBox(height:8),Text('Adicionar foto do produto')]))),
    const SizedBox(height:18),_field(name,'Nome do produto *'),_field(category,'Categoria'),Row(children:[Expanded(child:_field(barcode,'Código de barras')),IconButton(onPressed:scan,icon:const Icon(Icons.qr_code_scanner,color:blue),tooltip:'Ler código')]),
    _field(description,'Descrição',max:3),const SizedBox(height:22),FilledButton(onPressed:saving?null:save,style:FilledButton.styleFrom(backgroundColor:navy,padding:const EdgeInsets.all(16)),child:Text(saving?'Salvando...':'Salvar produto'))
  ]));
}

Widget _field(TextEditingController c,String label,{int max=1,TextInputType? type})=>Padding(padding:const EdgeInsets.only(bottom:12),child:TextField(controller:c,maxLines:max,keyboardType:type,decoration:InputDecoration(labelText:label)));

class ScanPage extends StatelessWidget { const ScanPage({super.key}); @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Ler código de barras')),body:MobileScanner(onDetect:(capture){final code=capture.barcodes.isNotEmpty?capture.barcodes.first.rawValue:null;if(code!=null)Navigator.pop(context,code);},overlayBuilder:(context,constraints)=>Center(child:Container(width:260,height:150,decoration:BoxDecoration(border:Border.all(color:gold,width:3),borderRadius:BorderRadius.circular(18)))))); }

class ProductDetailPage extends StatefulWidget { final Map<String,dynamic> product; const ProductDetailPage({super.key,required this.product}); @override State<ProductDetailPage> createState()=>_ProductDetailPageState(); }
class _ProductDetailPageState extends State<ProductDetailPage>{
  List<Map<String,dynamic>> history=[]; @override void initState(){super.initState();load();}
  Future<void> load()async{final h=await AppDb.instance.purchases(widget.product['id']);if(mounted)setState(()=>history=h);}
  @override Widget build(BuildContext context){
    final prices=history.map((e)=>(e['unit_price'] as num).toDouble()).toList();
    final latest=prices.isNotEmpty?prices.first:null, previous=prices.length>1?prices[1]:null;
    final delta=latest!=null&&previous!=null?(latest-previous)/previous*100:null;
    final suppliers=history.map((e)=>e['supplier_id']).toSet().length;
    return Scaffold(appBar:AppBar(title:const Text('Detalhes do produto'),actions:[IconButton(onPressed:()async{await Navigator.push(context,MaterialPageRoute(builder:(_)=>ProductFormPage(product:widget.product)));setState((){});},icon:const Icon(Icons.edit))]),
      floatingActionButton:FloatingActionButton.extended(backgroundColor:navy,foregroundColor:Colors.white,onPressed:()async{await Navigator.push(context,MaterialPageRoute(builder:(_)=>PurchaseFormPage(productId:widget.product['id'])));load();},icon:const Icon(Icons.add_shopping_cart),label:const Text('Nova compra')),
      body:ListView(padding:const EdgeInsets.all(18),children:[
        Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          ClipRRect(borderRadius:BorderRadius.circular(14),child:widget.product['photo_path']!=null&&File(widget.product['photo_path']).existsSync()?Image.file(File(widget.product['photo_path']),height:180,width:double.infinity,fit:BoxFit.cover):Container(height:130,color:bg,child:const Icon(Icons.inventory_2,size:45,color:blue))),
          const SizedBox(height:12),Text(widget.product['name'],style:const TextStyle(fontSize:22,fontWeight:FontWeight.w800,color:navy)),
          Text('${widget.product['category']??'Sem categoria'} • Código: ${widget.product['barcode']??'Não informado'}',style:TextStyle(color:Colors.blueGrey.shade600,fontSize:12)),
          if(widget.product['description']?.toString().isNotEmpty==true)Padding(padding:const EdgeInsets.only(top:8),child:Text(widget.product['description']))
        ]))),
        Row(children:[Expanded(child:StatCard('Último preço',latest==null?'—':money.format(latest),Icons.sell,blue)),const SizedBox(width:10),Expanded(child:StatCard('Fornecedores','$suppliers',Icons.local_shipping,Colors.teal))]),
        const SizedBox(height:14),
        if(delta!=null)Container(padding:const EdgeInsets.all(15),decoration:BoxDecoration(color:delta>0?Colors.red.withOpacity(.08):Colors.green.withOpacity(.08),borderRadius:BorderRadius.circular(15)),
          child:Row(children:[Icon(delta>0?Icons.trending_up:Icons.trending_down,color:delta>0?Colors.red:Colors.green),const SizedBox(width:10),Expanded(child:Text('${delta>0?'Aumento':'Redução'} de ${delta.abs().toStringAsFixed(1)}% em relação à compra anterior.',style:TextStyle(fontWeight:FontWeight.w700,color:delta>0?Colors.red.shade700:Colors.green.shade700)))])),
        const SizedBox(height:20),const Text('Histórico de compras',style:TextStyle(fontSize:18,fontWeight:FontWeight.w800,color:navy)),
        if(history.isEmpty)_empty('Sem histórico','Registre a primeira compra deste produto.')
        else ...history.map((h)=>Card(child:ListTile(leading:const CircleAvatar(backgroundColor:bg,child:Icon(Icons.receipt_long,color:blue)),title:Text(money.format(h['unit_price']),style:const TextStyle(fontWeight:FontWeight.bold)),
          subtitle:Text('${h['supplier_name']} • ${dateFmt.format(DateTime.parse(h['purchased_at']))}\nQuantidade: ${h['quantity']}'),isThreeLine:true,trailing:Text(money.format((h['unit_price'] as num)*(h['quantity'] as num)),style:const TextStyle(fontSize:11,fontWeight:FontWeight.bold))))),
        const SizedBox(height:90)
      ]));
  }
}

class SuppliersPage extends StatefulWidget { const SuppliersPage({super.key}); @override State<SuppliersPage> createState()=>_SuppliersPageState(); }
class _SuppliersPageState extends State<SuppliersPage>{
  List<Map<String,dynamic>> rows=[];@override void initState(){super.initState();load();}
  Future<void> load()async{final r=await AppDb.instance.suppliers();if(mounted)setState(()=>rows=r);}
  @override Widget build(BuildContext context)=>Column(children:[
    const PageHeader('Fornecedores','Centralize contatos e compare suas compras.'),
    Padding(padding:const EdgeInsets.symmetric(horizontal:18),child:Align(alignment:Alignment.centerRight,child:FilledButton.icon(onPressed:add,icon:const Icon(Icons.add),label:const Text('Novo fornecedor'),style:FilledButton.styleFrom(backgroundColor:navy)))),
    Expanded(child:rows.isEmpty?_empty('Nenhum fornecedor cadastrado','Adicione seus fornecedores para registrar compras.'):ListView.separated(padding:const EdgeInsets.all(16),itemCount:rows.length,separatorBuilder:(_,__)=>const SizedBox(height:8),itemBuilder:(c,i){final r=rows[i];return Card(child:ListTile(leading:const CircleAvatar(backgroundColor:bg,child:Icon(Icons.storefront,color:blue)),title:Text(r['name'],style:const TextStyle(fontWeight:FontWeight.bold)),subtitle:Text([r['contact'],r['phone'],r['email']].where((x)=>x!=null&&x.toString().isNotEmpty).join(' • ')),trailing:const Icon(Icons.chevron_right),onTap:()=>showDialog(context:context,builder:(_)=>AlertDialog(title:Text(r['name']),content:Text('Contato: ${r['contact']??'—'}\\nTelefone: ${r['phone']??'—'}\\nE-mail: ${r['email']??'—'}\\nObservações: ${r['notes']??'—'}'),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Fechar'))]))));}))
  ]);
  Future<void> add()async{await showDialog(context:context,builder:(_)=>SupplierDialog());load();}
}
class SupplierDialog extends StatefulWidget{const SupplierDialog({super.key});@override State<SupplierDialog> createState()=>_SupplierDialogState();}
class _SupplierDialogState extends State<SupplierDialog>{
  final name=TextEditingController(),contact=TextEditingController(),phone=TextEditingController(),email=TextEditingController(),notes=TextEditingController();
  @override Widget build(BuildContext context)=>AlertDialog(title:const Text('Novo fornecedor'),content:SizedBox(width:400,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
    _field(name,'Nome da empresa *'),_field(contact,'Pessoa de contato'),_field(phone,'Telefone',type:TextInputType.phone),_field(email,'E-mail',type:TextInputType.emailAddress),_field(notes,'Observações',max:2)
  ]))),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancelar')),FilledButton(onPressed:()async{if(name.text.trim().isEmpty)return;await AppDb.instance.addSupplier({'name':name.text.trim(),'contact':contact.text,'phone':phone.text,'email':email.text,'notes':notes.text});if(context.mounted)Navigator.pop(context);},child:const Text('Salvar'))]);
}

class PurchaseFormPage extends StatefulWidget { final int? productId; const PurchaseFormPage({super.key,this.productId}); @override State<PurchaseFormPage> createState()=>_PurchaseFormPageState(); }
class _PurchaseFormPageState extends State<PurchaseFormPage>{
  List<Map<String,dynamic>> products=[],suppliers=[];int? productId,supplierId;final price=TextEditingController(),quantity=TextEditingController(text:'1'),notes=TextEditingController();DateTime date=DateTime.now();bool saving=false;
  @override void initState(){super.initState();productId=widget.productId;load();}
  Future<void> load()async{final a=await AppDb.instance.products(),b=await AppDb.instance.suppliers();if(mounted)setState(()=>{products=a,suppliers=b});}
  Future<void> save()async{
    final v=double.tryParse(price.text.replaceAll('.','').replaceAll(',','.'));final qty=double.tryParse(quantity.text.replaceAll(',','.'));
    if(productId==null||supplierId==null||v==null||v<=0||qty==null||qty<=0){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Preencha produto, fornecedor, preço e quantidade corretamente.')));return;}
    setState(()=>saving=true);
    await AppDb.instance.addPurchase({'product_id':productId,'supplier_id':supplierId,'unit_price':v,'quantity':qty,'purchased_at':date.toIso8601String(),'notes':notes.text});
    if(mounted)Navigator.pop(context);
  }
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Registrar compra')),body:ListView(padding:const EdgeInsets.all(20),children:[
    const Text('REGISTRO DE COMPRA',style:TextStyle(color:blue,fontSize:11,fontWeight:FontWeight.bold,letterSpacing:1)),
    const SizedBox(height:14),
    DropdownButtonFormField<int>(value:productId,decoration:const InputDecoration(labelText:'Produto'),items:products.map((e)=>DropdownMenuItem(value:e['id'] as int,child:Text(e['name']))).toList(),onChanged:(v)=>setState(()=>productId=v)),
    const SizedBox(height:12),
    DropdownButtonFormField<int>(value:supplierId,decoration:const InputDecoration(labelText:'Fornecedor'),items:suppliers.map((e)=>DropdownMenuItem(value:e['id'] as int,child:Text(e['name']))).toList(),onChanged:(v)=>setState(()=>supplierId=v)),
    const SizedBox(height:12),_field(price,'Preço unitário (R\$)',type:const TextInputType.numberWithOptions(decimal:true)),_field(quantity,'Quantidade',type:const TextInputType.numberWithOptions(decimal:true)),
    Card(child:ListTile(leading:const Icon(Icons.calendar_month,color:blue),title:const Text('Data da compra'),subtitle:Text(dateFmt.format(date)),trailing:const Icon(Icons.edit_calendar),onTap:()async{final d=await showDatePicker(context:context,initialDate:date,firstDate:DateTime(2000),lastDate:DateTime(2100),locale:const Locale('pt','BR'));if(d!=null)setState(()=>date=d);})),
    _field(notes,'Observações',max:3),const SizedBox(height:16),
    if(products.isEmpty||suppliers.isEmpty)const Text('Cadastre ao menos um produto e um fornecedor antes de registrar uma compra.',style:TextStyle(color:Colors.red)),
    FilledButton(onPressed:saving?null:save,style:FilledButton.styleFrom(backgroundColor:navy,padding:const EdgeInsets.all(16)),child:Text(saving?'Salvando...':'Salvar compra'))
  ]));
}

class PurchasesPage extends StatefulWidget{const PurchasesPage({super.key});@override State<PurchasesPage> createState()=>_PurchasesPageState();}
class _PurchasesPageState extends State<PurchasesPage>{
  List<Map<String,dynamic>> rows=[];@override void initState(){super.initState();load();}
  Future<void> load()async{final r=await AppDb.instance.allPurchases();if(mounted)setState(()=>rows=r);}
  @override Widget build(BuildContext context)=>Column(children:[
    const PageHeader('Compras','Todas as entradas registradas no histórico.'),
    Expanded(child:rows.isEmpty?_empty('Nenhuma compra registrada','Use “Registrar compra” na tela inicial ou no produto.'):ListView.separated(padding:const EdgeInsets.fromLTRB(16,0,16,20),itemCount:rows.length,separatorBuilder:(_,__)=>const SizedBox(height:7),itemBuilder:(c,i){final r=rows[i];return Card(child:ListTile(leading:const CircleAvatar(backgroundColor:bg,child:Icon(Icons.shopping_bag_outlined,color:blue)),title:Text(r['product_name'],style:const TextStyle(fontWeight:FontWeight.bold)),subtitle:Text('${r['supplier_name']} • ${dateFmt.format(DateTime.parse(r['purchased_at']))}\\nQtd. ${r['quantity']}'),isThreeLine:true,trailing:Text(money.format(r['unit_price']),style:const TextStyle(fontWeight:FontWeight.w800,color:navy))));}))
  ]);
}
