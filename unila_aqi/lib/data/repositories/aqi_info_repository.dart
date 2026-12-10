import 'package:unila_aqi/core/constants/colors.dart';
import 'package:unila_aqi/data/models/aqi_info.dart';

class AQIInfoRepository {
  Future<AQIInfo> getAQIInfo() async {
    return AQIInfo(
      title: 'Indeks Standar Pencemar Udara (ISPU)',
      description: 'ISPU adalah indeks yang digunakan untuk melaporkan kualitas udara. '
          'Indeks ini memberi tahu seberapa bersih atau tercemar udara pada suatu ruangan, '
          'serta dampak kesehatan dan tindakan yang disarankan.',
      icon: '🌤️',
      parameters: _getParameters(),
      categories: _getCategories(),
      units: _getUnits(),
    );
  }

  List<AQIParameter> _getParameters() {
    return [
      AQIParameter(
        name: 'PM2.5',
        abbreviation: 'PM2.5',
        description: 'Partikel halus dengan diameter 2,5 mikrometer atau lebih kecil. '
            'Sangat kecil dan dapat menembus jauh ke dalam paru-paru dan sistem peredaran darah.',
        unit: 'μg/m³',
        impact: 'Gangguan pernafasan, penyakit jantung, kanker paru-paru',
        source: 'Asap kendaraan, industri, kebakaran hutan, pembakaran sampah',
        safeRange: '0 – 15,5 μg/m³ (ISPU ≤ 50)',
        icon: '🏗️',
      ),
      AQIParameter(
        name: 'PM10',
        abbreviation: 'PM10',
        description: 'Partikel dengan diameter 10 mikrometer atau lebih kecil. '
            'Dapat terhirup dan masuk ke dalam sistem pernafasan.',
        unit: 'μg/m³',
        impact: 'Iritasi mata, hidung, tenggorokan, dan paru-paru',
        source: 'Debu jalanan, konstruksi, industri, serbuk sari',
        safeRange: '0 – 50 μg/m³ (ISPU ≤ 50)',
        icon: '🏗️',
      ),
      AQIParameter(
        name: 'Karbon Monoksida',
        abbreviation: 'CO',
        description: 'Gas tidak berbau dan tidak berwarna yang dihasilkan dari pembakaran bahan bakar yang tidak sempurna. '
            'Indikator utama kualitas udara dalam ruangan.',
        unit: 'µg/m³',
        impact: 'Sakit kepala, pusing, mual, gangguan kardiovaskular, penurunan kesadaran pada kadar tinggi.',
        source: 'Asap kendaraan, kompor gas, pemanas, mesin pembakaran.',
        safeRange: '0 – 4.000 µg/m³ (ISPU ≤ 50)',
        icon: '☁️',
      ),
      AQIParameter(
        name: 'Sulfur Dioksida',
        abbreviation: 'SO2',
        description: 'Gas tidak berwarna dengan bau menyengat yang dihasilkan dari pembakaran bahan bakar mengandung sulfur.',
        unit: 'µg/m³',
        impact: 'Iritasi saluran pernapasan, memperburuk asma dan bronkitis, iritasi mata dan tenggorokan.',
        source: 'Pembakaran bahan bakar fosil, asap kendaraan, kompor gas, ventilasi dari luar.',
        safeRange: '0 – 52 µg/m³ (ISPU ≤ 50)',
        icon: '🏭',
      ),
      AQIParameter(
        name: 'Ozon',
        abbreviation: 'O3',
        description: 'Gas yang terbentuk dari reaksi fotokimia atau berasal dari peralatan elektronik tertentu di dalam ruangan.',
        unit: 'µg/m³',
        impact: 'Iritasi saluran pernapasan, penurunan fungsi paru-paru, memperburuk asma.',
        source: 'Reaksi fotokimia di luar ruangan, printer, mesin fotokopi, air purifier tipe ozon.',
        safeRange: '0 – 120 µg/m³ (ISPU ≤ 50)',
        icon: '⚡',
      ),
      AQIParameter(
        name: 'Nitrogen Dioksida',
        abbreviation: 'NO2',
        description: 'Gas cokelat kemerahan berbau menyengat yang dihasilkan dari proses pembakaran pada suhu tinggi.',
        unit: 'µg/m³',
        impact: 'Iritasi saluran pernapasan, memperburuk asma dan infeksi pernapasan.',
        source: 'Kompor gas, pemanas berbahan bakar, asap rokok, asap kendaraan masuk lewat ventilasi.',
        safeRange: '0 – 80 µg/m³ (ISPU ≤ 50)',
        icon: '🚗',
      ),
      AQIParameter(
        name: 'Suhu',
        abbreviation: 'T',
        description: 'Ukuran panas atau dinginnya udara dalam ruangan. '
            'Suhu yang tepat meningkatkan kenyamanan dan produktivitas.',
        unit: '°C',
        impact: 'Ketidaknyamanan termal, dehidrasi, penurunan konsentrasi',
        source: 'Cuaca eksternal, peralatan elektronik, jumlah penghuni, AC/kipas',
        safeRange: '22,8 – <25,8 °C (Nyaman Optimal)',
        icon: '🌡️',
      ),
      AQIParameter(
        name: 'Kelembaban',
        abbreviation: 'RH',
        description: 'Jumlah uap air di udara. '
            'Kelembaban yang tepat penting untuk kesehatan pernafasan dan kenyamanan.',
        unit: '%',
        impact: 'Pertumbuhan jamur, alergi, kekeringan kulit dan saluran pernafasan',
        source: 'Aktivitas manusia, cuaca, AC, ventilasi',
        safeRange: '40 – 60 % (Baik)',
        icon: '💧',
      ),
    ];
  }

