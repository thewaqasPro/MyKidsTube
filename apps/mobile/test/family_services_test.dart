import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:safe_tube/models/category_item.dart';
import 'package:safe_tube/models/child_profile.dart';
import 'package:safe_tube/models/video_item.dart';
import 'package:safe_tube/providers/app_provider.dart';
import 'package:safe_tube/screens/parent_dashboard_screen.dart';
import 'package:safe_tube/screens/parent_gate_dialog.dart';
import 'package:safe_tube/services/change_queue.dart';
import 'package:safe_tube/services/crash_reporter.dart';
import 'package:safe_tube/services/database_service.dart';
import 'package:safe_tube/services/parent_pin_service.dart';
import 'package:safe_tube/services/screen_time_service.dart';
import 'package:safe_tube/services/vps_api_service.dart';
import 'package:safe_tube/widgets/family_controls.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'player_orientation_button_test.dart' show FakeDownloadService;

class _Settings extends Fake implements DatabaseService {
  final values = <String, String>{};
  @override
  Future<String?> getSetting(String key) async => values[key];
  @override
  Future<void> setSetting(String key, String value) async => values[key] = value;
}

class _ParentApi extends Fake implements VpsApiService {
  bool isOnline = true;
  Map<String, dynamic> overview = {};
  final sent = <(String, String, Map<String, dynamic>)>[];

  @override
  void setAuthToken(String? token) {}
  @override
  Future<int?> sendChange(String baseUrl, String method, String path, Map<String, dynamic> body) async {
    if (!isOnline) return null;
    sent.add((method, path, body));
    return 200;
  }

  @override
  Future<Map<String, dynamic>?> fetchParentOverview(String baseUrl) async => isOnline ? overview : null;
  @override
  Future<Map<String, dynamic>?> updateRemoteSettings(String baseUrl, Map<String, dynamic> settingsPatch) async =>
      isOnline ? {'success': true} : null;
  @override
  Future<Map<String, dynamic>?> fetchParentAnalytics(String baseUrl, {String? profileId, String? deviceId}) async =>
      {'today_seconds': 125};
  @override
  Future<Map<String, dynamic>> signInParent(String baseUrl, {required String email, required String password}) async =>
      {'success': true, 'token': 't', 'user': {'name': 'A', 'email': email}};
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  group('Parent PIN', () {
    test('locks after 5 wrong tries, longer each time, and a right PIN clears it', () async {
      var now = DateTime(2026, 1, 1, 12);
      final pin = ParentPinService(const FlutterSecureStorage(), clock: () => now);
      await pin.init();
      expect(await pin.set('1234'), isFalse);
      expect(await pin.set('4321'), isTrue);

      for (var i = 0; i < 4; i++) {
        expect(await pin.check('0000'), PinCheck.wrong);
      }
      expect(await pin.check('0000'), PinCheck.locked);
      expect(await pin.check('4321'), PinCheck.locked, reason: 'the right PIN does not skip the lock');
      expect(await pin.lockRemaining(), const Duration(minutes: 1));

      now = now.add(const Duration(minutes: 1, seconds: 1));
      expect(await pin.check('0000'), PinCheck.locked);
      expect(await pin.lockRemaining(), const Duration(minutes: 2));
      now = now.subtract(const Duration(days: 30));
      expect(await pin.lockRemaining(), const Duration(minutes: 15), reason: 'clock moved back');
      now = now.add(const Duration(days: 31));
      expect(await pin.check('4321'), PinCheck.ok);
      expect(await pin.check('0000'), PinCheck.wrong);
    });

    test('keeps the PIN of older versions', () async {
      final pin = ParentPinService(const FlutterSecureStorage());
      await pin.init(legacyPin: '9876');
      expect(await pin.isDefault(), isFalse);
      expect(await pin.check('9876'), PinCheck.ok);
    });

    testWidgets('the question disappears once a parent has set a PIN', (tester) async {
      final provider = AppProvider(db: _Settings());
      expect(await provider.changeParentPin(currentPin: '1234', newPin: '4321'), PinCheck.ok);
      await tester.pumpWidget(ChangeNotifierProvider.value(
        value: provider,
        child: const MaterialApp(home: Scaffold(body: ParentGateDialog(isVerificationOnly: true))),
      ));
      await tester.pumpAndSettle();
      expect(find.textContaining('×'), findsNothing);
      await tester.enterText(find.byType(TextField), '12');
      await tester.tap(find.text('Enter'));
      await tester.pumpAndSettle();
      expect(find.text('Wrong PIN. Try again!'), findsOneWidget);
    });
  });

