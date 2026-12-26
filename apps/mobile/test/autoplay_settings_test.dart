import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:safe_tube/models/video_item.dart';
import 'package:safe_tube/models/category_item.dart';
import 'package:safe_tube/models/child_profile.dart';
import 'package:safe_tube/providers/app_provider.dart';
import 'package:safe_tube/screens/parent_dashboard_screen.dart';
import 'package:safe_tube/screens/parent_gate_dialog.dart';
import 'package:safe_tube/services/database_service.dart';
import 'package:safe_tube/services/download_service.dart';
import 'package:safe_tube/services/screen_time_service.dart';
import 'package:safe_tube/services/vps_api_service.dart';

class InMemoryDatabaseService extends Fake implements DatabaseService {
  final Map<String, String> _settings = {};

  @override
  Future<String?> getSetting(String key) async => _settings[key];

  @override
  Future<void> setSetting(String key, String value) async {
    _settings[key] = value;
  }

  @override
  Future<bool> getAutoplayEnabled() async {
    final val = await getSetting('autoplay_enabled');
    if (val == null) return true;
    return val == 'true';
  }

  @override
  Future<void> setAutoplayEnabled(bool enabled) async {
    await setSetting('autoplay_enabled', enabled ? 'true' : 'false');
  }

  @override
  Future<int> getAutoplaySessionLimitMinutes() async {
    final val = await getSetting('autoplay_session_limit_minutes');
    if (val == null) return 60;
    return int.tryParse(val) ?? 60;
  }

  @override
  Future<void> setAutoplaySessionLimitMinutes(int minutes) async {
    await setSetting('autoplay_session_limit_minutes', minutes.toString());
  }

  @override
  Future<List<CategoryItem>> getAllCategories() async => [];

  @override
  Future<List<VideoItem>> getAllVideos({String? profileId}) async => [];

  @override
  Future<List<VideoItem>> getDownloadedVideos({String? profileId}) async => [];

  @override
  Future<Set<String>> getFavoriteIds({String? profileId}) async => {};

  @override
  Future<List<ChildProfile>> getAllLocalProfiles() async => [];

  @override
  Future<Map<String, dynamic>> getWatchAnalytics({String? profileId}) async => {'today_seconds': 0};

  @override
  Future<Map<String, Map<String, dynamic>>> getVideoWatchSummaries({String? profileId}) async => {};
}

class FakeVpsApiService extends Fake implements VpsApiService {
  @override
  Future<Map<String, dynamic>?> fetchCatalog(String baseUrl, {String? profileId}) async => null;

  @override
  Future<bool> checkHealth(String baseUrl) async => true;
}

class FakeDownloadService extends Fake implements DownloadService {
  @override
  Future<int> getTotalCachedBytes() async => 0;
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('Prompt F5 — Autoplay & Session Limit Persistence & Logic', () {
    test('Default values: autoplay_enabled is true, session limit is 60 minutes', () async {
      final db = InMemoryDatabaseService();
      expect(await db.getAutoplayEnabled(), isTrue);
      expect(await db.getAutoplaySessionLimitMinutes(), equals(60));

      final provider = AppProvider(db: db, api: FakeVpsApiService(), downloader: FakeDownloadService());
      expect(provider.autoplayEnabled, isTrue);
      expect(provider.dailyLimitMinutes, equals(60));
    });

    test('Updating autoplay settings persists to DatabaseService and notifies listeners', () async {
      final db = InMemoryDatabaseService();
      final provider = AppProvider(db: db, api: FakeVpsApiService(), downloader: FakeDownloadService());

      int notifyCount = 0;
      provider.addListener(() => notifyCount++);

      // Turn autoplay off
      await provider.setAutoplayEnabled(false);
      expect(provider.autoplayEnabled, isFalse);
      expect(await db.getAutoplayEnabled(), isFalse);
      expect(notifyCount, greaterThan(0));

      // Change session limit to 30 min
      await provider.setDailyLimitMinutes(30);
      expect(provider.dailyLimitMinutes, equals(30));
      expect(await db.getAutoplaySessionLimitMinutes(), equals(30));

      // Setting unlimited (0 min)
      await provider.setDailyLimitMinutes(0);
      expect(provider.dailyLimitMinutes, equals(0));
      expect(await db.getAutoplaySessionLimitMinutes(), equals(0));
    });

    test('Daily limit counts played seconds, also with autoplay off, and can be extended', () async {
      final db = InMemoryDatabaseService();
      final provider = AppProvider(db: db, api: FakeVpsApiService(), downloader: FakeDownloadService());
      await provider.setAutoplayEnabled(false);
      await provider.setDailyLimitMinutes(15);

      for (var i = 0; i < 14 * 60; i++) {
        provider.recordPlaybackSecond();
      }
      expect(provider.watchBlock, isNull);
      expect(provider.isLastMinute, isTrue);
      for (var i = 0; i < 60; i++) {
        provider.recordPlaybackSecond();
      }
      expect(provider.watchBlock, WatchBlock.dailyLimit);

      await provider.allowMoreTime(const Duration(minutes: 15));
      expect(provider.watchBlock, isNull);
      expect(provider.screenTime.secondsLeft, 15 * 60);
    });

    test('Unlimited never blocks', () async {
      final provider =
          AppProvider(db: InMemoryDatabaseService(), api: FakeVpsApiService(), downloader: FakeDownloadService());
      await provider.setDailyLimitMinutes(0);
      for (var i = 0; i < 20000; i++) {
        provider.recordPlaybackSecond();
      }
      expect(provider.watchBlock, isNull);
    });

    test('Each child has their own counter', () async {
      final provider =
          AppProvider(db: InMemoryDatabaseService(), api: FakeVpsApiService(), downloader: FakeDownloadService());
      await provider.setDailyLimitMinutes(1);
      await provider.switchProfile(ChildProfile(id: 'kid-1', name: 'Ali', avatarIcon: 'fox'));
      for (var i = 0; i < 60; i++) {
        provider.recordPlaybackSecond();
      }
      expect(provider.watchBlock, WatchBlock.dailyLimit);

      await provider.switchProfile(ChildProfile(id: 'kid-2', name: 'Sara', avatarIcon: 'fox'));
      expect(provider.watchBlock, isNull);
      // Switching back does not give a fresh limit
      await provider.switchProfile(ChildProfile(id: 'kid-1', name: 'Ali', avatarIcon: 'fox'));
      expect(provider.watchBlock, WatchBlock.dailyLimit);
    });
  });

