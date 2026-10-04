class Song {
  final String id;
  final String title;
  final String artist;
  final String album;
  final String mediaUrl;
  final String imageUrl;
  final String storeUrl;
  final Duration duration;

  const Song({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.mediaUrl,
    required this.imageUrl,
    required this.storeUrl,
    required this.duration,
  });

  factory Song.fromITunes(Map<String, dynamic> json) {
    final artwork = (json['artworkUrl100'] ?? '').toString();
    final highResArtwork = artwork.isEmpty ? '' : artwork.replaceFirst('100x100', '600x600');
    return Song(
      id: (json['trackId'] ?? '').toString(),
      title: (json['trackName'] ?? 'Unknown Title').toString(),
      artist: (json['artistName'] ?? 'Unknown Artist').toString(),
      album: (json['collectionName'] ?? 'Unknown Album').toString(),
      mediaUrl: (json['previewUrl'] ?? '').toString(),
      imageUrl: highResArtwork.isEmpty ? artwork : highResArtwork,
      storeUrl: (json['trackViewUrl'] ?? '').toString(),
      duration: Duration(milliseconds: (json['trackTimeMillis'] as num?)?.toInt() ?? 0),
    );
  }
}
