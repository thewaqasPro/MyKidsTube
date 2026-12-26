import 'package:flutter/material.dart';
import '../models/child_profile.dart';
import '../providers/app_provider.dart';
import '../services/change_queue.dart';
import '../utils/app_feedback.dart';
import '../utils/constants.dart';
import 'child_avatar.dart';

const _titleStyle = TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600);
const _hintStyle = TextStyle(color: Colors.white54, fontSize: 12);

String limitLabel(int minutes) => minutes <= 0 ? 'Unlimited' : '$minutes min';

/// Daily limit choices. [familyMinutes] adds a "same as family" choice for one child.
class DailyLimitDropdown extends StatelessWidget {
  final int? value;
  final int? familyMinutes;
  final ValueChanged<int?> onChanged;

  const DailyLimitDropdown({super.key, required this.value, required this.onChanged, this.familyMinutes});

  static const _family = -1;

  @override
  Widget build(BuildContext context) {
    // The Studio allows any number, so the current value may not be one of the usual choices
    final choices = {0, 15, 30, 45, 60, 90, 120, 180, if (value != null) value!}.toList()..sort();
    return DropdownButton<int>(
      value: value ?? _family,
      dropdownColor: KidColors.cardElevated,
      borderRadius: BorderRadius.circular(10),
      underline: const SizedBox.shrink(),
      style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
      items: [
        if (familyMinutes != null || value == null)
          DropdownMenuItem(value: _family, child: Text('Family (${limitLabel(familyMinutes ?? 0)})')),
        for (final m in choices) DropdownMenuItem(value: m, child: Text(limitLabel(m))),
      ],
      onChanged: (picked) => onChanged(picked == _family ? null : picked),
    );
  }
}

TimeOfDay? _parseTime(String? value) {
  final parts = value?.split(':');
  if (parts == null || parts.length != 2) return null;
  final hour = int.tryParse(parts[0]), minute = int.tryParse(parts[1]);
  return hour == null || minute == null ? null : TimeOfDay(hour: hour, minute: minute);
}

String _storeTime(TimeOfDay time) =>
    '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';

String bedtimeLabel(BuildContext context, String? start, String? end) {
  final from = _parseTime(start), to = _parseTime(end);
  return from == null || to == null ? 'Off' : '${from.format(context)} – ${to.format(context)}';
}

/// Asks for both times. Returns null when cancelled.
Future<(String, String)?> pickBedtime(BuildContext context, String? start, String? end) async {
  final from = await showTimePicker(
    context: context,
    helpText: 'Videos stop at',
    initialTime: _parseTime(start) ?? const TimeOfDay(hour: 20, minute: 0),
  );
  if (from == null || !context.mounted) return null;
  final to = await showTimePicker(
    context: context,
    helpText: 'Videos are allowed again at',
    initialTime: _parseTime(end) ?? const TimeOfDay(hour: 7, minute: 0),
  );
  if (to == null) return null;
  if (from == to) {
    if (context.mounted) AppFeedback.showError(context, 'Start and end of bedtime must differ.');
    return null;
  }
  return (_storeTime(from), _storeTime(to));
}

class BedtimeTile extends StatelessWidget {
  final AppProvider provider;

  const BedtimeTile({super.key, required this.provider});

  @override
  Widget build(BuildContext context) {
    final isOn = provider.bedtimeStart != null;
    Future<void> pick() async {
      final times = await pickBedtime(context, provider.bedtimeStart, provider.bedtimeEnd);
      if (times != null) await provider.setBedtime(times.$1, times.$2);
    }

    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: const Text('Bedtime', style: _titleStyle),
      subtitle: Text(
        isOn
            ? '${bedtimeLabel(context, provider.bedtimeStart, provider.bedtimeEnd)} (tap to change)'
            : 'No videos during the night',
        style: _hintStyle,
      ),
      onTap: pick,
      trailing: Switch(
        activeThumbColor: Colors.redAccent,
        value: isOn,
        onChanged: (on) => on ? pick() : provider.setBedtime(null, null),
      ),
    );
  }
}

/// Tells the parent whether their changes really reached the cloud.
class SyncStatusRow extends StatelessWidget {
  final AppProvider provider;
  final VoidCallback onSignIn;

  const SyncStatusRow({super.key, required this.provider, required this.onSignIn});

  @override
  Widget build(BuildContext context) {
    final state = provider.isParentSessionExpired ? SyncState.signInNeeded : provider.changeSyncState;
    final (icon, color, text, onTap) = switch (state) {
      SyncState.saved => (Icons.cloud_done_rounded, Colors.greenAccent, 'All changes saved', null),
      SyncState.waiting => (
          Icons.cloud_upload_rounded,
          Colors.amberAccent,
          'Waiting for connection. Changes are sent automatically.',
          provider.retryFailedChanges,
        ),
      SyncState.failed => (
          Icons.error_outline_rounded,
          Colors.redAccent,
          'A change could not be saved. Tap to try again.',
          provider.retryFailedChanges,
        ),
      SyncState.signInNeeded => (
          Icons.login_rounded,
          Colors.redAccent,
          'Your sign-in has ended. Tap to sign in again.',
          onSignIn,
        ),
    };
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Icon(icon, color: color, size: 16),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: TextStyle(color: color, fontSize: 12))),
          ],
        ),
      ),
    );
  }
}

