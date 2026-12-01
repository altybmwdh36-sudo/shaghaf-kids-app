import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:share_plus/share_plus.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:video_player/video_player.dart';
import 'package:youtube_player_flutter/youtube_player_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'backend.dart';

const _green = Color(0xFF1746B5);

class MediaHubScreen extends StatefulWidget {
  const MediaHubScreen({super.key, this.initialQuery = ''});
  final String initialQuery;

  @override
  State<MediaHubScreen> createState() => _MediaHubScreenState();
}

class _MediaHubScreenState extends State<MediaHubScreen> {
  @override
  Widget build(BuildContext context) {
    return VideoLibraryScreen(initialQuery: widget.initialQuery);
  }
}

class ShaghafVideo {
  const ShaghafVideo({required this.title, required this.description, required this.category, required this.thumbnail, required this.videoUrl, required this.sourceName});
  final String title, description, category, thumbnail, videoUrl, sourceName;

  String? get youtubeId => YoutubePlayer.convertUrlToId(videoUrl);
}

/// Accept only URLs that the installed player can actually open.
bool _isSupportedPlaybackUrl(String value) {
  final normalized = value.trim();
  if (normalized.isEmpty) return false;
  if (YoutubePlayer.convertUrlToId(normalized) != null) return true;
  final uri = Uri.tryParse(normalized);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return false;
  return RegExp(r'\.(mp4|m4v|webm|m3u8)
      .hasMatch(uri.path);
}
class VideoLibraryScreen extends StatefulWidget {
  const VideoLibraryScreen({super.key, this.initialQuery = ''});
  final String initialQuery;
  @override
  State<VideoLibraryScreen> createState() => _VideoLibraryScreenState();
}

class _VideoLibraryScreenState extends State<VideoLibraryScreen> with WidgetsBindingObserver {
  String query = '';
  final TextEditingController searchController = TextEditingController();
  List<ShaghafVideo> remoteVideos = [];
  bool loadingRemote = false;
  bool hasMoreRemote = false;
  static const int _pageSize = 30;
  bool connected = false;
  String? connectionMessage;
  final stt.SpeechToText _speech = stt.SpeechToText();
  bool _speechAvailable = false;
  bool _listening = false;
  Timer? _connectionRetryTimer;
  int _publishedOffset = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    query = widget.initialQuery;
    searchController.text = query;
    unawaited(_initializeVoiceSearch());
    unawaited(recordShaghafBrowseEvent('feed_open'));
    _restoreSavedVideos();
    unawaited(_showCachedFeedIfAvailable());
    refreshOnlineVideos();
    // Retry the online library periodically so a connection restored after
    // opening the screen is picked up without requiring an app restart.
    _connectionRetryTimer = Timer.periodic(const Duration(seconds: 25), (_) {
      if (mounted && !connected && !loadingRemote) refreshOnlineVideos();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted && !loadingRemote) {
      refreshOnlineVideos();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _connectionRetryTimer?.cancel();
    _speech.stop();
    searchController.dispose();
    super.dispose();
  }

  Future<void> _initializeVoiceSearch() async {
    try {
      final available = await _speech.initialize(
        onStatus: (status) { if (mounted) setState(() => _listening = status == 'listening'); },
        onError: (_) { if (mounted) setState(() => _listening = false); },
      );
      if (mounted) setState(() => _speechAvailable = available);
    } catch (_) { if (mounted) setState(() => _speechAvailable = false); }
  }

  Future<void> _toggleVoiceSearch() async {
    if (_listening) { await _speech.stop(); if (mounted) setState(() => _listening = false); return; }
    if (!_speechAvailable) await _initializeVoiceSearch();
    if (!_speechAvailable) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('البحث الصوتي غير متاح على هذا الجهاز حالياً.')));
      return;
    }
    await _speech.listen(
      localeId: 'ar',
      listenFor: const Duration(seconds: 25),
      pauseFor: const Duration(seconds: 3),
      onResult: (result) {
        if (!mounted) return;
        final words = result.recognizedWords.trim();
        searchController.value = TextEditingValue(text: words, selection: TextSelection.collapsed(offset: words.length));
        setState(() => query = words);
        if (result.finalResult && words.length >= 2) searchVideos(words);
      },
    );
    if (mounted) setState(() => _listening = true);
  }

  bool isExternalSuggestions = false;
  bool showSavedOnly = false;
  final Set<String> savedVideoUrls = <String>{};
  final List<ShaghafVideo> savedVideos = <ShaghafVideo>[];

  // Keep a small on-device copy of already-published metadata. This lets
  // the feed remain browsable when Supabase is temporarily unavailable.
  static const String _feedCacheKey = 'shaghaf_published_feed_cache_v1';
  static const int _maxCachedFeedItems = 80;

  Future<void> _savePublishedFeedCache(List<ShaghafVideo> videos) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = videos.take(_maxCachedFeedItems).map((v) => {
        'title': v.title,
        'description': v.description.length > 700 ? v.description.substring(0, 700) : v.description,
        'category': v.category,
        'thumbnail': v.thumbnail,
        'videoUrl': v.videoUrl,
        'sourceName': v.sourceName,
      }).toList();
      await prefs.setString(_feedCacheKey, jsonEncode(payload));
    } catch (_) {
      // A full device or unavailable local storage must not interrupt browsing.
    }
  }

  Future<List<ShaghafVideo>> _readPublishedFeedCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_feedCacheKey);
      if (raw == null || raw.isEmpty) return <ShaghafVideo>[];
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded.map((item) {
        final v = Map<String, dynamic>.from(item as Map);
        return ShaghafVideo(
          title: (v['title'] ?? '').toString(),
          description: (v['description'] ?? '').toString(),
          category: (v['category'] ?? 'متنوع').toString(),
          thumbnail: (v['thumbnail'] ?? '').toString(),
          videoUrl: (v['videoUrl'] ?? '').toString(),
          sourceName: (v['sourceName'] ?? 'نسخة محفوظة على الجهاز').toString(),
        );
      }).where((v) => v.title.isNotEmpty && _isSupportedPlaybackUrl(v.videoUrl) &&
          !isShaghafBlockedSearch('${v.title} ${v.description} ${v.category}')).toList();
    } catch (_) {
      return <ShaghafVideo>[];
    }
  }

  Future<void> _showCachedFeedIfAvailable() async {
    final cached = await _readPublishedFeedCache();
    if (!mounted || cached.isEmpty || remoteVideos.isNotEmpty) return;
    // Cached feed items were already returned by a provider; do not apply a
    // second exact-text match that can hide translated/related search results.
    final visible = cached;
    if (visible.isEmpty || !mounted || remoteVideos.isNotEmpty) return;
    setState(() {
      remoteVideos = visible;
      connected = false;
      connectionMessage = 'تعذر الاتصال مؤقتاً؛ نعرض نسخة محفوظة من فيديوهات سبق نشرها. قد لا تعمل بعض الروابط حتى عودة المصدر.';
    });
  }

  Future<void> _restoreSavedVideos() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('shaghaf_saved_videos') ?? '[]';
    try {
      final values = (jsonDecode(raw) as List).map((item) => Map<String, dynamic>.from(item as Map));
      if (!mounted) return;
      setState(() {
        savedVideos
          ..clear()
          ..addAll(values.map((v) => ShaghafVideo(
            title: (v['title'] ?? '').toString(),
            description: (v['description'] ?? '').toString(),
            category: (v['category'] ?? '').toString(),
            thumbnail: (v['thumbnail'] ?? '').toString(),
            videoUrl: (v['videoUrl'] ?? '').toString(),
            sourceName: (v['sourceName'] ?? '').toString(),
          )));
        savedVideoUrls
          ..clear()
          ..addAll(savedVideos.map((v) => v.videoUrl));
      });
    } catch (_) {
      final legacy = prefs.getStringList('shaghaf_saved_video_urls') ?? <String>[];
      if (mounted) setState(() => savedVideoUrls.addAll(legacy));
    }
  }

  Future<void> _toggleSavedVideo(ShaghafVideo video) async {
    final url = video.videoUrl.trim();
    if (url.isEmpty) return;
    setState(() {
      if (savedVideoUrls.contains(url)) {
        savedVideoUrls.remove(url);
      } else {
        savedVideoUrls.add(url);
      }
    });
    if (savedVideoUrls.contains(url) && !savedVideos.any((v) => v.videoUrl == url)) {
      savedVideos.insert(0, video);
    } else if (!savedVideoUrls.contains(url)) {
      savedVideos.removeWhere((v) => v.videoUrl == url);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('shaghaf_saved_videos', jsonEncode(savedVideos.map((v) => {
      'title': v.title, 'description': v.description, 'category': v.category,
      'thumbnail': v.thumbnail, 'videoUrl': v.videoUrl, 'sourceName': v.sourceName,
    }).toList()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(savedVideoUrls.contains(url) ? 'تم حفظ الفيديو في المحفوظات' : 'تمت إزالة الفيديو من المحفوظات'),
      duration: const Duration(seconds: 2),
    ));
  }


  Future<void> _shareVideo(ShaghafVideo video) async {
    final url = video.videoUrl.trim();
    if (url.isEmpty) return;
    final message = '${video.title}\n\nشاهد هذا الفيديو عبر منصة شغف:\n$url';
    await Share.share(message, subject: video.title);
  }

  bool _blockedWarningShown = false;
  int _categoryPriority(String category) {
    if (const {'القرآن الكريم','تحفيظ القرآن والتجويد','الدين والأخلاق',
      'قصص الأنبياء والصالحين','قصص النساء والصالحات'}.contains(category)) return 0;
    if (const {'التربية والقيم والأسرة','مهارات الحياة للفتيات',
      'تعليم الأطفال والكرتون الهادف','الطبخ','الخياطة'}.contains(category)) return 1;
    if (const {'التعليم والمعرفة','التحفيز والدراسة','المشاريع والابتكار',
      'الاختراعات والهندسة','العلوم والاكتشاف'}.contains(category)) return 2;
    if (const {'الأخبار اليومية الموثوقة','ترندات اليوم المفيدة'}.contains(category)) return 3;
    if (const {'الفكاهة النظيفة','الطبيعة والوثائقيات'}.contains(category)) return 4;
    return 4;
  }


  Future<void> _showBlockedSearchWarning() async {
    if (!mounted || _blockedWarningShown) return;
    _blockedWarningShown = true;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.shield_outlined, color: Colors.red, size: 34),
        title: const Text('تنبيه من منصة شغف'),
        content: const Text(
          'تعذر تنفيذ هذا البحث لأنه يتضمن كلمات أو عبارات تقود إلى محتوى مخالف أو غير مناسب. '
          'تحافظ منصة شغف على بيئة آمنة ومحترمة للأطفال والعائلات، وتحظر البحث عن العري والمحتوى الجنسي والإيحائي والاحتيال والعنف الصادم. '
          'يرجى اختيار موضوع تعليمي أو ديني أو أخلاقي أو إبداعي.',
          textAlign: TextAlign.right,
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('فهمت'),
          ),
        ],
      ),
    );
  }

  // Fetch external YouTube suggestions through the Shaghaf Edge Function.
  // The API key stays on the server; these items are never labeled as reviewed.
  Future<List<ShaghafVideo>> _fetchYouTubeFallback(String searchTerm) async {
    final term = searchTerm.trim().isEmpty
        ? 'تعليم العلوم والفضاء والاختراعات للأطفال والطلاب'
        : searchTerm.trim();
    if (term.isEmpty || isShaghafBlockedSearch(term)) {
      return <ShaghafVideo>[];
    }
    final backendReady = await initializeShaghafBackend()
        .timeout(const Duration(seconds: 10), onTimeout: () => false);
    if (!backendReady) return <ShaghafVideo>[];
    try {
      final response = await Supabase.instance.client.functions.invoke(
        'youtube-search',
        body: <String, dynamic>{'q': term, 'maxResults': 20},
      );
      final payload = response.data;
      if (payload is! Map) return <ShaghafVideo>[];
      final prefs = await SharedPreferences.getInstance();
      if (payload['quotaExceeded'] == true) {
        final retryAt = (payload['retryAt'] as num?)?.toInt();
        if (retryAt != null) {
          await prefs.setInt('shaghaf_youtube_quota_retry_at', retryAt);
        }
        return <ShaghafVideo>[];
      }
      await prefs.remove('shaghaf_youtube_quota_retry_at');
      final rawItems = payload['items'];
      if (rawItems is! List) return <ShaghafVideo>[];
      return rawItems.map<ShaghafVideo>((item) {
        final data = Map<String, dynamic>.from(item as Map);
        final url = (data['videoUrl'] ?? '').toString().trim();
        final title = (data['title'] ?? '').toString().trim();
        final description = (data['description'] ?? '').toString().trim();
        final category = (data['category'] ?? 'مقترحات YouTube').toString();
        return ShaghafVideo(
          title: title,
          description: description,
          category: category,
          thumbnail: (data['thumbnail'] ?? '').toString(),
          videoUrl: url,
          sourceName: 'YouTube • مقترح خارجي غير معتمد من شغف',
        );
      }).where((video) => video.title.isNotEmpty &&
          YoutubePlayer.convertUrlToId(video.videoUrl) != null &&
          !isShaghafBlockedSearch('${video.title} ${video.description} ${video.category}')).toList();
    } catch (_) {
      // YouTube is optional: a failed external source must not break the app.
      return <ShaghafVideo>[];
    }
  }

  // Public video providers are the primary discovery path; YouTube is optional fallback only.
  // External results remain clearly labeled as unreviewed suggestions.
  Future<List<ShaghafVideo>> _fetchExternalSuggestions(String searchTerm) async {
    final term = searchTerm.trim().isEmpty
        ? 'علوم وفضاء وتعليم للأطفال'
        : searchTerm.trim();
    if (term.length < 2 || isShaghafBlockedSearch(term)) {
      return <ShaghafVideo>[];
    }
    final backendReady = await initializeShaghafBackend()
        .timeout(const Duration(seconds: 10), onTimeout: () => false);
    if (!backendReady) return <ShaghafVideo>[];

    final prefs = await SharedPreferences.getInstance();
    final cacheId = base64Url.encode(utf8.encode(term.toLowerCase())).replaceAll('=', '');
    final cacheKey = 'shaghaf_external_suggestions_$cacheId';
    var results = <ShaghafVideo>[];

    // 1) Use the external media-search engine first. This avoids
    // spending YouTube quota or waiting for a quota-limited provider.
    try {
      final response = await Supabase.instance.client.functions.invoke(
        'free-media-search',
        body: <String, dynamic>{'q': term},
      );
      final payload = response.data;
      if (payload is Map && payload['items'] is List) {
        results = (payload['items'] as List).map<ShaghafVideo>((item) {
          final data = Map<String, dynamic>.from(item as Map);
          final source = (data['source'] ?? 'مصدر خارجي').toString();
          return ShaghafVideo(
            title: (data['title'] ?? '').toString().trim(),
            description: (data['description'] ?? '').toString().trim(),
            category: (data['category'] ?? 'محتوى مفتوح').toString(),
            thumbnail: (data['thumbnail'] ?? '').toString(),
            videoUrl: (data['videoUrl'] ?? '').toString().trim(),
            sourceName: '$source • مقترح خارجي غير معتمد من شغف',
          );
        }).where((video) => video.title.isNotEmpty &&
            video.videoUrl.startsWith('https://') &&
            !isShaghafBlockedSearch('${video.title} ${video.description} ${video.category}') &&
            (YoutubePlayer.convertUrlToId(video.videoUrl) != null ||
                _isSupportedPlaybackUrl(video.videoUrl))).toList();
      }
    } catch (_) {
      // Free providers can fail independently; continue to cache/optional fallback.
    }

    if (results.isNotEmpty) {
      try {
        await prefs.setString(cacheKey, jsonEncode({
          'savedAt': DateTime.now().millisecondsSinceEpoch,
          'items': results.map((v) => {
            'title': v.title, 'description': v.description, 'category': v.category,
            'thumbnail': v.thumbnail, 'videoUrl': v.videoUrl, 'sourceName': v.sourceName,
          }).toList(),
        }));
      } catch (_) {
        // Cache storage is optional.
      }
      return results;
    }

    // 2) Reuse recent external-source results if the providers are temporarily down.
    try {
      final cached = prefs.getString(cacheKey);
      if (cached != null) {
        final decoded = jsonDecode(cached) as Map<String, dynamic>;
        final savedAt = (decoded['savedAt'] as num?)?.toInt() ?? 0;
        if (DateTime.now().millisecondsSinceEpoch - savedAt <
            const Duration(hours: 12).inMilliseconds) {
          final values = decoded['items'] as List<dynamic>? ?? <dynamic>[];
          final restored = values.map<ShaghafVideo>((item) {
            final data = Map<String, dynamic>.from(item as Map);
            return ShaghafVideo(
              title: (data['title'] ?? '').toString(),
              description: (data['description'] ?? '').toString(),
              category: (data['category'] ?? '').toString(),
              thumbnail: (data['thumbnail'] ?? '').toString(),
              videoUrl: (data['videoUrl'] ?? '').toString(),
              sourceName: (data['sourceName'] ?? '').toString(),
            );
          }).where((v) => v.title.isNotEmpty && v.videoUrl.startsWith('https://') &&
              !isShaghafBlockedSearch('${v.title} ${v.description} ${v.category}')).toList();
          if (restored.isNotEmpty) return restored;
        }
      }
    } catch (_) {
      // Ignore malformed or expired cache.
    }

    // 3) YouTube is a last-resort optional source, never a dependency.
    final youtubeRetryAt = prefs.getInt('shaghaf_youtube_quota_retry_at') ?? 0;
    if (DateTime.now().millisecondsSinceEpoch >= youtubeRetryAt) {
      final youtubeResults = await _fetchYouTubeFallback(term);
      if (youtubeResults.isNotEmpty) return youtubeResults;
    }
    return <ShaghafVideo>[];
  }

  // Members search only videos that have passed Shaghaf's admin review.
  Future<void> searchVideos(String searchTerm) async {
    final term = searchTerm.trim();
    if (term.isEmpty || loadingRemote) return;
    if (isShaghafBlockedSearch(term)) {
      await _showBlockedSearchWarning();
      return;
    }
    _blockedWarningShown = false;
    unawaited(recordShaghafBrowseEvent('search', category: 'بحث الفيديوهات'));
    setState(() {
      query = term;
      _publishedOffset = 0;
      loadingRemote = true;
      isExternalSuggestions = false;
      connectionMessage = null;
      remoteVideos = [];
    });
    try {
      if (!shaghafBackendReady && shaghafBackendConfigured) await initializeShaghafBackend();
      if (!shaghafBackendReady) throw StateError('Shaghaf backend is not ready');
      List<dynamic> rows;
      try {
        rows = await Supabase.instance.client.rpc('search_published_videos', params: {
          'p_query': term, 'p_category': null, 'p_limit': _pageSize, 'p_offset': 0,
        }) as List<dynamic>;
      } catch (_) {
        // Keep published-video search working if the optional RPC is not deployed.
        // The fallback still reads only rows explicitly approved by Shaghaf.
        final safeTerm = term.replaceAll(RegExp(r'[,()%_*]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
        rows = await Supabase.instance.client
            .from('videos')
            .select('title,description,category,language,video_url,created_at')
            .eq('status', 'published')
            .or('title.ilike.%$safeTerm%,description.ilike.%$safeTerm%,category.ilike.%$safeTerm%')
            .order('created_at', ascending: false)
            .limit(_pageSize);
      }
      final found = rows.map<ShaghafVideo>((row) {
        final data = Map<String, dynamic>.from(row as Map);
        final url = (data['video_url'] ?? '').toString().trim();
        final youtubeId = YoutubePlayer.convertUrlToId(url);
        return ShaghafVideo(
          title: (data['title'] ?? '').toString(),
          description: (data['description'] ?? '').toString(),
          category: (data['category'] ?? 'متنوع').toString(),
          thumbnail: youtubeId == null ? '' : 'https://img.youtube.com/vi/$youtubeId/hqdefault.jpg',
          videoUrl: url,
          sourceName: 'منصة شغف • ' + (data['language'] ?? 'العربية').toString(),
        );
      }).where((video) => video.title.isNotEmpty && _isSupportedPlaybackUrl(video.videoUrl) &&
          !isShaghafBlockedSearch('${video.title} ${video.description} ${video.category}')).toList();
      found.sort((a, b) => _categoryPriority(a.category).compareTo(_categoryPriority(b.category)));
      _publishedOffset = rows.length;
      // Always ask the free external providers too; published Shaghaf
      // results must never prevent the feed from being filled.
      final suggestions = await _fetchExternalSuggestions(term);
      final seenUrls = <String>{};
      final combined = <ShaghafVideo>[
        ...found.where((video) => seenUrls.add(video.videoUrl)),
        ...suggestions.where((video) => seenUrls.add(video.videoUrl)),
      ];
      if (mounted) setState(() {
        remoteVideos = combined;
        isExternalSuggestions = suggestions.isNotEmpty;
        hasMoreRemote = found.isNotEmpty && rows.length == _pageSize;
        connected = true;
        connectionMessage = combined.isEmpty
          ? 'لا توجد نتائج من شغف أو مصادر الفيديو المتنوعة لهذا البحث حالياً.'
          : suggestions.isNotEmpty
              ? 'نعرض فيديوهات شغف المنشورة أولاً، ثم مقترحات خارجية غير مراجعة.'
              : 'هذه نتائج منشورة بعد مراجعة شغف.';
      });
    } catch (e) {
      final suggestions = await _fetchExternalSuggestions(term);
      if (mounted) setState(() {
        remoteVideos = suggestions;
        isExternalSuggestions = suggestions.isNotEmpty;
        hasMoreRemote = false;
        connected = false;
        connectionMessage = suggestions.isNotEmpty
            ? 'هذه مقترحات من مصادر خارجية وليست فيديوهات منشورة أو مراجعة من شغف.'
            : 'تعذّر البحث حالياً. تحقق من اتصال الإنترنت وإعداد خدمة البحث.';
      });
    } finally {
      if (mounted) setState(() => loadingRemote = false);
    }
  }
  Future<void> refreshOnlineVideos({bool loadMore = false}) async {
    if (loadingRemote) return;
    if (!loadMore) _publishedOffset = 0;
    if (query.trim().isNotEmpty && isShaghafBlockedSearch(query)) {
      if (mounted) setState(() {
        remoteVideos = [];
        hasMoreRemote = false;
        connected = true;
        connectionMessage = 'تم إيقاف البحث لحماية مستخدمي منصة شغف.';
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_showBlockedSearchWarning());
      });
      return;
    }
    if (mounted) {
      setState(() {
        loadingRemote = true;
        connectionMessage = null;
      });
    }
    try {
      // Initialize the backend after the screen has already entered its loading
      // state, so users never mistake a slow startup for an empty library.
      if (!shaghafBackendReady && shaghafBackendConfigured) {
        await initializeShaghafBackend();
        for (var attempt = 0; attempt < 30 && !shaghafBackendReady; attempt++) {
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
      }
      if (!shaghafBackendReady) {
        throw StateError('Shaghaf backend is not ready');
      }

      final client = Supabase.instance.client;
      final offset = loadMore ? _publishedOffset : 0;
      List<dynamic> rows;

      // Prefer the paginated search RPC. If it has not been deployed in the
      // connected Supabase project yet, fall back to the published table query.
      try {
        rows = await client.rpc('search_published_videos', params: {
          'p_query': query.trim(),
          'p_category': null,
          'p_limit': _pageSize,
          'p_offset': offset,
        }) as List<dynamic>;
      } catch (_) {
        final safeTerm = query.trim().replaceAll(RegExp(r'[,()%_*]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
        final publishedQuery = client
            .from('videos')
            .select('title,description,category,language,video_url,created_at')
            .eq('status', 'published');
        rows = await (safeTerm.isEmpty
            ? publishedQuery.order('created_at', ascending: false)
            : publishedQuery
                .or('title.ilike.%$safeTerm%,description.ilike.%$safeTerm%,category.ilike.%$safeTerm%')
                .order('created_at', ascending: false))
            .range(offset, offset + _pageSize - 1);
      }

      final libraryItems = rows.map<ShaghafVideo>((row) {
        final data = Map<String, dynamic>.from(row);
        final videoUrl = (data['video_url'] ?? '').toString().trim();
        final youtubeId = YoutubePlayer.convertUrlToId(videoUrl);
        return ShaghafVideo(
          title: (data['title'] ?? '').toString(),
          description: (data['description'] ?? '').toString(),
          category: (data['category'] ?? 'متنوع').toString(),
          thumbnail: youtubeId == null
              ? ''
              : 'https://img.youtube.com/vi/$youtubeId/hqdefault.jpg',
          videoUrl: videoUrl,
          sourceName: 'مكتبة شغف • ${data['language'] ?? 'العربية'}',
        );
      }).where((video) =>
          video.title.isNotEmpty &&
          _isSupportedPlaybackUrl(video.videoUrl) &&
          !isShaghafBlockedSearch('${video.title} ${video.description} ${video.category}')).toList();
      libraryItems.sort((a, b) => _categoryPriority(a.category).compareTo(_categoryPriority(b.category)));
      _publishedOffset = offset + rows.length;

      // Cache only rows returned by the published-only query/RPC.
      if (libraryItems.isNotEmpty) await _savePublishedFeedCache(libraryItems);

      // On the first page, always combine Shaghaf publications with the
      // free external providers. Keep Shaghaf items first and deduplicate URLs.
      final items = libraryItems;
      final suggestions = loadMore ? <ShaghafVideo>[] : await _fetchExternalSuggestions(query);
      final seenUrls = loadMore
          ? <String>{...remoteVideos.map((v) => v.videoUrl)}
          : <String>{};
      final combined = loadMore
          ? <ShaghafVideo>[
              ...remoteVideos,
              ...items.where((video) => seenUrls.add(video.videoUrl)),
            ]
          : <ShaghafVideo>[
              ...items.where((video) => seenUrls.add(video.videoUrl)),
              ...suggestions.where((video) => seenUrls.add(video.videoUrl)),
            ];

      if (mounted) {
        setState(() {
          remoteVideos = combined;
          isExternalSuggestions = combined.any((v) => v.sourceName.contains('مقترح خارجي'));
          hasMoreRemote = items.isNotEmpty && rows.length == _pageSize;
          connected = true;
          if (remoteVideos.isEmpty) {
            connectionMessage = 'لا توجد فيديوهات متاحة حالياً من شغف أو مصادر الفيديو المتنوعة.';
          } else if (isExternalSuggestions) {
            connectionMessage = 'فيديوهات شغف المنشورة أولاً، تليها مقترحات خارجية لم تُراجع أو تُنشر من شغف.';
          } else {
            connectionMessage = 'هذه فيديوهات شغف المنشورة.';
          }
        });
      }
    } catch (e) {
      final suggestions = await _fetchExternalSuggestions(query);
      if (suggestions.isNotEmpty && mounted) {
        setState(() {
          remoteVideos = suggestions;
          isExternalSuggestions = true;
          hasMoreRemote = false;
          connected = false;
          connectionMessage = 'تعذر خادم شغف؛ نعرض مقترحات خارجية، وهي غير مراجعة أو منشورة من شغف.';
        });
      } else {
        await _showCachedFeedIfAvailable();
        if (mounted) {
          final detail = e is PostgrestException
              ? 'قاعدة البيانات (' + (e.code ?? 'بدون رمز') + '): ' + e.message
              : 'نوع الخطأ: ' + e.runtimeType.toString();
          setState(() {
            connected = false;
            connectionMessage = remoteVideos.isNotEmpty
                ? 'الاتصال بالخادم متوقف مؤقتاً؛ نعرض بيانات محفوظة من فيديوهات سبق نشرها. قد لا تعمل بعض الروابط حتى عودة المصدر.'
                : 'تعذّر جلب الفيديوهات من خادم شغف. ' + detail;
          });
        }
      }
    } finally {
      if (mounted) setState(() => loadingRemote = false);
    }
  }

  List<ShaghafVideo> get allVideos => remoteVideos;

  List<ShaghafVideo> get filteredVideos {
    final q = query.trim().toLowerCase();
    final source = showSavedOnly ? savedVideos : allVideos;
    return source.where((video) {
      if (showSavedOnly && !savedVideoUrls.contains(video.videoUrl)) return false;
      // Search engines may translate Arabic queries into English keywords.
      // Their returned results are authoritative; only filter saved items locally.
      if (!showSavedOnly || q.isEmpty) return true;
      final text = '${video.title} ${video.description} ${video.category} ${video.sourceName}'.toLowerCase();
      return text.contains(q);
    }).toList();
  }

  Future<void> openVideo(int index, List<ShaghafVideo> videos) async {
    if (index < 0 || index >= videos.length) return;
    final selected = videos[index];
    if (selected.sourceName.contains('مقترح خارجي غير معتمد')) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('هذا مقترح خارجي لم تراجعه شغف بعد؛ لن يُشغّل قبل اعتماده من الإدارة.'),
        duration: Duration(seconds: 3),
      ));
      return;
    }
    // Opening a video must not remove it from the feed or change pagination.
    final playerItems = List<ShaghafVideo>.unmodifiable(videos);
    await showModalBottomSheet<void>(
      context: context, isScrollControlled: true, useSafeArea: true,
      backgroundColor: Colors.black,
      builder: (context) => _ShaghafVideoPlayer(videos: playerItems, initialIndex: index),
    );
  }

  @override
  Widget build(BuildContext context) {
    final videos = filteredVideos;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: RefreshIndicator(
        onRefresh: refreshOnlineVideos,
        child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('اكتشف وشاهد', style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold)),
                const SizedBox(height: 5),
                Text(connected ? 'فيديوهات من شغف ومصادر فيديو متنوعة' : 'اكتشف المحتوى المفيد عبر الإنترنت', style: const TextStyle(color: Colors.black54)),
                if (loadingRemote) const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator()),
                if (connectionMessage != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(connectionMessage!, style: const TextStyle(color: Colors.orange, fontSize: 12))),
                const SizedBox(height: 12),
                Wrap(spacing: 8, children: [
                  ChoiceChip(label: const Text('كل الفيديوهات'), selected: !showSavedOnly, onSelected: (_) => setState(() => showSavedOnly = false)),
                  ChoiceChip(label: Text('المحفوظات (${savedVideoUrls.length})'), selected: showSavedOnly, onSelected: (_) => setState(() => showSavedOnly = true)),
                ]),
                const SizedBox(height: 14),
                TextField(
                  controller: searchController,
                  onChanged: (value) => setState(() { query = value; _blockedWarningShown = false; }),
                  onSubmitted: (value) => searchVideos(value),
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: 'ابحث في فيديوهات شغف ومصادر الفيديو المتنوعة...' , prefixIcon: const Icon(Icons.search),
                    suffixIcon: Row(mainAxisSize: MainAxisSize.min, children: [
                      IconButton(
                        tooltip: _listening ? 'إيقاف البحث الصوتي' : 'البحث بالصوت',
                        onPressed: _toggleVoiceSearch,
                        icon: Icon(_listening ? Icons.mic : Icons.mic_none,
                          color: _listening ? Colors.red : _green),
                      ),
                      IconButton(icon: const Icon(Icons.arrow_forward), onPressed: () => searchVideos(searchController.text)),
                    ]),
                    filled: true, fillColor: Colors.white,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                  ),
                ),
                const SizedBox(height: 12),
              ]),
            ),
          ),
          if (videos.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 16),
              sliver: SliverList(delegate: SliverChildBuilderDelegate((context, index) {
                final video = videos[index];
                return Card(
                  clipBehavior: Clip.antiAlias, margin: const EdgeInsets.only(bottom: 16),
                  child: InkWell(
                    onTap: () => openVideo(index, videos),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      AspectRatio(
                        aspectRatio: 16 / 9,
                        child: Stack(fit: StackFit.expand, children: [
                          video.thumbnail.isEmpty
                              ? Container(color: const Color(0xFF102C43), child: const Icon(Icons.public, color: Colors.white, size: 64))
                              : Image.network(video.thumbnail, fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => Container(color: const Color(0xFF102C43), child: const Icon(Icons.public, color: Colors.white, size: 64))),
                          Container(color: Colors.black.withValues(alpha: 0.16)),
                          const Center(child: CircleAvatar(radius: 30, backgroundColor: Colors.white, child: Icon(Icons.play_arrow_rounded, size: 42, color: _green))),
                          Positioned(top: 10, left: 10, child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                            decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(20)),
                            child: const Row(mainAxisSize: MainAxisSize.min, children: [
                              Icon(Icons.swipe_up_rounded, color: Colors.white, size: 16),
                              SizedBox(width: 4),
                              Text('اسحب للتقليب', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
                            ]),
                          )),
                          Positioned(bottom: 10, right: 10, child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                            decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(6)),
                            child: const Text('شاهد الآن', style: TextStyle(color: Colors.white, fontSize: 11)),
                          )),
                        ]),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          const CircleAvatar(backgroundColor: Color(0xFFFFF0C2), child: Icon(Icons.rocket_launch, color: _green)),
                          const SizedBox(width: 11),
                          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(video.title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                            const SizedBox(height: 5),
                            Text(video.description, style: const TextStyle(color: Colors.black54, height: 1.4)),
                            const SizedBox(height: 7),
                            Text('${video.sourceName}  •  ${video.category}', style: const TextStyle(color: _green, fontSize: 11)),
                          ])),
                          IconButton(
                            tooltip: 'مشاركة الفيديو',
                            onPressed: () => _shareVideo(video),
                            icon: const Icon(Icons.share_rounded, color: _green, size: 25),
                          ),
                          IconButton(
                            tooltip: savedVideoUrls.contains(video.videoUrl) ? 'إزالة من المحفوظات' : 'حفظ الفيديو',
                            onPressed: () => _toggleSavedVideo(video),
                            icon: Icon(savedVideoUrls.contains(video.videoUrl) ? Icons.bookmark : Icons.bookmark_border, color: _green, size: 28),
                          ),
                        ]),
                      ),
                    ]),
                  ),
                );
              }, childCount: videos.length)),
            ),
          if (hasMoreRemote)
            SliverToBoxAdapter(child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
              child: OutlinedButton.icon(
                onPressed: loadingRemote ? null : () => refreshOnlineVideos(loadMore: true),
                icon: const Icon(Icons.expand_more),
                label: Text(loadingRemote ? 'جارٍ التحميل...' : 'تحميل المزيد من الإنترنت'),
              ),
            )),
          if (videos.isEmpty)
            SliverFillRemaining(hasScrollBody: false, child: Center(child: Text(showSavedOnly ? 'لا توجد فيديوهات محفوظة بعد. اضغط علامة الحفظ على أي فيديو لإضافته هنا.' : (isExternalSuggestions ? 'لا توجد نتائج لهذا البحث. جرّب كلمات أخرى.' : 'لا توجد فيديوهات متاحة حالياً. جرّب تحديث الصفحة أو تغيير كلمات البحث.')))),
          const SliverToBoxAdapter(child: Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 22),
            child: Text('تُميّز شغف بوضوح بين الفيديوهات المنشورة بعد المراجعة والمقترحات الخارجية التي لم تعتمدها المنصة.',
              textAlign: TextAlign.center, style: TextStyle(color: Colors.black54, fontSize: 12, height: 1.5)),
          )),
        ],
      ),
      ),
    );
  }
}

