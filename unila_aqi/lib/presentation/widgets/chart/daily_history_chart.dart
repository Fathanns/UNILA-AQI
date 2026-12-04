import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:unila_aqi/core/constants/colors.dart';
import 'package:unila_aqi/core/services/api_service.dart';
import 'package:unila_aqi/core/services/storage_service.dart';
import 'package:unila_aqi/core/utils/helpers.dart';
import 'package:unila_aqi/data/models/daily_history.dart';

class DailyHistoryChart extends StatefulWidget {
  final String roomId;

  const DailyHistoryChart({super.key, required this.roomId});

  @override
  State<DailyHistoryChart> createState() => DailyHistoryChartState();
}

class DailyHistoryChartState extends State<DailyHistoryChart> {
  late int _year;
  late int _month;
  String _parameter = 'aqi';

  bool _isLoading = false;
  bool _isRefreshing = false;
  String _error = '';
  DailyHistoryResponse? _response;
  int _scrollTrigger = 0;
  int _requestSeq = 0;
  String? _loadedMonthKey;
  final StorageService _storage = StorageService();
  final Map<String, DailyHistoryResponse> _cache = {};

  static const Map<String, String> _paramLabels = {
    'aqi': 'ISPU',
    'pm25': 'PM2.5',
    'pm10': 'PM10',
    'co': 'CO',
    'so2': 'SO2',
    'o3': 'O3',
    'no2': 'NO2',
    'temperature': 'Suhu',
    'humidity': 'Kelembaban',
  };

  static const Map<String, String> _paramUnits = {
    'aqi': '',
    'pm25': 'μg/m³',
    'pm10': 'μg/m³',
    'co': 'μg/m³',
    'so2': 'μg/m³',
    'o3': 'μg/m³',
    'no2': 'μg/m³',
    'temperature': '°C',
    'humidity': '%',
  };

  static const List<String> _paramOrder = [
    'aqi', 'pm25', 'pm10', 'co', 'so2', 'o3', 'no2',
    'temperature', 'humidity',
  ];

  static const List<String> _monthNames = [
    'Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni',
    'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember',
  ];

  List<String> get _availableParameters {
    final resp = _response;
    if (resp == null) return const [];
    return _paramOrder.where((p) {
      return resp.days.any((d) {
        final stats = d.values[p];
        return stats != null &&
            (stats.max != null || stats.avg != null || stats.min != null);
      });
    }).toList();
  }

  String _monthCacheKey(int year, int month) =>
      'cache_chart_daily_${widget.roomId}_$year-$month';

  String get _latestCacheKey => 'cache_chart_daily_latest_${widget.roomId}';

  DailyHistoryResponse? _readMonthCache(int year, int month) {
    try {
      final raw = _storage.getString(_monthCacheKey(year, month));
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return DailyHistoryResponse.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return null;
    }
  }

  ({int year, int month, DailyHistoryResponse response})? _readLatestCache() {
    try {
      final raw = _storage.getString(_latestCacheKey);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final y = (decoded['year'] as num?)?.toInt();
      final m = (decoded['month'] as num?)?.toInt();
      final payload = decoded['payload'];
      if (y == null || m == null || payload is! Map) return null;
      final parsed =
          DailyHistoryResponse.fromJson(Map<String, dynamic>.from(payload));
      if (!parsed.hasAnyData) return null;
      return (year: y, month: m, response: parsed);
    } catch (_) {
      return null;
    }
  }

  Future<void> _saveDiskCache(
    int year,
    int month,
    Map<String, dynamic> rawMap,
    bool hasAnyData,
  ) async {
    try {
      await _storage.setString(_monthCacheKey(year, month), jsonEncode(rawMap));
      if (hasAnyData) {
        await _storage.setString(
          _latestCacheKey,
          jsonEncode({'year': year, 'month': month, 'payload': rawMap}),
        );
      }
    } catch (_) {}
  }

