import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'config.dart';

void main() => runApp(const ListenerApp());

const _indigo = Color(0xFF3730A2);

class ListenerApp extends StatelessWidget {
  const ListenerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MF bKash Listener',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: _indigo),
        scaffoldBackgroundColor: const Color(0xFFF6F6FA),
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  final _secret = TextEditingController();
  bool _savingSecret = false;
  bool _testing = false;
  String? _permStatus;
  List<String> _log = [];
  String _lastForward = '';
  String _forwardCount = '0';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    _secret.text = p.getString('listener_secret') ?? '';
    final st = await Permission.sms.status;
    if (!mounted) return;
    setState(() {
      _log = p.getStringList('listener_log') ?? [];
      _lastForward = p.getString('listener_last') ?? '';
      _forwardCount = p.getString('listener_count') ?? '0';
      _permStatus = st.isGranted ? 'SMS Permission দেওয়া আছে ✓' : 'SMS Permission দেওয়া হয়নি';
    });
  }

  Future<void> _addLog(String line) async {
    final now = TimeOfDay.now();
    final entry =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')} — $line';
    final p = await SharedPreferences.getInstance();
    final list = [entry, ..._log].take(20).toList();
    await p.setStringList('listener_log', list);
    if (!mounted) return;
    setState(() => _log = list);
  }

  Future<void> _saveSecret() async {
    setState(() => _savingSecret = true);
    final p = await SharedPreferences.getInstance();
    await p.setString('listener_secret', _secret.text.trim());
    if (!mounted) return;
    setState(() => _savingSecret = false);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('সিক্রেট সেভ হয়েছে')),
    );
  }

  Future<void> _askPermission() async {
    final st = await Permission.sms.request();
    if (!mounted) return;
    setState(() {
      _permStatus =
          st.isGranted ? 'SMS Permission দেওয়া আছে ✓' : 'SMS Permission দেওয়া হয়নি';
    });
    if (!st.isGranted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Permission লাগবে: Settings → Apps → MF bKash Listener → Permissions → SMS → Allow'),
        ),
      );
    }
  }

  Future<void> _sendTest() async {
    final secret = _secret.text.trim();
    if (secret.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('আগে সিক্রেট বসিয়ে সেভ করুন')),
      );
      return;
    }
    setState(() => _testing = true);
    try {
      final r = await http
          .post(
            Uri.parse(listenerEndpoint),
            headers: {
              'Content-Type': 'application/json',
              'x-listener-secret': secret,
            },
            body: jsonEncode({
              'sender': 'bKash',
              'body':
                  'You have received Tk 10.00 from 01700000000. Fee Tk 0.00. Balance Tk 10.00. TrxID TEST1234 at 01/01/2027 10:00',
              'received_at': DateTime.now().toUtc().toIso8601String(),
            }),
          )
          .timeout(const Duration(seconds: 20));
      if (r.statusCode == 200) {
        await _addLog('টেস্ট SMS পাঠানো হয়েছে — সার্ভার গ্রহণ করেছে ✓');
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('টেস্ট সফল — সার্ভার পথ ঠিক আছে ✓')),
        );
      } else {
        await _addLog('টেস্ট ব্যর্থ — HTTP ${r.statusCode} (সিক্রেট মিলছে তো?)');
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('টেস্ট ব্যর্থ — HTTP ${r.statusCode}')),
        );
      }
    } catch (_) {
      await _addLog('টেস্ট ব্যর্থ — ইন্টারনেট সংযোগ পাওয়া যায়নি');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('টেস্ট ব্যর্থ — ইন্টারনেট দেখুন')),
      );
    }
    if (!mounted) return;
    setState(() => _testing = false);
  }

  @override
  void dispose() {
    _secret.dispose();
    super.dispose();
  }

  Widget _card({required String title, required List<Widget> children}) {
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            ...children,
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('MF bKash Listener'),
        backgroundColor: _indigo,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _card(title: 'সার্ভিসের অবস্থা', children: [
            const Row(
              children: [
                Icon(Icons.check_circle, color: Colors.green),
                SizedBox(width: 8),
                Text('সার্ভিস চালু আছে',
                    style: TextStyle(fontWeight: FontWeight.w600)),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'বিকাশের কনফার্মেশন SMS এলেই এই অ্যাপ নিজে নিজে সার্ভারে '
              'পাঠিয়ে দেয় — অ্যাপ খোলা রাখতে হয় না, ব্যাকগ্রাউন্ডেই কাজ করে। '
              'সার্ভার TrxID, পরিমাণ আর নম্বর মিলিয়ে রিচার্জ অনুরোধ '
              'অটো সম্পন্ন করে ক্রেডিট যোগ করে দেয়।',
              style: TextStyle(color: Colors.black54),
            ),
          ]),
          _card(title: 'ফরওয়ার্ডের হিসাব', children: [
            Row(
              children: [
                Expanded(
                  child: Text('মোট ফরওয়ার্ড চেষ্টা: $_forwardCount বার',
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
                IconButton(
                  onPressed: _load,
                  icon: const Icon(Icons.refresh),
                  tooltip: 'রিফ্রেশ',
                ),
              ],
            ),
            if (_lastForward.isNotEmpty)
              Text('সর্বশেষ: $_lastForward',
                  style: const TextStyle(color: Colors.black54))
            else
              const Text(
                'এখনো কোনো বিকাশ SMS ফরওয়ার্ড হয়নি। বিকাশে টাকা এলে '
                'এখানে সময়সহ ফলাফল দেখাবে — সফল হলে "সফল ✓", সমস্যা হলে '
                'কারণটা লেখা থাকবে।',
                style: TextStyle(color: Colors.black54),
              ),
          ]),
          _card(title: 'Listener সিক্রেট', children: [
            TextField(
              controller: _secret,
              obscureText: true,
              decoration: InputDecoration(
                labelText: 'সিক্রেট',
                hintText: 'Supabase-এর BKASH_LISTENER_SECRET হুবহু বসান',
                filled: true,
                fillColor: const Color(0xFFF7F7FB),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _savingSecret ? null : _saveSecret,
                style: FilledButton.styleFrom(backgroundColor: _indigo),
                child: _savingSecret
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : const Text('সিক্রেট সেভ করুন'),
              ),
            ),
          ]),
          _card(title: 'SMS Permission', children: [
            Text(_permStatus ?? '…',
                style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: _askPermission,
                child: const Text('SMS Permission দিন'),
              ),
            ),
          ]),
          _card(title: 'সার্ভার ঠিকানা', children: [
            const SelectableText(listenerEndpoint,
                style: TextStyle(fontSize: 13, color: Colors.black54)),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonal(
                onPressed: _testing ? null : _sendTest,
                child: _testing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('টেস্ট পাঠান'),
              ),
            ),
            const Text(
              'টেস্ট বাটন একটা নকল বিকাশ SMS পাঠায় — সার্ভার গ্রহণ করলে '
              'বুঝবেন সিক্রেট আর সার্ভার পথ ঠিক আছে। (এতে কোনো ক্রেডিট যোগ হবে না।)',
              style: TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ]),
          _card(title: 'শেষ কার্যকলাপ', children: [
            if (_log.isEmpty)
              const Text('এখনো কিছু হয়নি।',
                  style: TextStyle(color: Colors.black54))
            else
              for (final line in _log)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(line, style: const TextStyle(fontSize: 13)),
                ),
          ]),
          _card(title: 'নির্দেশনা', children: const [
            Text(
              '• এই অ্যাপটি যে ফোনে বিকাশ নম্বরটি আছে সেই ফোনে ইনস্টল করুন।\n'
              '• SMS Permission দিন — না হলে SMS ফরওয়ার্ড হবে না।\n'
              '• অ্যাপটি আনইনস্টল করবেন না — আনইনস্টল করলে অটো-যাচাই বন্ধ হয়ে যাবে।\n'
              '• ফোনের Settings → Battery-তে এই অ্যাপকে Unrestricted করে দিন, '
              'যাতে সিস্টেম ব্যাকগ্রাউন্ডে অ্যাপটি বন্ধ করে না দেয়।',
              style: TextStyle(color: Colors.black54, height: 1.5),
            ),
          ]),
        ],
      ),
    );
  }
}
