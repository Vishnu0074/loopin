class Song {
  final String id;
  final String title;
  final String artist;
  final String imageUrl;
  final String mediaUrl;
  final String? album;
  final String? isrc;
  final String? language;
  final int? durationSeconds;
  final double? tempo;
  final String? genre;
  final String? lyricsId;

  const Song({
    required this.id,
    required this.title,
    required this.artist,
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
}
