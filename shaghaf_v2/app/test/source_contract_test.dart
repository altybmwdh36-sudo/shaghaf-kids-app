import 'package:flutter_test/flutter_test.dart';
import 'package:shaghaf_app/sources/source_contract.dart';

class _FakeAdapter implements MediaSourceAdapter {
  _FakeAdapter(this.providerId, this.results);

  @override
  final String providerId;

  final List<SourceCandidate> results;

  @override
  Future<List<SourceCandidate>> search(SourceSearchRequest request) async =>
      results;
}

class _BrokenAdapter implements MediaSourceAdapter {
  @override
  String get providerId => 'broken';

  @override
  Future<List<SourceCandidate>> search(SourceSearchRequest request) =>
      Future.error(StateError('provider unavailable'));
}

SourceCandidate candidate({
  String provider = 'sample',
  String url = 'https://source.example/item/1',
}) =>
    SourceCandidate(
      provider: provider,
      providerItemId: 'item-1',
      title: 'محتوى تجريبي',
      landingPageUrl: url,
      licenseName: 'CC BY 4.0',
      attribution: 'Sample creator',
    );

void main() {
  test('accepts an HTTPS landing page as metadata, not playable media', () {
    final item = candidate();
    item.validate();
    expect(item.landingPageUrl, startsWith('https://'));
  });

  test('rejects HTTP, credentials and malformed landing pages', () {
    for (final url in [
      'http://source.example/item/1',
      'https://user:pass@source.example/item/1',
      'not a url',
    ]) {
      expect(() => candidate(url: url).validate(), throwsFormatException);
    }
  });

  test('isolates provider failures and discards mismatched provider IDs', () async {
    final discovery = SourceDiscovery([
      _FakeAdapter('sample', [candidate(), candidate(provider: 'other')]),
      _BrokenAdapter(),
    ]);

    final results = await discovery.search(
      const SourceSearchRequest(query: 'science'),
    );

    expect(results, hasLength(1));
    expect(results.single.provider, 'sample');
  });

  test('rejects duplicate adapter IDs', () {
    expect(
      () => SourceDiscovery([
        _FakeAdapter('duplicate', []),
        _FakeAdapter('duplicate', []),
      ]),
      throwsArgumentError,
    );
  });

  test('rejects empty search terms', () async {
    final discovery = SourceDiscovery([_FakeAdapter('sample', [])]);
    expect(
      () => discovery.search(const SourceSearchRequest(query: '  ')),
      throwsArgumentError,
    );
  });
}
