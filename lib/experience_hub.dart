import 'package:flutter/material.dart';

const _blue = Color(0xFF1746B5);
const _gold = Color(0xFFFFB52E);
const _purple = Color(0xFF7045C5);

class ShaghafLabScreen extends StatelessWidget {
  const ShaghafLabScreen({super.key});

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: const LinearGradient(
            colors: [_blue, _purple],
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
          ),
        ),
        child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.science_rounded, color: _gold, size: 38),
          SizedBox(height: 10),
          Text('مختبر شغف', style: TextStyle(
            color: Colors.white, fontSize: 25, fontWeight: FontWeight.w900)),
          SizedBox(height: 6),
          Text('هنا لا تكتفي بالمشاهدة؛ جرّب الفكرة وفكّر واكتشف.',
            style: TextStyle(color: Colors.white, height: 1.5, fontSize: 15)),
        ]),
      ),
      const SizedBox(height: 18),
      const _LabCard(
        icon: Icons.lightbulb_rounded,
        color: _gold,
        title: 'فكّر بطريقة مختلفة',
        description: 'اختر شيئاً تستخدمه كل يوم، واكتب ثلاث طرق جديدة يمكن أن تستفيد منه بها.',
        action: 'تحدّث عن فكرتك مع شخص تثق به.',
      ),
      const _LabCard(
        icon: Icons.public_rounded,
        color: _blue,
        title: 'مستكشف الفضاء',
        description: 'تخيّل أنك تصمم محطة فضائية. ما أهم ثلاث ميزات تحتاجها لتكون مكاناً مناسباً للبحث والتعلم؟',
        action: 'ارسم تصميمك أو صفه في دفتر أفكارك.',
      ),
      const _LabCard(
        icon: Icons.menu_book_rounded,
        color: _purple,
        title: 'حوّل المعرفة إلى إبداع',
        description: 'بعد مشاهدة فيديو تعليمي، لخّص أهم معلومة تعلمتها في جملة واحدة.',
        action: 'ثم اكتب سؤالاً جديداً تريد معرفة إجابته.',
      ),
      const SizedBox(height: 12),
      const Text('تُضاف لاحقاً تجارب تفاعلية مرتبطة مباشرة بموضوع الفيديو.',
        textAlign: TextAlign.center,
        style: TextStyle(color: Colors.black54, height: 1.5)),
    ],
  );
}

class _LabCard extends StatelessWidget {
  const _LabCard({
    required this.icon,
    required this.color,
    required this.title,
    required this.description,
    required this.action,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String description;
  final String action;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          CircleAvatar(
            backgroundColor: color.withValues(alpha: .14),
            child: Icon(icon, color: color),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(title, style: const TextStyle(
            fontSize: 17, fontWeight: FontWeight.bold))),
        ]),
        const SizedBox(height: 10),
        Text(description, style: const TextStyle(height: 1.6)),
        const SizedBox(height: 8),
        Text(action, style: const TextStyle(
          color: _blue, fontWeight: FontWeight.w700, height: 1.5)),
      ]),
    ),
  );
}

class DailyChallengeScreen extends StatefulWidget {
  const DailyChallengeScreen({super.key});

  @override
  State<DailyChallengeScreen> createState() => _DailyChallengeScreenState();
}

class _DailyChallengeScreenState extends State<DailyChallengeScreen> {
  int? selected;
  bool submitted = false;

