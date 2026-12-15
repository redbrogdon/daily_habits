import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../themes/design_tokens.dart';

/// Enumerates the 10 code-composed Daily Habits launcher icon directions
/// displayed for every theme preset in `/dev/design-system`.
enum LauncherIconConcept {
  /// Morning momentum arc paired with a crisp completion check.
  sunriseCheckRing(
    number: 1,
    title: 'Sunrise Check Ring',
    subtitle: 'Morning momentum arc with crisp completion tick.',
  ),

  /// 7-day calendar rhythm grid highlighting today's check-in.
  streakCalendarMark(
    number: 2,
    title: 'Streak Calendar Mark',
    subtitle: '7-day rhythm grid highlighting today.',
  ),

  /// Clean layered checklist rows with an active check badge.
  stackedRitualCards(
    number: 3,
    title: 'Stacked Ritual Cards',
    subtitle: 'Layered daily checklist rows with completed mark.',
  ),

  /// Organic leaf sprout formed around a rising check stem.
  botanicalSprout(
    number: 4,
    title: 'Botanical Sprout',
    subtitle: 'Growing twin-leaf emblem for steady daily care.',
  ),

  /// Rising sun half-disc with rays above a calm horizon line.
  daybreakHorizon(
    number: 5,
    title: 'Daybreak Horizon',
    subtitle: 'Fresh sunrise arc signaling each new day.',
  ),

  /// Balanced wellness emblem pairing morning sun and capsule pill.
  wellnessCapsule(
    number: 6,
    title: 'Wellness Capsule',
    subtitle: 'Balanced sun and medication cadence mark.',
  ),

  /// Three nested habit completion rings tracking daily progress.
  concentricRings(
    number: 7,
    title: 'Concentric Rings',
    subtitle: 'Nested daily progress arcs for multiple habits.',
  ),

  /// Geometric framed stamp with a bold check pip in the corner.
  editorialStamp(
    number: 8,
    title: 'Editorial Stamp',
    subtitle: 'Framed monogram seal with corner check pip.',
  ),

  /// Interlocking streak links representing unbroken consistency.
  streakChain(
    number: 9,
    title: 'Streak Chain',
    subtitle: 'Interlocking links celebrating unbroken streaks.',
  ),

  /// Reminder clock dial with perimeter ticks and a check hand.
  reminderDial(
    number: 10,
    title: 'Reminder Dial',
    subtitle: 'Timed daily dial with a bold check-in hand.',
  );

  const LauncherIconConcept({
    required this.number,
    required this.title,
    required this.subtitle,
  });

  /// 1-based catalog index shown beside the concept name.
  final int number;

  /// Short human-readable concept title.
  final String title;

  /// Concise one-line description of the visual metaphor.
  final String subtitle;
}

/// Responsive gallery displaying all 10 [LauncherIconConcept] marks styled with
/// the ambient [ThemeData] and [AppDesignTokens].
final class const LauncherIconConceptsGrid({super.key})
    extends StatelessWidget {
  /// Creates a [LauncherIconConceptsGrid].
  this;

  @override
  Widget build(BuildContext context) {
    final AppDesignTokens tokens = AppDesignTokens.of(context);

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double gap = tokens.spacingUnit * 1.75;
        final double tileWidth = constraints.maxWidth >= 520
            ? 156
            : math.max(128, (constraints.maxWidth - gap) / 2);

        return Wrap(
          spacing: gap,
          runSpacing: tokens.spacingUnit * 2,
          children: <Widget>[
            for (final LauncherIconConcept concept
                in LauncherIconConcept.values)
              _LauncherIconConceptTile(concept: concept, maxWidth: tileWidth),
          ],
        );
      },
    );
  }
}

