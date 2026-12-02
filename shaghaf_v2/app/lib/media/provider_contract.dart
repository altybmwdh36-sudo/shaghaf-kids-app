import 'playable_media.dart';

/// Provider adapters normalize discovery results without claiming that they
/// are playable. Only a server-side probe can promote a candidate to playable.
class MediaCandidate {
  const MediaCandidate({
    required this.providerId,
    required this.sourceItemId,
    required this.title,
    required this.landingPage,
    required this.licenseId,
    required this.attribution,
    this.directMediaUrl,
    this.declaredMimeType,
  });

  final String providerId;
  final String sourceItemId;
  final String title;
  final Uri landingPage;
  final String licenseId;
  final String attribution;
  final Uri? directMediaUrl;
  final String? declaredMimeType;

  bool get hasRightsMetadata =>
      licenseId.trim().isNotEmpty && attribution.trim().isNotEmpty;

  bool get hasPotentialDirectMedia =>
      directMediaUrl != null &&
      directMediaUrl!.scheme == 'https' &&
      directMediaUrl!.host.isNotEmpty &&
      directMediaUrl!.userInfo.isEmpty &&
      declaredMimeType != null &&
      PlayableMedia.supportedMimeTypes
          .contains(declaredMimeType!.toLowerCase().split(';').first.trim());
}

class ProviderSearchRequest {
  const ProviderSearchRequest({
    required this.query,
    this.language = 'ar',
    this.limit = 20,
  });

  final String query;
  final String language;
  final int limit;

  void validate() {
    if (query.trim().isEmpty) {
      throw const FormatException('Search query is required');
    }
    if (limit < 1 || limit > 50) {
      throw const FormatException('Search limit must be between 1 and 50');
    }
    if (!{'ar', 'en'}.contains(language)) {
      throw const FormatException('Unsupported language');
    }
  }
}

/// Implementations must use provider-specific public APIs and must not return
/// credentials, embed player URLs, or silently convert landing pages to media.
abstract interface class MediaProvider {
  String get providerId;

  Future<List<MediaCandidate>> search(ProviderSearchRequest request);
}