/// "Active now", "Last seen 3 h ago" or "Paused" for a kid device from the parent overview.
String deviceStatus(Map<String, dynamic> device, {required bool isPaused, DateTime? now}) {
  if (isPaused) return 'Paused';
  var raw = device['last_seen_at']?.toString() ?? '';
  if (raw.isEmpty) return 'Not seen yet';
  // SQLite dates carry no time zone; they are UTC
  if (!raw.endsWith('Z') && !raw.contains('+')) raw = '${raw.replaceFirst(' ', 'T')}Z';
  final seen = DateTime.tryParse(raw);
  if (seen == null) return 'Not seen yet';
  final ago = (now ?? DateTime.now()).difference(seen);
  // The server notes activity at most every 5 minutes
  if (ago.inMinutes < 7) return 'Active now';
  if (ago.inMinutes < 60) return 'Last seen ${ago.inMinutes} min ago';
  if (ago.inHours < 48) return 'Last seen ${ago.inHours} h ago';
  return 'Last seen ${ago.inDays} days ago';
}

class ChildRuleTile extends StatelessWidget {
  final AppProvider provider;
  final ChildProfile child;

  const ChildRuleTile({super.key, required this.provider, required this.child});

  @override
  Widget build(BuildContext context) {
    final limit = child.dailyLimitMinutes;
    final bedtime = child.bedtimeStart == null
        ? 'family bedtime'
        : child.bedtimeStart == 'off'
            ? 'no bedtime'
            : 'bedtime ${bedtimeLabel(context, child.bedtimeStart, child.bedtimeEnd)}';
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      leading: ChildAvatar(avatarIcon: child.avatarIcon, radius: 15),
      title: Text(child.name, style: _titleStyle),
      subtitle: Text(
        child.isPaused ? 'Paused' : '${limit == null ? 'Family limit' : limitLabel(limit)}, $bedtime',
        style: TextStyle(color: child.isPaused ? Colors.amberAccent : Colors.white54, fontSize: 11.5),
      ),
      trailing: const Icon(Icons.tune_rounded, color: Colors.white54, size: 18),
      onTap: () => showModalBottomSheet<void>(
        context: context,
        backgroundColor: KidColors.cardDark,
        isScrollControlled: true,
        builder: (_) => _ChildRulesSheet(provider: provider, childId: child.id),
      ),
    );
  }
}

class _ChildRulesSheet extends StatelessWidget {
  final AppProvider provider;
  final String childId;

