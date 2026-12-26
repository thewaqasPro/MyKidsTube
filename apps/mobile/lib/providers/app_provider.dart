import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../models/video_item.dart';
import '../models/category_item.dart';
import '../models/child_profile.dart';
import '../services/database_service.dart';
import '../services/vps_api_service.dart';
import '../services/download_service.dart';
import '../services/recommendation_service.dart';
import '../models/followed_channel.dart';
import '../services/engagement_score_service.dart';
import '../services/catalog_rotator_service.dart';
import '../models/app_update_info.dart';
import '../services/app_update_service.dart';

class RotationSummary {
  final int addedCount;
  final int prunedCount;
  const RotationSummary({this.addedCount = 0, this.prunedCount = 0});
}

enum AppOrientationMode {
  auto,
  portrait,
  landscape,
}

enum AccountMode {
  standalone,
  kidPaired,
  parentRemote,
}

class AppProvider extends ChangeNotifier {
  final DatabaseService _db;
  final VpsApiService _api;
  final DownloadService _downloader;
  final int _catalogLimit = 200;
  bool _autoRotateCatalog = true;
  List<FollowedChannel> _followedChannels = [];
  bool _isRotatingCatalog = false;
  final FlutterSecureStorage _secureStorage;

  AppProvider({
    DatabaseService? db,
    VpsApiService? api,
    DownloadService? downloader,
    FlutterSecureStorage? secureStorage,
  })  : _db = db ?? DatabaseService.instance,
        _api = api ?? VpsApiService(),
        _downloader = downloader ?? DownloadService.instance,
        _secureStorage = secureStorage ?? const FlutterSecureStorage();

  String _vpsUrl = 'https://mykidstube.kidstube.workers.dev';
  String _deviceName = 'Kids Tablet';

  // Multi-User state
  ChildProfile? _activeProfile;
  List<ChildProfile> _availableProfiles = [];
  String? _pairingCode;
  bool _isDevicePaired = false;

  List<CategoryItem> _categories = [];
  List<VideoItem> _allVideos = [];
  List<VideoItem> _downloadedVideos = [];
  Set<String> _favoriteVideoIds = {};
  final Map<String, double> _downloadProgress = {};

  bool _isLoading = false;
  bool _isSyncing = false;
  bool _isServerOnline = false;
  bool _isOfflineOnly = false;
  int _cachedBytes = 0;
  int _todayWatchSeconds = 0;
  AppOrientationMode _orientationMode = AppOrientationMode.auto;

  // Autoplay & Session Limit State
  bool _autoplayEnabled = true;
  int _autoplaySessionLimitMinutes = 60;
  DateTime _sessionStartTime = DateTime.now();
  bool _limitFiredThisSession = false;

  // Intro & Branding Skip State
  bool _skipIntroLongVideos = true;
  bool _skipIntroShorts = false;
  int _skipIntroSeconds = 5;

  // Optional Multi-Kid Profiles State (Disabled by default)
  bool _multiProfilesEnabled = false;

  // Optional Player "Up Next" Sidebar State (Hidden by default)
  bool _playerSidebarEnabled = false;

  // Recommendation Engine State
  Map<String, VideoWatchMetric> _watchMetrics = {};
  int _sessionSeed = DateTime.now().millisecondsSinceEpoch;

  // R5 Safeguard & Safety Cap State
  bool _hasRefreshFailedNotice = false;
  String? _refreshNoticeMessage;
  int _pendingPruneCount = 0;
  List<String> _pendingPruneVideoIds = [];
  Timer? _retryTimer;

  static const double maxPrunePercentage = 0.50; // Safety cap: max 50% in one sync without confirmation

  // Getters
  String get vpsUrl => _vpsUrl;
  String get deviceName => _deviceName;
  ChildProfile? get activeProfile => _activeProfile;
  List<ChildProfile> get availableProfiles => _availableProfiles;
  String? get pairingCode => _pairingCode;
  bool get isDevicePaired => _isDevicePaired;
  AppOrientationMode get orientationMode => _orientationMode;

  bool get autoplayEnabled => _autoplayEnabled;
  int get autoplaySessionLimitMinutes => _autoplaySessionLimitMinutes;
  DateTime get sessionStartTime => _sessionStartTime;
  bool get limitFiredThisSession => _limitFiredThisSession;

  // App Update State
  AppUpdateService _updateService = AppUpdateService();
  AppUpdateInfo? _availableUpdate;
  bool _isCheckingForUpdate = false;

  // Parent Cloud Account & Remote Sync State
  AccountMode _accountMode = AccountMode.standalone;
  String? _parentEmail;
  String? _parentName;
  String? _remoteFamilyName;
  String? _deviceId;
  List<Map<String, dynamic>> _remoteDevices = [];
  bool _isRemotePaused = false;
  String _remoteLockMessage = '';
  int? _cloudSyncVersion;
  Timer? _cloudSyncTimer;

  String? get deviceId => _deviceId;

  AccountMode get accountMode => _accountMode;
  bool get isParentRemoteMode => _accountMode == AccountMode.parentRemote;
  String? get parentEmail => _parentEmail;
  String? get parentName => _parentName;
  String? get remoteFamilyName => _remoteFamilyName;
  List<Map<String, dynamic>> get remoteDevices => List.unmodifiable(_remoteDevices);
  bool get isRemotePaused => _isRemotePaused;
  String get remoteLockMessage => _remoteLockMessage;
  int? get cloudSyncVersion => _cloudSyncVersion;

  bool get skipIntroLongVideos => _skipIntroLongVideos;
  bool get skipIntroShorts => _skipIntroShorts;
  int get skipIntroSeconds => _skipIntroSeconds;
  bool get multiProfilesEnabled => _multiProfilesEnabled;
  bool get playerSidebarEnabled => _playerSidebarEnabled;
  AppUpdateInfo? get availableUpdate => _availableUpdate;
  bool get isCheckingForUpdate => _isCheckingForUpdate;

  int getStartSecondsFor(VideoItem video) {
    final shouldSkip = video.isShort ? _skipIntroShorts : _skipIntroLongVideos;
    if (!shouldSkip) return 0;
    if (_skipIntroSeconds <= 0) return 0;
    if (video.duration > 0 && video.duration <= _skipIntroSeconds + 2) {
      return 0;
    }
    return _skipIntroSeconds;
  }

  bool get isAutoplaySessionLimitReached {
    if (!_autoplayEnabled) return false;
    if (_autoplaySessionLimitMinutes <= 0) return false;
    if (_limitFiredThisSession) return false;
    final elapsedMinutes = DateTime.now().difference(_sessionStartTime).inMinutes;
    return elapsedMinutes >= _autoplaySessionLimitMinutes;
  }

  /// The limit was hit and no grown-up has extended it yet: players must stay blocked.
  bool get isWatchLimitLocked =>
      _limitFiredThisSession && _autoplayEnabled && _autoplaySessionLimitMinutes > 0;

  /// Android can keep the app in memory for days; each calendar day starts a fresh session.
  void startNewSessionIfNewDay() {
    final now = DateTime.now();
    final start = _sessionStartTime;
    if (now.year == start.year && now.month == start.month && now.day == start.day) return;
    _sessionStartTime = now;
    _limitFiredThisSession = false;
  }

  int get catalogLimit => _catalogLimit;
  bool get autoRotateCatalog => _autoRotateCatalog;
  bool get isCatalogNearLimit => allVideos.length >= 180;
  bool get isCatalogAtLimit => allVideos.length >= _catalogLimit;
  List<FollowedChannel> get followedChannels => _followedChannels;
  bool get isRotatingCatalog => _isRotatingCatalog;
  List<CategoryItem> get categories => _categories;
  List<VideoItem> get allVideos => _isOfflineOnly ? _downloadedVideos : _allVideos;
  List<VideoItem> get downloadedVideos => _downloadedVideos;
  Set<String> get favoriteVideoIds => _favoriteVideoIds;
  List<VideoItem> get favoriteVideos => allVideos.where((v) => _favoriteVideoIds.contains(v.id)).toList();
  bool isFavorite(String videoId) => _favoriteVideoIds.contains(videoId);
  Map<String, double> get downloadProgress => _downloadProgress;
  bool get isLoading => _isLoading;
  bool get isSyncing => _isSyncing;
  bool get isServerOnline => _isServerOnline;
  bool get isOfflineOnly => _isOfflineOnly;
  int get cachedBytes => _cachedBytes;
  int get todayWatchSeconds => _todayWatchSeconds;

