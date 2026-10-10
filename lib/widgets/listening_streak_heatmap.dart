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
  final ScrollController _scrollController = ScrollController();
  HeatmapViewMode _viewMode = HeatmapViewMode.weeksInMonth;

  late DateTime _displayedMonth;
  DateTime? _selectedDate;
  int? _selectedCount;

  static const _monthNames = [
    '', 'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  static const _fullMonthNames = [
    '', 'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];

  static const _weekdayHeaders = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

  static const double _allMonthsCellSize = 12.0;
  static const double _allMonthsCellSpacing = 3.0;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _displayedMonth = DateTime(now.year, now.month, 1);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToCurrentDayIfAllMonths() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  String _formatKey(DateTime d) {
    return '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
  }

  String _formatFriendlyDate(DateTime d) {
    final weekdayName = _weekdayHeaders[d.weekday % 7];
    final monthName = _monthNames[d.month];
    return '$weekdayName, $monthName ${d.day}, ${d.year}';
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
      return Border.all(color: Colors.white, width: 1.6);
    }
    if (isToday) {
      return Border.all(color: AppColors.accent, width: 1.6);
    }
    if (count <= 0) {
      return Border.all(color: Colors.white.withValues(alpha: 0.08), width: 1);
    }
    if (count >= 10) {
      return Border.all(color: Colors.white.withValues(alpha: 0.8), width: 1);
    }
    return Border.all(color: AppColors.accent.withValues(alpha: 0.45), width: 1);
  }

  List<BoxShadow>? _cellShadow(int count) {
    if (count >= 10) {
      return [
        BoxShadow(
          color: AppColors.accent.withValues(alpha: 0.6),
          blurRadius: 6,
          spreadRadius: 0.5,
        ),
      ];
    }
    return null;
  }

  bool _isToday(DateTime d) {
    final now = DateTime.now();
    return d.year == now.year && d.month == now.month && d.day == now.day;
  }

  bool _canGoNextMonth() {
    final now = DateTime.now();
    final currentMonthStart = DateTime(now.year, now.month, 1);
    return _displayedMonth.isBefore(currentMonthStart);
  }

  void _prevMonth() {
    setState(() {
      _displayedMonth = DateTime(_displayedMonth.year, _displayedMonth.month - 1, 1);
      _selectedDate = null;
      _selectedCount = null;
    });
  }

  void _nextMonth() {
    if (!_canGoNextMonth()) return;
    setState(() {
      _displayedMonth = DateTime(_displayedMonth.year, _displayedMonth.month + 1, 1);
      _selectedDate = null;
      _selectedCount = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    final currentSunday = today.subtract(Duration(days: today.weekday % 7));
    final startSunday = currentSunday.subtract(const Duration(days: 51 * 7));

    // Calculate annual total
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

    // Calculate month total
    int monthTotal = 0;
    int monthActiveDays = 0;
    final daysInMonth = DateTime(_displayedMonth.year, _displayedMonth.month + 1, 0).day;
    for (int day = 1; day <= daysInMonth; day++) {
      final d = DateTime(_displayedMonth.year, _displayedMonth.month, day);
      if (!d.isAfter(today)) {
        final c = _countFor(d);
        monthTotal += c;
        if (c > 0) monthActiveDays++;
      }
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 900;

        return Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: AppColors.divider),
          ),
          padding: EdgeInsets.all(isDesktop ? 22 : 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header with Title & Streak badge
              _buildHeader(),
              const SizedBox(height: 14),

              // View switcher pill bar: [Weeks in Month (default)] | [All Months]
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _buildViewSwitcher(),
                  if (_viewMode == HeatmapViewMode.weeksInMonth)
                    _buildMonthNavigator()
                  else
                    const SizedBox.shrink(),
                ],
              ),
              const SizedBox(height: 14),

              // Selected day feedback banner (if any)
              if (_selectedDate != null) ...[
                _buildSelectedDayBanner(),
                const SizedBox(height: 12),
              ],

              // Active View: Weeks in Month vs All Months
              if (_viewMode == HeatmapViewMode.weeksInMonth)
                _buildWeeksInMonthView(today, monthTotal, monthActiveDays)
              else
                _buildAllMonthsView(startSunday, today),

              const SizedBox(height: 16),
              const Divider(color: AppColors.divider, height: 1),
              const SizedBox(height: 12),

              // Footer: plays count & Less / More legend
              _buildFooter(_viewMode == HeatmapViewMode.weeksInMonth ? monthTotal : annualTotal),
            ],
          ),
        );
      },
    );
  }

  Widget _buildHeader() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: AppColors.accent.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Icon(
            Icons.local_fire_department_rounded,
            color: AppColors.accent,
            size: 20,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Listening Activity',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.2,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                _viewMode == HeatmapViewMode.weeksInMonth
                    ? 'Weekly streak & consistency for ${_fullMonthNames[_displayedMonth.month]}'
                    : 'Song streak across all 12 months',
                style: const TextStyle(
                  color: AppColors.muted,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
        // Streak Badge
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: AppColors.accent.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: AppColors.accent.withValues(alpha: 0.4),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.bolt_rounded,
                color: AppColors.accent,
                size: 16,
              ),
              const SizedBox(width: 4),
              Text(
                '${widget.streakDays} d streak',
                style: const TextStyle(
                  color: AppColors.accent,
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildViewSwitcher() {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: const Color(0xFF141418),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.divider),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildSegmentButton(
            title: 'Weeks in Month',
            icon: Icons.calendar_view_week_rounded,
            isSelected: _viewMode == HeatmapViewMode.weeksInMonth,
            onTap: () {
              if (_viewMode != HeatmapViewMode.weeksInMonth) {
                setState(() => _viewMode = HeatmapViewMode.weeksInMonth);
              }
            },
          ),
          _buildSegmentButton(
            title: 'All Months',
            icon: Icons.calendar_month_rounded,
            isSelected: _viewMode == HeatmapViewMode.allMonths,
            onTap: () {
              if (_viewMode != HeatmapViewMode.allMonths) {
                setState(() => _viewMode = HeatmapViewMode.allMonths);
                _scrollToCurrentDayIfAllMonths();
              }
            },
          ),
        ],
      ),
    );
  }

  Widget _buildSegmentButton({
    required String title,
    required IconData icon,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5.5),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.accent.withValues(alpha: 0.18) : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? AppColors.accent.withValues(alpha: 0.45) : Colors.transparent,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 13,
              color: isSelected ? AppColors.accent : AppColors.muted,
            ),
            const SizedBox(width: 5),
            Text(
              title,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                color: isSelected ? Colors.white : AppColors.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMonthNavigator() {
    final canGoNext = _canGoNextMonth();
    final monthStr = '${_monthNames[_displayedMonth.month]} ${_displayedMonth.year}';

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF141418),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.divider),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            onPressed: _prevMonth,
            icon: const Icon(Icons.chevron_left_rounded, size: 18),
            color: Colors.white70,
            splashRadius: 16,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
            tooltip: 'Previous month',
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(
              monthStr,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
          IconButton(
            onPressed: canGoNext ? _nextMonth : null,
            icon: const Icon(Icons.chevron_right_rounded, size: 18),
            color: canGoNext ? Colors.white70 : Colors.white24,
            splashRadius: 16,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
            tooltip: canGoNext ? 'Next month' : 'Latest month',
          ),
        ],
      ),
    );
  }

  Widget _buildSelectedDayBanner() {
    final count = _selectedCount ?? 0;
    final friendly = _formatFriendlyDate(_selectedDate!);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: count > 0 ? AppColors.accent.withValues(alpha: 0.3) : Colors.white10,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: _cellColor(count),
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '$friendly: ',
            style: const TextStyle(
              color: AppColors.muted,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
          Text(
            count == 0 ? 'No songs played' : '$count ${count == 1 ? "song" : "songs"} played',
            style: TextStyle(
              color: count > 0 ? AppColors.accent : Colors.white70,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // WEEKS IN MONTH VIEW (Default)
  // ==========================================

  Widget _buildWeeksInMonthView(DateTime today, int monthTotal, int monthActiveDays) {
    final year = _displayedMonth.year;
    final month = _displayedMonth.month;
    final firstDay = DateTime(year, month, 1);
    final daysInMonth = DateTime(year, month + 1, 0).day;
    final firstWeekday = firstDay.weekday % 7; // 0 = Sun, 1 = Mon ... 6 = Sat

    final totalCells = firstWeekday + daysInMonth;
    final numWeeks = ((totalCells - 1) ~/ 7) + 1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Weekday column header (Sun .. Sat + Week Total)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              const SizedBox(
                width: 32,
                child: Text(
                  'Week',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: AppColors.muted,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              for (int d = 0; d < 7; d++)
                Expanded(
                  child: Center(
                    child: Text(
                      _weekdayHeaders[d],
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: d == 0 || d == 6
                            ? AppColors.muted
                            : Colors.white.withValues(alpha: 0.7),
                      ),
                    ),
                  ),
                ),
              const SizedBox(width: 6),
              const SizedBox(
                width: 44,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    'Plays',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: AppColors.muted,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),

        // Weeks rows
        for (int w = 0; w < numWeeks; w++) ...[
          _buildMonthWeekRow(
            weekIndex: w,
            firstWeekday: firstWeekday,
            daysInMonth: daysInMonth,
            year: year,
            month: month,
            today: today,
          ),
          if (w < numWeeks - 1) const SizedBox(height: 5),
        ],
      ],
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
        // Outside the month padding cell
        dayCells.add(
          Expanded(
            child: AspectRatio(
              aspectRatio: 1.05,
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 2),
                decoration: BoxDecoration(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ),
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
                ? 'No plays on $friendly'
                : '$count ${count == 1 ? "song" : "songs"} on $friendly';

        dayCells.add(
          Expanded(
            child: AspectRatio(
              aspectRatio: 1.05,
              child: Tooltip(
                message: tooltipText,
                waitDuration: const Duration(milliseconds: 150),
                textStyle: const TextStyle(
                  fontSize: 11,
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFF26262B),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.accent.withValues(alpha: 0.4)),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: isFuture
                      ? null
                      : () {
                          setState(() {
                            _selectedDate = date;
                            _selectedCount = count;
                          });
                        },
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    decoration: BoxDecoration(
                      color: isFuture
                          ? const Color(0xFF141418)
                          : _cellColor(count),
                      borderRadius: BorderRadius.circular(6),
                      border: _cellBorder(count, isSelected, isToday: isTodayDate),
                      boxShadow: isFuture ? null : _cellShadow(count),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '$cellDay',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: isTodayDate || count > 0 ? FontWeight.w800 : FontWeight.w600,
                        color: isFuture
                            ? Colors.white.withValues(alpha: 0.18)
                            : isTodayDate
                                ? Colors.white
                                : count > 0
                                    ? Colors.white
                                    : Colors.white.withValues(alpha: 0.45),
                      ),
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
      children: [
        // Week number label (e.g. W1, W2)
        SizedBox(
          width: 32,
          child: Text(
            'W${weekIndex + 1}',
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: AppColors.muted,
            ),
          ),
        ),
        const SizedBox(width: 6),

        // 7 day cells
        ...dayCells,
        const SizedBox(width: 6),

        // Week total badge
        SizedBox(
          width: 44,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
            decoration: BoxDecoration(
              color: weekTotal > 0
                  ? AppColors.accent.withValues(alpha: 0.12)
                  : const Color(0xFF16161A),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: weekTotal > 0
                    ? AppColors.accent.withValues(alpha: 0.3)
                    : Colors.white.withValues(alpha: 0.05),
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              '$weekTotal',
              style: TextStyle(
                fontSize: 10.5,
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
  // ALL MONTHS VIEW (Switchable / Full Year)
  // ==========================================

  Widget _buildAllMonthsView(DateTime startSunday, DateTime today) {
    return SingleChildScrollView(
      controller: _scrollController,
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Left row labels (Mon, Wed, Fri)
            _buildDayLabels(),
            const SizedBox(width: 8),

            // Weeks grid with month header
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildMonthHeader(startSunday),
                const SizedBox(height: 4),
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
        const SizedBox(height: 18),
        for (int r = 0; r < 7; r++)
          SizedBox(
            height: _allMonthsCellSize + _allMonthsCellSpacing,
            child: Align(
              alignment: Alignment.centerRight,
              child: Text(
                r == 1 ? 'Mon' : r == 3 ? 'Wed' : r == 5 ? 'Fri' : '',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.4),
                  fontSize: 9.5,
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
                fontSize: 9.5,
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
      height: 18,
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
        ? 'No plays on $friendly'
        : '$count ${count == 1 ? "song" : "songs"} on $friendly';

    return Tooltip(
      message: tooltipText,
      waitDuration: const Duration(milliseconds: 150),
      textStyle: const TextStyle(fontSize: 11, color: Colors.white, fontWeight: FontWeight.w600),
      decoration: BoxDecoration(
        color: const Color(0xFF26262B),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.accent.withValues(alpha: 0.4)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(2.5),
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
            borderRadius: BorderRadius.circular(2.5),
            border: _cellBorder(count, isSelected, isToday: isTodayDate),
            boxShadow: _cellShadow(count),
          ),
        ),
      ),
    );
  }

  Widget _buildFooter(int totalSongs) {
    final periodText = _viewMode == HeatmapViewMode.weeksInMonth
        ? '$totalSongs songs in ${_fullMonthNames[_displayedMonth.month]}'
        : '$totalSongs songs in the past year';

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          periodText,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.6),
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Less',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.4),
                fontSize: 11,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(width: 5),
            _legendCell(0),
            const SizedBox(width: 3),
            _legendCell(2),
            const SizedBox(width: 3),
            _legendCell(4),
            const SizedBox(width: 3),
            _legendCell(7),
            const SizedBox(width: 3),
            _legendCell(12),
            const SizedBox(width: 5),
            Text(
              'More',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.4),
                fontSize: 11,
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
      width: 10,
      height: 10,
      decoration: BoxDecoration(
        color: _cellColor(count),
        borderRadius: BorderRadius.circular(2),
        border: _cellBorder(count, false),
      ),
    );
  }
}
