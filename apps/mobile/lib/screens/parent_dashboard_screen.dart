import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import '../providers/app_provider.dart';
import '../utils/app_feedback.dart';
import '../utils/constants.dart';
import '../utils/format_utils.dart';
import 'parent_security_screen.dart';
import 'parent_server_screen.dart';
import 'parent_storage_screen.dart';
import 'parent_media_library_screen.dart';
import 'parent_analytics_screen.dart';
import 'parent_youtube_search_screen.dart';
import 'parent_account_auth_screen.dart';
import 'kid_home_screen.dart';
import '../widgets/add_video_sheet.dart';
import '../widgets/smart_cleanup_sheet.dart';
import '../widgets/app_update_dialog.dart';
import '../widgets/dashboard_ui.dart';
import '../widgets/family_controls.dart';
import '../widgets/kid_profile_switcher_sheet.dart';

class ParentDashboardScreen extends StatefulWidget {
  final bool? isUsingDefaultPinOverride;

  const ParentDashboardScreen({
    super.key,
    this.isUsingDefaultPinOverride,
  });

  @override
  State<ParentDashboardScreen> createState() => _ParentDashboardScreenState();
}

class _ParentDashboardScreenState extends State<ParentDashboardScreen> {
  int _currentTabIndex = 0;
  final List<int> _tabHistory = [];
  bool _isUsingDefaultPin = false;
  bool _isSyncingFreshVideos = false;
  String _appVersion = '';

  final List<String> _tabTitles = const [
    'Overview',
    'Add Videos',
    'Screen Time',
    'Settings',
  ];

  @override
  void initState() {
    super.initState();
    _loadAppVersion();
    if (widget.isUsingDefaultPinOverride != null) {
      _isUsingDefaultPin = widget.isUsingDefaultPinOverride!;
    } else {
      _checkDefaultPin();
    }
  }

