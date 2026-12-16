import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ui/ui.dart';

/// Charts are hand-drawn with CustomPaint (no charting package). Thin
/// lines, rounded bars, lime for the most recent value, and a tooltip
/// on press.

/// Compact rounded bar chart of recent weigh-ins. The latest bar is lime;
/// press any bar to see its value.
class WeightBarChart extends StatefulWidget {
  const WeightBarChart({
    super.key,
    required this.values,
    this.labels,
    this.height = 96,
  });

  final List<double> values;
  final List<String>? labels;
  final double height;

  @override
  State<WeightBarChart> createState() => _WeightBarChartState();
}

class _WeightBarChartState extends State<WeightBarChart> {
  int? _active;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    final values = widget.values;
    if (values.isEmpty) {
      return SizedBox(
        height: widget.height,
        child: Center(
          child: Text(
            'Log a weigh-in to see your trend',
            style: t.bodySecondary,
          ),
        ),
      );
    }

    final maxV = values.reduce(math.max);
    final minV = values.reduce(math.min);
    final range = (maxV - minV).abs() < 0.6 ? 0.6 : (maxV - minV);
    final floor = minV - range * 0.35;
    final n = values.length;

    final summary = n == 1
        ? 'One weigh-in: ${values.first.toStringAsFixed(1)} kilograms'
        : 'Last $n weigh-ins, from ${values.first.toStringAsFixed(1)} to '
              '${values.last.toStringAsFixed(1)} kilograms';

    return Semantics(
      label: summary,
      container: true,
      child: ExcludeSemantics(
        child: SizedBox(
          height: widget.height + 28,
          child: LayoutBuilder(
            builder: (context, c) {
              const gap = Space.s8;
              final barW = ((c.maxWidth - gap * (n - 1)) / n).clamp(6.0, 28.0);
              final used = barW * n + gap * (n - 1);
              int? hit(Offset pos) {
                final x = pos.dx - (c.maxWidth - used) / 2;
                if (x < 0 || x > used) return null;
                return (x / (barW + gap)).floor().clamp(0, n - 1);
              }

              void select(Offset pos) {
                final i = hit(pos);
                if (i != _active) {
                  if (i != null) HapticFeedback.selectionClick();
                  setState(() => _active = i);
                }
              }

              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => select(d.localPosition),
                onTapUp: (_) => setState(() => _active = null),
                onTapCancel: () => setState(() => _active = null),
                onHorizontalDragUpdate: (d) => select(d.localPosition),
                onHorizontalDragEnd: (_) => setState(() => _active = null),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      top: 28,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          for (var i = 0; i < n; i++) ...[
                            TweenAnimationBuilder<double>(
                              tween: Tween(
                                begin: 0,
                                end: n == 1
                                    ? 0.6
                                    : ((values[i] - floor) / (maxV - floor))
                                          .clamp(0.15, 1.0),
                              ),
                              duration: Motion.of(
                                context,
                                Motion.ring +
                                    Motion.stagger *
                                        math.min(i, Motion.maxStaggered),
                              ),
                              curve: Motion.springSoft,
                              builder: (context, v, _) => AnimatedContainer(
                                duration: Motion.of(context, Motion.short),
                                width: barW,
                                height: math.max(4, widget.height * v),
                                decoration: BoxDecoration(
                                  color: i == n - 1
                                      ? p.accent
                                      : (_active == i
                                            ? p.textTertiary
                                            : p.surfaceMuted),
                                  borderRadius: BorderRadius.circular(barW / 2),
                                ),
                              ),
                            ),
                            if (i != n - 1) const SizedBox(width: gap),
                          ],
                        ],
                      ),
                    ),
                    if (_active != null)
                      Positioned(
                        top: 0,
                        left:
                            ((c.maxWidth - used) / 2 +
                                    _active! * (barW + gap) +
                                    barW / 2 -
                                    40)
                                .clamp(0.0, c.maxWidth - 80),
                        width: 80,
                        child: _Bubble(
                          text:
                              '${values[_active!].toStringAsFixed(1)} kg'
                              '${widget.labels != null ? ' · ${widget.labels![_active!]}' : ''}',
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: Space.s12,
          vertical: Space.s4,
        ),
        decoration: ShapeDecoration(
          color: p.isDark ? p.surfaceElevated : p.ink,
          shape: const StadiumBorder(),
        ),
        child: Text(
          text,
          maxLines: 1,
          style: context.type.caption.copyWith(
            color: p.isDark ? p.textPrimary : p.onInk,
            fontFeatures: AppType.tabular,
          ),
        ),
      ),
    );
  }
}

