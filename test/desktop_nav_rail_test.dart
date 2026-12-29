import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:just_audio/just_audio.dart';
import 'package:kgka_music_hl/controllers/auth_controller.dart';
import 'package:kgka_music_hl/controllers/download_controller.dart';
import 'package:kgka_music_hl/controllers/local_music_controller.dart';
import 'package:kgka_music_hl/controllers/player_controller.dart';
import 'package:kgka_music_hl/controllers/theme_controller.dart';
import 'package:kgka_music_hl/core/api_client.dart';
import 'package:kgka_music_hl/services/cache_service.dart';
import 'package:kgka_music_hl/services/download_service.dart';
import 'package:kgka_music_hl/services/music_api.dart';
import 'package:kgka_music_hl/services/music_audio_handler.dart';
import 'package:kgka_music_hl/ui/app_theme.dart';
import 'package:kgka_music_hl/ui/design_tokens.dart';
import 'package:kgka_music_hl/ui/pages/app_shell.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeSession extends Fake implements AudioSession {
  @override
  Stream<AudioInterruptionEvent> get interruptionEventStream =>
      const Stream.empty();
  @override
  Stream<void> get becomingNoisyEventStream => const Stream.empty();
  @override
  Stream<Set<AudioDevice>> get devicesStream => const Stream.empty();
  @override
  Stream<AudioDevicesChangedEvent> get devicesChangedEventStream =>
      const Stream.empty();
  @override
  Future<void> configure(AudioSessionConfiguration configuration) async {}
  @override
  Future<Set<AudioDevice>> getDevices({
    bool includeInputs = true,
    bool includeOutputs = true,
  }) async => {};
}

class _FakeAudioPlayer extends Fake implements AudioPlayer {
  final states = StreamController<PlayerState>.broadcast(sync: true);
  final processing = StreamController<ProcessingState>.broadcast(sync: true);
  double _volume = 1.0;

  @override
  bool get playing => false;
  @override
  ProcessingState get processingState => ProcessingState.ready;
  @override
  Stream<PlayerState> get playerStateStream => states.stream;
  @override
  Stream<ProcessingState> get processingStateStream => processing.stream;
  @override
  Stream<Duration> get positionStream => const Stream.empty();
  @override
  Stream<Duration?> get durationStream => const Stream.empty();
  @override
  Stream<int?> get androidAudioSessionIdStream => const Stream.empty();
  @override
  Duration get position => Duration.zero;
  @override
  int? get androidAudioSessionId => null;
  @override
  double get volume => _volume;
  @override
  Future<void> setVolume(double value) async => _volume = value;
  @override
  Future<void> setSpeed(double speed) async {}
}

class _FakeHandler extends Fake implements MusicAudioHandler {
  @override
  final _FakeAudioPlayer audioPlayer = _FakeAudioPlayer();

  @override
  void attachTransportControls({
    Future<void> Function()? onNext,
    Future<void> Function()? onPrevious,
    void Function()? onPause,
    void Function()? onPlay,
    void Function()? onSystemPlayStarted,
    Future<void>? Function()? prepareSystemPlay,
    Future<void>? Function(Duration position)? onSeek,
    Future<void> Function(int index)? onSkipToQueueItem,
  }) {}

