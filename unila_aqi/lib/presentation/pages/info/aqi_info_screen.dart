import 'package:flutter/material.dart';
import '../../../data/repositories/aqi_info_repository.dart';
import '../../../data/models/aqi_info.dart';
import '../../../core/constants/colors.dart';

class AQIInfoScreen extends StatefulWidget {
  const AQIInfoScreen({super.key});

  @override
  State<AQIInfoScreen> createState() => _AQIInfoScreenState();
}

class _AQIInfoScreenState extends State<AQIInfoScreen> {
  static const double _guidePreviewMaxHeight = 420.0;

  static const List<String> _guideImageAssets = [
    'assets/images/dashboard.jpeg',
    'assets/images/room_card.jpeg',
    'assets/images/appbar.jpeg',
    'assets/images/red_indicator.jpeg',
    'assets/images/search1.jpeg',
    'assets/images/search2.jpeg',
    'assets/images/filter1.jpeg',
    'assets/images/filter2.jpeg',
    'assets/images/sort.jpeg',
    'assets/images/drawer_pengunjung.jpeg',
    'assets/images/room_detail.jpeg',
    'assets/images/rekomendasi_keseahtan1.jpeg',
    'assets/images/rekomendasi_keseahtan2.jpeg',
    'assets/images/grafik24jam.jpeg',
    'assets/images/grafikharian.jpg',
    'assets/images/grafiktrend.png',
    'assets/images/notifikasi.jpeg',
    'assets/images/prefrensi.png',
    'assets/images/notif.png',
    'assets/images/switchtampil.png',
    'assets/images/preferensiruangan.png',
  ];

  static int? _precachedGuideHeight;
  static bool _isPrecachingGuides = false;

