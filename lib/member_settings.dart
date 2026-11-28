import 'package:flutter/material.dart';

const _settingsGreen = Color(0xFF0B5B46);

class MemberSettingsScreen extends StatefulWidget {
  const MemberSettingsScreen({
    super.key,
    required this.memberName,
    required this.onNameChanged,
    required this.onLogout,
  });

  final String memberName;
  final Future<void> Function(String) onNameChanged;
  final Future<void> Function() onLogout;

  @override
  State<MemberSettingsScreen> createState() => _MemberSettingsScreenState();
}

class _MemberSettingsScreenState extends State<MemberSettingsScreen> {
  late final TextEditingController nameController;
  bool saving = false;

  @override
  void initState() {
    super.initState();
    nameController = TextEditingController(text: widget.memberName);
  }

  @override
  void didUpdateWidget(covariant MemberSettingsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.memberName != widget.memberName &&
        nameController.text != widget.memberName) {
      nameController.text = widget.memberName;
    }
  }

  @override
  void dispose() {
    nameController.dispose();
    super.dispose();
  }

  Future<void> saveName() async {
    final value = nameController.text.trim();
    if (value.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('اكتب اسماً من حرفين على الأقل.')),
      );
      return;
    }
    setState(() => saving = true);
    try {
      await widget.onNameChanged(value);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم تحديث اسم العرض على هذا الجهاز.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر حفظ الاسم. حاول مرة أخرى.')),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> confirmLogout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('تسجيل الخروج'),
        content: const Text('هل تريد الخروج من شغف على هذا الجهاز؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('تسجيل الخروج'),
          ),
        ],
      ),
    );
    if (confirmed == true) await widget.onLogout();
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                const CircleAvatar(
                  radius: 28,
                  backgroundColor: Color(0xFFE2F0E9),
                  child: Icon(Icons.person_outline, size: 30, color: _settingsGreen),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('حسابك في شغف',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 4),
                      Text(widget.memberName,
                        style: const TextStyle(color: Colors.black54)),
                      const SizedBox(height: 3),
                      const Text('دخول محلي على هذا الجهاز',
                        style: TextStyle(fontSize: 12, color: Colors.black45)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        const Text('الملف الشخصي',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        TextField(
          controller: nameController,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => saveName(),
          decoration: const InputDecoration(
            labelText: 'اسم العرض',
            prefixIcon: Icon(Icons.badge_outlined),
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: saving ? null : saveName,
          icon: const Icon(Icons.save_outlined),
          label: Text(saving ? 'جارٍ الحفظ...' : 'حفظ الاسم'),
        ),
        const SizedBox(height: 20),
        const Text('حول التطبيق',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const Card(
          child: Column(
            children: [
              ListTile(
                leading: Icon(Icons.auto_stories_outlined, color: _settingsGreen),
                title: Text('شَغَف'),
                subtitle: Text('المعرفة تبدأ بشغف'),
              ),
              Divider(height: 1),
              ListTile(
                leading: Icon(Icons.verified_user_outlined, color: _settingsGreen),
                title: Text('الخصوصية'),
                subtitle: Text('لا يطلب هذا الإصدار رقم هاتف أو بريداً إلكترونياً أو رمز تحقق.'),
              ),
              Divider(height: 1),
              ListTile(
                leading: Icon(Icons.info_outline, color: _settingsGreen),
                title: Text('معلومات الإصدار'),
                subtitle: Text('إصدار تجريبي قيد التطوير والتحسين.'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        OutlinedButton.icon(
          onPressed: confirmLogout,
          icon: const Icon(Icons.logout_rounded),
          label: const Text('تسجيل الخروج من هذا الجهاز'),
          style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
        ),
      ],
    ),
  );
}