  @override
  void attachPlaybackGate(dynamic decide) {}
  @override
  void attachGateReady(Future<void> Function() ready) {}
  @override
  void setBluetoothLyricsTitleSync(bool enabled) {}
  @override
  void detachTransportControls() {}
  @override
  Future<void> pause({bool userInitiated = true}) async {}
  @override
  Future<void> close() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> pumpDesktopAppShell(
    WidgetTester tester, {
    required ThemeData themeData,
    Size windowSize = const Size(1080, 720),
    double textScale = 1.0,
  }) async {
    tester.view.physicalSize = windowSize;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final theme = ThemeController();
    await theme.setCarModeEnabled(false);
    addTearDown(theme.dispose);

    final client = ApiClient(
      client: MockClient((_) async => http.Response('{}', 200)),
    );
    addTearDown(client.close);
    final api = MusicApi(client);
    final cache = CacheService();
    final auth = AuthController(api, cache);
    addTearDown(auth.dispose);

    final player = PlayerController(
      api,
      _FakeHandler(),
      audioSessionProvider: () async => _FakeSession(),
    );
    await player.settingsRestored;
    addTearDown(player.dispose);

    final downloadService = DownloadService();
    addTearDown(downloadService.dispose);
    final downloads = DownloadController(downloadService, api);
    addTearDown(downloads.dispose);

    final localMusic = LocalMusicController(autoInit: false);
    addTearDown(localMusic.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: themeData,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: AppShell(
          api: api,
          auth: auth,
          player: player,
          cache: cache,
          downloads: downloads,
          theme: theme,
          localMusic: localMusic,
        ),
      ),
    );
    await tester.pump();
  }

  Finder destinationTileFinder(String label) {
    return find.ancestor(
      of: find.text(label),
      matching: find.byType(AnimatedContainer),
    );
  }

  Finder destinationInkWellFinder(String label) {
    return find.ancestor(of: find.text(label), matching: find.byType(InkWell));
  }

  for (final isDark in [false, true]) {
    testWidgets(
      'macOS navigation rail destinations span full inner width and switch selection cleanly (dark=$isDark)',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
        try {
          final themeData = isDark ? AppTheme.dark() : AppTheme.light();
          await pumpDesktopAppShell(tester, themeData: themeData);

          const labels = ['搜索', '首页', '排行榜', '电台', '我的', '设置'];
          const expectedRadius = BorderRadius.all(
            Radius.circular(AppRadius.md),
          );

          for (final label in labels) {
            final tileFinder = destinationTileFinder(label);
            final inkWellFinder = destinationInkWellFinder(label);
            expect(tileFinder, findsOneWidget, reason: 'missing tile $label');
            expect(
              inkWellFinder,
              findsOneWidget,
              reason: 'missing InkWell $label',
            );

            // 88px rail - 1px right border - 20px horizontal padding = 67px
            final tileSize = tester.getSize(tileFinder);
            final inkWellSize = tester.getSize(inkWellFinder);
            expect(
              tileSize.width,
              closeTo(67, 1),
              reason:
                  '$label highlight should fill rail inner width instead of shrinking to icon width',
            );
            expect(tileSize.height, 56);
            expect(inkWellSize, tileSize);

            final inkWell = tester.widget<InkWell>(inkWellFinder);
            expect(inkWell.borderRadius, expectedRadius);
          }

          BoxDecoration decorationOf(String label) {
            final container = tester.widget<AnimatedContainer>(
              destinationTileFinder(label),
            );
            return container.decoration! as BoxDecoration;
          }

          final expectedSelectedColor = themeData.colorScheme.primary
              .withValues(alpha: isDark ? .18 : .11);

          // 初始选中“首页”
          expect(decorationOf('首页').color, expectedSelectedColor);
          expect(decorationOf('首页').borderRadius, expectedRadius);
          expect(decorationOf('排行榜').color, Colors.transparent);
          expect(decorationOf('电台').color, Colors.transparent);
          expect(decorationOf('我的').color, Colors.transparent);

          // 依次切换“排行榜” -> “电台” -> “我的” -> “首页”
          for (final target in ['排行榜', '电台', '我的', '首页']) {
            await tester.tap(destinationInkWellFinder(target));
            await tester.pump();
            await tester.pump(AppMotion.fast);

            expect(decorationOf(target).color, expectedSelectedColor);
            for (final other in ['首页', '排行榜', '电台', '我的']) {
              if (other != target) {
                expect(decorationOf(other).color, Colors.transparent);
              }
            }
          }

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(seconds: 1));
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );
  }

  testWidgets(
    'macOS navigation rail renders without overflow at 840x580 and 120% text scale',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      try {
        await pumpDesktopAppShell(
          tester,
          themeData: AppTheme.light(),
          windowSize: const Size(840, 580),
          textScale: 1.2,
        );
        expect(tester.takeException(), isNull);

        for (final label in ['搜索', '首页', '排行榜', '电台', '我的', '设置']) {
          expect(
            tester.getSize(destinationTileFinder(label)).width,
            closeTo(67, 1),
          );
        }

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );
}
