import 'package:flutter/material.dart';
import '../../../data/models/room.dart';
import '../../../core/utils/helpers.dart';

class RoomCard extends StatelessWidget {
  final Room room;
  final VoidCallback? onTap;

  const RoomCard({
    super.key,
    required this.room,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final aqi = room.currentAQI;
    final aqiColor = Helpers.getAQIColor(aqi);
    final aqiLabel = Helpers.getAQILabel(aqi);
    final hasAnyData = room.hasAnyData;
    final dominantPollutant = Helpers.getDominantPollutant(room.currentData);

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 0),
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          room.name,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF212529),
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          room.buildingName,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF6C757D),
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: aqiColor.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: aqiColor),
                    ),
                    child: Text(
                      aqiLabel,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: aqiColor,
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 16),

              // AQI Display — no_data & error jadi grey
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: aqiColor,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        Helpers.formatAQI(aqi),
                        style: const TextStyle(
                          fontSize: 64,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                          height: 0.9,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.2),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        aqi == null ? 'TIDAK ADA DATA' : 'INDEKS KUALITAS UDARA',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 20),

              // Grid param dinamis — card yang null otomatis hilang
              GridView.count(
                physics: const NeverScrollableScrollPhysics(),
                shrinkWrap: true,
                crossAxisCount: 3,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 1.1,
                children: [
                  if (room.currentData.hasPM25)
                    _buildParameterCell(
                      label: 'PM2.5',
                      value: Helpers.formatSensorValue(room.currentData.pm25),
                      unit: 'µg/m³',
                      status: Helpers.getPM25Status(room.currentData.pm25),
                      color: Helpers.getPM25Color(room.currentData.pm25),
                      isDominant: dominantPollutant == 'pm25',
                    ),
                  if (room.currentData.hasPM10)
                    _buildParameterCell(
                      label: 'PM10',
                      value: Helpers.formatSensorValue(room.currentData.pm10),
                      unit: 'µg/m³',
                      status: Helpers.getPM10Status(room.currentData.pm10),
                      color: Helpers.getPM10Color(room.currentData.pm10),
                      isDominant: dominantPollutant == 'pm10',
                    ),
                  if (room.currentData.hasCO)
                    _buildParameterCell(
                      label: 'CO',
                      value: Helpers.formatSensorValue(room.currentData.co),
                      unit: 'µg/m³',
                      status: Helpers.getCOStatus(room.currentData.co),
                      color: Helpers.getCOColor(room.currentData.co),
                      isDominant: dominantPollutant == 'co',
                    ),
                  if (room.currentData.hasSO2)
                    _buildParameterCell(
                      label: 'SO2',
                      value: Helpers.formatSensorValue(room.currentData.so2),
                      unit: 'µg/m³',
                      status: Helpers.getSO2Status(room.currentData.so2),
                      color: Helpers.getSO2Color(room.currentData.so2),
                      isDominant: dominantPollutant == 'so2',
                    ),
                  if (room.currentData.hasO3)
                    _buildParameterCell(
                      label: 'O3',
                      value: Helpers.formatSensorValue(room.currentData.o3),
                      unit: 'µg/m³',
                      status: Helpers.getO3Status(room.currentData.o3),
                      color: Helpers.getO3Color(room.currentData.o3),
                      isDominant: dominantPollutant == 'o3',
                    ),
                  if (room.currentData.hasNO2)
                    _buildParameterCell(
                      label: 'NO2',
                      value: Helpers.formatSensorValue(room.currentData.no2),
                      unit: 'µg/m³',
                      status: Helpers.getNO2Status(room.currentData.no2),
                      color: Helpers.getNO2Color(room.currentData.no2),
                      isDominant: dominantPollutant == 'no2',
                    ),
                  if (room.currentData.hasTemperature)
                    _buildParameterCell(
                      label: 'SUHU',
                      value: Helpers.formatSensorValue(room.currentData.temperature),
                      unit: '°C',
                      status: Helpers.getTemperatureStatus(
                          room.currentData.temperature),
                      color: Helpers.getTemperatureColor(
                          room.currentData.temperature),
                    ),
                  if (room.currentData.hasHumidity)
                    _buildParameterCell(
                      label: 'LEMBAB',
                      value: Helpers.formatSensorValue(room.currentData.humidity),
                      unit: '%',
                      status: Helpers.getHumidityStatus(
                          room.currentData.humidity),
                      color: Helpers.getHumidityColor(
                          room.currentData.humidity),
                    ),
                  _buildLastUpdateCell(room),
                ],
              ),

              const SizedBox(height: 12),

              // Footer — semua ruangan kini bersumber dari device IoT
              Row(
                mainAxisAlignment: MainAxisAlignment.start,
                children: [
                  
                  if (!hasAnyData && aqi == null)
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: Text(
                        'Belum ada data dari perangkat',
                        style: TextStyle(
                          fontSize: 10,
                          color: Colors.grey[600],
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildParameterCell({
    required String label,
    required String value,
    required String unit,
    required String status,
    required Color color,
    bool isDominant = false,
  }) {
    final badgeIconColor =
        color.computeLuminance() > 0.5 ? const Color(0xFFB45309) : color;

    return Container(
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(12),
        boxShadow: const [
          BoxShadow(color: Colors.black12, blurRadius: 4, offset: Offset(0, 2)),
        ],
      ),
      child: Stack(
        children: [
          Center(
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: Colors.white.withOpacity(0.9),
                    ),
                  ),
                  const SizedBox(height: 4),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          value,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(width: 2),
                        Text(
                          unit,
                          style: TextStyle(
                            fontSize: 9,
                            color: Colors.white.withOpacity(0.8),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.2),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        status,
                        style: const TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                        maxLines: 1,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (isDominant)
            Positioned(
              top: 6,
              right: 6,
              child: Tooltip(
                message: 'Polutan dominan penentu ISPU',
                child: Container(
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.18),
                        blurRadius: 3,
                        offset: const Offset(0, 1),
                      ),
                    ],
                  ),
                  child: Center(
                    child: Icon(
                      Icons.priority_high_rounded,
                      size: 13,
                      color: badgeIconColor,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildLastUpdateCell(Room room) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFF8F9FA),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE9ECEF)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Builder(
          builder: (context) {
            final updateInfo =
                Helpers.formatCompactLastUpdate(room.currentData.updatedAt);
            final label = updateInfo['label'] ?? '';
            final time = updateInfo['time'] ?? '';
            final topLabel = label == 'HARI INI' ? 'UPDATE' : label;

            return Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const SizedBox(height: 4),
                Text(
                  topLabel,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: Colors.grey[700],
                    letterSpacing: 0.3,
                  ),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                Text(
                  time,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF212529),
                  ),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}