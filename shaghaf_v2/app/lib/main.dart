// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import 'media/playable_media.dart';
import 'sources/discovery_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ShaghafApp());
}

class ShaghafApp extends StatelessWidget {
  const ShaghafApp({super.key});

  @override
  Widget build(BuildContext context) {
    const navy = Color(0xFF102A43);
    const teal = Color(0xFF0F766E);
    return MaterialApp(
      title: 'شَغَف',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: teal),
        scaffoldBackgroundColor: const Color(0xFFF5F7FA),
        appBarTheme: const AppBarTheme(
          backgroundColor: navy,
          foregroundColor: Colors.white,
          centerTitle: true,
        ),
      ),
      home: const ShaghafHomePage(),
    );
  }
}

class ShaghafHomePage extends StatefulWidget {
  const ShaghafHomePage({super.key});

  @override
  State<ShaghafHomePage> createState() => _ShaghafHomePageState();
}

class _ShaghafHomePageState extends State<ShaghafHomePage> {
  final _queryController = TextEditingController();
  final _discovery = ShaghafDiscoveryService();
  List<DiscoveredVideo> _videos = const [];
  bool _loading = false;
  bool _hasSearched = false;
  String? _error;

  @override
  void dispose() {
    _queryController.dispose();
    _discovery.close();
    super.dispose();
  }

  Future<void> _search() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
      _videos = const [];
    });
    try {
      final found = await _discovery.search(_queryController.text);
      if (!mounted) return;
      setState(() => _videos = found);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString().replaceFirst('StateError: ', ''));
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _hasSearched = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('✦ شَغَف ✦'),
              Text('نتعلّم، نكتشف، ونبدع',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.normal)),
            ],
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text('أهلاً بك في شغف',
                style: TextStyle(fontSize: 25, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            const Text('بحث مباشر عن فيديوهات من ثلاثة مصادر مجانية: ويكيميديا، أرشيف الإنترنت، وناسا.',
                style: TextStyle(color: Color(0xFF52606D))),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF4DB),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Text(
                'وضع اختبار مؤقت: المراجعة والاعتماد معطّلان. هذا المسار للتجربة الداخلية فقط، ولا يمثل النشر العام الآمن للأطفال.',
                style: TextStyle(height: 1.45),
              ),
            ),
            const SizedBox(height: 18),
            TextField(
              controller: _queryController,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _search(),
              decoration: InputDecoration(
                hintText: 'ابحث عن فيديو تعليمي أو علمي...',
                prefixIcon: const Icon(Icons.search),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: _loading ? null : _search,
              icon: _loading
                  ? const SizedBox(
                      width: 18, height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.travel_explore),
              label: Text(_loading ? 'جارٍ البحث...' : 'ابحث عن فيديوهات'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 14),
              _MessageCard(icon: Icons.error_outline, text: _error!, isError: true),
            ],
            if (!_loading && _videos.isEmpty && _error == null) ...[
              const SizedBox(height: 20),
              const _MessageCard(
                icon: Icons.ondemand_video_outlined,
                text: _hasSearched
                    ? 'لم يعثر المصدر على فيديو مباشر مطابق لهذا البحث. جرّب موضوعاً آخر.'
                    : 'اكتب موضوعاً واضغط «ابحث عن فيديوهات» لبدء الاختبار.',
              ),
            ],
            if (_videos.isNotEmpty) ...[
              const SizedBox(height: 18),
              Text('نتائج البحث: ${_videos.length}',
                  style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              for (final video in _videos)
                _VideoResultCard(video: video),
            ],
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: 0,
          destinations: const [
            NavigationDestination(icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home), label: 'الرئيسية'),
            NavigationDestination(icon: Icon(Icons.favorite_border), label: 'المفضلة'),
            NavigationDestination(icon: Icon(Icons.history), label: 'السجل'),
            NavigationDestination(icon: Icon(Icons.settings_outlined), label: 'الإعدادات'),
          ],
        ),
      ),
    );
  }
}