final class const _LauncherIconConceptTile({
  required final LauncherIconConcept concept,
  required final double maxWidth,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppDesignTokens tokens = AppDesignTokens.of(context);
    final double iconRadius = tokens.radiusLg.clamp(0, 20).toDouble();
    final Color backdrop = _backdropFor(concept: concept, scheme: scheme);

    return SizedBox(
      width: maxWidth,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Semantics(
            label: '${concept.number}. ${concept.title} launcher icon concept',
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: backdrop,
                borderRadius: BorderRadius.circular(iconRadius),
                border: Border.all(
                  color: scheme.outline,
                  width: math.max(1.0, tokens.borderWidth),
                ),
              ),
              child: SizedBox(
                width: 76,
                height: 76,
                child: CustomPaint(
                  painter: _LauncherIconPainter(
                    concept: concept,
                    scheme: scheme,
                    tokens: tokens,
                  ),
                ),
              ),
            ),
          ),
          SizedBox(height: tokens.spacingUnit),
          Text(
            '${concept.number}. ${concept.title}',
            style: theme.textTheme.titleSmall,
          ),
          SizedBox(height: tokens.spacingUnit * 0.25),
          Text(
            concept.subtitle,
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Color _backdropFor({
    required LauncherIconConcept concept,
    required ColorScheme scheme,
  }) {
    return switch (concept) {
      LauncherIconConcept.sunriseCheckRing ||
      LauncherIconConcept.daybreakHorizon ||
      LauncherIconConcept.editorialStamp => scheme.primary,
      LauncherIconConcept.streakCalendarMark ||
      LauncherIconConcept.wellnessCapsule => scheme.surfaceContainerLowest,
      LauncherIconConcept.stackedRitualCards => scheme.primaryContainer,
      LauncherIconConcept.botanicalSprout => scheme.secondaryContainer,
      LauncherIconConcept.concentricRings => scheme.inverseSurface,
      LauncherIconConcept.streakChain => scheme.secondary,
      LauncherIconConcept.reminderDial => scheme.surfaceContainerLow,
    };
  }
}

final class _LauncherIconPainter extends CustomPainter {
  const _LauncherIconPainter({
    required this.concept,
    required this.scheme,
    required this.tokens,
  });

  final LauncherIconConcept concept;
  final ColorScheme scheme;
  final AppDesignTokens tokens;

  @override
  void paint(Canvas canvas, Size size) {
    switch (concept) {
      case LauncherIconConcept.sunriseCheckRing:
        _paintSunriseCheckRing(canvas, size);
      case LauncherIconConcept.streakCalendarMark:
        _paintStreakCalendar(canvas, size);
      case LauncherIconConcept.stackedRitualCards:
        _paintStackedRitualCards(canvas, size);
      case LauncherIconConcept.botanicalSprout:
        _paintBotanicalSprout(canvas, size);
      case LauncherIconConcept.daybreakHorizon:
        _paintDaybreakHorizon(canvas, size);
      case LauncherIconConcept.wellnessCapsule:
        _paintWellnessCapsule(canvas, size);
      case LauncherIconConcept.concentricRings:
        _paintConcentricRings(canvas, size);
      case LauncherIconConcept.editorialStamp:
        _paintEditorialStamp(canvas, size);
      case LauncherIconConcept.streakChain:
        _paintStreakChain(canvas, size);
      case LauncherIconConcept.reminderDial:
        _paintReminderDial(canvas, size);
    }
  }

  double get _stroke => math.max(2.8, tokens.borderWidth * 2.2);
  double get _smallRadius => tokens.radiusSm.clamp(0, 8).toDouble();

  void _paintSunriseCheckRing(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, size.height / 2);
    final double radius = size.width * 0.28;

    final Paint ringPaint = Paint()
      ..color = scheme.primaryContainer.withValues(alpha: 0.45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke;
    canvas.drawCircle(center, radius, ringPaint);

    final Paint arcPaint = Paint()
      ..color = scheme.onPrimary
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi * 0.85,
      math.pi * 1.45,
      false,
      arcPaint,
    );

    final Path checkPath = Path()
      ..moveTo(size.width * 0.37, size.height * 0.51)
      ..lineTo(size.width * 0.47, size.height * 0.61)
      ..lineTo(size.width * 0.65, size.height * 0.40);
    canvas.drawPath(checkPath, arcPaint);
  }

  void _paintStreakCalendar(Canvas canvas, Size size) {
    final Rect headerRect = Rect.fromLTWH(
      size.width * 0.16,
      size.height * 0.18,
      size.width * 0.68,
      size.height * 0.16,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(headerRect, Radius.circular(_smallRadius * 0.6)),
      Paint()..color = scheme.primary,
    );

    final Paint dotFilled = Paint()..color = scheme.secondary;
    final Paint dotEmpty = Paint()
      ..color = scheme.outline
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;

    for (int row = 0; row < 2; row++) {
      for (int col = 0; col < 4; col++) {
        final double cx = size.width * (0.24 + col * 0.173);
        final double cy = size.height * (0.50 + row * 0.21);
        final bool isToday = row == 1 && col == 3;
        final bool isDone = (row == 0) || (row == 1 && col < 2);
        if (isToday) {
          canvas.drawCircle(
            Offset(cx, cy),
            8.0,
            Paint()..color = scheme.primary,
          );
          final Path tick = Path()
            ..moveTo(cx - 3.2, cy + 0.4)
            ..lineTo(cx - 0.4, cy + 3.2)
            ..lineTo(cx + 3.6, cy - 2.8);
          canvas.drawPath(
            tick,
            Paint()
              ..color = scheme.onPrimary
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2
              ..strokeCap = StrokeCap.round
              ..strokeJoin = StrokeJoin.round,
          );
        } else if (isDone) {
          canvas.drawCircle(Offset(cx, cy), 5.0, dotFilled);
        } else {
          canvas.drawCircle(Offset(cx, cy), 4.5, dotEmpty);
        }
      }
    }
  }

  void _paintStackedRitualCards(Canvas canvas, Size size) {
    final double cardR = _smallRadius.clamp(1.0, 6.0);
    // Back stacked card outline for depth.
    final RRect backCard = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        size.width * 0.22,
        size.height * 0.16,
        size.width * 0.62,
        size.height * 0.56,
      ),
      Radius.circular(cardR),
    );
    canvas.drawRRect(
      backCard,
      Paint()..color = scheme.secondary.withValues(alpha: 0.35),
    );

    // Front card holding three daily habit rows.
    final RRect frontCard = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        size.width * 0.16,
        size.height * 0.24,
        size.width * 0.64,
        size.height * 0.60,
      ),
      Radius.circular(cardR),
    );
    canvas.drawRRect(frontCard, Paint()..color = scheme.surfaceContainerLowest);
    canvas.drawRRect(
      frontCard,
      Paint()
        ..color = scheme.outline
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );

    final Paint barDone = Paint()
      ..color = scheme.primary
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round;
    final Paint barTodo = Paint()
      ..color = scheme.outline
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round;

    for (int i = 0; i < 3; i++) {
      final double y = size.height * (0.39 + i * 0.155);
      final bool done = i < 2;
      if (done) {
        canvas.drawCircle(
          Offset(size.width * 0.28, y),
          4.5,
          Paint()..color = scheme.primary,
        );
      } else {
        canvas.drawCircle(
          Offset(size.width * 0.28, y),
          4.2,
          Paint()
            ..color = scheme.outline
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.8,
        );
      }
      canvas.drawLine(
        Offset(size.width * 0.39, y),
        Offset(size.width * (done ? 0.69 : 0.60), y),
        done ? barDone : barTodo,
      );
    }
  }

  void _paintBotanicalSprout(Canvas canvas, Size size) {
    final Paint stemPaint = Paint()
      ..color = scheme.primary
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke
      ..strokeCap = StrokeCap.round;

    // Ground arc.
    canvas.drawArc(
      Rect.fromCenter(
        center: Offset(size.width * 0.50, size.height * 0.80),
        width: size.width * 0.44,
        height: size.height * 0.16,
      ),
      math.pi,
      math.pi,
      false,
      stemPaint,
    );

    // Central stem.
    canvas.drawLine(
      Offset(size.width * 0.50, size.height * 0.72),
      Offset(size.width * 0.50, size.height * 0.42),
      stemPaint,
    );

    // Left leaf.
    final Path leftLeaf = Path()
      ..moveTo(size.width * 0.50, size.height * 0.56)
      ..quadraticBezierTo(
        size.width * 0.24,
        size.height * 0.54,
        size.width * 0.24,
        size.height * 0.32,
      )
      ..quadraticBezierTo(
        size.width * 0.46,
        size.height * 0.32,
        size.width * 0.50,
        size.height * 0.56,
      );
    canvas.drawPath(leftLeaf, Paint()..color = scheme.secondary);

    // Right leaf (larger focal leaf in primary).
    final Path rightLeaf = Path()
      ..moveTo(size.width * 0.50, size.height * 0.48)
      ..quadraticBezierTo(
        size.width * 0.54,
        size.height * 0.22,
        size.width * 0.78,
        size.height * 0.24,
      )
      ..quadraticBezierTo(
        size.width * 0.76,
        size.height * 0.50,
        size.width * 0.50,
        size.height * 0.48,
      );
    canvas.drawPath(rightLeaf, Paint()..color = scheme.primary);
  }

  void _paintDaybreakHorizon(Canvas canvas, Size size) {
    final double horizonY = size.height * 0.64;
    final Offset sunCenter = Offset(size.width * 0.50, horizonY);
    final double sunRadius = size.width * 0.20;

    // Rising sun half-disc.
    canvas.drawArc(
      Rect.fromCircle(center: sunCenter, radius: sunRadius),
      math.pi,
      math.pi,
      true,
      Paint()..color = scheme.primaryContainer,
    );

    final Paint rayPaint = Paint()
      ..color = scheme.onPrimary
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke * 0.9
      ..strokeCap = StrokeCap.round;

    // Five clean rays fanning across the upper sky.
    const List<double> angles = <double>[
      -math.pi * 0.85,
      -math.pi * 0.68,
      -math.pi * 0.50,
      -math.pi * 0.32,
      -math.pi * 0.15,
    ];
    for (final double angle in angles) {
      final Offset start = Offset(
        sunCenter.dx + math.cos(angle) * (sunRadius + 5),
        sunCenter.dy + math.sin(angle) * (sunRadius + 5),
      );
      final Offset end = Offset(
        sunCenter.dx + math.cos(angle) * (sunRadius + 13),
        sunCenter.dy + math.sin(angle) * (sunRadius + 13),
      );
      canvas.drawLine(start, end, rayPaint);
    }

    // Horizon line & subtle second rhythm bar.
    canvas.drawLine(
      Offset(size.width * 0.18, horizonY),
      Offset(size.width * 0.82, horizonY),
      rayPaint,
    );
    canvas.drawLine(
      Offset(size.width * 0.30, horizonY + 10),
      Offset(size.width * 0.70, horizonY + 10),
      Paint()
        ..color = scheme.onPrimary.withValues(alpha: 0.65)
        ..strokeWidth = _stroke * 0.75
        ..strokeCap = StrokeCap.round,
    );
  }

  void _paintWellnessCapsule(Canvas canvas, Size size) {
    final Offset center = Offset(size.width * 0.50, size.height * 0.50);
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-math.pi / 4);

    final double w = size.width * 0.56;
    final double h = size.height * 0.26;
    final double r = h / 2;

    // Left capsule half (primary).
    final RRect leftHalf = RRect.fromRectAndCorners(
      Rect.fromLTWH(-w / 2, -h / 2, w / 2, h),
      topLeft: Radius.circular(r),
      bottomLeft: Radius.circular(r),
    );
    canvas.drawRRect(leftHalf, Paint()..color = scheme.primary);

    // Right capsule half (secondary).
    final RRect rightHalf = RRect.fromRectAndCorners(
      Rect.fromLTWH(0, -h / 2, w / 2, h),
      topRight: Radius.circular(r),
      bottomRight: Radius.circular(r),
    );
    canvas.drawRRect(rightHalf, Paint()..color = scheme.secondary);

    // Crisp outer outline.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: w, height: h),
        Radius.circular(r),
      ),
      Paint()
        ..color = scheme.outline
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
    canvas.restore();

    // Small check spark in upper-right corner.
    final Offset badge = Offset(size.width * 0.74, size.height * 0.26);
    canvas.drawCircle(badge, 9, Paint()..color = scheme.primaryContainer);
    final Path tick = Path()
      ..moveTo(badge.dx - 3.5, badge.dy + 0.5)
      ..lineTo(badge.dx - 0.5, badge.dy + 3.5)
      ..lineTo(badge.dx + 4.0, badge.dy - 3.0);
    canvas.drawPath(
      tick,
      Paint()
        ..color = scheme.onPrimaryContainer
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  void _paintConcentricRings(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, size.height / 2);
    final List<(double, double, Color)> rings = <(double, double, Color)>[
      (size.width * 0.34, math.pi * 1.78, scheme.primaryContainer),
      (size.width * 0.24, math.pi * 1.40, scheme.secondaryContainer),
      (size.width * 0.14, math.pi * 1.15, scheme.onInverseSurface),
    ];

    for (final (double r, double sweep, Color color) in rings) {
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..color = scheme.onInverseSurface.withValues(alpha: 0.18)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.2,
      );
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: r),
        -math.pi / 2,
        sweep,
        false,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.2
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  void _paintEditorialStamp(Canvas canvas, Size size) {
    final double inset = size.width * 0.16;
    final RRect frame = RRect.fromRectAndRadius(
      Rect.fromLTRB(inset, inset, size.width - inset, size.height - inset),
      Radius.circular(_smallRadius),
    );
    canvas.drawRRect(
      frame,
      Paint()
        ..color = scheme.onPrimary
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(2.0, tokens.borderWidth * 1.5),
    );

    // Geometric "D" + vertical rhythm bar monogram.
    final Paint monoPaint = Paint()
      ..color = scheme.onPrimary
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final Path dPath = Path()
      ..moveTo(size.width * 0.30, size.height * 0.34)
      ..lineTo(size.width * 0.30, size.height * 0.66)
      ..lineTo(size.width * 0.42, size.height * 0.66)
      ..arcToPoint(
        Offset(size.width * 0.42, size.height * 0.34),
        radius: Radius.circular(size.height * 0.16),
        clockwise: false,
      )
      ..close();
    canvas.drawPath(dPath, monoPaint);

    // Corner check pip.
    final Offset pip = Offset(size.width * 0.68, size.height * 0.34);
    canvas.drawCircle(pip, 5.0, Paint()..color = scheme.primaryContainer);
    canvas.drawLine(
      Offset(size.width * 0.64, size.height * 0.52),
      Offset(size.width * 0.64, size.height * 0.66),
      monoPaint,
    );
  }

  void _paintStreakChain(Canvas canvas, Size size) {
    final Paint linkPaint = Paint()
      ..color = scheme.onSecondary
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke * 1.05
      ..strokeCap = StrokeCap.round;

    canvas.save();
    canvas.translate(size.width * 0.50, size.height * 0.50);
    canvas.rotate(-math.pi / 4);

    final RRect leftLink = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(-size.width * 0.12, 0),
        width: size.width * 0.34,
        height: size.height * 0.20,
      ),
      Radius.circular(size.height * 0.10),
    );
    final RRect rightLink = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(size.width * 0.12, 0),
        width: size.width * 0.34,
        height: size.height * 0.20,
      ),
      Radius.circular(size.height * 0.10),
    );

    canvas.drawRRect(leftLink, linkPaint);
    canvas.drawRRect(rightLink, linkPaint);

    // Highlight node where the streak links meet.
    canvas.drawCircle(
      Offset.zero,
      4.5,
      Paint()..color = scheme.primaryContainer,
    );
    canvas.restore();
  }

  void _paintReminderDial(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, size.height / 2);
    final double dialRadius = size.width * 0.34;

    canvas.drawCircle(
      center,
      dialRadius,
      Paint()
        ..color = scheme.outline
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );

    // Eight perimeter dial ticks.
    final Paint tickPaint = Paint()
      ..color = scheme.secondary
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i < 8; i++) {
      final double angle = i * (math.pi / 4);
      final Offset outer = Offset(
        center.dx + math.cos(angle) * (dialRadius - 2),
        center.dy + math.sin(angle) * (dialRadius - 2),
      );
      final Offset inner = Offset(
        center.dx + math.cos(angle) * (dialRadius - 6.5),
        center.dy + math.sin(angle) * (dialRadius - 6.5),
      );
      canvas.drawLine(inner, outer, tickPaint);
    }

    // Bold check-shaped hands anchored at center.
    final Path checkHands = Path()
      ..moveTo(center.dx - size.width * 0.11, center.dy - size.height * 0.02)
      ..lineTo(center.dx - size.width * 0.01, center.dy + size.height * 0.09)
      ..lineTo(center.dx + size.width * 0.16, center.dy - size.height * 0.12);
    canvas.drawPath(
      checkHands,
      Paint()
        ..color = scheme.primary
        ..style = PaintingStyle.stroke
        ..strokeWidth = _stroke * 1.05
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_LauncherIconPainter oldDelegate) {
    return oldDelegate.concept != concept ||
        oldDelegate.scheme != scheme ||
        oldDelegate.tokens != tokens;
  }
}
