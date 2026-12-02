import 'package:flutter_test/flutter_test.dart';
import 'package:shaghaf_app/media/playable_media.dart';

void main() {
  test('accepts a verified HTTPS MP4 descriptor', () {
    final media = PlayableMedia.fromJson({
      'id': 'media-1',
      'title': 'Sample',
      'playable_url': 'https://cdn.example.org/sample.mp4',
      'mime_type': 'video/mp4',
    });
    expect(media.url.scheme, 'https');
    expect(media.mimeType, 'video/mp4');
  });

  test('rejects a landing page or non-HTTPS URL', () {
    expect(
      () => PlayableMedia.fromJson({
        'id': 'media-2',
        'title': 'Not direct',
        'playable_url': 'http://example.org/watch?id=2',
        'mime_type': 'video/mp4',
      }),
      throwsFormatException,
    );
  });

  test('rejects unsupported media types', () {
    expect(
      () => PlayableMedia.fromJson({
        'id': 'media-3',
        'title': 'Unsupported',
        'playable_url': 'https://example.org/video.avi',
        'mime_type': 'video/x-msvideo',
      }),
      throwsFormatException,
    );
  });
}
