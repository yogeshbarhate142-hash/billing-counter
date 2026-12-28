import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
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
    return Scaffold(appBar: AppBar(title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('MobiCounter', style: TextStyle(fontWeight: FontWeight.bold)), Text(business, style: const TextStyle(fontSize: 12, color: Colors.black54))]), actions: [IconButton(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const BarcodeScannerPage())), icon: const Icon(Icons.qr_code_scanner_rounded), tooltip: 'Scan barcode'), IconButton(onPressed: () async { await Api.logout(); if (mounted) Navigator.pushAndRemoveUntil(context, MaterialPageRoute(builder: (_) => const LoginPage()), (_) => false); }, icon: const Icon(Icons.logout))]),
      body: IndexedStack(index: index, children: pages),
      floatingActionButton: index == 1 ? FloatingActionButton.extended(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ProductFormPage())), icon: const Icon(Icons.add), label: const Text('Add product')) : null,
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
      return Card(child: ListTile(leading: CircleAvatar(child: Icon(widget.title == 'Products' ? Icons.inventory_2_outlined : widget.title == 'Customers' ? Icons.person_outline : Icons.receipt_long_outlined)), title: Text(title), subtitle: Text(subtitle), trailing: Text(amount, style: const TextStyle(fontWeight: FontWeight.bold))));
    });
  }))),
  ]);
}



class ProductFormPage extends StatefulWidget {
  const ProductFormPage({super.key});
  @override State<ProductFormPage> createState() => _ProductFormPageState();
}
class _ProductFormPageState extends State<ProductFormPage> {
  final name = TextEditingController(), price = TextEditingController(), stock = TextEditingController(text: '0'), barcode = TextEditingController();
  bool saving = false;
  @override void dispose() { name.dispose(); price.dispose(); stock.dispose(); barcode.dispose(); super.dispose(); }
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
      await Api.post('/products', {'name': name.text.trim(), 'price': double.parse(price.text), 'stock': int.parse(stock.text), 'barcode': barcode.text.trim(), 'unit': 'pcs'});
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
