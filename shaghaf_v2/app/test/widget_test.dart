import 'package:flutter_test/flutter_test.dart';
import 'package:shaghaf_app/main.dart';

void main() {
  testWidgets('shows the temporary discovery search and test-mode notice',
      (tester) async {
    await tester.pumpWidget(const ShaghafApp());

    expect(find.text('✦ شَغَف ✦'), findsOneWidget);
    expect(find.text('أهلاً بك في شغف'), findsOneWidget);
    expect(find.text('ابحث عن فيديوهات'), findsOneWidget);
    expect(find.textContaining('المراجعة والاعتماد معطّلان'), findsOneWidget);
    expect(find.text('سيظهر هنا المحتوى المعتمد'), findsNothing);
  });
}
