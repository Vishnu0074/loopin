import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:loopin/bloc/auth_bloc.dart';
import 'package:loopin/bloc/library_bloc.dart';
import 'package:loopin/main.dart';
import 'package:loopin/models/playlist.dart';
import 'package:loopin/models/song.dart';
import 'package:loopin/screens/login_page.dart';
import 'package:loopin/screens/playlists_page.dart';
import 'package:loopin/screens/signup_page.dart';
import 'package:loopin/screens/splash.dart';
import 'package:loopin/services/auth_service.dart';
import 'package:loopin/services/playlist_service.dart';

void main() {
  testWidgets('Loopin app boots', (WidgetTester tester) async {
    await tester.pumpWidget(const LoopinApp());
    await tester.pump();

    expect(find.byType(LoopinApp), findsOneWidget);
  });

  testWidgets('SplashScreen renders and handles interactive touches', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: SplashScreen()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(SplashScreen), findsOneWidget);
    expect(find.text('Because one play is never enough.'), findsOneWidget);

    // Simulate interactive tap on the background
    await tester.tap(find.byType(SplashScreen));
    await tester.pump(const Duration(milliseconds: 100));
  });

  testWidgets('LoginPage renders minimal interface with fields and buttons', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider(
          create: (_) => AuthBloc(AuthService()),
          child: const LoginPage(initialEmail: 'test@example.com'),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(LoginPage), findsOneWidget);
    expect(find.text('Sign In'), findsWidgets);
    expect(find.text('Because one play is never enough.'), findsOneWidget);
    expect(find.text('test@example.com'), findsOneWidget);
    expect(find.text('Continue as guest'), findsOneWidget);
    expect(find.text('Create one'), findsOneWidget);
  });

  testWidgets('successful signup returns to login with the email filled', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      BlocProvider(
        create: (_) => AuthBloc(_FakeAuthService()),
        child: MaterialApp(
          home: BlocListener<AuthBloc, AuthState>(
            listenWhen: (_, state) => state is AuthUnauthenticated,
            listener: (context, state) {
              Navigator.of(context).popUntil((route) => route.isFirst);
            },
            child: const LoginPage(),
          ),
        ),
      ),
    );

    await tester.drag(
      find.byType(SingleChildScrollView).first,
      const Offset(0, -250),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Create one'));
    await tester.tap(find.text('Create one'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(SignupPage), findsOneWidget);
    expect(find.text('Join the loop.'), findsOneWidget);

    final signupFields = find.descendant(
      of: find.byType(SignupPage),
      matching: find.byType(TextField),
    );
    await tester.enterText(signupFields.at(0), 'vishnu@gmail.com');
    await tester.enterText(signupFields.at(1), '1234567890');
    await tester.enterText(signupFields.at(2), 'password123');
    await tester.enterText(signupFields.at(3), 'password123');
    await tester.ensureVisible(
      find.widgetWithText(FilledButton, 'Create account'),
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
    await tester.pumpAndSettle();

    expect(find.byType(SignupPage), findsNothing);
    expect(find.text('Sign In'), findsWidgets);
    expect(
      tester.widget<TextField>(find.byType(TextField).first).controller?.text,
      'vishnu@gmail.com',
    );
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('create playlist by name and stay on playlist list', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider(
          create: (_) => LibraryBloc(_FakePlaylistService()),
          child: const PlaylistsPage(),
        ),
      ),
    );

    await tester.tap(find.byIcon(Icons.add_rounded).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Create playlist'), findsNWidgets(2));
    expect(find.text('Privacy'), findsNothing);
    expect(find.text('Private'), findsNothing);
    expect(find.text('Public'), findsNothing);

    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Create playlist'), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byIcon(Icons.add_rounded).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byType(TextField), 'Road Trip');
    await tester.tap(find.widgetWithText(FilledButton, 'Create playlist'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();

    expect(find.text('Road Trip'), findsOneWidget);
    expect(find.text('Your playlists'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('add songs sheet shows artwork and keeps LibraryBloc available', (
    WidgetTester tester,
  ) async {
    final service = _FakePlaylistService();
    final playlist = Playlist(id: 1, name: 'Road Trip', songCount: 0);
    final libraryBloc = LibraryBloc(service);
    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider.value(
          value: libraryBloc,
          child: PlaylistDetailPage(playlist: playlist, api: service),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();

    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();

    expect(
      find.text('Choose from your library or search music.'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('add-song-song-1')), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    final cover = tester.widget<Image>(find.byType(Image));
    expect((cover.image as NetworkImage).url, 'https://example.com/cover.jpg');
    expect(find.text('Search music...'), findsOneWidget);

    await tester.tap(find.byTooltip('Add to playlist'));
    await tester.pump();
    await tester.pump();

    expect(service.addedSong?.id, 'song-1');
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('playlist owner can publish and unpublish a playlist', (
    WidgetTester tester,
  ) async {
    final service = _FakePlaylistService();
    final libraryBloc = LibraryBloc(service);
    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider.value(
          value: libraryBloc,
          child: PlaylistDetailPage(
            playlist: Playlist(id: 1, name: 'Road Trip', songCount: 0),
            api: service,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();

    await tester.tap(find.text('Publish playlist'));
    await tester.pump();
    await tester.pump();
    expect(service.lastVisibility, isTrue);
    expect(find.text('Playlist is public'), findsOneWidget);

    await tester.tap(find.text('Playlist is public'));
    await tester.pump();
    await tester.pump();
    expect(service.lastVisibility, isFalse);
    expect(find.text('Publish playlist'), findsOneWidget);

    await tester.pump(const Duration(seconds: 4));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

class _FakePlaylistService extends PlaylistService {
  Song? addedSong;
  bool isPublic = false;
  bool? lastVisibility;

  @override
  Future<Playlist> create(String name, {bool isPublic = false}) async {
    return Playlist(id: 1, name: name, songCount: 0, isPublic: isPublic);
  }

  @override
  Future<Map<String, dynamic>> detail(int id) async => {
    'can_edit': true,
    'is_public': isPublic,
    'songs': const [],
  };

  @override
  Future<void> setVisibility(int id, {required bool isPublic}) async {
    this.isPublic = isPublic;
    lastVisibility = isPublic;
  }

  @override
  Future<Map<String, dynamic>> sources() async => {
    'liked': [
      {
        'song_id': 'song-1',
        'title': 'First Song',
        'artist': 'Example Artist',
        'image_url': 'https://example.com/cover.jpg',
      },
    ],
    'recent': const [],
  };

  @override
  Future<void> addSong(int id, Song song) async {
    addedSong = song;
  }

  @override
  Future<List<Playlist>> list() async => [
    Playlist(id: 1, name: 'Road Trip', songCount: 1),
  ];

  @override
  Future<List<Song>> likedSongs() async => const [];
}

class _FakeAuthService extends AuthService {
  @override
  Future<void> register({
    required String email,
    required String phone,
    required String password,
    required String passwordConfirm,
  }) async {}
}
