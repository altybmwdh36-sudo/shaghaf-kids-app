import 'dart:async';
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
    final mime = (json['mime_type'] as String? ?? '').toLowerCase();
    if (playable == null || playable.scheme != 'https' ||
        playable.host.isEmpty || playable.userInfo.isNotEmpty ||
        !mime.startsWith('video/')) {
      throw const FormatException('Invalid playable media descriptor');
    }
    final thumbnail = Uri.tryParse(json['thumbnail_url'] as String? ?? '');
    final safeThumbnail = thumbnail != null &&
        thumbnail.scheme == 'https' && thumbnail.host.isNotEmpty
        ? thumbnail.toString() : null;
    return DiscoveredVideo(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? 'فيديو بدون عنوان',
      playableUrl: playable.toString(),
      mimeType: mime,
      provider: json['provider'] as String? ?? '',
      license: json['license'] as String? ?? '',
      landingPageUrl: json['landing_page_url'] as String? ?? '',
      description: json['description'] as String? ?? '',
      attribution: json['attribution'] as String? ?? '',
      thumbnailUrl: safeThumbnail,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id, 'title': title, 'playable_url': playableUrl,
    'mime_type': mimeType, 'provider': provider, 'license': license,
    'landing_page_url': landingPageUrl, 'description': description,
    'attribution': attribution, 'thumbnail_url': thumbnailUrl,
  };
}

class ShaghafDiscoveryService {
  ShaghafDiscoveryService({http.Client? client})
      : _client = client ?? http.Client();

  final http.Client _client;
  static const _timeout = Duration(seconds: 18);

  Future<List<DiscoveredVideo>> search(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) throw ArgumentError('اكتب موضوع البحث.');

