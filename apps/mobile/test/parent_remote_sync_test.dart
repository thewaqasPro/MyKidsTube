import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:safe_tube/models/category_item.dart';
import 'package:safe_tube/models/child_profile.dart';
import 'package:safe_tube/models/video_item.dart';
import 'package:safe_tube/providers/app_provider.dart';
import 'package:safe_tube/screens/kid_home_screen.dart';
import 'package:safe_tube/screens/parent_account_auth_screen.dart';
import 'package:safe_tube/screens/parent_dashboard_screen.dart';
import 'package:safe_tube/services/database_service.dart';
import 'package:safe_tube/services/download_service.dart';
import 'package:safe_tube/services/vps_api_service.dart';

class _InMemoryDatabaseService extends DatabaseService {
  final Map<String, String> settings = {};
  final List<ChildProfile> profiles = [];
  final List<CategoryItem> categories = [
    CategoryItem(id: 'cartoons', name: 'Cartoons', icon: 'tv', displayOrder: 1),
  ];
  final List<VideoItem> videos = [];

  @override
  Future<String?> getSetting(String key) async => settings[key];

  @override
  Future<void> setSetting(String key, String value) async {
    settings[key] = value;
  }

  @override
  Future<List<ChildProfile>> getAllLocalProfiles() async => List.from(profiles);

  @override
  Future<void> upsertLocalProfile(ChildProfile profile) async {
    profiles.removeWhere((p) => p.id == profile.id);
    profiles.add(profile);
  }

  @override
  Future<List<CategoryItem>> getAllCategories() async => List.from(categories);

  @override
  Future<List<VideoItem>> getAllVideos({String? profileId}) async => List.from(videos);

  @override
  Future<List<VideoItem>> getDownloadedVideos({String? profileId}) async => [];

  @override
  Future<Set<String>> getFavoriteIds({String? profileId}) async => {};

  @override
  Future<Map<String, dynamic>> getWatchAnalytics({String? profileId}) async => {'today_seconds': 0};

  @override
  Future<Map<String, Map<String, dynamic>>> getVideoWatchSummaries({String? profileId}) async => {};

  @override
  Future<void> batchUpsertCatalog(
    List<CategoryItem> newCategories,
    List<VideoItem> newVideos, {
    String? profileId,
  }) async {
    videos
      ..clear()
      ..addAll(newVideos);
  }

  @override
  Future<List<String>> pruneRemovedVideos(
    List<String> validServerVideoIds, {
    String? profileId,
    bool allowEmpty = false,
    bool force = false,
    double maxPruneRatio = 0.50,
  }) async {
    if (validServerVideoIds.isEmpty && !allowEmpty) {
      return [];
    }
    final removed = videos.where((v) => !validServerVideoIds.contains(v.id)).map((v) => v.id).toList();
    videos.removeWhere((v) => !validServerVideoIds.contains(v.id));
    return removed;
  }

  @override
  Future<void> upsertVideo(VideoItem video, {String? profileId}) async {
    videos.removeWhere((v) => v.id == video.id);
    videos.add(video);
  }

  @override
  Future<void> unmarkDeletedVideo(String videoId) async {}

  @override
  Future<void> setAutoplayEnabled(bool enabled) async => setSetting('autoplay_enabled', enabled.toString());

  @override
  Future<void> setAutoplaySessionLimitMinutes(int minutes) async =>
      setSetting('autoplay_session_limit_minutes', minutes.toString());

  @override
  Future<void> setSkipIntroLongVideosEnabled(bool enabled) async =>
      setSetting('skip_intro_long_videos', enabled.toString());

  @override
  Future<void> setSkipIntroShortsEnabled(bool enabled) async => setSetting('skip_intro_shorts', enabled.toString());

  @override
  Future<void> setSkipIntroSeconds(int seconds) async => setSetting('skip_intro_seconds', seconds.toString());
}

class _FakeDownloadService extends Fake implements DownloadService {
  @override
  Future<int> getTotalCachedBytes() async => 0;
}