  final AQIInfoRepository _repository = AQIInfoRepository();
  AQIInfo? _aqiInfo;
  bool _isLoading = true;
  String? _error;
  bool _precacheScheduled = false;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_precacheScheduled) {
      _precacheScheduled = true;
      final targetHeight = _previewCacheHeight(context);
      if (_precachedGuideHeight != targetHeight && !_isPrecachingGuides) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _precacheGuideImages(targetHeight);
          }
        });
      }
    }
  }

  int _previewCacheHeight(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return (_guidePreviewMaxHeight * dpr).round().clamp(420, 1080);
  }

  Future<void> _precacheGuideImages(int targetHeight) async {
    _isPrecachingGuides = true;
    try {
      const batchSize = 3;
      for (var i = 0; i < _guideImageAssets.length; i += batchSize) {
        if (!mounted) return;
        final end = (i + batchSize > _guideImageAssets.length)
            ? _guideImageAssets.length
            : i + batchSize;
        final batch = _guideImageAssets.sublist(i, end);
        await Future.wait(
          batch.map(
            (path) => precacheImage(
              ResizeImage(AssetImage(path), height: targetHeight),
              context,
              onError: (_, __) {},
            ),
          ),
        );
      }
      _precachedGuideHeight = targetHeight;
    } finally {
      _isPrecachingGuides = false;
    }
  }

  Future<void> _loadData() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final info = await _repository.getAQIInfo();
      if (!mounted) return;
      setState(() {
        _aqiInfo = info;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bantuan & Informasi'),
        centerTitle: true,
      ),
      backgroundColor: const Color(0xFFF8FAFC),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? _buildErrorState()
              : _buildContent(),
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.error_outline, size: 64, color: AppColors.textHint),
            const SizedBox(height: 16),
            const Text('Gagal memuat informasi', style: TextStyle(fontSize: 16)),
            const SizedBox(height: 16),
            ElevatedButton(onPressed: _loadData, child: const Text('Coba Lagi')),
          ],
        ),
      ),
    );
  }

  Widget _buildContent() {
    final info = _aqiInfo!;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        _buildIntroBanner(),
        const SizedBox(height: 20),
        _ExpandableSection(
          emoji: '📖',
          title: 'Apa itu ISPU?',
          color: AppColors.primary,
          child: _buildWhatIsAQI(info),
        ),
        _ExpandableSection(
          emoji: '📊',
          title: 'Parameter yang Dimonitor',
          color: AppColors.primary,
          child: _buildParameters(info),
        ),
        _ExpandableSection(
          emoji: '🎨',
          title: 'Kategori Kualitas Udara',
          color: AppColors.primary,
          child: _buildCategories(info),
        ),
        _ExpandableSection(
          emoji: '📏',
          title: 'Penjelasan Satuan',
          color: AppColors.primary,
          child: _buildUnits(info),
        ),
        _ExpandableSection(
          emoji: '🏥',
          title: 'Dampak Kesehatan & Rekomendasi',
          color: AppColors.primary,
          child: _buildHealth(info),
        ),
        _ExpandableSection(
          emoji: '🔄',
          title: 'Cara Menggunakan Aplikasi',
          color: AppColors.primary,
          child: _buildHowToRead(),
        ),
        _ExpandableSection(
          emoji: '❓',
          title: 'FAQ',
          color: AppColors.primary,
          child: _buildFAQ(),
        ),
        _ExpandableSection(
          emoji: 'ℹ️',
          title: 'Tentang Aplikasi',
          color: AppColors.primary,
          child: _buildAbout(),
        ),
      ],
    );
  }

  // ============================================================
  // INTRO BANNER
  // ============================================================
  Widget _buildIntroBanner() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: AppColors.primaryGradient,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withOpacity(0.25),
            blurRadius: 12,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.25),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(Icons.help_outline_rounded,
                color: Colors.white, size: 28),
          ),
          const SizedBox(width: 14),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Pusat Bantuan',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    fontFamily: 'Inter',
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  'Ketuk tiap bagian di bawah untuk membuka penjelasan.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: Colors.white,
                    height: 1.4,
                    fontFamily: 'Inter',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // 1. APA ITU AQI/ISPU?
  // ============================================================
  Widget _buildWhatIsAQI(AQIInfo info) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _paragraph(
          'ISPU (Indeks Standar Pencemar Udara) '
          'adalah angka tanpa satuan yang menunjukkan seberapa bersih atau '
          'tercemar udara pada suatu lokasi, serta dampak kesehatannya.',
        ),
        const SizedBox(height: 12),
        _paragraph(
          'Nilai ISPU dikelompokkan '
          'menjadi 5 kategori, yaitu Baik, Sedang, Tidak Sehat, Sangat Tidak Sehat, '
          'dan Berbahaya.',
        ),
        const SizedBox(height: 12),
        _paragraph(
          'ISPU dihitung dari konsentrasi partikel (PM2.5, PM10) dan gas (CO, SO2, NO2, O3) '
          'pencemar udara yang terukur oleh perangkat. Semakin tinggi '
          'konsentrasi parameter tersebut, semakin tinggi nilai ISPU dan semakin '
          'besar risiko kesehatan bagi penghuni ruangan.',
        ),
        const SizedBox(height: 12),
        _paragraph(
          'Setiap parameter partikel dan gas menghasilkan nilai ISPU tersendiri. Nilai ISPU ruangan diambil dari parameter kritis atau parameter dengan nilai ISPU tertinggi.',
        ),
        const SizedBox(height: 16),
        _subheading('Tabel Breakpoint PM2.5'),
        const SizedBox(height: 12),
        _breakpointTable(
          headers: const ['ISPU (Ib)', 'ISPU (Ia)', 'Kons. (Xb)', 'Kons. (Xa)'],
          rows: const [
            ['0', '50', '0', '15,5'],
            ['50', '100', '15,5', '55,4'],
            ['100', '200', '55,4', '150,4'],
            ['200', '300', '150,4', '250,4'],
            ['300', '500', '250,4', '500'],
          ],
          unit: 'μg/m³',
        ),
        const SizedBox(height: 16),
        _subheading('Tabel Breakpoint PM10'),
        const SizedBox(height: 12),
        _breakpointTable(
          headers: const ['ISPU (Ib)', 'ISPU (Ia)', 'Kons. (Xb)', 'Kons. (Xa)'],
          rows: const [
            ['0', '50', '0', '50'],
            ['50', '100', '50', '150'],
            ['100', '200', '150', '350'],
            ['200', '300', '350', '420'],
            ['300', '500', '420', '500'],
          ],
          unit: 'μg/m³',
        ),
        const SizedBox(height: 16),
        _subheading('Tabel Breakpoint SO2'),
        const SizedBox(height: 12),
        _breakpointTable(
          headers: const ['ISPU (Ib)', 'ISPU (Ia)', 'Kons. (Xb)', 'Kons. (Xa)'],
          rows: const [
            ['0', '50', '0', '52'],
            ['50', '100', '52', '180'],
            ['100', '200', '180', '400'],
            ['200', '300', '400', '800'],
            ['300', '500', '800', '1.200'],
          ],
          unit: 'μg/m³',
        ),
        const SizedBox(height: 16),
        _subheading('Tabel Breakpoint CO'),
        const SizedBox(height: 12),
        _breakpointTable(
          headers: const ['ISPU (Ib)', 'ISPU (Ia)', 'Kons. (Xb)', 'Kons. (Xa)'],
          rows: const [
            ['0', '50', '0', '4.000'],
            ['50', '100', '4.000', '8.000'],
            ['100', '200', '8.000', '15.000'],
            ['200', '300', '15.000', '30.000'],
            ['300', '500', '30.000', '45.000'],
          ],
          unit: 'μg/m³',
        ),
        const SizedBox(height: 16),
        _subheading('Tabel Breakpoint O3'),
        const SizedBox(height: 12),
        _breakpointTable(
          headers: const ['ISPU (Ib)', 'ISPU (Ia)', 'Kons. (Xb)', 'Kons. (Xa)'],
          rows: const [
            ['0', '50', '0', '120'],
            ['50', '100', '120', '235'],
            ['100', '200', '235', '400'],
            ['200', '300', '400', '800'],
            ['300', '500', '800', '1.000'],
          ],
          unit: 'μg/m³',
        ),
        const SizedBox(height: 16),
        _subheading('Tabel Breakpoint NO2'),
        const SizedBox(height: 12),
        _breakpointTable(
          headers: const ['ISPU (Ib)', 'ISPU (Ia)', 'Kons. (Xb)', 'Kons. (Xa)'],
          rows: const [
            ['0', '50', '0', '80'],
            ['50', '100', '80', '200'],
            ['100', '200', '200', '1.130'],
            ['200', '300', '1.130', '2.260'],
            ['300', '500', '2.260', '3.000'],
          ],
          unit: 'μg/m³',
        ),
        const SizedBox(height: 16),
        _subheading('Rumus ISPU'),
        const SizedBox(height: 12),
        _codeBox(
          'I = ((Ia − Ib) / (Xa − Xb)) × (Xx − Xb) + Ib',
        ),
        const SizedBox(height: 12),
        _paragraph('Keterangan:'),
        const SizedBox(height: 8),
        _bulletList([
          'I  = ISPU terhitung',
          'Ia = ISPU batas atas pada segmen',
          'Ib = ISPU batas bawah pada segmen',
          'Xa = Konsentrasi ambien batas atas (μg/m³)',
          'Xb = Konsentrasi ambien batas bawah (μg/m³)',
          'Xx = Konsentrasi ambien nyata hasil pengukuran (μg/m³)',
        ]),
        const SizedBox(height: 12),
        _subheading('Contoh Perhitungan'),
        const SizedBox(height: 12),
        _paragraph(
          'Diketahui pada suatu ruangan terdapat dua partikel pencemar udara yang dilakukan pengukuran, yaitu PM2.5 dan PM10. '
          'PM2.5 pada ruangan tersebut adalah 31 μg/m³. Berdasarkan pada tabel breakpoint PM2.5, nilai ini berada pada segmen '
          'kedua, yaitu 15,5 sampai 55,4 μg/m³, sehingga:',
        ),
        const SizedBox(height: 8),
        _bulletList([
          'Xb = 15,5',
          'Xa = 55,4',
          'Ib = 50',
          'Ia = 100',
        ]),
        const SizedBox(height: 8),
        _codeBox(
          'I = ((100 − 50) / (55,4 − 15,5)) × (31 − 15,5) + 50\n'
          '  = (50 / 39,9) × 15,5 + 50\n'
          '  = 19,423 + 50\n'
          '  = 69,42 (Kategori Sedang)',
        ),
        const SizedBox(height: 12),
        _paragraph(
          'Sementara itu, nilai konsentrasi pada PM10 di ruangan tersebut adalah 30 μg/m³, pada tabel breakpoint PM10, nilai ini berada pada segmen pertama '
          'yaitu 0 sampai 50 μg/m³, sehingga:',
        ),
        const SizedBox(height: 8),
        _bulletList([
          'Xb = 0',
          'Xa = 50',
          'Ib = 0',
          'Ia = 50',
        ]),
        const SizedBox(height: 8),
        _codeBox(
          'I = ((50 − 0) / (50 − 0)) × (30 − 0) + 0\n'
          '  = 30 (Kategori Baik)',
        ),
        const SizedBox(height: 12),
        _paragraph(
          'Maka, nilai ISPU ruangan tersebut diambil dari nilai parameter kritis atau nilai tertinggi diantara jenis partikel (dan jenis gas jika ada) yang dilakukan pengukuran, '
          'yaitu PM2.5 dengan nilai 69,42. Maka, ISPU ruangan tersebut adalah 69,42 dengan kategori Sedang.',
        ),
      ],
    );
  }

  // ============================================================
  // 2. PARAMETER YANG DIMONITOR (konteks dalam ruangan)
  // ============================================================
  Widget _buildParameters(AQIInfo info) {
    final indoorParams = <AQIParameter>[
      AQIParameter(
        name: 'PM2.5',
        abbreviation: 'PM2.5',
        description:
            'Partikel halus berukuran ≤ 2,5 mikrometer yang melayang di udara '
            'ruangan. Di dalam ruangan, ini berasal dari asap rokok, '
            'uap memasak, printer, lilin, dan debu halus yang tersuspensi. '
            'Ukurannya sangat kecil sehingga dapat menembus jauh ke dalam '
            'paru-paru dan masuk ke sistem peredaran darah.',
        unit: 'μg/m³',
        impact:
            'Iritasi saluran pernapasan, memperburuk asma, risiko penyakit '
            'kardiovaskular, penurunan fungsi paru-paru.',
        source:
            'Asap rokok, uap memasak, printer, lilin, debu furnitur, VOC '
            'dari cat/furnitur baru, partikel dari ventilasi.',
        safeRange: '0 – 15,5 μg/m³ (ISPU ≤ 50)',
        icon: '🏗️',
      ),
      AQIParameter(
        name: 'PM10',
        abbreviation: 'PM10',
        description:
            'Partikel berukuran ≤ 10 mikrometer yang tersuspensi di udara '
            'ruangan. Di dalam ruangan, partikel ini berasal dari debu lantai, '
            'serat kain, spora jamur, dan partikel dari luar yang masuk '
            'melalui pintu/jendela/ventilasi.',
        unit: 'μg/m³',
        impact:
            'Iritasi mata, hidung, tenggorokan, dan saluran pernapasan bagian '
            'atas dan memperburuk individu dengan alergi debu.',
        source:
            'Debu lantai dan meja, serat kain, spora jamur, partikel '
            'masuk dari ventilasi.',
        safeRange: '0 – 50 μg/m³ (ISPU ≤ 50)',
        icon: '🏗️',
      ),
      AQIParameter(
        name: 'Karbon Monoksida',
        abbreviation: 'CO',
        description:
            'Gas tidak berbau dan tidak berwarna hasil pembakaran tidak sempurna. '
            'Di dalam ruangan, gas ini bisa berasal dari kompor, pemanas, atau masuknya asap kendaraan dari luar.',
        unit: 'µg/m³',
        impact:
            'Sakit kepala, pusing, mual, memperburuk kondisi jantung.',
        source:
            'Kompor gas, asap kendaraan masuk, sistem ventilasi yang buruk.',
        safeRange: '0 – 4.000 µg/m³ (ISPU ≤ 50)',
        icon: '☁️',
      ),
      AQIParameter(
        name: 'Sulfur Dioksida',
        abbreviation: 'SO2',
        description:
            'Gas tidak berwarna dengan bau menyengat yang dihasilkan dari '
            'pembakaran bahan bakar fosil yang mengandung sulfur (batu bara, '
            'minyak). Di dalam ruangan, SO2 dapat berasal dari asap kendaraan '
            'yang masuk melalui ventilasi, kompor gas, atau pembakaran lilin.',
        unit: 'μg/m³',
        impact:
            'Iritasi saluran pernapasan, memperburuk asma dan bronkitis, '
            'iritasi mata dan tenggorokan, penurunan fungsi paru-paru.',
        source:
            'Pembakaran bahan bakar fosil, asap kendaraan, kompor gas, '
            'pembakaran lilin, ventilasi dari luar.',
        safeRange: '0 – 52 μg/m³ (ISPU ≤ 50)',
        icon: '🏭',
      ),
      AQIParameter(
        name: 'Nitrogen Dioksida',
        abbreviation: 'NO2',
        description:
            'Gas cokelat kemerahan dengan bau menyengat yang dihasilkan dari '
            'pembakaran pada suhu tinggi (mesin kendaraan, pembangkit listrik). '
            'Di dalam ruangan, NO2 dapat berasal dari kompor gas, pemanas '
            'ruangan, asap rokok, dan asap kendaraan yang masuk melalui '
            'ventilasi.',
        unit: 'μg/m³',
        impact:
            'Iritasi saluran pernapasan, memperburuk asma dan infeksi '
            'pernapasan, penurunan fungsi paru-paru pada paparan jangka panjang.',
        source:
            'Kompor gas, pemanas ruangan berbahan bakar, asap rokok, '
            'asap kendaraan, sistem ventilasi yang buruk.',
        safeRange: '0 – 80 μg/m³ (ISPU ≤ 50)',
        icon: '🚗',
      ),
      AQIParameter(
        name: 'Ozon',
        abbreviation: 'O3',
        description:
            'Gas yang terbentuk dari reaksi fotokimia antara nitrogen oksida '
            '(NOx) dan senyawa organik volatil (VOC) dengan bantuan sinar '
            'matahari. Di dalam ruangan, O3 dapat berasal dari peralatan '
            'elektronik seperti printer, mesin fotokopi, dan air purifier '
            'yang menghasilkan ozon, atau masuk dari luar.',
        unit: 'μg/m³',
        impact:
            'Iritasi saluran pernapasan, penurunan fungsi paru-paru, '
            'memperburuk asma, nyeri dada saat bernapas dalam.',
        source:
            'Reaksi fotokimia di luar ruangan, peralatan elektronik '
            '(printer, fotokopi), air purifier tipe ozon, ventilasi dari luar.',
        safeRange: '0 – 120 μg/m³ (ISPU ≤ 50)',
        icon: '⚡',
      ),
      AQIParameter(
        name: 'Suhu',
        abbreviation: 'T',
        description:
            'Ukuran panas atau dinginnya udara dalam ruangan. Suhu yang tepat '
            'meningkatkan kenyamanan termal, konsentrasi, dan produktivitas '
            'saat belajar atau bekerja.',
        unit: '°C',
        impact:
            'Ketidaknyamanan termal, dehidrasi, penurunan konsentrasi, kedinginan atau kepanasan.',
        source:
            'Cuaca eksternal, peralatan elektronik, jumlah orang dalam ruangan, '
            'AC / kipas / pemanas.',
        safeRange: '22,8 – <25,8 °C (Nyaman Optimal)',
        icon: '🌡️',
      ),
      AQIParameter(
        name: 'Kelembaban',
        abbreviation: 'RH',
        description:
            'Jumlah uap air di udara ruangan. Kelembaban yang tepat penting '
            'untuk kesehatan pernapasan dan mencegah pertumbuhan jamur di '
            'dinding, plafon, atau unit AC.',
        unit: '%',
        impact:
            'Pertumbuhan jamur & tungau (terlalu lembab), alergi, iritasi / kekeringan saluran pernapasan (terlalu kering).',
        source:
            'Aktivitas manusia (bernafas, berkeringat), AC, ventilasi, cuaca.',
        safeRange: '40 – 60 % (Baik)',
        icon: '💧',
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
                ...indoorParams.map(_buildParameterCard),
      ],
    );
  }

  Widget _buildParameterCard(AQIParameter p) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(p.icon, style: const TextStyle(fontSize: 22)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.name,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        fontFamily: 'Inter',
                      ),
                    ),
                    Text(
                      '${p.abbreviation} • ${p.unit}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textHint,
                        fontFamily: 'Inter',
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            p.description,
            textAlign: TextAlign.justify,
            style: const TextStyle(
              fontSize: 13,
              height: 1.5,
              color: AppColors.textSecondary,
              fontFamily: 'Inter',
            ),
          ),
          const SizedBox(height: 10),
          _infoRow('🏥 Dampak', p.impact),
          _infoRow('📊 Sumber', p.source),
          _infoRow('✅ Aman', p.safeRange),
        ],
      ),
    );
  }

  // ============================================================
  // 3. KATEGORI KUALITAS UDARA
  // ============================================================
  Widget _buildCategories(AQIInfo info) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _subheading('Kategori ISPU'),
        const SizedBox(height: 16),
        ...info.categories.map(_buildCategoryRow),
        const SizedBox(height: 16),
        _subheading('Kategori Parameter'),
        const SizedBox(height: 16),
        _parameterCategoryTable(
          title: 'PM2.5 (μg/m³)',
          rows: const [
            {'range': '0 – 15,5', 'label': 'Baik', 'color': AppColors.aqiGood},
            {'range': '>15,5 – 55,4', 'label': 'Sedang', 'color': AppColors.aqiModerate},
            {'range': '>55,4 – 150,4', 'label': 'Tidak Sehat', 'color': AppColors.aqiUnhealthySensitive},
            {'range': '>150,4 – 250,4', 'label': 'Sangat Tidak Sehat', 'color': AppColors.aqiUnhealthy},
            {'range': '> 250,4', 'label': 'Berbahaya', 'color': AppColors.aqiHazardous},
          ],
        ),
        _parameterCategoryTable(
          title: 'PM10 (μg/m³)',
          rows: const [
            {'range': '0 – 50', 'label': 'Baik', 'color': AppColors.aqiGood},
            {'range': '>50 – 150', 'label': 'Sedang', 'color': AppColors.aqiModerate},
            {'range': '>150 – 350', 'label': 'Tidak Sehat', 'color': AppColors.aqiUnhealthySensitive},
            {'range': '>350 – 420', 'label': 'Sangat Tidak Sehat', 'color': AppColors.aqiUnhealthy},
            {'range': '> 420', 'label': 'Berbahaya', 'color': AppColors.aqiHazardous},
          ],
        ),
        _parameterCategoryTable(
          title: 'CO (µg/m³)',
          rows: const [
            {'range': '0 – 4.000', 'label': 'Baik', 'color': AppColors.aqiGood},
            {'range': '>4.000 – 8.000', 'label': 'Sedang', 'color': AppColors.aqiModerate},
            {'range': '>8.000 – 15.000', 'label': 'Tidak Sehat', 'color': AppColors.aqiUnhealthySensitive},
            {'range': '>15.000 – 30.000', 'label': 'Sangat Tidak Sehat', 'color': AppColors.aqiUnhealthy},
            {'range': '> 30.000', 'label': 'Berbahaya', 'color': AppColors.aqiHazardous},
          ],
        ),
        _parameterCategoryTable(
          title: 'SO2 (μg/m³)',
          rows: const [
            {'range': '0 – 52', 'label': 'Baik', 'color': AppColors.aqiGood},
            {'range': '>52 – 180', 'label': 'Sedang', 'color': AppColors.aqiModerate},
            {'range': '>180 – 400', 'label': 'Tidak Sehat', 'color': AppColors.aqiUnhealthySensitive},
            {'range': '>400 – 800', 'label': 'Sangat Tidak Sehat', 'color': AppColors.aqiUnhealthy},
            {'range': '> 800', 'label': 'Berbahaya', 'color': AppColors.aqiHazardous},
          ],
        ),
        _parameterCategoryTable(
          title: 'O3 (μg/m³)',
          rows: const [
            {'range': '0 – 120', 'label': 'Baik', 'color': AppColors.aqiGood},
            {'range': '>120 – 235', 'label': 'Sedang', 'color': AppColors.aqiModerate},
            {'range': '>235 – 400', 'label': 'Tidak Sehat', 'color': AppColors.aqiUnhealthySensitive},
            {'range': '>400 – 800', 'label': 'Sangat Tidak Sehat', 'color': AppColors.aqiUnhealthy},
            {'range': '> 800', 'label': 'Berbahaya', 'color': AppColors.aqiHazardous},
          ],
        ),
        _parameterCategoryTable(
          title: 'NO2 (μg/m³)',
          rows: const [
            {'range': '0 – 80', 'label': 'Baik', 'color': AppColors.aqiGood},
            {'range': '>80 – 200', 'label': 'Sedang', 'color': AppColors.aqiModerate},
            {'range': '>200 – 1.130', 'label': 'Tidak Sehat', 'color': AppColors.aqiUnhealthySensitive},
            {'range': '>1.130 – 2.260', 'label': 'Sangat Tidak Sehat', 'color': AppColors.aqiUnhealthy},
            {'range': '> 2.260', 'label': 'Berbahaya', 'color': AppColors.aqiHazardous},
          ],
        ),
        _parameterCategoryTable(
          title: 'Suhu (°C)',
          rows: const [
            {'range': '< 20,5', 'label': 'Dingin', 'color': AppColors.aqiUnhealthy},
            {'range': '20,5 – <22,8', 'label': 'Sejuk Nyaman', 'color': AppColors.warning},
            {'range': '22,8 – <25,8', 'label': 'Nyaman Optimal', 'color': AppColors.aqiGood},
            {'range': '25,8 – 27,1', 'label': 'Hangat Nyaman', 'color': AppColors.warning},
            {'range': '> 27,1', 'label': 'Panas', 'color': AppColors.aqiUnhealthy},
          ],
        ),
        _parameterCategoryTable(
          title: 'Kelembaban (%)',
          rows: const [
            {'range': '< 40', 'label': 'Kurang Lembab', 'color': AppColors.aqiUnhealthy},
            {'range': '40 – 60', 'label': 'Baik', 'color': AppColors.aqiGood},
            {'range': '> 60', 'label': 'Lembab', 'color': AppColors.aqiUnhealthy},
          ],
        ),
      ],
    );
  }

  String _formatCategoryRange(AQICategory c) {
    if (c.min <= 0) return '0 – ${c.max}';
    return '>${c.min - 1} – ${c.max}';
  }

  Widget _buildCategoryRow(AQICategory c) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: c.color.withOpacity(0.08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Container(
            width: 14,
            height: 14,
            decoration: BoxDecoration(color: c.color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              c.name,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: c.color,
                fontFamily: 'Inter',
              ),
            ),
          ),
          Text(
            _formatCategoryRange(c),
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              fontFamily: 'Inter',
            ),
          ),
        ],
      ),
    );
  }

  Widget _parameterCategoryTable({
    required String title,
    required List<Map<String, dynamic>> rows,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              fontFamily: 'Inter',
            ),
          ),
          const SizedBox(height: 8),
          ...rows.map((r) {
            final color = r['color'] as Color;
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      r['range'] as String,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textSecondary,
                        fontFamily: 'Inter',
                      ),
                    ),
                  ),
                  Text(
                    r['label'] as String,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: color,
                      fontFamily: 'Inter',
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  // ============================================================
  // 4. PENJELASAN SATUAN
  // ============================================================
  Widget _buildUnits(AQIInfo info) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ...info.units.map(
          (u) => Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        u.symbol,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                          fontFamily: 'Inter',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        u.name,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          fontFamily: 'Inter',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  u.description,
                  style: const TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: AppColors.textSecondary,
                    fontFamily: 'Inter',
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Contoh: ${u.example}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontStyle: FontStyle.italic,
                    color: AppColors.textHint,
                    fontFamily: 'Inter',
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ============================================================
  // 5. DAMPAK KESEHATAN & REKOMENDASI (diselaraskan dengan helpers.dart)
  // ============================================================
  Widget _buildHealth(AQIInfo info) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        
        _subheading('Dampak ISPU pada Ruangan'),
        const SizedBox(height: 16),
        ...info.categories.map(
          (c) => Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: c.color.withOpacity(0.06),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 12,
                      height: 12,
                      decoration:
                          BoxDecoration(color: c.color, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      c.name,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: c.color,
                        fontFamily: 'Inter',
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '(${_formatCategoryRange(c)})',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textHint,
                        fontFamily: 'Inter',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                _infoRow('👥 Efek', c.healthEffect),
                _infoRow('💡 Saran', _indoorAqiRecommendation(c.min, c.max)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        _subheading('Rekomendasi per Parameter'),
        const SizedBox(height: 16),
        _buildParameterRecommendationCard(
          title: 'PM2.5 (μg/m³)',
          rows: const [
            {
              'range': '0 – 15,5',
              'color': AppColors.aqiGood,
              'rec':
                  'Aman untuk aktivitas perkuliahan normal. Tetap jaga kebersihan lantai dan meja.',
            },
            {
              'range': '>15,5 – 55,4',
              'color': AppColors.aqiModerate,
              'rec':
                  'Aktifkan air purifier bila tersedia dan hindari aktivitas yang menimbulkan debu.',
            },
            {
              'range': '>55,4 – 150,4',
              'color': AppColors.aqiUnhealthySensitive,
              'rec':
                  'Nyalakan air purifier dan disarankan mengenakan masker selama berada di ruangan.',
            },
            {
              'range': '>150,4 – 250,4',
              'color': AppColors.aqiUnhealthy,
              'rec':
                  'Gunakan masker selama di dalam ruangan dan atur air purifier pada kecepatan maksimum.',
            },
            {
              'range': '> 250,4',
              'color': AppColors.aqiHazardous,
              'rec':
                  'Hentikan aktivitas tatap muka dan segera evakuasi ruangan bila diperlukan.',
            },
          ],
        ),
        _buildParameterRecommendationCard(
          title: 'PM10 (μg/m³)',
          rows: const [
            {
              'range': '0 – 50',
              'color': AppColors.aqiGood,
              'rec':
                  'Aman untuk aktivitas perkuliahan normal. Tetap jaga kebersihan lantai dan meja.',
            },
            {
              'range': '>50 – 150',
              'color': AppColors.aqiModerate,
              'rec':
                  'Bersihkan ruangan dengan metode basah (pel basah) sebelum perkuliahan dimulai.',
            },
            {
              'range': '>150 – 350',
              'color': AppColors.aqiUnhealthySensitive,
              'rec':
                  'Aktifkan air purifier dan disarankan mengenakan masker selama berada di ruangan.',
            },
            {
              'range': '>350 – 420',
              'color': AppColors.aqiUnhealthy,
              'rec':
                  'Gunakan masker, atur air purifier pada kecepatan maksimum, dan batasi aktivitas fisik di dalam ruangan.',
            },
            {
              'range': '> 420',
              'color': AppColors.aqiHazardous,
              'rec':
                  'Hentikan aktivitas tatap muka, segera evakuasi ruangan, dan periksa sumber debu.',
            },
          ],
        ),
       _buildParameterRecommendationCard(
          title: 'CO (µg/m³)',
          rows: const [
            {
              'range': '0 – 4.000',
              'color': AppColors.aqiGood,
              'rec': 'Aman untuk aktivitas perkuliahan normal.',
            },
            {
              'range': '>4.000 – 8.000',
              'color': AppColors.aqiModerate,
              'rec':
                  'Pastikan ventilasi mekanis dan sirkulasi udara segar AC berfungsi dengan baik.',
            },
            {
              'range': '>8.000 – 15.000',
              'color': AppColors.aqiUnhealthySensitive,
              'rec':
                  'Buka jendela dan pintu untuk ventilasi silang, lalu nyalakan exhaust fan.',
            },
            {
              'range': '>15.000 – 30.000',
              'color': AppColors.aqiUnhealthy,
              'rec':
                  'Lakukan ventilasi darurat dengan membuka seluruh akses udara dan menyalakan exhaust fan pada kecepatan maksimum.',
            },
            {
              'range': '> 30.000',
              'color': AppColors.aqiHazardous,
              'rec':
                  'Segera evakuasi ruangan dan periksa sistem HVAC atau potensi kebocoran gas.',
            },
          ],
        ),
        _buildParameterRecommendationCard(
          title: 'SO2 (μg/m³)',
          rows: const [
            {
              'range': '0 – 52',
              'color': AppColors.aqiGood,
              'rec': 'Aman untuk aktivitas perkuliahan normal.',
            },
            {
              'range': '>52 – 180',
              'color': AppColors.aqiModerate,
              'rec':
                  'Pastikan ventilasi ruangan berjalan baik dan hindari sumber pembakaran di sekitar ruangan.',
            },
            {
              'range': '>180 – 400',
              'color': AppColors.aqiUnhealthySensitive,
              'rec':
                  'Aktifkan ventilasi atau exhaust fan, kurangi aktivitas fisik berat, dan disarankan mengenakan masker.',
            },
            {
              'range': '>400 – 800',
              'color': AppColors.aqiUnhealthy,
              'rec':
                  'Gunakan masker, maksimalkan ventilasi ruangan, dan pertimbangkan memindahkan kelas atau mengalihkannya ke daring.',
            },
            {
              'range': '> 800',
              'color': AppColors.aqiHazardous,
              'rec':
                  'Segera evakuasi ruangan dan lakukan pemeriksaan terhadap sumber gas sulfur.',
            },
          ],
        ),
        _buildParameterRecommendationCard(
          title: 'NO2 (μg/m³)',
          rows: const [
            {
              'range': '0 – 80',
              'color': AppColors.aqiGood,
              'rec': 'Aman untuk aktivitas perkuliahan normal.',
            },
            {
              'range': '>80 – 200',
              'color': AppColors.aqiModerate,
              'rec':
                  'Pastikan sirkulasi udara ruangan baik dan hindari sumber pembakaran di dalam ruangan.',
            },
            {
              'range': '>200 – 1.130',
              'color': AppColors.aqiUnhealthySensitive,
              'rec':
                  'Nyalakan ventilasi atau exhaust fan, kurangi kepadatan penghuni ruangan, dan disarankan mengenakan masker.',
            },
            {
              'range': '>1.130 – 2.260',
              'color': AppColors.aqiUnhealthy,
              'rec':
                  'Gunakan masker, lakukan ventilasi darurat, dan pertimbangkan mengosongkan ruangan sementara.',
            },
            {
              'range': '> 2.260',
              'color': AppColors.aqiHazardous,
              'rec':
                  'Segera evakuasi ruangan dan periksa sistem HVAC atau potensi kebocoran gas.',
            },
          ],
        ),
        _buildParameterRecommendationCard(
          title: 'O3 (μg/m³)',
          rows: const [
            {
              'range': '0 – 120',
              'color': AppColors.aqiGood,
              'rec': 'Aman untuk aktivitas perkuliahan normal.',
            },
            {
              'range': '>120 – 235',
              'color': AppColors.aqiModerate,
              'rec':
                  'Kelompok sensitif disarankan mengurangi aktivitas fisik berat di dalam ruangan.',
            },
            {
              'range': '>235 – 400',
              'color': AppColors.aqiUnhealthySensitive,
              'rec':
                  'Kurangi aktivitas fisik berat, aktifkan air purifier bila tersedia, dan disarankan mengenakan masker.',
            },
            {
              'range': '>400 – 800',
              'color': AppColors.aqiUnhealthy,
              'rec':
                  'Gunakan masker, batasi durasi perkuliahan tatap muka, dan pertimbangkan pengalihan ke daring.',
            },
            {
              'range': '> 800',
              'color': AppColors.aqiHazardous,
              'rec':
                  'Hentikan aktivitas tatap muka, segera evakuasi ruangan, dan periksa sumber ozon.',
            },
          ],
        ),
        _buildParameterRecommendationCard(
          title: 'Suhu (°C)',
          rows: const [
            {
              'range': '< 20,5 (Dingin)',
              'color': AppColors.aqiUnhealthy,
              'rec':
                  'Suhu terlalu dingin. Naikkan suhu AC atau matikan sementara, dan gunakan pakaian hangat.',
            },
            {
              'range': '20,5 – <22,8 (Sejuk Nyaman)',
              'color': AppColors.warning,
              'rec':
                  'Suhu sejuk nyaman. Aktivitas belajar tetap aman, sesuaikan suhu AC bila terasa terlalu sejuk.',
            },
            {
              'range': '22,8 – <25,8 (Nyaman Optimal)',
              'color': AppColors.aqiGood,
              'rec':
                  'Suhu nyaman optimal untuk belajar dan beraktivitas. Tidak perlu tindakan.',
            },
            {
              'range': '25,8 – 27,1 (Hangat Nyaman)',
              'color': AppColors.warning,
              'rec':
                  'Suhu hangat nyaman. Pastikan sirkulasi udara baik atau nyalakan AC/kipas secukupnya.',
            },
            {
              'range': '> 27,1 (Panas)',
              'color': AppColors.aqiUnhealthy,
              'rec':
                  'Suhu terlalu panas. Nyalakan AC/kipas, buka ventilasi bila AC tidak tersedia, dan sediakan air minum.',
            },
          ],
        ),
        _buildParameterRecommendationCard(
          title: 'Kelembaban (%)',
          rows: const [
            {
              'range': '< 40 (Kurang Lembab)',
              'color': AppColors.aqiUnhealthy,
              'rec':
                  'Udara terlalu kering (kurang lembab). Gunakan humidifier, hindari AC terlalu dingin, dan perbanyak minum air.',
            },
            {
              'range': '40 – 60 (Baik)',
              'color': AppColors.aqiGood,
              'rec': 'Kondisi baik dan optimal. Tidak perlu tindakan.',
            },
            {
              'range': '> 60 (Lembab)',
              'color': AppColors.aqiUnhealthy,
              'rec':
                  'Udara terlalu lembab. Nyalakan dehumidifier atau AC mode dry dan tingkatkan ventilasi untuk mencegah jamur.',
            },
          ],
        ),
      ],
    );
  }

  String _indoorAqiRecommendation(int min, int max) {
    if (max <= 50) {
      return 'Aman untuk perkuliahan normal dengan durasi berapa pun. '
          'Tidak perlu tindakan khusus.';
    }
    if (max <= 100) {
      return 'Perkuliahan tatap muka tetap aman. Pastikan ruangan bebas debu '
          'berlebih. Kelompok sensitif sebaiknya tidak duduk dekat '
          'jendela/sumber polusi.';
    }
    if (max <= 200) {
      return 'Kurangi aktivitas fisik berat di ruangan. Nyalakan air purifier '
          'bila tersedia. Pertimbangkan memindahkan kelas ke ruangan dengan '
          'ventilasi lebih baik.';
    }
    if (max <= 300) {
      return 'Wajib memakai masker di dalam ruangan. Nyalakan air purifier '
          'kecepatan maksimum. Batasi durasi tatap muka.';
    }
    return 'Tidak ada aktivitas akademik tatap muka. Alihkan seluruhnya ke daring.';
  }

  Widget _buildParameterRecommendationCard({
    required String title,
    required List<Map<String, dynamic>> rows,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              fontFamily: 'Inter',
            ),
          ),
          const SizedBox(height: 8),
          ...rows.map((r) {
            final color = r['color'] as Color;
            return Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: color.withOpacity(0.08),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    margin: const EdgeInsets.only(top: 4),
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          r['range'] as String,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: color,
                            fontFamily: 'Inter',
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          r['rec'] as String,
                          style: const TextStyle(
                            fontSize: 12,
                            height: 1.4,
                            color: AppColors.textSecondary,
                            fontFamily: 'Inter',
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  // ============================================================
  // 6. CARA MEMBACA DATA DI APLIKASI
  // ============================================================
  Widget _buildHowToRead() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _paragraph(
          'Berikut adalah informasi mengenai tampilan dan fitur pada setiap '
          'halaman guna mempermudah Anda menggunakan aplikasi ini. Ketuk tiap '
          'bagian di bawah untuk membuka panduannya.',
        ),
        const SizedBox(height: 14),
        _ExpandableSubSection(
          title: 'Dashboard',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _guideImage(
                'assets/images/dashboard.jpeg',
                caption: 'ketuk gambar untuk memperbesar',
              ),
              const SizedBox(height: 16),
              _paragraph(
                'Dashboard adalah halaman atau tampilan pertama yang ditampilkan '
                'setelah memilih mode pengunjung atau admin. Dashboard akan '
                'menampilkan informasi ringkas mengenai seluruh ruangan yang ada di aplikasi.',
              ),
              const SizedBox(height: 24),
              _guideImage(
                'assets/images/room_card.jpeg',
                caption: 'ketuk gambar untuk memperbesar',
              ),
              const SizedBox(height: 16),
              _paragraph(
                'Tiap ruangan menampilkan informasi nama ruangan, gedung, kategori ISPU, nilai ISPU, '
                'partikel atau gas pencemar udara, suhu, dan waktu update terakhir.'
              ),
              const SizedBox(height: 8),
               _paragraph(
                'Parameter atau gas yang ditampilkan adalah parameter dominan atau penghasil ISPU tertinggi di ruangan terkait pada saat itu.'
              ),
              const SizedBox(height: 8),
              _paragraph(
                'Warna pada nilai ISPU, partikel atau gas, dan suhu akan '
                'berubah sesuai dengan kategori rentang batas nya masing-masing.',
              ),
              const SizedBox(height: 24),
              _guideImage(
                'assets/images/appbar.jpeg',
                caption: 'ketuk gambar untuk memperbesar',
              ),
              const SizedBox(height: 16),
              _paragraph(
                'Di bagian paling atas halaman dashboard terdapat bar aplikasi atau '
                'App Bar yang menampilkan nama aplikasi, tombol refresh, indikator '
                'server, dan tombol drawer. Tombol refresh digunakan untuk memperbarui '
                'informasi pada ruangan secara manual.',
              ),
              const SizedBox(height: 24),
              _guideImage(
                'assets/images/red_indicator.jpeg',
                caption: 'ketuk gambar untuk memperbesar',
              ),
              const SizedBox(height: 16),
              _paragraph(
                'Indikator server akan berubah menjadi merah ketika perangkat Anda tidak dapat terhubung dengan server. '
                'Hal ini bisa disebabkan karena perangkat Anda tidak memiliki koneksi internet atau sedang terjadi gangguan pada server.',
              ),
              const SizedBox(height: 24),
              _guideImagePair(
                'assets/images/search1.jpeg',
                'assets/images/search2.jpeg',
              ),
              const SizedBox(height: 16),
              _paragraph(
                'Fitur search dapat digunakan untuk mencari gedung atau ruangan tertentu. '
                'Ketika tidak ada gedung atau ruangan yang sesuai dengan kata kunci pencarian, '
                'akan muncul pesan "tidak ada ruangan atau gedung yang cocok dengan kata kunci pencarian".',
              ),
              const SizedBox(height: 24),
              _guideImagePair(
                'assets/images/filter1.jpeg',
                'assets/images/filter2.jpeg',
              ),
              const SizedBox(height: 16),
              _paragraph(
                'Fitur filter gedung digunakan ketika anda hanya ingin menampilkan ruangan yang ada di gedung tertentu.',
              ),
              const SizedBox(height: 24),
              _guideImage(
                'assets/images/sort.jpeg',
                caption: 'ketuk gambar untuk memperbesar',
              ),
              const SizedBox(height: 16),
              _paragraph(
                'Fitur sort digunakan untuk mengurutkan ruangan berdasarkan abjad atau nilai ISPU terbaik dan terendah.',
              ),
              const SizedBox(height: 24),
              _guideImage(
                'assets/images/drawer_pengunjung.jpeg',
                caption: 'ketuk gambar untuk memperbesar',
              ),
              const SizedBox(height: 16),
              _paragraph(
                'Ketika tombol drawer ditekan, akan muncul panel samping yang menyediakan pilihan untuk pergi ke halaman preferensi, bantuan & informasi, '
                'atau logout dari aplikasi. Logout akan mengarahkan Anda kembali ke halaman pilih mode akses.',
              ),
            ],
          ),
        ),
          _ExpandableSubSection(
            title: 'Detail Ruangan',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
               _guideImage(
                'assets/images/room_detail.jpeg',
                caption: 'ketuk gambar untuk memperbesar',
              ),
              const SizedBox(height: 16),
              _paragraph(
                'Halaman detail ruangan menampilkan informasi lengkap mengenai kualitas udara di ruangan. '
                'Di halaman ini, semua parameter partikel dan gas serta kelembaban ditampilkan.',
              ),
              const SizedBox(height: 8),

              _paragraph(
                'Parameter partikel atau gas yang memiliki tanda seru merupakan parameter kritis atau parameter dengan nilai konversi ISPU tertinggi '
                'yang menentukan nilai ISPU di ruangan tersebut',
              ),
              const SizedBox(height: 8),
              
              _paragraph(
                'Selain informasi parameter, di halaman detail ruangan terdapat rekomendasi '
                'kesehatan dan grafik historis yang dapat ''membantu memantau kualitas udara di ruangan tersebut.',
              ),
              const SizedBox(height: 24),
              _guideImagePair(
                'assets/images/rekomendasi_keseahtan1.jpeg',
                'assets/images/rekomendasi_keseahtan2.jpeg',
              ),
              const SizedBox(height: 16),
              _paragraph(
                'Rekomendasi kesehehatan menampilkan saran tindakan yang dapat dilakukan untuk menjaga kualitas udara sesuai dengan parameter nya masing-masing.',
              ),
              const SizedBox(height: 8),
              _paragraph(
                'Warning kuning menandakan bahwa kualitas udara di ruangan tersebut sudah memasuki kategori sedang, sedangkan warning merah menandakan bahwa kualitas udara di ruangan tersebut sudah memasuki kategori tidak sehat hingga berbahaya',
              ),
              ],
            ),
          ),
          _ExpandableSubSection(
            title: 'Grafik Historis',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _paragraph(
                'Grafik historis terdapat pada halaman detail ruangan yang menampilkan data kualitas udara di ruangan dalam kurun waktu tertentu. Terdapat 3 pilihan kurun waktu yang dapat dipilih, grafiks historis 24 jam, harian, dan trend bulanan.',
              ),
              const SizedBox(height: 16),
                _subheading('Grafik Historis 24 Jam'),
                const SizedBox(height: 16),
                _guideImage(
                'assets/images/grafik24jam.jpeg',
                caption: 'ketuk gambar untuk memperbesar',
              ),
              const SizedBox(height: 16),
              _paragraph(
                'Grafik historis 24 jam menampilkan nilai ISPU, partikel, gas, suhu, dan kelembaban di ruangan dalam kurun waktu 24 jam terakhir.',
              ),
              const SizedBox(height: 8),
              _paragraph(
                'Untuk mengganti hari, ketuk tombol panah kiri atau kanan di bagian atas grafik atau klik tanggal untuk memilih secara langusng hari yang diinginkan.',
              ),
              const SizedBox(height: 8),
              _paragraph(
                'Untuk mengganti parameter yang ditampilkan, geser dan ketuk tombol parameter di bagian atas grafik dan pilih parameter yang ingin ditampilkan.',
              ),
              const SizedBox(height: 16),
                _subheading('Grafik Historis Hariian'),
                const SizedBox(height: 16),
                _guideImage(
                'assets/images/grafikharian.jpg',
                caption: 'ketuk gambar untuk memperbesar',
              ),
              const SizedBox(height: 16),
              _paragraph(
                'Grafik historis harian menampilkan nilai ISPU, partikel, gas, suhu, dan kelembaban di ruangan pada seluruh hari terakhir di bulan terpilih.',
              ),
              const SizedBox(height: 8),
              _paragraph(
                'Data yang ditampilkan dibagi menjadi tiga, yaitu data tertinggi, rata-rata, dan terendah.',
              ),
              const SizedBox(height: 8),
              _paragraph(
                'Grafik dapat digeser ke kiri untuk melihat data historis pada hari sebelumnya',
              ),
              const SizedBox(height: 8),
              _paragraph(
                'Untuk mengganti bulan, ketuk tombol panah kiri atau kanan di bagian atas grafik atau klik tanggal untuk memilih secara langusng bulan yang diinginkan.',
              ),
              const SizedBox(height: 8),
              _paragraph(
                'Untuk mengganti parameter yang ditampilkan, geser dan ketuk tombol parameter di bagian atas grafik dan pilih parameter yang ingin ditampilkan.',
              ),
              const SizedBox(height: 16),
                _subheading('Grafik Trend Bulanan'),
                const SizedBox(height: 16),
                _guideImage(
                'assets/images/grafiktrend.png',
                caption: 'ketuk gambar untuk memperbesar',
              ),
              const SizedBox(height: 16),
              _paragraph(
                'Grafik trend bulanan menampilkan nilai ISPU, partikel, gas, suhu, dan kelembaban di ruangan berdasarkan seluruh hari yang sama di bulan terpilih.',
              ),
              const SizedBox(height: 8),
              _paragraph(
                'Data yang ditampilkan dibagi menjadi tiga, yaitu data tertinggi, rata-rata, dan terendah.',
              ),
              const SizedBox(height: 8),
              _paragraph(
                'Untuk mengganti bulan, ketuk tombol panah kiri atau kanan di bagian atas grafik atau klik tanggal untuk memilih secara langusng bulan yang diinginkan.',
              ),
              const SizedBox(height: 8),
              _paragraph(
                'Untuk mengganti parameter yang ditampilkan, geser dan ketuk tombol parameter di bagian atas grafik dan pilih parameter yang ingin ditampilkan.',
              ),
              ],
            ),
          ),
          _ExpandableSubSection(
            title: 'Notifikasi',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _guideImage(
                'assets/images/notifikasi.jpeg',
                caption: 'ketuk gambar untuk memperbesar',
              ),
              const SizedBox(height: 16),
              _paragraph(
                'Ketika suatu ruangan memiliki ISPU tidak sehat, aplikasi akan mengirimkan notifikasi ke perangkat Anda. Informasi terdiri dari rentang batas nilai ISPU nya (mulai dari tidak sehat hingga berbahaya), nama ruangan, gedung, waktu, tanggal, nilai ISPU dan parameter dominan, serta rekomendasi tindakan yang dapat dilakukan',
              ),
              ],
            ),
          ),
          _ExpandableSubSection(
            title: 'Preferensi',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _guideImage(
                'assets/images/prefrensi.png',
                caption: 'ketuk gambar untuk memperbesar',
              ),
              const SizedBox(height: 16),
              _paragraph(
                'Pada halaman preferensi, anda dapat mengatur beberapa pengaturan aplikasi sesuai dengan kebutuhan anda. Pengaturan yang dapat diubah meliputi pengaturan notifikasi dan ruangan yang ingin ditampilkan di dashboard.',
              ),
              const SizedBox(height: 8),
              _paragraph(
                'Anda tidak akan mendapatkan notifikasi ruangan bila ruangan terkait disembunyikan di dashboard',
              ),
              const SizedBox(height: 24),
              _guideImage(
                'assets/images/notif.png',
                caption: 'ketuk gambar untuk memperbesar',
              ),
              const SizedBox(height: 16),
              _paragraph(
                'Untuk mengaktifkan notifikasi pada aplikasi, pastikan tombol mengarah ke kanan. Ketuk tombol untuk menonaktifkan fitur notifikasi pada aplikasi',
              ),
              const SizedBox(height: 24),
              _guideImage(
                'assets/images/switchtampil.png',
                caption: 'ketuk gambar untuk memperbesar',
              ),
              const SizedBox(height: 16),
              _paragraph(
                'Tombol tampilkan semua digunakan untuk menampilkan seluruh ruangan yang ada ke dashboard, sedangkan tombol sembunyikan digunakan untuk menyembunyikan seluruh ruangan ke dashboard',
              ),
              const SizedBox(height: 24),
              _guideImage(
                'assets/images/preferensiruangan.png',
                caption: 'ketuk gambar untuk memperbesar',
              ),
              const SizedBox(height: 16),
              _paragraph(
                'Anda dapat menyembunyikan seluruh ruangan pada gedung yang sama dengan menekan tombol yang berada di samping keterangan gedung.',
              ),
              const SizedBox(height: 8),
              _paragraph(
                'Untuk menyembunyikan ruangan tertentu, ketuk tombol yang berada di samping keterangan nama ruangan.',
              ),
              const SizedBox(height: 8),
              _paragraph(
                'Ruangan yang disembunyikan tidak akan muncul di dashboard dan tidak akan mengirimkan notifikasi ke perangkat Anda.',
              ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _guideImagePair(
    String leftAssetPath,
    String rightAssetPath, {
    String caption = 'ketuk gambar untuk memperbesar',
  }) {
    return Column(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _guideImage(leftAssetPath)),
            const SizedBox(width: 12),
            Expanded(child: _guideImage(rightAssetPath)),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          caption,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 11.5,
            fontStyle: FontStyle.italic,
            color: AppColors.textHint,
            fontFamily: 'Inter',
          ),
        ),
      ],
    );
  }

  // ============================================================
  // 7. FAQ / TROUBLESHOOTING
  // ============================================================
  Widget _buildFAQ() {
    final faqs = <Map<String, String>>[
      {
        'q': 'Kenapa nilai ISPU tidak berubah-ubah?',
        'a': 'Aplikasi memperbarui data secara real-time saat perangkat IoT '
            'mengirimkan perubahan data baru ke server. Jika nilai tidak '
            'berubah, kemungkinan data sensor memang belum berubah, perangkat '
            'IoT sedang tidak aktif, perangkat Anda tidak terhubung ke '
            'internet, atau server sedang tidak dapat dijangkau.',
      },
      {
        'q': 'Kenapa status ISPU ruangan tetap buruk padahal sebagian besar polutan berstatus Baik?',
        'a': 'Sesuai standar ISPU (Permen LHK No. P.14/2020), nilai dan '
            'kategori ISPU ruangan diambil dari nilai sub-indeks tertinggi '
            '(polutan dominan), bukan rata-rata seluruh polutan. Cukup satu '
            'polutan berada di kategori tinggi untuk menaikkan status kualitas '
            'udara ruangan secara keseluruhan.',
      },
      {
        'q': 'Apakah suhu dan kelembaban memengaruhi nilai ISPU?',
        'a': 'Tidak. Suhu dan kelembaban ditampilkan sebagai indikator '
            'kenyamanan termal ruangan, sedangkan nilai ISPU hanya dihitung '
            'dari enam parameter polutan, yaitu PM2.5, PM10, CO, SO2, O3, dan '
            'NO2.',
      },
      {
        'q': 'Kenapa sebagian kartu parameter tidak muncul atau berstatus "NILAI TIDAK VALID"?',
        'a': 'Sistem hanya menampilkan parameter yang dikirimkan oleh sensor '
            'pada ruangan tersebut. Jika suatu parameter bernilai null, kartunya otomatis disembunyikan. Jika sensor mengirim '
            'nilai negatif, kartu menampilkan status NILAI '
            'TIDAK VALID dan tidak ikut dihitung dalam ISPU, '
            'sehingga nilai ISPU tetap dihitung dari parameter lain yang valid.',
      },
      {
        'q': 'Kenapa badge waktu berubah dari "UPDATE" menjadi "KEMARIN" atau tanggal sebelumnya?',
        'a': 'Label "UPDATE" menandakan data terakhir ruangan diperbarui hari '
            'ini. Jika berubah menjadi "KEMARIN" atau tanggal (HH/BB), artinya '
            'perangkat belum mengirimkan data baru sejak hari tersebut. '
            'Silakan laporkan ke kontak administrator jika terdapat ruangan '
            'yang tidak aktif lebih dari 24 jam.',
      },
      {
        'q': 'Kenapa grafik historis tampil kosong?',
        'a': 'Ada beberapa kemungkinan, diantaranya tanggal atau bulan yang dipilih '
            'belum memiliki data historis, perangkat tidak mengirimkan '
            'data pada rentang waktu tersebut, atau server sedang offline. '
            'Ccoba tekan tombol refresh atau pilih tanggal hari ini.',
      },
      {
        'q': 'Kenapa notifikasi tidak muncul padahal kualitas udara Tidak Sehat hingga Berbahaya?',
        'a': 'Pastikan tombol Notifikasi Kualitas Udara '
            'di menu Preferensi sedang aktif, ruangan terkait tidak '
            'disembunyikan di Preferensi maupun oleh administrator, izin '
            'notifikasi Android untuk aplikasi sudah aktif dan tidak dibatasi '
            'penghemat baterai atau mode Jangan Ganggu, serta seda notifikasi '
            'tidak kurang dari 15 menit sejak peringatan '
            'terakhir pada kategori yang sama. Jika kualitas udara memburuk ke '
            'kategori yang lebih tinggi, notifikasi tetap langsung dikirim.',
      },
      {
        'q': 'Kenapa ruangan tertentu tiba-tiba hilang dari dashboard?',
        'a': 'Ruangan disembunyikan sendiri melalui menu '
            'Preferensi (dapat ditampilkan kembali kapan saja), atau sedang '
            'disembunyikan sementara oleh administrator, misalnya saat '
            'perawatan ruangan atau sensor.',
      },
      {
        'q': 'Kenapa muncul pesan "Server tidak dapat dihubungi. Menampilkan data terakhir"?',
        'a': 'Aplikasi gagal mengambil pembaruan terbaru dari server, biasanya '
            'karena koneksi internet terputus atau server sedang gangguan '
            '(indikator di bilah atas berwarna merah). Agar layar tidak '
            'kosong, aplikasi tetap menampilkan data terakhir yang tersimpan '
            'di perangkat hingga koneksi kembali pulih.',
      },
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        ...faqs.map(
          (f) => _FAQItem(
            question: f['q']!,
            answer: f['a']!,
          ),
        ),
      ],
    );
  }

  // ============================================================
  // 8. TENTANG APLIKASI
  // ============================================================
  Widget _buildAbout() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _paragraph(
                'JTE Air Quality Index adalah aplikasi pemantauan kualitas udara '
                'dalam ruangan untuk lingkungan Jurusan Teknik Elektro, Fakultas '
                'Teknik, Universitas Lampung. Aplikasi ini menampilkan kondisi '
                'enam polutan utama (PM2.5, PM10, CO, SO2, O3, dan NO2) serta '
                'suhu dan kelembaban secara real-time dengan mengacu pada standar '
                'Indeks Standar Pencemar Udara (ISPU) Permen LHK No. P.14/2020. '
                'Selain pemantauan langsung, tersedia pula rekomendasi kesehatan, '
                'grafik historis, dan notifikasi peringatan saat kualitas udara '
                'mencapai kategori Tidak Sehat hingga Berbahaya.',
              ),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Divider(height: 1),
              ),
              _aboutRow(
                  Icons.apps_rounded, 'Nama Aplikasi', 'JTE Air Quality Index'),
              _aboutRow(Icons.tag_rounded, 'Versi', '1.0.0'),
              _aboutRow(
                Icons.school_rounded,
                'Institusi',
                'Jurusan Teknik Elektro, Fakultas Teknik, Universitas Lampung',
              ),
              _aboutRow(Icons.gavel_rounded, 'Acuan Standar',
                  'Permen LHK No. P.14/MENLHK/SETJEN/KUM.1/7/2020'),
              _aboutRow(
                Icons.email_outlined,
                'Email',
                'jte@eng.unila.ac.id',
                isLast: true,
              ),
              const SizedBox(height: 20),
              Center(
                child: Text(
                  '© ${DateTime.now().year} JTE Air Quality Index',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textHint,
                    fontFamily: 'Inter',
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _aboutRow(
    IconData icon,
    String label,
    String value, {
    bool isLast = false,
  }) {
    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: AppColors.textHint),
          const SizedBox(width: 10),
          SizedBox(
            width: 110,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 12.5,
                color: AppColors.textHint,
                fontFamily: 'Inter',
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
                fontFamily: 'Inter',
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // HELPERS
  // ============================================================
  Widget _breakpointTable({
    required List<String> headers,
    required List<List<String>> rows,
    required String unit,
  }) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        children: [
          Row(
            children: headers
                .map(
                  (h) => Expanded(
                    child: Text(
                      h,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                        fontFamily: 'Inter',
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 4),
          const Divider(height: 1),
          const SizedBox(height: 4),
          ...rows.map(
            (r) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: r
                    .map(
                      (v) => Expanded(
                        child: Text(
                          v,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                            fontFamily: 'Inter',
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerRight,
            child: Text(
              'Satuan konsentrasi: $unit',
              style: const TextStyle(
                fontSize: 10.5,
                fontStyle: FontStyle.italic,
                color: AppColors.textHint,
                fontFamily: 'Inter',
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _paragraph(String text) {
    return Text(
      text,
      textAlign: TextAlign.justify,
      style: const TextStyle(
        fontSize: 13.5,
        height: 1.6,
        color: AppColors.textSecondary,
        fontFamily: 'Inter',
      ),
    );
  }

  Widget _subheading(String text) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w700,
        color: AppColors.textPrimary,
        fontFamily: 'Inter',
      ),
    );
  }

  Widget _guideImage(String assetPath, {String? caption}) {
    final previewCacheHeight = _previewCacheHeight(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        GestureDetector(
          onTap: () {
            showDialog<void>(
              context: context,
              barrierColor: Colors.black.withOpacity(0.8),
              builder: (ctx) => Dialog(
                backgroundColor: Colors.transparent,
                elevation: 0,
                insetPadding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    IconButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: const Icon(Icons.close, color: Colors.white),
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.black54,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Flexible(
                      child: InteractiveViewer(
                        clipBehavior: Clip.none,
                        minScale: 0.8,
                        maxScale: 4.0,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.asset(
                            assetPath,
                            fit: BoxFit.contain,
                            gaplessPlayback: true,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
          child: Center(
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.06),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(11),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxHeight: _guidePreviewMaxHeight,
                  ),
                  child: Image.asset(
                    assetPath,
                    fit: BoxFit.contain,
                    cacheHeight: previewCacheHeight,
                    filterQuality: FilterQuality.medium,
                    gaplessPlayback: true,
                    errorBuilder: (_, __, ___) => const Padding(
                      padding: EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.broken_image_outlined,
                            size: 36,
                            color: AppColors.textHint,
                          ),
                          SizedBox(height: 6),
                          Text(
                            'Gambar tidak ditemukan',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.textHint,
                              fontFamily: 'Inter',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (caption != null) ...[
          const SizedBox(height: 6),
          Text(
            caption,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 11.5,
              fontStyle: FontStyle.italic,
              color: AppColors.textHint,
              fontFamily: 'Inter',
            ),
          ),
        ],
      ],
    );
  }


  Widget _codeBox(String code) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: Text(
        code,
        style: const TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          fontFamily: 'monospace',
          color: AppColors.textPrimary,
          height: 1.55,
        ),
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 90,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textHint,
                fontFamily: 'Inter',
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 12.5,
                color: AppColors.textSecondary,
                height: 1.4,
                fontFamily: 'Inter',
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bulletList(List<String> items) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: items
          .map((item) => Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 6, right: 8),
                      child:
                          Icon(Icons.circle, size: 5, color: AppColors.textHint),
                    ),
                    Expanded(
                      child: Text(
                        item,
                        style: const TextStyle(
                          fontSize: 13,
                          height: 1.55,
                          color: AppColors.textSecondary,
                          fontFamily: 'Inter',
                        ),
                      ),
                    ),
                  ],
                ),
              ))
          .toList(),
    );
  }
}

// ============================================================
// FAQ ITEM WIDGET
// ============================================================
class _FAQItem extends StatefulWidget {
  final String question;
  final String answer;

  const _FAQItem({
    required this.question,
    required this.answer,
  });

  @override
  State<_FAQItem> createState() => _FAQItemState();
}

class _FAQItemState extends State<_FAQItem> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    const tileShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(10)),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: Theme(
          data: Theme.of(context).copyWith(
            dividerColor: Colors.transparent,
            splashColor: Colors.black.withOpacity(0.06),
            highlightColor: Colors.black.withOpacity(0.04),
            hoverColor: Colors.black.withOpacity(0.03),
          ),
          child: ExpansionTile(
            initiallyExpanded: _expanded,
            expansionAnimationStyle: AnimationStyle.noAnimation,
            shape: tileShape,
            collapsedShape: tileShape,
            textColor: Colors.black,
            collapsedTextColor: AppColors.textPrimary,
            iconColor: Colors.black,
            collapsedIconColor: Colors.black,
            onExpansionChanged: (expanded) {
              setState(() => _expanded = expanded);
            },
            tilePadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
            childrenPadding:
                const EdgeInsets.only(left: 12, right: 12, bottom: 12),
            title: Text(
              widget.question,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                fontFamily: 'Inter',
              ),
            ),
            trailing: AnimatedRotation(
              turns: _expanded ? 0.5 : 0,
              duration: const Duration(milliseconds: 220),
              child: const Icon(
                Icons.expand_more_rounded,
                color: Colors.black,
                size: 24,
              ),
            ),
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  widget.answer,
                  style: const TextStyle(
                    fontSize: 13,
                    height: 1.55,
                    color: AppColors.textSecondary,
                    fontFamily: 'Inter',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================
// EXPANDABLE SUB-SECTION WIDGET (untuk sub-bagian panduan)
// ============================================================
class _ExpandableSubSection extends StatefulWidget {
  final String title;
  final Widget child;
  final Color color;
  final bool initiallyExpanded;

  const _ExpandableSubSection({
    required this.title,
    required this.child,
  }) : color = Colors.black, initiallyExpanded = false;

  @override
  State<_ExpandableSubSection> createState() => _ExpandableSubSectionState();
}

class _ExpandableSubSectionState extends State<_ExpandableSubSection> {
  late bool _expanded;

  @override
  void initState() {
    super.initState();
    _expanded = widget.initiallyExpanded;
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: _expanded ? widget.color : AppColors.textPrimary,
                        fontFamily: 'Inter',
                      ),
                    ),
                  ),
                  AnimatedRotation(
                    turns: _expanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 220),
                    child: Icon(
                      Icons.expand_more_rounded,
                      color: widget.color,
                      size: 22,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_expanded) ...[
            Divider(color: widget.color.withOpacity(0.2), height: 1),
            const SizedBox(height: 12),
            widget.child,
            const SizedBox(height: 14),
            Divider(color: widget.color.withOpacity(0.2), height: 1),
          ],
        ],
      ),
    );
  }
}

// ============================================================
// EXPANDABLE SECTION WIDGET
// ============================================================
class _ExpandableSection extends StatefulWidget {
  final String emoji;
  final String title;
  final Color color;
  final Widget child;
  final bool initiallyExpanded;

  const _ExpandableSection({
    required this.emoji,
    required this.title,
    required this.color,
    required this.child,
  }) : initiallyExpanded = false;

  @override
  State<_ExpandableSection> createState() => _ExpandableSectionState();
}

class _ExpandableSectionState extends State<_ExpandableSection>
    with AutomaticKeepAliveClientMixin {
  late bool _expanded;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _expanded = widget.initiallyExpanded;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.border),
      ),
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: _expanded,
          expansionAnimationStyle: AnimationStyle.noAnimation,
          onExpansionChanged: (expanded) {
            setState(() => _expanded = expanded);
          },
          tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          childrenPadding: const EdgeInsets.only(bottom: 16),
          leading: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: widget.color.withOpacity(0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: Text(widget.emoji, style: const TextStyle(fontSize: 20)),
          ),
          title: Text(
            widget.title,
            style: const TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
              fontFamily: 'Inter',
            ),
          ),
          trailing: AnimatedRotation(
            turns: _expanded ? 0.5 : 0,
            duration: const Duration(milliseconds: 220),
            child: Icon(
              Icons.expand_more_rounded,
              color: widget.color,
              size: 24,
            ),
          ),
          children: [
            const Divider(height: 1, indent: 14, endIndent: 14),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: widget.child,
              ),
            ),
          ],
        ),
      ),
    );
  }
}