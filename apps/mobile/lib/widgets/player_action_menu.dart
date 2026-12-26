import 'package:flutter/material.dart';
import '../utils/constants.dart';

/// One icon in a [PlayerActionMenu]. [label] is never drawn; it is announced by screen readers.
class PlayerAction {
  final String id;
  final String label;
  final IconData? icon;

  /// Drawn instead of [icon], e.g. the child's avatar.
  final Widget? child;
  final VoidCallback onTap;

  const PlayerAction({
    required this.id,
    required this.label,
    required this.onTap,
    this.icon,
    this.child,
  }) : assert(icon != null || child != null);
}

/// Icon-only player menu: a single round button that fans out into more round icons.
///
/// Icons open downwards in portrait and to the left in landscape, where height is scarce.
/// Meant to sit in the top-right corner of the player.
class PlayerActionMenu extends StatelessWidget {
  static const double buttonSize = 48;
  static const double _gap = 10;

  /// Prefix for widget keys, e.g. `player` -> `player_action_center_trigger`.
  final String keyPrefix;
  final bool isOpen;
  final VoidCallback onToggle;
  final List<PlayerAction> actions;

  const PlayerActionMenu({
    super.key,
    required this.keyPrefix,
    required this.isOpen,
    required this.onToggle,
    required this.actions,
  });

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final isLandscape = media.orientation == Orientation.landscape;

    final trigger = _RoundButton(
      key: Key('${keyPrefix}_action_center_trigger'),
      label: isOpen ? 'Close menu' : 'Open menu',
      highlighted: isOpen,
      onTap: onToggle,
      child: Icon(isOpen ? Icons.close_rounded : Icons.tune_rounded, color: Colors.white, size: 24),
    );
    if (!isOpen) return trigger;

    // Nearest icon to the trigger comes first in both layouts.
    final ordered = isLandscape ? actions.reversed.toList() : actions;
    final maxExtent = isLandscape
        ? media.size.width - media.padding.horizontal - buttonSize - _gap - 24
        : media.size.height - media.padding.vertical - buttonSize - _gap - 28;

    final icons = ConstrainedBox(
      key: Key('${keyPrefix}_action_center_panel'),
      constraints: isLandscape ? BoxConstraints(maxWidth: maxExtent) : BoxConstraints(maxHeight: maxExtent),
      child: SingleChildScrollView(
        scrollDirection: isLandscape ? Axis.horizontal : Axis.vertical,
        reverse: isLandscape,
        child: Flex(
          direction: isLandscape ? Axis.horizontal : Axis.vertical,
          mainAxisSize: MainAxisSize.min,
          spacing: _gap,
          children: [
            for (final (i, action) in ordered.indexed)
              _PopIn(
                order: isLandscape ? ordered.length - 1 - i : i,
                child: _RoundButton(
                  key: Key('${keyPrefix}_action_${action.id}'),
                  label: action.label,
                  onTap: action.onTap,
                  child: action.child ?? Icon(action.icon, color: Colors.white, size: 24),
                ),
              ),
          ],
        ),
      ),
    );

    return isLandscape
        ? Row(mainAxisSize: MainAxisSize.min, spacing: _gap, children: [icons, trigger])
        : Column(mainAxisSize: MainAxisSize.min, spacing: _gap, children: [trigger, icons]);
  }
}

class _RoundButton extends StatelessWidget {
  final String label;
  final bool highlighted;
  final VoidCallback onTap;
  final Widget child;

  const _RoundButton({
    super.key,
    required this.label,
    required this.onTap,
    required this.child,
    this.highlighted = false,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: highlighted ? KidColors.primary : Colors.black.withValues(alpha: 0.68),
        shape: const CircleBorder(side: BorderSide(color: Colors.white30)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox.square(
            dimension: PlayerActionMenu.buttonSize,
            child: Center(child: child),
          ),
        ),
      ),
    );
  }
}

/// Scales an icon in, each one slightly after the previous.
class _PopIn extends StatelessWidget {
  final int order;
  final Widget child;

  const _PopIn({required this.order, required this.child});

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.of(context).disableAnimations) return child;
    final total = 160 + order * 25;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval(order * 25 / total, 1, curve: Curves.easeOutBack),
      builder: (_, scale, child) => Transform.scale(scale: scale, child: child),
      child: child,
    );
  }
}
