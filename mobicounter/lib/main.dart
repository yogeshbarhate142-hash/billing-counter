import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'local_store.dart';

const apiBase = String.fromEnvironment('MOBICOUNTER_API', defaultValue: 'https://mobicounter-staging.onrender.com/api/mobile');
void main() => runApp(const MobiCounterApp());

class MobiCounterApp extends StatelessWidget {
  const MobiCounterApp({super.key});
  @override Widget build(BuildContext context) => MaterialApp(
    title: 'MobiCounter', debugShowCheckedModeBanner: false,
    theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2563EB)), useMaterial3: true),
    home: const Gate());
}

class Api {
  static String? token;
  static Future<dynamic> get(String path) async {
    final key = 'GET:' + path;
    try {
      final r = await http.get(Uri.parse(apiBase + path), headers: {'Authorization': 'Bearer ' + (token ?? '')}).timeout(const Duration(seconds: 12));
      final body = jsonDecode(r.body);
      if (r.statusCode >= 400) throw Exception(body['error'] ?? 'Request failed');
      await LocalStore.instance.saveCache(key, body);
      return body;
    } catch (_) {
      final cached = await LocalStore.instance.readCache(key);
      if (cached != null) return cached;
      rethrow;
    }
  }
  static Future<dynamic> post(String path, Map<String, dynamic> payload) async {
    final r = await http.post(Uri.parse(apiBase + path), headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer ' + (token ?? '')}, body: jsonEncode(payload)).timeout(const Duration(seconds: 20));
    final body = jsonDecode(r.body);
    if (r.statusCode >= 400) throw Exception(body['error'] ?? 'Request failed');
    return body;
  }
  static Future<void> login(String email, String password) async {
    final r = await http.post(Uri.parse(apiBase + '/login'), headers: {'Content-Type': 'application/json'}, body: jsonEncode({'email': email, 'password': password})).timeout(const Duration(seconds: 25));
    final body = jsonDecode(r.body);
    if (r.statusCode >= 400) throw Exception(body['error'] ?? 'Login failed');
    token = body['token'];
    final p = await SharedPreferences.getInstance();
    await p.setString('mobicounter_token', token!);
    await p.setString('mobicounter_business', body['user']['business'] ?? 'My Business');
  }
  static Future<void> logout() async {
    try { await http.post(Uri.parse(apiBase + '/logout'), headers: {'Authorization': 'Bearer ' + (token ?? '')}); } catch (_) {}
    token = null;
    final p = await SharedPreferences.getInstance();
    await p.remove('mobicounter_token'); await p.remove('mobicounter_business');
  }
}

class Gate extends StatefulWidget { const Gate({super.key}); @override State<Gate> createState() => _GateState(); }
class _GateState extends State<Gate> {
  bool loading = true;
  @override void initState() { super.initState(); restore(); }
  Future<void> restore() async {
    final p = await SharedPreferences.getInstance(); Api.token = p.getString('mobicounter_token');
    if (Api.token != null) { try { await Api.get('/dashboard'); } catch (_) { Api.token = null; await p.remove('mobicounter_token'); } }
    await Future<void>.delayed(const Duration(milliseconds: 1900));
    if (mounted) setState(() => loading = false);
  }
  @override Widget build(BuildContext context) => loading ? const BrandSplash() : Api.token == null ? const LoginPage() : const HomePage();
}


class BrandSplash extends StatefulWidget {
  const BrandSplash({super.key});
  @override State<BrandSplash> createState() => _BrandSplashState();
}
class _BrandSplashState extends State<BrandSplash> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500))..forward();
  @override void dispose() { _controller.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) {
    final scale = CurvedAnimation(parent: _controller, curve: Curves.elasticOut);
    final fade = CurvedAnimation(parent: _controller, curve: Curves.easeOut);
    return Scaffold(
      backgroundColor: const Color(0xFF07152E),
      body: Stack(children: [
        Positioned(top: -110, right: -70, child: Container(width: 300, height: 300, decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0xFF2563EB).withOpacity(.18)))),
        Positioned(bottom: -130, left: -80, child: Container(width: 320, height: 320, decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0xFF16B8A6).withOpacity(.12)))),
        Center(child: FadeTransition(opacity: fade, child: ScaleTransition(scale: scale, child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 104, height: 104, decoration: BoxDecoration(borderRadius: BorderRadius.circular(30), gradient: const LinearGradient(colors: [Color(0xFF3B82F6), Color(0xFF14B8A6)]), boxShadow: [BoxShadow(color: const Color(0xFF3B82F6).withOpacity(.35), blurRadius: 35, spreadRadius: 3)]), child: const Icon(Icons.point_of_sale_rounded, color: Colors.white, size: 56)),
          const SizedBox(height: 26),
          const Text('MobiCounter', style: TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.w800, letterSpacing: .4)),
          const SizedBox(height: 8),
          const Text('BARHATE LABS', style: TextStyle(color: Color(0xFF67E8F9), letterSpacing: 4, fontSize: 12, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          const Text('by Yogesh Barhate', style: TextStyle(color: Colors.white70, fontSize: 14)),
          const SizedBox(height: 38),
          const SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white70)),
        ]))))
      ]),
    );
  }
}

