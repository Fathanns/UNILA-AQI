import 'package:unila_aqi/data/models/monthly_trend.dart';

class DailyHistoryResponse {
  final int year;
  final int month;
  final List<DailyHistoryDayData> days;

  DailyHistoryResponse({
    required this.year,
    required this.month,
    required this.days,
  });

  factory DailyHistoryResponse.fromJson(Map<String, dynamic> json) {
    final daysRaw = json['days'] as List? ?? const [];
    return DailyHistoryResponse(
      year: (json['year'] as num?)?.toInt() ?? DateTime.now().year,
      month: (json['month'] as num?)?.toInt() ?? DateTime.now().month,
      days: daysRaw
          .whereType<Map>()
          .map((e) => DailyHistoryDayData.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }

  bool get hasAnyData => days.any((d) => d.hasData);
}

class DailyHistoryDayData {
  final int date;        // 1..31
  final String dateStr;  // YYYY-MM-DD
  final int dayOfWeek;   // 1=Senin .. 7=Minggu
  final String dayName;  // Senin .. Minggu
  final String label;    // Misal: "Sel, 01"
  final bool hasData;
  final int count;
  final Map<String, ParamStats> values;

  DailyHistoryDayData({
    required this.date,
    required this.dateStr,
    required this.dayOfWeek,
    required this.dayName,
    required this.label,
    required this.hasData,
    required this.count,
    required this.values,
  });

  factory DailyHistoryDayData.fromJson(Map<String, dynamic> json) {
    final rawValues = json['values'];
    final map = <String, ParamStats>{};
    if (rawValues is Map) {
      rawValues.forEach((k, v) {
        if (v is Map) {
          map[k.toString()] =
              ParamStats.fromJson(Map<String, dynamic>.from(v));
        }
      });
    }

    final date = (json['date'] as num?)?.toInt() ?? 0;
    final dayName = json['dayName']?.toString() ?? '';
    final rawLabel = json['label']?.toString() ?? '';

    return DailyHistoryDayData(
      date: date,
      dateStr: json['dateStr']?.toString() ?? '',
      dayOfWeek: (json['dayOfWeek'] as num?)?.toInt() ?? 0,
      dayName: dayName,
      label: rawLabel.isNotEmpty
          ? rawLabel
          : '${_dayShort(dayName)}, ${date.toString().padLeft(2, '0')}',
      hasData: json['hasData'] == true,
      count: (json['count'] as num?)?.toInt() ?? 0,
      values: map,
    );
  }

  static String _dayShort(String dayName) {
    const map = {
      'Senin': 'Sen',
      'Selasa': 'Sel',
      'Rabu': 'Rab',
      'Kamis': 'Kam',
      'Jumat': 'Jum',
      'Sabtu': 'Sab',
      'Minggu': 'Min',
    };
    return map[dayName] ?? dayName;
  }
}