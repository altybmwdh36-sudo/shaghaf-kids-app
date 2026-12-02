import 'package:flutter_test/flutter_test.dart';
import 'package:shaghaf_app/sources/discovery_service.dart';

void main() {
  const valid = <String, dynamic>{
    'id': 'commons:123',
    'title': 'Sample educational video.webm',
    'provider': 'wikimedia_commons',
    'playable_url': 'https://upload.wikimedia.org/example.webm',
    'landing_page_url': 'https://commons.wikimedia.org/wiki/File:Example.webm',
    'mime_type': 'video/webm',
    'license': 'CC BY-SA 4.0',
    'thumbnail_url': 'https://upload.wikimedia.org/thumb/example.jpg',
  };

  test('accepts a direct HTTPS Wikimedia video descriptor', () {
    final video = DiscoveredVideo.fromJson(valid);
    expect(video.title, 'Sample educational video.webm');
    expect(video.mimeType, 'video/webm');
    expect(video.playableUrl, startsWith('https://upload.wikimedia.org/'));
  });

  test('rejects a landing page as a playable URL', () {
    expect(
      () => DiscoveredVideo.fromJson({
        ...valid,
        'playable_url': 'https://commons.wikimedia.org/wiki/File:Example.webm',
      }),
      throwsFormatException,
    );
  });

  test('rejects unsupported media MIME types', () {
    expect(
      () => DiscoveredVideo.fromJson({...valid, 'mime_type': 'text/html'}),
      throwsFormatException,
    );
  });

  test('rejects MP4 because the selected Commons path is WebM-only', () {\n    expect(\n      () => DiscoveredVideo.fromJson({...valid, 'mime_type': 'video/mp4'}),\n      throwsFormatException,\n    );\n  });\n\n  test('ignores thumbnails outside the expected media host', () {
    final video = DiscoveredVideo.fromJson({
      ...valid,
      'thumbnail_url': 'https://example.com/tracker.jpg',
    });
    expect(video.thumbnailUrl, isNull);
  });
  test('rejects a non-Commons landing page', () {
    expect(
      () => DiscoveredVideo.fromJson({
        ...valid,
        'landing_page_url': 'https://example.org/watch/123',
      }),
      throwsFormatException,
    );
  });

  test('rejects a result without reuse-license metadata', () {
    expect(
      () => DiscoveredVideo.fromJson({...valid, 'license': ''}),
      throwsFormatException,
    );
  });

}
