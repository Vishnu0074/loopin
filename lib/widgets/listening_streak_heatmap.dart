import 'dart:math';
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

enum HeatmapViewMode {
  weeksInMonth,
  allMonths,
}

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
  final ScrollController _weeksScrollController = ScrollController();
  final ScrollController _allMonthsScrollController = ScrollController();
  HeatmapViewMode _viewMode = HeatmapViewMode.weeksInMonth;

  DateTime? _selectedDate;
  int? _selectedCount;

  static const _monthNames = [
    '', 'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  static const _weekdayHeaders = ['S', 'M', 'T', 'W', 'T', 'F', 'S'];

  // Tiny cell dimensions
  static const double _monthCellSize = 18.0;
  static const double _monthCellSpacing = 2.5;

  static const double _allMonthsCellSize = 10.0;
  static const double _allMonthsCellSpacing = 2.5;

  @override
  void initState() {
    super.initState();
    _scrollToEnd();
  }

  @override
  void dispose() {
    _weeksScrollController.dispose();
    _allMonthsScrollController.dispose();
    super.dispose();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_viewMode == HeatmapViewMode.weeksInMonth && _weeksScrollController.hasClients) {
        _weeksScrollController.jumpTo(_weeksScrollController.position.maxScrollExtent);
      } else if (_viewMode == HeatmapViewMode.allMonths && _allMonthsScrollController.hasClients) {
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

        // Total plays across displayed months
        int displayedMonthsPlays = 0;
        for (final m in monthsList) {
          final days = DateTime(m.year, m.month + 1, 0).day;
          for (int day = 1; day <= days; day++) {
            final d = DateTime(m.year, m.month, day);
            if (!d.isAfter(today)) {
              displayedMonthsPlays += _countFor(d);
            }
          }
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

              // Grid View: Past months to the left, current month on the right
              if (_viewMode == HeatmapViewMode.weeksInMonth)
                _buildMultiMonthWeeksView(monthsList, today, constraints.maxWidth)
              else
                _buildAllMonthsView(startSunday, today),

              const SizedBox(height: 8),
              const Divider(color: AppColors.divider, height: 1),
              const SizedBox(height: 6),

              // Tiny Footer
              _buildCompactFooter(
                _viewMode == HeatmapViewMode.weeksInMonth ? displayedMonthsPlays : annualTotal,
                monthsCount,
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCompactHeader(int monthsCount) {
    return Row(
      children: [
        // Tiny fire icon
        Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            color: AppColors.accent.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(7),
          ),
          child: const Icon(
            Icons.local_fire_department_rounded,
            color: AppColors.accent,
            size: 14,
          ),
        ),
        const SizedBox(width: 8),
        const Text(
          'Listening Streak',
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.2,
          ),
        ),
        const SizedBox(width: 6),
        // Streak pill
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: AppColors.accent.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: AppColors.accent.withValues(alpha: 0.35),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.bolt_rounded, color: AppColors.accent, size: 12),
              const SizedBox(width: 2),
              Text(
                '${widget.streakDays}d',
                style: const TextStyle(
                  color: AppColors.accent,
                  fontWeight: FontWeight.w800,
                  fontSize: 10.5,
                ),
              ),
            ],
          ),
        ),
        const Spacer(),
        // Tiny Segmented Switcher: Weeks | All
        _buildCompactSwitcher(),
      ],
    );
  }

  Widget _buildCompactSwitcher() {
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: const Color(0xFF141418),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.divider),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildPillButton(
            label: 'Weeks',
            isSelected: _viewMode == HeatmapViewMode.weeksInMonth,
            onTap: () {
              if (_viewMode != HeatmapViewMode.weeksInMonth) {
                setState(() => _viewMode = HeatmapViewMode.weeksInMonth);
                _scrollToEnd();
              }
            },
          ),
          _buildPillButton(
            label: 'All',
            isSelected: _viewMode == HeatmapViewMode.allMonths,
            onTap: () {
              if (_viewMode != HeatmapViewMode.allMonths) {
                setState(() => _viewMode = HeatmapViewMode.allMonths);
                _scrollToEnd();
              }
            },
          ),
        ],
      ),
    );
  }

  Widget _buildPillButton({
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.accent.withValues(alpha: 0.2) : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? AppColors.accent.withValues(alpha: 0.4) : Colors.transparent,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            color: isSelected ? Colors.white : AppColors.muted,
          ),
        ),
      ),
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
            style: const TextStyle(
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

  // ========================================================
  // MULTI-MONTH WEEKS VIEW: Past months to left, current to right
  // ========================================================

  Widget _buildMultiMonthWeeksView(
    List<DateTime> monthsList,
    DateTime today,
    double availableWidth,
  ) {
    return SingleChildScrollView(
      controller: _weeksScrollController,
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (int i = 0; i < monthsList.length; i++) ...[
              _buildSingleMonthCard(monthsList[i], today),
              if (i < monthsList.length - 1) const SizedBox(width: 14),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSingleMonthCard(DateTime monthDate, DateTime today) {
    final year = monthDate.year;
    final month = monthDate.month;
    final firstDay = DateTime(year, month, 1);
    final daysInMonth = DateTime(year, month + 1, 0).day;
    final firstWeekday = firstDay.weekday % 7; // 0 = Sun .. 6 = Sat

    final totalCells = firstWeekday + daysInMonth;
    final numWeeks = ((totalCells - 1) ~/ 7) + 1;
    final isCurrentMonth = monthDate.year == today.year && monthDate.month == today.month;

    int monthTotal = 0;
    for (int day = 1; day <= daysInMonth; day++) {
      final d = DateTime(year, month, day);
      if (!d.isAfter(today)) {
        monthTotal += _countFor(d);
      }
    }

    final monthTitle = '${_monthNames[month]} ${year != today.year ? year : ''}'.trim();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF141418),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isCurrentMonth ? AppColors.accent.withValues(alpha: 0.3) : Colors.white.withValues(alpha: 0.05),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Month Title & Plays
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  monthTitle,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: isCurrentMonth ? AppColors.accent : Colors.white70,
                  ),
                ),
                if (isCurrentMonth) ...[
                  const SizedBox(width: 4),
                  Container(
                    width: 4.5,
                    height: 4.5,
                    decoration: const BoxDecoration(
                      color: AppColors.accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
                const SizedBox(width: 6),
                Text(
                  '$monthTotal plays',
                  style: const TextStyle(
                    fontSize: 9.5,
                    color: AppColors.muted,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),

          // Weekday header (S M T W T F S)
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(
                  width: 20,
                  child: Text(
                    'Wk',
                    style: TextStyle(
                      fontSize: 8.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.muted,
                    ),
                  ),
                ),
                const SizedBox(width: 3),
                for (int d = 0; d < 7; d++)
                  Container(
                    width: _monthCellSize,
                    margin: const EdgeInsets.symmetric(horizontal: _monthCellSpacing / 2),
                    alignment: Alignment.center,
                    child: Text(
                      _weekdayHeaders[d],
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
                        color: d == 0 || d == 6
                            ? AppColors.muted
                            : Colors.white.withValues(alpha: 0.65),
                      ),
                    ),
                  ),
                const SizedBox(width: 3),
                const SizedBox(
                  width: 22,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      'Tot',
                      style: TextStyle(
                        fontSize: 8.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.muted,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Weeks rows (W1 .. W5)
          for (int w = 0; w < numWeeks; w++) ...[
            _buildMonthWeekRow(
              weekIndex: w,
              firstWeekday: firstWeekday,
              daysInMonth: daysInMonth,
              year: year,
              month: month,
              today: today,
            ),
            if (w < numWeeks - 1) const SizedBox(height: _monthCellSpacing),
          ],
        ],
      ),
    );
  }

  Widget _buildMonthWeekRow({
    required int weekIndex,
    required int firstWeekday,
    required int daysInMonth,
    required int year,
    required int month,
    required DateTime today,
  }) {
    int weekTotal = 0;
    final List<Widget> dayCells = [];

    for (int dayOfWeek = 0; dayOfWeek < 7; dayOfWeek++) {
      final cellDay = weekIndex * 7 + dayOfWeek - firstWeekday + 1;

      if (cellDay < 1 || cellDay > daysInMonth) {
        dayCells.add(
          Container(
            width: _monthCellSize,
            height: _monthCellSize,
            margin: const EdgeInsets.symmetric(horizontal: _monthCellSpacing / 2),
            decoration: const BoxDecoration(color: Colors.transparent),
          ),
        );
      } else {
        final date = DateTime(year, month, cellDay);
        final isFuture = date.isAfter(today);
        final count = isFuture ? 0 : _countFor(date);
        if (!isFuture) weekTotal += count;

        final isTodayDate = _isToday(date);
        final isSelected = _selectedDate != null &&
            _selectedDate!.year == date.year &&
            _selectedDate!.month == date.month &&
            _selectedDate!.day == date.day;

        final friendly = _formatFriendlyDate(date);
        final tooltipText = isFuture
            ? '$friendly (Upcoming)'
            : count == 0
                ? '0 plays on $friendly'
                : '$count plays on $friendly';

        dayCells.add(
          Container(
            width: _monthCellSize,
            height: _monthCellSize,
            margin: const EdgeInsets.symmetric(horizontal: _monthCellSpacing / 2),
            child: Tooltip(
              message: tooltipText,
              waitDuration: const Duration(milliseconds: 150),
              textStyle: const TextStyle(
                fontSize: 10.5,
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
              decoration: BoxDecoration(
                color: const Color(0xFF26262B),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: AppColors.accent.withValues(alpha: 0.4)),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(3.5),
                onTap: isFuture
                    ? null
                    : () {
                        setState(() {
                          _selectedDate = date;
                          _selectedCount = count;
                        });
                      },
                child: Container(
                  decoration: BoxDecoration(
                    color: isFuture
                        ? const Color(0xFF141418)
                        : _cellColor(count),
                    borderRadius: BorderRadius.circular(3.5),
                    border: _cellBorder(count, isSelected, isToday: isTodayDate),
                    boxShadow: isFuture ? null : _cellShadow(count),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '$cellDay',
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: isTodayDate || count > 0 ? FontWeight.w800 : FontWeight.w600,
                      color: isFuture
                          ? Colors.white.withValues(alpha: 0.15)
                          : isTodayDate
                              ? Colors.white
                              : count > 0
                                  ? Colors.white
                                  : Colors.white.withValues(alpha: 0.4),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Week number label (e.g. W1)
        SizedBox(
          width: 20,
          child: Text(
            'W${weekIndex + 1}',
            style: const TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w600,
              color: AppColors.muted,
            ),
          ),
        ),
        const SizedBox(width: 3),

        // 7 day cells
        ...dayCells,
        const SizedBox(width: 3),

        // Week total pill
        SizedBox(
          width: 22,
          child: Align(
            alignment: Alignment.centerRight,
            child: Text(
              weekTotal > 0 ? '$weekTotal' : '-',
              style: TextStyle(
                fontSize: 9,
                fontWeight: FontWeight.w700,
                color: weekTotal > 0 ? AppColors.accent : AppColors.muted,
              ),
            ),
          ),
        ),
      ],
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
        child: Container(
          width: _allMonthsCellSize,
          height: _allMonthsCellSize,
          decoration: BoxDecoration(
            color: _cellColor(count),
            borderRadius: BorderRadius.circular(2),
            border: _cellBorder(count, isSelected, isToday: isTodayDate),
            boxShadow: _cellShadow(count),
          ),
        ),
      ),
    );
  }

  Widget _buildCompactFooter(int totalSongs, int monthsCount) {
    final periodText = _viewMode == HeatmapViewMode.weeksInMonth
        ? '$totalSongs plays across $monthsCount ${monthsCount == 1 ? "month" : "months"}'
        : '$totalSongs past year';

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
        borderRadius: BorderRadius.circular(1.5),
        border: _cellBorder(count, false),
      ),
    );
  }
}