class _ShaghafVideoPlayer extends StatefulWidget {
  const _ShaghafVideoPlayer({required this.videos, required this.initialIndex});
  final List<ShaghafVideo> videos;
  final int initialIndex;
  @override
  State<_ShaghafVideoPlayer> createState() => _ShaghafVideoPlayerState();
}

class _ShaghafVideoPlayerState extends State<_ShaghafVideoPlayer> {
  late final PageController pageController;
  late int activeIndex;

  @override
  void initState() {
    super.initState();
    activeIndex = widget.initialIndex;
    pageController = PageController(initialPage: widget.initialIndex);
  }

  @override
  void dispose() {
    pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: MediaQuery.of(context).size.height * 0.82,
    child: PageView.builder(
      controller: pageController,
      scrollDirection: Axis.vertical,
      onPageChanged: (index) => setState(() => activeIndex = index),
      itemCount: widget.videos.length,
      itemBuilder: (context, index) => _ShaghafVideoPage(
        key: ValueKey(widget.videos[index].videoUrl),
        video: widget.videos[index],
        isActive: index == activeIndex,
      ),
    ),
  );
}

class _ShaghafVideoPage extends StatefulWidget {
  const _ShaghafVideoPage({super.key, required this.video, required this.isActive});
  final ShaghafVideo video;
  final bool isActive;
  @override
  State<_ShaghafVideoPage> createState() => _ShaghafVideoPageState();
}

class _ShaghafVideoPageState extends State<_ShaghafVideoPage> {
  VideoPlayerController? controller;
  YoutubePlayerController? youtubeController;
  bool loading = true;
  bool _initializing = false;
  String? error;

  @override
  void initState() {
    super.initState();
    if (widget.isActive) {
      unawaited(recordShaghafVideoView(widget.video.videoUrl, category: widget.video.category));
      unawaited(initializeVideo());
    }
  }

