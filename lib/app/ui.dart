/// Shared components of the "Field Precision" design system (docs/phase4/design_system_proposal.md).
/// Screens use these instead of drawing their own headers, tags, rows and states.
library;

import 'package:flutter/material.dart';

import 'theme.dart';

/// Small uppercase group label ("PROJECTS", "ACTIVE NOW").
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing, this.padding = const EdgeInsets.fromLTRB(4, Space.xl, 4, Space.s)});
  final String text;
  final Widget? trailing;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Padding(
        padding: padding,
        child: Row(children: [
          Expanded(child: Text(text.toUpperCase(), style: Theme.of(context).textTheme.labelSmall)),
          ?trailing,
        ]),
      );
}

/// Flat panel: surface, 1 px border, 10 px radius. Children are separated by hairlines when [divided].
class Panel extends StatelessWidget {
  const Panel({super.key, required this.children, this.divided = true, this.padding = EdgeInsets.zero, this.onTap});
  final List<Widget> children;
  final bool divided;
  final EdgeInsets padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = WanoColors.of(context);
    final body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (var i = 0; i < children.length; i++) ...[
        if (divided && i > 0) Divider(height: 1, indent: Space.l, color: c.border),
        children[i],
      ],
    ]);
    return Material(
      color: c.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Tok.r), side: BorderSide(color: c.border)),
      child: onTap == null ? Padding(padding: padding, child: body) : InkWell(onTap: onTap, child: Padding(padding: padding, child: body)),
    );
  }
}

/// Title, optional subtitle and one trailing action at the top of a sheet or page section.
class SheetHeader extends StatelessWidget {
  const SheetHeader({super.key, required this.title, this.subtitle, this.trailing, this.leading});
  final String title;
  final String? subtitle;
  final Widget? trailing, leading;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.m),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (leading != null) Padding(padding: const EdgeInsets.only(right: Space.m, top: 2), child: leading),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: t.titleLarge),
            if (subtitle != null && subtitle!.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(subtitle!, style: t.bodySmall?.copyWith(color: WanoColors.of(context).muted)),
            ],
          ]),
        ),
        ?trailing,
      ]),
    );
  }
}

/// Small outlined tag: data kind, online/offline, member…
class Tag extends StatelessWidget {
  const Tag(this.text, {super.key, this.color, this.filled = false, this.icon});
  final String text;
  final Color? color;
  final bool filled;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = color ?? WanoColors.of(context).muted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: filled ? c.withValues(alpha: 0.12) : null,
        border: Border.all(color: c.withValues(alpha: filled ? 0 : 0.45)),
        borderRadius: BorderRadius.circular(Tok.rSmall - 2),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) Padding(padding: const EdgeInsets.only(right: 3), child: Icon(icon, size: 11, color: c)),
        Text(text, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: c, letterSpacing: 0.2, height: 1.3)),
      ]),
    );
  }
}

/// Label / value row for metadata and reports. The label column has a fixed width so values line up.
class MetaRow extends StatelessWidget {
  const MetaRow(this.label, this.value, {super.key, this.labelWidth = 112, this.valueStyle});
  final String label, value;
  final double labelWidth;
  final TextStyle? valueStyle;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: labelWidth, child: Text(label, style: t.bodySmall?.copyWith(color: WanoColors.of(context).muted))),
        const SizedBox(width: Space.s),
        Expanded(child: SelectableText(value, style: valueStyle ?? t.bodyMedium)),
      ]),
    );
  }
}

/// A statistic: big tabular number, unit, caption underneath. [missing] shows a dash and the reason
/// (never a zero for data that did not arrive).
class StatValue extends StatelessWidget {
  const StatValue({super.key, required this.value, this.unit = '', required this.caption, this.color, this.missing});
  final String value, unit, caption;
  final Color? color;
  final String? missing;

  @override
  Widget build(BuildContext context) {
    final c = WanoColors.of(context);
    final t = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text.rich(
        TextSpan(children: [
          TextSpan(text: missing != null ? '–' : value),
          if (missing == null && unit.isNotEmpty) TextSpan(text: ' $unit', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: c.muted)),
        ]),
        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, fontFeatures: kTabular, color: missing != null ? c.muted : (color ?? c.text), height: 1.2),
      ),
      const SizedBox(height: 2),
      Text(missing ?? caption, style: t.bodySmall?.copyWith(fontSize: 12, color: c.muted)),
    ]);
  }
}

enum StateKind { empty, loading, offline, error }

