import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:safe_tube/models/app_update_info.dart';
import 'package:safe_tube/providers/app_provider.dart';
import 'package:safe_tube/screens/parent_dashboard_screen.dart';
import 'package:safe_tube/services/app_update_service.dart';
import 'package:safe_tube/widgets/app_update_dialog.dart';

class _StubAppUpdateService extends AppUpdateService {
  final AppUpdateInfo result;
  int calls = 0;

  _StubAppUpdateService(this.result);

  @override
  Future<AppUpdateInfo> checkForUpdate({String? currentVersionOverride}) async {
    calls++;
    return result;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AppUpdateDialog UI Tests', () {
    testWidgets('Renders update available details and action buttons', (tester) async {
      final info = AppUpdateInfo(
        hasUpdate: true,
        currentVersion: '1.3.0',
        latestVersion: '1.4.0',
        latestVersionCode: 4,
        releaseTitle: 'MyKidsTube v1.4.0 — Intro Skip & Updates',
        releaseNotes: '- Added skip intro controls\n- Added GitHub update system',
        apkDownloadUrl: 'https://github.com/.../app.apk',
        downloadPageUrl: 'https://github.com/.../release',
      );

      bool urlLaunched = false;
      String? launchedUrl;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  AppUpdateDialog.show(
                    context,
                    info: info,
                    onLaunchUrlOverride: (url) async {
                      urlLaunched = true;
                      launchedUrl = url;
                      return true;
                    },
                  );
                },
                child: const Text('Open Dialog'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Dialog'));
      await tester.pumpAndSettle();

      expect(find.text('Update Available'), findsOneWidget);
      expect(find.textContaining('v1.4.0'), findsWidgets);
      expect(find.text('MyKidsTube v1.4.0 — Intro Skip & Updates'), findsOneWidget);
      expect(find.textContaining('Added skip intro controls'), findsOneWidget);
      expect(find.text('Download & Install Update'), findsOneWidget);
      expect(find.text('View on GitHub'), findsOneWidget);

      // Tap Download
      await tester.tap(find.text('Download & Install Update'));
      await tester.pumpAndSettle();

      expect(urlLaunched, isTrue);
      expect(launchedUrl, equals('https://github.com/.../app.apk'));
    });

    testWidgets('Renders up-to-date dialog when hasUpdate is false', (tester) async {
      final info = AppUpdateInfo.upToDate(currentVersion: '1.4.0');

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  AppUpdateDialog.show(context, info: info);
                },
                child: const Text('Open UpToDate Dialog'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open UpToDate Dialog'));
      await tester.pumpAndSettle();

      expect(find.text("You're Up to Date!"), findsOneWidget);
      expect(find.textContaining('1.4.0'), findsOneWidget);
      expect(find.text('OK'), findsOneWidget);
    });

    testWidgets('ParentDashboardScreen Settings tab Check for App Updates opens update dialog', (tester) async {
      final provider = AppProvider();
      final stubService = _StubAppUpdateService(
        const AppUpdateInfo(
          hasUpdate: true,
          currentVersion: '1.4.0',
          latestVersion: '1.5.0',
          releaseTitle: 'MyKidsTube v1.5.0',
          releaseNotes: '- Better playlist controls',
          apkDownloadUrl: 'https://github.com/thewaqasPro/MyKidsTube/releases/download/v1.5.0/app-arm64-v8a-release.apk',
          downloadPageUrl: 'https://github.com/thewaqasPro/MyKidsTube/releases/latest',
        ),
      );
      provider.setUpdateServiceForTesting(stubService);
      PackageInfo.setMockInitialValues(
        appName: 'KidsTube',
        packageName: 'test',
        version: '1.4.0',
        buildNumber: '4',
        buildSignature: '',
      );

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

      expect(find.text('Parent Settings'), findsOneWidget);
      expect(find.text('MyKidsTube v1.4.0'), findsOneWidget);

      final advancedTile = find.text('Advanced & Self-Hosting');
      await tester.ensureVisible(advancedTile);
      await tester.tap(advancedTile);
      await tester.pumpAndSettle();

      final updateCard = find.text('Check for App Updates');
      await tester.ensureVisible(updateCard);
      await tester.tap(updateCard);
      await tester.pumpAndSettle();

      expect(stubService.calls, equals(1));
      expect(find.text('Update Available'), findsOneWidget);
      expect(find.text('v1.4.0  →  v1.5.0'), findsOneWidget);
      expect(find.text('Download & Install Update'), findsOneWidget);
    });

    testWidgets('ParentDashboardScreen Settings tab shows error snackbar when update check fails', (tester) async {
      final provider = AppProvider();
      final stubService = _StubAppUpdateService(
        AppUpdateInfo.error(
          currentVersion: '1.4.0',
          message: 'Offline test error',
        ),
      );
      provider.setUpdateServiceForTesting(stubService);
      PackageInfo.setMockInitialValues(
        appName: 'KidsTube',
        packageName: 'test',
        version: '1.4.0',
        buildNumber: '4',
        buildSignature: '',
      );

      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: const MaterialApp(
            home: ParentDashboardScreen(isUsingDefaultPinOverride: false),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();

      final advancedTile = find.text('Advanced & Self-Hosting');
      await tester.ensureVisible(advancedTile);
      await tester.tap(advancedTile);
      await tester.pumpAndSettle();

      final updateCard = find.text('Check for App Updates');
      await tester.ensureVisible(updateCard);
      await tester.tap(updateCard);
      await tester.pumpAndSettle();

      expect(find.text('Offline test error'), findsOneWidget);
      expect(find.text('Update Available'), findsNothing);
    });
  });
}