  @override
  void didUpdateWidget(covariant _ShaghafVideoPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActive == widget.isActive) return;
    if (widget.isActive) {
      unawaited(recordShaghafVideoView(widget.video.videoUrl, category: widget.video.category));
      if (controller?.value.isInitialized == true) {
        unawaited(controller!.play());
      } else if (youtubeController != null) {
        youtubeController!.play();
      } else {
        unawaited(initializeVideo());
      }
    } else {
      unawaited(controller?.pause());
      youtubeController?.pause();
    }
  }

  Future<void> initializeVideo() async {
    if (_initializing || !widget.isActive) return;
    _initializing = true;
    try {
      final youtubeId = widget.video.youtubeId;
      final uri = Uri.tryParse(widget.video.videoUrl);
      final isDirectVideo = uri != null &&
          uri.scheme == 'https' &&
          RegExp(r'\.(mp4|m4v|webm|m3u8);
      if (youtubeId == null && !isDirectVideo) {
        if (mounted) {
          setState(() {
            loading = false;
            error = 'رابط الفيديو ليس رابط تشغيل مباشر مدعوماً من مشغّل شغف.';
          });
        }
        return;
      }
      if (youtubeId != null) {
        final nextYoutube = YoutubePlayerController(
          initialVideoId: youtubeId,
          flags: const YoutubePlayerFlags(autoPlay: true, enableCaption: true),
        );
        if (!mounted || !widget.isActive) {
          nextYoutube.dispose();
          return;
        }
        setState(() { youtubeController = nextYoutube; loading = false; });
        return;
      }

      final next = VideoPlayerController.networkUrl(uri!);
      try {
        await next.initialize().timeout(const Duration(seconds: 25));
        await next.setLooping(false);
        await next.setVolume(1.0);
        if (!mounted || !widget.isActive) {
          await next.dispose();
          return;
        }
        await next.play();
        if (!mounted || !widget.isActive) {
          await next.pause();
          await next.dispose();
          return;
        }
        setState(() { controller = next; loading = false; });
      } catch (_) {
        await next.dispose();
        if (mounted) {
          setState(() {
            loading = false;
            error = 'تعذّر تحميل الفيديو. تحقق من اتصال الإنترنت وحاول مجدداً.';
          });
        }
      }
    } finally {
      _initializing = false;
    }
  }

  @override
  void dispose() { controller?.dispose(); youtubeController?.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final player = controller;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.82,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 16, 8),
            child: Row(children: [
              const Icon(Icons.play_circle, color: Colors.white), const SizedBox(width: 8),
              const Expanded(child: Text('مشغّل شغف', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
              const Icon(Icons.swap_vert_rounded, color: Colors.white70, size: 20),
              const SizedBox(width: 4),
              const Text('اسحب للتالي', style: TextStyle(color: Colors.white70, fontSize: 11)),
              IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close, color: Colors.white)),
            ]),
          ),
          Expanded(child: Center(
            child: loading ? const CircularProgressIndicator(color: Colors.white)
              : error != null ? Column(mainAxisSize: MainAxisSize.min, children: [Padding(padding: const EdgeInsets.all(24), child: Text(error!, style: const TextStyle(color: Colors.white), textAlign: TextAlign.center)), OutlinedButton.icon(onPressed: () { setState(() { loading = true; error = null; }); initializeVideo(); }, icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة'))])
              : youtubeController != null ? AspectRatio(aspectRatio: 16 / 9, child: YoutubePlayer(controller: youtubeController!, showVideoProgressIndicator: true))
              : player != null && player.value.isInitialized ? AspectRatio(aspectRatio: player.value.aspectRatio, child: VideoPlayer(player))
              : const SizedBox.shrink(),
          )),
          if (player != null && player.value.isInitialized)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 18),
              child: Column(children: [
                VideoProgressIndicator(player, allowScrubbing: true, colors: const VideoProgressColors(playedColor: Color(0xFFFFB52E), bufferedColor: Colors.white38, backgroundColor: Colors.white24)),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  IconButton(onPressed: () => player.seekTo(player.value.position - const Duration(seconds: 10)), icon: const Icon(Icons.replay_10, color: Colors.white)),
                  ValueListenableBuilder<VideoPlayerValue>(valueListenable: player, builder: (context, value, _) => IconButton.filled(onPressed: () => value.isPlaying ? player.pause() : player.play(), icon: Icon(value.isPlaying ? Icons.pause : Icons.play_arrow))),
                  IconButton(onPressed: () => player.seekTo(player.value.position + const Duration(seconds: 10)), icon: const Icon(Icons.forward_10, color: Colors.white)),
                ]),
                const SizedBox(height: 4),
                Text(widget.video.title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600), textAlign: TextAlign.center),
                const SizedBox(height: 4),
                Text('المصدر: ${widget.video.sourceName}', style: const TextStyle(color: Colors.white60, fontSize: 11), textAlign: TextAlign.center),
              ]),
            ),
        ]),
      ),
    );
  }
}

class AudioLibraryScreen extends StatefulWidget {
  const AudioLibraryScreen({super.key});
  @override
  State<AudioLibraryScreen> createState() => _AudioLibraryScreenState();
}

class _AudioLibraryScreenState extends State<AudioLibraryScreen> {
  final FlutterTts tts = FlutterTts();
  int? playingIndex;
  bool speaking = false;
  final lessons = const <Map<String, String>>[
    {'title': 'رحلة إلى الفضاء', 'category': 'الفضاء', 'body': 'الفضاء واسع جداً، وفيه نجوم وكواكب ومجرات. تدور الأرض حول الشمس، ويستغرق دورانها دورة كاملة سنة واحدة. أما القمر فيدور حول الأرض، ونراه بأشكال مختلفة خلال الشهر.'},
    {'title': 'أسرار الماء على الأرض', 'category': 'الطبيعة', 'body': 'الماء أساس الحياة. تغطي المياه معظم سطح الأرض، ومعظمها ماء مالح في المحيطات. نحتاج إلى الماء العذب للشرب والزراعة، لذلك علينا المحافظة عليه وعدم الإسراف فيه.'},
    {'title': 'كيف يعمل العقل أثناء التعلم؟', 'category': 'التعليم', 'body': 'يتعلم العقل عندما ننتبه ونفهم ونتدرب. يساعد النوم الجيد والتكرار والراحة القصيرة على تثبيت المعلومات. وإذا أخطأنا، نستطيع أن نتعلم من الخطأ ونحاول مرة أخرى.'},
    {'title': 'قيمة الصدق', 'category': 'القيم', 'body': 'الصدق أن نقول الحقيقة ونحافظ على الأمانة في كلامنا وأعمالنا. الشخص الصادق يكسب ثقة الناس، ويشعر بالطمأنينة لأنه لا يحتاج إلى إخفاء الحقيقة.'},
  ];

  @override
  void initState() {
    super.initState();
    tts.setLanguage('ar');
    tts.setSpeechRate(0.45);
    tts.setCompletionHandler(() {
      if (mounted) setState(() { speaking = false; playingIndex = null; });
    });
    tts.setCancelHandler(() {
      if (mounted) setState(() { speaking = false; playingIndex = null; });
    });
  }

  @override
  void dispose() {
    tts.stop();
    super.dispose();
  }

  Future<void> playLesson(int index) async {
    if (playingIndex == index && speaking) {
      await tts.stop();
      if (mounted) setState(() { speaking = false; playingIndex = null; });
      return;
    }
    await tts.stop();
    if (mounted) setState(() { playingIndex = index; speaking = true; });
    try {
      await tts.speak(lessons[index]['body']!);
    } catch (_) {
      if (mounted) setState(() { speaking = false; playingIndex = null; });
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذّر تشغيل القراءة الصوتية. تأكد من توفر صوت عربي على الجهاز.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('المكتبة الصوتية', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        const Text('استمع إلى دروس قصيرة باللغة العربية. تُقرأ النصوص بصوت الجهاز.'),
        const SizedBox(height: 12),
        ...List.generate(lessons.length, (index) {
          final lesson = lessons[index];
          final active = playingIndex == index && speaking;
          return Card(
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: const Color(0xFFFFF0C2),
                child: Icon(active ? Icons.graphic_eq : Icons.headphones, color: _green),
              ),
              title: Text(lesson['title']!, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(lesson['category']!),
              trailing: IconButton(
                tooltip: active ? 'إيقاف' : 'استمع',
                onPressed: () => playLesson(index),
                icon: Icon(active ? Icons.stop_circle : Icons.play_circle_fill, color: _green, size: 32),
              ),
              onTap: () => playLesson(index),
            ),
          );
        }),
        const SizedBox(height: 12),
        const Text('ملاحظة: جودة الصوت وتوفر النطق العربي يعتمدان على محرك تحويل النص إلى كلام المثبّت في الهاتف.'),
      ],
    ),
  );
}

class NotesLibraryScreen extends StatefulWidget {
  const NotesLibraryScreen({super.key});

  @override
  State<NotesLibraryScreen> createState() => _NotesLibraryScreenState();
}

class _NotesLibraryScreenState extends State<NotesLibraryScreen> {
  List<Map<String, String>> notes = [];
  bool loading = true;

  @override
  void initState() {
    super.initState();
    restoreNotes();
  }

