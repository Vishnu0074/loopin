class MusicQuote {
  final String quote;
  final String author;

  const MusicQuote({
    required this.quote,
    required this.author,
  });

  factory MusicQuote.fromJson(Map<String, dynamic> json) {
    final rawQuote = (json['q'] ?? json['quote'] ?? '').toString().trim();
    final rawAuthor = (json['a'] ?? json['author'] ?? 'Unknown').toString().trim();
    return MusicQuote(
      quote: rawQuote,
      author: rawAuthor.isEmpty ? 'Unknown' : rawAuthor,
    );
  }

  Map<String, dynamic> toJson() => {
        'q': quote,
        'a': author,
      };
}