class LoginPage extends StatefulWidget { const LoginPage({super.key}); @override State<LoginPage> createState() => _LoginPageState(); }
class _LoginPageState extends State<LoginPage> {
  final email = TextEditingController(), password = TextEditingController();
  bool busy = false, obscure = true; String? error;
  Future<void> submit() async {
    setState(() { busy = true; error = null; });
    try { await Api.login(email.text.trim(), password.text); if (mounted) Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const HomePage())); }
    catch (e) { if (mounted) setState(() => error = e.toString().replaceFirst('Exception: ', '')); }
    finally { if (mounted) setState(() => busy = false); }
  }
  @override void dispose() { email.dispose(); password.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) => Scaffold(body: SafeArea(child: Center(child: SingleChildScrollView(padding: const EdgeInsets.all(24), child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    Container(height: 76, width: 76, decoration: BoxDecoration(color: const Color(0xFF2563EB), borderRadius: BorderRadius.circular(22)), child: const Icon(Icons.point_of_sale, color: Colors.white, size: 42)),
    const SizedBox(height: 22), const Text('MobiCounter', style: TextStyle(fontSize: 30, fontWeight: FontWeight.bold)),
    const Text('Smart Billing. Simple Business.', style: TextStyle(color: Colors.black54)), const SizedBox(height: 32),
    TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email', prefixIcon: Icon(Icons.email_outlined), border: OutlineInputBorder())),
    const SizedBox(height: 14), TextField(controller: password, obscureText: obscure, onSubmitted: (_) => submit(), decoration: InputDecoration(labelText: 'Password', prefixIcon: const Icon(Icons.lock_outline), border: const OutlineInputBorder(), suffixIcon: IconButton(icon: Icon(obscure ? Icons.visibility : Icons.visibility_off), onPressed: () => setState(() => obscure = !obscure)))),
    if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: const TextStyle(color: Colors.red))),
    const SizedBox(height: 20), FilledButton(onPressed: busy ? null : submit, child: busy ? const CircularProgressIndicator() : const Text('Sign in')),
    const SizedBox(height: 18), const Text('Use your existing Billing Counter account.', textAlign: TextAlign.center, style: TextStyle(color: Colors.black54)),
    const SizedBox(height: 28), const Text('BY BARHATE LABS', textAlign: TextAlign.center, style: TextStyle(letterSpacing: 2, fontSize: 11, color: Colors.black38))
  ]))))));
}

class HomePage extends StatefulWidget { const HomePage({super.key}); @override State<HomePage> createState() => _HomePageState(); }
class _HomePageState extends State<HomePage> {
  int index = 0; String business = 'My Business';
  @override void initState() { super.initState(); SharedPreferences.getInstance().then((p) { if (mounted) setState(() => business = p.getString('mobicounter_business') ?? business); }); }
  @override Widget build(BuildContext context) {
    final pages = [const DashboardPage(), const RecordsPage(title: 'Products', endpoint: '/products'), const RecordsPage(title: 'Customers', endpoint: '/customers'), const RecordsPage(title: 'Invoices', endpoint: '/invoices')];
    return Scaffold(appBar: AppBar(title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('MobiCounter', style: TextStyle(fontWeight: FontWeight.bold)), Text(business, style: const TextStyle(fontSize: 12, color: Colors.black54))]), actions: [IconButton(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SalesReportsPage())), icon: const Icon(Icons.analytics_outlined), tooltip: 'Sales reports'), IconButton(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const BarcodeScannerPage())), icon: const Icon(Icons.qr_code_scanner_rounded), tooltip: 'Scan barcode'), IconButton(onPressed: () async { await Api.logout(); if (mounted) Navigator.pushAndRemoveUntil(context, MaterialPageRoute(builder: (_) => const LoginPage()), (_) => false); }, icon: const Icon(Icons.logout))]),
      body: IndexedStack(index: index, children: pages),
      floatingActionButton: index == 1 ? FloatingActionButton.extended(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ProductFormPage())), icon: const Icon(Icons.add), label: const Text('Add product')) : index == 3 ? FloatingActionButton.extended(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const InvoiceCheckoutPage())), icon: const Icon(Icons.add_shopping_cart), label: const Text('New bill')) : null,
      bottomNavigationBar: NavigationBar(selectedIndex: index, onDestinationSelected: (v) => setState(() => index = v), destinations: const [
        NavigationDestination(icon: Icon(Icons.dashboard_outlined), label: 'Home'),
        NavigationDestination(icon: Icon(Icons.inventory_2_outlined), label: 'Products'),
        NavigationDestination(icon: Icon(Icons.people_outline), label: 'Customers'),
        NavigationDestination(icon: Icon(Icons.receipt_long_outlined), label: 'Invoices')]));
  }
}