  Future<void> _loadAppVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted && info.version.isNotEmpty) {
        setState(() => _appVersion = info.version);
      }
    } catch (_) {
      // Fallback to bundled release version in non-platform test environments.
    }
  }

  Future<void> _checkDefaultPin() async {
    if (widget.isUsingDefaultPinOverride != null) return;
    final provider = Provider.of<AppProvider>(context, listen: false);
    final isDefault = await provider.isUsingDefaultPin();
    if (mounted) setState(() => _isUsingDefaultPin = isDefault);
  }

  void _onSelectTab(int index) {
    if (_currentTabIndex == index) return;
    setState(() {
      _tabHistory.add(_currentTabIndex);
      _currentTabIndex = index;
    });
  }

  void _handleBack() {
    if (_isUsingDefaultPin) {
      Navigator.of(context).pop();
      return;
    }
    if (_tabHistory.isNotEmpty) {
      setState(() {
        _currentTabIndex = _tabHistory.removeLast();
      });
    } else if (_currentTabIndex != 0) {
      setState(() {
        _currentTabIndex = 0;
      });
    } else {
      Navigator.of(context).pop();
    }
  }

  String _formatWatchTime(int seconds) => FormatUtils.formatWatchTime(seconds);

  @override
  Widget build(BuildContext context) {
    return Consumer<AppProvider>(
      builder: (context, provider, child) {
        return PopScope(
          canPop: _isUsingDefaultPin || (_currentTabIndex == 0 && _tabHistory.isEmpty),
          onPopInvokedWithResult: (didPop, result) {
            if (didPop) return;
            _handleBack();
          },
          child: Scaffold(
            backgroundColor: KidColors.bgDark,
            appBar: AppBar(
              title: Text(
                _tabTitles[_currentTabIndex],
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 20),
              ),
              backgroundColor: KidColors.bgDark,
              elevation: 0,
              scrolledUnderElevation: 0,
              leading: IconButton(
                icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
                onPressed: _handleBack,
              ),
              actions: [
                if (provider.multiProfilesEnabled && provider.activeProfile != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 16),
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: KidColors.cardElevated,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: Colors.white12),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.face_rounded, size: 16, color: dashAccent),
                            const SizedBox(width: 6),
                            Text(
                              provider.activeProfile!.name,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            body: _isUsingDefaultPin
                ? _buildLockedScreen()
                : IndexedStack(
                    index: _currentTabIndex,
                    children: [
                      _buildOverviewTab(context, provider),
                      ParentYouTubeSearchScreen(
                        isEmbedded: true,
                        onBack: _handleBack,
                      ),
                      _buildScreenTimeTab(context, provider),
                      _buildSettingsTab(context, provider),
                    ],
                  ),
            bottomNavigationBar: _isUsingDefaultPin
                ? null
                : NavigationBarTheme(
                    data: NavigationBarThemeData(
                      indicatorColor: Colors.white12,
                      labelTextStyle: WidgetStateProperty.resolveWith((states) {
                        if (states.contains(WidgetState.selected)) {
                          return const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          );
                        }
                        return const TextStyle(
                          color: Colors.white54,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        );
                      }),
                      iconTheme: WidgetStateProperty.resolveWith((states) {
                        if (states.contains(WidgetState.selected)) {
                          return const IconThemeData(color: Colors.white, size: 22);
                        }
                        return const IconThemeData(color: Colors.white54, size: 22);
                      }),
                    ),
                    child: NavigationBar(
                      backgroundColor: const Color(0xFF1A1A1A),
                      selectedIndex: _currentTabIndex,
                      onDestinationSelected: _onSelectTab,
                      destinations: const [
                        NavigationDestination(
                          icon: Icon(Icons.dashboard_outlined),
                          selectedIcon: Icon(Icons.dashboard_rounded),
                          label: 'Overview',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.search_rounded),
                          selectedIcon: Icon(Icons.search_rounded),
                          label: 'Add Videos',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.timer_outlined),
                          selectedIcon: Icon(Icons.timer_rounded),
                          label: 'Screen Time',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.settings_outlined),
                          selectedIcon: Icon(Icons.settings_rounded),
                          label: 'Settings',
                        ),
                      ],
                    ),
                  ),
          ),
        );
      },
    );
  }

  void _open(Widget screen) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));

  Widget _buildTab(List<Widget> children) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );

  // -------------------------------------------------------------
  // TAB 0: Overview
  // -------------------------------------------------------------
  Widget _buildOverviewTab(BuildContext context, AppProvider provider) {
    return _buildTab([
      if (provider.hasPendingMassPrune) ...[
        _buildMassPruneCard(context, provider),
        const SizedBox(height: 16),
      ],
      _buildTodayCard(context, provider),
      const SizedBox(height: 12),
      if (provider.isParentRemoteMode) _buildDevicesSection(context, provider),
      _buildVideosSection(context, provider),
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.white,
          side: const BorderSide(color: KidColors.borderDark),
          padding: const EdgeInsets.symmetric(vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
        onPressed: () {
          if (Navigator.of(context).canPop()) {
            Navigator.of(context).pop();
          } else {
            _open(const KidHomeScreen());
          }
        },
        icon: const Icon(Icons.child_care_rounded, size: 20),
        label: Text(provider.isParentRemoteMode ? 'See what kids see' : 'Return to Kids'),
      ),
      const SizedBox(height: 16),
    ]);
  }

  Widget _buildTodayCard(BuildContext context, AppProvider provider) {
    final seconds = provider.todayWatchSeconds;
    final limit = provider.dailyLimitMinutes;
    // The limit is per child, so a family total cannot be compared with it
    final hasProgress = limit > 0 && !provider.isParentRemoteMode;
    final used = hasProgress ? (seconds / (limit * 60)).clamp(0.0, 1.0) : 0.0;
    final rules = [
      limit > 0 ? 'Daily limit ${limitLabel(limit)}' : 'No daily limit',
      if (provider.bedtimeStart != null)
        'Bedtime ${bedtimeLabel(context, provider.bedtimeStart, provider.bedtimeEnd)}',
    ].join('  ·  ');

    return DashCard(
      onTap: () => _open(const ParentAnalyticsScreen()),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    provider.isParentRemoteMode ? 'Watched today, all devices' : 'Watched today',
                    style: dashHintStyle.copyWith(fontSize: 13),
                  ),
                ),
                const Text('Details', style: TextStyle(color: dashAccent, fontSize: 13, fontWeight: FontWeight.w600)),
                const Icon(Icons.chevron_right_rounded, color: dashAccent, size: 18),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              _formatWatchTime(seconds),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 32,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.5,
              ),
            ),
            if (hasProgress) ...[
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: used,
                  minHeight: 6,
                  color: used >= 1 ? KidColors.sun : dashAccent,
                  backgroundColor: KidColors.borderDark,
                ),
              ),
            ],
            const SizedBox(height: 10),
            Text(rules, style: dashHintStyle),
          ],
        ),
      ),
    );
  }

  Widget _buildDevicesSection(BuildContext context, AppProvider provider) {
    final hasDevices = provider.remoteDevices.isNotEmpty;
    return DashSection(
      title: 'Kid devices',
      action: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: () => provider.refreshParentOverview(),
            icon: const Icon(Icons.refresh_rounded, color: KidColors.textMuted, size: 20),
          ),
          if (hasDevices)
            TextButton(
              style: TextButton.styleFrom(foregroundColor: dashAccent),
              onPressed: () => _showPairKidDeviceDialog(context, provider),
              child: const Text('Add device'),
            ),
        ],
      ),
      children: [
        if (hasDevices)
          for (final device in provider.remoteDevices) _buildDeviceRow(context, provider, device)
        else
          DashRow(
            icon: Icons.add_link_rounded,
            title: 'Add your kid\'s phone or tablet',
            subtitle: 'Enter the code shown on it',
            onTap: () => _showPairKidDeviceDialog(context, provider),
          ),
        if (hasDevices)
          DashSwitch(
            icon: Icons.pause_circle_outline_rounded,
            title: 'Pause all devices',
            subtitle: provider.isRemotePaused ? 'Videos are stopped now' : 'Stops videos everywhere',
            color: KidColors.sun,
            value: provider.isRemotePaused,
            onChanged: (val) async {
              final ok = await provider.setRemotePaused(val);
              if (!ok && context.mounted) {
                AppFeedback.showError(
                  context,
                  val
                      ? 'NOT paused: the kid devices could not be reached. Check your connection.'
                      : 'Still paused: could not reach the server. Check your connection.',
                );
              }
            },
          ),
        _buildSyncStatus(provider),
      ],
    );
  }

  Widget _buildSyncStatus(AppProvider provider) => SyncStatusRow(
        provider: provider,
        onSignIn: () => _open(const ParentAccountAuthScreen(openDashboardOnSuccess: false)),
      );

  Widget _buildDeviceRow(BuildContext context, AppProvider provider, Map<String, dynamic> device) {
    final name = device['device_name']?.toString() ?? 'Kids Device';
    final isPaused = provider.isRemotePaused ||
        provider.availableProfiles.any((p) => p.id == device['profile_id'] && p.isPaused);
    final status = deviceStatus(device, isPaused: isPaused);
    final childName = provider.multiProfilesEnabled ? device['profile_name']?.toString() : null;
    final dotColor = switch (status) {
      'Active now' => KidColors.mint,
      'Paused' => KidColors.sun,
      _ => KidColors.textTertiary,
    };
    return ListTile(
      contentPadding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
      horizontalTitleGap: 14,
      minLeadingWidth: 22,
      leading: const Icon(Icons.smartphone_rounded, color: Colors.white70, size: 22),
      title: Text(name, style: dashTitleStyle),
      subtitle: Row(
        children: [
          Container(
            width: 7,
            height: 7,
            margin: const EdgeInsets.only(right: 7),
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
          Expanded(
            child: Text(
              [status, if (childName != null) childName].join('  ·  '),
              overflow: TextOverflow.ellipsis,
              style: dashHintStyle,
            ),
          ),
        ],
      ),
      trailing: PopupMenuButton<void>(
        tooltip: 'Options for $name',
        color: KidColors.cardElevated,
        icon: const Icon(Icons.more_vert_rounded, color: KidColors.textMuted, size: 20),
        itemBuilder: (_) => [
          PopupMenuItem(
            onTap: () async {
              final confirmed = await confirmAction(
                context,
                title: 'Unpair $name?',
                message: 'Videos on it stay locked until a grown-up pairs it again or unlocks it with the PIN.',
                action: 'Unpair',
              );
              if (confirmed) await provider.unpairKidDeviceFromParent(device['id']?.toString() ?? '');
            },
            child: const Text('Unpair device', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  Widget _buildVideosSection(BuildContext context, AppProvider provider) {
    final count = provider.allVideos.length;
    final channels = provider.followedChannels.length;
    return DashSection(
      title: 'Videos',
      children: [
        DashRow(
          icon: Icons.video_library_outlined,
          title: 'Library',
          subtitle: provider.isCatalogNearLimit ? 'Almost full. Clean up to make room.' : null,
          value: '$count of ${provider.catalogLimit}',
          onTap: () => _open(const ParentMediaLibraryScreen()),
        ),
        DashRow(
          icon: Icons.add_link_rounded,
          title: 'Add by link',
          subtitle: 'Paste a YouTube video, short or playlist',
          onTap: () => AddVideoSheet.show(context),
        ),
        DashRow(
          icon: Icons.autorenew_rounded,
          title: 'Get new videos',
          subtitle: switch (channels) {
            0 => 'From channels you follow',
            1 => 'From 1 followed channel',
            _ => 'From $channels followed channels',
          },
          trailing: _isSyncingFreshVideos
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: dashAccent))
              : null,
          onTap: _isSyncingFreshVideos ? null : () => _getNewVideos(context, provider),
        ),
        DashRow(
          icon: Icons.cleaning_services_outlined,
          title: 'Clean up',
          subtitle: 'Remove videos your kids don\'t watch',
          onTap: () => showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            backgroundColor: Colors.transparent,
            builder: (_) => const SmartCleanupSheet(),
          ),
        ),
        DashRow(
          icon: Icons.auto_awesome_outlined,
          title: 'Starter pack',
          subtitle: '60 kid-safe videos to begin with',
          onTap: () => _showStarterPackDialog(context, provider),
        ),
      ],
    );
  }

  Future<void> _getNewVideos(BuildContext context, AppProvider provider) async {
    setState(() => _isSyncingFreshVideos = true);
    try {
      final summary = await provider.syncAndRotateCatalog();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(summary.addedCount > 0 ? 'Added ${summary.addedCount} new videos.' : 'No new videos right now.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSyncingFreshVideos = false);
    }
  }

  // -------------------------------------------------------------
  // TAB 2: Screen Time
  // -------------------------------------------------------------
  Widget _buildScreenTimeTab(BuildContext context, AppProvider provider) {
    return _buildTab([
      DashSection(
        title: provider.isParentRemoteMode ? 'Rules for all kids' : 'Rules',
        children: [
          DashRow(
            icon: Icons.timer_outlined,
            title: 'Daily limit',
            subtitle: 'Videos stop when the time is used up',
            trailing: DailyLimitDropdown(
              value: provider.dailyLimitMinutes,
              onChanged: (minutes) {
                if (minutes != null) provider.setDailyLimitMinutes(minutes);
              },
            ),
          ),
          BedtimeTile(provider: provider),
          if (provider.isParentRemoteMode) _buildSyncStatus(provider),
        ],
      ),
      if (provider.isParentRemoteMode && provider.multiProfilesEnabled)
        DashSection(
          title: 'Rules for each child',
          action: TextButton(
            style: TextButton.styleFrom(foregroundColor: dashAccent),
            onPressed: () => _showAddChildProfileDialog(context, provider),
            child: const Text('Add child'),
          ),
          children: [
            for (final child in provider.availableProfiles) ChildRuleTile(provider: provider, child: child),
          ],
        ),
      DashSection(
        title: 'Activity',
        children: [
          DashRow(
            icon: Icons.bar_chart_rounded,
            title: 'Watch history',
            subtitle: 'Daily chart, favourite videos and sessions',
            onTap: () => _open(const ParentAnalyticsScreen()),
          ),
        ],
      ),
    ]);
  }

  // -------------------------------------------------------------
  // TAB 3: Settings
  // -------------------------------------------------------------
  Widget _buildSettingsTab(BuildContext context, AppProvider provider) {
    final cachedMb = (provider.cachedBytes / (1024 * 1024)).toStringAsFixed(1);
    final activeName = provider.activeProfile?.name ?? 'Default';
    final hasUpdate = provider.availableUpdate?.hasUpdate ?? false;

    return _buildTab([
      DashSection(
        title: 'Parent account',
        children: provider.isParentRemoteMode
            ? [
                DashRow(
                  icon: Icons.account_circle_outlined,
                  title: provider.remoteFamilyName ?? 'My family',
                  subtitle: provider.parentEmail ?? 'Signed in',
                ),
                AccountActions(provider: provider),
              ]
            : [
                DashRow(
                  icon: Icons.account_circle_outlined,
                  title: 'Sign in as a parent',
                  subtitle: 'Manage your kids\' devices from your own phone',
                  onTap: () => _open(const ParentAccountAuthScreen(openDashboardOnSuccess: false)),
                ),
              ],
      ),
      DashSection(
        title: 'Playback',
        children: [
          DashSwitch(
            title: 'Autoplay',
            subtitle: 'Play the next video automatically',
            value: provider.autoplayEnabled,
            onChanged: provider.setAutoplayEnabled,
          ),
          DashSwitch(
            title: 'Up next list',
            subtitle: 'Let kids pick another video while watching',
            value: provider.playerSidebarEnabled,
            onChanged: provider.setPlayerSidebarEnabled,
          ),
          DashSwitch(
            title: 'Skip intros on videos',
            value: provider.skipIntroLongVideos,
            onChanged: provider.setSkipIntroLongVideos,
          ),
          DashSwitch(
            title: 'Skip intros on shorts',
            value: provider.skipIntroShorts,
            onChanged: provider.setSkipIntroShorts,
          ),
          if (provider.skipIntroLongVideos || provider.skipIntroShorts)
            DashRow(
              title: 'Intro length',
              trailing: DropdownButton<int>(
                value: provider.skipIntroSeconds,
                dropdownColor: KidColors.cardElevated,
                borderRadius: BorderRadius.circular(10),
                underline: const SizedBox.shrink(),
                style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                items: [
                  for (final s in {3, 5, 6, 8, 10, provider.skipIntroSeconds}.toList()..sort())
                    DropdownMenuItem(value: s, child: Text('$s seconds')),
                ],
                onChanged: (s) {
                  if (s != null) provider.setSkipIntroSeconds(s);
                },
              ),
            ),
        ],
      ),
      DashSection(
        title: 'Kids and safety',
        children: [
          DashRow(
            icon: Icons.lock_outline_rounded,
            title: 'Parent PIN',
            subtitle: 'Opens the parent area on this device',
            onTap: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const ParentSecurityScreen()))
                .then((_) => _checkDefaultPin()),
          ),
          DashSwitch(
            icon: Icons.groups_outlined,
            title: 'Separate kid profiles',
            subtitle: 'For families with more than one child',
            value: provider.multiProfilesEnabled,
            onChanged: provider.setMultiProfilesEnabled,
          ),
          if (provider.multiProfilesEnabled)
            DashRow(
              icon: Icons.switch_account_outlined,
              title: 'Manage profiles',
              value: activeName,
              onTap: () => KidProfileSwitcherSheet.show(context),
            ),
        ],
      ),
      DashSection(
        title: 'This device',
        children: [
          DashRow(
            icon: Icons.download_outlined,
            title: 'Downloads and storage',
            value: '$cachedMb MB',
            onTap: () => _open(const ParentStorageScreen()),
          ),
          DashRow(
            icon: Icons.link_rounded,
            title: 'Pairing and server',
            subtitle: 'Connect this device to a parent account',
            onTap: () => _open(const ParentServerScreen()),
          ),
          DashRow(
            icon: Icons.system_update_rounded,
            title: 'App update',
            value: provider.isCheckingForUpdate
                ? 'Checking…'
                : hasUpdate
                    ? 'v${provider.availableUpdate!.latestVersion} ready'
                    : 'Check now',
            onTap: () => _checkForUpdate(context, provider),
          ),
          DashSwitch(
            icon: Icons.bug_report_outlined,
            title: 'Send crash reports',
            subtitle: 'Only the error type, place in the code, app version and platform. No names, videos or history.',
            value: provider.crashReportsEnabled,
            onChanged: provider.setCrashReportsEnabled,
          ),
        ],
      ),
      Text(
        _appVersion.isEmpty ? 'MyKidsTube' : 'MyKidsTube v$_appVersion',
        textAlign: TextAlign.center,
        style: const TextStyle(color: KidColors.textTertiary, fontSize: 12.5),
      ),
      const SizedBox(height: 16),
    ]);
  }

  Future<void> _checkForUpdate(BuildContext context, AppProvider provider) async {
    final info = await provider.checkForUpdate(manual: true);
    if (!context.mounted || info == null) return;
    if (info.hasError && !info.hasUpdate) {
      AppFeedback.showError(context, info.errorMessage ?? 'Failed to check for updates');
    } else {
      AppUpdateDialog.show(context, info: info);
    }
  }

  Widget _buildMassPruneCard(BuildContext context, AppProvider provider) {
    return DashCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: KidColors.sun, size: 20),
                SizedBox(width: 10),
                Expanded(child: Text('Many videos were removed online', style: dashTitleStyle)),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '${provider.pendingPruneCount} videos are gone from the online library. Remove them from this device too?',
              style: dashHintStyle,
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: Colors.white),
                  onPressed: provider.dismissPendingPrune,
                  child: const Text('Keep them'),
                ),
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
                  onPressed: () async {
                    await provider.confirmPendingPrune();
                    if (context.mounted) AppFeedback.showSuccess(context, 'Videos removed.');
                  },
                  child: const Text('Remove'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showPairKidDeviceDialog(BuildContext context, AppProvider provider) async {
    final codeController = TextEditingController();
    final nameController = TextEditingController();
    String? selectedProfileId = provider.availableProfiles.isNotEmpty ? provider.availableProfiles.first.id : null;
    String? errText;
    bool submitting = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: KidColors.cardDark,
          title: const Text('Pair Kid\'s Phone / Tablet', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Enter the 6-character code shown on your kid\'s phone (e.g. ABC-234).',
                  style: TextStyle(color: Colors.white60, fontSize: 12.5),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: codeController,
                  textCapitalization: TextCapitalization.characters,
                  style: const TextStyle(color: Colors.white, fontSize: 16, letterSpacing: 2),
                  decoration: const InputDecoration(
                    labelText: 'Pairing Code',
                    hintText: 'ABC-234',
                    labelStyle: TextStyle(color: Colors.white54),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: nameController,
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                  decoration: const InputDecoration(
                    labelText: 'Device Name (Optional)',
                    hintText: 'Maya\'s Tablet',
                    labelStyle: TextStyle(color: Colors.white54),
                  ),
                ),
                if (provider.multiProfilesEnabled && provider.availableProfiles.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: selectedProfileId,
                    dropdownColor: KidColors.cardElevated,
                    style: const TextStyle(color: Colors.white, fontSize: 13.5),
                    decoration: const InputDecoration(
                      labelText: 'Assign Child Profile',
                      labelStyle: TextStyle(color: Colors.white54),
                    ),
                    items: provider.availableProfiles
                        .map((p) => DropdownMenuItem(value: p.id, child: Text(p.name)))
                        .toList(),
                    onChanged: (v) => setDialogState(() => selectedProfileId = v),
                  ),
                ],
                if (errText != null) ...[
                  const SizedBox(height: 8),
                  Text(errText!, style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: submitting ? null : () => Navigator.of(ctx).pop(),
              child: const Text('Cancel', style: TextStyle(color: Colors.white54)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: dashAccent, foregroundColor: Colors.black),
              onPressed: submitting
                  ? null
                  : () async {
                      if (codeController.text.trim().isEmpty) {
                        setDialogState(() => errText = 'Enter a pairing code');
                        return;
                      }
                      setDialogState(() {
                        submitting = true;
                        errText = null;
                      });
                      final res = await provider.pairKidDeviceFromParent(
                        pairingCode: codeController.text.trim(),
                        profileId: selectedProfileId,
                        deviceName: nameController.text.trim(),
                      );
                      if (ctx.mounted) {
                        if (res['success'] == true) {
                          Navigator.of(ctx).pop();
                        } else {
                          setDialogState(() {
                            submitting = false;
                            errText = res['error']?.toString() ?? 'Could not pair device';
                          });
                        }
                      }
                    },
              child: submitting
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Pair Device', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showAddChildProfileDialog(BuildContext context, AppProvider provider) async {
    final nameController = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: KidColors.cardDark,
        title: const Text('Add Child Profile', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700)),
        content: TextField(
          controller: nameController,
          autofocus: true,
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(
            labelText: 'Child Name',
            hintText: 'e.g. Maya',
            labelStyle: TextStyle(color: Colors.white54),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: dashAccent, foregroundColor: Colors.black),
            onPressed: () async {
              if (nameController.text.trim().isEmpty) return;
              await provider.createRemoteChildProfile(name: nameController.text.trim());
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: const Text('Create', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  Widget _buildLockedScreen() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: Colors.redAccent.withValues(alpha: 0.15),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.redAccent.withValues(alpha: 0.4), width: 1.5),
              ),
              child: const Icon(Icons.lock_rounded, color: Colors.redAccent, size: 56),
            ),
            const SizedBox(height: 24),
            const Text(
              'Parent Dashboard Locked',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            const Text(
              'For child safety, the default PIN (1234) must be changed before accessing parental controls and dashboard settings.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white70, fontSize: 14, height: 1.4),
            ),
            const SizedBox(height: 28),
            ElevatedButton.icon(
              onPressed: () {
                Navigator.of(context)
                    .push(MaterialPageRoute(
                      builder: (_) => const ParentSecurityScreen(isForceChange: true),
                    ))
                    .then((_) => _checkDefaultPin());
              },
              icon: const Icon(Icons.key_rounded, size: 20),
              label: const Text('Set New PIN to Unlock', style: TextStyle(fontWeight: FontWeight.w700)),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.redAccent,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showStarterPackDialog(BuildContext context, AppProvider provider) {
    bool restoreDeleted = false;
    showDialog(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              backgroundColor: KidColors.cardDark,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: Colors.white12),
              ),
              title: const Row(
                children: [
                  Icon(Icons.auto_awesome_rounded, color: dashAccent, size: 24),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Starter pack',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18, color: Colors.white),
                    ),
                  ),
                ],
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Adds 60 kid-safe videos to your library:',
                      style: TextStyle(color: Colors.white70, fontSize: 13.5, height: 1.4),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: KidColors.bgDark,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.white10),
                      ),
                      child: const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.check_circle_rounded, size: 16, color: KidColors.mint),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text('30 videos: cartoons, songs, learning', style: TextStyle(color: Colors.white, fontSize: 12.5)),
                              ),
                            ],
                          ),
                          SizedBox(height: 8),
                          Row(
                            children: [
                              Icon(Icons.check_circle_rounded, size: 16, color: KidColors.mint),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text('30 shorts', style: TextStyle(color: Colors.white, fontSize: 12.5)),
                              ),
                            ],
                          ),
                          SizedBox(height: 8),
                          Row(
                            children: [
                              Icon(Icons.check_circle_rounded, size: 16, color: KidColors.mint),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text('Keeps the videos you added', style: TextStyle(color: Colors.white, fontSize: 12.5)),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      activeColor: Colors.redAccent,
                      title: const Text(
                        'Bring back deleted starter videos',
                        style: TextStyle(color: Colors.white, fontSize: 13),
                      ),
                      subtitle: const Text(
                        'Also adds the ones you removed before',
                        style: TextStyle(color: Colors.white54, fontSize: 11.5),
                      ),
                      value: restoreDeleted,
                      onChanged: (val) {
                        setDialogState(() {
                          restoreDeleted = val ?? false;
                        });
                      },
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogCtx).pop(),
                  child: const Text('Cancel', style: TextStyle(color: Colors.white70)),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.redAccent,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: () async {
                    Navigator.of(dialogCtx).pop();
                    final count = await provider.loadStarterCatalog(resetTombstones: restoreDeleted);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Added $count videos.'),
                          backgroundColor: Colors.green,
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    }
                  },
                  child: const Text('Add videos', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