  bool get hasRefreshFailedNotice => _hasRefreshFailedNotice;
  String? get refreshNoticeMessage => _refreshNoticeMessage;
  int get pendingPruneCount => _pendingPruneCount;
  bool get hasPendingMassPrune => _pendingPruneCount > 0;
  List<String> get pendingPruneVideoIds => List.unmodifiable(_pendingPruneVideoIds);

  void dismissRefreshNotice() {
    _hasRefreshFailedNotice = false;
    _refreshNoticeMessage = null;
    notifyListeners();
  }

  Future<void> confirmPendingPrune() async {
    if (_pendingPruneVideoIds.isEmpty) return;
    final idsToDelete = List<String>.from(_pendingPruneVideoIds);
    _pendingPruneVideoIds = [];
    _pendingPruneCount = 0;
    _hasRefreshFailedNotice = false;
    _refreshNoticeMessage = null;
    await _db.deleteVideos(idsToDelete);
    await _loadFromLocalDb();
    notifyListeners();
  }

  void dismissPendingPrune() {
    _pendingPruneVideoIds = [];
    _pendingPruneCount = 0;
    _hasRefreshFailedNotice = false;
    _refreshNoticeMessage = null;
    notifyListeners();
  }

  // --- Recommendation Engine Public API ---
  Map<String, VideoWatchMetric> get watchMetrics => _watchMetrics;

  void reseedRecommendations() {
    _sessionSeed = DateTime.now().millisecondsSinceEpoch;
    notifyListeners();
  }

  Future<void> _loadWatchMetrics() async {
    try {
      final raw = await _db.getVideoWatchSummaries(profileId: _activeProfile?.id);
      _watchMetrics = raw.map((k, v) => MapEntry(k, VideoWatchMetric.fromMap(v)));
    } catch (_) {}
  }

  List<String> get _preferredCategoryIds {
    final catCounts = <String, int>{};
    for (final metric in _watchMetrics.values) {
      if (metric.categoryId.isNotEmpty) {
        catCounts[metric.categoryId] = (catCounts[metric.categoryId] ?? 0) + metric.watchCount;
      }
    }
    final sorted = catCounts.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return sorted.take(3).map((e) => e.key).toList();
  }

  List<VideoItem> getRecommendationsFor(
    VideoItem currentVideo, {
    String? filterCategory,
    int limit = 25,
  }) {
    return RecommendationService.getRecommendationsForVideo(
      currentVideo: currentVideo,
      catalog: allVideos,
      metrics: _watchMetrics,
      favoriteVideoIds: _favoriteVideoIds,
      preferredCategoryIds: _preferredCategoryIds,
      filterCategory: filterCategory,
      sessionSeed: _sessionSeed,
      limit: limit,
    );
  }

  List<VideoItem> getPersonalizedFeed({
    String? categoryId,
    String? searchQuery,
    bool? isShort,
    int limit = 60,
  }) {
    return RecommendationService.getPersonalizedFeed(
      catalog: allVideos,
      metrics: _watchMetrics,
      favoriteVideoIds: _favoriteVideoIds,
      preferredCategoryIds: _preferredCategoryIds,
      categoryId: categoryId,
      searchQuery: searchQuery,
      isShort: isShort,
      sessionSeed: _sessionSeed,
      limit: limit,
    );
  }

  void _scheduleCatalogRetry() {
    _retryTimer?.cancel();
    _retryTimer = Timer(const Duration(seconds: 30), () {
      if (!_isSyncing) {
        syncCatalog();
      }
    });
  }

  @override
  void dispose() {
    _retryTimer?.cancel();
    _cloudSyncTimer?.cancel();
    super.dispose();
  }

  Future<void> setOrientationMode(AppOrientationMode mode) async {
    _orientationMode = mode;
    notifyListeners();
    await _applyOrientationMode(mode);
    await _db.setSetting('orientation_mode', mode.name);
  }

  Future<void> setAutoplayEnabled(bool enabled) async {
    _autoplayEnabled = enabled;
    notifyListeners();
    try {
      await _db.setAutoplayEnabled(enabled);
    } catch (_) {}
    if (isParentRemoteMode) {
      unawaited(_api.updateRemoteSettings(_vpsUrl, {'autoplay_enabled': enabled}));
    }
  }

  Future<void> setAutoplaySessionLimitMinutes(int minutes) async {
    _autoplaySessionLimitMinutes = minutes;
    notifyListeners();
    try {
      await _db.setAutoplaySessionLimitMinutes(minutes);
    } catch (_) {}
    if (isParentRemoteMode) {
      unawaited(_api.updateRemoteSettings(_vpsUrl, {'daily_limit_minutes': minutes}));
    }
  }

  Future<void> setSkipIntroLongVideos(bool enabled) async {
    _skipIntroLongVideos = enabled;
    notifyListeners();
    try {
      await _db.setSkipIntroLongVideosEnabled(enabled);
    } catch (_) {}
    if (isParentRemoteMode) {
      unawaited(_api.updateRemoteSettings(_vpsUrl, {'skip_intro_long_videos': enabled}));
    }
  }

  Future<void> setSkipIntroShorts(bool enabled) async {
    _skipIntroShorts = enabled;
    notifyListeners();
    try {
      await _db.setSkipIntroShortsEnabled(enabled);
    } catch (_) {}
    if (isParentRemoteMode) {
      unawaited(_api.updateRemoteSettings(_vpsUrl, {'skip_intro_shorts': enabled}));
    }
  }

  Future<void> setSkipIntroSeconds(int seconds) async {
    _skipIntroSeconds = seconds;
    notifyListeners();
    try {
      await _db.setSkipIntroSeconds(seconds);
    } catch (_) {}
    if (isParentRemoteMode) {
      unawaited(_api.updateRemoteSettings(_vpsUrl, {'skip_intro_seconds': seconds}));
    }
  }

  Future<void> setMultiProfilesEnabled(bool enabled) async {
    _multiProfilesEnabled = enabled;
    notifyListeners();
    try {
      await _db.setMultiProfilesEnabled(enabled);
    } catch (_) {}
    if (isParentRemoteMode) {
      unawaited(_api.updateRemoteSettings(_vpsUrl, {'multi_profiles_enabled': enabled}));
    }
    await _loadFromLocalDb();
  }

  Future<void> setPlayerSidebarEnabled(bool enabled) async {
    _playerSidebarEnabled = enabled;
    notifyListeners();
    try {
      await _db.setPlayerSidebarEnabled(enabled);
    } catch (_) {}
    if (isParentRemoteMode) {
      unawaited(_api.updateRemoteSettings(_vpsUrl, {'player_sidebar_enabled': enabled}));
    }
  }

  @visibleForTesting
  void setUpdateServiceForTesting(AppUpdateService service) {
    _updateService = service;
  }

  Future<AppUpdateInfo?> checkForUpdate({
    bool manual = false,
    String? currentVersionOverride,
  }) async {
    _isCheckingForUpdate = true;
    notifyListeners();

    try {
      final info = await _updateService.checkForUpdate(
        currentVersionOverride: currentVersionOverride,
      );
      _availableUpdate = info;
      return info;
    } catch (e) {
      _availableUpdate = AppUpdateInfo.error(
        currentVersion: currentVersionOverride ?? '1.4.0',
        message: 'Unable to check for updates: $e',
      );
      return _availableUpdate;
    } finally {
      _isCheckingForUpdate = false;
      notifyListeners();
    }
  }

  void markAutoplaySessionLimitFired() {
    _limitFiredThisSession = true;
    notifyListeners();
  }

  void extendOrResetAutoplaySession() {
    _sessionStartTime = DateTime.now();
    _limitFiredThisSession = false;
    notifyListeners();
  }

  @visibleForTesting
  void setSessionStartTimeForTesting(DateTime time) {
    _sessionStartTime = time;
    notifyListeners();
  }

  Future<void> applyCurrentOrientationMode() async {
    await _applyOrientationMode(_orientationMode);
  }