class DashboardPage extends StatefulWidget { const DashboardPage({super.key}); @override State<DashboardPage> createState() => _DashboardPageState(); }
class _DashboardPageState extends State<DashboardPage> {
  late Future<dynamic> data;
  @override void initState() { super.initState(); data = Api.get('/dashboard'); }
  Future<void> refresh() async { setState(() => data = Api.get('/dashboard')); await data; }
  String money(dynamic v) => '₹' + (double.tryParse('$v') ?? 0).toStringAsFixed(2);
  @override Widget build(BuildContext context) => RefreshIndicator(onRefresh: refresh, child: FutureBuilder<dynamic>(future: data, builder: (context, s) {
    if (s.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
    if (s.hasError) return ErrorView(error: s.error.toString(), retry: refresh);
    final d = s.data, t = d['today'];
    final cards = [['Today sales', money(t['sales']), Icons.currency_rupee], ['Collected', money(t['collected']), Icons.payments_outlined], ['Outstanding', money(t['due']), Icons.pending_actions], ['Invoices today', t['invoices'].toString(), Icons.receipt_long_outlined]];
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Business overview', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
      const Text('Your billing activity at a glance.', style: TextStyle(color: Colors.black54)), const SizedBox(height: 18),
      GridView.builder(shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), itemCount: cards.length, gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, childAspectRatio: 1.4, crossAxisSpacing: 12, mainAxisSpacing: 12), itemBuilder: (_, i) => Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Icon(cards[i][2] as IconData, color: const Color(0xFF2563EB)), Text(cards[i][1] as String, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)), Text(cards[i][0] as String, style: const TextStyle(color: Colors.black54, fontSize: 12))])))),
      const SizedBox(height: 14), Card(child: ListTile(title: const Text('Sales this month'), trailing: Text(money(d['month_sales']), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))))
    ]);
  }));
}