  const _ChildRulesSheet({required this.provider, required this.childId});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: provider,
      builder: (context, _) {
        final child = provider.availableProfiles.where((p) => p.id == childId).firstOrNull;
        if (child == null) return const SizedBox.shrink();
        void set(Map<String, dynamic> rules) => provider.setChildRules(child.id, rules);
        final bedtimeMode = switch (child.bedtimeStart) { null => 'family', 'off' => 'off', _ => 'own' };

        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Rules for ${child.name}',
                  style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeThumbColor: Colors.redAccent,
                  title: Text('Pause ${child.name}', style: _titleStyle),
                  subtitle: const Text('Stops videos on this child\'s devices', style: _hintStyle),
                  value: child.isPaused,
                  onChanged: (v) => set({'remote_paused': v}),
                ),
                Row(
                  children: [
                    const Expanded(child: Text('Daily limit', style: _titleStyle)),
                    DailyLimitDropdown(
                      value: child.dailyLimitMinutes,
                      familyMinutes: provider.dailyLimitMinutes,
                      onChanged: (v) => set({'daily_limit_minutes': v}),
                    ),
                  ],
                ),
                Row(
                  children: [
                    const Expanded(child: Text('Bedtime', style: _titleStyle)),
                    DropdownButton<String>(
                      value: bedtimeMode,
                      dropdownColor: KidColors.cardElevated,
                      underline: const SizedBox.shrink(),
                      style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                      items: [
                        const DropdownMenuItem(value: 'family', child: Text('Same as family')),
                        const DropdownMenuItem(value: 'off', child: Text('No bedtime')),
                        DropdownMenuItem(
                          value: 'own',
                          child: Text(
                            bedtimeMode == 'own'
                                ? bedtimeLabel(context, child.bedtimeStart, child.bedtimeEnd)
                                : 'Own times…',
                          ),
                        ),
                      ],
                      onChanged: (mode) async {
                        if (mode == 'own') {
                          final isOwn = bedtimeMode == 'own';
                          final times = await pickBedtime(
                            context,
                            isOwn ? child.bedtimeStart : provider.bedtimeStart,
                            isOwn ? child.bedtimeEnd : provider.bedtimeEnd,
                          );
                          if (times != null) set({'bedtime_start': times.$1, 'bedtime_end': times.$2});
                        } else {
                          set({'bedtime_start': mode == 'off' ? 'off' : null, 'bedtime_end': null});
                        }
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: KidColors.cardDark,
      title: Text(title, style: const TextStyle(color: Colors.white, fontSize: 17)),
      content: Text(message, style: const TextStyle(color: Colors.white70, fontSize: 13.5, height: 1.4)),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(action, style: const TextStyle(color: Colors.redAccent)),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

/// Password, PIN reset and account deletion for a signed-in parent.
class AccountActions extends StatelessWidget {
  final AppProvider provider;

  const AccountActions({super.key, required this.provider});

  Future<void> _resetPins(BuildContext context) async {
    final confirmed = await confirmAction(
      context,
      title: 'Reset PIN on kid devices?',
      message: 'Every paired kid device goes back to PIN 1234 within about a minute. '
          'Open the parent area there right after and choose a new PIN.',
      action: 'Reset',
    );
    if (!confirmed) return;
    final ok = await provider.resetDevicePins();
    if (!context.mounted) return;
    ok
        ? AppFeedback.showSuccess(context, 'PIN reset. Now set a new one on each kid device.')
        : AppFeedback.showError(context, 'Could not reset the PIN. Check your connection.');
  }

  @override
  Widget build(BuildContext context) {
    Widget tile(IconData icon, String title, VoidCallback onTap, {Color color = Colors.white70}) => ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: Icon(icon, color: color, size: 20),
          title: Text(title, style: TextStyle(color: color, fontSize: 13)),
          onTap: onTap,
        );
    return Column(
      children: [
        tile(Icons.lock_reset_rounded, 'Reset PIN on kid devices', () => _resetPins(context)),
        tile(
          Icons.password_rounded,
          'Change account password',
          () => showDialog<void>(
            context: context,
            builder: (_) => _PasswordDialog(provider: provider, isDeletion: false),
          ),
        ),
        tile(
          Icons.delete_forever_rounded,
          'Delete account',
          () => showDialog<void>(
            context: context,
            builder: (_) => _PasswordDialog(provider: provider, isDeletion: true),
          ),
          color: Colors.redAccent,
        ),
      ],
    );
  }
}

class _PasswordDialog extends StatefulWidget {
  final AppProvider provider;
  final bool isDeletion;

  const _PasswordDialog({required this.provider, required this.isDeletion});

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  bool _isBusy = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!widget.isDeletion && _next.text.length < 8) {
      setState(() => _error = 'The new password needs at least 8 characters.');
      return;
    }
    setState(() {
      _isBusy = true;
      _error = null;
    });
    final res = widget.isDeletion
        ? await widget.provider.deleteParentAccount(_current.text)
        : await widget.provider.changeAccountPassword(current: _current.text, next: _next.text);
    if (!mounted) return;
    if (res['success'] == true) {
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop();
      messenger?.showSnackBar(
        SnackBar(content: Text(widget.isDeletion ? 'Account deleted.' : 'Password changed.')),
      );
    } else {
      setState(() {
        _isBusy = false;
        _error = res['error']?.toString() ?? 'Something went wrong.';
      });
    }
  }

  Widget _field(TextEditingController controller, String label) => TextField(
        controller: controller,
        obscureText: true,
        style: const TextStyle(color: Colors.white),
        decoration: InputDecoration(labelText: label, labelStyle: const TextStyle(color: Colors.white54)),
      );

  @override
  Widget build(BuildContext context) {
    final isDeletion = widget.isDeletion;
    return AlertDialog(
      backgroundColor: KidColors.cardDark,
      title: Text(
        isDeletion ? 'Delete account?' : 'Change password',
        style: const TextStyle(color: Colors.white, fontSize: 17),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isDeletion)
              const Text(
                'This permanently removes your account, the family library, child profiles, watch history and all '
                'paired devices from the cloud. It cannot be undone.',
                style: TextStyle(color: Colors.white70, fontSize: 13, height: 1.4),
              ),
            _field(_current, isDeletion ? 'Your password' : 'Current password'),
            if (!isDeletion) _field(_next, 'New password'),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 12.5)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _isBusy ? null : () => Navigator.of(context).pop(), child: const Text('Cancel')),
        TextButton(
          onPressed: _isBusy ? null : _submit,
          child: Text(
            isDeletion ? 'Delete everything' : 'Change',
            style: TextStyle(color: isDeletion ? Colors.redAccent : null),
          ),
        ),
      ],
    );
  }
}
