import 'dart:math';
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

class ListeningStreakHeatmap extends StatefulWidget {
  final Map<String, dynamic> dailyPlays;
  final int streakDays;
  final int totalPlays;

  const ListeningStreakHeatmap({
    super.key,
    required this.dailyPlays,
    required this.streakDays,
    this.totalPlays = 0,
  });

  @override
  State<ListeningStreakHeatmap> createState() => _ListeningStreakHeatmapState();
}

class _ListeningStreakHeatmapState extends State<ListeningStreakHeatmap> {
  final ScrollController _allMonthsScrollController = ScrollController();

  DateTime? _selectedDate;
  int? _selectedCount;
  bool _waveMode = true;

  static const _monthNames = [
    '', 'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  // Tiny cell dimensions
  static const double _allMonthsCellSize = 10.0;
  static const double _allMonthsCellSpacing = 2.5;

  @override
  void initState() {
    super.initState();
    _scrollToEnd();
  }

  @override
  void dispose() {
    _allMonthsScrollController.dispose();
    super.dispose();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_allMonthsScrollController.hasClients) {
        _allMonthsScrollController.jumpTo(_allMonthsScrollController.position.maxScrollExtent);
      }
    });
  }

  String _formatKey(DateTime d) {
    return '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
  }

  String _formatFriendlyDate(DateTime d) {
    const fullWeekdays = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
    final weekdayName = fullWeekdays[d.weekday % 7];
    final monthName = _monthNames[d.month];
    return '$weekdayName, $monthName ${d.day}';
  }

  int _countFor(DateTime d) {
    final key = _formatKey(d);
    final val = widget.dailyPlays[key];
    if (val is num) return val.toInt();
    return 0;
  }

  Color _cellColor(int count) {
    if (count <= 0) return const Color(0xFF1B1B20);
    if (count <= 2) return AppColors.accent.withValues(alpha: 0.28);
    if (count <= 5) return AppColors.accent.withValues(alpha: 0.52);
    if (count <= 9) return AppColors.accent.withValues(alpha: 0.78);
    return AppColors.accent;
  }

  Border _cellBorder(int count, bool isSelected, {bool isToday = false}) {
    if (isSelected) {
      return Border.all(color: Colors.white, width: 1.4);
    }
    if (isToday) {
      return Border.all(color: AppColors.accent, width: 1.4);
    }
    if (count <= 0) {
      return Border.all(color: Colors.white.withValues(alpha: 0.08), width: 0.8);
    }
    if (count >= 10) {
      return Border.all(color: Colors.white.withValues(alpha: 0.7), width: 0.8);
    }
    return Border.all(color: AppColors.accent.withValues(alpha: 0.4), width: 0.8);
  }

  List<BoxShadow>? _cellShadow(int count) {
    if (count >= 10) {
      return [
        BoxShadow(
          color: AppColors.accent.withValues(alpha: 0.5),
          blurRadius: 4,
          spreadRadius: 0.3,
        ),
      ];
    }
    return null;
  }

  bool _isToday(DateTime d) {
    final now = DateTime.now();
    return d.year == now.year && d.month == now.month && d.day == now.day;
  }

  @override
  Widget build(BuildContext context) {
    context.palette;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    final currentSunday = today.subtract(Duration(days: today.weekday % 7));
    final startSunday = currentSunday.subtract(const Duration(days: 51 * 7));

    // Annual total
    int annualTotal = 0;
    for (int w = 0; w < 52; w++) {
      for (int r = 0; r < 7; r++) {
        final d = startSunday.add(Duration(days: w * 7 + r));
        if (!d.isAfter(today)) {
          annualTotal += _countFor(d);
        }
      }
    }
    if (annualTotal == 0 && widget.totalPlays > 0) {
      annualTotal = widget.totalPlays;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        // Calculate how many months to display based on:
        // 1. User streak (at least cover streak span)
        // 2. Display width (fit past months to left)
        const monthCardWidth = 202.0;
        final fitByWidth = (constraints.maxWidth / monthCardWidth).floor().clamp(1, 12);
        final fitByStreak = max(1, (widget.streakDays / 28).ceil() + 1);
        final monthsCount = max(fitByWidth, fitByStreak).clamp(1, 12);

        // Generate list of months: oldest month on the left -> current month on the right
        final List<DateTime> monthsList = [];
        for (int i = monthsCount - 1; i >= 0; i--) {
          monthsList.add(DateTime(now.year, now.month - i, 1));
        }

        return Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.divider),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Sleek compact header row
              _buildCompactHeader(monthsCount),
              const SizedBox(height: 8),

              // Feedback banner when day is tapped
              if (_selectedDate != null) ...[
                _buildSelectedDayBanner(),
                const SizedBox(height: 8),
              ],

              // Annual activity view: toggleable between Rhythm Wave & Pulse Grid.
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 240),
                child: _waveMode
                    ? _buildRhythmWaveView(today)
                    : _buildAllMonthsView(startSunday, today),
              ),

              const SizedBox(height: 8),
              Divider(color: AppColors.divider, height: 1),
              const SizedBox(height: 6),

              // Tiny Footer
              _buildCompactFooter(annualTotal, 12),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCompactHeader(int monthsCount) {
    return Row(
      children: [
        Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            color: AppColors.accent.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(7),
          ),
          child: Icon(
            Icons.calendar_month_rounded,
            color: AppColors.accent,
            size: 14,
          ),
        ),
        const SizedBox(width: 8),
        Text(
          'Listening Activity',
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.2,
          ),
        ),
        const Spacer(),
        Container(
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: AppColors.surfaceElevated,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.divider),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _modeChip('Wave', _waveMode, () {
                if (!_waveMode) setState(() => _waveMode = true);
              }),
              _modeChip('Grid', !_waveMode, () {
                if (_waveMode) setState(() => _waveMode = false);
              }),
            ],
          ),
        ),
      ],
    );
  }

  Widget _modeChip(String label, bool active, VoidCallback onTap) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration: BoxDecoration(
          color: active
              ? AppColors.accent.withValues(alpha: 0.2)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? AppColors.accent : AppColors.muted,
          ),
        ),
      ),
    );
  }

  Widget _buildRhythmWaveView(DateTime today) {
    const daysCount = 30;
    final days = List<DateTime>.generate(
      daysCount,
      (i) => today.subtract(Duration(days: daysCount - 1 - i)),
    );
    final counts = days.map(_countFor).toList();
    final maxCount = counts.fold<int>(1, (a, b) => max(a, b));
    final selectedIdx = _selectedDate == null
        ? null
        : days.indexWhere(
            (d) =>
                d.year == _selectedDate!.year &&
                d.month == _selectedDate!.month &&
                d.day == _selectedDate!.day,
          );

    return Column(
      key: const ValueKey('rhythm_wave'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 86,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              void selectAt(double dx) {
                if (width <= 0) return;
                final idx = ((dx / width) * (daysCount - 1))
                    .round()
                    .clamp(0, daysCount - 1);
                setState(() {
                  _selectedDate = days[idx];
                  _selectedCount = counts[idx];
                });
              }

              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => selectAt(d.localPosition.dx),
                onHorizontalDragUpdate: (d) => selectAt(d.localPosition.dx),
                child: CustomPaint(
                  size: Size(width, 86),
                  painter: _RhythmWavePainter(
                    counts: counts,
                    maxCount: maxCount,
                    accent: AppColors.accent,
                    selectedIndex:
                        selectedIdx != null && selectedIdx >= 0
                            ? selectedIdx
                            : null,
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              _formatFriendlyDate(days.first),
              style: TextStyle(color: AppColors.muted, fontSize: 9.5),
            ),
            Text(
              'Last 30 days rhythm · Tap or scrub',
              style: TextStyle(
                color: AppColors.muted.withValues(alpha: 0.8),
                fontSize: 9.5,
                fontWeight: FontWeight.w500,
              ),
            ),
            Text(
              'Today',
              style: TextStyle(
                color: AppColors.accent,
                fontSize: 9.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildSelectedDayBanner() {
    final count = _selectedCount ?? 0;
    final friendly = _formatFriendlyDate(_selectedDate!);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: count > 0 ? AppColors.accent.withValues(alpha: 0.3) : Colors.white10,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: _cellColor(count),
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            '$friendly: ',
            style: TextStyle(
              color: AppColors.muted,
              fontSize: 11,
              fontWeight: FontWeight.w500,
            ),
          ),
          Text(
            count == 0 ? '0 plays' : '$count plays',
            style: TextStyle(
              color: count > 0 ? AppColors.accent : Colors.white70,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // ALL MONTHS VIEW (Tiny Full Year)
  // ==========================================

  Widget _buildAllMonthsView(DateTime startSunday, DateTime today) {
    return SingleChildScrollView(
      controller: _allMonthsScrollController,
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Left row labels (M, W, F)
            _buildDayLabels(),
            const SizedBox(width: 6),

            // Weeks grid with month header
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildMonthHeader(startSunday),
                const SizedBox(height: 3),
                _buildWeeksGrid(startSunday, today),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDayLabels() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        const SizedBox(height: 15),
        for (int r = 0; r < 7; r++)
          SizedBox(
            height: _allMonthsCellSize + _allMonthsCellSpacing,
            child: Align(
              alignment: Alignment.centerRight,
              child: Text(
                r == 1 ? 'M' : r == 3 ? 'W' : r == 5 ? 'F' : '',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.4),
                  fontSize: 8.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildMonthHeader(DateTime startSunday) {
    final List<Widget> headers = [];
    int lastMonth = -1;
    int weeksSinceLastMonth = 99;

    for (int w = 0; w < 52; w++) {
      final weekSunday = startSunday.add(Duration(days: w * 7));
      final month = weekSunday.month;
      final isNewMonth = month != lastMonth && weeksSinceLastMonth >= 3;

      if (isNewMonth) {
        lastMonth = month;
        weeksSinceLastMonth = 0;
        headers.add(
          SizedBox(
            width: _allMonthsCellSize + _allMonthsCellSpacing,
            child: Text(
              _monthNames[month],
              overflow: TextOverflow.visible,
              softWrap: false,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.6),
                fontSize: 8.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        );
      } else {
        weeksSinceLastMonth++;
        headers.add(
          const SizedBox(width: _allMonthsCellSize + _allMonthsCellSpacing),
        );
      }
    }

    return SizedBox(
      height: 14,
      child: Row(children: headers),
    );
  }

  Widget _buildWeeksGrid(DateTime startSunday, DateTime today) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (int w = 0; w < 52; w++)
          Padding(
            padding: const EdgeInsets.only(right: _allMonthsCellSpacing),
            child: Column(
              children: [
                for (int r = 0; r < 7; r++) ...[
                  _buildAllMonthsDayCell(startSunday, w, r, today),
                  if (r < 6) const SizedBox(height: _allMonthsCellSpacing),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildAllMonthsDayCell(
    DateTime startSunday,
    int weekIndex,
    int rowIndex,
    DateTime today,
  ) {
    final date = startSunday.add(Duration(days: weekIndex * 7 + rowIndex));
    final isFuture = date.isAfter(today);

    if (isFuture) {
      return const SizedBox(
        width: _allMonthsCellSize,
        height: _allMonthsCellSize,
      );
    }

    final count = _countFor(date);
    final isTodayDate = _isToday(date);
    final isSelected = _selectedDate != null &&
        _selectedDate!.year == date.year &&
        _selectedDate!.month == date.month &&
        _selectedDate!.day == date.day;
    final friendly = _formatFriendlyDate(date);
    final tooltipText = count == 0
        ? '0 plays on $friendly'
        : '$count plays on $friendly';

    return Tooltip(
      message: tooltipText,
      waitDuration: const Duration(milliseconds: 150),
      textStyle: const TextStyle(fontSize: 10.5, color: Colors.white, fontWeight: FontWeight.w600),
      decoration: BoxDecoration(
        color: const Color(0xFF26262B),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppColors.accent.withValues(alpha: 0.4)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(2),
        onTap: () {
          setState(() {
            _selectedDate = date;
            _selectedCount = count;
          });
        },
        child: Center(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: count <= 0
                ? 5.0
                : count <= 2
                    ? 7.0
                    : count <= 5
                        ? 8.5
                        : _allMonthsCellSize,
            height: count <= 0
                ? 5.0
                : count <= 2
                    ? 7.0
                    : count <= 5
                        ? 8.5
                        : _allMonthsCellSize,
            decoration: BoxDecoration(
              color: _cellColor(count),
              shape: BoxShape.circle,
              border: _cellBorder(count, isSelected, isToday: isTodayDate),
              boxShadow: _cellShadow(count),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCompactFooter(int totalSongs, int monthsCount) {
    final periodText = '$totalSongs plays in the past year';

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          periodText,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.5),
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Less',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.35),
                fontSize: 9.5,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(width: 4),
            _legendCell(0),
            const SizedBox(width: 2.5),
            _legendCell(2),
            const SizedBox(width: 2.5),
            _legendCell(4),
            const SizedBox(width: 2.5),
            _legendCell(7),
            const SizedBox(width: 2.5),
            _legendCell(12),
            const SizedBox(width: 4),
            Text(
              'More',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.35),
                fontSize: 9.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _legendCell(int count) {
    return Container(
      width: 7.5,
      height: 7.5,
      decoration: BoxDecoration(
        color: _cellColor(count),
        shape: BoxShape.circle,
        border: _cellBorder(count, false),
      ),
    );
  }
}

class _RhythmWavePainter extends CustomPainter {
  const _RhythmWavePainter({
    required this.counts,
    required this.maxCount,
    required this.accent,
    this.selectedIndex,
  });

  final List<int> counts;
  final int maxCount;
  final Color accent;
  final int? selectedIndex;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0 || counts.isEmpty) return;

    final n = counts.length;
    final topPad = 10.0;
    final bottomPad = 10.0;
    final usableH = size.height - topPad - bottomPad;
    final baseLineY = size.height - bottomPad;

    final points = <Offset>[];
    for (var i = 0; i < n; i++) {
      final x = n == 1 ? size.width / 2 : (i / (n - 1)) * size.width;
      final norm = maxCount > 0 ? (counts[i] / maxCount).clamp(0.0, 1.0) : 0.0;
      final y = baseLineY - norm * usableH;
      points.add(Offset(x, y));
    }

    // Subtle vertical pulse bars underneath the curve.
    final barPaint = Paint()
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < n; i++) {
      if (counts[i] <= 0) continue;
      final norm = (counts[i] / maxCount).clamp(0.0, 1.0);
      barPaint.color = accent.withValues(alpha: 0.12 + norm * 0.22);
      canvas.drawLine(Offset(points[i].dx, baseLineY), points[i], barPaint);
    }

    // Smooth cubic Bezier path for the listening rhythm curve.
    final curve = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 0; i < n - 1; i++) {
      final p0 = points[i];
      final p1 = points[i + 1];
      final midX = (p0.dx + p1.dx) / 2;
      curve.cubicTo(midX, p0.dy, midX, p1.dy, p1.dx, p1.dy);
    }

    final fill = Path.from(curve)
      ..lineTo(points.last.dx, baseLineY)
      ..lineTo(points.first.dx, baseLineY)
      ..close();

    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            accent.withValues(alpha: 0.34),
            accent.withValues(alpha: 0.02),
          ],
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height)),
    );

    canvas.drawPath(
      curve,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round,
    );

    // Highlight selected day (or latest active day).
    final focusIdx = selectedIndex ?? (n - 1);
    if (focusIdx >= 0 && focusIdx < n) {
      final p = points[focusIdx];
      canvas.drawCircle(
        p,
        6.5,
        Paint()..color = accent.withValues(alpha: 0.25),
      );
      canvas.drawCircle(p, 3.5, Paint()..color = accent);
    }
  }

  @override
  bool shouldRepaint(covariant _RhythmWavePainter oldDelegate) =>
      oldDelegate.counts != counts ||
      oldDelegate.maxCount != maxCount ||
      oldDelegate.accent != accent ||
      oldDelegate.selectedIndex != selectedIndex;
}
