class Song {
  final String id;
  final String title;
  final String artist;
  final String imageUrl;
  final String mediaUrl;
  final String? album;
  final String? isrc;

  const Song({
    required this.id,
    required this.title,
    required this.artist,
    required this.imageUrl,
    required this.mediaUrl,
    this.album,
    this.isrc,
  });
}
