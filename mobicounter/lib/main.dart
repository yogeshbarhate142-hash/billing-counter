import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

const apiBase = String.fromEnvironment('MOBICOUNTER_API', defaultValue: 'https://billing-counter-52zf.onrender.com/api/mobile');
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
    final r = await http.get(Uri.parse(apiBase + path), headers: {'Authorization': 'Bearer ' + (token ?? '')}).timeout(const Duration(seconds: 25));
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
    if (mounted) setState(() => loading = false);
  }
  @override Widget build(BuildContext context) => loading ? const Scaffold(body: Center(child: CircularProgressIndicator())) : Api.token == null ? const LoginPage() : const HomePage();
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
    return Scaffold(appBar: AppBar(title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('MobiCounter', style: TextStyle(fontWeight: FontWeight.bold)), Text(business, style: const TextStyle(fontSize: 12, color: Colors.black54))]), actions: [IconButton(onPressed: () async { await Api.logout(); if (mounted) Navigator.pushAndRemoveUntil(context, MaterialPageRoute(builder: (_) => const LoginPage()), (_) => false); }, icon: const Icon(Icons.logout))]),
      body: IndexedStack(index: index, children: pages),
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
  @override void initState() { super.initState(); data = Api.get(widget.endpoint); }
  Future<void> refresh() async { setState(() => data = Api.get(widget.endpoint)); await data; }
  @override Widget build(BuildContext context) => RefreshIndicator(onRefresh: refresh, child: FutureBuilder<dynamic>(future: data, builder: (context, s) {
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
  }));
}

class ErrorView extends StatelessWidget {
  final String error; final Future<void> Function() retry;
  const ErrorView({super.key, required this.error, required this.retry});
  @override Widget build(BuildContext context) => Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.cloud_off, size: 42), const SizedBox(height: 12), Text(error, textAlign: TextAlign.center), const SizedBox(height: 12), OutlinedButton(onPressed: retry, child: const Text('Try again'))])));
}
