import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _blue = Color(0xFF1746B5);
const _gold = Color(0xFFFFB52E);
const _purple = Color(0xFF7045C5);

Future<List<String>> _readList(String key) async {
  final p = await SharedPreferences.getInstance();
  return p.getStringList(key) ?? <String>[];
}

Future<void> _writeList(String key, List<String> values) async {
  final p = await SharedPreferences.getInstance();
  await p.setStringList(key, values);
}

class ShaghafLabScreen extends StatefulWidget {
  const ShaghafLabScreen({super.key});
  @override
  State<ShaghafLabScreen> createState() => _ShaghafLabScreenState();
}

class _ShaghafLabScreenState extends State<ShaghafLabScreen> {
  static const _key = 'shaghaf_lab_ideas_v2';
  final _title = TextEditingController();
  final _details = TextEditingController();
  List<String> _ideas = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _title.dispose();
    _details.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final values = await _readList(_key);
    if (mounted) setState(() { _ideas = values; _loading = false; });
  }

  Future<void> _addIdea() async {
    final title = _title.text.trim();
    final details = _details.text.trim();
    if (title.isEmpty || details.isEmpty) return;
    final entry = '$title|||$details';
    final updated = [entry, ..._ideas];
    await _writeList(_key, updated);
    if (!mounted) return;
    setState(() => _ideas = updated);
    _title.clear();
    _details.clear();
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('تم حفظ فكرتك في مختبر شغف على هذا الجهاز.')),
    );
  }

  Future<void> _remove(int index) async {
    final updated = [..._ideas]..removeAt(index);
    await _writeList(_key, updated);
    if (mounted) setState(() => _ideas = updated);
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      _HeroPanel(icon: Icons.science_rounded, title: 'مختبر شغف',
        subtitle: 'اكتب أفكارك، أضف تجاربك، واحتفظ بما تكتشفه.'),
      const SizedBox(height: 14),
      FilledButton.icon(
        onPressed: () => showDialog<void>(context: context, builder: (dialogContext) =>
          Directionality(textDirection: TextDirection.rtl, child: AlertDialog(
            title: const Text('أضف تجربة أو فكرة جديدة'),
            content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: _title, decoration: const InputDecoration(labelText: 'عنوان الفكرة')),
              const SizedBox(height: 10),
              TextField(controller: _details, minLines: 3, maxLines: 6,
                decoration: const InputDecoration(labelText: 'اكتب التفاصيل أو خطوات التجربة', border: OutlineInputBorder())),
            ])),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
              FilledButton(onPressed: _addIdea, child: const Text('حفظ')),
            ],
          ))),
        icon: const Icon(Icons.add_circle_outline), label: const Text('أضف إلى المختبر')),
      const SizedBox(height: 18),
      const Text('أفكار للبدء', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold, color: _blue)),
      const _PromptCard(icon: Icons.public, title: 'صمّم محطة فضائية',
        text: 'اكتب ثلاث ميزات تجعل محطة فضائية مكاناً مناسباً للبحث والتعلّم.'),
      const _PromptCard(icon: Icons.lightbulb, title: 'حل مشكلة يومية',
        text: 'اختر مشكلة بسيطة حولك، واقترح حلاً جديداً لها وارسمه أو صفه.'),
      const _PromptCard(icon: Icons.menu_book, title: 'حوّل معلومة إلى مشروع',
        text: 'اختر معلومة تعلمتها، واكتب سؤالاً وتجربة آمنة تساعدك على فهمها.'),
      const SizedBox(height: 14),
      const Text('أفكارك وتجاربك المحفوظة', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold, color: _blue)),
      if (_loading) const Center(child: CircularProgressIndicator())
      else if (_ideas.isEmpty) const Padding(padding: EdgeInsets.all(18),
        child: Text('لم تضف شيئاً بعد. استخدم زر «أضف إلى المختبر» لتبدأ.', textAlign: TextAlign.center))
      else ..._ideas.asMap().entries.map((e) {
        final parts = e.value.split('|||');
        return Card(child: ListTile(
          leading: const CircleAvatar(child: Icon(Icons.science, color: _blue)),
          title: Text(parts.first),
          subtitle: Text(parts.length > 1 ? parts.sublist(1).join('|||') : ''),
          trailing: IconButton(tooltip: 'حذف', onPressed: () => _remove(e.key), icon: const Icon(Icons.delete_outline)),
        ));
      }),
      const SizedBox(height: 12),
      const Text('تُحفظ إضافاتك محلياً على جهازك. لا تشارك معلومات شخصية أو بيانات خاصة داخل الملاحظات.',
        textAlign: TextAlign.center, style: TextStyle(color: Colors.black54, fontSize: 12)),
    ],
  );
}