  Future<void> _applyOrientationMode(AppOrientationMode mode) async {
    switch (mode) {
      case AppOrientationMode.portrait:
        await SystemChrome.setPreferredOrientations([
          DeviceOrientation.portraitUp,
        ]);
        break;
      case AppOrientationMode.landscape:
        await SystemChrome.setPreferredOrientations([
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
        break;
      case AppOrientationMode.auto:
        await SystemChrome.setPreferredOrientations([
          DeviceOrientation.portraitUp,
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
        break;
    }
  }

  // --- PIN Security & Salted Hash Storage ---
  Future<String> _getOrCreateSalt() async {
    var salt = await _secureStorage.read(key: 'parent_pin_salt');
    if (salt == null || salt.isEmpty) {
      final random = Random.secure();
      final bytes = List<int>.generate(16, (_) => random.nextInt(256));
      salt = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      await _secureStorage.write(key: 'parent_pin_salt', value: salt);
    }
    return salt;
  }

  String _hashPin(String pin, String salt) {
    return sha256.convert(utf8.encode('$salt:$pin')).toString();
  }

  Future<void> _initPinSecurity() async {
    final salt = await _getOrCreateSalt();
    final storedHash = await _secureStorage.read(key: 'parent_pin_hash');
    if (storedHash == null || storedHash.isEmpty) {
      // Check legacy setting from SQLite
      final legacyPin = await _db.getSetting('parent_pin');
      final pinToUse = (legacyPin != null && legacyPin.isNotEmpty) ? legacyPin : '1234';
      final newHash = _hashPin(pinToUse, salt);
      await _secureStorage.write(key: 'parent_pin_hash', value: newHash);
      // Wipe plaintext pin from SQLite settings
      await _db.setSetting('parent_pin', '');
    }
  }

  Future<bool> verifyParentPin(String enteredPin) async {
    final salt = await _getOrCreateSalt();
    final storedHash = await _secureStorage.read(key: 'parent_pin_hash');
    if (storedHash == null || storedHash.isEmpty) {
      return enteredPin == '1234';
    }
    final enteredHash = _hashPin(enteredPin, salt);
    return enteredHash == storedHash;
  }

  Future<bool> changeParentPin({required String currentPin, required String newPin}) async {
    if (!await verifyParentPin(currentPin)) {
      return false;
    }
    if (newPin.length < 4 || !RegExp(r'^\d+$').hasMatch(newPin)) {
      return false;
    }
    final salt = await _getOrCreateSalt();
    final newHash = _hashPin(newPin, salt);
    await _secureStorage.write(key: 'parent_pin_hash', value: newHash);
    notifyListeners();
    return true;
  }

  Future<bool> isUsingDefaultPin() async {
    final salt = await _getOrCreateSalt();
    final storedHash = await _secureStorage.read(key: 'parent_pin_hash');
    if (storedHash == null) return true;
    return storedHash == _hashPin('1234', salt);
  }

  Future<void> init() async {
    _isLoading = true;
    notifyListeners();

    try {
      // 1. Read vps_url from settings first; only write default when none exists (survives restart)
      try {
        final savedUrl = await _db.getSetting('vps_url');
        if (savedUrl != null && savedUrl.isNotEmpty) {
          _vpsUrl = savedUrl;
        } else {
          _vpsUrl = 'https://mykidstube.kidstube.workers.dev';
          await _db.setSetting('vps_url', _vpsUrl);
        }
      } catch (_) {
        await _db.recoverCorruptedDatabase();
        _vpsUrl = 'https://mykidstube.kidstube.workers.dev';
        try { await _db.setSetting('vps_url', _vpsUrl); } catch (_) {}
      }

      // 2. Initialize PIN security in secure storage
      await _initPinSecurity();

      // 3. Load account mode & auth tokens from secure storage
      String? savedAccountMode;
      try {
        savedAccountMode = await _db.getSetting('account_mode');
        _parentEmail = await _db.getSetting('parent_email');
        _parentName = await _db.getSetting('parent_name');
        _remoteFamilyName = await _db.getSetting('remote_family_name');
      } catch (_) {}

      if (savedAccountMode == 'parentRemote') {
        final parentToken = await _secureStorage.read(key: 'parent_auth_token');
        if (parentToken != null && parentToken.isNotEmpty) {
          _accountMode = AccountMode.parentRemote;
          _api.setAuthToken(parentToken);
        }
      }

      if (_accountMode != AccountMode.parentRemote) {
        final savedToken = await _secureStorage.read(key: 'device_auth_token');
        if (savedToken != null && savedToken.isNotEmpty) {
          _api.setAuthToken(savedToken);
        }
      }

      try {
        final pairedSetting = await _db.getSetting('is_device_paired');
        _isDevicePaired = pairedSetting == 'true';
        final savedDeviceId = await _db.getSetting('device_id');
        if (savedDeviceId != null && savedDeviceId.isNotEmpty) {
          _deviceId = savedDeviceId;
        }
        if (_accountMode != AccountMode.parentRemote && _isDevicePaired) {
          _accountMode = AccountMode.kidPaired;
        }
        if (_accountMode == AccountMode.kidPaired) {
          // Restarting the app offline must not lift a parent's remote pause
          _isRemotePaused = await _db.getSetting('remote_paused') == 'true';
          _remoteLockMessage = await _db.getSetting('remote_lock_message') ?? '';
        }

        final savedProfileId = await _db.getSetting('current_profile_id');
        final savedProfileName = await _db.getSetting('current_profile_name');
        final savedProfileAvatar = await _db.getSetting('current_profile_avatar');
        if (savedProfileId != null) {
          _activeProfile = ChildProfile(
            id: savedProfileId,
            name: savedProfileName ?? 'Kid',
            avatarIcon: savedProfileAvatar ?? 'bear',
          );
        }
      } catch (_) {}

      // 4. Load initial database state
      await _loadFromLocalDb();

      // 4b. Restore saved orientation mode
      try {
        final savedOrientation = await _db.getSetting('orientation_mode');
        if (savedOrientation != null && savedOrientation.isNotEmpty) {
          if (savedOrientation == 'portrait') {
            _orientationMode = AppOrientationMode.portrait;
          } else if (savedOrientation == 'landscape') {
            _orientationMode = AppOrientationMode.landscape;
          } else {
            _orientationMode = AppOrientationMode.auto;
          }
          await _applyOrientationMode(_orientationMode);
        }
      } catch (_) {}

      // 4c. Restore saved autoplay settings
      try {
        _autoplayEnabled = await _db.getAutoplayEnabled();
        _autoplaySessionLimitMinutes = await _db.getAutoplaySessionLimitMinutes();
      } catch (_) {}

      // 4d. Restore saved intro skip & multi-profile settings
      try {
        _skipIntroLongVideos = await _db.getSkipIntroLongVideosEnabled();
        _skipIntroShorts = await _db.getSkipIntroShortsEnabled();
        _skipIntroSeconds = await _db.getSkipIntroSeconds();
      } catch (_) {}
      try {
        _multiProfilesEnabled = await _db.getMultiProfilesEnabled();
        _playerSidebarEnabled = await _db.getPlayerSidebarEnabled();
      } catch (_) {}
    } catch (_) {
      // Graceful error recovery: avoid black screen
    } finally {
      _isLoading = false;
      notifyListeners();
    }

    // 5. Background sync with Edge API
    try {
      if (_accountMode == AccountMode.parentRemote) {
        await refreshParentOverview();
      } else if (_isDevicePaired) {
        await syncFromCloud(force: true);
        _startCloudSyncTimer();
      } else {
        await syncCatalog();
      }
    } catch (_) {}
  }

  Future<void> clearMobileCache() async {
    _isLoading = true;
    notifyListeners();
    await _db.clearAllCache();
    await syncCatalog();
  }

  Future<void> _loadFromLocalDb() async {
    try {
      final currentProfileId = _activeProfile?.id;
      _categories = await _db.getAllCategories();
      _allVideos = await _db.getAllVideos(profileId: currentProfileId);
      _downloadedVideos = await _db.getDownloadedVideos(profileId: currentProfileId);
      _favoriteVideoIds = await _db.getFavoriteIds(profileId: currentProfileId);
      _cachedBytes = await _downloader.getTotalCachedBytes();
      _availableProfiles = await _db.getAllLocalProfiles();
      try {
        _followedChannels = await _db.getFollowedChannels();
      } catch (_) {}
      try {
        final autoRotate = await _db.getSetting('auto_rotate_catalog');
        _autoRotateCatalog = autoRotate != 'false';
      } catch (_) {}
      try {
        _skipIntroLongVideos = await _db.getSkipIntroLongVideosEnabled();
        _skipIntroShorts = await _db.getSkipIntroShortsEnabled();
        _skipIntroSeconds = await _db.getSkipIntroSeconds();
      } catch (_) {}
      try {
        _multiProfilesEnabled = await _db.getMultiProfilesEnabled();
        _playerSidebarEnabled = await _db.getPlayerSidebarEnabled();
      } catch (_) {}
      if (_activeProfile == null && _availableProfiles.isNotEmpty) {
        _activeProfile = _availableProfiles.first;
        await _db.setSetting('current_profile_id', _activeProfile!.id);
        await _db.setSetting('current_profile_name', _activeProfile!.name);
        await _db.setSetting('current_profile_avatar', _activeProfile!.avatarIcon);
        _allVideos = await _db.getAllVideos(profileId: _activeProfile!.id);
        _downloadedVideos = await _db.getDownloadedVideos(profileId: _activeProfile!.id);
        _favoriteVideoIds = await _db.getFavoriteIds(profileId: _activeProfile!.id);
      }
      try {
        final analytics = await _db.getWatchAnalytics(profileId: _activeProfile?.id);
        _todayWatchSeconds = (analytics['today_seconds'] as num?)?.toInt() ?? 0;
      } catch (_) {}
      try {
        await _loadWatchMetrics();
      } catch (_) {}
    } catch (e) {
      // Corrupt DB file recovery: backup corrupt DB file and recreate fresh DB
      try {
        await _db.recoverCorruptedDatabase();
      } catch (_) {}
      _categories = [];
      _allVideos = [];
      _downloadedVideos = [];
      _favoriteVideoIds = {};
      _cachedBytes = 0;
      _availableProfiles = [];
      _activeProfile = null;
      _todayWatchSeconds = 0;
    }
    notifyListeners();
  }

  Future<void> syncCatalog({bool allowMassPrune = false, bool autoRetry = true}) async {
    _isSyncing = true;
    notifyListeners();

    try {
      final activePId = _activeProfile?.id;
      final catalogData = await _api.fetchCatalog(_vpsUrl, profileId: activePId);
      if (catalogData != null && catalogData['sections'] is List) {
        _isServerOnline = true;
        final sections = catalogData['sections'] as List;

        final categoriesToSync = <CategoryItem>[];
        final videosToSync = <VideoItem>[];
        final seenVideoIds = <String>{};
        final deletedIds = await _db.getDeletedVideoIds();

        for (final sec in sections) {
          final catJson = sec['category'];
          if (catJson != null && catJson['id'] != null) {
            categoriesToSync.add(CategoryItem(
              id: catJson['id'].toString(),
              name: (catJson['name'] ?? 'Category').toString(),
              icon: (catJson['icon'] ?? 'category').toString(),
              displayOrder: (catJson['display_order'] as num?)?.toInt() ?? 0,
            ));
          }

          final videosJson = sec['videos'] as List? ?? [];
          for (final vJson in videosJson) {
            if (vJson is Map<String, dynamic>) {
              final video = VideoItem.fromApi(vJson, profileId: activePId);
              if (video != null && !seenVideoIds.contains(video.id)) {
                seenVideoIds.add(video.id);
                // Exclude any video previously deleted by the user
                if (!deletedIds.contains(video.id)) {
                  videosToSync.add(video);
                }
              }
            }
          }
        }

        // Also add complete all_videos list
        if (catalogData['all_videos'] is List) {
          for (final vJson in (catalogData['all_videos'] as List)) {
            if (vJson is Map<String, dynamic>) {
              final video = VideoItem.fromApi(vJson, profileId: activePId);
              if (video != null && !seenVideoIds.contains(video.id)) {
                seenVideoIds.add(video.id);
                // Exclude any video previously deleted by the user
                if (!deletedIds.contains(video.id)) {
                  videosToSync.add(video);
                }
              }
            }
          }
        }

        final bool isCatalogClearedExplicitly =
            catalogData['catalog_cleared'] == true ||
            catalogData['allow_empty_catalog'] == true;

        if (seenVideoIds.isEmpty && !isCatalogClearedExplicitly) {
          // Ambiguous empty response: sections or videos was empty without an explicit server signal.
          // Keep local library intact. Do NOT prune or wipe!
          _hasRefreshFailedNotice = true;
          _refreshNoticeMessage = "Couldn't refresh video catalog. Using offline library.";
          if (autoRetry) _scheduleCatalogRetry();
          // ignore: avoid_print
          print('syncCatalog: Ambiguous empty catalog response detected. Keeping local library intact.');
        } else if (seenVideoIds.isEmpty && isCatalogClearedExplicitly) {
          // Explicit server signal that catalog was intentionally cleared
          final localVideos = await _db.getAllVideos(profileId: activePId);
          if (localVideos.isNotEmpty && !allowMassPrune) {
            // Safety cap: require explicit parent confirmation in dashboard
            _pendingPruneVideoIds = localVideos.map((v) => v.id).toList();
            _pendingPruneCount = localVideos.length;
            _hasRefreshFailedNotice = true;
            _refreshNoticeMessage = "Server signaled cleared catalog. Parent confirmation required in dashboard to delete offline library.";
          } else {
            _allVideos = [];
            _categories = [];
            await _db.pruneRemovedVideos([], profileId: activePId, allowEmpty: true, force: true);
            _pendingPruneVideoIds = [];
            _pendingPruneCount = 0;
            _hasRefreshFailedNotice = false;
            _refreshNoticeMessage = null;
          }
        } else {
          // Valid catalog delivered by server (seenVideoIds.isNotEmpty)
          _retryTimer?.cancel();
          _hasRefreshFailedNotice = false;
          _refreshNoticeMessage = null;
          if (categoriesToSync.isNotEmpty) {
            _categories = List.from(categoriesToSync);
          }

          // Atomic transaction batch upsert to persist to local SQLite
          await _db.batchUpsertCatalog(categoriesToSync, videosToSync, profileId: activePId);

          // Check removals against local SQLite videos for this profile
          final localVideos = await _db.getAllVideos(profileId: activePId);
          final validIds = videosToSync.map((v) => v.id).toSet();
          // Preserve parent-curated local videos (embed) and only evaluate server removals
          final toDelete = localVideos.where((v) => !validIds.contains(v.id) && v.status != 'embed').toList();

          if (toDelete.isNotEmpty) {
            final pruneRatio = toDelete.length / localVideos.length;
            if (!allowMassPrune && localVideos.length > 2 && pruneRatio > maxPrunePercentage) {
              // Safety cap: never delete more than 50% without explicit parent confirmation
              _pendingPruneVideoIds = toDelete.map((v) => v.id).toList();
              _pendingPruneCount = toDelete.length;
              _hasRefreshFailedNotice = true;
              _refreshNoticeMessage = "Catalog refreshed, but ${toDelete.length} video removal(s) (${(pruneRatio * 100).toStringAsFixed(0)}%) held for parent confirmation.";
              // ignore: avoid_print
              print('syncCatalog: Safety cap held ${toDelete.length}/${localVideos.length} video deletions.');
            } else {
              // Genuine removal (<= 50% or allowMassPrune confirmed)
              await _db.pruneRemovedVideos(validIds.toList(), profileId: activePId, force: allowMassPrune);
              _pendingPruneVideoIds = [];
              _pendingPruneCount = 0;
              _hasRefreshFailedNotice = false;
              _refreshNoticeMessage = null;
            }
          } else {
            _pendingPruneVideoIds = [];
            _pendingPruneCount = 0;
            _hasRefreshFailedNotice = false;
            _refreshNoticeMessage = null;
          }
        }

        // Sync profiles from server if available without wiping local
        final remoteProfiles = await _api.fetchProfiles(_vpsUrl);
        if (remoteProfiles.isNotEmpty) {
          for (final p in remoteProfiles) {
            await _db.upsertLocalProfile(p);
          }
        }
        _availableProfiles = await _db.getAllLocalProfiles();
      } else {
        _isServerOnline = await _api.checkHealth(_vpsUrl);
        _hasRefreshFailedNotice = true;
        _refreshNoticeMessage = "Couldn't refresh video catalog. Using offline library.";
        if (autoRetry) _scheduleCatalogRetry();
      }
    } catch (e) {
      // ignore: avoid_print
      print('syncCatalog error: $e');
      _isServerOnline = false;
      _hasRefreshFailedNotice = true;
      _refreshNoticeMessage = "Couldn't refresh video catalog. Using offline library.";
      if (autoRetry) _scheduleCatalogRetry();
    }

    await _loadFromLocalDb();
    _isSyncing = false;
    notifyListeners();
  }

  // --- Device Pairing Flow (6-Digit Code) ---
  Future<String?> requestDevicePairing({String name = 'Kids Tablet'}) async {
    _deviceName = name;
    final res = await _api.registerDevice(_vpsUrl, name);
    if (res != null && res['pairing_code'] != null) {
      _pairingCode = res['pairing_code'].toString();
      notifyListeners();
      return _pairingCode;
    }
    return null;
  }

  Future<String> checkPairingStatus() async {
    if (_pairingCode == null) return 'expired';
    final res = await _api.checkDeviceStatus(_vpsUrl, _pairingCode!);
    if (res != null) {
      if (res['status'] == 'paired') {
        _isDevicePaired = true;
        _accountMode = AccountMode.kidPaired;
        await _db.setSetting('is_device_paired', 'true');
        await _db.setSetting('account_mode', 'kidPaired');

        final token = res['auth_token'] as String?;
        if (token != null && token.isNotEmpty) {
          await _secureStorage.write(key: 'device_auth_token', value: token);
          _api.setAuthToken(token);
        }

        final pairedDeviceId = res['device_id']?.toString();
        if (pairedDeviceId != null && pairedDeviceId.isNotEmpty) {
          _deviceId = pairedDeviceId;
          await _db.setSetting('device_id', pairedDeviceId);
        }

        if (res['profile'] != null) {
          final prof = ChildProfile.fromMap(res['profile'] as Map<String, dynamic>);
          if (prof != null) {
            _activeProfile = prof;
            await _db.upsertLocalProfile(prof);
            await _db.setSetting('current_profile_id', _activeProfile!.id);
            await _db.setSetting('current_profile_name', _activeProfile!.name);
            await _db.setSetting('current_profile_avatar', _activeProfile!.avatarIcon);
          }
        }

        notifyListeners();
        await syncFromCloud(force: true);
        _startCloudSyncTimer();
        return 'paired';
      } else if (res['status'] == 'expired') {
        return 'expired';
      }
      return 'pending';
    }
    return 'pending';
  }

  Future<void> switchProfile(ChildProfile profile) async {
    _activeProfile = profile;
    _sessionStartTime = DateTime.now();
    _limitFiredThisSession = false;
    await _db.setSetting('current_profile_id', profile.id);
    await _db.setSetting('current_profile_name', profile.name);
    await _db.setSetting('current_profile_avatar', profile.avatarIcon);
    try {
      final analytics = await _db.getWatchAnalytics(profileId: profile.id);
      _todayWatchSeconds = (analytics['today_seconds'] as num?)?.toInt() ?? 0;
    } catch (_) {}
    _allVideos = await _db.getAllVideos(profileId: profile.id);
    _downloadedVideos = await _db.getDownloadedVideos(profileId: profile.id);
    _favoriteVideoIds = await _db.getFavoriteIds(profileId: profile.id);
    await _loadWatchMetrics();
    reseedRecommendations();
    notifyListeners();
    await syncCatalog();
  }

  Future<void> addLocalProfile(ChildProfile profile) async {
    await _db.upsertLocalProfile(profile);
    _availableProfiles = await _db.getAllLocalProfiles();
    notifyListeners();
  }

  Future<void> deleteLocalProfile(String profileId) async {
    await _db.deleteLocalProfile(profileId);
    _availableProfiles = await _db.getAllLocalProfiles();
    if (_activeProfile?.id == profileId) {
      final nextProfile = _availableProfiles.isNotEmpty ? _availableProfiles.first : null;
      if (nextProfile != null) {
        await switchProfile(nextProfile);
      } else {
        _activeProfile = null;
        await _db.setSetting('current_profile_id', '');
        await _db.setSetting('current_profile_name', '');
        await _db.setSetting('current_profile_avatar', '');
        _allVideos = [];
        _downloadedVideos = [];
        _favoriteVideoIds = {};
        _watchMetrics = {};
        notifyListeners();
      }
    } else {
      notifyListeners();
    }
  }

  List<VideoItem> getVideosForCategory(String categoryId) {
    return allVideos.where((v) => v.categoryId == categoryId).toList();
  }

  String? _lastStorageError;
  String? get lastStorageError => _lastStorageError;

  Future<int?> getFreeDiskSpace() => _downloader.getFreeDiskSpace();
  String formatBytes(int bytes) => DownloadService.formatBytes(bytes);

  Future<String?> startDownload(VideoItem video) async {
    // Pre-flight free storage check
    final freeBytes = await _downloader.getFreeDiskSpace();
    final requiredBytes = video.fileSizeBytes > 0 ? video.fileSizeBytes : 25 * 1024 * 1024;
    if (freeBytes != null && freeBytes < requiredBytes) {
      final shortfall = requiredBytes - freeBytes;
      final msg = "Not enough storage space for '${video.title}'. Short by ${DownloadService.formatBytes(shortfall)}.";
      _lastStorageError = msg;
      notifyListeners();
      return msg;
    }

    _downloadProgress[video.id] = 0.01;
    notifyListeners();

    final success = await _downloader.downloadVideo(
      video,
      onProgress: (id, progress) {
        _downloadProgress[id] = progress;
        notifyListeners();
      },
    );

    _downloadProgress.remove(video.id);
    await _loadFromLocalDb();

    if (!success && _downloader.lastErrorMessage != null) {
      _lastStorageError = _downloader.lastErrorMessage;
      notifyListeners();
      return _downloader.lastErrorMessage;
    }
    return null;
  }

  void cancelDownload(String videoId) {
    _downloader.cancelDownload(videoId);
    _downloadProgress.remove(videoId);
    notifyListeners();
  }

  Future<void> deleteDownloaded(VideoItem video) async {
    await _downloader.deleteDownloadedFile(video.id, video.localFilePath);
    await _loadFromLocalDb();
  }

  Future<void> clearAllDownloadedVideos() async {
    await _downloader.deleteAllDownloadedMedia();
    await _loadFromLocalDb();
  }

  Future<bool> submitUrlForIngestion(
    String url,
    String categoryId, {
    String quality = '720p',
    List<String>? allowedProfileIds,
  }) async {
    final success = await _api.ingestUrl(
      _vpsUrl,
      url,
      categoryId: categoryId,
      quality: quality,
      allowedProfileIds: allowedProfileIds,
    );
    if (success) {
      Future.delayed(const Duration(seconds: 4), () => syncCatalog());
    }
    return success;
  }

  /// Adds a YouTube or local video directly to the standalone local SQLite library
  Future<void> addStandaloneVideo(VideoItem video) async {
    await _pruneForCapIfExceeded(1);
    await _db.unmarkDeletedVideo(video.id);
    await _db.upsertVideo(video, profileId: _activeProfile?.id);
    await _loadFromLocalDb();
    notifyListeners();

    if (isParentRemoteMode) {
      unawaited(
        _api.ingestUrl(
          _vpsUrl,
          video.sourceUrl.isNotEmpty ? video.sourceUrl : 'https://www.youtube.com/watch?v=${video.effectiveYoutubeId}',
          categoryId: video.categoryId,
          allowedProfileIds: _activeProfile != null ? [_activeProfile!.id] : null,
        ),
      );
    }
  }

  /// Bulk adds multiple YouTube videos directly to local library in a single transaction
  Future<void> addStandaloneVideos(List<VideoItem> videos) async {
    await _pruneForCapIfExceeded(videos.length);
    for (final video in videos) {
      await _db.unmarkDeletedVideo(video.id);
      await _db.upsertVideo(video, profileId: _activeProfile?.id);
    }
    await _loadFromLocalDb();
    notifyListeners();

    if (isParentRemoteMode && videos.isNotEmpty) {
      final items = videos
          .map((v) => {
                'id': v.effectiveYoutubeId,
                'title': v.title,
                'channel_name': v.channelName ?? 'YouTube Kids',
                'thumbnail_url': v.thumbnailUrl,
                'youtube_url': v.sourceUrl.isNotEmpty
                    ? v.sourceUrl
                    : 'https://www.youtube.com/watch?v=${v.effectiveYoutubeId}',
              })
          .toList();
      unawaited(
        _api.batchAddCloudVideos(
          _vpsUrl,
          items,
          categoryId: videos.first.categoryId,
          allowedProfileIds: _activeProfile != null ? [_activeProfile!.id] : null,
        ),
      );
    }
  }

  // --- Catalog Cap & Auto-Rotation API ---
  Future<void> loadFollowedChannels() async {
    try {
      await _db.seedDefaultChannelsIfEmpty();
      _followedChannels = await _db.getFollowedChannels();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> followChannel(FollowedChannel channel) async {
    await _db.saveFollowedChannel(channel);
    await loadFollowedChannels();
  }

  Future<void> unfollowChannel(String channelId) async {
    await _db.removeFollowedChannel(channelId);
    await loadFollowedChannels();
  }

  bool isChannelFollowed(String channelId) => _followedChannels.any((c) => c.channelId == channelId);

  Future<void> setAutoRotateCatalog(bool enabled) async {
    _autoRotateCatalog = enabled;
    await _db.setSetting('auto_rotate_catalog', enabled ? 'true' : 'false');
    notifyListeners();
  }

  List<VideoItem> getPruningSuggestions({int limit = 15}) {
    final downloadedIds = _downloadedVideos.map((v) => v.id).toSet();
    return EngagementScoreService.rankVideosForPruning(
      catalog: allVideos,
      metrics: _watchMetrics,
      favoriteIds: _favoriteVideoIds,
      downloadedIds: downloadedIds,
      limit: limit,
    );
  }

  Future<void> pruneStaleVideos(List<String> videoIds) async {
    if (videoIds.isEmpty) return;
    if (isParentRemoteMode) {
      // Otherwise the videos vanish from the parent's phone but stay on the kids' devices
      await _api.deleteVideos(_vpsUrl, videoIds);
    }
    await _db.deleteVideos(videoIds);
    await _loadFromLocalDb();
    notifyListeners();
  }

  Future<int> _pruneForCapIfExceeded(int incomingCount) async {
    if (!_autoRotateCatalog) return 0;
    final total = allVideos.length + incomingCount;
    if (total <= _catalogLimit) return 0;

    final overflow = total - _catalogLimit;
    final downloadedIds = _downloadedVideos.map((v) => v.id).toSet();
    final candidates = EngagementScoreService.rankVideosForPruning(
      catalog: allVideos,
      metrics: _watchMetrics,
      favoriteIds: _favoriteVideoIds,
      downloadedIds: downloadedIds,
      limit: overflow,
    );

    if (candidates.isNotEmpty) {
      final idsToPrune = candidates.map((c) => c.id).toList();
      await _db.deleteVideos(idsToPrune);
      return idsToPrune.length;
    }
    return 0;
  }

  Future<RotationSummary> syncAndRotateCatalog({bool forceManual = false, int maxPerChannel = 5}) async {
    _isRotatingCatalog = true;
    notifyListeners();

    int added = 0;
    int pruned = 0;

    try {
      final rotator = CatalogRotatorService(db: _db);
      final freshVideos = await rotator.fetchFreshChannelVideos(
        maxPerChannel: maxPerChannel,
        profileId: _activeProfile?.id ?? 'kids_all',
      );

      if (freshVideos.isNotEmpty) {
        pruned = await _pruneForCapIfExceeded(freshVideos.length);
        for (final video in freshVideos) {
          await _db.unmarkDeletedVideo(video.id);
          await _db.upsertVideo(video, profileId: _activeProfile?.id);
        }
        added = freshVideos.length;
        await _loadFromLocalDb();
      }
    } catch (_) {
      // Graceful error recovery: don't crash on network or YouTube rate limit
    } finally {
      _isRotatingCatalog = false;
      notifyListeners();
    }

    return RotationSummary(addedCount: added, prunedCount: pruned);
  }


  /// Deletes a video directly from the local library
  Future<void> deleteStandaloneVideo(String videoId) async {
    await _db.deleteVideos([videoId]);
    await _loadFromLocalDb();
    notifyListeners();
  }

  /// Checks whether the starter catalog dialog has been prompted to the user.
  Future<bool> isStarterPackPrompted() async {
    try {
      final val = await _db.getSetting('starter_pack_prompted');
      return val == 'true';
    } catch (_) {
      return false;
    }
  }

  /// Marks the starter pack prompt as shown.
  Future<void> markStarterPackPrompted() async {
    try {
      await _db.setSetting('starter_pack_prompted', 'true');
    } catch (_) {}
  }

  /// Checks whether the starter catalog has been loaded.
  Future<bool> isStarterPackLoaded() async {
    try {
      final val = await _db.getSetting('starter_pack_loaded');
      return val == 'true';
    } catch (_) {
      return false;
    }
  }

  /// Loads the curated offline starter pack (30 long videos + 30 shorts) into the local catalog.
  /// If [resetTombstones] is true, also restores previously deleted starter videos.
  Future<int> loadStarterCatalog({
    bool resetTombstones = false,
    String? rawJsonOverride,
  }) async {
    _isLoading = true;
    notifyListeners();

    try {
      String jsonStr;
      if (rawJsonOverride != null && rawJsonOverride.isNotEmpty) {
        jsonStr = rawJsonOverride;
      } else {
        jsonStr = await rootBundle.loadString('assets/starter_catalog.json');
      }

      final data = json.decode(jsonStr) as Map<String, dynamic>;
      final rawCategories = data['categories'] as List? ?? [];
      final categoriesToSync = <CategoryItem>[];
      for (final c in rawCategories) {
        if (c is Map<String, dynamic>) {
          categoriesToSync.add(CategoryItem(
            id: c['id'].toString(),
            name: (c['name'] ?? 'Category').toString(),
            icon: (c['icon'] ?? 'category').toString(),
            displayOrder: (c['display_order'] as num?)?.toInt() ?? 0,
          ));
        }
      }

      final rawVideos = data['videos'] as List? ?? [];
      final videosToSync = <VideoItem>[];
      final activePId = _activeProfile?.id;
      for (final v in rawVideos) {
        if (v is Map<String, dynamic>) {
          final video = VideoItem.fromApi(v, profileId: activePId);
          if (video != null) {
            videosToSync.add(video);
          }
        }
      }

      if (resetTombstones && videosToSync.isNotEmpty) {
        final videoIds = videosToSync.map((v) => v.id).toList();
        await _db.unmarkDeletedVideos(videoIds);
      }

      await _db.batchUpsertCatalog(categoriesToSync, videosToSync, profileId: activePId);
      await _db.setSetting('starter_pack_loaded', 'true');
      await _db.setSetting('starter_pack_prompted', 'true');

      await _loadFromLocalDb();
      _isLoading = false;
      notifyListeners();
      return videosToSync.length;
    } catch (e) {
      // ignore: avoid_print
      print('loadStarterCatalog error: $e');
      _isLoading = false;
      notifyListeners();
      return 0;
    }
  }

  Future<void> setVpsUrl(String newUrl) async {
    _vpsUrl = newUrl;
    await _db.setSetting('vps_url', newUrl);
    notifyListeners();
    await syncCatalog();
  }

  Future<void> toggleFavorite(String videoId) async {
    if (_favoriteVideoIds.contains(videoId)) {
      _favoriteVideoIds.remove(videoId);
    } else {
      _favoriteVideoIds.add(videoId);
    }
    notifyListeners();
    await _db.toggleFavorite(videoId, profileId: _activeProfile?.id);
  }

  void toggleOfflineOnly() {
    _isOfflineOnly = !_isOfflineOnly;
    notifyListeners();
  }

  // --- Local Watch Time Analytics (Cloudflare Quota Preserving) ---
  Future<void> recordWatchSession({
    required String videoId,
    String? videoTitle,
    String? categoryId,
    required int secondsWatched,
    int videoDuration = 0,
    bool isCompleted = false,
    bool isSkipped = false,
  }) async {
    if (secondsWatched <= 0) return;
    _todayWatchSeconds += secondsWatched;
    notifyListeners();

    await _db.recordWatchSession(
      videoId: videoId,
      videoTitle: videoTitle,
      categoryId: categoryId,
      profileId: _activeProfile?.id,
      profileName: _activeProfile?.name,
      deviceId: _deviceName,
      secondsWatched: secondsWatched,
      videoDuration: videoDuration,
      isCompleted: isCompleted,
      isSkipped: isSkipped,
    );
    await _loadWatchMetrics();
  }

  Future<Map<String, dynamic>> getWatchAnalytics({String? profileId}) async {
    return await _db.getWatchAnalytics(profileId: profileId ?? _activeProfile?.id);
  }

  Future<Map<String, dynamic>> syncWatchEventsToServer() async {
    final unsynced = await _db.getUnsyncedWatchEvents();
    if (unsynced.isEmpty) {
      return {'success': true, 'synced_count': 0};
    }

    // Prompt F8 & F11: Sanitize watch events before sending over network
    // Device token resolution:
    // 1) Read from flutter_secure_storage (device_auth_token)
    // 2) Fallback to active ephemeral pairing code (_pairingCode)
    // 3) Fallback to 'unpaired'
    //
    // Final outbound JSON payload structure per event:
    // {
    //   "device_id": "<token-or-pairingCode-or-unpaired>",
    //   "profile_id": "<profile_id>",
    //   "video_id": "<video_id>",
    //   "seconds_watched": <int>,
    //   "video_duration": <int>,
    //   "completion_rate": <double>,
    //   "is_completed": <int>,
    //   "is_skipped": <int>,
    //   "watched_at": <int>
    // }
    //
    // Note: profile_name is explicitly STRIPPED and we NEVER transmit the secret device_auth_token.
    final resolvedDeviceId =
        (_deviceId != null && _deviceId!.isNotEmpty) ? _deviceId! : (_pairingCode ?? 'unpaired');
    final sanitizedEvents = unsynced.map((event) {
      final sanitized = Map<String, dynamic>.from(event);
      sanitized.remove('profile_name');
      sanitized.remove('is_synced');
      sanitized['device_id'] = resolvedDeviceId;
      return sanitized;
    }).toList();

    try {
      final res = await _api.syncWatchEvents(_vpsUrl, sanitizedEvents);
      if (res != null && res['success'] == true) {
        final syncedIds = (res['synced_ids'] as List?)?.map((e) => e.toString()).toList() ??
            unsynced.map((e) => e['id'] as String).toList();
        await _db.markWatchEventsSynced(syncedIds);
        return {'success': true, 'synced_count': syncedIds.length};
      }
      return {'success': false, 'error': 'Sync request failed'};
    } catch (e) {
      return {'success': false, 'error': e.toString()};
    }
  }

  // --- Video Deletion (Backend + Local SQLite + Disk Storage) ---
  Future<bool> deleteVideosFromCatalog(List<String> videoIds) async {
    if (videoIds.isEmpty) return true;
    _isLoading = true;
    notifyListeners();

    bool remoteSuccess = false;
    try {
      remoteSuccess = await _api.deleteVideos(_vpsUrl, videoIds);
    } catch (_) {}

    // Always prune locally from SQLite and disk, and persist tombstone
    await _db.deleteVideos(videoIds);
    await _loadFromLocalDb();

    _isLoading = false;
    notifyListeners();
    return remoteSuccess;
  }

  Future<int?> pingVpsServer() async {
    final latency = await _api.pingHealth(_vpsUrl);
    _isServerOnline = latency != null;
    notifyListeners();
    return latency;
  }

  // =========================================================================
  // Parent Cloud Account Auth, Remote Management & Kid Device Delta Sync
  // =========================================================================

  void _startCloudSyncTimer() {
    _cloudSyncTimer?.cancel();
    if (!_isDevicePaired || _accountMode == AccountMode.parentRemote) return;
    _cloudSyncTimer = Timer.periodic(const Duration(seconds: 45), (_) {
      syncFromCloud();
    });
  }

  Future<Map<String, dynamic>> signUpParentAccount({
    required String name,
    required String email,
    required String password,
    String? serverUrl,
  }) async {
    if (serverUrl != null && serverUrl.trim().isNotEmpty) {
      _vpsUrl = serverUrl.trim();
      try {
        await _db.setSetting('vps_url', _vpsUrl);
      } catch (_) {}
    }

    final res = await _api.signUpParent(_vpsUrl, name: name, email: email, password: password);
    if (res['success'] == true) {
      final token = res['token'] as String?;
      final user = res['user'] as Map<String, dynamic>?;
      await _activateParentSession(
        token: token,
        email: (user?['email'] ?? email).toString(),
        name: (user?['name'] ?? name).toString(),
      );
    }
    return res;
  }

  Future<Map<String, dynamic>> signInParentAccount({
    required String email,
    required String password,
    String? serverUrl,
  }) async {
    if (serverUrl != null && serverUrl.trim().isNotEmpty) {
      _vpsUrl = serverUrl.trim();
      try {
        await _db.setSetting('vps_url', _vpsUrl);
      } catch (_) {}
    }

    final res = await _api.signInParent(_vpsUrl, email: email, password: password);
    if (res['success'] == true) {
      final token = res['token'] as String?;
      final user = res['user'] as Map<String, dynamic>?;
      await _activateParentSession(
        token: token,
        email: (user?['email'] ?? email).toString(),
        name: (user?['name'] ?? '').toString(),
      );
    }
    return res;
  }

  Future<void> _activateParentSession({
    required String? token,
    required String email,
    required String name,
  }) async {
    _cloudSyncTimer?.cancel();
    _accountMode = AccountMode.parentRemote;
    _parentEmail = email;
    _parentName = name;
    _isServerOnline = true;

    if (token != null && token.isNotEmpty) {
      _api.setAuthToken(token);
      try {
        await _secureStorage.write(key: 'parent_auth_token', value: token);
      } catch (_) {}
    }

    try {
      await _db.setSetting('account_mode', 'parentRemote');
      await _db.setSetting('parent_email', email);
      await _db.setSetting('parent_name', name);
    } catch (_) {}

    notifyListeners();
    await refreshParentOverview();
  }

  Future<void> signOutParentAccount() async {
    await _api.signOutParent(_vpsUrl);
    _accountMode = _isDevicePaired ? AccountMode.kidPaired : AccountMode.standalone;
    _parentEmail = null;
    _parentName = null;
    _remoteFamilyName = null;
    _remoteDevices = [];

    try {
      await _secureStorage.delete(key: 'parent_auth_token');
      await _db.setSetting('account_mode', _accountMode.name);
      await _db.setSetting('parent_email', '');
      await _db.setSetting('parent_name', '');
      await _db.setSetting('remote_family_name', '');
    } catch (_) {}

    if (_isDevicePaired) {
      final devToken = await _secureStorage.read(key: 'device_auth_token').catchError((_) => null);
      _api.setAuthToken(devToken);
      _startCloudSyncTimer();
    } else {
      _api.setAuthToken(null);
    }
    notifyListeners();
  }

  Future<bool> refreshParentOverview() async {
    if (!isParentRemoteMode) return false;
    final overview = await _api.fetchParentOverview(_vpsUrl);
    if (overview == null) return false;

    _isServerOnline = true;
    final family = overview['family'] as Map<String, dynamic>?;
    if (family != null && family['name'] != null) {
      _remoteFamilyName = family['name'].toString();
      try {
        await _db.setSetting('remote_family_name', _remoteFamilyName!);
      } catch (_) {}
    }

    if (overview['settings'] is Map<String, dynamic>) {
      await _applyRemoteSettingsMap(overview['settings'] as Map<String, dynamic>);
    }

    if (overview['devices'] is List) {
      _remoteDevices = (overview['devices'] as List)
          .whereType<Map>()
          .map((d) => Map<String, dynamic>.from(d))
          .toList();
    }

    if (overview['profiles'] is List) {
      for (final rawP in (overview['profiles'] as List)) {
        if (rawP is Map<String, dynamic>) {
          final p = ChildProfile.fromMap(rawP);
          if (p != null) await _db.upsertLocalProfile(p);
        }
      }
      _availableProfiles = await _db.getAllLocalProfiles();
      if (_availableProfiles.isNotEmpty &&
          (_activeProfile == null || !_availableProfiles.any((p) => p.id == _activeProfile!.id))) {
        _activeProfile = _availableProfiles.first;
      }
    }

    if (overview['videos'] is List) {
      final cats = <CategoryItem>[];
      if (overview['categories'] is List) {
        for (final c in (overview['categories'] as List)) {
          if (c is Map<String, dynamic> && c['id'] != null) {
            cats.add(CategoryItem(
              id: c['id'].toString(),
              name: (c['name'] ?? 'Category').toString(),
              icon: (c['icon'] ?? 'category').toString(),
              displayOrder: (c['display_order'] as num?)?.toInt() ?? 0,
            ));
          }
        }
      }
      final videos = <VideoItem>[];
      final targetProfileId = _activeProfile?.id ?? 'kids_all';
      for (final vJson in (overview['videos'] as List)) {
        if (vJson is Map<String, dynamic>) {
          final v = VideoItem.fromApi(vJson, profileId: targetProfileId);
          if (v != null) videos.add(v);
        }
      }
      if (videos.isNotEmpty) {
        await _db.batchUpsertCatalog(cats, videos, profileId: targetProfileId);
      }
      await _loadFromLocalDb();
    }

    notifyListeners();
    return true;
  }

  Future<Map<String, dynamic>> pairKidDeviceFromParent({
    required String pairingCode,
    String? profileId,
    String? deviceName,
  }) async {
    final res = await _api.pairKidDevice(
      _vpsUrl,
      pairingCode: pairingCode,
      profileId: profileId,
      deviceName: deviceName,
    );
    if (res['success'] == true) {
      await refreshParentOverview();
    }
    return res;
  }

  Future<bool> unpairKidDeviceFromParent(String deviceId) async {
    final ok = await _api.unpairKidDevice(_vpsUrl, deviceId);
    if (ok) {
      _remoteDevices.removeWhere((d) => d['id'] == deviceId);
      notifyListeners();
    }
    return ok;
  }

  Future<bool> setRemotePaused(bool paused, {String? message}) async {
    _isRemotePaused = paused;
    if (message != null) _remoteLockMessage = message;
    notifyListeners();

    if (!isParentRemoteMode) return true;
    final res = await _api.updateRemoteSettings(_vpsUrl, {
      'remote_paused': paused,
      if (message != null) 'remote_lock_message': message,
    });
    return res != null && res['success'] == true;
  }

  Future<ChildProfile?> createRemoteChildProfile({
    required String name,
    String avatarIcon = 'bear',
    String ageBracket = 'all',
  }) async {
    if (!isParentRemoteMode) {
      final local = ChildProfile(
        id: 'prof_${DateTime.now().millisecondsSinceEpoch}',
        name: name.trim(),
        avatarIcon: avatarIcon,
        ageBracket: ageBracket,
      );
      await addLocalProfile(local);
      return local;
    }

    final res = await _api.createRemoteProfile(
      _vpsUrl,
      name: name.trim(),
      avatarIcon: avatarIcon,
      ageBracket: ageBracket,
    );
    if (res != null && res['profile'] is Map<String, dynamic>) {
      final created = ChildProfile.fromMap(res['profile'] as Map<String, dynamic>);
      if (created != null) {
        await addLocalProfile(created);
        return created;
      }
    }
    return null;
  }

  Future<bool> deleteRemoteChildProfile(String profileId) async {
    if (isParentRemoteMode) {
      final ok = await _api.deleteRemoteProfile(_vpsUrl, profileId);
      if (!ok) return false;
    }
    await deleteLocalProfile(profileId);
    return true;
  }

  Future<void> _applyRemoteSettingsMap(Map<String, dynamic> settings) async {
    _cloudSyncVersion = (settings['sync_version'] as num?)?.toInt() ?? _cloudSyncVersion;

    if (settings['daily_limit_minutes'] != null) {
      _autoplaySessionLimitMinutes = (settings['daily_limit_minutes'] as num).toInt();
      try { await _db.setAutoplaySessionLimitMinutes(_autoplaySessionLimitMinutes); } catch (_) {}
    }
    if (settings['autoplay_enabled'] != null) {
      _autoplayEnabled = settings['autoplay_enabled'] == true || settings['autoplay_enabled'] == 1;
      try { await _db.setAutoplayEnabled(_autoplayEnabled); } catch (_) {}
    }
    if (settings['skip_intro_long_videos'] != null) {
      _skipIntroLongVideos = settings['skip_intro_long_videos'] == true || settings['skip_intro_long_videos'] == 1;
      try { await _db.setSkipIntroLongVideosEnabled(_skipIntroLongVideos); } catch (_) {}
    }
    if (settings['skip_intro_shorts'] != null) {
      _skipIntroShorts = settings['skip_intro_shorts'] == true || settings['skip_intro_shorts'] == 1;
      try { await _db.setSkipIntroShortsEnabled(_skipIntroShorts); } catch (_) {}
    }
    if (settings['skip_intro_seconds'] != null) {
      _skipIntroSeconds = (settings['skip_intro_seconds'] as num).toInt();
      try { await _db.setSkipIntroSeconds(_skipIntroSeconds); } catch (_) {}
    }
    if (settings['remote_paused'] != null) {
      _isRemotePaused = settings['remote_paused'] == true || settings['remote_paused'] == 1;
    }
    if (settings['remote_lock_message'] != null) {
      _remoteLockMessage = settings['remote_lock_message'].toString();
    }
    await _persistRemotePause();
    if (settings['multi_profiles_enabled'] != null) {
      _multiProfilesEnabled =
          settings['multi_profiles_enabled'] == true || settings['multi_profiles_enabled'] == 1;
      try { await _db.setMultiProfilesEnabled(_multiProfilesEnabled); } catch (_) {}
    }
    if (settings['player_sidebar_enabled'] != null) {
      _playerSidebarEnabled =
          settings['player_sidebar_enabled'] == true || settings['player_sidebar_enabled'] == 1;
      try { await _db.setPlayerSidebarEnabled(_playerSidebarEnabled); } catch (_) {}
    }
  }

  Future<void> _persistRemotePause() async {
    if (_accountMode == AccountMode.parentRemote) return;
    try {
      await _db.setSetting('remote_paused', _isRemotePaused ? 'true' : 'false');
      await _db.setSetting('remote_lock_message', _remoteLockMessage);
    } catch (_) {}
  }

  /// Syncs a paired kid device against GET /api/v1/sync using version-stamped delta checks.
  Future<void> syncFromCloud({bool force = false}) async {
    if (!_isDevicePaired || _accountMode == AccountMode.parentRemote) {
      await syncCatalog();
      return;
    }

    final syncRes = await _api.fetchCloudSync(
      _vpsUrl,
      sinceVersion: force ? null : _cloudSyncVersion,
      profileId: _activeProfile?.id,
    );

    if (syncRes == null) {
      await syncCatalog();
      return;
    }

    if (syncRes['unauthorized'] == true) {
      // Device token was unpaired/revoked by parent remotely
      _isDevicePaired = false;
      _accountMode = AccountMode.standalone;
      _cloudSyncTimer?.cancel();
      // Nobody can resume an unpaired device remotely, so don't leave it paused forever
      _isRemotePaused = false;
      _remoteLockMessage = '';
      await _persistRemotePause();
      try {
        await _db.setSetting('is_device_paired', 'false');
        await _db.setSetting('account_mode', 'standalone');
        await _secureStorage.delete(key: 'device_auth_token');
      } catch (_) {}
      notifyListeners();
      return;
    }

    _isServerOnline = true;
    final deviceMap = syncRes['device'];
    if (deviceMap is Map && deviceMap['id'] != null) {
      final syncedDeviceId = deviceMap['id'].toString();
      if (syncedDeviceId.isNotEmpty && syncedDeviceId != _deviceId) {
        _deviceId = syncedDeviceId;
        await _db.setSetting('device_id', syncedDeviceId);
      }
    }
    if (syncRes['settings'] is Map<String, dynamic>) {
      await _applyRemoteSettingsMap(syncRes['settings'] as Map<String, dynamic>);
    } else if (syncRes['remote_paused'] != null) {
      _isRemotePaused = syncRes['remote_paused'] == true;
    }

    if (syncRes['unchanged'] == true) {
      notifyListeners();
      return;
    }

    // Apply updated sections / videos / profiles from cloud sync payload
    if (syncRes['sections'] is List) {
      final cats = <CategoryItem>[];
      final vids = <VideoItem>[];
      final seenIds = <String>{};
      final activePId = _activeProfile?.id;

      for (final sec in (syncRes['sections'] as List)) {
        final catJson = sec['category'];
        if (catJson is Map && catJson['id'] != null) {
          cats.add(CategoryItem(
            id: catJson['id'].toString(),
            name: (catJson['name'] ?? 'Category').toString(),
            icon: (catJson['icon'] ?? 'category').toString(),
            displayOrder: (catJson['display_order'] as num?)?.toInt() ?? 0,
          ));
        }
        for (final vJson in (sec['videos'] as List? ?? [])) {
          if (vJson is Map<String, dynamic>) {
            final v = VideoItem.fromApi(vJson, profileId: activePId);
            if (v != null && seenIds.add(v.id)) {
              vids.add(v);
            }
          }
        }
      }

      if (vids.isNotEmpty) {
        await _db.batchUpsertCatalog(cats, vids, profileId: activePId);
        final validIds = vids.map((v) => v.id).toList();
        // Videos that came from the parent's cloud library go as soon as the parent removes them,
        // however many. Ones added on this device ('embed') keep the mass-removal safety cap.
        final localOnlyIds = (await _db.getAllVideos(profileId: activePId))
            .where((v) => v.status == 'embed')
            .map((v) => v.id);
        await _db.pruneRemovedVideos([...validIds, ...localOnlyIds], profileId: activePId, force: true);
        await _db.pruneRemovedVideos(validIds, profileId: activePId, force: false);
      } else if (syncRes['catalog_cleared'] == true) {
        await _db.pruneRemovedVideos([], profileId: activePId, allowEmpty: true, force: true);
      }

      if (syncRes['profiles'] is List) {
        for (final pJson in (syncRes['profiles'] as List)) {
          if (pJson is Map<String, dynamic>) {
            final p = ChildProfile.fromMap(pJson);
            if (p != null) await _db.upsertLocalProfile(p);
          }
        }
      }

      await _loadFromLocalDb();
    }

    notifyListeners();
  }
}
