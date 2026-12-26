class ChildProfile {
  final String id;
  final String name;
  final String avatarIcon;
  final String ageBracket;

  /// This child's own rules; null follows the family. [bedtimeStart] 'off' means no bedtime.
  final int? dailyLimitMinutes;
  final String? bedtimeStart;
  final String? bedtimeEnd;
  final bool isPaused;

  ChildProfile({
    required this.id,
    required this.name,
    this.avatarIcon = 'bear',
    this.ageBracket = 'all',
    this.dailyLimitMinutes,
    this.bedtimeStart,
    this.bedtimeEnd,
    this.isPaused = false,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'avatar_icon': avatarIcon,
      'age_bracket': ageBracket,
    };
  }

  static ChildProfile? fromMap(Map<String, dynamic> map) {
    final id = map['id'];
    if (id == null || id.toString().trim().isEmpty) return null;
    return ChildProfile(
      id: id.toString(),
      name: (map['name'] ?? 'Child').toString(),
      avatarIcon: (map['avatar_icon'] ?? 'bear').toString(),
      ageBracket: (map['age_bracket'] ?? 'all').toString(),
      dailyLimitMinutes: (map['daily_limit_minutes'] as num?)?.toInt(),
      bedtimeStart: map['bedtime_start'] as String?,
      bedtimeEnd: map['bedtime_end'] as String?,
      isPaused: map['remote_paused'] == true || map['remote_paused'] == 1,
    );
  }

  /// The rules in the shape the cloud uses.
  Map<String, dynamic> get rules => {
        'daily_limit_minutes': dailyLimitMinutes,
        'bedtime_start': bedtimeStart,
        'bedtime_end': bedtimeEnd,
        'remote_paused': isPaused,
      };

  ChildProfile withRules(Map<String, dynamic> changes) => fromMap({...toMap(), ...rules, ...changes})!;

  String get emojiAvatar {
    switch (avatarIcon) {
      case 'rocket':
        return '🚀';
      case 'lion':
        return '🦁';
      case 'unicorn':
        return '🦄';
      case 'panda':
        return '🐼';
      case 'star':
      case 'stars':
        return '⭐';
      case 'teddy':
        return '🧸';
      case 'bear':
      default:
        return '🐻';
    }
  }
}