  Future<void> restoreNotes() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('shaghaf_notes') ?? '[]';
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      notes = decoded.map((item) => Map<String, String>.from(item as Map)).toList();
    } catch (_) {
      notes = [];
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> persistNotes() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('shaghaf_notes', jsonEncode(notes));
  }

  Future<void> editNote({Map<String, String>? existing, int? index}) async {
    final titleController = TextEditingController(text: existing?['title'] ?? '');
    final bodyController = TextEditingController(text: existing?['body'] ?? '');
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(existing == null ? 'كتابة جديدة' : 'تعديل الكتابة'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleController,
                  decoration: const InputDecoration(labelText: 'العنوان'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: bodyController,
                  minLines: 5,
                  maxLines: 9,
                  decoration: const InputDecoration(
                    labelText: 'اكتب فكرتك أو قصتك أو ملاحظتك',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () {
                if (bodyController.text.trim().isEmpty) return;
                Navigator.pop(dialogContext, {
                  'title': titleController.text.trim().isEmpty ? 'كتابة بلا عنوان' : titleController.text.trim(),
                  'body': bodyController.text.trim(),
                });
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
    titleController.dispose();
    bodyController.dispose();
    if (result == null) return;
    setState(() {
      if (index == null) {
        notes.insert(0, result);
      } else {
        notes[index] = result;
      }
    });
    await persistNotes();
  }

  Future<void> deleteNote(int index) async {
    setState(() => notes.removeAt(index));
    await persistNotes();
  }

  @override
  Widget build(BuildContext context) => loading
      ? const Center(child: CircularProgressIndicator())
      : Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Row(
                children: [
                  const Expanded(
                    child: Text('دفتر أفكاري', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                  ),
                  FilledButton.icon(
                    onPressed: () => editNote(),
                    icon: const Icon(Icons.add),
                    label: const Text('كتابة جديدة'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: notes.isEmpty
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text('ابدأ بكتابة قصة أو فكرة أو ملاحظة. سيتم حفظ كتاباتك على هذا الجهاز.'),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: notes.length,
                      itemBuilder: (context, index) {
                        final note = notes[index];
                        return Card(
                          child: ListTile(
                            leading: const CircleAvatar(
                              backgroundColor: Color(0xFFFFF0C2),
                              child: Icon(Icons.edit_note, color: _green),
                            ),
                            title: Text(note['title'] ?? ''),
                            subtitle: Text(
                              note['body'] ?? '',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: () => editNote(existing: note, index: index),
                            trailing: IconButton(
                              tooltip: 'حذف',
                              onPressed: () => deleteNote(index),
                              icon: const Icon(Icons.delete_outline),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
}
, caseSensitive: false)
      .hasMatch(uri.path);
}
class VideoLibraryScreen extends StatefulWidget {
  const VideoLibraryScreen({super.key, this.initialQuery = ''});
  final String initialQuery;
  @override
  State<VideoLibraryScreen> createState() => _VideoLibraryScreenState();
}

class _VideoLibraryScreenState extends State<VideoLibraryScreen> with WidgetsBindingObserver {
  String query = '';
  final TextEditingController searchController = TextEditingController();
  List<ShaghafVideo> remoteVideos = [];
  bool loadingRemote = false;
  bool hasMoreRemote = false;
  static const int _pageSize = 30;
  bool connected = false;
  String? connectionMessage;
  final stt.SpeechToText _speech = stt.SpeechToText();
  bool _speechAvailable = false;
  bool _listening = false;
  Timer? _connectionRetryTimer;
  int _publishedOffset = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    query = widget.initialQuery;
    searchController.text = query;
    unawaited(_initializeVoiceSearch());
    unawaited(recordShaghafBrowseEvent('feed_open'));
    _restoreSavedVideos();
    unawaited(_showCachedFeedIfAvailable());
    refreshOnlineVideos();
    // Retry the online library periodically so a connection restored after
    // opening the screen is picked up without requiring an app restart.
    _connectionRetryTimer = Timer.periodic(const Duration(seconds: 25), (_) {
      if (mounted && !connected && !loadingRemote) refreshOnlineVideos();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted && !loadingRemote) {
      refreshOnlineVideos();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _connectionRetryTimer?.cancel();
    _speech.stop();
    searchController.dispose();
    super.dispose();
  }

  Future<void> _initializeVoiceSearch() async {
    try {
      final available = await _speech.initialize(
        onStatus: (status) { if (mounted) setState(() => _listening = status == 'listening'); },
        onError: (_) { if (mounted) setState(() => _listening = false); },
      );
      if (mounted) setState(() => _speechAvailable = available);
    } catch (_) { if (mounted) setState(() => _speechAvailable = false); }
  }

  Future<void> _toggleVoiceSearch() async {
    if (_listening) { await _speech.stop(); if (mounted) setState(() => _listening = false); return; }
    if (!_speechAvailable) await _initializeVoiceSearch();
    if (!_speechAvailable) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('البحث الصوتي غير متاح على هذا الجهاز حالياً.')));
      return;
    }
    await _speech.listen(
      localeId: 'ar',
      listenFor: const Duration(seconds: 25),
      pauseFor: const Duration(seconds: 3),
      onResult: (result) {
        if (!mounted) return;
        final words = result.recognizedWords.trim();
        searchController.value = TextEditingValue(text: words, selection: TextSelection.collapsed(offset: words.length));
        setState(() => query = words);
        if (result.finalResult && words.length >= 2) searchVideos(words);
      },
    );
    if (mounted) setState(() => _listening = true);
  }

  bool isExternalSuggestions = false;
  bool showSavedOnly = false;
  final Set<String> savedVideoUrls = <String>{};
  final List<ShaghafVideo> savedVideos = <ShaghafVideo>[];

  // Keep a small on-device copy of already-published metadata. This lets
  // the feed remain browsable when Supabase is temporarily unavailable.
  static const String _feedCacheKey = 'shaghaf_published_feed_cache_v1';
  static const int _maxCachedFeedItems = 80;

  Future<void> _savePublishedFeedCache(List<ShaghafVideo> videos) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = videos.take(_maxCachedFeedItems).map((v) => {
        'title': v.title,
        'description': v.description.length > 700 ? v.description.substring(0, 700) : v.description,
        'category': v.category,
        'thumbnail': v.thumbnail,
        'videoUrl': v.videoUrl,
        'sourceName': v.sourceName,
      }).toList();
      await prefs.setString(_feedCacheKey, jsonEncode(payload));
    } catch (_) {
      // A full device or unavailable local storage must not interrupt browsing.
    }
  }

  Future<List<ShaghafVideo>> _readPublishedFeedCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_feedCacheKey);
      if (raw == null || raw.isEmpty) return <ShaghafVideo>[];
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded.map((item) {
        final v = Map<String, dynamic>.from(item as Map);
        return ShaghafVideo(
          title: (v['title'] ?? '').toString(),
          description: (v['description'] ?? '').toString(),
          category: (v['category'] ?? 'متنوع').toString(),
          thumbnail: (v['thumbnail'] ?? '').toString(),
          videoUrl: (v['videoUrl'] ?? '').toString(),
          sourceName: (v['sourceName'] ?? 'نسخة محفوظة على الجهاز').toString(),
        );
      }).where((v) => v.title.isNotEmpty && _isSupportedPlaybackUrl(v.videoUrl) &&
          !isShaghafBlockedSearch('${v.title} ${v.description} ${v.category}')).toList();
    } catch (_) {
      return <ShaghafVideo>[];
    }
  }

  Future<void> _showCachedFeedIfAvailable() async {
    final cached = await _readPublishedFeedCache();
    if (!mounted || cached.isEmpty || remoteVideos.isNotEmpty) return;
    // Cached feed items were already returned by a provider; do not apply a
    // second exact-text match that can hide translated/related search results.
    final visible = cached;
    if (visible.isEmpty || !mounted || remoteVideos.isNotEmpty) return;
    setState(() {
      remoteVideos = visible;
      connected = false;
      connectionMessage = 'تعذر الاتصال مؤقتاً؛ نعرض نسخة محفوظة من فيديوهات سبق نشرها. قد لا تعمل بعض الروابط حتى عودة المصدر.';
    });
  }

  Future<void> _restoreSavedVideos() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('shaghaf_saved_videos') ?? '[]';
    try {
      final values = (jsonDecode(raw) as List).map((item) => Map<String, dynamic>.from(item as Map));
      if (!mounted) return;
      setState(() {
        savedVideos
          ..clear()
          ..addAll(values.map((v) => ShaghafVideo(
            title: (v['title'] ?? '').toString(),
            description: (v['description'] ?? '').toString(),
            category: (v['category'] ?? '').toString(),
            thumbnail: (v['thumbnail'] ?? '').toString(),
            videoUrl: (v['videoUrl'] ?? '').toString(),
            sourceName: (v['sourceName'] ?? '').toString(),
          )));
        savedVideoUrls
          ..clear()
          ..addAll(savedVideos.map((v) => v.videoUrl));
      });
    } catch (_) {
      final legacy = prefs.getStringList('shaghaf_saved_video_urls') ?? <String>[];
      if (mounted) setState(() => savedVideoUrls.addAll(legacy));
    }
  }

  Future<void> _toggleSavedVideo(ShaghafVideo video) async {
    final url = video.videoUrl.trim();
    if (url.isEmpty) return;
    setState(() {
      if (savedVideoUrls.contains(url)) {
        savedVideoUrls.remove(url);
      } else {
        savedVideoUrls.add(url);
      }
    });
    if (savedVideoUrls.contains(url) && !savedVideos.any((v) => v.videoUrl == url)) {
      savedVideos.insert(0, video);
    } else if (!savedVideoUrls.contains(url)) {
      savedVideos.removeWhere((v) => v.videoUrl == url);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('shaghaf_saved_videos', jsonEncode(savedVideos.map((v) => {
      'title': v.title, 'description': v.description, 'category': v.category,
      'thumbnail': v.thumbnail, 'videoUrl': v.videoUrl, 'sourceName': v.sourceName,
    }).toList()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(savedVideoUrls.contains(url) ? 'تم حفظ الفيديو في المحفوظات' : 'تمت إزالة الفيديو من المحفوظات'),
      duration: const Duration(seconds: 2),
    ));
  }


  Future<void> _shareVideo(ShaghafVideo video) async {
    final url = video.videoUrl.trim();
    if (url.isEmpty) return;
    final message = '${video.title}\n\nشاهد هذا الفيديو عبر منصة شغف:\n$url';
    await Share.share(message, subject: video.title);
  }

  bool _blockedWarningShown = false;
  int _categoryPriority(String category) {
    if (const {'القرآن الكريم','تحفيظ القرآن والتجويد','الدين والأخلاق',
      'قصص الأنبياء والصالحين','قصص النساء والصالحات'}.contains(category)) return 0;
    if (const {'التربية والقيم والأسرة','مهارات الحياة للفتيات',
      'تعليم الأطفال والكرتون الهادف','الطبخ','الخياطة'}.contains(category)) return 1;
    if (const {'التعليم والمعرفة','التحفيز والدراسة','المشاريع والابتكار',
      'الاختراعات والهندسة','العلوم والاكتشاف'}.contains(category)) return 2;
    if (const {'الأخبار اليومية الموثوقة','ترندات اليوم المفيدة'}.contains(category)) return 3;
    if (const {'الفكاهة النظيفة','الطبيعة والوثائقيات'}.contains(category)) return 4;
    return 4;
  }


  Future<void> _showBlockedSearchWarning() async {
    if (!mounted || _blockedWarningShown) return;
    _blockedWarningShown = true;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.shield_outlined, color: Colors.red, size: 34),
        title: const Text('تنبيه من منصة شغف'),
        content: const Text(
          'تعذر تنفيذ هذا البحث لأنه يتضمن كلمات أو عبارات تقود إلى محتوى مخالف أو غير مناسب. '
          'تحافظ منصة شغف على بيئة آمنة ومحترمة للأطفال والعائلات، وتحظر البحث عن العري والمحتوى الجنسي والإيحائي والاحتيال والعنف الصادم. '
          'يرجى اختيار موضوع تعليمي أو ديني أو أخلاقي أو إبداعي.',
          textAlign: TextAlign.right,
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('فهمت'),
          ),
        ],
      ),
    );
  }

  // Fetch external YouTube suggestions through the Shaghaf Edge Function.
  // The API key stays on the server; these items are never labeled as reviewed.
  Future<List<ShaghafVideo>> _fetchYouTubeFallback(String searchTerm) async {
    final term = searchTerm.trim().isEmpty
        ? 'تعليم العلوم والفضاء والاختراعات للأطفال والطلاب'
        : searchTerm.trim();
    if (term.isEmpty || isShaghafBlockedSearch(term)) {
      return <ShaghafVideo>[];
    }
    final backendReady = await initializeShaghafBackend()
        .timeout(const Duration(seconds: 10), onTimeout: () => false);
    if (!backendReady) return <ShaghafVideo>[];
    try {
      final response = await Supabase.instance.client.functions.invoke(
        'youtube-search',
        body: <String, dynamic>{'q': term, 'maxResults': 20},
      );
      final payload = response.data;
      if (payload is! Map) return <ShaghafVideo>[];
      final prefs = await SharedPreferences.getInstance();
      if (payload['quotaExceeded'] == true) {
        final retryAt = (payload['retryAt'] as num?)?.toInt();
        if (retryAt != null) {
          await prefs.setInt('shaghaf_youtube_quota_retry_at', retryAt);
        }
        return <ShaghafVideo>[];
      }
      await prefs.remove('shaghaf_youtube_quota_retry_at');
      final rawItems = payload['items'];
      if (rawItems is! List) return <ShaghafVideo>[];
      return rawItems.map<ShaghafVideo>((item) {
        final data = Map<String, dynamic>.from(item as Map);
        final url = (data['videoUrl'] ?? '').toString().trim();
        final title = (data['title'] ?? '').toString().trim();
        final description = (data['description'] ?? '').toString().trim();
        final category = (data['category'] ?? 'مقترحات YouTube').toString();
        return ShaghafVideo(
          title: title,
          description: description,
          category: category,
          thumbnail: (data['thumbnail'] ?? '').toString(),
          videoUrl: url,
          sourceName: 'YouTube • مقترح خارجي غير معتمد من شغف',
        );
      }).where((video) => video.title.isNotEmpty &&
          YoutubePlayer.convertUrlToId(video.videoUrl) != null &&
          !isShaghafBlockedSearch('${video.title} ${video.description} ${video.category}')).toList();
    } catch (_) {
      // YouTube is optional: a failed external source must not break the app.
      return <ShaghafVideo>[];
    }
  }

  // Public video providers are the primary discovery path; YouTube is optional fallback only.
  // External results remain clearly labeled as unreviewed suggestions.
  Future<List<ShaghafVideo>> _fetchExternalSuggestions(String searchTerm) async {
    final term = searchTerm.trim().isEmpty
        ? 'علوم وفضاء وتعليم للأطفال'
        : searchTerm.trim();
    if (term.length < 2 || isShaghafBlockedSearch(term)) {
      return <ShaghafVideo>[];
    }
    final backendReady = await initializeShaghafBackend()
        .timeout(const Duration(seconds: 10), onTimeout: () => false);
    if (!backendReady) return <ShaghafVideo>[];

    final prefs = await SharedPreferences.getInstance();
    final cacheId = base64Url.encode(utf8.encode(term.toLowerCase())).replaceAll('=', '');
    final cacheKey = 'shaghaf_external_suggestions_$cacheId';
    var results = <ShaghafVideo>[];

    // 1) Use the external media-search engine first. This avoids
    // spending YouTube quota or waiting for a quota-limited provider.
    try {
      final response = await Supabase.instance.client.functions.invoke(
        'free-media-search',
        body: <String, dynamic>{'q': term},
      );
      final payload = response.data;
      if (payload is Map && payload['items'] is List) {
        results = (payload['items'] as List).map<ShaghafVideo>((item) {
          final data = Map<String, dynamic>.from(item as Map);
          final source = (data['source'] ?? 'مصدر خارجي').toString();
          return ShaghafVideo(
            title: (data['title'] ?? '').toString().trim(),
            description: (data['description'] ?? '').toString().trim(),
            category: (data['category'] ?? 'محتوى مفتوح').toString(),
            thumbnail: (data['thumbnail'] ?? '').toString(),
            videoUrl: (data['videoUrl'] ?? '').toString().trim(),
            sourceName: '$source • مقترح خارجي غير معتمد من شغف',
          );
        }).where((video) => video.title.isNotEmpty &&
            video.videoUrl.startsWith('https://') &&
            !isShaghafBlockedSearch('${video.title} ${video.description} ${video.category}') &&
            (YoutubePlayer.convertUrlToId(video.videoUrl) != null ||
                RegExp(r'\.(mp4|m4v|webm|ogv|m3u8)(?:$|\?)', caseSensitive: false).hasMatch(video.videoUrl))).toList();
      }
    } catch (_) {
      // Free providers can fail independently; continue to cache/optional fallback.
    }

    if (results.isNotEmpty) {
      try {
        await prefs.setString(cacheKey, jsonEncode({
          'savedAt': DateTime.now().millisecondsSinceEpoch,
          'items': results.map((v) => {
            'title': v.title, 'description': v.description, 'category': v.category,
            'thumbnail': v.thumbnail, 'videoUrl': v.videoUrl, 'sourceName': v.sourceName,
          }).toList(),
        }));
      } catch (_) {
        // Cache storage is optional.
      }
      return results;
    }

    // 2) Reuse recent external-source results if the providers are temporarily down.
    try {
      final cached = prefs.getString(cacheKey);
      if (cached != null) {
        final decoded = jsonDecode(cached) as Map<String, dynamic>;
        final savedAt = (decoded['savedAt'] as num?)?.toInt() ?? 0;
        if (DateTime.now().millisecondsSinceEpoch - savedAt <
            const Duration(hours: 12).inMilliseconds) {
          final values = decoded['items'] as List<dynamic>? ?? <dynamic>[];
          final restored = values.map<ShaghafVideo>((item) {
            final data = Map<String, dynamic>.from(item as Map);
            return ShaghafVideo(
              title: (data['title'] ?? '').toString(),
              description: (data['description'] ?? '').toString(),
              category: (data['category'] ?? '').toString(),
              thumbnail: (data['thumbnail'] ?? '').toString(),
              videoUrl: (data['videoUrl'] ?? '').toString(),
              sourceName: (data['sourceName'] ?? '').toString(),
            );
          }).where((v) => v.title.isNotEmpty && v.videoUrl.startsWith('https://') &&
              !isShaghafBlockedSearch('${v.title} ${v.description} ${v.category}')).toList();
          if (restored.isNotEmpty) return restored;
        }
      }
    } catch (_) {
      // Ignore malformed or expired cache.
    }

    // 3) YouTube is a last-resort optional source, never a dependency.
    final youtubeRetryAt = prefs.getInt('shaghaf_youtube_quota_retry_at') ?? 0;
    if (DateTime.now().millisecondsSinceEpoch >= youtubeRetryAt) {
      final youtubeResults = await _fetchYouTubeFallback(term);
      if (youtubeResults.isNotEmpty) return youtubeResults;
    }
    return <ShaghafVideo>[];
  }

  // Members search only videos that have passed Shaghaf's admin review.
  Future<void> searchVideos(String searchTerm) async {
    final term = searchTerm.trim();
    if (term.isEmpty || loadingRemote) return;
    if (isShaghafBlockedSearch(term)) {
      await _showBlockedSearchWarning();
      return;
    }
    _blockedWarningShown = false;
    unawaited(recordShaghafBrowseEvent('search', category: 'بحث الفيديوهات'));
    setState(() {
      query = term;
      _publishedOffset = 0;
      loadingRemote = true;
      isExternalSuggestions = false;
      connectionMessage = null;
      remoteVideos = [];
    });
    try {
      if (!shaghafBackendReady && shaghafBackendConfigured) await initializeShaghafBackend();
      if (!shaghafBackendReady) throw StateError('Shaghaf backend is not ready');
      List<dynamic> rows;
      try {
        rows = await Supabase.instance.client.rpc('search_published_videos', params: {
          'p_query': term, 'p_category': null, 'p_limit': _pageSize, 'p_offset': 0,
        }) as List<dynamic>;
      } catch (_) {
        // Keep published-video search working if the optional RPC is not deployed.
        // The fallback still reads only rows explicitly approved by Shaghaf.
        rows = await Supabase.instance.client
            .from('videos')
            .select('title,description,category,language,video_url,created_at')
            .eq('status', 'published')
            .order('created_at', ascending: false)
            .limit(_pageSize);
      }
      final found = rows.map<ShaghafVideo>((row) {
        final data = Map<String, dynamic>.from(row as Map);
        final url = (data['video_url'] ?? '').toString().trim();
        final youtubeId = YoutubePlayer.convertUrlToId(url);
        return ShaghafVideo(
          title: (data['title'] ?? '').toString(),
          description: (data['description'] ?? '').toString(),
          category: (data['category'] ?? 'متنوع').toString(),
          thumbnail: youtubeId == null ? '' : 'https://img.youtube.com/vi/$youtubeId/hqdefault.jpg',
          videoUrl: url,
          sourceName: 'منصة شغف • ' + (data['language'] ?? 'العربية').toString(),
        );
      }).where((video) => video.title.isNotEmpty && video.videoUrl.startsWith('https://') &&
          (YoutubePlayer.convertUrlToId(video.videoUrl) != null ||
              RegExp(r'\.(mp4|m4v|webm|ogv|m3u8)(?:$|\?)', caseSensitive: false).hasMatch(video.videoUrl)) &&
          !isShaghafBlockedSearch('${video.title} ${video.description} ${video.category}')).toList();
      found.sort((a, b) => _categoryPriority(a.category).compareTo(_categoryPriority(b.category)));
      _publishedOffset = rows.length;
      // Always ask the free external providers too; published Shaghaf
      // results must never prevent the feed from being filled.
      final suggestions = await _fetchExternalSuggestions(term);
      final seenUrls = <String>{};
      final combined = <ShaghafVideo>[
        ...found.where((video) => seenUrls.add(video.videoUrl)),
        ...suggestions.where((video) => seenUrls.add(video.videoUrl)),
      ];
      if (mounted) setState(() {
        remoteVideos = combined;
        isExternalSuggestions = suggestions.isNotEmpty;
        hasMoreRemote = found.isNotEmpty && rows.length == _pageSize;
        connected = true;
        connectionMessage = combined.isEmpty
          ? 'لا توجد نتائج من شغف أو مصادر الفيديو المتنوعة لهذا البحث حالياً.'
          : suggestions.isNotEmpty
              ? 'نعرض فيديوهات شغف المنشورة أولاً، ثم مقترحات خارجية غير مراجعة.'
              : 'هذه نتائج منشورة بعد مراجعة شغف.';
      });
    } catch (e) {
      final suggestions = await _fetchExternalSuggestions(term);
      if (mounted) setState(() {
        remoteVideos = suggestions;
        isExternalSuggestions = suggestions.isNotEmpty;
        hasMoreRemote = false;
        connected = false;
        connectionMessage = suggestions.isNotEmpty
            ? 'هذه مقترحات من مصادر خارجية وليست فيديوهات منشورة أو مراجعة من شغف.'
            : 'تعذّر البحث حالياً. تحقق من اتصال الإنترنت وإعداد خدمة البحث.';
      });
    } finally {
      if (mounted) setState(() => loadingRemote = false);
    }
  }
  Future<void> refreshOnlineVideos({bool loadMore = false}) async {
    if (loadingRemote) return;
    if (!loadMore) _publishedOffset = 0;
    if (query.trim().isNotEmpty && isShaghafBlockedSearch(query)) {
      if (mounted) setState(() {
        remoteVideos = [];
        hasMoreRemote = false;
        connected = true;
        connectionMessage = 'تم إيقاف البحث لحماية مستخدمي منصة شغف.';
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_showBlockedSearchWarning());
      });
      return;
    }
    if (mounted) {
      setState(() {
        loadingRemote = true;
        connectionMessage = null;
      });
    }
    try {
      // Initialize the backend after the screen has already entered its loading
      // state, so users never mistake a slow startup for an empty library.
      if (!shaghafBackendReady && shaghafBackendConfigured) {
        await initializeShaghafBackend();
        for (var attempt = 0; attempt < 30 && !shaghafBackendReady; attempt++) {
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
      }
      if (!shaghafBackendReady) {
        throw StateError('Shaghaf backend is not ready');
      }

      final client = Supabase.instance.client;
      final offset = loadMore ? _publishedOffset : 0;
      List<dynamic> rows;

      // Prefer the paginated search RPC. If it has not been deployed in the
      // connected Supabase project yet, fall back to the published table query.
      try {
        rows = await client.rpc('search_published_videos', params: {
          'p_query': query.trim(),
          'p_category': null,
          'p_limit': _pageSize,
          'p_offset': offset,
        }) as List<dynamic>;
      } catch (_) {
        rows = await client
            .from('videos')
            .select('title,description,category,language,video_url,created_at')
            .eq('status', 'published')
            .order('created_at', ascending: false)
            .range(offset, offset + _pageSize - 1);
      }

      final libraryItems = rows.map<ShaghafVideo>((row) {
        final data = Map<String, dynamic>.from(row);
        final videoUrl = (data['video_url'] ?? '').toString().trim();
        final youtubeId = YoutubePlayer.convertUrlToId(videoUrl);
        return ShaghafVideo(
          title: (data['title'] ?? '').toString(),
          description: (data['description'] ?? '').toString(),
          category: (data['category'] ?? 'متنوع').toString(),
          thumbnail: youtubeId == null
              ? ''
              : 'https://img.youtube.com/vi/$youtubeId/hqdefault.jpg',
          videoUrl: videoUrl,
          sourceName: 'مكتبة شغف • ${data['language'] ?? 'العربية'}',
        );
      }).where((video) =>
          video.title.isNotEmpty &&
          _isSupportedPlaybackUrl(video.videoUrl) &&
          !isShaghafBlockedSearch('${video.title} ${video.description} ${video.category}')).toList();
      libraryItems.sort((a, b) => _categoryPriority(a.category).compareTo(_categoryPriority(b.category)));
      _publishedOffset = offset + rows.length;

      // Cache only rows returned by the published-only query/RPC.
      if (libraryItems.isNotEmpty) await _savePublishedFeedCache(libraryItems);

      // On the first page, always combine Shaghaf publications with the
      // free external providers. Keep Shaghaf items first and deduplicate URLs.
      final items = libraryItems;
      final suggestions = loadMore ? <ShaghafVideo>[] : await _fetchExternalSuggestions(query);
      final seenUrls = loadMore
          ? <String>{...remoteVideos.map((v) => v.videoUrl)}
          : <String>{};
      final combined = loadMore
          ? <ShaghafVideo>[
              ...remoteVideos,
              ...items.where((video) => seenUrls.add(video.videoUrl)),
            ]
          : <ShaghafVideo>[
              ...items.where((video) => seenUrls.add(video.videoUrl)),
              ...suggestions.where((video) => seenUrls.add(video.videoUrl)),
            ];

      if (mounted) {
        setState(() {
          remoteVideos = combined;
          isExternalSuggestions = combined.any((v) => v.sourceName.contains('مقترح خارجي'));
          hasMoreRemote = items.isNotEmpty && rows.length == _pageSize;
          connected = true;
          if (remoteVideos.isEmpty) {
            connectionMessage = 'لا توجد فيديوهات متاحة حالياً من شغف أو مصادر الفيديو المتنوعة.';
          } else if (isExternalSuggestions) {
            connectionMessage = 'فيديوهات شغف المنشورة أولاً، تليها مقترحات خارجية لم تُراجع أو تُنشر من شغف.';
          } else {
            connectionMessage = 'هذه فيديوهات شغف المنشورة.';
          }
        });
      }
    } catch (e) {
      final suggestions = await _fetchExternalSuggestions(query);
      if (suggestions.isNotEmpty && mounted) {
        setState(() {
          remoteVideos = suggestions;
          isExternalSuggestions = true;
          hasMoreRemote = false;
          connected = false;
          connectionMessage = 'تعذر خادم شغف؛ نعرض مقترحات خارجية، وهي غير مراجعة أو منشورة من شغف.';
        });
      } else {
        await _showCachedFeedIfAvailable();
        if (mounted) {
          final detail = e is PostgrestException
              ? 'قاعدة البيانات (' + (e.code ?? 'بدون رمز') + '): ' + e.message
              : 'نوع الخطأ: ' + e.runtimeType.toString();
          setState(() {
            connected = false;
            connectionMessage = remoteVideos.isNotEmpty
                ? 'الاتصال بالخادم متوقف مؤقتاً؛ نعرض بيانات محفوظة من فيديوهات سبق نشرها. قد لا تعمل بعض الروابط حتى عودة المصدر.'
                : 'تعذّر جلب الفيديوهات من خادم شغف. ' + detail;
          });
        }
      }
    } finally {
      if (mounted) setState(() => loadingRemote = false);
    }
  }

  List<ShaghafVideo> get allVideos => remoteVideos;

  List<ShaghafVideo> get filteredVideos {
    final q = query.trim().toLowerCase();
    final source = showSavedOnly ? savedVideos : allVideos;
    return source.where((video) {
      if (showSavedOnly && !savedVideoUrls.contains(video.videoUrl)) return false;
      // Search engines may translate Arabic queries into English keywords.
      // Their returned results are authoritative; only filter saved items locally.
      if (!showSavedOnly || q.isEmpty) return true;
      final text = '${video.title} ${video.description} ${video.category} ${video.sourceName}'.toLowerCase();
      return text.contains(q);
    }).toList();
  }

  Future<void> openVideo(int index, List<ShaghafVideo> videos) async {
    if (index < 0 || index >= videos.length) return;
    final selected = videos[index];
    if (selected.sourceName.contains('مقترح خارجي غير معتمد')) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('هذا مقترح خارجي لم تراجعه شغف بعد؛ لن يُشغّل قبل اعتماده من الإدارة.'),
        duration: Duration(seconds: 3),
      ));
      return;
    }
    // Opening a video must not remove it from the feed or change pagination.
    final playerItems = List<ShaghafVideo>.unmodifiable(videos);
    await showModalBottomSheet<void>(
      context: context, isScrollControlled: true, useSafeArea: true,
      backgroundColor: Colors.black,
      builder: (context) => _ShaghafVideoPlayer(videos: playerItems, initialIndex: index),
    );
  }

  @override
  Widget build(BuildContext context) {
    final videos = filteredVideos;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: RefreshIndicator(
        onRefresh: refreshOnlineVideos,
        child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('اكتشف وشاهد', style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold)),
                const SizedBox(height: 5),
                Text(connected ? 'فيديوهات من شغف ومصادر فيديو متنوعة' : 'اكتشف المحتوى المفيد عبر الإنترنت', style: const TextStyle(color: Colors.black54)),
                if (loadingRemote) const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator()),
                if (connectionMessage != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(connectionMessage!, style: const TextStyle(color: Colors.orange, fontSize: 12))),
                const SizedBox(height: 12),
                Wrap(spacing: 8, children: [
                  ChoiceChip(label: const Text('كل الفيديوهات'), selected: !showSavedOnly, onSelected: (_) => setState(() => showSavedOnly = false)),
                  ChoiceChip(label: Text('المحفوظات (${savedVideoUrls.length})'), selected: showSavedOnly, onSelected: (_) => setState(() => showSavedOnly = true)),
                ]),
                const SizedBox(height: 14),
                TextField(
                  controller: searchController,
                  onChanged: (value) => setState(() { query = value; _blockedWarningShown = false; }),
                  onSubmitted: (value) => searchVideos(value),
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: 'ابحث في فيديوهات شغف ومصادر الفيديو المتنوعة...' , prefixIcon: const Icon(Icons.search),
                    suffixIcon: Row(mainAxisSize: MainAxisSize.min, children: [
                      IconButton(
                        tooltip: _listening ? 'إيقاف البحث الصوتي' : 'البحث بالصوت',
                        onPressed: _toggleVoiceSearch,
                        icon: Icon(_listening ? Icons.mic : Icons.mic_none,
                          color: _listening ? Colors.red : _green),
                      ),
                      IconButton(icon: const Icon(Icons.arrow_forward), onPressed: () => searchVideos(searchController.text)),
                    ]),
                    filled: true, fillColor: Colors.white,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                  ),
                ),
                const SizedBox(height: 12),
              ]),
            ),
          ),
          if (videos.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 16),
              sliver: SliverList(delegate: SliverChildBuilderDelegate((context, index) {
                final video = videos[index];
                return Card(
                  clipBehavior: Clip.antiAlias, margin: const EdgeInsets.only(bottom: 16),
                  child: InkWell(
                    onTap: () => openVideo(index, videos),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      AspectRatio(
                        aspectRatio: 16 / 9,
                        child: Stack(fit: StackFit.expand, children: [
                          video.thumbnail.isEmpty
                              ? Container(color: const Color(0xFF102C43), child: const Icon(Icons.public, color: Colors.white, size: 64))
                              : Image.network(video.thumbnail, fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => Container(color: const Color(0xFF102C43), child: const Icon(Icons.public, color: Colors.white, size: 64))),
                          Container(color: Colors.black.withValues(alpha: 0.16)),
                          const Center(child: CircleAvatar(radius: 30, backgroundColor: Colors.white, child: Icon(Icons.play_arrow_rounded, size: 42, color: _green))),
                          Positioned(top: 10, left: 10, child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                            decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(20)),
                            child: const Row(mainAxisSize: MainAxisSize.min, children: [
                              Icon(Icons.swipe_up_rounded, color: Colors.white, size: 16),
                              SizedBox(width: 4),
                              Text('اسحب للتقليب', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
                            ]),
                          )),
                          Positioned(bottom: 10, right: 10, child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                            decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(6)),
                            child: const Text('شاهد الآن', style: TextStyle(color: Colors.white, fontSize: 11)),
                          )),
                        ]),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          const CircleAvatar(backgroundColor: Color(0xFFFFF0C2), child: Icon(Icons.rocket_launch, color: _green)),
                          const SizedBox(width: 11),
                          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(video.title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                            const SizedBox(height: 5),
                            Text(video.description, style: const TextStyle(color: Colors.black54, height: 1.4)),
                            const SizedBox(height: 7),
                            Text('${video.sourceName}  •  ${video.category}', style: const TextStyle(color: _green, fontSize: 11)),
                          ])),
                          IconButton(
                            tooltip: 'مشاركة الفيديو',
                            onPressed: () => _shareVideo(video),
                            icon: const Icon(Icons.share_rounded, color: _green, size: 25),
                          ),
                          IconButton(
                            tooltip: savedVideoUrls.contains(video.videoUrl) ? 'إزالة من المحفوظات' : 'حفظ الفيديو',
                            onPressed: () => _toggleSavedVideo(video),
                            icon: Icon(savedVideoUrls.contains(video.videoUrl) ? Icons.bookmark : Icons.bookmark_border, color: _green, size: 28),
                          ),
                        ]),
                      ),
                    ]),
                  ),
                );
              }, childCount: videos.length)),
            ),
          if (hasMoreRemote)
            SliverToBoxAdapter(child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
              child: OutlinedButton.icon(
                onPressed: loadingRemote ? null : () => refreshOnlineVideos(loadMore: true),
                icon: const Icon(Icons.expand_more),
                label: Text(loadingRemote ? 'جارٍ التحميل...' : 'تحميل المزيد من الإنترنت'),
              ),
            )),
          if (videos.isEmpty)
            SliverFillRemaining(hasScrollBody: false, child: Center(child: Text(showSavedOnly ? 'لا توجد فيديوهات محفوظة بعد. اضغط علامة الحفظ على أي فيديو لإضافته هنا.' : (isExternalSuggestions ? 'لا توجد نتائج لهذا البحث. جرّب كلمات أخرى.' : 'لا توجد فيديوهات متاحة حالياً. جرّب تحديث الصفحة أو تغيير كلمات البحث.')))),
          const SliverToBoxAdapter(child: Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 22),
            child: Text('تُميّز شغف بوضوح بين الفيديوهات المنشورة بعد المراجعة والمقترحات الخارجية التي لم تعتمدها المنصة.',
              textAlign: TextAlign.center, style: TextStyle(color: Colors.black54, fontSize: 12, height: 1.5)),
          )),
        ],
      ),
      ),
    );
  }
}