class RecordsPage extends StatefulWidget {
  final String title, endpoint; const RecordsPage({super.key, required this.title, required this.endpoint});
  @override State<RecordsPage> createState() => _RecordsPageState();
}
class _RecordsPageState extends State<RecordsPage> {
  late Future<dynamic> data;
  final search = TextEditingController();
  DateTime? selectedDate;
  @override void initState() { super.initState(); data = Api.get(widget.endpoint); }
  @override void dispose() { search.dispose(); super.dispose(); }
  String get requestPath {
    final params = <String>[];
    if (search.text.trim().isNotEmpty && (widget.title == "Products" || widget.title == "Customers")) {
      params.add("q=" + Uri.encodeQueryComponent(search.text.trim()));
    }
    if (selectedDate != null && widget.title == "Invoices") {
      final d = selectedDate!;
      params.add("date=${d.year.toString().padLeft(4, "0")}-${d.month.toString().padLeft(2, "0")}-${d.day.toString().padLeft(2, "0")}");
    }
    return widget.endpoint + (params.isEmpty ? "" : "?" + params.join("&"));
  }
  Future<void> refresh() async { setState(() => data = Api.get(requestPath)); await data; }
  Future<void> chooseDate() async {
    final picked = await showDatePicker(context: context, initialDate: selectedDate ?? DateTime.now(), firstDate: DateTime(2020), lastDate: DateTime.now());
    if (picked != null) { setState(() { selectedDate = picked; data = Api.get(requestPath); }); }
  }
  @override Widget build(BuildContext context) => Column(children: [
    if (widget.title == "Products" || widget.title == "Customers")
      Padding(padding: const EdgeInsets.fromLTRB(12, 12, 12, 4), child: TextField(controller: search, onChanged: (_) => refresh(), decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: widget.title == "Products" ? "Search product name or barcode" : "Search customer name or phone", border: const OutlineInputBorder(), suffixIcon: IconButton(icon: const Icon(Icons.clear), onPressed: () { search.clear(); refresh(); })))),
    if (widget.title == "Invoices")
      Padding(padding: const EdgeInsets.fromLTRB(12, 12, 12, 4), child: Row(children: [Expanded(child: Text(selectedDate == null ? "All sales" : "Sales on ${selectedDate!.day}/${selectedDate!.month}/${selectedDate!.year}")), OutlinedButton.icon(onPressed: chooseDate, icon: const Icon(Icons.calendar_month), label: const Text("Choose date")), if (selectedDate != null) IconButton(onPressed: () { setState(() { selectedDate = null; data = Api.get(requestPath); }); }, icon: const Icon(Icons.clear))])),
    Expanded(child: RefreshIndicator(onRefresh: refresh, child: FutureBuilder<dynamic>(future: data, builder: (context, s) {
    if (s.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
    if (s.hasError) return ErrorView(error: s.error.toString(), retry: refresh);
    final items = s.data as List;
    if (items.isEmpty) return ListView(children: [const SizedBox(height: 130), Text('No ' + widget.title.toLowerCase() + ' yet', textAlign: TextAlign.center, style: const TextStyle(color: Colors.black54))]);
    return ListView.separated(padding: const EdgeInsets.all(12), itemCount: items.length, separatorBuilder: (_, __) => const SizedBox(height: 6), itemBuilder: (_, i) {
      final m = Map<String, dynamic>.from(items[i]);
      String title, subtitle, amount = '';
      if (widget.title == 'Products') { title = m['name'] ?? 'Product'; subtitle = 'Stock: ' + m['stock'].toString() + ' ' + (m['unit'] ?? 'pcs'); amount = '₹' + m['price'].toString(); }
      else if (widget.title == 'Customers') { title = m['name'] ?? 'Customer'; subtitle = m['phone'] ?? m['email'] ?? 'Customer'; }
      else { title = m['invoice_no'] ?? 'Invoice'; subtitle = (m['customer'] ?? 'Walk-in').toString() + ' • ' + (m['status'] ?? '').toString(); amount = '₹' + m['total'].toString(); }
      return Card(child: ListTile(onTap: widget.title == 'Invoices' ? () => Navigator.push(context, MaterialPageRoute(builder: (_) => InvoiceDetailPage(invoiceId: m['id'] as int, invoiceNo: title))) : null, leading: CircleAvatar(child: Icon(widget.title == 'Products' ? Icons.inventory_2_outlined : widget.title == 'Customers' ? Icons.person_outline : Icons.receipt_long_outlined)), title: Text(title), subtitle: Text(subtitle), trailing: Text(amount, style: const TextStyle(fontWeight: FontWeight.bold))));
    });
  }))),
  ]);
}



class ProductFormPage extends StatefulWidget {
  const ProductFormPage({super.key});
  @override State<ProductFormPage> createState() => _ProductFormPageState();
}
class _ProductFormPageState extends State<ProductFormPage> {
  final name = TextEditingController(), cost = TextEditingController(text: '0'), price = TextEditingController(), stock = TextEditingController(text: '0'), barcode = TextEditingController();
  bool saving = false;
  @override void dispose() { name.dispose(); cost.dispose(); price.dispose(); stock.dispose(); barcode.dispose(); super.dispose(); }
  Future<void> scan() async {
    final code = await Navigator.push<String>(context, MaterialPageRoute(builder: (_) => const BarcodeScannerPage()));
    if (code != null && mounted) setState(() => barcode.text = code);
  }
  Future<void> save() async {
    if (name.text.trim().isEmpty || double.tryParse(price.text) == null || int.tryParse(stock.text) == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter product name, valid price and stock.'))); return;
    }
    setState(() => saving = true);
    try {
      await Api.post('/products', {'name': name.text.trim(), 'price': double.parse(price.text), 'purchase_price': double.tryParse(cost.text) ?? 0, 'stock': int.parse(stock.text), 'barcode': barcode.text.trim(), 'unit': 'pcs'});
      if (mounted) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Product saved.'))); Navigator.pop(context, true); }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
    } finally { if (mounted) setState(() => saving = false); }
  }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Add inventory item')),
    body: ListView(padding: const EdgeInsets.all(18), children: [
      TextField(controller: name, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Product name', border: OutlineInputBorder(), prefixIcon: Icon(Icons.inventory_2_outlined))),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: TextField(controller: cost, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Purchase cost (₹)', border: OutlineInputBorder()))),
        const SizedBox(width: 10),
        Expanded(child: TextField(controller: price, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Selling price (₹)', border: OutlineInputBorder()))),
        const SizedBox(width: 10),
        Expanded(child: TextField(controller: stock, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Opening stock', border: OutlineInputBorder()))),
      ]),
      const SizedBox(height: 12),
      TextField(controller: barcode, decoration: InputDecoration(labelText: 'Barcode (optional)', border: const OutlineInputBorder(), suffixIcon: IconButton(onPressed: scan, icon: const Icon(Icons.qr_code_scanner), tooltip: 'Scan with camera'))),
      const SizedBox(height: 22),
      FilledButton.icon(onPressed: saving ? null : save, icon: const Icon(Icons.save_outlined), label: Text(saving ? 'Saving…' : 'Save product')),
      const SizedBox(height: 10),
      const Text('Tip: most USB barcode scanners work as a keyboard. Tap the barcode field and scan; the code is typed automatically.', style: TextStyle(color: Colors.black54)),
    ]),
  );
}