/// Thin weight-over-time line with a soft lime area fill. Press and drag
/// to read any point.
class WeightLineChart extends StatefulWidget {
  const WeightLineChart({
    super.key,
    required this.values,
    this.labels,
    this.height = 180,
  });

  final List<double> values;
  final List<String>? labels;
  final double height;

  @override
  State<WeightLineChart> createState() => _WeightLineChartState();
}

class _WeightLineChartState extends State<WeightLineChart> {
  int? _active;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    final values = widget.values;
    if (values.length < 2) {
      return SizedBox(
        height: widget.height,
        child: Center(
          child: Text(
            values.isEmpty
                ? 'No weigh-ins recorded yet'
                : 'Log another weigh-in to draw your trend',
            style: t.bodySecondary,
          ),
        ),
      );
    }

    return Semantics(
      container: true,
      label:
          'Weight trend over ${values.length} weigh-ins, from '
          '${values.first.toStringAsFixed(1)} to ${values.last.toStringAsFixed(1)} kilograms',
      child: ExcludeSemantics(
        child: SizedBox(
          height: widget.height,
          width: double.infinity,
          child: LayoutBuilder(
            builder: (context, c) {
              void select(Offset pos) {
                final i = ((pos.dx / c.maxWidth) * (values.length - 1))
                    .round()
                    .clamp(0, values.length - 1);
                if (i != _active) {
                  HapticFeedback.selectionClick();
                  setState(() => _active = i);
                }
              }

              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => select(d.localPosition),
                onTapUp: (_) => setState(() => _active = null),
                onHorizontalDragUpdate: (d) => select(d.localPosition),
                onHorizontalDragEnd: (_) => setState(() => _active = null),
                onTapCancel: () => setState(() => _active = null),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: Motion.of(
                    context,
                    const Duration(milliseconds: 800),
                  ),
                  curve: Curves.easeOutCubic,
                  builder: (context, reveal, _) => CustomPaint(
                    size: Size(c.maxWidth, widget.height),
                    painter: _LinePainter(
                      values: values,
                      reveal: reveal,
                      line: p.ink,
                      fill: p.accent,
                      dotRing: p.surface,
                      active: _active,
                      bubble: p.isDark ? p.surfaceElevated : p.ink,
                      bubbleText:
                          (p.isDark
                                  ? t.caption.copyWith(color: p.textPrimary)
                                  : t.caption.copyWith(color: p.onInk))
                              .copyWith(fontFeatures: AppType.tabular),
                      label: _active == null
                          ? null
                          : '${values[_active!].toStringAsFixed(1)} kg'
                                '${widget.labels != null ? ' · ${widget.labels![_active!]}' : ''}',
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _LinePainter extends CustomPainter {
  _LinePainter({
    required this.values,
    required this.reveal,
    required this.line,
    required this.fill,
    required this.dotRing,
    required this.bubble,
    required this.bubbleText,
    this.active,
    this.label,
  });

  final List<double> values;
  final double reveal;
  final Color line;
  final Color fill;
  final Color dotRing;
  final Color bubble;
  final TextStyle bubbleText;
  final int? active;
  final String? label;

  @override
  void paint(Canvas canvas, Size size) {
    final maxV = values.reduce(math.max);
    final minV = values.reduce(math.min);
    final span = (maxV - minV).abs() < 0.5 ? 0.5 : (maxV - minV);
    final top = maxV + span * 0.45;
    final bottom = minV - span * 0.25;
    const inset = 6.0;

    Offset at(int i) => Offset(
      inset + (size.width - inset * 2) * (i / (values.length - 1)),
      size.height * ((top - values[i]) / (top - bottom)),
    );

    final pts = [for (var i = 0; i < values.length; i++) at(i)];
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 0; i < pts.length - 1; i++) {
      final a = pts[i], b = pts[i + 1];
      final dx = (b.dx - a.dx) / 2;
      path.cubicTo(a.dx + dx, a.dy, b.dx - dx, b.dy, b.dx, b.dy);
    }

    final area = Path.from(path)
      ..lineTo(pts.last.dx, size.height)
      ..lineTo(pts.first.dx, size.height)
      ..close();
    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            fill.withValues(alpha: 0.55 * reveal),
            fill.withValues(alpha: 0),
          ],
        ).createShader(Offset.zero & size),
    );

    final stroke = Paint()
      ..color = line
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final m in path.computeMetrics()) {
      canvas.drawPath(m.extractPath(0, m.length * reveal), stroke);
    }

    // Only the latest point (and the pressed one) get a dot.
    void dot(Offset o, double r) {
      canvas.drawCircle(o, r + 2.5, Paint()..color = dotRing);
      canvas.drawCircle(o, r, Paint()..color = line);
    }

    if (reveal >= 1) dot(pts.last, 4);
    if (active != null && label != null) {
      final o = pts[active!];
      canvas.drawLine(
        Offset(o.dx, 0),
        Offset(o.dx, size.height),
        Paint()
          ..color = line.withValues(alpha: 0.15)
          ..strokeWidth = 1,
      );
      dot(o, 4.5);
      final tp = TextPainter(
        text: TextSpan(text: label, style: bubbleText),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      final w = tp.width + 20, h = tp.height + 8;
      final left = (o.dx - w / 2).clamp(0.0, size.width - w);
      final topY = math.max(0.0, o.dy - h - 14);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(left, topY, w, h),
          Radius.circular(h / 2),
        ),
        Paint()..color = bubble,
      );
      tp.paint(canvas, Offset(left + 10, topY + 4));
    }
  }

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.reveal != reveal ||
      old.active != active ||
      old.line != line ||
      old.values.length != values.length ||
      !_eq(old.values, values);

  static bool _eq(List<double> a, List<double> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// Seven rounded bars of daily calories with a thin goal line. Today is
/// lime; press a bar for its value.
class WeekCaloriesChart extends StatefulWidget {
  const WeekCaloriesChart({
    super.key,
    required this.values,
    required this.labels,
    required this.goal,
    this.height = 132,
  });

  final List<int> values;
  final List<String> labels;
  final int goal;
  final double height;

  @override
  State<WeekCaloriesChart> createState() => _WeekCaloriesChartState();
}

class _WeekCaloriesChartState extends State<WeekCaloriesChart> {
  int? _active;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = context.type;
    final n = widget.values.length;
    final top = math.max(
      widget.goal * 1.15,
      widget.values.fold<int>(0, math.max).toDouble(),
    );
    final goalFrac = top <= 0 ? 0.0 : widget.goal / top;
    final labelH =
        t.caption.fontSize! * MediaQuery.textScalerOf(context).scale(1) +
        Space.s12;

    return Semantics(
      container: true,
      label:
          'Calories over the last $n days: '
          '${[for (var i = 0; i < n; i++) '${widget.labels[i]} ${widget.values[i]}'].join(', ')}. '
          'Goal ${widget.goal} kilocalories.',
      child: ExcludeSemantics(
        child: SizedBox(
          height: widget.height + labelH + 28,
          child: LayoutBuilder(
            builder: (context, c) {
              final slot = c.maxWidth / n;
              final barW = (slot * 0.5).clamp(8.0, 26.0);
              void select(Offset pos) {
                final i = (pos.dx / slot).floor().clamp(0, n - 1);
                if (i != _active) {
                  HapticFeedback.selectionClick();
                  setState(() => _active = i);
                }
              }

              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => select(d.localPosition),
                onTapUp: (_) => setState(() => _active = null),
                onTapCancel: () => setState(() => _active = null),
                onHorizontalDragUpdate: (d) => select(d.localPosition),
                onHorizontalDragEnd: (_) => setState(() => _active = null),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    // goal line
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 28 + widget.height * (1 - goalFrac),
                      child: Container(height: 1, color: p.hairline),
                    ),
                    Positioned.fill(
                      top: 28,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          for (var i = 0; i < n; i++)
                            SizedBox(
                              width: slot,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  TweenAnimationBuilder<double>(
                                    tween: Tween(
                                      begin: 0,
                                      end: top <= 0
                                          ? 0
                                          : widget.values[i] / top,
                                    ),
                                    duration: Motion.of(
                                      context,
                                      Motion.ring +
                                          Motion.stagger *
                                              math.min(i, Motion.maxStaggered),
                                    ),
                                    curve: Motion.springSoft,
                                    builder: (context, v, _) => Container(
                                      width: barW,
                                      height: math.max(
                                        barW,
                                        widget.height * v.clamp(0.0, 1.0),
                                      ),
                                      decoration: BoxDecoration(
                                        color: i == n - 1
                                            ? p.accent
                                            : (_active == i
                                                  ? p.textTertiary
                                                  : p.surfaceMuted),
                                        borderRadius: BorderRadius.circular(
                                          barW / 2,
                                        ),
                                      ),
                                    ),
                                  ),
                                  SizedBox(
                                    height: labelH,
                                    child: Center(
                                      child: Text(
                                        widget.labels[i],
                                        style: t.caption.copyWith(
                                          color: i == n - 1
                                              ? p.textPrimary
                                              : p.textTertiary,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (_active != null)
                      Positioned(
                        top: 0,
                        left: (slot * _active! + slot / 2 - 50).clamp(
                          0.0,
                          c.maxWidth - 100,
                        ),
                        width: 100,
                        child: _Bubble(text: '${widget.values[_active!]} kcal'),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