  // ============================================================
  // Kategori AQI/ISPU — Permen LHK No. P.14/MENLHK/SETJEN/KUM.1/7/2020
  // Warna diambil dari AppColors (single source of truth).
  // Range diselaraskan dengan backend aqiCalculator.js.
  // ============================================================
  
  List<AQICategory> _getCategories() {
    return [
      AQICategory(
        name: 'Baik',
        description:
            'Kualitas udara sangat baik, tidak menimbulkan risiko kesehatan',
        color: AppColors.aqiGood,
        min: 0,
        max: 50,
        healthEffect:
            'Kualitas udara sangat baik dan tidak menimbulkan dampak negatif bagi kesehatan manusia, hewan, maupun tumbuhan.',
        recommendation:
            'Aktivitas perkuliahan dapat berlangsung normal tanpa batasan durasi. Tidak diperlukan tindakan khusus.',
      ),
      AQICategory(
        name: 'Sedang',
        description:
            'Kualitas udara masih dapat diterima pada kesehatan manusia, hewan, dan tumbuhan',
        color: AppColors.aqiModerate,
        min: 51,
        max: 100,
        healthEffect:
            'Kualitas udara masih dapat diterima, namun kelompok sensitif (seperti penderita asma atau alergi) berpotensi mengalami keluhan ringan.',
        recommendation:
            'Perkuliahan tatap muka tetap aman dilakukan. Jaga kebersihan ruangan dari debu berlebih, dan kelompok sensitif disarankan menghindari posisi duduk di dekat jendela atau sumber polusi.',
      ),
      AQICategory(
        name: 'Tidak Sehat',
        description:
            'Tingkat kualitas udara bersifat merugikan pada manusia, hewan, dan tumbuhan',
        color: AppColors.aqiUnhealthySensitive,
        min: 101,
        max: 200,
        healthEffect:
            'Seluruh penghuni ruangan mulai berisiko mengalami gangguan kesehatan, sementara kelompok sensitif dapat mengalami dampak yang lebih serius.',
        recommendation:
            'Kurangi aktivitas fisik berat di dalam ruangan dan aktifkan air purifier bila tersedia. Pertimbangkan memindahkan kegiatan ke ruangan dengan ventilasi yang lebih baik.',
      ),
      AQICategory(
        name: 'Sangat Tidak Sehat',
        description:
            'Tingkat kualitas udara dapat meningkatkan risiko kesehatan pada sejumlah segmen populasi yang terpapar',
        color: AppColors.aqiUnhealthy,
        min: 201,
        max: 300,
        healthEffect:
            'Peringatan kesehatan serius, seluruh penghuni ruangan berisiko tinggi mengalami gangguan pernapasan dan iritasi.',
        recommendation:
            'Gunakan masker selama berada di dalam ruangan, nyalakan air purifier pada kecepatan maksimum, dan batasi durasi perkuliahan tatap muka.',
      ),
      AQICategory(
        name: 'Berbahaya',
        description:
            'Tingkat kualitas udara yang dapat merugikan kesehatan serius dan perlu penanganan cepat',
        color: AppColors.aqiHazardous,
        min: 301,
        max: 500,
        healthEffect:
            'Kondisi darurat kesehatan, berisiko menimbulkan dampak serius bagi seluruh penghuni ruangan tanpa terkecuali.',
        recommendation:
            'Hentikan seluruh aktivitas akademik tatap muka di ruangan ini dan alihkan sepenuhnya ke metode daring.',
      ),
    ];
  }

  List<UnitInfo> _getUnits() {
    return [
      UnitInfo(
        symbol: 'μg/m³',
        name: 'Mikrogram per Meter Kubik',
        description: 'Mengukur konsentrasi partikel atau gas dalam udara. '
            '1 μg/m³ = 0,000001 gram zat pencemar dalam 1 meter kubik udara.',
        example: 'PM2.5: 15 μg/m³ berarti ada 15 mikrogram partikel halus dalam 1 m³ udara',
      ),
      UnitInfo(
        symbol: '°C',
        name: 'Derajat Celsius',
        description: 'Skala suhu yang digunakan secara internasional. '
            '0°C adalah titik beku air, 100°C adalah titik didih air.',
        example: 'Suhu ruangan nyaman optimal: 22,8 – <25,8 °C',
      ),
      UnitInfo(
        symbol: '%',
        name: 'Persen',
        description: 'Mengukur kelembaban relatif udara. '
            '100% berarti udara jenuh dengan uap air.',
        example: 'Kelembaban ruangan baik: 40 – 60 %',
      ),
      
    ];
  }
}