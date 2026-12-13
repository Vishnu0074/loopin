import 'package:flutter_test/flutter_test.dart';

import '../../lib/models/song.dart';

void main() {
  group('Song.highQualityArtworkUrl', () {
    test('upgrades YouTube Music Google image resize parameters', () {
      const source =
          'https://lh3.googleusercontent.com/artwork= w120-h120-l90-rj';
      expect(
        Song.highQualityArtworkUrl(source.replaceAll('= ', '=')),
        'https://lh3.googleusercontent.com/artwork=w1200-h1200-l90-rj',
      );
    });

    test('upgrades supported width and height query parameters', () {
      expect(
        Song.highQualityArtworkUrl(
          'https://cdn.example.com/cover.jpg?w=320&h=320&fit=crop',
        ),
        'https://cdn.example.com/cover.jpg?w=1200&h=1200&fit=crop',
      );
    });

    test('leaves URLs without known resizing controls unchanged', () {
      const source = 'https://cdn.example.com/cover.jpg';
      expect(Song.highQualityArtworkUrl(source), source);
    });
  });

  test('Song.fromJson upgrades cached artwork URLs', () {
    final song = Song.fromJson({
      'id': 'ytm:abcdefghijk',
      'title': 'Test track',
      'artist': 'Test artist',
      'image_url':
          'https://lh3.googleusercontent.com/artwork=w160-h160-l90-rj',
      'media_url': '',
    });

    expect(
      song.imageUrl,
      'https://lh3.googleusercontent.com/artwork=w1200-h1200-l90-rj',
    );
  });
}