class DailyChallengeScreen extends StatefulWidget {
  const DailyChallengeScreen({super.key});
  @override
  State<DailyChallengeScreen> createState() => _DailyChallengeScreenState();
}

class _DailyChallengeScreenState extends State<DailyChallengeScreen> {
  static const _completedKey = 'shaghaf_daily_completed_v2';
  static const _questions = <_Question>[
    _Question('ما الكوكب المعروف بالكوكب الأحمر؟', ['الزهرة', 'المريخ', 'زحل'], 1, 'المريخ يبدو أحمر بسبب غبار غني بأكاسيد الحديد على سطحه.'),
    _Question('ما المصدر الأساسي للطاقة على الأرض؟', ['الشمس', 'القمر', 'الرياح فقط'], 0, 'الشمس تمد الأرض بالضوء والحرارة، وهي أساس كثير من صور الطاقة.'),
    _Question('أي عادة تساعد على فهم ما تشاهده؟', ['المشاهدة دون تركيز', 'طرح الأسئلة والتلخيص', 'تجاهل الملاحظات'], 1, 'السؤال والتلخيص يساعدان على تحويل المشاهدة إلى تعلّم نشط.'),
    _Question('ما الجزء الذي يحمل المعلومات الوراثية في الخلية؟', ['DNA', 'الماء', 'الأكسجين'], 0, 'يحمل الحمض النووي DNA التعليمات الوراثية للكائنات الحية.'),
    _Question('ما أفضل تصرف عند اختلافك مع زميل؟', ['السخرية منه', 'الاستماع والحوار باحترام', 'رفع الصوت'], 1, 'الاستماع والاحترام يساعدان على فهم وجهات النظر المختلفة.'),
    _Question('ما اسم المجرة التي تقع فيها مجموعتنا الشمسية؟', ['أندروميدا', 'درب التبانة', 'سحابة ماجلان'], 1, 'تقع مجموعتنا الشمسية في مجرة درب التبانة.'),
    _Question('أي مما يلي يساعد على حماية البيئة؟', ['إهدار الماء', 'ترك النفايات', 'إعادة الاستخدام والتدوير'], 2, 'إعادة الاستخدام والتدوير يقللان النفايات واستهلاك الموارد.'),
  ];
  int? _selected;
  bool _submitted = false;
  int _completedCount = 0;
  late final int _todayIndex;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _todayIndex = (DateTime(now.year, now.month, now.day).difference(DateTime(2025, 1, 1)).inDays.abs()) % _questions.length;
    _loadCompleted();
  }

  Future<void> _loadCompleted() async {
    final values = await _readList(_completedKey);
    if (mounted) setState(() => _completedCount = values.length);
  }

  Future<void> _submit() async {
    if (_selected == null) return;
    setState(() => _submitted = true);
    final p = await SharedPreferences.getInstance();
    final values = p.getStringList(_completedKey) ?? [];
    final today = DateTime.now();
    final stamp = '${today.year}-${today.month}-${today.day}';
    if (!values.contains(stamp)) {
      values.add(stamp);
      await p.setStringList(_completedKey, values);
      if (mounted) setState(() => _completedCount = values.length);
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _questions[_todayIndex];
    return ListView(padding: const EdgeInsets.all(16), children: [
      _HeroPanel(icon: Icons.bolt_rounded, title: 'تحدي اليوم',
        subtitle: 'سؤال جديد كل يوم. فكّر، اختر، واكتشف معلومة جديدة.'),
      const SizedBox(height: 12),
      Card(child: Padding(padding: const EdgeInsets.all(14),
        child: Row(children: [
          const Icon(Icons.local_fire_department, color: _gold, size: 30),
          const SizedBox(width: 10),
          Text('أكملت تحديات في $_completedCount يومًا', style: const TextStyle(fontWeight: FontWeight.bold)),
        ]))),
      const SizedBox(height: 18),
      Text(q.prompt, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold, height: 1.5)),
      const SizedBox(height: 12),
      ...List.generate(q.options.length, (i) => Card(
        color: _submitted && i == q.answer ? const Color(0xFFE6F5EA) : null,
        child: RadioListTile<int>(
          value: i, groupValue: _selected,
          onChanged: _submitted ? null : (v) => setState(() => _selected = v),
          title: Text(q.options[i]), activeColor: _blue,
        ))),
      FilledButton.icon(onPressed: _selected == null || _submitted ? null : _submit,
        icon: const Icon(Icons.check_circle_outline), label: const Text('تحقق من الإجابة')),
      if (_submitted) Card(color: const Color(0xFFFFF4D8), child: Padding(
        padding: const EdgeInsets.all(16), child: Text(
          (_selected == q.answer ? 'إجابة صحيحة! ' : 'ليست الإجابة الصحيحة هذه المرة. الإجابة: ${q.options[q.answer]}. ') + q.explanation,
          style: const TextStyle(height: 1.6, fontWeight: FontWeight.w600)))),
      TextButton.icon(onPressed: () => setState(() { _selected = null; _submitted = false; }),
        icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة')),
    ]);
  }
}