class BarcodeScannerPage extends StatefulWidget {
  const BarcodeScannerPage({super.key});
  @override State<BarcodeScannerPage> createState() => _BarcodeScannerPageState();
}
class _BarcodeScannerPageState extends State<BarcodeScannerPage> {
  bool _sent = false;
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Scan product barcode')),
    body: Stack(children: [
      MobileScanner(
        onDetect: (capture) {
          if (_sent) return;
          final code = capture.barcodes.firstOrNull?.rawValue;
          if (code == null || code.isEmpty) return;
          _sent = true;
          Navigator.pop(context, code);
        },
      ),
      Align(alignment: Alignment.bottomCenter, child: Container(
        margin: const EdgeInsets.all(22), padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Colors.black.withOpacity(.72), borderRadius: BorderRadius.circular(16)),
        child: const Text('Point the camera at a product barcode. USB scanners that type like a keyboard can also enter codes in product fields.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white)),
      ))
    ]),
  );
}

class ErrorView extends StatelessWidget {
  final String error; final Future<void> Function() retry;
  const ErrorView({super.key, required this.error, required this.retry});
  @override Widget build(BuildContext context) => Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.cloud_off, size: 42), const SizedBox(height: 12), Text(error, textAlign: TextAlign.center), const SizedBox(height: 12), OutlinedButton(onPressed: retry, child: const Text('Try again'))])));
}


class InvoiceCheckoutPage extends StatefulWidget {
  const InvoiceCheckoutPage({super.key});
  @override State<InvoiceCheckoutPage> createState() => _InvoiceCheckoutPageState();
}

class _InvoiceCheckoutPageState extends State<InvoiceCheckoutPage> {
  final search = TextEditingController();
  final received = TextEditingController(text: '0');
  final scanner = MobileScannerController(detectionSpeed: DetectionSpeed.normal);
  final List<Map<String, dynamic>> cart = [];
  final Map<String, DateTime> recentScans = {};
  List<dynamic> results = [];
  bool searching = false, saving = false;
  String paymentMethod = 'Cash';
  String? scanMessage;

  @override void dispose() {
    search.dispose(); received.dispose(); scanner.dispose(); super.dispose();
  }

  double get subtotal => cart.fold(0, (v, p) => v + (double.tryParse('${p['price']}') ?? 0) * (double.tryParse('${p['qty']}') ?? 0));
  double get amountReceived => double.tryParse(received.text) ?? 0;
  double get balance => subtotal - amountReceived;

  Future<void> findProducts(String q) async {
    if (q.trim().isEmpty) { if (mounted) setState(() => results = []); return; }
    setState(() => searching = true);
    try {
      final data = await Api.get('/products?q=${Uri.encodeQueryComponent(q.trim())}');
      if (mounted) setState(() => results = data as List);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Product search failed: $e')));
    } finally { if (mounted) setState(() => searching = false); }
  }