  static const options = [
    'أن نحفظ المعلومة دون فهمها',
    'أن نجرّب ونطرح الأسئلة ونتعلم من النتائج',
    'أن نتوقف عند أول محاولة',
  ];

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: const LinearGradient(colors: [_purple, _blue]),
        ),
        child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.bolt_rounded, color: _gold, size: 38),
          SizedBox(height: 10),
          Text('تحدي اليوم', style: TextStyle(
            color: Colors.white, fontSize: 25, fontWeight: FontWeight.w900)),
          SizedBox(height: 6),
          Text('سؤال صغير.. وفكرة كبيرة!', style: TextStyle(color: Colors.white)),
        ]),
      ),
      const SizedBox(height: 22),
      const Text('ما أفضل طريقة لتحويل مشاهدة درس جديد إلى تعلم حقيقي؟',
        style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, height: 1.5)),
      const SizedBox(height: 14),
      ...List.generate(options.length, (index) {
        final isCorrect = index == 1;
        final isChosen = selected == index;
        return Card(
          color: submitted && isChosen
              ? (isCorrect ? const Color(0xFFE7F6EC) : const Color(0xFFFFEEEE))
              : null,
          child: RadioListTile<int>(
            value: index,
            groupValue: selected,
            onChanged: submitted ? null : (value) => setState(() => selected = value),
            title: Text(options[index]),
            activeColor: _blue,
          ),
        );
      }),
      const SizedBox(height: 12),
      FilledButton.icon(
        onPressed: selected == null || submitted
            ? null
            : () => setState(() => submitted = true),
        icon: const Icon(Icons.check_circle_outline),
        label: const Text('تحقق من الإجابة'),
      ),
      if (submitted)
        Card(
          color: const Color(0xFFFFF4D8),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              selected == 1
                  ? 'أحسنت! التعلم يقوى عندما نفهم ونجرب ونسأل ونراجع ما تعلمناه.'
                  : 'محاولة جيدة! الإجابة الصحيحة هي: أن نجرّب ونطرح الأسئلة ونتعلم من النتائج.',
              style: const TextStyle(height: 1.6, fontWeight: FontWeight.w600),
            ),
          ),
        ),
      TextButton.icon(
        onPressed: () => setState(() { selected = null; submitted = false; }),
        icon: const Icon(Icons.refresh),
        label: const Text('إعادة التحدي'),
      ),
    ],
  );
}

class ShaghafProgressScreen extends StatelessWidget {
  const ShaghafProgressScreen({
    super.key,
    required this.favorites,
    required this.history,
  });

  final Set<String> favorites;
  final Set<String> history;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: const LinearGradient(colors: [_blue, _purple]),
        ),
        child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.emoji_events_rounded, color: _gold, size: 40),
          SizedBox(height: 10),
          Text('إنجازاتي', style: TextStyle(
            color: Colors.white, fontSize: 25, fontWeight: FontWeight.w900)),
          SizedBox(height: 6),
          Text('كل خطوة تعلم هي إنجاز يستحق التقدير.',
            style: TextStyle(color: Colors.white)),
        ]),
      ),
      const SizedBox(height: 16),
      Row(children: [
        Expanded(child: _CountCard(
          label: 'موضوعات شاهدتها', count: history.length, icon: Icons.history_rounded)),
        const SizedBox(width: 10),
        Expanded(child: _CountCard(
          label: 'موضوعات محفوظة', count: favorites.length, icon: Icons.favorite_rounded)),
      ]),
      const SizedBox(height: 18),
      const Text('المفضلة', style: TextStyle(
        fontSize: 18, fontWeight: FontWeight.bold, color: _blue)),
      if (favorites.isEmpty)
        const ListTile(title: Text('لم تحفظ موضوعات بعد. أضف ما يعجبك إلى المفضلة من الصفحة الرئيسية.'))
      else
        ...favorites.map((title) => ListTile(
          leading: const Icon(Icons.bookmark_rounded, color: _gold),
          title: Text(title),
        )),
      const Divider(height: 28),
      const Text('سجل المشاهدة والتعلّم', style: TextStyle(
        fontSize: 18, fontWeight: FontWeight.bold, color: _blue)),
      if (history.isEmpty)
        const ListTile(title: Text('ستظهر هنا الموضوعات التي فتحتها.'))
      else
        ...history.map((title) => ListTile(
          leading: const Icon(Icons.menu_book_rounded, color: _blue),
          title: Text(title),
        )),
      const SizedBox(height: 12),
      const Text('هذه الإحصاءات محلية على الجهاز في هذه المرحلة، وليست حساباً سحابياً مشتركاً.',
        textAlign: TextAlign.center,
        style: TextStyle(color: Colors.black54, fontSize: 12, height: 1.5)),
    ],
  );
}

class _CountCard extends StatelessWidget {
  const _CountCard({required this.label, required this.count, required this.icon});
  final String label;
  final int count;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(15),
      child: Column(children: [
        Icon(icon, color: _blue, size: 27),
        const SizedBox(height: 8),
        Text('$count', style: const TextStyle(
          color: _blue, fontSize: 25, fontWeight: FontWeight.w900)),
        const SizedBox(height: 4),
        Text(label, textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 12, height: 1.4)),
      ]),
    ),
  );
}