class _Question {
  const _Question(this.prompt, this.options, this.answer, this.explanation);
  final String prompt;
  final List<String> options;
  final int answer;
  final String explanation;
}

class ShaghafProgressScreen extends StatefulWidget {
  const ShaghafProgressScreen({super.key, required this.favorites, required this.history});
  final Set<String> favorites;
  final Set<String> history;
  @override
  State<ShaghafProgressScreen> createState() => _ShaghafProgressScreenState();
}

class _ShaghafProgressScreenState extends State<ShaghafProgressScreen> {
  static const _key = 'shaghaf_progress_notes_v2';
  final _title = TextEditingController();
  final _note = TextEditingController();
  List<String> _entries = [];
  bool _loading = true;

  @override
  void initState() { super.initState(); _load(); }
  @override
  void dispose() { _title.dispose(); _note.dispose(); super.dispose(); }

  Future<void> _load() async {
    final v = await _readList(_key);
    if (mounted) setState(() { _entries = v; _loading = false; });
  }

  Future<void> _add() async {
    final t = _title.text.trim(), n = _note.text.trim();
    if (t.isEmpty) return;
    final updated = ['${t}|||${n}', ..._entries];
    await _writeList(_key, updated);
    if (!mounted) return;
    setState(() => _entries = updated);
    _title.clear(); _note.clear(); Navigator.pop(context);
  }