class _MessageCard extends StatelessWidget {
  const _MessageCard({required this.icon, required this.text, this.isError = false});
  final IconData icon;
  final String text;
  final bool isError;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: isError ? Colors.red.shade200 : const Color(0xFFE4E7EB)),
        ),
        child: Row(
          children: [
            Icon(icon, color: isError ? Colors.red : const Color(0xFF627D98)),
            const SizedBox(width: 12),
            Expanded(child: Text(text, style: const TextStyle(height: 1.45))),
          ],
        ),
      );
}

class _VideoResultCard extends StatelessWidget {
  const _VideoResultCard({required this.video});
  final DiscoveredVideo video;

  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.only(bottom: 14),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (video.thumbnailUrl != null && video.thumbnailUrl!.isNotEmpty)
              Image.network(video.thumbnailUrl!, height: 170, fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const SizedBox(
                    height: 90,
                    child: Icon(Icons.video_library_outlined, size: 42))),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(video.title,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  if (video.description.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(video.description, maxLines: 3, overflow: TextOverflow.ellipsis),
                  ],
                  const SizedBox(height: 8),
                  Text('المصدر: ${video.provider} • ${video.mimeType}',
                      style: const TextStyle(fontSize: 12, color: Color(0xFF627D98))),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => _VideoPlayerPage(video: video),
                      )),
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('تشغيل الفيديو'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
}

class _VideoPlayerPage extends StatefulWidget {
  const _VideoPlayerPage({required this.video});
  final DiscoveredVideo video;

  @override
  State<_VideoPlayerPage> createState() => _VideoPlayerPageState();
}

class _VideoPlayerPageState extends State<_VideoPlayerPage> {
  late final VideoPlayerController _controller;
  Object? _initializationError;

  @override
  void initState() {
    super.initState();
    final media = PlayableMedia.fromJson({
      'id': widget.video.id,
      'title': widget.video.title,
      'playable_url': widget.video.playableUrl,
      'mime_type': widget.video.mimeType,
    });
    _controller = VideoPlayerController.networkUrl(media.url);
    _controller.initialize().then((_) {
      if (mounted) setState(() {});
    }).catchError((Object error) {
      if (mounted) setState(() => _initializationError = error);
    });
  }

  Future<void> _togglePlayback() async {
    if (!_controller.value.isInitialized) return;
    if (_controller.value.isPlaying) {
      await _controller.pause();
    } else {
      await _controller.play();
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: const Text('مشغل شغف التجريبي')),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(widget.video.title,
                  style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
              const SizedBox(height: 14),
              AspectRatio(
                aspectRatio: _controller.value.isInitialized
                    ? _controller.value.aspectRatio
                    : 16 / 9,
                child: Container(
                  color: Colors.black,
                  child: _initializationError != null
                      ? const Center(
                          child: Text('تعذّر تشغيل هذا الملف على الجهاز.',
                              style: TextStyle(color: Colors.white)))
                      : _controller.value.isInitialized
                          ? Stack(
                              alignment: Alignment.center,
                              children: [
                                VideoPlayer(_controller),
                                IconButton.filled(
                                  onPressed: _togglePlayback,
                                  icon: Icon(_controller.value.isPlaying
                                      ? Icons.pause : Icons.play_arrow),
                                ),
                              ],
                            )
                          : const Center(child: CircularProgressIndicator()),
                ),
              ),
              if (_controller.value.isInitialized) ...[
                const SizedBox(height: 8),
                VideoProgressIndicator(_controller, allowScrubbing: true),
              ],
              if (_initializationError != null) ...[
                const SizedBox(height: 12),
                Text('تفاصيل الاختبار: $_initializationError'),
              ],
              const SizedBox(height: 12),
              Text('الترخيص: ${widget.video.license}'),
              if (widget.video.attribution.isNotEmpty)
                Text('نسبة العمل: ${widget.video.attribution}'),
            ],
          ),
        ),
      );
}
