class PlayableMedia {
  const PlayableMedia({
    required this.id,
    required this.title,
    required this.url,
    required this.mimeType,
  });

  final String id;
  final String title;
  final Uri url;
  final String mimeType;

  static const supportedMimeTypes = <String>{
    'video/mp4',
    'video/webm',
    'application/vnd.apple.mpegurl',
    'application/x-mpegurl',
  };

  factory PlayableMedia.fromJson(Map<String, dynamic> json) {
    final rawUrl = json['playable_url'];
    final rawMime = json['mime_type'];
    final id = json['id'];
    final title = json['title'];

    if (id is! String || id.isEmpty || title is! String || title.isEmpty) {
      throw const FormatException('Invalid media identity');
    }
    if (rawUrl is! String || rawMime is! String) {
      throw const FormatException('Missing playable media fields');
    }

    final uri = Uri.tryParse(rawUrl);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      throw const FormatException('Media URL must be a valid HTTPS URL');
    }

    final mime = rawMime.toLowerCase().split(';').first.trim();
    if (!supportedMimeTypes.contains(mime)) {
      throw const FormatException('Unsupported media MIME type');
    }

    return PlayableMedia(
      id: id,
      title: title,
      url: uri,
      mimeType: mime,
    );
  }
}
