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

  test('accepts direct video from any HTTPS host', () {
    expect(
      () => DiscoveredVideo.fromJson({
        ...valid,
        'playable_url': 'https://commons.wikimedia.org/wiki/File:Example.webm',
      }),
      returnsNormally,
    );
  });

  test('rejects unsupported media MIME types', () {
    expect(
      () => DiscoveredVideo.fromJson({...valid, 'mime_type': 'text/html'}),
      throwsFormatException,
    );
  });

  test('accepts MP4 video MIME without a WebM-only restriction', () {
    final video = DiscoveredVideo.fromJson({...valid, 'mime_type': 'video/mp4'});
    expect(video.mimeType, 'video/mp4');
  });

  test('accepts HTTPS thumbnails from any host', () {
    final video = DiscoveredVideo.fromJson({
      ...valid,
      'thumbnail_url': 'https://example.com/tracker.jpg',
    });
    expect(video.thumbnailUrl, 'https://example.com/tracker.jpg');
  });

  test('accepts a landing page from another HTTPS provider', () {
    expect(
      () => DiscoveredVideo.fromJson({
        ...valid,
        'landing_page_url': 'https://example.org/watch/123',
      }),
      returnsNormally,
    );
  });

  test('accepts a result even when license metadata is absent', () {
    final video = DiscoveredVideo.fromJson({...valid, 'license': ''});
    expect(video.license, isEmpty);
  });
}