  void addProduct(Map<String, dynamic> product, {bool scanned = false}) {
    final id = product['id'];
    final index = cart.indexWhere((p) => p['id'] == id);
    setState(() {
      if (index >= 0) {
        cart[index]['qty'] = (double.tryParse('${cart[index]['qty']}') ?? 0) + 1;
      } else {
        cart.add({...product, 'qty': 1.0});
      }
      results = [];
      search.clear();
      scanMessage = scanned ? '✓ ${product['name']} added' : null;
    });
    if (scanned) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('✓ ${product['name']} added to bill'),
        backgroundColor: Colors.green,
        duration: const Duration(milliseconds: 1100),
      ));
    }
  }

  Future<void> onBarcode(String code) async {
    final now = DateTime.now();
    final last = recentScans[code];
    if (last != null && now.difference(last) < const Duration(seconds: 2)) return;
    recentScans[code] = now;
    try {
      final data = await Api.get('/products?q=${Uri.encodeQueryComponent(code)}') as List;
      final matches = data.where((p) => (p['barcode'] ?? '').toString() == code).toList();
      if (matches.isEmpty) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No product found for barcode $code')));
        return;
      }
      if (mounted) addProduct(Map<String, dynamic>.from(matches.first), scanned: true);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Barcode lookup failed: $e')));
    }
  }

  Future<void> submitInvoice() async {
    if (cart.isEmpty) return;
    if (amountReceived < 0 || amountReceived > subtotal) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Received amount must be between ₹0 and the bill total.')));
      return;
    }
    if (paymentMethod == 'UPI') {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('UPI confirmation is not connected yet. No payment has been marked successful.')));
      return;
    }
    setState(() => saving = true);
    try {
      final result = await Api.post('/invoices', {
        'items': cart.map((p) => {'product_id': p['id'], 'qty': p['qty']}).toList(),
        'amount_paid': amountReceived,
        'payment_method': paymentMethod,
      });
      if (!mounted) return;
      await scanner.stop();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Bill ${result['invoice_no']} saved. Balance: ₹${(result['balance'] as num).toStringAsFixed(2)}')));
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
    } finally { if (mounted) setState(() => saving = false); }
  }

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('New bill')),
    body: Column(children: [
      SizedBox(height: 178, child: Stack(children: [
        MobileScanner(controller: scanner, onDetect: (capture) {
          final code = capture.barcodes.firstOrNull?.rawValue;
          if (code != null && code.isNotEmpty) onBarcode(code);
        }),
        Positioned(left: 12, right: 12, bottom: 10, child: Container(
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(color: Colors.black.withOpacity(.68), borderRadius: BorderRadius.circular(10)),
          child: const Text('Camera scanner is active. Point at a product barcode.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white)),
        )),
      ])),
      Padding(padding: const EdgeInsets.all(10), child: TextField(
        controller: search, onChanged: findProducts,
        decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: 'Search product name or barcode', border: const OutlineInputBorder(), suffixIcon: searching ? const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))) : null),
      )),
      if (results.isNotEmpty) SizedBox(height: 120, child: ListView.builder(itemCount: results.length, itemBuilder: (_, i) {
        final p = Map<String, dynamic>.from(results[i]);
        return ListTile(dense: true, title: Text(p['name'] ?? 'Product'), subtitle: Text('Stock: ${p['stock']}'), trailing: Text('₹${p['price']}'), onTap: () => addProduct(p));
      })),
      Expanded(child: cart.isEmpty ? const Center(child: Text('Scan or search for products to start a bill.')) : ListView.builder(
        itemCount: cart.length, itemBuilder: (_, i) {
          final p = cart[i];
          final qty = double.tryParse('${p['qty']}') ?? 1;
          final price = double.tryParse('${p['price']}') ?? 0;
          return Card(margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 4), child: ListTile(
            title: Text(p['name'] ?? 'Product'),
            subtitle: Text('₹${price.toStringAsFixed(2)} each • Total ₹${(price * qty).toStringAsFixed(2)}'),
            leading: IconButton(icon: const Icon(Icons.remove_circle_outline), onPressed: () => setState(() { if (qty <= 1) { cart.removeAt(i); } else { cart[i]['qty'] = qty - 1; } })),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(qty.toStringAsFixed(qty == qty.roundToDouble() ? 0 : 2)),
              IconButton(icon: const Icon(Icons.add_circle_outline), onPressed: () => setState(() => cart[i]['qty'] = qty + 1)),
              IconButton(icon: const Icon(Icons.delete_outline, color: Colors.red), onPressed: () => setState(() => cart.removeAt(i))),
            ]),
          ));
        },
      )),
      SafeArea(top: false, child: Container(
        padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface, boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 8)]),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('Bill total'), Text('₹${subtotal.toStringAsFixed(2)}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold))]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: TextField(controller: received, keyboardType: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Amount received (₹)', border: OutlineInputBorder(), isDense: true))),
            const SizedBox(width: 8),
            Expanded(child: DropdownButtonFormField<String>(value: paymentMethod, decoration: const InputDecoration(labelText: 'Payment', border: OutlineInputBorder(), isDense: true), items: const [DropdownMenuItem(value: 'Cash', child: Text('Cash')), DropdownMenuItem(value: 'UPI', child: Text('UPI (not active)'))], onChanged: (v) => setState(() => paymentMethod = v ?? 'Cash'))),
          ]),
          const SizedBox(height: 6),
          Text('Remaining: ₹${balance.toStringAsFixed(2)}', textAlign: TextAlign.end),
          const SizedBox(height: 8),
          FilledButton.icon(onPressed: saving || cart.isEmpty ? null : submitInvoice, icon: const Icon(Icons.receipt_long), label: Text(saving ? 'Saving bill…' : 'Save cash bill')),
        ]),
      )),
    ]),
  );
}