class _FakeSecureStorage extends FlutterSecureStorage {
  final Map<String, String> _store = {};

  @override
  Future<void> write({
    required String key,
    required String? value,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      _store.remove(key);
    } else {
      _store[key] = value;
    }
  }

  @override
  Future<String?> read({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      _store[key];

  @override
  Future<void> delete({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    _store.remove(key);
  }
}

class _MockSyncVpsApiService extends VpsApiService {
  bool signOutCalled = false;
  Map<String, dynamic>? lastSettingsPatch;
  Map<String, dynamic>? lastPairedRequest;
  Map<String, dynamic> nextSyncResponse = {'unchanged': true, 'sync_version': 1, 'remote_paused': false};
  Map<String, dynamic> overviewResponse = {
    'family': {'id': 'fam_test_1', 'name': "Alice's Family"},
    'settings': {
      'sync_version': 3,
      'daily_limit_minutes': 45,
      'autoplay_enabled': true,
      'skip_intro_long_videos': true,
      'skip_intro_shorts': false,
      'skip_intro_seconds': 5,
      'remote_paused': false,
    },
    'devices': [
      {'id': 'dev_1', 'device_name': "Maya's Tablet", 'profile_name': 'Maya', 'status': 'paired'}
    ],
    'profiles': [
      {'id': 'prof_1', 'family_id': 'fam_test_1', 'name': 'Maya', 'avatar_icon': 'bear', 'age_bracket': 'toddler'}
    ],
    'categories': [
      {'id': 'cartoons', 'name': 'Cartoons', 'icon': 'tv', 'display_order': 1}
    ],
    'videos': [],
  };

  @override
  Future<Map<String, dynamic>> signUpParent(
    String baseUrl, {
    required String name,
    required String email,
    required String password,
  }) async {
    setAuthToken('bearer_parent_tok_1');
    return {
      'success': true,
      'token': 'bearer_parent_tok_1',
      'user': {'id': 'u_1', 'name': name, 'email': email, 'role': 'parent'},
    };
  }

  @override
  Future<Map<String, dynamic>> signInParent(
    String baseUrl, {
    required String email,
    required String password,
  }) async {
    setAuthToken('bearer_parent_tok_2');
    return {
      'success': true,
      'token': 'bearer_parent_tok_2',
      'user': {'id': 'u_1', 'name': 'Alice', 'email': email, 'role': 'parent'},
    };
  }

  @override
  Future<void> signOutParent(String baseUrl) async {
    signOutCalled = true;
  }

  @override
  Future<Map<String, dynamic>?> fetchParentOverview(String baseUrl) async => overviewResponse;

  @override
  Future<Map<String, dynamic>> pairKidDevice(
    String baseUrl, {
    required String pairingCode,
    String? profileId,
    String? deviceName,
  }) async {
    lastPairedRequest = {'pairingCode': pairingCode, 'profileId': profileId, 'deviceName': deviceName};
    return {'success': true, 'device_id': 'dev_2', 'profile_id': profileId ?? 'prof_1'};
  }

  @override
  Future<Map<String, dynamic>?> updateRemoteSettings(
    String baseUrl,
    Map<String, dynamic> settingsPatch,
  ) async {
    lastSettingsPatch = settingsPatch;
    return {
      'success': true,
      'settings': {'remote_paused': settingsPatch['remote_paused'] ?? false},
    };
  }

  @override
  Future<bool> checkHealth(String baseUrl) async => true;

  @override
  Future<List<ChildProfile>> fetchProfiles(String baseUrl) async => [];

  @override
  Future<Map<String, dynamic>?> fetchCatalog(String baseUrl, {String? profileId}) async => {
        'sections': [
          {
            'category': {'id': 'cartoons', 'name': 'Cartoons', 'icon': 'tv', 'display_order': 1},
            'videos': [
              {
                'id': 'vid1',
                'title': 'Fun Video',
                'category_id': 'cartoons',
                'stream_url': 'https://example.com/1.mp4',
                'thumbnail_url': 'https://example.com/1.jpg',
                'status': 'embed',
              }
            ],
          }
        ],
        'all_videos': [
          {
            'id': 'vid1',
            'title': 'Fun Video',
            'category_id': 'cartoons',
            'stream_url': 'https://example.com/1.mp4',
            'thumbnail_url': 'https://example.com/1.jpg',
            'status': 'embed',
          }
        ],
      };

  @override
  Future<Map<String, dynamic>?> fetchCloudSync(
    String baseUrl, {
    int? sinceVersion,
    String? profileId,
    String? appVersion,
  }) async =>
      nextSyncResponse;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Parent Remote Account & Cloud Sync Tests', () {
    test('Parent sign-up transitions AppProvider into parentRemote mode and loads family overview', () async {
      final db = _InMemoryDatabaseService();
      final api = _MockSyncVpsApiService();
      final storage = _FakeSecureStorage();
      final provider = AppProvider(db: db, api: api, downloader: _FakeDownloadService(), secureStorage: storage);

      final res = await provider.signUpParentAccount(
        name: 'Alice',
        email: 'alice@example.com',
        password: 'Password123!',
      );

      expect(res['success'], isTrue);
      expect(provider.accountMode, equals(AccountMode.parentRemote));
      expect(provider.isParentRemoteMode, isTrue);
      expect(provider.remoteFamilyName, equals("Alice's Family"));
      expect(provider.remoteDevices.length, equals(1));
      expect(provider.dailyLimitMinutes, equals(45));
      expect(await storage.read(key: 'parent_auth_token'), equals('bearer_parent_tok_1'));

      // Remote pause & settings push
      await provider.setRemotePaused(true);
      expect(provider.isRemotePaused, isTrue);
      expect(api.lastSettingsPatch?['remote_paused'], isTrue);

      // Pair kid device from parent phone
      final pairRes = await provider.pairKidDeviceFromParent(
        pairingCode: 'ABC-234',
        profileId: 'prof_1',
        deviceName: "Leo's Phone",
      );
      expect(pairRes['success'], isTrue);
      expect(api.lastPairedRequest?['pairingCode'], equals('ABC-234'));

      // Sign out clears parent mode
      await provider.signOutParentAccount();
      expect(provider.isParentRemoteMode, isFalse);
      expect(api.signOutCalled, isTrue);
      expect(await storage.read(key: 'parent_auth_token'), isNull);
    });

    test('Kid device syncFromCloud applies remote settings, videos, and pause state', () async {
      final db = _InMemoryDatabaseService();
      await db.setSetting('is_device_paired', 'true');
      final api = _MockSyncVpsApiService();
      final storage = _FakeSecureStorage();
      await storage.write(key: 'device_auth_token', value: 'dev_tok_123');

      api.nextSyncResponse = {
        'unchanged': false,
        'sync_version': 7,
        'remote_paused': true,
        'settings': {
          'sync_version': 7,
          'daily_limit_minutes': 30,
          'autoplay_enabled': false,
          'skip_intro_long_videos': true,
          'skip_intro_shorts': true,
          'skip_intro_seconds': 8,
          'remote_paused': true,
          'remote_lock_message': 'Bedtime soon!',
        },
        'profiles': [
          {'id': 'prof_1', 'family_id': 'fam_1', 'name': 'Maya', 'avatar_icon': 'bear', 'age_bracket': 'toddler'}
        ],
        'sections': [
          {
            'category': {'id': 'cartoons', 'name': 'Cartoons', 'icon': 'tv', 'display_order': 1},
            'videos': [
              {
                'id': 'fam_1__dQw4w9WgXcQ',
                'youtube_id': 'dQw4w9WgXcQ',
                'title': 'Synced Cartoon',
                'category_id': 'cartoons',
                'stream_url': 'https://example.com/v.mp4',
                'thumbnail_url': 'https://example.com/v.jpg',
                'status': 'pending_download',
              }
            ],
          }
        ],
      };

      final provider = AppProvider(db: db, api: api, downloader: _FakeDownloadService(), secureStorage: storage);
      addTearDown(provider.dispose);
      await provider.init();

      expect(provider.isDevicePaired, isTrue);
      expect(provider.cloudSyncVersion, equals(7));
      expect(provider.isRemotePaused, isTrue);
      expect(provider.remoteLockMessage, equals('Bedtime soon!'));
      expect(provider.dailyLimitMinutes, equals(30));
      expect(provider.autoplayEnabled, isFalse);
      expect(provider.skipIntroSeconds, equals(8));
      expect(provider.allVideos.length, equals(1));
      expect(provider.allVideos.first.title, equals('Synced Cartoon'));

      // Explicit catalog_cleared clears synced videos when sections are empty
      api.nextSyncResponse = {
        'unchanged': false,
        'sync_version': 8,
        'catalog_cleared': true,
        'device': {'id': 'dev_public_99'},
        'sections': [],
      };
      await provider.syncFromCloud(force: true);
      expect(provider.deviceId, equals('dev_public_99'));
      expect(await db.getSetting('device_id'), equals('dev_public_99'));
      expect(provider.allVideos, isEmpty);
    });

    testWidgets('ParentAccountAuthScreen toggles register/login and signs in', (tester) async {
      final db = _InMemoryDatabaseService();
      final api = _MockSyncVpsApiService();
      final storage = _FakeSecureStorage();
      final provider = AppProvider(db: db, api: api, downloader: _FakeDownloadService(), secureStorage: storage);

      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: const MaterialApp(
            home: ParentAccountAuthScreen(openDashboardOnSuccess: false),
          ),
        ),
      );

      expect(find.text('Parent Cloud Sign In'), findsOneWidget);
      final createLink = find.text('New here? Create Parent Account');
      await tester.ensureVisible(createLink);
      await tester.tap(createLink);
      await tester.pumpAndSettle();

      expect(find.text('Create Parent Account'), findsOneWidget);
      expect(find.text('Parent Name'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextFormField, 'Parent Name'), 'Alice');
      await tester.enterText(find.widgetWithText(TextFormField, 'Email Address'), 'alice@example.com');
      await tester.enterText(find.widgetWithText(TextFormField, 'Password'), 'Password123!');

      final submitBtn = find.text('Create Account & Continue');
      await tester.ensureVisible(submitBtn);
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      expect(provider.isParentRemoteMode, isTrue);
    });

    testWidgets('KidHomeScreen displays remote pause overlay when isRemotePaused is true', (tester) async {
      final db = _InMemoryDatabaseService();
      await db.setSetting('starter_pack_prompted', 'true');
      await db.upsertVideo(
        VideoItem(
          id: 'vid1',
          title: 'Fun Video',
          categoryId: 'cartoons',
          streamUrl: 'https://example.com/1.mp4',
          thumbnailUrl: 'https://example.com/1.jpg',
        ),
      );
      final api = _MockSyncVpsApiService();
      final provider = AppProvider(db: db, api: api, downloader: _FakeDownloadService(), secureStorage: _FakeSecureStorage());
      await provider.init();
      await provider.setRemotePaused(true, message: 'Dinner time!');

      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: const MaterialApp(home: KidHomeScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Time for a Break!'), findsOneWidget);
      expect(find.text('Dinner time!'), findsOneWidget);
      provider.dispose();
    });

    testWidgets('ParentDashboardScreen Settings tab displays Parent Cloud Account card', (tester) async {
      final provider = AppProvider(
        db: _InMemoryDatabaseService(),
        api: _MockSyncVpsApiService(),
        downloader: _FakeDownloadService(),
        secureStorage: _FakeSecureStorage(),
      );

      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: const MaterialApp(
            home: ParentDashboardScreen(isUsingDefaultPinOverride: false),
          ),
        ),
      );

      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();

      final advancedTile = find.text('Advanced & Self-Hosting');
      await tester.ensureVisible(advancedTile);
      await tester.tap(advancedTile);
      await tester.pumpAndSettle();

      expect(find.text('Parent Cloud Account & Remote Sync'), findsOneWidget);
    });
  });
}
