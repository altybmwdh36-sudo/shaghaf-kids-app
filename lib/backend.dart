import 'dart:math';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// This project URL is fixed here so it cannot be confused with the API key.
const shaghafSupabaseUrl = 'https://xdkrvwjkaazaybppxtzc.supabase.co';
const shaghafSupabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

// Shaghaf's active feed uses direct free-source discovery. It intentionally bypasses
// legacy publication/admin queues while retaining metadata and playback safety filters.
const bool shaghafDiagnosticMode = bool.fromEnvironment(
  'SHAGHAF_DIAGNOSTIC_MODE',
  defaultValue: true,
);

bool get shaghafBackendConfigured => shaghafSupabaseAnonKey.isNotEmpty;

bool shaghafBackendReady = false;
Future<bool>? _initializationFuture;

/// All callers share one initialization attempt. This prevents the app startup
/// and screens from racing and one caller incorrectly receiving a temporary
/// "not ready" result while another caller is still initializing Supabase.
Future<bool> initializeShaghafBackend() {
  if (shaghafBackendReady) return Future<bool>.value(true);
  if (!shaghafBackendConfigured) return Future<bool>.value(false);
  return _initializationFuture ??= _initializeBackend();
}

Future<bool> _initializeBackend() async {
  try {
    await Supabase.initialize(
      url: shaghafSupabaseUrl,
      publishableKey: shaghafSupabaseAnonKey,
    );
    shaghafBackendReady = true;
    return true;
  } catch (_) {
    shaghafBackendReady = false;
    return false;
  } finally {
    _initializationFuture = null;
  }
}


/// Blocks explicit, sexualized, exploitative, scam and graphic-violence searches.
bool isShaghafBlockedSearch(String value) {
  String normalize(String input) => input.toLowerCase()
      .replaceAll(RegExp(r'[\u064B-\u065F\u0670ـ]'), '')
      .replaceAll(RegExp(r'[أإآ]'), 'ا')
      .replaceAll('ة', 'ه')
      .replaceAll('ى', 'ي')
      .replaceAll(RegExp(r'[^a-z0-9\u0600-\u06FF]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  final normalized = normalize(value);
  if (normalized.isEmpty) return false;
  const terms = <String>[
    'porn', 'porno', 'xxx', 'adult', 'adult video', 'adult only', '18 plus',
    'sexual', 'sex', 'sexually explicit', 'erotic', 'hentai', 'onlyfans',
    'nude', 'nudes', 'naked', 'sexy', 'seductive', 'lingerie', 'underwear model',
    'اباحي', 'اباحيه', 'الاباحي', 'الاباحيه', 'اباحيات', 'جنس', 'الجنس', 'جنسي', 'الجنسي', 'جنسيه', 'الجنسيه',
    'مثير جنسيا', 'مثير جنسي', 'محتوى جنسي', 'مقاطع جنسيه', 'عري', 'العري', 'تعري', 'التعري', 'تعري كامل', 'صور عاريه', 'مقاطع عاريه', 'مشاهد اباحيه', 'افلام اباحيه', 'للكبار فقط',
    'محتوي للكبار', 'ايحاءات', 'ايحائي', 'اغراء', 'ملابس داخليه', 'ملابس مثيره',
    'صور فاضحه', 'مقاطع فاضحه', 'افلام للكبار', 'مشاهد ساخنه',
    'gore', 'graphic violence', 'beheading', 'torture', 'execution',
    'دموي', 'ذبح', 'تعذيب', 'اعدام', 'مشاهد عنف شديد',
    'scam', 'fraud', 'phishing', 'guaranteed profit', 'double your money',
    'free money', 'claim your prize', 'investment guaranteed', 'click this link',
    'احتيال', 'نصب', 'ربح مضمون', 'استثمار مضمون', 'ضاعف اموالك',
    'اربح المال بسرعه', 'ربح سريع', 'روابط مشبوهه', 'اضغط الرابط', 'ارسل بياناتك', 'كلمه المرور', 'بطاقه بنكيه',
    'جائزه مجانيه', 'اربح هاتف', 'علاج سحري',
  ];
  final padded = ' $normalized ';
  return terms.any((term) {
    final needle = normalize(term);
    return needle.isNotEmpty && padded.contains(' $needle ');
  });
}

/// Stable random installation token. It is pseudonymous and contains no
/// phone number, email address, advertising ID, or hardware identifier.
Future<String> getShaghafVisitorId() async {
  final prefs = await SharedPreferences.getInstance();
  var id = prefs.getString('shaghaf_visitor_token');
  if (id != null && RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(id)) return id;
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  id = '${hex.substring(0,8)}-${hex.substring(8,12)}-${hex.substring(12,16)}-${hex.substring(16,20)}-${hex.substring(20)}';
  await prefs.setString('shaghaf_visitor_token', id);
  return id;
}

/// Register this installation as a free subscriber. The server upserts by a
/// hashed installation token, so repeated launches do not inflate the count.
Future<void> submitShaghafJoinRequest(String displayName) async {
  if (!shaghafBackendReady || displayName.trim().length < 2) return;
  final visitorId = await getShaghafVisitorId();
  await Supabase.instance.client.rpc('submit_shaghaf_join_request', params: {
    'p_display_name': displayName.trim(),
    'p_device_token': visitorId,
  });
}

/// Public total of approved Shaghaf subscribers.
Future<int?> fetchShaghafSubscriberCount() async {
  try {
    final ready = await initializeShaghafBackend();
    if (!ready) return null;
    final result = await Supabase.instance.client.rpc('get_shaghaf_subscriber_count');
    if (result is int) return result;
    return int.tryParse(result.toString());
  } catch (_) {
    return null;
  }
}

/// Record an aggregate browsing event without storing names or raw device IDs.
Future<void> recordShaghafBrowseEvent(String eventType, {String category = 'عام'}) async {
  if (!const {'feed_open', 'search', 'category_browse'}.contains(eventType)) return;
  try {
    final ready = await initializeShaghafBackend();
    if (!ready) return;
    final visitorId = await getShaghafVisitorId();
    await Supabase.instance.client.rpc('record_shaghaf_browse_event', params: {
      'p_event_type': eventType,
      'p_category': category.trim().isEmpty ? 'عام' : category.trim(),
      'p_visitor_token': visitorId,
    });
  } catch (_) {
    // Analytics must never interrupt the member experience.
  }
}

/// Count one view per installation per video per calendar day.
Future<void> recordShaghafVideoView(String contentUrl, {String category = 'غير مصنف'}) async {
  if (contentUrl.trim().isEmpty) return;
  try {
    final ready = await initializeShaghafBackend();
    if (!ready) return;
    final visitorId = await getShaghafVisitorId();
    await Supabase.instance.client.rpc('record_shaghaf_video_view', params: {
      'p_content_url': contentUrl.trim(),
      'p_viewer_token': visitorId,
      'p_category': category.trim().isEmpty ? 'غير مصنف' : category.trim(),
    });
  } catch (_) {
    // Analytics must never interrupt playback.
  }
}