  group('Prompt F5 — Parent Dashboard UI & Settings Controls', () {
    testWidgets('ParentDashboardScreen displays Autoplay Next Video and Daily Watch Limit controls', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final db = InMemoryDatabaseService();
      final provider = AppProvider(db: db, api: FakeVpsApiService(), downloader: FakeDownloadService());

      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: const MaterialApp(
            home: ParentDashboardScreen(isUsingDefaultPinOverride: false),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Switch to Screen Time tab where Autoplay & Viewing Limits live
      await tester.tap(find.text('Screen Time'));
      await tester.pumpAndSettle();

      // Verify section heading and plain labels
      expect(find.text('Autoplay & Viewing Limits'), findsOneWidget);
      expect(find.text('Autoplay Next Video'), findsOneWidget);
      expect(find.text('Daily Watch Limit'), findsOneWidget);
      expect(find.text('Automatically play the next video when playback ends'), findsOneWidget);
      expect(find.text('Videos stop when the daily limit is used up'), findsOneWidget);

      // Toggle switch to off
      final switchFinder = find.widgetWithText(SwitchListTile, 'Autoplay Next Video');
      expect(switchFinder, findsOneWidget);
      await tester.tap(switchFinder);
      await tester.pumpAndSettle();

      expect(provider.autoplayEnabled, isFalse);
      expect(await db.getAutoplayEnabled(), isFalse);
    });
  });

  group('Prompt F5 — ParentGateDialog Challenge Mode', () {
    testWidgets('ParentGateDialog.showChallenge returns true when correct math answer entered', (tester) async {
      bool? challengeResult;

      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: AppProvider(db: InMemoryDatabaseService()),
          child: MaterialApp(
            home: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  challengeResult = await ParentGateDialog.showChallenge(context);
                },
                child: const Text('Open Gate'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Gate'));
      await tester.pumpAndSettle();

      expect(find.text('Grown-Ups Only'), findsOneWidget);
      expect(find.text('Please solve this problem or enter PIN to continue:'), findsOneWidget);

      // Parse the dynamic multiplication challenge (e.g. "4 × 5 = ?")
      final mathFinder = find.byWidgetPredicate(
        (w) => w is Text && (w.data?.contains('×') ?? false),
      );
      expect(mathFinder, findsOneWidget);
      final mathText = tester.widget<Text>(mathFinder).data!;
      final parts = mathText.split('×');
      final num1 = int.parse(parts[0].trim());
      final num2 = int.parse(parts[1].split('=').first.trim());
      final answer = (num1 * num2).toString();

      await tester.enterText(find.byType(TextField), answer);
      await tester.tap(find.text('Enter'));
      await tester.pumpAndSettle();

      expect(challengeResult, isTrue);
    });

    testWidgets('ParentGateDialog.showChallenge returns false on Cancel', (tester) async {
      bool? challengeResult;

      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: AppProvider(db: InMemoryDatabaseService()),
          child: MaterialApp(
            home: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  challengeResult = await ParentGateDialog.showChallenge(context);
                },
                child: const Text('Open Gate'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Gate'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(challengeResult, isFalse);
    });
  });
}
