import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shaghaf_kids_app/main.dart';
import 'package:shaghaf_kids_app/backend.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('لا يحجب البحث بالكلمات والعبارات؛ قرار المحتوى منفصل عن البحث', () {
    expect(isShaghafBlockedSearch('حفظ القرآن الكريم والتجويد'), isFalse);
    expect(isShaghafBlockedSearch('الحديث الشريف وشرح الأحاديث'), isFalse);
    expect(isShaghafBlockedSearch('قصص النساء في القرآن الكريم'), isFalse);
    expect(isShaghafBlockedSearch('قصص الأطفال المفيدة والإسلامية'), isFalse);
    expect(isShaghafBlockedSearch('قصص الأنبياء والأخلاق'), isFalse);
    expect(isShaghafBlockedSearch('العلوم والاختراعات والترندات المفيدة'), isFalse);
    expect(isShaghafBlockedSearch('عبارات قد تحمل أكثر من معنى بحسب السياق'), isFalse);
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
