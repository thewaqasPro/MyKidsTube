import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:safe_tube/models/child_profile.dart';
import 'package:safe_tube/providers/app_provider.dart';
import 'package:safe_tube/screens/parent_dashboard_screen.dart';
import 'package:safe_tube/services/database_service.dart';
import 'package:safe_tube/services/vps_api_service.dart';

class _FakeDb extends Fake implements DatabaseService {
  final Map<String, String> _settings = {};
  final List<ChildProfile> _profiles = [
    ChildProfile(id: 'kid_1', name: 'Kid 1 (Ali)', avatarIcon: 'bear'),
    ChildProfile(id: 'kid_2', name: 'Kid 2 (Fatima)', avatarIcon: 'unicorn'),
  ];

  @override
  Future<String?> getSetting(String key) async => _settings[key];

  @override
  Future<void> setSetting(String key, String value) async => _settings[key] = value;

  @override
  Future<bool> getMultiProfilesEnabled() async {
    final val = _settings['multi_profiles_enabled'];
    if (val == null) return false;
    return val == 'true';
  }

  @override
  Future<void> setMultiProfilesEnabled(bool enabled) async {
    _settings['multi_profiles_enabled'] = enabled ? 'true' : 'false';
  }

  @override
  Future<bool> getAutoplayEnabled() async => true;

  @override
  Future<int> getAutoplaySessionLimitMinutes() async => 60;

  @override
  Future<bool> getSkipIntroLongVideosEnabled() async => true;

  @override
  Future<bool> getSkipIntroShortsEnabled() async => false;

  @override
  Future<int> getSkipIntroSeconds() async => 5;

  @override
  Future<List<ChildProfile>> getAllLocalProfiles() async => List.from(_profiles);
}

class _FakeApi extends Fake implements VpsApiService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Optional Multi-Kid Profiles toggle', () {
    test('multiProfilesEnabled is disabled (false) by default and persists toggle state', () async {
      final db = _FakeDb();
      final provider = AppProvider(db: db, api: _FakeApi());

      expect(provider.multiProfilesEnabled, isFalse);
      expect(await db.getMultiProfilesEnabled(), isFalse);

      await provider.setMultiProfilesEnabled(true);
      expect(provider.multiProfilesEnabled, isTrue);
      expect(await db.getMultiProfilesEnabled(), isTrue);

      await provider.setMultiProfilesEnabled(false);
      expect(provider.multiProfilesEnabled, isFalse);
      expect(await db.getMultiProfilesEnabled(), isFalse);
    });

    testWidgets('ParentDashboardScreen Settings tab toggles Multi-Kid Profiles from OFF to ON', (tester) async {
      final db = _FakeDb();
      final provider = AppProvider(db: db, api: _FakeApi());

      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: const MaterialApp(
            home: ParentDashboardScreen(isUsingDefaultPinOverride: false),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to Settings tab
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();

      final toggleFinder = find.widgetWithText(SwitchListTile, 'Separate kid profiles');
      expect(toggleFinder, findsOneWidget);

      // Default OFF: Manage Profiles button should be hidden
      expect(provider.multiProfilesEnabled, isFalse);
      expect(find.text('Manage profiles'), findsNothing);

      // Tap toggle to enable
      await tester.ensureVisible(toggleFinder);
      await tester.tap(toggleFinder);
      await tester.pumpAndSettle();

      expect(provider.multiProfilesEnabled, isTrue);
      expect(find.text('Manage profiles'), findsOneWidget);

      // Tap toggle again to disable
      await tester.ensureVisible(toggleFinder);
      await tester.tap(toggleFinder);
      await tester.pumpAndSettle();

      expect(provider.multiProfilesEnabled, isFalse);
      expect(find.text('Manage profiles'), findsNothing);
    });
  });
}