class _ShaghafVideoPlayer extends StatefulWidget {
  const _ShaghafVideoPlayer({required this.videos, required this.initialIndex});
  final List<ShaghafVideo> videos;
  final int initialIndex;
  @override
  State<_ShaghafVideoPlayer> createState() => _ShaghafVideoPlayerState();
}

class _ShaghafVideoPlayerState extends State<_ShaghafVideoPlayer> {
  late final PageController pageController;
  late int activeIndex;

  @override
  void initState() {
    super.initState();
    activeIndex = widget.initialIndex;
    pageController = PageController(initialPage: widget.initialIndex);
  }

  @override
  void dispose() {
    pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: MediaQuery.of(context).size.height * 0.82,
    child: PageView.builder(
      controller: pageController,
      scrollDirection: Axis.vertical,
      onPageChanged: (index) => setState(() => activeIndex = index),
      itemCount: widget.videos.length,
      itemBuilder: (context, index) => _ShaghafVideoPage(
        key: ValueKey(widget.videos[index].videoUrl),
        video: widget.videos[index],
        isActive: index == activeIndex,
      ),
    ),
  );
}

class _ShaghafVideoPage extends StatefulWidget {
  const _ShaghafVideoPage({super.key, required this.video, required this.isActive});
  final ShaghafVideo video;
  final bool isActive;
  @override
  State<_ShaghafVideoPage> createState() => _ShaghafVideoPageState();
}

class _ShaghafVideoPageState extends State<_ShaghafVideoPage> {
  VideoPlayerController? controller;
  YoutubePlayerController? youtubeController;
  bool loading = true;
  bool _initializing = false;
  String? error;

  @override
  void initState() {
    super.initState();
    if (widget.isActive) {
      unawaited(recordShaghafVideoView(widget.video.videoUrl, category: widget.video.category));
      unawaited(initializeVideo());
    }
  }

  @override
  void didUpdateWidget(covariant _ShaghafVideoPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActive == widget.isActive) return;
    if (widget.isActive) {
      unawaited(recordShaghafVideoView(widget.video.videoUrl, category: widget.video.category));
      if (controller?.value.isInitialized == true) {
        unawaited(controller!.play());
      } else if (youtubeController != null) {
        youtubeController!.play();
      } else {
        unawaited(initializeVideo());
      }
    } else {
      unawaited(controller?.pause());
      youtubeController?.pause();
    }
  }

  Future<void> initializeVideo() async {
    if (_initializing || !widget.isActive) return;
    _initializing = true;
    try {
      final youtubeId = widget.video.youtubeId;
      final uri = Uri.tryParse(widget.video.videoUrl);
      final isDirectVideo = uri != null &&
          uri.scheme == 'https' &&
          RegExp(r'\.(mp4|m4v|webm|ogv|m3u8)$', caseSensitive: false).hasMatch(uri.path);
      if (youtubeId == null && !isDirectVideo) {
        if (mounted) {
          setState(() {
            loading = false;
            error = 'رابط الفيديو ليس رابط تشغيل مباشر مدعوماً من مشغّل شغف.';
          });
        }
        return;
      }
      if (youtubeId != null) {
        final nextYoutube = YoutubePlayerController(
          initialVideoId: youtubeId,
          flags: const YoutubePlayerFlags(autoPlay: true, enableCaption: true),
        );
        if (!mounted || !widget.isActive) {
          nextYoutube.dispose();
          return;
        }
        setState(() { youtubeController = nextYoutube; loading = false; });
        return;
      }

      final next = VideoPlayerController.networkUrl(uri!);
      try {
        await next.initialize().timeout(const Duration(seconds: 25));
        await next.setLooping(false);
        await next.setVolume(1.0);
        if (!mounted || !widget.isActive) {
          await next.dispose();
          return;
        }
        await next.play();
        if (!mounted || !widget.isActive) {
          await next.pause();
          await next.dispose();
          return;
        }
        setState(() { controller = next; loading = false; });
      } catch (_) {
        await next.dispose();
        if (mounted) {
          setState(() {
            loading = false;
            error = 'تعذّر تحميل الفيديو. تحقق من اتصال الإنترنت وحاول مجدداً.';
          });
        }
      }
    } finally {
      _initializing = false;
    }
  }

  @override
  void dispose() { controller?.dispose(); youtubeController?.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final player = controller;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.82,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 16, 8),
            child: Row(children: [
              const Icon(Icons.play_circle, color: Colors.white), const SizedBox(width: 8),
              const Expanded(child: Text('مشغّل شغف', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
              const Icon(Icons.swap_vert_rounded, color: Colors.white70, size: 20),
              const SizedBox(width: 4),
              const Text('اسحب للتالي', style: TextStyle(color: Colors.white70, fontSize: 11)),
              IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close, color: Colors.white)),
            ]),
          ),
          Expanded(child: Center(
            child: loading ? const CircularProgressIndicator(color: Colors.white)
              : error != null ? Column(mainAxisSize: MainAxisSize.min, children: [Padding(padding: const EdgeInsets.all(24), child: Text(error!, style: const TextStyle(color: Colors.white), textAlign: TextAlign.center)), OutlinedButton.icon(onPressed: () { setState(() { loading = true; error = null; }); initializeVideo(); }, icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة'))])
              : youtubeController != null ? AspectRatio(aspectRatio: 16 / 9, child: YoutubePlayer(controller: youtubeController!, showVideoProgressIndicator: true))
              : player != null && player.value.isInitialized ? AspectRatio(aspectRatio: player.value.aspectRatio, child: VideoPlayer(player))
              : const SizedBox.shrink(),
          )),
          if (player != null && player.value.isInitialized)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 18),
              child: Column(children: [
                VideoProgressIndicator(player, allowScrubbing: true, colors: const VideoProgressColors(playedColor: Color(0xFFFFB52E), bufferedColor: Colors.white38, backgroundColor: Colors.white24)),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  IconButton(onPressed: () => player.seekTo(player.value.position - const Duration(seconds: 10)), icon: const Icon(Icons.replay_10, color: Colors.white)),
                  ValueListenableBuilder<VideoPlayerValue>(valueListenable: player, builder: (context, value, _) => IconButton.filled(onPressed: () => value.isPlaying ? player.pause() : player.play(), icon: Icon(value.isPlaying ? Icons.pause : Icons.play_arrow))),
                  IconButton(onPressed: () => player.seekTo(player.value.position + const Duration(seconds: 10)), icon: const Icon(Icons.forward_10, color: Colors.white)),
                ]),
                const SizedBox(height: 4),
                Text(widget.video.title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600), textAlign: TextAlign.center),
                const SizedBox(height: 4),
                Text('المصدر: ${widget.video.sourceName}', style: const TextStyle(color: Colors.white60, fontSize: 11), textAlign: TextAlign.center),
              ]),
            ),
        ]),
      ),
    );
  }
}

class AudioLibraryScreen extends StatefulWidget {
  const AudioLibraryScreen({super.key});
  @override
  State<AudioLibraryScreen> createState() => _AudioLibraryScreenState();
}

class _AudioLibraryScreenState extends State<AudioLibraryScreen> {
  final FlutterTts tts = FlutterTts();
  int? playingIndex;
  bool speaking = false;
  final lessons = const <Map<String, String>>[
    {'title': 'رحلة إلى الفضاء', 'category': 'الفضاء', 'body': 'الفضاء واسع جداً، وفيه نجوم وكواكب ومجرات. تدور الأرض حول الشمس، ويستغرق دورانها دورة كاملة سنة واحدة. أما القمر فيدور حول الأرض، ونراه بأشكال مختلفة خلال الشهر.'},
    {'title': 'أسرار الماء على الأرض', 'category': 'الطبيعة', 'body': 'الماء أساس الحياة. تغطي المياه معظم سطح الأرض، ومعظمها ماء مالح في المحيطات. نحتاج إلى الماء العذب للشرب والزراعة، لذلك علينا المحافظة عليه وعدم الإسراف فيه.'},
    {'title': 'كيف يعمل العقل أثناء التعلم؟', 'category': 'التعليم', 'body': 'يتعلم العقل عندما ننتبه ونفهم ونتدرب. يساعد النوم الجيد والتكرار والراحة القصيرة على تثبيت المعلومات. وإذا أخطأنا، نستطيع أن نتعلم من الخطأ ونحاول مرة أخرى.'},
    {'title': 'قيمة الصدق', 'category': 'القيم', 'body': 'الصدق أن نقول الحقيقة ونحافظ على الأمانة في كلامنا وأعمالنا. الشخص الصادق يكسب ثقة الناس، ويشعر بالطمأنينة لأنه لا يحتاج إلى إخفاء الحقيقة.'},
  ];

  @override
  void initState() {
    super.initState();
    tts.setLanguage('ar');
    tts.setSpeechRate(0.45);
    tts.setCompletionHandler(() {
      if (mounted) setState(() { speaking = false; playingIndex = null; });
    });
    tts.setCancelHandler(() {
      if (mounted) setState(() { speaking = false; playingIndex = null; });
    });
  }

  @override
  void dispose() {
    tts.stop();
    super.dispose();
  }

  Future<void> playLesson(int index) async {
    if (playingIndex == index && speaking) {
      await tts.stop();
      if (mounted) setState(() { speaking = false; playingIndex = null; });
      return;
    }
    await tts.stop();
    if (mounted) setState(() { playingIndex = index; speaking = true; });
    try {
      await tts.speak(lessons[index]['body']!);
    } catch (_) {
      if (mounted) setState(() { speaking = false; playingIndex = null; });
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذّر تشغيل القراءة الصوتية. تأكد من توفر صوت عربي على الجهاز.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('المكتبة الصوتية', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        const Text('استمع إلى دروس قصيرة باللغة العربية. تُقرأ النصوص بصوت الجهاز.'),
        const SizedBox(height: 12),
        ...List.generate(lessons.length, (index) {
          final lesson = lessons[index];
          final active = playingIndex == index && speaking;
          return Card(
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: const Color(0xFFFFF0C2),
                child: Icon(active ? Icons.graphic_eq : Icons.headphones, color: _green),
              ),
              title: Text(lesson['title']!, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(lesson['category']!),
              trailing: IconButton(
                tooltip: active ? 'إيقاف' : 'استمع',
                onPressed: () => playLesson(index),
                icon: Icon(active ? Icons.stop_circle : Icons.play_circle_fill, color: _green, size: 32),
              ),
              onTap: () => playLesson(index),
            ),
          );
        }),
        const SizedBox(height: 12),
        const Text('ملاحظة: جودة الصوت وتوفر النطق العربي يعتمدان على محرك تحويل النص إلى كلام المثبّت في الهاتف.'),
      ],
    ),
  );
}

class NotesLibraryScreen extends StatefulWidget {
  const NotesLibraryScreen({super.key});

  @override
  State<NotesLibraryScreen> createState() => _NotesLibraryScreenState();
}

class _NotesLibraryScreenState extends State<NotesLibraryScreen> {
  List<Map<String, String>> notes = [];
  bool loading = true;

  @override
  void initState() {
    super.initState();
    restoreNotes();
  }

