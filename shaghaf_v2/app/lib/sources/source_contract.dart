/// Provider-neutral contract for discovering media candidates.
///
/// Adapters may discover metadata only. They must not declare a candidate
/// playable; server-side URL, MIME, rights and safety checks are authoritative.
class SourceSearchRequest {
  const SourceSearchRequest({
    required this.query,
    this.limit = 10,
    this.language = 'ar',
  }) : assert(limit > 0 && limit <= 30);

  final String query;
  final int limit;
  final String language;
}

class SourceCandidate {
  const SourceCandidate({
    required this.provider,
    required this.providerItemId,
    required this.title,
    required this.landingPageUrl,
    this.description = '',
    this.licenseName,
    this.attribution,
    this.metadata = const <String, Object?>{},
  });

  final String provider;
  final String providerItemId;
  final String title;
  final String landingPageUrl;
  final String description;
  final String? licenseName;
  final String? attribution;
  final Map<String, Object?> metadata;

  /// Reject malformed identity and unsafe/non-canonical landing page values.
  void validate() {
    if (provider.trim().isEmpty ||
        provider.length > 80 ||
        providerItemId.trim().isEmpty ||
        providerItemId.length > 300 ||
        title.trim().isEmpty ||
        title.length > 300) {
      throw const FormatException('Invalid source candidate identity');
    }

    final uri = Uri.tryParse(landingPageUrl);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      throw const FormatException('Landing page must be a valid HTTPS URL');
    }
    if (licenseName != null && licenseName!.length > 160) {
      throw const FormatException('License metadata is too long');
    }
    if (attribution != null && attribution!.length > 1000) {
      throw const FormatException('Attribution metadata is too long');
    }
  }
}

abstract interface class MediaSourceAdapter {
  String get providerId;

  Future<List<SourceCandidate>> search(SourceSearchRequest request);
}

/// Runs adapters independently so one unavailable provider does not break
/// discovery from every other provider. Results are metadata only.
class SourceDiscovery {
  SourceDiscovery(Iterable<MediaSourceAdapter> adapters)
      : adapters = List<MediaSourceAdapter>.unmodifiable(adapters) {
    final ids = this.adapters.map((adapter) => adapter.providerId).toList();
    if (ids.toSet().length != ids.length ||
        ids.any((id) => id.trim().isEmpty)) {
      throw ArgumentError('Provider IDs must be non-empty and unique');
    }
  }

  final List<MediaSourceAdapter> adapters;

  Future<List<SourceCandidate>> search(
    SourceSearchRequest request, {
    Duration timeout = const Duration(seconds: 8),
  }) async {
    if (request.query.trim().isEmpty) {
      throw ArgumentError.value(request.query, 'query', 'Must not be empty');
    }
    if (request.limit < 1 || request.limit > 30) {
      throw ArgumentError.value(request.limit, 'limit', 'Must be 1..30');
    }

    final batches = await Future.wait(
      adapters.map((adapter) async {
        try {
          final found = await adapter.search(request).timeout(timeout);
          final accepted = <SourceCandidate>[];
          for (final candidate in found.take(request.limit)) {
            if (candidate.provider != adapter.providerId) continue;
            try {
              candidate.validate();
              accepted.add(candidate);
            } on FormatException {
              // Invalid provider data is isolated and discarded.
            }
          }
          return accepted;
        } on Object {
          // Provider-specific failure is isolated; no fabricated fallback.
          return <SourceCandidate>[];
        }
      }),
    );

    return List<SourceCandidate>.unmodifiable(batches.expand((batch) => batch));
  }
}
