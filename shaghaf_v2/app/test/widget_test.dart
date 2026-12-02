import 'package:flutter_test/flutter_test.dart';
import 'package:shaghaf_app/main.dart';

void main() {
  testWidgets('shows the Shaghaf Arabic welcome and safe empty feed',
      (tester) async {
    await tester.pumpWidget(const ShaghafApp());

    expect(find.text('✦ شَغَف ✦'), findsOneWidget);
    expect(find.text('أهلاً بك في شغف'), findsOneWidget);
    expect(find.text('سيظهر هنا المحتوى المعتمد'), findsOneWidget);
    expect(
      find.textContaining('لا يظهر أي فيديو في شغف'),
      findsOneWidget,
    );
  });
}