  Future<void> _delete(int i) async {
    final updated = [..._entries]..removeAt(i);
    await _writeList(_key, updated);
    if (mounted) setState(() => _entries = updated);
  }

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(16), children: [
    _HeroPanel(icon: Icons.emoji_events_rounded, title: 'إنجازاتي',
      subtitle: 'سجّل ما تعلمته، أضف أهدافك، وتابع تقدمك خطوة بخطوة.'),
    const SizedBox(height: 14),
    Row(children: [
      Expanded(child: _CountCard(label: 'موضوعات فتحتها', count: widget.history.length, icon: Icons.history)),
      const SizedBox(width: 8),
      Expanded(child: _CountCard(label: 'موضوعات محفوظة', count: widget.favorites.length, icon: Icons.favorite)),
      const SizedBox(width: 8),
      Expanded(child: _CountCard(label: 'ملاحظاتي', count: _entries.length, icon: Icons.edit_note)),
    ]),
    const SizedBox(height: 14),
    FilledButton.icon(onPressed: () => showDialog<void>(context: context, builder: (dc) =>
      Directionality(textDirection: TextDirection.rtl, child: AlertDialog(
        title: const Text('أضف إنجازاً أو هدفاً'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: _title, decoration: const InputDecoration(labelText: 'عنوان الإنجاز أو الهدف')),
          const SizedBox(height: 10),
          TextField(controller: _note, minLines: 2, maxLines: 5,
            decoration: const InputDecoration(labelText: 'ماذا أنجزت؟ وما خطوتك التالية؟', border: OutlineInputBorder())),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc), child: const Text('إلغاء')),
          FilledButton(onPressed: _add, child: const Text('حفظ')),
        ],
      ))), icon: const Icon(Icons.add), label: const Text('أضف إنجازاً أو هدفاً')),
    const SizedBox(height: 18),
    const Text('إنجازاتك وأهدافك', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold, color: _blue)),
    if (_loading) const Center(child: CircularProgressIndicator())
    else if (_entries.isEmpty) const Padding(padding: EdgeInsets.all(18),
      child: Text('ابدأ بتسجيل أول إنجاز أو هدف تعليمي لك.', textAlign: TextAlign.center))
    else ..._entries.asMap().entries.map((e) {
      final p = e.value.split('|||');
      return Card(child: ListTile(
        leading: const CircleAvatar(child: Icon(Icons.emoji_events, color: _gold)),
        title: Text(p.first),
        subtitle: Text(p.length > 1 ? p.sublist(1).join('|||') : ''),
        trailing: IconButton(onPressed: () => _delete(e.key), icon: const Icon(Icons.delete_outline)),
      ));
    }),
    const Divider(height: 28),
    const Text('المفضلة', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: _blue)),
    if (widget.favorites.isEmpty) const Text('لا توجد موضوعات محفوظة بعد.')
    else ...widget.favorites.map((s) => ListTile(leading: const Icon(Icons.bookmark, color: _gold), title: Text(s))),
    const Text('سجل التعلّم', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: _blue)),
    if (widget.history.isEmpty) const Text('ستظهر الموضوعات التي تفتحها هنا.')
    else ...widget.history.map((s) => ListTile(leading: const Icon(Icons.menu_book, color: _blue), title: Text(s))),
    const SizedBox(height: 10),
    const Text('تُحفظ أهدافك وملاحظاتك على هذا الجهاز. لا تضف معلومات شخصية أو حساسة.',
      textAlign: TextAlign.center, style: TextStyle(color: Colors.black54, fontSize: 12)),
  ]);
}

class _HeroPanel extends StatelessWidget {
  const _HeroPanel({required this.icon, required this.title, required this.subtitle});
  final IconData icon;
  final String title, subtitle;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(borderRadius: BorderRadius.circular(24),
      gradient: const LinearGradient(colors: [_blue, _purple], begin: Alignment.topRight, end: Alignment.bottomLeft)),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(icon, color: _gold, size: 38), const SizedBox(height: 10),
      Text(title, style: const TextStyle(color: Colors.white, fontSize: 25, fontWeight: FontWeight.w900)),
      const SizedBox(height: 6),
      Text(subtitle, style: const TextStyle(color: Colors.white, height: 1.5, fontSize: 15)),
    ]),
  );
}

class _PromptCard extends StatelessWidget {
  const _PromptCard({required this.icon, required this.title, required this.text});
  final IconData icon;
  final String title, text;
  @override
  Widget build(BuildContext context) => Card(child: ListTile(
    leading: Icon(icon, color: _blue), title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
    subtitle: Text(text),
  ));
}

class _CountCard extends StatelessWidget {
  const _CountCard({required this.label, required this.count, required this.icon});
  final String label; final int count; final IconData icon;
  @override
  Widget build(BuildContext context) => Card(child: Padding(
    padding: const EdgeInsets.all(12), child: Column(children: [
      Icon(icon, color: _blue, size: 25), const SizedBox(height: 7),
      Text('$count', style: const TextStyle(color: _blue, fontSize: 23, fontWeight: FontWeight.w900)),
      const SizedBox(height: 4), Text(label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11)),
    ]),
  ));
}
