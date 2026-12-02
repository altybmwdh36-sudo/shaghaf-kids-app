import 'package:flutter_test/flutter_test.dart';
import 'package:shaghaf_app/media/provider_contract.dart';

void main() {
  test('license metadata is not required for direct media', () {
    final candidate = MediaCandidate(
      providerId: 'provider-a',
      sourceItemId: 'item-1',
      title: 'Educational clip',
      landingPage: Uri.parse('https://source.example/item-1'),
      licenseId: '',
      attribution: 'Source author',
      directMediaUrl: Uri.parse('https://cdn.example/video.mp4'),
      declaredMimeType: 'video/mp4',
    );

    expect(candidate.hasPotentialDirectMedia, isTrue);
  });

  test('landing page alone is not treated as direct playable media', () {
    final candidate = MediaCandidate(
      providerId: 'provider-a',
      sourceItemId: 'item-2',
      title: 'Watch page',
      landingPage: Uri.parse('https://source.example/watch/item-2'),
      licenseId: 'CC-BY-4.0',
      attribution: 'Source author',
    );

    expect(candidate.hasPotentialDirectMedia, isFalse);
  });

  test('search request accepts a broad result limit', () {
    const valid = ProviderSearchRequest(query: 'science', limit: 20);
    expect(() => valid.validate(), returnsNormally);

    const broad = ProviderSearchRequest(query: 'science', limit: 50);
    expect(() => broad.validate(), returnsNormally);
  });
}
