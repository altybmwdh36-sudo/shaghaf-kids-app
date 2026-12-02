import 'dart:convert';

import 'package:http/http.dart' as http;

class DiscoveredVideo {
  const DiscoveredVideo({
    required this.id,
    required this.title,
    required this.playableUrl,
    required this.mimeType,
    required this.provider,
    required this.license,
    required this.landingPageUrl,
    this.description = '',
    this.attribution = '',
    this.thumbnailUrl,
  });

  final String id;
  final String title;
  final String playableUrl;
  final String mimeType;
  final String provider;
  final String license;
  final String landingPageUrl;
  final String description;
  final String attribution;
  final String? thumbnailUrl;

  factory DiscoveredVideo.fromJson(Map<String, dynamic> json) {
    final playable = Uri.tryParse(json['playable_url'] as String? ?? '');
    final landing = Uri.tryParse(json['landing_page_url'] as String? ?? '');
    if (playable == null || playable.scheme != 'https' ||
        playable.host != 'upload.wikimedia.org' || playable.port != 443 ||
        playable.userInfo.isNotEmpty ||
        landing == null || landing.scheme != 'https' ||
        landing.host != 'commons.wikimedia.org' || landing.port != 443 ||
        landing.userInfo.isNotEmpty ||
        (json['mime_type'] != 'video/mp4' && json['mime_type'] != 'video/webm') ||
        (json['license'] as String? ?? '').trim().isEmpty) {
      throw const FormatException('Invalid playable media descriptor');
    }
    final thumbnail = Uri.tryParse(json['thumbnail_url'] as String? ?? '');
    final safeThumbnail = thumbnail != null &&
        thumbnail.scheme == 'https' &&
        thumbnail.host == 'upload.wikimedia.org'
        ? thumbnail.toString()
        : null;
    return DiscoveredVideo(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? 'فيديو بدون عنوان',
      playableUrl: playable.toString(),
      mimeType: json['mime_type'] as String,
      provider: json['provider'] as String? ?? '',
      license: json['license'] as String? ?? '',
      landingPageUrl: landing.toString(),
      description: json['description'] as String? ?? '',
      attribution: json['attribution'] as String? ?? '',
      thumbnailUrl: safeThumbnail,
    );
  }
}

class ShaghafDiscoveryService {
  ShaghafDiscoveryService({
    http.Client? client,
    String? endpoint,
    String? anonKey,
  })  : _client = client ?? http.Client(),
        _endpoint = endpoint ?? const String.fromEnvironment('SHAGHAF_DISCOVER_URL'),
        _anonKey = anonKey ?? const String.fromEnvironment('SUPABASE_ANON_KEY');

  final http.Client _client;
  final String _endpoint;
  final String _anonKey;

  Future<List<DiscoveredVideo>> search(String query) async {
    final trimmed = query.trim();
    if (trimmed.length < 2) {
      throw ArgumentError('اكتب كلمتين على الأقل للبحث.');
    }
    final uri = Uri.tryParse(_endpoint);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty || _anonKey.isEmpty) {
      throw StateError(
        'لم يتم إعداد عنوان خدمة شغف ومفتاحها. يلزم إعداد SHAGHAF_DISCOVER_URL وSUPABASE_ANON_KEY عند البناء.',
      );
    }

    final response = await _client.post(
      uri,
      headers: {
        'Content-Type': 'application/json',
        'apikey': _anonKey,
        'Authorization': 'Bearer $_anonKey',
      },
      body: jsonEncode({'query': trimmed, 'limit': 8}),
    ).timeout(const Duration(seconds: 25));

    if (response.statusCode != 200) {
      throw StateError('تعذّر البحث في المصدر (HTTP ${response.statusCode}).');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic> || decoded['results'] is! List) {
      throw const FormatException('استجابة البحث غير مفهومة.');
    }
    return (decoded['results'] as List)
        .whereType<Map<String, dynamic>>()
        .map(DiscoveredVideo.fromJson)
        .toList(growable: false);
  }

  void close() => _client.close();
}