class SalesReportsPage extends StatefulWidget {
  const SalesReportsPage({super.key});
  @override State<SalesReportsPage> createState() => _SalesReportsPageState();
}
class _SalesReportsPageState extends State<SalesReportsPage> {
  String period = 'day';
  late Future<dynamic> report;
  @override void initState() { super.initState(); report = Api.get('/reports?period=day'); }
  void change(String value) { setState(() { period = value; report = Api.get('/reports?period=$value'); }); }
  String money(dynamic v) => '₹${(double.tryParse('$v') ?? 0).toStringAsFixed(2)}';
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Sales reports')),
    body: Column(children: [
      Padding(padding: const EdgeInsets.all(12), child: SegmentedButton<String>(
        segments: const [
          ButtonSegment(value: 'day', label: Text('Daily'), icon: Icon(Icons.today)),
          ButtonSegment(value: 'week', label: Text('Weekly'), icon: Icon(Icons.date_range)),
          ButtonSegment(value: 'month', label: Text('Monthly'), icon: Icon(Icons.calendar_month)),
        ],
        selected: {period}, onSelectionChanged: (v) => change(v.first),
      )),
      Expanded(child: FutureBuilder<dynamic>(future: report, builder: (context, s) {
        if (s.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
        if (s.hasError) return ErrorView(error: s.error.toString(), retry: () async { change(period); });
        final rows = (s.data['rows'] as List?) ?? [];
        if (rows.isEmpty) return const Center(child: Text('No sales recorded for this period.'));
        return ListView.separated(padding: const EdgeInsets.all(12), itemCount: rows.length, separatorBuilder: (_, __) => const SizedBox(height: 6), itemBuilder: (_, i) {
          final row = rows[i];
          return Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${row['period']}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 8),
            Wrap(spacing: 18, runSpacing: 8, children: [
              Text('Sales: ${money(row['sales'])}'),
              Text('Collected: ${money(row['collected'])}'),
              Text('Due: ${money(row['due'])}'),
              Text('Bills: ${row['invoices']}'),
            ]),
          ])));
        });
      })),
    ]),
  );
}


class InvoiceDetailPage extends StatefulWidget {
  final int invoiceId;
  final String invoiceNo;
  const InvoiceDetailPage({super.key, required this.invoiceId, required this.invoiceNo});
  @override State<InvoiceDetailPage> createState() => _InvoiceDetailPageState();
}

class _InvoiceDetailPageState extends State<InvoiceDetailPage> {
  late Future<dynamic> detail;
  bool busy = false;
  @override void initState() { super.initState(); detail = Api.get('/invoices/\${widget.invoiceId}'); }
  Future<void> reload() async { setState(() => detail = Api.get('/invoices/\${widget.invoiceId}')); await detail; }
  double num(dynamic v) => double.tryParse('$v') ?? 0;
  String money(dynamic v) => '₹\${num(v).toStringAsFixed(2)}';