  group('Screen time', () {
    test('survives a restart and starts fresh the next day', () async {
      final db = _Settings();
      var now = DateTime(2026, 1, 1, 12);
      final first = ScreenTimeService(db)..clock = (() => now);
      first.limitMinutes = 1;
      await first.load('kid');
      for (var i = 0; i < 60; i++) {
        first.tick();
      }
      await first.save();
      expect(first.block, WatchBlock.dailyLimit);

      final second = ScreenTimeService(db)..clock = (() => now);
      second.limitMinutes = 1;
      await second.load('kid');
      expect(second.block, WatchBlock.dailyLimit);
      now = DateTime(2026, 1, 2, 8);
      expect(second.block, isNull);
    });

    test('bedtime over midnight, with a time-limited exception', () async {
      var now = DateTime(2026, 1, 1, 21);
      final time = ScreenTimeService(_Settings())
        ..clock = (() => now)
        ..limitMinutes = 0
        ..bedtimeStart = '20:00'
        ..bedtimeEnd = '07:00';
      expect(time.block, WatchBlock.bedtime);
      await time.allow(const Duration(minutes: 30));
      expect(time.block, isNull);
      now = DateTime(2026, 1, 1, 21, 31);
      expect(time.block, WatchBlock.bedtime);
      now = DateTime(2026, 1, 2, 6, 59);
      expect(time.block, WatchBlock.bedtime);
      now = DateTime(2026, 1, 2, 7);
      expect(time.block, isNull);
    });
  });

  group('Change queue', () {
    test('keeps changes over a restart, merges them and sends them in order', () async {
      final db = _Settings();
      final offline = ChangeQueue(db, (_, __, ___) async => null, () {});
      await offline.add('PUT', '/s', {'a': 1}, mergeKey: 's');
      await offline.add('DELETE', '/v', {'ids': ['x']});
      await offline.add('PUT', '/s', {'a': 2, 'b': 3}, mergeKey: 's');
      await offline.flush();
      expect(offline.state, SyncState.waiting);
      offline.dispose();

      final sent = <Object>[];
      final online = ChangeQueue(db, (m, p, b) async {
        sent.add('$m $p $b');
        return 200;
      }, () {});
      await online.load();
      expect(online.pendingFields('s'), {'a': 2, 'b': 3});
      expect(online.pendingValues('DELETE', '/v', 'ids'), ['x']);
      await online.flush();
      expect(sent, ['PUT /s {a: 2, b: 3}', 'DELETE /v {ids: [x]}']);
      expect(online.state, SyncState.saved);
      online.dispose();
    });

    test('a rejected change is reported and can be tried again', () async {
      var status = 400;
      final queue = ChangeQueue(_Settings(), (_, __, ___) async => status, () {});
      await queue.add('PUT', '/s', {'a': 1});
      await queue.flush();
      expect(queue.state, SyncState.failed);
      status = 200;
      await queue.retryFailed();
      expect(queue.state, SyncState.saved);
      status = 401;
      await queue.add('PUT', '/s', {'a': 1});
      await queue.flush();
      expect(queue.state, SyncState.signInNeeded);
      queue.dispose();
    });
  });

