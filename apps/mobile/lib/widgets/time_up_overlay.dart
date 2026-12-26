import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/app_provider.dart';
import '../screens/parent_gate_dialog.dart';
import '../services/screen_time_service.dart';
import '../utils/constants.dart';

/// Covers the player when watching has to stop. A grown-up can allow more time.
class TimeUpOverlay extends StatelessWidget {
  final VoidCallback onBack;

  const TimeUpOverlay({super.key, required this.onBack});

  Future<void> _continue(BuildContext context) async {
    final provider = context.read<AppProvider>();
    if (!await ParentGateDialog.showChallenge(context) || !context.mounted) return;
    final minutes = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        backgroundColor: KidColors.cardDark,
        title: const Text('How much more time?', style: TextStyle(color: Colors.white, fontSize: 18)),
        children: [
          for (final minutes in const [15, 30, 60])
            SimpleDialogOption(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              onPressed: () => Navigator.of(context).pop(minutes),
              child: Text('$minutes minutes', style: const TextStyle(color: Colors.white, fontSize: 16)),
            ),
        ],
      ),
    );
    if (minutes != null) await provider.allowMoreTime(Duration(minutes: minutes));
  }

  @override
  Widget build(BuildContext context) {
    final isBedtime = context.watch<AppProvider>().watchBlock == WatchBlock.bedtime;
    return Container(
      color: const Color(0xF20D1A33),
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 420),
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: KidColors.cardDark,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: KidColors.yellow.withValues(alpha: 0.5), width: 1.5),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    isBedtime ? Icons.bedtime_rounded : Icons.timer_off_rounded,
                    color: KidColors.yellow,
                    size: 56,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    isBedtime ? "It's bedtime" : "Time's up",
                    style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    isBedtime
                        ? 'Videos are sleeping now. Good night! A grown-up can allow more time.'
                        : "That's all the watching for today. A grown-up can allow more time.",
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white70, fontSize: 13.5, height: 1.4),
                  ),
                  const SizedBox(height: 24),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 14,
                    runSpacing: 10,
                    children: [
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white70,
                          side: const BorderSide(color: KidColors.borderDark),
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        ),
                        onPressed: onBack,
                        icon: const Icon(Icons.arrow_back_rounded, size: 18),
                        label: const Text('Back'),
                      ),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: KidColors.primary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                        ),
                        onPressed: () => _continue(context),
                        icon: const Icon(Icons.lock_open_rounded, size: 18),
                        label: const Text('Continue'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Small notice during the last minute, so the stop doesn't come as a surprise.
class LastMinutePill extends StatelessWidget {
  const LastMinutePill({super.key});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: IgnorePointer(
          child: Container(
            margin: const EdgeInsets.only(top: 12),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.75),
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.hourglass_bottom_rounded, color: KidColors.yellow, size: 16),
                SizedBox(width: 6),
                Text('1 minute left', style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