/// Empty, loading, offline and error states, drawn the same way everywhere.
class StateMessage extends StatelessWidget {
  const StateMessage({super.key, required this.kind, required this.title, this.message, this.action, this.compact = false});
  final StateKind kind;
  final String title;
  final String? message;
  final Widget? action;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = WanoColors.of(context);
    final t = Theme.of(context).textTheme;
    final (IconData icon, Color color) = switch (kind) {
      StateKind.empty => (Icons.inbox_outlined, c.muted),
      StateKind.loading => (Icons.hourglass_empty, c.accent),
      StateKind.offline => (Icons.cloud_off_outlined, c.warning),
      StateKind.error => (Icons.error_outline, c.danger),
    };
    final mark = kind == StateKind.loading
        ? SizedBox(width: compact ? 18 : 28, height: compact ? 18 : 28, child: const CircularProgressIndicator(strokeWidth: 2.2))
        : Container(
            padding: EdgeInsets.all(compact ? 6 : 12),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(Tok.r)),
            child: Icon(icon, color: color, size: compact ? 18 : 26),
          );
    if (compact) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.s),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          mark,
          const SizedBox(width: Space.m),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
              if (message != null) Text(message!, style: t.bodySmall?.copyWith(color: c.muted)),
              if (action != null) Padding(padding: const EdgeInsets.only(top: Space.xs), child: action),
            ]),
          ),
        ]),
      );
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Space.xxl),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          mark,
          const SizedBox(height: Space.l),
          Text(title, style: t.titleMedium, textAlign: TextAlign.center),
          if (message != null) ...[
            const SizedBox(height: Space.s),
            Text(message!, style: t.bodySmall?.copyWith(color: c.muted), textAlign: TextAlign.center),
          ],
          if (action != null) ...[const SizedBox(height: Space.l), action!],
        ]),
      ),
    );
  }
}

/// Small bar chart (no dependency): one bar per value, labels under the first and last bar, the value
/// above the highest bar.
class MiniBarChart extends StatelessWidget {
  const MiniBarChart({super.key, required this.values, required this.labels, required this.color, this.height = 72});
  final List<int> values;
  final List<String> labels; // same length as values; shown for first, last and every n-th
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    final c = WanoColors.of(context);
    final max = values.isEmpty ? 0 : values.reduce((a, b) => a > b ? a : b);
    final every = (values.length / 4).ceil().clamp(1, 1000);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(
        height: height,
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (final v in values)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 1.5),
                child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                  if (v == max && max > 0)
                    Text('$v', style: TextStyle(fontSize: 10, fontFeatures: kTabular, color: c.text2, fontWeight: FontWeight.w600)),
                  Container(
                    height: max == 0 ? 1 : (v / max * (height - 16)).clamp(v > 0 ? 2.0 : 1.0, height),
                    decoration: BoxDecoration(
                      color: v > 0 ? color : c.border,
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(2)),
                    ),
                  ),
                ]),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 4),
      Row(children: [
        for (var i = 0; i < values.length; i++)
          Expanded(
            child: Text(i == 0 || i == values.length - 1 || i % every == 0 ? labels[i] : '',
                textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.visible, style: TextStyle(fontSize: 9.5, color: c.muted)),
          ),
      ]),
    ]);
  }
}

/// One cell of a floating map control group.
class MapControl {
  const MapControl({required this.icon, required this.tooltip, required this.onPressed, this.active = false});
  final Widget icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool active;
}

/// Floating group of map controls: one surface, hairline separators, 44 px cells (Mapbox / Apple Maps
/// style), so related buttons read as one control instead of a column of circles.
class MapControlGroup extends StatelessWidget {
  const MapControlGroup(this.controls, {super.key});
  final List<MapControl> controls;

  @override
  Widget build(BuildContext context) {
    final c = WanoColors.of(context);
    final s = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: Space.s),
      child: Material(
        color: c.surface,
        elevation: 2,
        shadowColor: Colors.black.withValues(alpha: 0.35),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Tok.r), side: BorderSide(color: c.border)),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < controls.length; i++) ...[
            if (i > 0) SizedBox(width: 28, child: Divider(height: 1, color: c.border)),
            Tooltip(
              message: controls[i].tooltip,
              child: InkWell(
                onTap: controls[i].onPressed,
                child: Ink(
                  width: 44,
                  height: 44,
                  color: controls[i].active ? s.primaryContainer : null,
                  child: Center(
                    child: IconTheme(
                      data: IconThemeData(color: controls[i].active ? s.onPrimaryContainer : c.text, size: 21),
                      child: Semantics(label: controls[i].tooltip, button: true, child: controls[i].icon),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ]),
      ),
    );
  }
}
