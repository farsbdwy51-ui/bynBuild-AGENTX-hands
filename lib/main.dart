import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

const brand = Color(0xFF0F7B63);
const paper = Color(0xFFF6F5F1);
const ink = Color(0xFF1B1A18);

const phone = MethodChannel('agentx/phone');

const blockedWords = <String>[
  'bank', 'banque', 'wallet', 'instapay', 'fawry', 'paymob',
  'vodafone cash', 'etisalat cash', 'orange cash', 'paypal', 'binance',
];

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const HandsApp());
}

class HandsApp extends StatelessWidget {
  const HandsApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'AGENTX Hands',
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: paper,
        colorScheme: ColorScheme.fromSeed(seedColor: brand),
        appBarTheme: const AppBarTheme(
          backgroundColor: paper,
          foregroundColor: ink,
          elevation: 0,
          centerTitle: true,
        ),
      ),
      builder: (context, child) =>
          Directionality(textDirection: TextDirection.rtl, child: child ?? const SizedBox()),
      home: const HomePage(),
    );
  }
}

class LogItem {
  LogItem(this.text, {this.error = false, this.done = false});
  final String text;
  final bool error;
  final bool done;
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final TextEditingController _cmd = TextEditingController();
  final List<LogItem> _log = [];

  bool _running = false;
  bool _stop = false;
  bool _service = false;
  String _key = '';
  String _base = 'https://generativelanguage.googleapis.com/v1beta/openai/';
  String _model = 'gemini-3.5-flash-lite';
  int _maxSteps = 12;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _cmd.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _key = prefs.getString('key') ?? '';
      _base = prefs.getString('base') ?? _base;
      _model = prefs.getString('model') ?? _model;
      _maxSteps = prefs.getInt('steps') ?? 12;
    });
    await _refreshService();
  }

  Future<void> _refreshService() async {
    bool on = false;
    try {
      on = await phone.invokeMethod<bool>('serviceOn') ?? false;
    } catch (_) {
      on = false;
    }
    if (mounted) setState(() => _service = on);
  }

  void _add(String text, {bool error = false, bool done = false}) {
    if (!mounted) return;
    setState(() => _log.insert(0, LogItem(text, error: error, done: done)));
  }

  Future<void> _openAccessibility() async {
    try {
      await phone.invokeMethod('openSettings');
    } catch (_) {}
  }

  Future<void> _saveSettings() async {
    final keyCtl = TextEditingController(text: _key);
    final baseCtl = TextEditingController(text: _base);
    final modelCtl = TextEditingController(text: _model);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إعدادات الاتصال'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: keyCtl,
                decoration: const InputDecoration(labelText: 'API Key', hintText: 'AIza...'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: baseCtl,
                decoration: const InputDecoration(labelText: 'Base URL'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: modelCtl,
                decoration: const InputDecoration(labelText: 'Model'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ')),
        ],
      ),
    );
    if (ok == true) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('key', keyCtl.text.trim());
      await prefs.setString('base', baseCtl.text.trim());
      await prefs.setString('model', modelCtl.text.trim());
      setState(() {
        _key = keyCtl.text.trim();
        _base = baseCtl.text.trim();
        _model = modelCtl.text.trim();
      });
      _add('تم حفظ الإعدادات');
    }
  }

  String _systemPrompt() {
    return '''أنت وكيل بيتحكم في موبايل أندرويد عن طريق خدمة الوصول (Accessibility).
توصلك حالة الشاشة JSON: package، وnodes كل عنصر فيه i (رقمه) وtext وdesc وclick/edit/scroll/pw وb (الحدود).
تنفّذ أمر المستخدم خطوة واحدة كل مرة، وبعد كل خطوة هتشوف الشاشة الجديدة.
أنواع الأفعال المسموحة فقط:
tap (index), type (index + text), swipe (direction: up/down/left/right), scroll (index + direction), back, home, recents, open_app (package أو app_name), wait, done, ask_user (message).
قواعد صارمة:
- عنصر pw:true ممنوع الكتابة فيه مهما كان الأمر.
- أي شاشة فيها بنك أو دفع أو محفظة أو كلمة مرور: استخدم ask_user وبلاش تنفّذ.
- الحذف أو الشراء أو أي حاجة مش ممكن التراجع عنها: استخدم ask_user الأول.
- لو العنصر مش ظاهر، جرّب scroll أو swipe، أو open_app.
- لو المهمة خلصت أو مش ممكن تكمل، استخدم done أو ask_user.
ردّك JSON فقط بدون أي شرح خارجه بالشكل:
{"thought":"سبب قصير","action":{"type":"tap","index":3},"destructive":false}''';
  }

  Future<Map<String, dynamic>> _ask(
      String command, String screen, List<Map<String, dynamic>> history, int step) async {
    final url = Uri.parse(_base.endsWith('/') ? '${_base}chat/completions' : '$_base/chat/completions');
    final res = await http
        .post(
          url,
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $_key',
          },
          body: jsonEncode({
            'model': _model,
            'temperature': 0.2,
            'messages': [
              {'role': 'system', 'content': _systemPrompt()},
              {
                'role': 'user',
                'content':
                    'أمر المستخدم: $command\nرقم الخطوة: $step من $_maxSteps\nالخطوات السابقة: ${jsonEncode(history)}\nحالة الشاشة:\n$screen',
              },
            ],
          }),
        )
        .timeout(const Duration(seconds: 45));
    if (res.statusCode != 200) {
      final body = res.body;
      throw 'HTTP ${res.statusCode}: ${body.length > 180 ? body.substring(0, 180) : body}';
    }
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final choices = data['choices'] as List<dynamic>;
    final content = choices.first['message']['content'].toString();
    return _extractJson(content);
  }

  Map<String, dynamic> _extractJson(String raw) {
    final start = raw.indexOf('{');
    final end = raw.lastIndexOf('}');
    if (start < 0 || end <= start) throw 'رد غير مفهوم من الموديل';
    return jsonDecode(raw.substring(start, end + 1)) as Map<String, dynamic>;
  }

  Future<String> _screen() async {
    final raw = await phone.invokeMethod<String>('getScreen');
    return raw ?? '{}';
  }

  Future<bool> _perform(Map<String, dynamic> action) async {
    final ok = await phone.invokeMethod<bool>('perform', jsonEncode(action));
    return ok ?? false;
  }

  String _describe(Map<String, dynamic> a) {
    final type = a['type']?.toString() ?? '';
    switch (type) {
      case 'tap':
        return 'دوس على العنصر ${a['index']}';
      case 'type':
        return 'كتابة "${a['text']}" في العنصر ${a['index']}';
      case 'swipe':
        return 'سحب ${a['direction'] ?? 'up'}';
      case 'scroll':
        return 'تمرير ${a['direction'] ?? 'down'}';
      case 'back':
        return 'زر الرجوع';
      case 'home':
        return 'زر الهوم';
      case 'recents':
        return 'التطبيقات المفتوحة';
      case 'open_app':
        return 'فتح تطبيق ${a['app_name'] ?? a['package'] ?? ''}';
      case 'wait':
        return 'استنى لحظة';
      case 'done':
        return 'خلصت المهمة';
      case 'ask_user':
        return 'محتاج قرار منك: ${a['message'] ?? ''}';
      default:
        return 'خطوة ($type)';
    }
  }

  Future<bool> _confirm(String message) async {
    final res = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تأكيد'),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('نفّذ')),
        ],
      ),
    );
    return res ?? false;
  }

  String _pkgOf(String screenJson) {
    try {
      final map = jsonDecode(screenJson) as Map<String, dynamic>;
      return (map['package'] ?? '').toString().toLowerCase();
    } catch (_) {
      return '';
    }
  }

  bool _blockedPackage(String pkg) {
    if (pkg.isEmpty) return false;
    for (final word in blockedWords) {
      if (pkg.contains(word.replaceAll(' ', ''))) return true;
    }
    return false;
  }

  Future<void> _run() async {
    final command = _cmd.text.trim();
    if (command.isEmpty || _running) return;
    if (_key.isEmpty) {
      _add('محتاج تحط مفتاح الـAPI الأول من الإعدادات', error: true);
      return;
    }
    await _refreshService();
    if (!_service) {
      _add('فعّل خدمة الوصول الأول (زرار فوق)', error: true);
      return;
    }
    setState(() {
      _running = true;
      _stop = false;
    });
    _add('أمر جديد: $command');
    final history = <Map<String, dynamic>>[];
    var finished = false;
    try {
      for (var step = 1; step <= _maxSteps; step++) {
        if (_stop) {
          _add('وقفت التنفيذ بطلبك');
          break;
        }
        final screen = await _screen();
        if (_blockedPackage(_pkgOf(screen))) {
          _add('التطبيق اللي قدامي بنك أو دفع. وقفت.', error: true);
          break;
        }
        final decision = await _ask(command, screen, history, step);
        final action = (decision['action'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
        final type = action['type']?.toString() ?? '';
        if (type.isEmpty) {
          _add('رد الموديل ناقص', error: true);
          break;
        }
        if (type == 'done') {
          _add('خلصت: ${decision['thought'] ?? ''}', done: true);
          finished = true;
          break;
        }
        if (type == 'ask_user') {
          _add('محتاج قرار منك: ${action['message'] ?? decision['thought'] ?? ''}', error: true);
          break;
        }
        if (decision['destructive'] == true || type == 'ask_user') {
          final ok = await _confirm('الخطوة دي ممكن متترجعش: ${_describe(action)}. أنفّذها؟');
          if (!ok) {
            _add('لغيت الخطوة');
            break;
          }
        }
        _add('$step. ${_describe(action)}');
        final ok = await _perform(action);
        history.add({'step': step, 'action': action, 'ok': ok});
        if (!ok) _add('الخطوة فشلت (العنصر مش موجود؟)');
        await Future<void>.delayed(const Duration(milliseconds: 900));
      }
      if (!finished && _stop) _add('تم الإيقاف');
      if (!finished && !_stop) _add('وصلت لحد الخطوات ($_maxSteps) ووقفت');
    } catch (e) {
      _add('خطأ: $e', error: true);
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  Widget _statusBar() {
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 10, 14, 6),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _service ? const Color(0xFFE6F4EF) : const Color(0xFFFDECEA),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(_service ? Icons.check_circle : Icons.error_outline,
              color: _service ? brand : const Color(0xFFB3261E)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _service
                  ? 'خدمة الوصول شغالة، التطبيق يقدر يقرأ الشاشة وينفّذ.'
                  : 'خدمة الوصول مقفولة. فعّلها من إعدادات الأندرويد.',
              style: const TextStyle(fontSize: 13),
            ),
          ),
          TextButton(
            onPressed: _service ? _refreshService : _openAccessibility,
            child: Text(_service ? 'تحديث' : 'فعّل'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('AGENTX Hands', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          IconButton(onPressed: _saveSettings, icon: const Icon(Icons.key_rounded)),
        ],
      ),
      body: Column(
        children: [
          _statusBar(),
          Expanded(
            child: _log.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'اكتب أمرك بالعربي، مثال:\n"افتح واتساب وابعت لأحمد رسالة سلام"',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.black54, height: 1.6),
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    itemCount: _log.length,
                    itemBuilder: (context, i) {
                      final item = _log[i];
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(
                          color: item.error
                              ? const Color(0xFFFDECEA)
                              : item.done
                                  ? const Color(0xFFE6F4EF)
                                  : Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0x14000000)),
                        ),
                        child: Text(item.text, style: const TextStyle(fontSize: 13.5, height: 1.5)),
                      );
                    },
                  ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _cmd,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _run(),
                      decoration: InputDecoration(
                        hintText: 'اكتب أمرك…',
                        filled: true,
                        fillColor: Colors.white,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (_running)
                    IconButton.filled(
                      style: IconButton.styleFrom(backgroundColor: const Color(0xFFB3261E)),
                      onPressed: () => setState(() => _stop = true),
                      icon: const Icon(Icons.stop_rounded),
                    )
                  else
                    IconButton.filled(
                      onPressed: _run,
                      icon: const Icon(Icons.send_rounded),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
