import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:safe_tube/models/category_item.dart';
import 'package:safe_tube/models/video_item.dart';
import 'package:safe_tube/providers/app_provider.dart';
import 'package:safe_tube/screens/kid_player_screen.dart';
import 'package:safe_tube/screens/kid_shorts_feed_screen.dart';
import 'package:safe_tube/services/database_service.dart';
import 'package:safe_tube/services/parent_pin_service.dart';
import 'package:safe_tube/services/vps_api_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

import 'player_orientation_button_test.dart' hide main;

class _SyncApi extends Fake implements VpsApiService {
  Map<String, dynamic>? next;

  @override
  void setAuthToken(String? token) {}
  @override
  Future<Map<String, dynamic>?> fetchCloudSync(String baseUrl, {int? sinceVersion, String? profileId, String? appVersion}) async =>
      next;
}

VideoItem _short(String id) => VideoItem(
      id: id,
      title: id,
      categoryId: 'shorts',
      sourceUrl: 'https://www.youtube.com/shorts/abc123xyz00',
      duration: 20,
      streamUrl: 'https://example.com/$id.mp4',
      thumbnailUrl: '',
      status: 'ready',
      youtubeId: 'abc123xyz00',
    );

void main() {
  setUp(() {
    VideoPlayerPlatform.instance = FakeVideoPlayerPlatform();
    WebViewPlatform.instance = TestWebViewPlatform();
    FlutterSecureStorage.setMockInitialValues({'device_auth_token': 'tok_test'});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
  });

  AppProvider newProvider() =>
      AppProvider(db: TestFakeDatabaseService(), api: FakeVpsApiService(), downloader: FakeDownloadService());

  void useUpDailyLimit(AppProvider provider) {
    while (provider.watchBlock == null) {
      provider.recordPlaybackSecond();
    }
  }

  Future<void> openFromHome(WidgetTester tester, AppProvider provider, Widget screen) async {
    await tester.pumpWidget(
      ChangeNotifierProvider<AppProvider>.value(
        value: provider,
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen)),
              child: const Text('HOME'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('HOME'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  final screens = <String, Widget Function()>{
    'long player': () => KidPlayerScreen(video: createTestVideo(), playlist: [createTestVideo()]),
    'shorts': () => KidShortsFeedScreen(videos: [_short('s1'), _short('s2')]),
  };

  screens.forEach((name, build) {
    testWidgets('Remote pause closes the $name immediately', (tester) async {
      final provider = newProvider();
      final screen = build();
      await openFromHome(tester, provider, screen);
      expect(find.byWidget(screen), findsOneWidget);

      await provider.setRemotePaused(true);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byWidget(screen), findsNothing);
      expect(find.text('HOME'), findsOneWidget);
    });

    testWidgets('Reopening the $name after the time limit stays blocked until extended', (tester) async {
      final provider = newProvider();
      useUpDailyLimit(provider);
      await openFromHome(tester, provider, build());
      expect(find.text("Time's up"), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await provider.allowMoreTime(const Duration(minutes: 15));
      await openFromHome(tester, provider, build());
      expect(find.text("Time's up"), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('Time running out stops the $name mid-video and more time resumes it', (tester) async {
      final provider = newProvider();
      await openFromHome(tester, provider, build());
      final before = provider.screenTime.playedSeconds;
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(provider.screenTime.playedSeconds, greaterThan(before));

      useUpDailyLimit(provider);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.text("Time's up"), findsOneWidget);
      final stoppedAt = provider.screenTime.playedSeconds;
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(provider.screenTime.playedSeconds, stoppedAt);

      await provider.allowMoreTime(const Duration(minutes: 15));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text("Time's up"), findsNothing);
      expect(provider.screenTime.playedSeconds, greaterThan(stoppedAt));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    });
  });

  testWidgets('Swiping to another video cannot get past the time limit', (tester) async {
    final provider = newProvider();
    final a = createTestVideo(id: 'a');
    await openFromHome(tester, provider, KidPlayerScreen(video: a, playlist: [a, createTestVideo(id: 'b')]));
    useUpDailyLimit(provider);

    // Controls are still visible: swiping has to work through them
    expect(find.byIcon(Icons.pause_rounded), findsOneWidget);
    await tester.flingFrom(const Offset(200, 450), const Offset(0, -350), 2000);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text("Time's up"), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  for (final size in const [Size(360, 640), Size(640, 360)]) {
    testWidgets('Menu shows all icons on screen at ${size.width.toInt()}x${size.height.toInt()}', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final provider = newProvider();
      await provider.setPlayerSidebarEnabled(true);
      await provider.setMultiProfilesEnabled(true);
      await openFromHome(tester, provider, screens['long player']!());

      await tester.tap(find.byKey(const Key('player_action_center_trigger')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(tester.takeException(), isNull);
      for (final id in ['exit', 'lock', 'rotate', 'mute', 'rewind', 'forward', 'up_next', 'profile']) {
        final rect = tester.getRect(find.byKey(Key('player_action_$id')));
        expect((Offset.zero & size).contains(rect.topLeft) && (Offset.zero & size).contains(rect.bottomRight), isTrue,
            reason: '$id at $rect');
      }
      await tester.pumpWidget(const SizedBox());
    });
  }

  group('Paired kid device cloud sync', () {
    late DatabaseService service;
    late Database db;

    setUp(() async {
      sqfliteFfiInit();
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      service = await DatabaseService.createTestInstance(db);
      await service.setSetting('is_device_paired', 'true');
    });
    tearDown(() => db.close());

    Map<String, dynamic> payload(int version, List<String> ids, {bool paused = false}) => {
          'unchanged': false,
          'settings': {'sync_version': version, 'remote_paused': paused, 'remote_lock_message': ''},
          'sections': [
            {
              'category': {'id': 'cartoons', 'name': 'Cartoons'},
              'videos': [
                for (final id in ids) {'id': id, 'title': id, 'category_id': 'cartoons', 'status': 'pending_download'},
              ],
            },
          ],
        };

    test('Large remote removals apply, videos added on the device survive', () async {
      final api = _SyncApi()..next = payload(1, [for (var i = 0; i < 10; i++) 'cloud_$i']);
      final provider = AppProvider(db: service, api: api, downloader: FakeDownloadService());
      addTearDown(provider.dispose);
      await provider.init();
      await service.batchUpsertCatalog([CategoryItem(id: 'cartoons', name: 'Cartoons')], [
        for (var i = 0; i < 5; i++)
          VideoItem(id: 'local_$i', title: 'l', categoryId: 'cartoons', streamUrl: '', thumbnailUrl: '', status: 'embed'),
      ]);

      api.next = payload(2, ['cloud_0']);
      await provider.syncFromCloud();
      expect(provider.allVideos.map((v) => v.id).toSet(), {'cloud_0', for (var i = 0; i < 5; i++) 'local_$i'});
    });

    test('Remote pause survives an offline restart and is lifted when unpaired', () async {
      final api = _SyncApi()..next = payload(1, ['cloud_0'], paused: true);
      final first = AppProvider(db: service, api: api, downloader: FakeDownloadService());
      await first.init();
      expect(first.isRemotePaused, isTrue);
      first.dispose();

      api.next = {'unchanged': true}; // nothing new from the server
      final second = AppProvider(db: service, api: api, downloader: FakeDownloadService());
      addTearDown(second.dispose);
      await second.init();
      expect(second.isRemotePaused, isTrue);

      api.next = {'unauthorized': true};
      await second.syncFromCloud();
      expect(second.isRemotePaused, isFalse);
      expect(await service.getSetting('remote_paused'), 'false');

      // The videos stay, but the device waits for a grown-up, also after a restart
      expect(second.needsPairing, isTrue);
      expect(second.allVideos, isNotEmpty);
      final third = AppProvider(db: service, api: api, downloader: FakeDownloadService());
      addTearDown(third.dispose);
      await third.init();
      expect(third.needsPairing, isTrue);
      await third.continueWithoutPairing();
      expect(await service.getSetting('needs_pairing'), 'false');
    });

    test('Bedtime and rules survive an offline restart', () async {
      final api = _SyncApi()..next = payload(1, ['cloud_0']);
      (api.next!['settings'] as Map<String, Object>)
          .addAll({'daily_limit_minutes': 20, 'bedtime_start': '20:00', 'bedtime_end': '07:00'});
      final first = AppProvider(db: service, api: api, downloader: FakeDownloadService());
      await first.init();
      first.dispose();

      api.next = null; // offline
      final second = AppProvider(db: service, api: api, downloader: FakeDownloadService());
      addTearDown(second.dispose);
      await second.init();
      expect(second.dailyLimitMinutes, 20);
      expect((second.bedtimeStart, second.bedtimeEnd), ('20:00', '07:00'));
      expect(second.allVideos.map((v) => v.id), contains('cloud_0'));
    });

    test('A PIN reset from the parent applies once, never one from before pairing', () async {
      final api = _SyncApi()..next = payload(1, ['cloud_0']);
      void resetAt(int version, String? at) {
        api.next = payload(version, ['cloud_0']);
        (api.next!['settings'] as Map)['pin_reset_at'] = at;
      }

      resetAt(1, '2026-01-01T00:00:00Z');
      final provider = AppProvider(db: service, api: api, downloader: FakeDownloadService());
      addTearDown(provider.dispose);
      await provider.init();
      expect(await provider.changeParentPin(currentPin: '1234', newPin: '7777'), PinCheck.ok);

      resetAt(2, '2026-01-01T00:00:00Z');
      await provider.syncFromCloud();
      expect(await provider.isUsingDefaultPin(), isFalse);

      resetAt(3, '2026-02-01T00:00:00Z');
      await provider.syncFromCloud();
      expect(await provider.isUsingDefaultPin(), isTrue);
    });
  });
}