  Future<void> restoreNotes() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('shaghaf_notes') ?? '[]';
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      notes = decoded.map((item) => Map<String, String>.from(item as Map)).toList();
    } catch (_) {
      notes = [];
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> persistNotes() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('shaghaf_notes', jsonEncode(notes));
  }

  Future<void> editNote({Map<String, String>? existing, int? index}) async {
    final titleController = TextEditingController(text: existing?['title'] ?? '');
    final bodyController = TextEditingController(text: existing?['body'] ?? '');
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(existing == null ? 'كتابة جديدة' : 'تعديل الكتابة'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleController,
                  decoration: const InputDecoration(labelText: 'العنوان'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: bodyController,
                  minLines: 5,
                  maxLines: 9,
                  decoration: const InputDecoration(
                    labelText: 'اكتب فكرتك أو قصتك أو ملاحظتك',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () {
                if (bodyController.text.trim().isEmpty) return;
                Navigator.pop(dialogContext, {
                  'title': titleController.text.trim().isEmpty ? 'كتابة بلا عنوان' : titleController.text.trim(),
                  'body': bodyController.text.trim(),
                });
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
    titleController.dispose();
    bodyController.dispose();
    if (result == null) return;
    setState(() {
      if (index == null) {
        notes.insert(0, result);
      } else {
        notes[index] = result;
      }
    });
    await persistNotes();
  }

  Future<void> deleteNote(int index) async {
    setState(() => notes.removeAt(index));
    await persistNotes();
  }

  @override
  Widget build(BuildContext context) => loading
      ? const Center(child: CircularProgressIndicator())
      : Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Row(
                children: [
                  const Expanded(
                    child: Text('دفتر أفكاري', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                  ),
                  FilledButton.icon(
                    onPressed: () => editNote(),
                    icon: const Icon(Icons.add),
                    label: const Text('كتابة جديدة'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: notes.isEmpty
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text('ابدأ بكتابة قصة أو فكرة أو ملاحظة. سيتم حفظ كتاباتك على هذا الجهاز.'),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: notes.length,
                      itemBuilder: (context, index) {
                        final note = notes[index];
                        return Card(
                          child: ListTile(
                            leading: const CircleAvatar(
                              backgroundColor: Color(0xFFFFF0C2),
                              child: Icon(Icons.edit_note, color: _green),
                            ),
                            title: Text(note['title'] ?? ''),
                            subtitle: Text(
                              note['body'] ?? '',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: () => editNote(existing: note, index: index),
                            trailing: IconButton(
                              tooltip: 'حذف',
                              onPressed: () => deleteNote(index),
                              icon: const Icon(Icons.delete_outline),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
}
, caseSensitive: false).hasMatch(uri.path);
      if (youtubeId == null && !isDirectVideo) {
        if (mounted) {
          setState(() {
            loading = false;
            error = 'رابط الفيديو ليس رابط تشغيل مباشر مدعوماً من مشغّل شغف.';
          });
        }
        return;
      }
      if (youtubeId != null) {
        final nextYoutube = YoutubePlayerController(
          initialVideoId: youtubeId,
          flags: const YoutubePlayerFlags(autoPlay: true, enableCaption: true),
        );
        if (!mounted || !widget.isActive) {
          nextYoutube.dispose();
          return;
        }
        setState(() { youtubeController = nextYoutube; loading = false; });
        return;
      }

      final next = VideoPlayerController.networkUrl(uri!);
      try {
        await next.initialize().timeout(const Duration(seconds: 25));
        await next.setLooping(false);
        await next.setVolume(1.0);
        if (!mounted || !widget.isActive) {
          await next.dispose();
          return;
        }
        await next.play();
        if (!mounted || !widget.isActive) {
          await next.pause();
          await next.dispose();
          return;
        }
        setState(() { controller = next; loading = false; });
      } catch (_) {
        await next.dispose();
        if (mounted) {
          setState(() {
            loading = false;
            error = 'تعذّر تحميل الفيديو. تحقق من اتصال الإنترنت وحاول مجدداً.';
          });
        }
      }
    } finally {
      _initializing = false;
    }
  }

  @override
  void dispose() { controller?.dispose(); youtubeController?.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final player = controller;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.82,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 16, 8),
            child: Row(children: [
              const Icon(Icons.play_circle, color: Colors.white), const SizedBox(width: 8),
              const Expanded(child: Text('مشغّل شغف', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
              const Icon(Icons.swap_vert_rounded, color: Colors.white70, size: 20),
              const SizedBox(width: 4),
              const Text('اسحب للتالي', style: TextStyle(color: Colors.white70, fontSize: 11)),
              IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close, color: Colors.white)),
            ]),
          ),
          Expanded(child: Center(
            child: loading ? const CircularProgressIndicator(color: Colors.white)
              : error != null ? Column(mainAxisSize: MainAxisSize.min, children: [Padding(padding: const EdgeInsets.all(24), child: Text(error!, style: const TextStyle(color: Colors.white), textAlign: TextAlign.center)), OutlinedButton.icon(onPressed: () { setState(() { loading = true; error = null; }); initializeVideo(); }, icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة'))])
              : youtubeController != null ? AspectRatio(aspectRatio: 16 / 9, child: YoutubePlayer(controller: youtubeController!, showVideoProgressIndicator: true))
              : player != null && player.value.isInitialized ? AspectRatio(aspectRatio: player.value.aspectRatio, child: VideoPlayer(player))
              : const SizedBox.shrink(),
          )),
          if (player != null && player.value.isInitialized)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 18),
              child: Column(children: [
                VideoProgressIndicator(player, allowScrubbing: true, colors: const VideoProgressColors(playedColor: Color(0xFFFFB52E), bufferedColor: Colors.white38, backgroundColor: Colors.white24)),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  IconButton(onPressed: () => player.seekTo(player.value.position - const Duration(seconds: 10)), icon: const Icon(Icons.replay_10, color: Colors.white)),
                  ValueListenableBuilder<VideoPlayerValue>(valueListenable: player, builder: (context, value, _) => IconButton.filled(onPressed: () => value.isPlaying ? player.pause() : player.play(), icon: Icon(value.isPlaying ? Icons.pause : Icons.play_arrow))),
                  IconButton(onPressed: () => player.seekTo(player.value.position + const Duration(seconds: 10)), icon: const Icon(Icons.forward_10, color: Colors.white)),
                ]),
                const SizedBox(height: 4),
                Text(widget.video.title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600), textAlign: TextAlign.center),
                const SizedBox(height: 4),
                Text('المصدر: ${widget.video.sourceName}', style: const TextStyle(color: Colors.white60, fontSize: 11), textAlign: TextAlign.center),
              ]),
            ),
        ]),
      ),
    );
  }
}

class AudioLibraryScreen extends StatefulWidget {
  const AudioLibraryScreen({super.key});
  @override
  State<AudioLibraryScreen> createState() => _AudioLibraryScreenState();
}

class _AudioLibraryScreenState extends State<AudioLibraryScreen> {
  final FlutterTts tts = FlutterTts();
  int? playingIndex;
  bool speaking = false;
  final lessons = const <Map<String, String>>[
    {'title': 'رحلة إلى الفضاء', 'category': 'الفضاء', 'body': 'الفضاء واسع جداً، وفيه نجوم وكواكب ومجرات. تدور الأرض حول الشمس، ويستغرق دورانها دورة كاملة سنة واحدة. أما القمر فيدور حول الأرض، ونراه بأشكال مختلفة خلال الشهر.'},
    {'title': 'أسرار الماء على الأرض', 'category': 'الطبيعة', 'body': 'الماء أساس الحياة. تغطي المياه معظم سطح الأرض، ومعظمها ماء مالح في المحيطات. نحتاج إلى الماء العذب للشرب والزراعة، لذلك علينا المحافظة عليه وعدم الإسراف فيه.'},
    {'title': 'كيف يعمل العقل أثناء التعلم؟', 'category': 'التعليم', 'body': 'يتعلم العقل عندما ننتبه ونفهم ونتدرب. يساعد النوم الجيد والتكرار والراحة القصيرة على تثبيت المعلومات. وإذا أخطأنا، نستطيع أن نتعلم من الخطأ ونحاول مرة أخرى.'},
    {'title': 'قيمة الصدق', 'category': 'القيم', 'body': 'الصدق أن نقول الحقيقة ونحافظ على الأمانة في كلامنا وأعمالنا. الشخص الصادق يكسب ثقة الناس، ويشعر بالطمأنينة لأنه لا يحتاج إلى إخفاء الحقيقة.'},
  ];

  @override
  void initState() {
    super.initState();
    tts.setLanguage('ar');
    tts.setSpeechRate(0.45);
    tts.setCompletionHandler(() {
      if (mounted) setState(() { speaking = false; playingIndex = null; });
    });
    tts.setCancelHandler(() {
      if (mounted) setState(() { speaking = false; playingIndex = null; });
    });
  }

  @override
  void dispose() {
    tts.stop();
    super.dispose();
  }

  Future<void> playLesson(int index) async {
    if (playingIndex == index && speaking) {
      await tts.stop();
      if (mounted) setState(() { speaking = false; playingIndex = null; });
      return;
    }
    await tts.stop();
    if (mounted) setState(() { playingIndex = index; speaking = true; });
    try {
      await tts.speak(lessons[index]['body']!);
    } catch (_) {
      if (mounted) setState(() { speaking = false; playingIndex = null; });
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذّر تشغيل القراءة الصوتية. تأكد من توفر صوت عربي على الجهاز.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('المكتبة الصوتية', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        const Text('استمع إلى دروس قصيرة باللغة العربية. تُقرأ النصوص بصوت الجهاز.'),
        const SizedBox(height: 12),
        ...List.generate(lessons.length, (index) {
          final lesson = lessons[index];
          final active = playingIndex == index && speaking;
          return Card(
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: const Color(0xFFFFF0C2),
                child: Icon(active ? Icons.graphic_eq : Icons.headphones, color: _green),
              ),
              title: Text(lesson['title']!, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(lesson['category']!),
              trailing: IconButton(
                tooltip: active ? 'إيقاف' : 'استمع',
                onPressed: () => playLesson(index),
                icon: Icon(active ? Icons.stop_circle : Icons.play_circle_fill, color: _green, size: 32),
              ),
              onTap: () => playLesson(index),
            ),
          );
        }),
        const SizedBox(height: 12),
        const Text('ملاحظة: جودة الصوت وتوفر النطق العربي يعتمدان على محرك تحويل النص إلى كلام المثبّت في الهاتف.'),
      ],
    ),
  );
}

class NotesLibraryScreen extends StatefulWidget {
  const NotesLibraryScreen({super.key});

  @override
  State<NotesLibraryScreen> createState() => _NotesLibraryScreenState();
}

class _NotesLibraryScreenState extends State<NotesLibraryScreen> {
  List<Map<String, String>> notes = [];
  bool loading = true;

  @override
  void initState() {
    super.initState();
    restoreNotes();
  }

