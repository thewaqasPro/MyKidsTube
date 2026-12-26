import 'package:flutter/material.dart';
import '../utils/constants.dart';

/// Shared look of the parent area: grouped rows, one accent colour, colour only where it means something.
const dashAccent = KidColors.sky;

const dashTitleStyle = TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w500);
const dashHintStyle = TextStyle(color: KidColors.textMuted, fontSize: 12.5, height: 1.35);

const _rowPadding = EdgeInsets.symmetric(horizontal: 16, vertical: 4);

class DashCard extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;

  const DashCard({super.key, required this.child, this.onTap});

  @override
  Widget build(BuildContext context) => Material(
        color: const Color(0xFF1A1A1A),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: KidColors.borderSubtle),
        ),
        child: InkWell(onTap: onTap, child: child),
      );
}

/// A titled group of rows in one card.
class DashSection extends StatelessWidget {
  final String title;
  final Widget? action;
  final List<Widget> children;

  const DashSection({super.key, required this.title, required this.children, this.action});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 40,
              child: Row(
                children: [
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      title,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: KidColors.textMuted, fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (action != null) action!,
                ],
              ),
            ),
            DashCard(
              child: Column(
                children: [
                  for (final (i, child) in children.indexed) ...[
                    if (i > 0) const Divider(color: KidColors.borderDark, height: 1, indent: 16, endIndent: 16),
                    child,
                  ],
                ],
              ),
            ),
          ],
        ),
      );
}

class DashRow extends StatelessWidget {
  final IconData? icon;
  final String title;
  final String? subtitle;

  /// Short current value shown before the arrow.
  final String? value;

  /// Replaces the value and arrow.
  final Widget? trailing;
  final Color? color;
  final VoidCallback? onTap;

  const DashRow({
    super.key,
    this.icon,
    required this.title,
    this.subtitle,
    this.value,
    this.trailing,
    this.color,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) => ListTile(
        contentPadding: _rowPadding,
        horizontalTitleGap: 14,
        minLeadingWidth: 22,
        leading: icon == null ? null : Icon(icon, color: color ?? Colors.white70, size: 22),
        title: Text(title, style: dashTitleStyle.copyWith(color: color)),
        subtitle: subtitle == null ? null : Text(subtitle!, style: dashHintStyle),
        trailing: trailing ??
            (onTap == null && value == null
                ? null
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (value != null) Text(value!, style: const TextStyle(color: KidColors.textMuted, fontSize: 13)),
                      if (onTap != null) const Icon(Icons.chevron_right_rounded, color: KidColors.textTertiary, size: 22),
                    ],
                  )),
        onTap: onTap,
      );
}

class DashSwitch extends StatelessWidget {
  final IconData? icon;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final Color color;

  const DashSwitch({
    super.key,
    this.icon,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
    this.color = dashAccent,
  });

  @override
  Widget build(BuildContext context) => SwitchListTile(
        contentPadding: _rowPadding,
        horizontalTitleGap: 14,
        activeThumbColor: Colors.white,
        inactiveThumbColor: KidColors.textMuted,
        inactiveTrackColor: Colors.transparent,
        activeTrackColor: color,
        secondary: icon == null ? null : Icon(icon, color: Colors.white70, size: 22),
        title: Text(title, style: dashTitleStyle),
        subtitle: subtitle == null ? null : Text(subtitle!, style: dashHintStyle),
        value: value,
        onChanged: onChanged,
      );
}