  group('Parent phone', () {
    late Database db;
    late DatabaseService service;
    late _ParentApi api;
    late AppProvider provider;

    Map<String, dynamic> video(String id, String youtubeId) =>
        {'id': id, 'youtube_id': youtubeId, 'title': id, 'category_id': 'c', 'status': 'pending_download'};

    setUp(() async {
      sqfliteFfiInit();
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      service = await DatabaseService.createTestInstance(db);
      api = _ParentApi()
        ..overview = {
          'settings': {'daily_limit_minutes': 60, 'bedtime_start': null, 'bedtime_end': null},
          'profiles': [
            {'id': 'p1', 'name': 'Maya', 'avatar_icon': 'bear', 'daily_limit_minutes': 30},
          ],
          'devices': [
            {'id': 'd1', 'device_name': 'Tablet', 'profile_id': 'p1', 'last_seen_at': '2020-01-01 10:00:00'},
          ],
          'categories': [
            {'id': 'c', 'name': 'C'},
          ],
          'videos': [video('v1', 'aaaaaaaaaa1'), video('v2', 'aaaaaaaaaa2')],
        };
      provider = AppProvider(db: service, api: api, downloader: FakeDownloadService());
      await provider.signInParentAccount(email: 'a@example.com', password: 'password1');
    });
    tearDown(() async {
      provider.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await db.close();
    });

    Set<String> ids() => provider.allVideos.map((v) => v.id).toSet();

    test('shows the family library: removed videos go, own additions stay, copies are not doubled', () async {
      expect(ids(), {'v1', 'v2'});
      VideoItem own(String id, String yt) => VideoItem(
          id: id, title: id, categoryId: 'c', streamUrl: '', thumbnailUrl: '', status: 'embed', youtubeId: yt);
      await service.batchUpsertCatalog([CategoryItem(id: 'c', name: 'C')], [own('mine', 'bbbbbbbbbb1'), own('copy', 'aaaaaaaaaa1')]);
      api.overview = {...api.overview, 'videos': [video('v1', 'aaaaaaaaaa1')]};
      await provider.refreshParentOverview();
      expect(ids(), {'v1', 'mine'});
      expect(provider.todayWatchSeconds, 125);
    });

    test('changes made offline are kept, shown and sent later', () async {
      api.isOnline = false;
      await provider.setDailyLimitMinutes(15);
      await provider.setBedtime('20:00', '07:00');
      await provider.deleteVideosFromCatalog(['v2']);
      await provider.setChildRules('p1', {'daily_limit_minutes': 45});
      expect(provider.changeSyncState, SyncState.waiting);
      expect(await provider.setRemotePaused(true), isFalse);
      expect(provider.isRemotePaused, isFalse, reason: 'a pause that did not arrive must not look active');

      api.isOnline = true;
      await provider.refreshParentOverview();
      expect(provider.changeSyncState, SyncState.saved);
      expect(
        api.sent.map((c) => '${c.$1} ${c.$3}'),
        containsAll([
          'PUT {daily_limit_minutes: 15, bedtime_start: 20:00, bedtime_end: 07:00}',
          'DELETE {ids: [v2]}',
          'PATCH {id: p1, daily_limit_minutes: 45}',
        ]),
      );
    });

    test('an ended sign-in is reported and keeps the library', () async {
      api.overview = {'unauthorized': true};
      expect(await provider.refreshParentOverview(), isFalse);
      expect(provider.isParentSessionExpired, isTrue);
      expect(ids(), {'v1', 'v2'});
    });
  });

  test('Child rules survive the round trip and null follows the family', () {
    final child = ChildProfile.fromMap({'id': 'p', 'name': 'M', 'daily_limit_minutes': 30, 'bedtime_start': 'off'})!;
    expect((child.dailyLimitMinutes, child.bedtimeStart), (30, 'off'));
    expect(child.withRules({'daily_limit_minutes': null}).dailyLimitMinutes, isNull);
    expect(child.withRules({'remote_paused': true}).bedtimeStart, 'off');
  });

  test('Device status', () {
    final now = DateTime.utc(2026, 1, 1, 12);
    String at(String? seen, {bool isPaused = false}) => deviceStatus({'last_seen_at': seen}, isPaused: isPaused, now: now);
    expect(at('2026-01-01 11:54:00'), 'Active now');
    expect(at('2026-01-01T09:00:00.000Z'), 'Last seen 3 h ago');
    expect(at(null), 'Not seen yet');
    expect(at('2026-01-01 11:59:00', isPaused: true), 'Paused');
  });

  test('Crash reports carry no message text', () {
    final report = CrashReporter.buildReport(StateError('secret@example.com'), StackTrace.current);
    expect(report.toString(), isNot(contains('secret')));
    expect(report['type'], 'StateError');
  });

  testWidgets('A parent sees sync state, rules and account actions on a small phone', (tester) async {
    tester.view.physicalSize = const Size(360, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final api = _ParentApi()
      ..overview = {
        'settings': {'daily_limit_minutes': 75},
        'devices': [
          {'id': 'd1', 'device_name': 'Tablet', 'profile_id': 'p1', 'last_seen_at': '2020-01-01 10:00:00'},
        ],
      };
    final provider = AppProvider(db: _Settings(), api: api, downloader: FakeDownloadService());
    await provider.signInParentAccount(email: 'a@example.com', password: 'password1');
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: provider,
      child: const MaterialApp(home: ParentDashboardScreen(isUsingDefaultPinOverride: false)),
    ));
    await tester.pumpAndSettle();
    expect(find.text('All changes saved'), findsOneWidget);
    expect(find.textContaining('Last seen'), findsOneWidget);
    expect(find.text('Pause all devices'), findsOneWidget);
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Reset PIN on kid devices'), findsOneWidget);
    await tester.tap(find.text('Screen Time'));
    await tester.pumpAndSettle();
    expect(find.text('75 min'), findsOneWidget, reason: 'a limit set in the Studio that is not in the usual list');
    expect(find.text('Bedtime'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