  Future<void> recordPayment(dynamic invoice) async {
    final amount = TextEditingController(text: (num(invoice['total']) - num(invoice['paid'])).toStringAsFixed(2));
    final reference = TextEditingController();
    String method = 'Cash';
    final remaining = num(invoice['total']) - num(invoice['paid']);
    final result = await showDialog<Map<String, dynamic>>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setDialog) => AlertDialog(
      title: const Text('Record payment'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('Balance due: \${money(remaining)}'),
        TextField(controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Amount received')),
        DropdownButtonFormField<String>(initialValue: method, decoration: const InputDecoration(labelText: 'Payment method'), items: const [DropdownMenuItem(value: 'Cash', child: Text('Cash')), DropdownMenuItem(value: 'UPI', child: Text('UPI')), DropdownMenuItem(value: 'Bank', child: Text('Bank / other'))], onChanged: (v) => setDialog(() => method = v ?? 'Cash')),
        TextField(controller: reference, decoration: const InputDecoration(labelText: 'Reference (optional)')),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')), FilledButton(onPressed: () {
        final value = double.tryParse(amount.text);
        if (value == null || value <= 0 || value > remaining) return;
        Navigator.pop(ctx, {'amount': value, 'method': method, 'reference': reference.text.trim()});
      }, child: const Text('Save payment'))],
    )));
    amount.dispose(); reference.dispose();
    if (result == null) return;
    setState(() => busy = true);
    try {
      await Api.post('/invoices/\${widget.invoiceId}/payments', result);
      await reload();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Payment recorded')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Payment failed: $e')));
    } finally { if (mounted) setState(() => busy = false); }
  }

  Future<void> printInvoice(Map<String, dynamic> data) async {
    final inv = Map<String, dynamic>.from(data['invoice']);
    final items = (data['items'] as List).map((x) => Map<String, dynamic>.from(x)).toList();
    final payments = (data['payments'] as List).map((x) => Map<String, dynamic>.from(x)).toList();
    final doc = pw.Document();
    doc.addPage(pw.Page(build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.Text('MobiCounter', style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold)),
      pw.Text('\${inv['invoice_no'] ?? widget.invoiceNo}'),
      pw.Text('Date: \${inv['created_at'] ?? ''}'),
      pw.Text('Customer: \${inv['customer'] ?? 'Walk-in'}'),
      pw.SizedBox(height: 16),
      pw.Table.fromTextArray(headers: ['Item', 'Qty', 'Rate', 'Amount'], data: items.map((x) => [ '\${x['name']}', '\${x['qty']}', money(x['price']), money(x['amount']) ]).toList()),
      pw.SizedBox(height: 12),
      pw.Align(alignment: pw.Alignment.centerRight, child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
        pw.Text('Total: \${money(inv['total'])}'),
        pw.Text('Paid: \${money(inv['paid'])}'),
        pw.Text('Balance: \${money(num(inv['total']) - num(inv['paid']))}', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
      ])),
      pw.SizedBox(height: 12),
      pw.Text('Payment history', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
      ...payments.map((p) => pw.Text('\${p['created_at']} • \${p['method']} • \${money(p['amount'])}')),
      pw.Spacer(),
      pw.Center(child: pw.Text('Thank you for shopping with us')),
    ])));
    await Printing.layoutPdf(onLayout: (_) async => doc.save());
  }

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.invoiceNo), actions: [IconButton(onPressed: () async { final d = await detail; if (mounted) await printInvoice(d); }, icon: const Icon(Icons.print), tooltip: 'Print / save PDF')]),
    body: FutureBuilder<dynamic>(future: detail, builder: (context, s) {
      if (s.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
      if (s.hasError) return ErrorView(error: s.error.toString(), retry: reload);
      final d = s.data as Map<String, dynamic>;
      final inv = Map<String, dynamic>.from(d['invoice']);
      final items = d['items'] as List;
      final payments = d['payments'] as List;
      final total = num(inv['total']), paid = num(inv['paid']), balance = total - paid;
      return ListView(padding: const EdgeInsets.all(16), children: [
        Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(inv['customer'] ?? 'Walk-in customer', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          Text('\${inv['created_at'] ?? ''}'),
          const Divider(),
          _amountRow('Invoice total', money(total)),
          _amountRow('Paid', money(paid)),
          _amountRow('Balance due', money(balance), bold: true),
          const SizedBox(height: 8),
          Chip(label: Text('\${inv['status'] ?? 'Unpaid'}')),
          if (balance > 0) SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: busy ? null : () => recordPayment(inv), icon: const Icon(Icons.payments), label: const Text('Record payment'))),
        ]))),
        const SizedBox(height: 12),
        const Text('Items', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        ...items.map((x) => Card(child: ListTile(title: Text('\${x['name']}'), subtitle: Text('\${x['qty']} × \${money(x['price'])}'), trailing: Text(money(x['amount']))))),
        const SizedBox(height: 12),
        const Text('Payment history', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        if (payments.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('No payments recorded yet.')),
        ...payments.map((p) => Card(child: ListTile(leading: const Icon(Icons.payments_outlined), title: Text('\${p['method']} • \${money(p['amount'])}'), subtitle: Text('\${p['created_at'] ?? ''}\${(p['reference'] ?? '').toString().isEmpty ? '' : ' • \${p['reference']}'}')))),
      ]);
    }),
  );
}

Widget _amountRow(String label, String value, {bool bold = false}) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 4),
  child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
    Text(label, style: TextStyle(fontWeight: bold ? FontWeight.bold : FontWeight.normal)),
    Text(value, style: TextStyle(fontWeight: bold ? FontWeight.bold : FontWeight.normal)),
  ]),
);