    final queries = _queryVariants(trimmed);
    final searches = <Future<List<DiscoveredVideo>>>[];
    for (final query in queries) {
      searches.add(_trySource(() => _searchCommons(query)));
      searches.add(_trySource(() => _searchInternetArchive(query)));
      searches.add(_trySource(() => _searchNasa(query)));
    }
    final sources = await Future.wait(searches);
    final results = <DiscoveredVideo>[];
    final seen = <String>{};
    for (final sourceResults in sources) {
      for (final video in sourceResults) {
        if (seen.add(video.playableUrl)) results.add(video);
      }
    }
    return results;
  }

  List<String> _queryVariants(String query) {
    final normalized = query.toLowerCase().replaceAll(RegExp(r'\\s+'), ' ').trim();
    final variants = <String>[query];
    void add(String value) {
      if (!variants.contains(value)) variants.add(value);
    }

    if (normalized.contains('جدول الضرب')) {
      add('multiplication table');
      add('times tables');
      add('multiplication lesson');
      add('math educational video');
    } else if (normalized.contains('تعليمي') ||
        normalized.contains('تعليم') ||
        normalized.contains('درس')) {
      add('educational video');
      add('tutorial lesson');
      add('learning lesson');
    }
    if (normalized.contains('الفضاء')) {
      add('space science');
      add('solar system');
    }
    if (normalized.contains('علوم') || normalized.contains('علم')) {
      add('science lesson');
      add('educational science video');
    }
    return variants;
  }

  Future<List<DiscoveredVideo>> _trySource(
    Future<List<DiscoveredVideo>> Function() search,
  ) async {
    try { return await search(); } on Object { return const []; }
  }

  Future<List<DiscoveredVideo>> _searchCommons(String query) async {
    final uri = Uri.https('commons.wikimedia.org', '/w/api.php', {
      'action': 'query', 'generator': 'search', 'gsrsearch': 'filetype:video $query',
      'gsrnamespace': '6', 'gsrlimit': '8', 'prop': 'imageinfo',
      'iiprop': 'url|mime|extmetadata', 'iiurlwidth': '640',
      'format': 'json', 'formatversion': '2',
    });
    final data = await _getJson(uri);
    final pages = (data['query']?['pages'] as List?) ?? const [];
    final videoPages = pages.whereType<Map<String, dynamic>>().where((page) {
      final imageInfo = (page['imageinfo'] as List?) ?? const [];
      if (imageInfo.isEmpty || imageInfo.first is! Map) return false;
      final info = imageInfo.first as Map;
      // The native Android player path is tested for MP4/WebM only.
      return _mimeFor(info['url']?.toString() ?? '') != null;
    });
    return videoPages.map((page) {
      final imageInfo = (page['imageinfo'] as List?) ?? const [];
      final info = imageInfo.isNotEmpty && imageInfo.first is Map
          ? imageInfo.first as Map : const {};
      final meta = (info['extmetadata'] as Map?) ?? const {};
      String metaValue(String key) {
        final value = meta[key];
        if (value is Map) return _plain(value['value']?.toString() ?? '');
        return _plain(value?.toString() ?? '');
      }
      return DiscoveredVideo.fromJson({
        'id': 'commons:${page['pageid']}',
        'provider': 'Wikimedia Commons',
        'title': _plain(page['title']?.toString().replaceFirst('File:', '') ?? ''),
        'description': metaValue('ImageDescription'),
        'playable_url': info['url'] ?? '',
        'landing_page_url': info['descriptionurl'] ?? '',
        'mime_type': _mimeFor(info['url']?.toString() ?? '') ?? '',
        'license': metaValue('LicenseShortName'),
        'attribution': metaValue('Artist'),
        'thumbnail_url': info['thumburl'],
      });
    }).where((v) => v.mimeType.startsWith('video/')).toList();
  }

  Future<List<DiscoveredVideo>> _searchInternetArchive(String query) async {
    final uri = Uri.https('archive.org', '/advancedsearch.php', {
      'q': '($query) AND mediatype:movies',
      'fl[]': ['identifier', 'title', 'description'],
      'rows': '8', 'page': '1', 'output': 'json',
    });
    final data = await _getJson(uri);
    final docs = (data['response']?['docs'] as List?) ?? const [];
    final futures = docs.whereType<Map<String, dynamic>>().map((doc) async {
      final id = doc['identifier']?.toString() ?? '';
      if (id.isEmpty) return null;
      final metadata = await _getJson(Uri.https('archive.org', '/metadata/$id'));
      final files = (metadata['files'] as List?) ?? const [];
      for (final item in files.whereType<Map<String, dynamic>>()) {
        final name = item['name']?.toString() ?? '';
        final mime = _mimeFor(name);
        if (mime == null) continue;
        final fileUri = Uri.https('archive.org', '/download/$id/$name');
        return DiscoveredVideo.fromJson({
          'id': 'archive:$id:$name',
          'provider': 'Internet Archive',
          'title': doc['title']?.toString() ?? name,
          'description': doc['description'] is String ? doc['description'] : '',
          'playable_url': fileUri.toString(),
          'landing_page_url': 'https://archive.org/details/$id',
          'mime_type': mime,
          'license': '',
          'attribution': '',
          'thumbnail_url': 'https://archive.org/services/img/$id',
        });
      }
      return null;
    }).toList();
    final settled = await Future.wait(futures.map((f) async {
      try { return await f; } on Object { return null; }
    }));
    return settled.whereType<DiscoveredVideo>().toList();
  }

  Future<List<DiscoveredVideo>> _searchNasa(String query) async {
    final uri = Uri.https('images-api.nasa.gov', '/search', {
      'q': query, 'media_type': 'video', 'page': '1',
    });
    final data = await _getJson(uri);
    final items = (data['collection']?['items'] as List?) ?? const [];
    final futures = items.whereType<Map<String, dynamic>>().take(8).map((item) async {
      final records = (item['data'] as List?) ?? const [];
      final record = records.isNotEmpty && records.first is Map
          ? records.first as Map : const {};
      final nasaId = record['nasa_id']?.toString() ?? '';
      if (nasaId.isEmpty) return null;
      final manifest = await _getJson(Uri.https('images-api.nasa.gov', '/asset/$nasaId'));
      // NASA returns asset renditions inside collection.items[].href,
      // not as top-level string values.
      final assetCollection = manifest['collection'];
      final assetItems = assetCollection is Map
          ? (assetCollection['items'] as List? ?? const [])
          : const [];
      final urls = assetItems.whereType<Map>()
          .map((asset) => asset['href']?.toString() ?? '')
          .where((url) => url.isNotEmpty)
          .toList();
      for (final url in urls) {
        final mime = _mimeFor(url);
        if (mime == null) continue;
        final links = (item['links'] as List?) ?? const [];
        final preview = links.whereType<Map>().map((e) => e['href']?.toString() ?? '')
            .firstWhere((e) => e.isNotEmpty, orElse: () => '');
        return DiscoveredVideo.fromJson({
          'id': 'nasa:$nasaId', 'provider': 'NASA',
          'title': record['title']?.toString() ?? nasaId,
          'description': record['description']?.toString() ?? '',
          'playable_url': url, 'landing_page_url': 'https://images.nasa.gov/details/$nasaId',
          'mime_type': mime, 'license': '', 'attribution': 'NASA',
          'thumbnail_url': preview,
        });
      }
      return null;
    }).toList();
    final settled = await Future.wait(futures.map((f) async {
      try { return await f; } on Object { return null; }
    }));
    return settled.whereType<DiscoveredVideo>().toList();
  }

  Future<Map<String, dynamic>> _getJson(Uri uri) async {
    final response = await _client.get(uri, headers: {
      'User-Agent': 'ShaghafV2/2.0 (public media discovery)',
      'Accept': 'application/json',
    }).timeout(_timeout);
    if (response.statusCode != 200) {
      throw StateError('Source returned HTTP ${response.statusCode}');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Unexpected source response');
    }
    return decoded;
  }

  static String _plain(String value) =>
      value.replaceAll(RegExp(r'<[^>]*>'), ' ').replaceAll('&amp;', '&').trim();

  static String? _mimeFor(String path) {
    final clean = path.toLowerCase().split('?').first;
    if (clean.endsWith('.mp4') || clean.endsWith('.m4v')) return 'video/mp4';
    if (clean.endsWith('.webm')) return 'video/webm';
    return null;
  }

  void close() => _client.close();
}
