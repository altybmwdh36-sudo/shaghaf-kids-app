import 'package:flutter_test/flutter_test.dart';
import 'package:shaghaf_app/media/playable_media.dart';
void main() {
  test('accepts common video MIME types without a provider whitelist', () {
    for (final mime in ['video/mp4', 'video/webm', 'video/quicktime', 'video/x-msvideo']) {
      final media = PlayableMedia.fromJson({
        'id': 'media-1', 'title': 'Sample',
        'playable_url': 'https://cdn.example.org/sample',
        'mime_type': mime,
      });
      expect(media.mimeType, mime);
    }
  });
  test('rejects non-video content types', () {
    expect(() => PlayableMedia.fromJson({
      'id': 'media-2', 'title': 'Not video',
      'playable_url': 'https://cdn.example.org/page',
      'mime_type': 'text/html',
    }), throwsFormatException);
  });
  test('requires an HTTPS media URL', () {
    expect(() => PlayableMedia.fromJson({
      'id': 'media-3', 'title': 'Sample',
      'playable_url': 'http://cdn.example.org/sample.mp4',
      'mime_type': 'video/mp4',
    }), throwsFormatException);
  });
}