  Future<void> refresh() async {
    await _loadData(
      forceRefresh: true,
      allowLatestFallback: _response == null || !_response!.hasAnyData,
    );
  }

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _year = now.year;
    _month = now.month;
    _loadData(allowLatestFallback: true);
  }

  bool _isPastMonth(int year, int month) {
    final now = DateTime.now();
    return DateTime(year, month).isBefore(DateTime(now.year, now.month));
  }

  Future<void> _loadData({
    bool forceRefresh = false,
    bool allowLatestFallback = false,
  }) async {
    if (!mounted) return;

    final targetYear = _year;
    final targetMonth = _month;
    final cacheKey = '$targetYear-$targetMonth';
    final isPast = _isPastMonth(targetYear, targetMonth);
    final reqId = ++_requestSeq;

    // Gunakan cache instan untuk bulan yang sudah lewat (kecuali tombol refresh)
    if (!forceRefresh && isPast && _cache.containsKey(cacheKey)) {
      setState(() {
        _response = _cache[cacheKey];
        _loadedMonthKey = cacheKey;
        final available = _availableParameters;
        if (!available.contains(_parameter)) {
          _parameter = available.isNotEmpty ? available.first : 'aqi';
        }
        _scrollTrigger++;
        _isLoading = false;
        _isRefreshing = false;
        _error = '';
      });
      return;
    }

    final exactDiskCache = _readMonthCache(targetYear, targetMonth);
    final hadDataForTarget =
        _loadedMonthKey == cacheKey && _response != null && _response!.hasAnyData;

    if (!hadDataForTarget && exactDiskCache != null && exactDiskCache.hasAnyData) {
      setState(() {
        _response = exactDiskCache;
        _loadedMonthKey = cacheKey;
        final available = _availableParameters;
        if (!available.contains(_parameter)) {
          _parameter = available.isNotEmpty ? available.first : 'aqi';
        }
        _scrollTrigger++;
        _isLoading = false;
        _isRefreshing = true;
        _error = '';
      });
    } else {
      final hasVisibleData = _response != null && _response!.hasAnyData;
      setState(() {
        _isLoading = !hasVisibleData;
        _isRefreshing = hasVisibleData;
        _error = '';
      });
    }

    final result = await ApiService()
        .getDailyHistory(widget.roomId, year: targetYear, month: targetMonth);

    if (!mounted || reqId != _requestSeq) return;

    if (result is Map && result['success'] == true) {
      final rawMap = Map<String, dynamic>.from(result);
      final parsed = DailyHistoryResponse.fromJson(rawMap);
      if (isPast) {
        _cache[cacheKey] = parsed;
      }
      await _saveDiskCache(targetYear, targetMonth, rawMap, parsed.hasAnyData);

      if (!mounted || reqId != _requestSeq) return;

      setState(() {
        _response = parsed;
        _loadedMonthKey = cacheKey;
        final available = _availableParameters;
        if (!available.contains(_parameter)) {
          _parameter = available.isNotEmpty ? available.first : 'aqi';
        }
        _scrollTrigger++;
        _isLoading = false;
        _isRefreshing = false;
        _error = '';
      });
    } else {
      final errStr = (result is Map) ? result['error']?.toString() ?? '' : '';
      bool showedCache = false;

      if (exactDiskCache != null && exactDiskCache.hasAnyData) {
        setState(() {
          _response = exactDiskCache;
          _loadedMonthKey = cacheKey;
          final available = _availableParameters;
          if (!available.contains(_parameter)) {
            _parameter = available.isNotEmpty ? available.first : 'aqi';
          }
          _scrollTrigger++;
          _isLoading = false;
          _isRefreshing = false;
          _error = '';
        });
        showedCache = true;
      } else if (hadDataForTarget) {
        setState(() {
          _isLoading = false;
          _isRefreshing = false;
          _error = '';
        });
        showedCache = true;
      } else if (allowLatestFallback) {
        final latest = _readLatestCache();
        if (latest != null) {
          setState(() {
            _year = latest.year;
            _month = latest.month;
            _response = latest.response;
            _loadedMonthKey = '${latest.year}-${latest.month}';
            final available = _availableParameters;
            if (!available.contains(_parameter)) {
              _parameter = available.isNotEmpty ? available.first : 'aqi';
            }
            _scrollTrigger++;
            _isLoading = false;
            _isRefreshing = false;
            _error = '';
          });
          showedCache = true;
        }
      }

      if (showedCache) {
        Helpers.showOfflineCacheNotice(context);
      } else {
        setState(() {
          _response = null;
          _loadedMonthKey = null;
          _isLoading = false;
          _isRefreshing = false;
          _error = Helpers.isNetworkError(errStr)
              ? 'Tidak dapat memuat grafik historis harian karena server tidak dapat dihubungi.'
              : 'Gagal memuat grafik historis harian.';
        });
        if (Helpers.isNetworkError(errStr)) {
          Helpers.showServerError(context);
        } else {
          Helpers.showSnackBar(context, 'Gagal memuat grafik historis harian',
              isError: true);
        }
      }
    }
  }

  Future<void> _changeMonth(int delta) async {
    final now = DateTime.now();
    int newMonth = _month + delta;
    int newYear = _year;

    if (newMonth < 1) {
      newMonth = 12;
      newYear -= 1;
    } else if (newMonth > 12) {
      newMonth = 1;
      newYear += 1;
    }

    final candidate = DateTime(newYear, newMonth);
    final current = DateTime(now.year, now.month);
    if (candidate.isAfter(current)) return;

    setState(() {
      _year = newYear;
      _month = newMonth;
    });
    await _loadData();
  }

  Future<void> _pickMonthYear(BuildContext context) async {
    final now = DateTime.now();

    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: DateTime(_year, _month),
      firstDate: DateTime(now.year - 5, 1),
      lastDate: now,
      helpText: 'Pilih Bulan & Tahun',
      initialDatePickerMode: DatePickerMode.year,
    );

    if (picked != null) {
      if (picked.year == _year && picked.month == _month) return;

      setState(() {
        _year = picked.year;
        _month = picked.month;
      });
      await _loadData();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.bar_chart_rounded,
                  color: Colors.blue, size: 18),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  'GRAFIK HISTORIS HARIAN',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                onPressed: (_isLoading || _isRefreshing) ? null : () => _loadData(forceRefresh: true),
                icon: const Icon(Icons.refresh, size: 20),
                tooltip: 'Refresh grafik historis harian',
                splashRadius: 20,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _buildMonthYearSelector(),
          const SizedBox(height: 10),
          _buildParameterChips(),
          const SizedBox(height: 12),
          if (_isLoading)
            AnimatedOpacity(
              opacity: 0.55,
              duration: const Duration(milliseconds: 150),
              child: Container(
                height: 350,
                decoration: BoxDecoration(
                  color: AppColors.primary.withOpacity(0.04),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.primary.withOpacity(0.25)),
                ),
              ),
            )
          else if (_error.isNotEmpty)
            _buildErrorState()
          else if (_response == null ||
              !_response!.hasAnyData ||
              _availableParameters.isEmpty)
            _buildEmptyState()
          else
            AnimatedOpacity(
              opacity: _isRefreshing ? 0.55 : 1.0,
              duration: const Duration(milliseconds: 150),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: _buildAllCharts(),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildMonthYearSelector() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.chevron_left),
            onPressed: () => _changeMonth(-1),
            tooltip: 'Bulan sebelumnya',
          ),
          Expanded(
            child: InkWell(
              onTap: () => _pickMonthYear(context),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  children: [
                    Text(
                      '${_monthNames[_month - 1]} $_year',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        fontFamily: 'Inter',
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right),
            onPressed: () => _changeMonth(1),
            tooltip: 'Bulan berikutnya',
          ),
        ],
      ),
    );
  }

  Widget _buildParameterChips() {
    final available = _availableParameters;
    if (available.isEmpty) return const SizedBox(height: 40);

    return SizedBox(
      height: 40,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        itemCount: available.length,
        itemBuilder: (context, index) {
          final p = available[index];
          final isSelected = _parameter == p;
          const color = AppColors.primary;

          return GestureDetector(
            onTap: () => setState(() => _parameter = p),
            child: Container(
              margin: const EdgeInsets.only(right: 6),
              padding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: isSelected
                    ? color
                    : AppColors.primary.withOpacity(0.08),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: isSelected ? Colors.white : color,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Center(
                    child: Text(
                      _paramLabels[p] ?? p,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isSelected ? Colors.white : color,
                        fontFamily: 'Inter',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  List<Widget> _buildAllCharts() {
    final resp = _response!;
    final unit = _paramUnits[_parameter] ?? '';
    final label = _paramLabels[_parameter] ?? _parameter;
    const baseColor = AppColors.primary;

    return [
      _DailyHistoryBarChart(
        title: 'Tertinggi',
        subtitle: 'Nilai $label tertinggi yang tercatat pada tiap tanggal',
        days: resp.days,
        parameter: _parameter,
        metric: 'max',
        unit: unit,
        color: baseColor,
        scrollTrigger: _scrollTrigger,
      ),
      const SizedBox(height: 12),
      _DailyHistoryBarChart(
        title: 'Rata-rata',
        subtitle: 'Rata-rata nilai $label yang tercatat pada tiap tanggal',
        days: resp.days,
        parameter: _parameter,
        metric: 'avg',
        unit: unit,
        color: baseColor,
        scrollTrigger: _scrollTrigger,
      ),
      const SizedBox(height: 12),
      _DailyHistoryBarChart(
        title: 'Terendah',
        subtitle: 'Nilai $label terendah yang tercatat pada tiap tanggal',
        days: resp.days,
        parameter: _parameter,
        metric: 'min',
        unit: unit,
        color: baseColor,
        scrollTrigger: _scrollTrigger,
      ),
    ];
  }

  Widget _buildErrorState() {
    return SizedBox(
      height: 350,
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.error_outline, size: 48, color: AppColors.textHint),
            const SizedBox(height: 12),
            Text(
              _error,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12.5,
                color: AppColors.textSecondary,
                fontFamily: 'Inter',
              ),
            ),

          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return SizedBox(
      height: 350,
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.bar_chart_outlined,
                size: 48, color: AppColors.textHint),
            const SizedBox(height: 12),
            Text(
              'Tidak ada data di ${_monthNames[_month - 1]} $_year',
              style: const TextStyle(color: AppColors.textHint),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================
// BAR CHART PER METRIK (SCROLL HORIZONTAL 7 HARI PER LAYAR)
// ============================================================
class _DailyHistoryBarChart extends StatefulWidget {
  final String title;
  final String subtitle;
  final List<DailyHistoryDayData> days;
  final String parameter;
  final String metric;
  final String unit;
  final Color color;
  final int scrollTrigger;

  const _DailyHistoryBarChart({
    required this.title,
    required this.subtitle,
    required this.days,
    required this.parameter,
    required this.metric,
    required this.unit,
    required this.color,
    required this.scrollTrigger,
  });

  @override
  State<_DailyHistoryBarChart> createState() => _DailyHistoryBarChartState();
}

class _DailyHistoryBarChartState extends State<_DailyHistoryBarChart> {
  static const int _visibleDaysPerScreen = 7;
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollToLatest();
  }

  @override
  void didUpdateWidget(covariant _DailyHistoryBarChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scrollTrigger != widget.scrollTrigger ||
        oldWidget.days.length != widget.days.length) {
      _scrollToLatest();
    }
  }

  void _scrollToLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final maxExtent = _scrollController.position.maxScrollExtent;
      if (maxExtent > 0) {
        _scrollController.jumpTo(maxExtent);
      }
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final values = widget.days
        .map((d) => d.values[widget.parameter]?.byMetric(widget.metric))
        .toList(growable: false);

    final maxVal = values
        .whereType<double>()
        .fold<double>(0.0, (a, b) => b > a ? b : a);
    final chartMax = maxVal > 0 ? maxVal * 1.15 : 1.0;

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
      decoration: BoxDecoration(
        color: widget.color.withOpacity(0.04),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: widget.color.withOpacity(0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration:
                    BoxDecoration(color: widget.color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Text(
                widget.title,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: widget.color,
                  fontFamily: 'Inter',
                ),
              ),
              if (widget.unit.isNotEmpty) ...[
                const SizedBox(width: 4),
                Text(
                  '(${widget.unit})',
                  style: const TextStyle(
                    fontSize: 10,
                    color: AppColors.textHint,
                    fontFamily: 'Inter',
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 2),
          Text(
            widget.subtitle,
            style: const TextStyle(
              fontSize: 10.5,
              color: AppColors.textSecondary,
              fontFamily: 'Inter',
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 140,
            child: LayoutBuilder(
              builder: (context, constraints) {
                const labelSpace = 30.0;
                final barAreaHeight = constraints.maxHeight - labelSpace;
                final slotWidth =
                    constraints.maxWidth / _visibleDaysPerScreen;
                final totalWidth = slotWidth * widget.days.length;

                return SingleChildScrollView(
                  controller: _scrollController,
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: totalWidth < constraints.maxWidth
                        ? constraints.maxWidth
                        : totalWidth,
                    height: constraints.maxHeight,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: List.generate(widget.days.length, (i) {
                        final day = widget.days[i];
                        final value = values[i];
                        final hasData = value != null;

                        final barHeight = hasData
                            ? (value / chartMax) * barAreaHeight
                            : 0.0;

                        return SizedBox(
                          width: slotWidth,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                SizedBox(
                                  height: 14,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      hasData
                                          ? _formatValue(
                                              value, widget.parameter)
                                          : '—',
                                      style: TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w700,
                                        color: hasData
                                            ? AppColors.textPrimary
                                            : AppColors.textHint,
                                        fontFamily: 'Inter',
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Container(
                                  height: hasData && barHeight > 4
                                      ? barHeight
                                      : 4,
                                  width: double.infinity,
                                  decoration: BoxDecoration(
                                    color: hasData
                                        ? Helpers.getParameterValueColor(
                                            widget.parameter, value)
                                        : Colors.grey.withOpacity(0.3),
                                    borderRadius: const BorderRadius.vertical(
                                      top: Radius.circular(4),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                SizedBox(
                                  height: 12,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      day.label,
                                      style: const TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.textSecondary,
                                        fontFamily: 'Inter',
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  static String _formatValue(double v, String parameter) {
    if (parameter == 'aqi') return Helpers.formatAQI(v);
    return Helpers.formatSensorValue(v);
  }
}