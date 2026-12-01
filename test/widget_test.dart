import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shaghaf_kids_app/main.dart';
import 'package:shaghaf_kids_app/backend.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('نسخة الإصدار لا تعمل بوضع التشخيص الذي يتجاوز مسار النشر', () {
    expect(shaghafDiagnosticMode, isFalse);
  });

  test('يحجب البحث عن العري والمحتوى الجنسي والاحتيال', () {
    expect(isShaghafBlockedSearch('اباحية ومقاطع عارية'), isTrue);
    expect(isShaghafBlockedSearch('البحث عن الجنس ومحتوى للكبار'), isTrue);
    expect(isShaghafBlockedSearch('روابط مشبوهة وربح مضمون'), isTrue);
  });

  test('يسمح بالبحث التعليمي والديني والإبداعي', () {
    expect(isShaghafBlockedSearch('حفظ القرآن والتجويد'), isFalse);
    expect(isShaghafBlockedSearch('مشاريع الطلاب والاختراعات'), isFalse);
    expect(isShaghafBlockedSearch('تعلم الطبخ والخياطة'), isFalse);
    expect(isShaghafBlockedSearch('علوم الفضاء والرياضيات'), isFalse);
  });

  testWidgets('يعرض الاشتراك المجاني دون طلب الهاتف أو البريد أو رمز تحقق', (tester) async {
    await tester.pumpWidget(const ShaghafApp());
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('✦ شَغَف ✦'), findsOneWidget);
    expect(find.text('اسم المشترك'), findsOneWidget);
    expect(find.text('اشتراك مجاني'), findsOneWidget);
    expect(find.text('دخول مجاني'), findsNothing);
    expect(find.text('اختر طريقة استلام رمز التحقق'), findsNothing);
    expect(find.text('رمز التحقق'), findsNothing);
  });
}
