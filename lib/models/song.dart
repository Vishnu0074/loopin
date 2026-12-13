class Song {
  final String id;
  final String title;
  final String artist;
  final String? subtitle;
  final String imageUrl;
  final String mediaUrl;
  final String? album;
  final String? isrc;
  final String? language;
  final int? durationSeconds;
  final double? tempo;
  final String? genre;
  final String? lyricsId;

  /// Requests a larger rendition from image CDNs that support URL resizing.
  /// This changes only artwork URLs; it never downloads or stores image bytes.
  static String highQualityArtworkUrl(String? value) {
    final raw = (value ?? '').trim();
    if (raw.isEmpty) return '';

    final uri = Uri.tryParse(raw);
    if (uri == null || !uri.hasAuthority) return raw;

    final host = uri.host.toLowerCase();
    if (host.endsWith('googleusercontent.com')) {
      final resizedPath = uri.path.replaceFirstMapped(
        RegExp(r'=(?:w\d+-h\d+|s\d+)(-[a-z0-9-]+)?$'),
        (match) => '=w1200-h1200${match.group(1) ?? ''}',
      );
      if (resizedPath != uri.path) {
        return uri.replace(path: resizedPath).toString();
      }
    }

    final width = int.tryParse(uri.queryParameters['w'] ?? '');
    final height = int.tryParse(uri.queryParameters['h'] ?? '');
    if (width != null && height != null && (width < 1200 || height < 1200)) {
      return uri.replace(queryParameters: {
        ...uri.queryParameters,
        'w': '1200',
        'h': '1200',
      }).toString();
    }

    return raw;
  }

  static bool isBlockedAlbum(String? album) {
    final normalized = (album ?? '').toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
    return normalized == 'top trending love songs';
  }

  const Song({
    required this.id,
    required this.title,
    required this.artist,
    this.subtitle,
    required this.imageUrl,
    required this.mediaUrl,
    this.album,
    this.isrc,
    this.language,
    this.durationSeconds,
    this.tempo,
    this.genre,
    this.lyricsId,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'artist': artist,
    if (subtitle != null) 'subtitle': subtitle,
    'image_url': imageUrl,
    'media_url': mediaUrl,
    if (album != null) 'album': album,
    if (isrc != null) 'isrc': isrc,
    if (language != null) 'language': language,
    if (durationSeconds != null) 'duration_seconds': durationSeconds,
    if (tempo != null) 'tempo': tempo,
    if (genre != null) 'genre': genre,
    if (lyricsId != null) 'lyrics_id': lyricsId,
  };

  factory Song.fromJson(Map<String, dynamic> json) {
    final rawMedia = json['media_url']?.toString() ?? '';
    return Song(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? 'Unknown Title',
      artist: json['artist']?.toString() ?? 'Unknown Artist',
      subtitle: json['subtitle']?.toString(),
      imageUrl: highQualityArtworkUrl(json['image_url']?.toString()),
      mediaUrl: rawMedia.contains('/catalog/music/stream/') ? '' : rawMedia,
      album: json['album']?.toString(),
      isrc: json['isrc']?.toString(),
      language: json['language']?.toString(),
      durationSeconds: json['duration_seconds'] is num
          ? (json['duration_seconds'] as num).toInt()
          : int.tryParse(json['duration_seconds']?.toString() ?? ''),
      tempo: json['tempo'] is num
          ? (json['tempo'] as num).toDouble()
          : double.tryParse(json['tempo']?.toString() ?? ''),
      genre: json['genre']?.toString(),
      lyricsId: json['lyrics_id']?.toString(),
    );
  }
}
