import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import '../services/audio_service.dart';
import 'music_player_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final TextEditingController _controller = TextEditingController();
  final List<Chips> category = [
    Chips("Malayalam"),
    Chips("Lofi"),
    Chips("Hindi"),
    Chips("Reverbed"),
    Chips("Dance"),
    Chips("Jazz"),
    Chips("Pop"),
    Chips("Trending"),
    Chips("Melody"),
    Chips("Evergreen"),
    Chips("Classical"),
    Chips("Loopin"),
  ];
  List<Artist> artdetails = [
    Artist("Sithara", "https://raw.githubusercontent.com/Vishnu0074/Loopin_MediaDir/main/Loopin_Artists/sithara.png"),
    Artist("K.S Chithra", "https://raw.githubusercontent.com/Vishnu0074/Loopin_MediaDir/main/Loopin_Artists/chithra.webp"),
    Artist("Fejo", "https://raw.githubusercontent.com/Vishnu0074/Loopin_MediaDir/main/Loopin_Artists/fejo.webp"),
    Artist("Vedan", "https://raw.githubusercontent.com/Vishnu0074/Loopin_MediaDir/main/Loopin_Artists/vedan.webp"),
    Artist("Vithu Prathap", "https://raw.githubusercontent.com/Vishnu0074/Loopin_MediaDir/main/Loopin_Artists/vithu.webp"),
    Artist("Yesudas", "https://raw.githubusercontent.com/Vishnu0074/Loopin_MediaDir/main/Loopin_Artists/yesudas.jpg"),
    Artist("Shreya Ghoshal", "https://raw.githubusercontent.com/Vishnu0074/Loopin_MediaDir/main/Loopin_Artists/shreya.jpg"),
  ];


  String selectedCategory = 'Malayalam';
  List<Song> _songs = [];
  bool _isLoading = false;
  final AudioPlayer _player = GlobalAudioService().audioPlayer;

  @override
  void initState() {
    super.initState();
    _fetchSongs(selectedCategory);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _fetchSongs(String category) async {
    setState(() {
      selectedCategory = category;
      _isLoading = true;
      _songs = [];
    });

    try {
      final response = await http.get(
        Uri.parse('https://saavn.dev/api/search/songs?query=$category'),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final List results = data['data']['results'];

        final List<Song> songs = [];

        for (var song in results.take(30)) {
          final id = song['id'];
          final detailsResp = await http.get(
            Uri.parse('https://saavn.dev/api/songs/$id'),
          );
          if (detailsResp.statusCode == 200) {
            final songJson = jsonDecode(detailsResp.body)['data'][0];
            songs.add(Song.fromJson(songJson));
          }
        }

        setState(() {
          _songs = songs;
        });
      } else {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text("Failed to fetch songs")));
      }
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text("Error: $e")));
    } finally {
      setState(() => _isLoading = false);
    }
  }

  void _play(String url) async {
    try {
      await _player.setUrl(url);
      _player.play();
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text("Error playing song")));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xff0d0d0d),
      body: Column(
        children: [
          if (_isLoading)
            const LinearProgressIndicator(
              color: Colors.pinkAccent,
              backgroundColor: Color(0xff0d0d0d),
              minHeight: 1,
            ),
          SizedBox(height: 30),

          Expanded(
            child: Stack(
              children: [
                Column(
                  children: [


                    // Search Bar
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 5, 20, 8),
                      child: TextFormField(
                        controller: _controller,
                        onFieldSubmitted: (value) => _fetchSongs(value),
                        style: const TextStyle(color: Colors.white),
                        decoration: InputDecoration(
                          filled: true,
                          fillColor: Color(0xFF0D0D0D),
                          hintText: "Search songs...",
                          hintStyle: const TextStyle(color: Colors.white70),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 14,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(25),
                            borderSide: const BorderSide(color: Colors.pinkAccent),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(25),
                            borderSide: const BorderSide(color: Colors.pinkAccent),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(25),
                            borderSide: const BorderSide(
                              color: Colors.pinkAccent,
                              width: 2,
                            ),
                          ),
                          suffixIcon: IconButton(
                            icon: const Icon(Icons.search, color: Colors.white),
                            onPressed: () => _fetchSongs(_controller.text),
                          ),
                        ),
                      ),
                    ),

                    // Filter Chips
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 8,
                      ),
                      child: Wrap(
                        spacing: 4,
                        runSpacing: -6,
                        children: List.generate(category.length, (index) {
                          final cat = category[index].cat!;
                          return FilterChip(
                            label: Text(
                              cat,
                              style: const TextStyle(color: Colors.white),
                            ),
                            selected: selectedCategory == cat,
                            onSelected: (_) => _fetchSongs(cat),
                            backgroundColor: Color(0xff0d0d0d),
                            selectedColor: Colors.pinkAccent,
                            side: const BorderSide(color: Colors.pinkAccent),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                            checkmarkColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 2,
                            ),
                            labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                          );
                        }),
                      ),
                    ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: MediaQuery.of(context).size.width*0.87,
                          child: SizedBox(
                            height: 110,
                            child: ListView.builder(

                              itemCount: artdetails.length,
                              shrinkWrap: true,
                              scrollDirection: Axis.horizontal,
                              itemBuilder: (BuildContext context, int index) {
                                return InkWell(
                                  onTap: () => _fetchSongs("${artdetails[index].name!} malayalam"),
                                  child: Column(
                                    children: [
                                      Padding(
                                        padding: const EdgeInsets.all(8.0),
                                        child: Container(
                                          height: 70,
                                          width: 70,
                                          decoration: BoxDecoration(
                                            borderRadius: BorderRadius.circular(50),
                                            image: DecorationImage(
                                              image: NetworkImage("${artdetails[index].img}"),
                                              fit: BoxFit.cover,
                                            ),
                                          ),
                                        ),
                                      ),
                                      Text("${artdetails[index].name}",style: TextStyle(color: Colors.white),),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                      ],
                    ),

                    Expanded(
                      child: _songs.isEmpty && !_isLoading
                          ? const Center(
                              child: Text(
                                "Select a category to explore music",
                                style: TextStyle(color: Colors.grey),
                              ),
                            )
                          : ListView.builder(
                              itemCount: _songs.length,
                              itemBuilder: (context, index) {
                                final song = _songs[index];
                                return ListTile(
                                  leading: song.imageUrl.isNotEmpty
                                      ? ClipRRect(
                                          borderRadius: BorderRadius.circular(6),
                                          child: Image.network(
                                            song.imageUrl,
                                            width: 50,
                                            height: 50,
                                            fit: BoxFit.cover,
                                          ),
                                        )
                                      : const Icon(
                                          Icons.music_note,
                                          color: Colors.pinkAccent,
                                        ),
                                  title: Text(
                                    song.title,
                                    style: const TextStyle(color: Colors.white),
                                  ),
                                  subtitle: Text(
                                    song.artist,
                                    style: const TextStyle(color: Colors.pink),
                                  ),
                                  trailing: IconButton(
                                    icon: const Icon(
                                      Icons.play_arrow,
                                      color: Colors.pinkAccent,
                                    ),
                                    onPressed: () {
                                      Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) => MusicPlayerPage(
                                            title: song.title,
                                            artist: song.artist,
                                            imageUrl: song.imageUrl,
                                            mediaUrl: song.mediaUrl,
                                            playlistUrls: _songs
                                                .map((s) => s.mediaUrl)
                                                .toList(),
                                            currentIndex: index,
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// Chip Model
class Chips {
  String? cat;
  Chips(this.cat);
}

class Artist {
  String? name, img;
  Artist(this.name, this.img);
}

// Song Model
class Song {
  final String title;
  final String artist;
  final String mediaUrl;
  final String imageUrl;

  Song({
    required this.title,
    required this.artist,
    required this.mediaUrl,
    required this.imageUrl,
  });

  factory Song.fromJson(Map<String, dynamic> json) {
    String artist = 'Unknown Artist';

    try {
      if (json['primaryArtists'] != null &&
          json['primaryArtists'].toString().isNotEmpty) {
        // Example format: "Arijit Singh, Shreya Ghoshal"
        artist = json['primaryArtists'].toString();
      } else if (json['artistMap']?['primary_artists'] != null) {
        List artistList = json['artistMap']['primary_artists'];
        if (artistList.isNotEmpty) {
          artist = artistList.map((a) => a['name']).join(', ');
        }
      } else if (json['artists']?['primary'] != null) {
        List artistList = json['artists']['primary'];
        if (artistList.isNotEmpty) {
          artist = artistList.map((a) => a['name']).join(', ');
        }
      }
    } catch (e) {
      print('Artist parsing error: $e');
    }

    String mediaUrl = '';
    try {
      final downloadUrl = json['downloadUrl'];
      if (downloadUrl is List && downloadUrl.isNotEmpty) {
        mediaUrl = downloadUrl.last['url'] ?? '';
      }
    } catch (e) {
      print('Media URL parsing error: $e');
    }

    String imageUrl = '';
    try {
      if (json['image'] != null && json['image'] is List) {
        final images = json['image'] as List;
        final highRes = images.firstWhere(
          (img) => img['quality'] == '500x500',
          orElse: () => images.last,
        );
        imageUrl = highRes['url'] ?? '';
      } else if (json['image'] is String) {
        imageUrl = json['image'];
      }
    } catch (e) {
      print('Image URL parsing error: $e');
    }

    return Song(
      title: json['name'] ?? 'Unknown Title',
      artist: artist,
      mediaUrl: mediaUrl,
      imageUrl: imageUrl,
    );
  }
}