  Future<void> restoreNotes() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('shaghaf_notes') ?? '[]';
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      notes = decoded.map((item) => Map<String, String>.from(item as Map)).toList();
    } catch (_) {
      notes = [];
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> persistNotes() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('shaghaf_notes', jsonEncode(notes));
  }

  Future<void> editNote({Map<String, String>? existing, int? index}) async {
    final titleController = TextEditingController(text: existing?['title'] ?? '');
    final bodyController = TextEditingController(text: existing?['body'] ?? '');
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(existing == null ? 'كتابة جديدة' : 'تعديل الكتابة'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleController,
                  decoration: const InputDecoration(labelText: 'العنوان'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: bodyController,
                  minLines: 5,
                  maxLines: 9,
                  decoration: const InputDecoration(
                    labelText: 'اكتب فكرتك أو قصتك أو ملاحظتك',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () {
                if (bodyController.text.trim().isEmpty) return;
                Navigator.pop(dialogContext, {
                  'title': titleController.text.trim().isEmpty ? 'كتابة بلا عنوان' : titleController.text.trim(),
                  'body': bodyController.text.trim(),
                });
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
    titleController.dispose();
    bodyController.dispose();
    if (result == null) return;
    setState(() {
      if (index == null) {
        notes.insert(0, result);
      } else {
        notes[index] = result;
      }
    });
    await persistNotes();
  }

  Future<void> deleteNote(int index) async {
    setState(() => notes.removeAt(index));
    await persistNotes();
  }

  @override
  Widget build(BuildContext context) => loading
      ? const Center(child: CircularProgressIndicator())
      : Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Row(
                children: [
                  const Expanded(
                    child: Text('دفتر أفكاري', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                  ),
                  FilledButton.icon(
                    onPressed: () => editNote(),
                    icon: const Icon(Icons.add),
                    label: const Text('كتابة جديدة'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: notes.isEmpty
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text('ابدأ بكتابة قصة أو فكرة أو ملاحظة. سيتم حفظ كتاباتك على هذا الجهاز.'),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: notes.length,
                      itemBuilder: (context, index) {
                        final note = notes[index];
                        return Card(
                          child: ListTile(
                            leading: const CircleAvatar(
                              backgroundColor: Color(0xFFFFF0C2),
                              child: Icon(Icons.edit_note, color: _green),
                            ),
                            title: Text(note['title'] ?? ''),
                            subtitle: Text(
                              note['body'] ?? '',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: () => editNote(existing: note, index: index),
                            trailing: IconButton(
                              tooltip: 'حذف',
                              onPressed: () => deleteNote(index),
                              icon: const Icon(Icons.delete_outline),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
}
, caseSensitive: false)
      .hasMatch(uri.path);
}
class VideoLibraryScreen extends StatefulWidget {
  const VideoLibraryScreen({super.key, this.initialQuery = ''});
  final String initialQuery;
  @override
  State<VideoLibraryScreen> createState() => _VideoLibraryScreenState();
}

class _VideoLibraryScreenState extends State<VideoLibraryScreen> with WidgetsBindingObserver {
  String query = '';
  final TextEditingController searchController = TextEditingController();
  List<ShaghafVideo> remoteVideos = [];
  bool loadingRemote = false;
  bool hasMoreRemote = false;
  static const int _pageSize = 30;
  bool connected = false;
  String? connectionMessage;
  final stt.SpeechToText _speech = stt.SpeechToText();
  bool _speechAvailable = false;
  bool _listening = false;
  Timer? _connectionRetryTimer;
  int _publishedOffset = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    query = widget.initialQuery;
    searchController.text = query;
    unawaited(_initializeVoiceSearch());
    unawaited(recordShaghafBrowseEvent('feed_open'));
    _restoreSavedVideos();
    unawaited(_showCachedFeedIfAvailable());
    refreshOnlineVideos();
    // Retry the online library periodically so a connection restored after
    // opening the screen is picked up without requiring an app restart.
    _connectionRetryTimer = Timer.periodic(const Duration(seconds: 25), (_) {
      if (mounted && !connected && !loadingRemote) refreshOnlineVideos();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted && !loadingRemote) {
      refreshOnlineVideos();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _connectionRetryTimer?.cancel();
    _speech.stop();
    searchController.dispose();
    super.dispose();
  }

  Future<void> _initializeVoiceSearch() async {
    try {
      final available = await _speech.initialize(
        onStatus: (status) { if (mounted) setState(() => _listening = status == 'listening'); },
        onError: (_) { if (mounted) setState(() => _listening = false); },
      );
      if (mounted) setState(() => _speechAvailable = available);
    } catch (_) { if (mounted) setState(() => _speechAvailable = false); }
  }

  Future<void> _toggleVoiceSearch() async {
    if (_listening) { await _speech.stop(); if (mounted) setState(() => _listening = false); return; }
    if (!_speechAvailable) await _initializeVoiceSearch();
    if (!_speechAvailable) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('البحث الصوتي غير متاح على هذا الجهاز حالياً.')));
      return;
    }
    await _speech.listen(
      localeId: 'ar',
      listenFor: const Duration(seconds: 25),
      pauseFor: const Duration(seconds: 3),
      onResult: (result) {
        if (!mounted) return;
        final words = result.recognizedWords.trim();
        searchController.value = TextEditingValue(text: words, selection: TextSelection.collapsed(offset: words.length));
        setState(() => query = words);
        if (result.finalResult && words.length >= 2) searchVideos(words);
      },
    );
    if (mounted) setState(() => _listening = true);
  }

  bool isExternalSuggestions = false;
  bool showSavedOnly = false;
  final Set<String> savedVideoUrls = <String>{};
  final List<ShaghafVideo> savedVideos = <ShaghafVideo>[];

  // Keep a small on-device copy of already-published metadata. This lets
  // the feed remain browsable when Supabase is temporarily unavailable.
  static const String _feedCacheKey = 'shaghaf_published_feed_cache_v1';
  static const int _maxCachedFeedItems = 80;

  Future<void> _savePublishedFeedCache(List<ShaghafVideo> videos) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = videos.take(_maxCachedFeedItems).map((v) => {
        'title': v.title,
        'description': v.description.length > 700 ? v.description.substring(0, 700) : v.description,
        'category': v.category,
        'thumbnail': v.thumbnail,
        'videoUrl': v.videoUrl,
        'sourceName': v.sourceName,
      }).toList();
      await prefs.setString(_feedCacheKey, jsonEncode(payload));
    } catch (_) {
      // A full device or unavailable local storage must not interrupt browsing.
    }
  }

  Future<List<ShaghafVideo>> _readPublishedFeedCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_feedCacheKey);
      if (raw == null || raw.isEmpty) return <ShaghafVideo>[];
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded.map((item) {
        final v = Map<String, dynamic>.from(item as Map);
        return ShaghafVideo(
          title: (v['title'] ?? '').toString(),
          description: (v['description'] ?? '').toString(),
          category: (v['category'] ?? 'متنوع').toString(),
          thumbnail: (v['thumbnail'] ?? '').toString(),
          videoUrl: (v['videoUrl'] ?? '').toString(),
          sourceName: (v['sourceName'] ?? 'نسخة محفوظة على الجهاز').toString(),
        );
      }).where((v) => v.title.isNotEmpty && _isSupportedPlaybackUrl(v.videoUrl) &&
          !isShaghafBlockedSearch('${v.title} ${v.description} ${v.category}')).toList();
    } catch (_) {
      return <ShaghafVideo>[];
    }
  }

  Future<void> _showCachedFeedIfAvailable() async {
    final cached = await _readPublishedFeedCache();
    if (!mounted || cached.isEmpty || remoteVideos.isNotEmpty) return;
    // Cached feed items were already returned by a provider; do not apply a
    // second exact-text match that can hide translated/related search results.
    final visible = cached;
    if (visible.isEmpty || !mounted || remoteVideos.isNotEmpty) return;
    setState(() {
      remoteVideos = visible;
      connected = false;
      connectionMessage = 'تعذر الاتصال مؤقتاً؛ نعرض نسخة محفوظة من فيديوهات سبق نشرها. قد لا تعمل بعض الروابط حتى عودة المصدر.';
    });
  }

  Future<void> _restoreSavedVideos() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('shaghaf_saved_videos') ?? '[]';
    try {
      final values = (jsonDecode(raw) as List).map((item) => Map<String, dynamic>.from(item as Map));
      if (!mounted) return;
      setState(() {
        savedVideos
          ..clear()
          ..addAll(values.map((v) => ShaghafVideo(
            title: (v['title'] ?? '').toString(),
            description: (v['description'] ?? '').toString(),
            category: (v['category'] ?? '').toString(),
            thumbnail: (v['thumbnail'] ?? '').toString(),
            videoUrl: (v['videoUrl'] ?? '').toString(),
            sourceName: (v['sourceName'] ?? '').toString(),
          )));
        savedVideoUrls
          ..clear()
          ..addAll(savedVideos.map((v) => v.videoUrl));
      });
    } catch (_) {
      final legacy = prefs.getStringList('shaghaf_saved_video_urls') ?? <String>[];
      if (mounted) setState(() => savedVideoUrls.addAll(legacy));
    }
  }

  Future<void> _toggleSavedVideo(ShaghafVideo video) async {
    final url = video.videoUrl.trim();
    if (url.isEmpty) return;
    setState(() {
      if (savedVideoUrls.contains(url)) {
        savedVideoUrls.remove(url);
      } else {
        savedVideoUrls.add(url);
      }
    });
    if (savedVideoUrls.contains(url) && !savedVideos.any((v) => v.videoUrl == url)) {
      savedVideos.insert(0, video);
    } else if (!savedVideoUrls.contains(url)) {
      savedVideos.removeWhere((v) => v.videoUrl == url);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('shaghaf_saved_videos', jsonEncode(savedVideos.map((v) => {
      'title': v.title, 'description': v.description, 'category': v.category,
      'thumbnail': v.thumbnail, 'videoUrl': v.videoUrl, 'sourceName': v.sourceName,
    }).toList()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(savedVideoUrls.contains(url) ? 'تم حفظ الفيديو في المحفوظات' : 'تمت إزالة الفيديو من المحفوظات'),
      duration: const Duration(seconds: 2),
    ));
  }


  Future<void> _shareVideo(ShaghafVideo video) async {
    final url = video.videoUrl.trim();
    if (url.isEmpty) return;
    final message = '${video.title}\n\nشاهد هذا الفيديو عبر منصة شغف:\n$url';
    await Share.share(message, subject: video.title);
  }

  bool _blockedWarningShown = false;
  int _categoryPriority(String category) {
    if (const {'القرآن الكريم','تحفيظ القرآن والتجويد','الدين والأخلاق',
      'قصص الأنبياء والصالحين','قصص النساء والصالحات'}.contains(category)) return 0;
    if (const {'التربية والقيم والأسرة','مهارات الحياة للفتيات',
      'تعليم الأطفال والكرتون الهادف','الطبخ','الخياطة'}.contains(category)) return 1;
    if (const {'التعليم والمعرفة','التحفيز والدراسة','المشاريع والابتكار',
      'الاختراعات والهندسة','العلوم والاكتشاف'}.contains(category)) return 2;
    if (const {'الأخبار اليومية الموثوقة','ترندات اليوم المفيدة'}.contains(category)) return 3;
    if (const {'الفكاهة النظيفة','الطبيعة والوثائقيات'}.contains(category)) return 4;
    return 4;
  }


  Future<void> _showBlockedSearchWarning() async {
    if (!mounted || _blockedWarningShown) return;
    _blockedWarningShown = true;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.shield_outlined, color: Colors.red, size: 34),
        title: const Text('تنبيه من منصة شغف'),
        content: const Text(
          'تعذر تنفيذ هذا البحث لأنه يتضمن كلمات أو عبارات تقود إلى محتوى مخالف أو غير مناسب. '
          'تحافظ منصة شغف على بيئة آمنة ومحترمة للأطفال والعائلات، وتحظر البحث عن العري والمحتوى الجنسي والإيحائي والاحتيال والعنف الصادم. '
          'يرجى اختيار موضوع تعليمي أو ديني أو أخلاقي أو إبداعي.',
          textAlign: TextAlign.right,
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('فهمت'),
          ),
        ],
      ),
    );
  }

  // Fetch external YouTube suggestions through the Shaghaf Edge Function.
  // The API key stays on the server; these items are never labeled as reviewed.
  Future<List<ShaghafVideo>> _fetchYouTubeFallback(String searchTerm) async {
    final term = searchTerm.trim().isEmpty
        ? 'تعليم العلوم والفضاء والاختراعات للأطفال والطلاب'
        : searchTerm.trim();
    if (term.isEmpty || isShaghafBlockedSearch(term)) {
      return <ShaghafVideo>[];
    }
    final backendReady = await initializeShaghafBackend()
        .timeout(const Duration(seconds: 10), onTimeout: () => false);
    if (!backendReady) return <ShaghafVideo>[];
    try {
      final response = await Supabase.instance.client.functions.invoke(
        'youtube-search',
        body: <String, dynamic>{'q': term, 'maxResults': 20},
      );
      final payload = response.data;
      if (payload is! Map) return <ShaghafVideo>[];
      final prefs = await SharedPreferences.getInstance();
      if (payload['quotaExceeded'] == true) {
        final retryAt = (payload['retryAt'] as num?)?.toInt();
        if (retryAt != null) {
          await prefs.setInt('shaghaf_youtube_quota_retry_at', retryAt);
        }
        return <ShaghafVideo>[];
      }
      await prefs.remove('shaghaf_youtube_quota_retry_at');
      final rawItems = payload['items'];
      if (rawItems is! List) return <ShaghafVideo>[];
      return rawItems.map<ShaghafVideo>((item) {
        final data = Map<String, dynamic>.from(item as Map);
        final url = (data['videoUrl'] ?? '').toString().trim();
        final title = (data['title'] ?? '').toString().trim();
        final description = (data['description'] ?? '').toString().trim();
        final category = (data['category'] ?? 'مقترحات YouTube').toString();
        return ShaghafVideo(
          title: title,
          description: description,
          category: category,
          thumbnail: (data['thumbnail'] ?? '').toString(),
          videoUrl: url,
          sourceName: 'YouTube • مقترح خارجي غير معتمد من شغف',
        );
      }).where((video) => video.title.isNotEmpty &&
          YoutubePlayer.convertUrlToId(video.videoUrl) != null &&
          !isShaghafBlockedSearch('${video.title} ${video.description} ${video.category}')).toList();
    } catch (_) {
      // YouTube is optional: a failed external source must not break the app.
      return <ShaghafVideo>[];
    }
  }

  // Public video providers are the primary discovery path; YouTube is optional fallback only.
  // External results remain clearly labeled as unreviewed suggestions.
  Future<List<ShaghafVideo>> _fetchExternalSuggestions(String searchTerm) async {
    final term = searchTerm.trim().isEmpty
        ? 'علوم وفضاء وتعليم للأطفال'
        : searchTerm.trim();
    if (term.length < 2 || isShaghafBlockedSearch(term)) {
      return <ShaghafVideo>[];
    }
    final backendReady = await initializeShaghafBackend()
        .timeout(const Duration(seconds: 10), onTimeout: () => false);
    if (!backendReady) return <ShaghafVideo>[];

    final prefs = await SharedPreferences.getInstance();
    final cacheId = base64Url.encode(utf8.encode(term.toLowerCase())).replaceAll('=', '');
    final cacheKey = 'shaghaf_external_suggestions_$cacheId';
    var results = <ShaghafVideo>[];

    // 1) Use the external media-search engine first. This avoids
    // spending YouTube quota or waiting for a quota-limited provider.
    try {
      final response = await Supabase.instance.client.functions.invoke(
        'free-media-search',
        body: <String, dynamic>{'q': term},
      );
      final payload = response.data;
      if (payload is Map && payload['items'] is List) {
        results = (payload['items'] as List).map<ShaghafVideo>((item) {
          final data = Map<String, dynamic>.from(item as Map);
          final source = (data['source'] ?? 'مصدر خارجي').toString();
          return ShaghafVideo(
            title: (data['title'] ?? '').toString().trim(),
            description: (data['description'] ?? '').toString().trim(),
            category: (data['category'] ?? 'محتوى مفتوح').toString(),
            thumbnail: (data['thumbnail'] ?? '').toString(),
            videoUrl: (data['videoUrl'] ?? '').toString().trim(),
            sourceName: '$source • مقترح خارجي غير معتمد من شغف',
          );
        }).where((video) => video.title.isNotEmpty &&
            video.videoUrl.startsWith('https://') &&
            !isShaghafBlockedSearch('${video.title} ${video.description} ${video.category}') &&
            (YoutubePlayer.convertUrlToId(video.videoUrl) != null ||
                RegExp(r'\.(mp4|m4v|webm|ogv|m3u8)(?:$|\?)', caseSensitive: false).hasMatch(video.videoUrl))).toList();
      }
    } catch (_) {
      // Free providers can fail independently; continue to cache/optional fallback.
    }

    if (results.isNotEmpty) {
      try {
        await prefs.setString(cacheKey, jsonEncode({
          'savedAt': DateTime.now().millisecondsSinceEpoch,
          'items': results.map((v) => {
            'title': v.title, 'description': v.description, 'category': v.category,
            'thumbnail': v.thumbnail, 'videoUrl': v.videoUrl, 'sourceName': v.sourceName,
          }).toList(),
        }));
      } catch (_) {
        // Cache storage is optional.
      }
      return results;
    }

    // 2) Reuse recent external-source results if the providers are temporarily down.
    try {
      final cached = prefs.getString(cacheKey);
      if (cached != null) {
        final decoded = jsonDecode(cached) as Map<String, dynamic>;
        final savedAt = (decoded['savedAt'] as num?)?.toInt() ?? 0;
        if (DateTime.now().millisecondsSinceEpoch - savedAt <
            const Duration(hours: 12).inMilliseconds) {
          final values = decoded['items'] as List<dynamic>? ?? <dynamic>[];
          final restored = values.map<ShaghafVideo>((item) {
            final data = Map<String, dynamic>.from(item as Map);
            return ShaghafVideo(
              title: (data['title'] ?? '').toString(),
              description: (data['description'] ?? '').toString(),
              category: (data['category'] ?? '').toString(),
              thumbnail: (data['thumbnail'] ?? '').toString(),
              videoUrl: (data['videoUrl'] ?? '').toString(),
              sourceName: (data['sourceName'] ?? '').toString(),
            );
          }).where((v) => v.title.isNotEmpty && v.videoUrl.startsWith('https://') &&
              !isShaghafBlockedSearch('${v.title} ${v.description} ${v.category}')).toList();
          if (restored.isNotEmpty) return restored;
        }
      }
    } catch (_) {
      // Ignore malformed or expired cache.
    }

    // 3) YouTube is a last-resort optional source, never a dependency.
    final youtubeRetryAt = prefs.getInt('shaghaf_youtube_quota_retry_at') ?? 0;
    if (DateTime.now().millisecondsSinceEpoch >= youtubeRetryAt) {
      final youtubeResults = await _fetchYouTubeFallback(term);
      if (youtubeResults.isNotEmpty) return youtubeResults;
    }
    return <ShaghafVideo>[];
  }

  // Members search only videos that have passed Shaghaf's admin review.
  Future<void> searchVideos(String searchTerm) async {
    final term = searchTerm.trim();
    if (term.isEmpty || loadingRemote) return;
    if (isShaghafBlockedSearch(term)) {
      await _showBlockedSearchWarning();
      return;
    }
    _blockedWarningShown = false;
    unawaited(recordShaghafBrowseEvent('search', category: 'بحث الفيديوهات'));
    setState(() {
      query = term;
      _publishedOffset = 0;
      loadingRemote = true;
      isExternalSuggestions = false;
      connectionMessage = null;
      remoteVideos = [];
    });
    try {
      if (!shaghafBackendReady && shaghafBackendConfigured) await initializeShaghafBackend();
      if (!shaghafBackendReady) throw StateError('Shaghaf backend is not ready');
      List<dynamic> rows;
      try {
        rows = await Supabase.instance.client.rpc('search_published_videos', params: {
          'p_query': term, 'p_category': null, 'p_limit': _pageSize, 'p_offset': 0,
        }) as List<dynamic>;
      } catch (_) {
        // Keep published-video search working if the optional RPC is not deployed.
        // The fallback still reads only rows explicitly approved by Shaghaf.
        rows = await Supabase.instance.client
            .from('videos')
            .select('title,description,category,language,video_url,created_at')
            .eq('status', 'published')
            .order('created_at', ascending: false)
            .limit(_pageSize);
      }
      final found = rows.map<ShaghafVideo>((row) {
        final data = Map<String, dynamic>.from(row as Map);
        final url = (data['video_url'] ?? '').toString().trim();
        final youtubeId = YoutubePlayer.convertUrlToId(url);
        return ShaghafVideo(
          title: (data['title'] ?? '').toString(),
          description: (data['description'] ?? '').toString(),
          category: (data['category'] ?? 'متنوع').toString(),
          thumbnail: youtubeId == null ? '' : 'https://img.youtube.com/vi/$youtubeId/hqdefault.jpg',
          videoUrl: url,
          sourceName: 'منصة شغف • ' + (data['language'] ?? 'العربية').toString(),
        );
      }).where((video) => video.title.isNotEmpty && video.videoUrl.startsWith('https://') &&
          (YoutubePlayer.convertUrlToId(video.videoUrl) != null ||
              RegExp(r'\.(mp4|m4v|webm|ogv|m3u8)(?:$|\?)', caseSensitive: false).hasMatch(video.videoUrl)) &&
          !isShaghafBlockedSearch('${video.title} ${video.description} ${video.category}')).toList();
      found.sort((a, b) => _categoryPriority(a.category).compareTo(_categoryPriority(b.category)));
      _publishedOffset = rows.length;
      // Always ask the free external providers too; published Shaghaf
      // results must never prevent the feed from being filled.
      final suggestions = await _fetchExternalSuggestions(term);
      final seenUrls = <String>{};
      final combined = <ShaghafVideo>[
        ...found.where((video) => seenUrls.add(video.videoUrl)),
        ...suggestions.where((video) => seenUrls.add(video.videoUrl)),
      ];
      if (mounted) setState(() {
        remoteVideos = combined;
        isExternalSuggestions = suggestions.isNotEmpty;
        hasMoreRemote = found.isNotEmpty && rows.length == _pageSize;
        connected = true;
        connectionMessage = combined.isEmpty
          ? 'لا توجد نتائج من شغف أو مصادر الفيديو المتنوعة لهذا البحث حالياً.'
          : suggestions.isNotEmpty
              ? 'نعرض فيديوهات شغف المنشورة أولاً، ثم مقترحات خارجية غير مراجعة.'
              : 'هذه نتائج منشورة بعد مراجعة شغف.';
      });
    } catch (e) {
      final suggestions = await _fetchExternalSuggestions(term);
      if (mounted) setState(() {
        remoteVideos = suggestions;
        isExternalSuggestions = suggestions.isNotEmpty;
        hasMoreRemote = false;
        connected = false;
        connectionMessage = suggestions.isNotEmpty
            ? 'هذه مقترحات من مصادر خارجية وليست فيديوهات منشورة أو مراجعة من شغف.'
            : 'تعذّر البحث حالياً. تحقق من اتصال الإنترنت وإعداد خدمة البحث.';
      });
    } finally {
      if (mounted) setState(() => loadingRemote = false);
    }
  }
  Future<void> refreshOnlineVideos({bool loadMore = false}) async {
    if (loadingRemote) return;
    if (!loadMore) _publishedOffset = 0;
    if (query.trim().isNotEmpty && isShaghafBlockedSearch(query)) {
      if (mounted) setState(() {
        remoteVideos = [];
        hasMoreRemote = false;
        connected = true;
        connectionMessage = 'تم إيقاف البحث لحماية مستخدمي منصة شغف.';
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_showBlockedSearchWarning());
      });
      return;
    }
    if (mounted) {
      setState(() {
        loadingRemote = true;
        connectionMessage = null;
      });
    }
    try {
      // Initialize the backend after the screen has already entered its loading
      // state, so users never mistake a slow startup for an empty library.
      if (!shaghafBackendReady && shaghafBackendConfigured) {
        await initializeShaghafBackend();
        for (var attempt = 0; attempt < 30 && !shaghafBackendReady; attempt++) {
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
      }
      if (!shaghafBackendReady) {
        throw StateError('Shaghaf backend is not ready');
      }

      final client = Supabase.instance.client;
      final offset = loadMore ? _publishedOffset : 0;
      List<dynamic> rows;

      // Prefer the paginated search RPC. If it has not been deployed in the
      // connected Supabase project yet, fall back to the published table query.
      try {
        rows = await client.rpc('search_published_videos', params: {
          'p_query': query.trim(),
          'p_category': null,
          'p_limit': _pageSize,
          'p_offset': offset,
        }) as List<dynamic>;
      } catch (_) {
        rows = await client
            .from('videos')
            .select('title,description,category,language,video_url,created_at')
            .eq('status', 'published')
            .order('created_at', ascending: false)
            .range(offset, offset + _pageSize - 1);
      }

      final libraryItems = rows.map<ShaghafVideo>((row) {
        final data = Map<String, dynamic>.from(row);
        final videoUrl = (data['video_url'] ?? '').toString().trim();
        final youtubeId = YoutubePlayer.convertUrlToId(videoUrl);
        return ShaghafVideo(
          title: (data['title'] ?? '').toString(),
          description: (data['description'] ?? '').toString(),
          category: (data['category'] ?? 'متنوع').toString(),
          thumbnail: youtubeId == null
              ? ''
              : 'https://img.youtube.com/vi/$youtubeId/hqdefault.jpg',
          videoUrl: videoUrl,
          sourceName: 'مكتبة شغف • ${data['language'] ?? 'العربية'}',
        );
      }).where((video) =>
          video.title.isNotEmpty &&
          _isSupportedPlaybackUrl(video.videoUrl) &&
          !isShaghafBlockedSearch('${video.title} ${video.description} ${video.category}')).toList();
      libraryItems.sort((a, b) => _categoryPriority(a.category).compareTo(_categoryPriority(b.category)));
      _publishedOffset = offset + rows.length;

      // Cache only rows returned by the published-only query/RPC.
      if (libraryItems.isNotEmpty) await _savePublishedFeedCache(libraryItems);

      // On the first page, always combine Shaghaf publications with the
      // free external providers. Keep Shaghaf items first and deduplicate URLs.
      final items = libraryItems;
      final suggestions = loadMore ? <ShaghafVideo>[] : await _fetchExternalSuggestions(query);
      final seenUrls = loadMore
          ? <String>{...remoteVideos.map((v) => v.videoUrl)}
          : <String>{};
      final combined = loadMore
          ? <ShaghafVideo>[
              ...remoteVideos,
              ...items.where((video) => seenUrls.add(video.videoUrl)),
            ]
          : <ShaghafVideo>[
              ...items.where((video) => seenUrls.add(video.videoUrl)),
              ...suggestions.where((video) => seenUrls.add(video.videoUrl)),
            ];

      if (mounted) {
        setState(() {
          remoteVideos = combined;
          isExternalSuggestions = combined.any((v) => v.sourceName.contains('مقترح خارجي'));
          hasMoreRemote = items.isNotEmpty && rows.length == _pageSize;
          connected = true;
          if (remoteVideos.isEmpty) {
            connectionMessage = 'لا توجد فيديوهات متاحة حالياً من شغف أو مصادر الفيديو المتنوعة.';
          } else if (isExternalSuggestions) {
            connectionMessage = 'فيديوهات شغف المنشورة أولاً، تليها مقترحات خارجية لم تُراجع أو تُنشر من شغف.';
          } else {
            connectionMessage = 'هذه فيديوهات شغف المنشورة.';
          }
        });
      }
    } catch (e) {
      final suggestions = await _fetchExternalSuggestions(query);
      if (suggestions.isNotEmpty && mounted) {
        setState(() {
          remoteVideos = suggestions;
          isExternalSuggestions = true;
          hasMoreRemote = false;
          connected = false;
          connectionMessage = 'تعذر خادم شغف؛ نعرض مقترحات خارجية، وهي غير مراجعة أو منشورة من شغف.';
        });
      } else {
        await _showCachedFeedIfAvailable();
        if (mounted) {
          final detail = e is PostgrestException
              ? 'قاعدة البيانات (' + (e.code ?? 'بدون رمز') + '): ' + e.message
              : 'نوع الخطأ: ' + e.runtimeType.toString();
          setState(() {
            connected = false;
            connectionMessage = remoteVideos.isNotEmpty
                ? 'الاتصال بالخادم متوقف مؤقتاً؛ نعرض بيانات محفوظة من فيديوهات سبق نشرها. قد لا تعمل بعض الروابط حتى عودة المصدر.'
                : 'تعذّر جلب الفيديوهات من خادم شغف. ' + detail;
          });
        }
      }
    } finally {
      if (mounted) setState(() => loadingRemote = false);
    }
  }

  List<ShaghafVideo> get allVideos => remoteVideos;

  List<ShaghafVideo> get filteredVideos {
    final q = query.trim().toLowerCase();
    final source = showSavedOnly ? savedVideos : allVideos;
    return source.where((video) {
      if (showSavedOnly && !savedVideoUrls.contains(video.videoUrl)) return false;
      // Search engines may translate Arabic queries into English keywords.
      // Their returned results are authoritative; only filter saved items locally.
      if (!showSavedOnly || q.isEmpty) return true;
      final text = '${video.title} ${video.description} ${video.category} ${video.sourceName}'.toLowerCase();
      return text.contains(q);
    }).toList();
  }

  Future<void> openVideo(int index, List<ShaghafVideo> videos) async {
    if (index < 0 || index >= videos.length) return;
    final selected = videos[index];
    if (selected.sourceName.contains('مقترح خارجي غير معتمد')) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('هذا مقترح خارجي لم تراجعه شغف بعد؛ لن يُشغّل قبل اعتماده من الإدارة.'),
        duration: Duration(seconds: 3),
      ));
      return;
    }
    // Opening a video must not remove it from the feed or change pagination.
    final playerItems = List<ShaghafVideo>.unmodifiable(videos);
    await showModalBottomSheet<void>(
      context: context, isScrollControlled: true, useSafeArea: true,
      backgroundColor: Colors.black,
      builder: (context) => _ShaghafVideoPlayer(videos: playerItems, initialIndex: index),
    );
  }

  @override
  Widget build(BuildContext context) {
    final videos = filteredVideos;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: RefreshIndicator(
        onRefresh: refreshOnlineVideos,
        child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('اكتشف وشاهد', style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold)),
                const SizedBox(height: 5),
                Text(connected ? 'فيديوهات من شغف ومصادر فيديو متنوعة' : 'اكتشف المحتوى المفيد عبر الإنترنت', style: const TextStyle(color: Colors.black54)),
                if (loadingRemote) const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator()),
                if (connectionMessage != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(connectionMessage!, style: const TextStyle(color: Colors.orange, fontSize: 12))),
                const SizedBox(height: 12),
                Wrap(spacing: 8, children: [
                  ChoiceChip(label: const Text('كل الفيديوهات'), selected: !showSavedOnly, onSelected: (_) => setState(() => showSavedOnly = false)),
                  ChoiceChip(label: Text('المحفوظات (${savedVideoUrls.length})'), selected: showSavedOnly, onSelected: (_) => setState(() => showSavedOnly = true)),
                ]),
                const SizedBox(height: 14),
                TextField(
                  controller: searchController,
                  onChanged: (value) => setState(() { query = value; _blockedWarningShown = false; }),
                  onSubmitted: (value) => searchVideos(value),
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: 'ابحث في فيديوهات شغف ومصادر الفيديو المتنوعة...' , prefixIcon: const Icon(Icons.search),
                    suffixIcon: Row(mainAxisSize: MainAxisSize.min, children: [
                      IconButton(
                        tooltip: _listening ? 'إيقاف البحث الصوتي' : 'البحث بالصوت',
                        onPressed: _toggleVoiceSearch,
                        icon: Icon(_listening ? Icons.mic : Icons.mic_none,
                          color: _listening ? Colors.red : _green),
                      ),
                      IconButton(icon: const Icon(Icons.arrow_forward), onPressed: () => searchVideos(searchController.text)),
                    ]),
                    filled: true, fillColor: Colors.white,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                  ),
                ),
                const SizedBox(height: 12),
              ]),
            ),
          ),
          if (videos.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 16),
              sliver: SliverList(delegate: SliverChildBuilderDelegate((context, index) {
                final video = videos[index];
                return Card(
                  clipBehavior: Clip.antiAlias, margin: const EdgeInsets.only(bottom: 16),
                  child: InkWell(
                    onTap: () => openVideo(index, videos),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      AspectRatio(
                        aspectRatio: 16 / 9,
                        child: Stack(fit: StackFit.expand, children: [
                          video.thumbnail.isEmpty
                              ? Container(color: const Color(0xFF102C43), child: const Icon(Icons.public, color: Colors.white, size: 64))
                              : Image.network(video.thumbnail, fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => Container(color: const Color(0xFF102C43), child: const Icon(Icons.public, color: Colors.white, size: 64))),
                          Container(color: Colors.black.withValues(alpha: 0.16)),
                          const Center(child: CircleAvatar(radius: 30, backgroundColor: Colors.white, child: Icon(Icons.play_arrow_rounded, size: 42, color: _green))),
                          Positioned(top: 10, left: 10, child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                            decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(20)),
                            child: const Row(mainAxisSize: MainAxisSize.min, children: [
                              Icon(Icons.swipe_up_rounded, color: Colors.white, size: 16),
                              SizedBox(width: 4),
                              Text('اسحب للتقليب', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
                            ]),
                          )),
                          Positioned(bottom: 10, right: 10, child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                            decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(6)),
                            child: const Text('شاهد الآن', style: TextStyle(color: Colors.white, fontSize: 11)),
                          )),
                        ]),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          const CircleAvatar(backgroundColor: Color(0xFFFFF0C2), child: Icon(Icons.rocket_launch, color: _green)),
                          const SizedBox(width: 11),
                          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(video.title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                            const SizedBox(height: 5),
                            Text(video.description, style: const TextStyle(color: Colors.black54, height: 1.4)),
                            const SizedBox(height: 7),
                            Text('${video.sourceName}  •  ${video.category}', style: const TextStyle(color: _green, fontSize: 11)),
                          ])),
                          IconButton(
                            tooltip: 'مشاركة الفيديو',
                            onPressed: () => _shareVideo(video),
                            icon: const Icon(Icons.share_rounded, color: _green, size: 25),
                          ),
                          IconButton(
                            tooltip: savedVideoUrls.contains(video.videoUrl) ? 'إزالة من المحفوظات' : 'حفظ الفيديو',
                            onPressed: () => _toggleSavedVideo(video),
                            icon: Icon(savedVideoUrls.contains(video.videoUrl) ? Icons.bookmark : Icons.bookmark_border, color: _green, size: 28),
                          ),
                        ]),
                      ),
                    ]),
                  ),
                );
              }, childCount: videos.length)),
            ),
          if (hasMoreRemote)
            SliverToBoxAdapter(child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
              child: OutlinedButton.icon(
                onPressed: loadingRemote ? null : () => refreshOnlineVideos(loadMore: true),
                icon: const Icon(Icons.expand_more),
                label: Text(loadingRemote ? 'جارٍ التحميل...' : 'تحميل المزيد من الإنترنت'),
              ),
            )),
          if (videos.isEmpty)
            SliverFillRemaining(hasScrollBody: false, child: Center(child: Text(showSavedOnly ? 'لا توجد فيديوهات محفوظة بعد. اضغط علامة الحفظ على أي فيديو لإضافته هنا.' : (isExternalSuggestions ? 'لا توجد نتائج لهذا البحث. جرّب كلمات أخرى.' : 'لا توجد فيديوهات متاحة حالياً. جرّب تحديث الصفحة أو تغيير كلمات البحث.')))),
          const SliverToBoxAdapter(child: Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 22),
            child: Text('تُميّز شغف بوضوح بين الفيديوهات المنشورة بعد المراجعة والمقترحات الخارجية التي لم تعتمدها المنصة.',
              textAlign: TextAlign.center, style: TextStyle(color: Colors.black54, fontSize: 12, height: 1.5)),
          )),
        ],
      ),
      ),
    );
  }
}

class _ShaghafVideoPlayer extends StatefulWidget {
  const _ShaghafVideoPlayer({required this.videos, required this.initialIndex});
  final List<ShaghafVideo> videos;
  final int initialIndex;
  @override
  State<_ShaghafVideoPlayer> createState() => _ShaghafVideoPlayerState();
}

class _ShaghafVideoPlayerState extends State<_ShaghafVideoPlayer> {
  late final PageController pageController;
  late int activeIndex;

  @override
  void initState() {
    super.initState();
    activeIndex = widget.initialIndex;
    pageController = PageController(initialPage: widget.initialIndex);
  }

  @override
  void dispose() {
    pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: MediaQuery.of(context).size.height * 0.82,
    child: PageView.builder(
      controller: pageController,
      scrollDirection: Axis.vertical,
      onPageChanged: (index) => setState(() => activeIndex = index),
      itemCount: widget.videos.length,
      itemBuilder: (context, index) => _ShaghafVideoPage(
        key: ValueKey(widget.videos[index].videoUrl),
        video: widget.videos[index],
        isActive: index == activeIndex,
      ),
    ),
  );
}

class _ShaghafVideoPage extends StatefulWidget {
  const _ShaghafVideoPage({super.key, required this.video, required this.isActive});
  final ShaghafVideo video;
  final bool isActive;
  @override
  State<_ShaghafVideoPage> createState() => _ShaghafVideoPageState();
}

class _ShaghafVideoPageState extends State<_ShaghafVideoPage> {
  VideoPlayerController? controller;
  YoutubePlayerController? youtubeController;
  bool loading = true;
  bool _initializing = false;
  String? error;

  @override
  void initState() {
    super.initState();
    if (widget.isActive) {
      unawaited(recordShaghafVideoView(widget.video.videoUrl, category: widget.video.category));
      unawaited(initializeVideo());
    }
  }

  @override
  void didUpdateWidget(covariant _ShaghafVideoPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActive == widget.isActive) return;
    if (widget.isActive) {
      unawaited(recordShaghafVideoView(widget.video.videoUrl, category: widget.video.category));
      if (controller?.value.isInitialized == true) {
        unawaited(controller!.play());
      } else if (youtubeController != null) {
        youtubeController!.play();
      } else {
        unawaited(initializeVideo());
      }
    } else {
      unawaited(controller?.pause());
      youtubeController?.pause();
    }
  }

  Future<void> initializeVideo() async {
    if (_initializing || !widget.isActive) return;
    _initializing = true;
    try {
      final youtubeId = widget.video.youtubeId;
      final uri = Uri.tryParse(widget.video.videoUrl);
      final isDirectVideo = uri != null &&
          uri.scheme == 'https' &&
          RegExp(r'\.(mp4|m4v|webm|ogv|m3u8)$', caseSensitive: false).hasMatch(uri.path);
      if (youtubeId == null && !isDirectVideo) {
        if (mounted) {
          setState(() {
            loading = false;
            error = 'رابط الفيديو ليس رابط تشغيل مباشر مدعوماً من مشغّل شغف.';
          });
        }
        return;
      }
      if (youtubeId != null) {
        final nextYoutube = YoutubePlayerController(
          initialVideoId: youtubeId,
          flags: const YoutubePlayerFlags(autoPlay: true, enableCaption: true),
        );
        if (!mounted || !widget.isActive) {
          nextYoutube.dispose();
          return;
        }
        setState(() { youtubeController = nextYoutube; loading = false; });
        return;
      }

      final next = VideoPlayerController.networkUrl(uri!);
      try {
        await next.initialize().timeout(const Duration(seconds: 25));
        await next.setLooping(false);
        await next.setVolume(1.0);
        if (!mounted || !widget.isActive) {
          await next.dispose();
          return;
        }
        await next.play();
        if (!mounted || !widget.isActive) {
          await next.pause();
          await next.dispose();
          return;
        }
        setState(() { controller = next; loading = false; });
      } catch (_) {
        await next.dispose();
        if (mounted) {
          setState(() {
            loading = false;
            error = 'تعذّر تحميل الفيديو. تحقق من اتصال الإنترنت وحاول مجدداً.';
          });
        }
      }
    } finally {
      _initializing = false;
    }
  }

  @override
  void dispose() { controller?.dispose(); youtubeController?.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final player = controller;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.82,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 16, 8),
            child: Row(children: [
              const Icon(Icons.play_circle, color: Colors.white), const SizedBox(width: 8),
              const Expanded(child: Text('مشغّل شغف', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
              const Icon(Icons.swap_vert_rounded, color: Colors.white70, size: 20),
              const SizedBox(width: 4),
              const Text('اسحب للتالي', style: TextStyle(color: Colors.white70, fontSize: 11)),
              IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close, color: Colors.white)),
            ]),
          ),
          Expanded(child: Center(
            child: loading ? const CircularProgressIndicator(color: Colors.white)
              : error != null ? Column(mainAxisSize: MainAxisSize.min, children: [Padding(padding: const EdgeInsets.all(24), child: Text(error!, style: const TextStyle(color: Colors.white), textAlign: TextAlign.center)), OutlinedButton.icon(onPressed: () { setState(() { loading = true; error = null; }); initializeVideo(); }, icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة'))])
              : youtubeController != null ? AspectRatio(aspectRatio: 16 / 9, child: YoutubePlayer(controller: youtubeController!, showVideoProgressIndicator: true))
              : player != null && player.value.isInitialized ? AspectRatio(aspectRatio: player.value.aspectRatio, child: VideoPlayer(player))
              : const SizedBox.shrink(),
          )),
          if (player != null && player.value.isInitialized)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 18),
              child: Column(children: [
                VideoProgressIndicator(player, allowScrubbing: true, colors: const VideoProgressColors(playedColor: Color(0xFFFFB52E), bufferedColor: Colors.white38, backgroundColor: Colors.white24)),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  IconButton(onPressed: () => player.seekTo(player.value.position - const Duration(seconds: 10)), icon: const Icon(Icons.replay_10, color: Colors.white)),
                  ValueListenableBuilder<VideoPlayerValue>(valueListenable: player, builder: (context, value, _) => IconButton.filled(onPressed: () => value.isPlaying ? player.pause() : player.play(), icon: Icon(value.isPlaying ? Icons.pause : Icons.play_arrow))),
                  IconButton(onPressed: () => player.seekTo(player.value.position + const Duration(seconds: 10)), icon: const Icon(Icons.forward_10, color: Colors.white)),
                ]),
                const SizedBox(height: 4),
                Text(widget.video.title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600), textAlign: TextAlign.center),
                const SizedBox(height: 4),
                Text('المصدر: ${widget.video.sourceName}', style: const TextStyle(color: Colors.white60, fontSize: 11), textAlign: TextAlign.center),
              ]),
            ),
        ]),
      ),
    );
  }
}

class AudioLibraryScreen extends StatefulWidget {
  const AudioLibraryScreen({super.key});
  @override
  State<AudioLibraryScreen> createState() => _AudioLibraryScreenState();
}

class _AudioLibraryScreenState extends State<AudioLibraryScreen> {
  final FlutterTts tts = FlutterTts();
  int? playingIndex;
  bool speaking = false;
  final lessons = const <Map<String, String>>[
    {'title': 'رحلة إلى الفضاء', 'category': 'الفضاء', 'body': 'الفضاء واسع جداً، وفيه نجوم وكواكب ومجرات. تدور الأرض حول الشمس، ويستغرق دورانها دورة كاملة سنة واحدة. أما القمر فيدور حول الأرض، ونراه بأشكال مختلفة خلال الشهر.'},
    {'title': 'أسرار الماء على الأرض', 'category': 'الطبيعة', 'body': 'الماء أساس الحياة. تغطي المياه معظم سطح الأرض، ومعظمها ماء مالح في المحيطات. نحتاج إلى الماء العذب للشرب والزراعة، لذلك علينا المحافظة عليه وعدم الإسراف فيه.'},
    {'title': 'كيف يعمل العقل أثناء التعلم؟', 'category': 'التعليم', 'body': 'يتعلم العقل عندما ننتبه ونفهم ونتدرب. يساعد النوم الجيد والتكرار والراحة القصيرة على تثبيت المعلومات. وإذا أخطأنا، نستطيع أن نتعلم من الخطأ ونحاول مرة أخرى.'},
    {'title': 'قيمة الصدق', 'category': 'القيم', 'body': 'الصدق أن نقول الحقيقة ونحافظ على الأمانة في كلامنا وأعمالنا. الشخص الصادق يكسب ثقة الناس، ويشعر بالطمأنينة لأنه لا يحتاج إلى إخفاء الحقيقة.'},
  ];

  @override
  void initState() {
    super.initState();
    tts.setLanguage('ar');
    tts.setSpeechRate(0.45);
    tts.setCompletionHandler(() {
      if (mounted) setState(() { speaking = false; playingIndex = null; });
    });
    tts.setCancelHandler(() {
      if (mounted) setState(() { speaking = false; playingIndex = null; });
    });
  }

  @override
  void dispose() {
    tts.stop();
    super.dispose();
  }

  Future<void> playLesson(int index) async {
    if (playingIndex == index && speaking) {
      await tts.stop();
      if (mounted) setState(() { speaking = false; playingIndex = null; });
      return;
    }
    await tts.stop();
    if (mounted) setState(() { playingIndex = index; speaking = true; });
    try {
      await tts.speak(lessons[index]['body']!);
    } catch (_) {
      if (mounted) setState(() { speaking = false; playingIndex = null; });
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذّر تشغيل القراءة الصوتية. تأكد من توفر صوت عربي على الجهاز.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('المكتبة الصوتية', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        const Text('استمع إلى دروس قصيرة باللغة العربية. تُقرأ النصوص بصوت الجهاز.'),
        const SizedBox(height: 12),
        ...List.generate(lessons.length, (index) {
          final lesson = lessons[index];
          final active = playingIndex == index && speaking;
          return Card(
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: const Color(0xFFFFF0C2),
                child: Icon(active ? Icons.graphic_eq : Icons.headphones, color: _green),
              ),
              title: Text(lesson['title']!, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(lesson['category']!),
              trailing: IconButton(
                tooltip: active ? 'إيقاف' : 'استمع',
                onPressed: () => playLesson(index),
                icon: Icon(active ? Icons.stop_circle : Icons.play_circle_fill, color: _green, size: 32),
              ),
              onTap: () => playLesson(index),
            ),
          );
        }),
        const SizedBox(height: 12),
        const Text('ملاحظة: جودة الصوت وتوفر النطق العربي يعتمدان على محرك تحويل النص إلى كلام المثبّت في الهاتف.'),
      ],
    ),
  );
}

class NotesLibraryScreen extends StatefulWidget {
  const NotesLibraryScreen({super.key});

  @override
  State<NotesLibraryScreen> createState() => _NotesLibraryScreenState();
}

class _NotesLibraryScreenState extends State<NotesLibraryScreen> {
  List<Map<String, String>> notes = [];
  bool loading = true;

  @override
  void initState() {
    super.initState();
    restoreNotes();
  }

  Future<void> restoreNotes() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('shaghaf_notes') ?? '[]';
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      notes = decoded.map((item) => Map<String, String>.from(item as Map)).toList();
    } catch (_) {
      notes = [];
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> persistNotes() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('shaghaf_notes', jsonEncode(notes));
  }

  Future<void> editNote({Map<String, String>? existing, int? index}) async {
    final titleController = TextEditingController(text: existing?['title'] ?? '');
    final bodyController = TextEditingController(text: existing?['body'] ?? '');
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(existing == null ? 'كتابة جديدة' : 'تعديل الكتابة'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleController,
                  decoration: const InputDecoration(labelText: 'العنوان'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: bodyController,
                  minLines: 5,
                  maxLines: 9,
                  decoration: const InputDecoration(
                    labelText: 'اكتب فكرتك أو قصتك أو ملاحظتك',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () {
                if (bodyController.text.trim().isEmpty) return;
                Navigator.pop(dialogContext, {
                  'title': titleController.text.trim().isEmpty ? 'كتابة بلا عنوان' : titleController.text.trim(),
                  'body': bodyController.text.trim(),
                });
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
    titleController.dispose();
    bodyController.dispose();
    if (result == null) return;
    setState(() {
      if (index == null) {
        notes.insert(0, result);
      } else {
        notes[index] = result;
      }
    });
    await persistNotes();
  }

  Future<void> deleteNote(int index) async {
    setState(() => notes.removeAt(index));
    await persistNotes();
  }

  @override
  Widget build(BuildContext context) => loading
      ? const Center(child: CircularProgressIndicator())
      : Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Row(
                children: [
                  const Expanded(
                    child: Text('دفتر أفكاري', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                  ),
                  FilledButton.icon(
                    onPressed: () => editNote(),
                    icon: const Icon(Icons.add),
                    label: const Text('كتابة جديدة'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: notes.isEmpty
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text('ابدأ بكتابة قصة أو فكرة أو ملاحظة. سيتم حفظ كتاباتك على هذا الجهاز.'),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: notes.length,
                      itemBuilder: (context, index) {
                        final note = notes[index];
                        return Card(
                          child: ListTile(
                            leading: const CircleAvatar(
                              backgroundColor: Color(0xFFFFF0C2),
                              child: Icon(Icons.edit_note, color: _green),
                            ),
                            title: Text(note['title'] ?? ''),
                            subtitle: Text(
                              note['body'] ?? '',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: () => editNote(existing: note, index: index),
                            trailing: IconButton(
                              tooltip: 'حذف',
                              onPressed: () => deleteNote(index),
                              icon: const Icon(Icons.delete_outline),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
}
