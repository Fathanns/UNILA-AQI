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
  final AQIInfoRepository _repository = AQIInfoRepository();
  AQIInfo? _aqiInfo;
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadData();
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
          title: 'Cara Membaca Aplikasi',
          color: AppColors.primary,
          child: _buildHowToRead(),
        ),
        _ExpandableSection(
          emoji: '❓',
          title: 'FAQ / Troubleshooting',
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
          'Aplikasi ini mengacu pada Peraturan Menteri Lingkungan Hidup dan '
          'Kehutanan Republik Indonesia Nomor P.14 / MENLHK / SETJEN / KUM.1 / 7 / 2020 '
          'tentang Indeks Standar Pencemar Udara. Nilai ISPU dikelompokkan '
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
          'Setiap parameter yang tersedia dihitung terpisah menggunakan rumus '
          'interpolasi linear terhadap tabel batas konsentrasi. '
          'Nilai ISPU ruangan diambil '
          'dari nilai tertinggi dari parameter yang terukur.',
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
        _paragraph(
          'Aplikasi memantau delapan parameter lingkungan di dalam ruangan. '
          'Dua parameter partikel yaitu PM2.5 dan PM10, dan '
          'empat parameter gas yaitu CO, SO2, NO2, dan O3. '
          'Parameter partikel dan gas tersebut menentukan nilai ISPU ruangan, sedangkan dua parameter lainnya yaitu suhu dan '
          'kelembaban yang memberi konteks kenyamanan ruangan.',
        ),
        const SizedBox(height: 16),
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
        _paragraph(
          'Kategori kualitas udara menggunakan indikator warna sesuai '
          'Permen LHK Nomor P.14 / MENLHK / SETJEN / KUM.1/7 / 2020 untuk memudahkan '
          'pembacaan status udara dan kenyamanan ruangan.',
        ),
        const SizedBox(height: 16),
        _subheading('Kategori ISPU'),
        const SizedBox(height: 16),
        ...info.categories.map(_buildCategoryRow),
        const SizedBox(height: 16),
        _subheading('Kategori per Parameter'),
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
        border: Border.all(color: c.color.withOpacity(0.4)),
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
        _paragraph(
          'Setiap parameter menggunakan satuan yang berbeda. Berikut penjelasan '
          'singkat tiap satuan agar bisa membaca data dengan tepat.',
        ),
        const SizedBox(height: 16),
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
        _paragraph(
          'Semakin tinggi nilai ISPU, semakin besar risiko kesehatan bagi '
          'seluruh penghuni ruangan, terutama kelompok sensitif (anak-anak, '
          'lansia, ibu hamil, dan penderita gangguan pernapasan).',
        ),
        const SizedBox(height: 16),
        _subheading('Dampak ISPU pada Ruangan'),
        const SizedBox(height: 16),
        ...info.categories.map(
          (c) => Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: c.color.withOpacity(0.06),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: c.color.withOpacity(0.4)),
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
              'rec': 'Aman untuk perkuliahan. Jaga kebersihan lantai dan meja.',
            },
            {
              'range': '>15,5 – 55,4',
              'color': AppColors.aqiModerate,
              'rec':
                  'Nyalakan air purifier bila ada. Hindari aktivitas berdebu.',
            },
            {
              'range': '>55,4 – 150,4',
              'color': AppColors.aqiUnhealthySensitive,
              'rec':
                  'Wajib nyalakan air purifier. Masker disarankan. Tutup jendela.',
            },
            {
              'range': '>150,4 – 250,4',
              'color': AppColors.aqiUnhealthy,
              'rec':
                  'Masker wajib (surgical/N95). Air purifier kecepatan maksimum.',
            },
            {
              'range': '> 250,4',
              'color': AppColors.aqiHazardous,
              'rec':
                  'Tidak ada aktivitas tatap muka. Evakuasi ruangan bila perlu.',
            },
          ],
        ),
        _buildParameterRecommendationCard(
          title: 'PM10 (μg/m³)',
          rows: const [
            {
              'range': '0 – 50',
              'color': AppColors.aqiGood,
              'rec': 'Aman. Jaga kebersihan lantai dan meja.',
            },
            {
              'range': '>50 – 150',
              'color': AppColors.aqiModerate,
              'rec':
                  'Bersihkan kelas secara basah (pel basah) sebelum perkuliahan.',
            },
            {
              'range': '>150 – 350',
              'color': AppColors.aqiUnhealthySensitive,
              'rec':
                  'Masker disarankan. Nyalakan air purifier. Tutup jendela.',
            },
            {
              'range': '>350 – 420',
              'color': AppColors.aqiUnhealthy,
              'rec':
                  'Masker wajib. Air purifier kecepatan maksimum. Batasi aktivitas fisik.',
            },
            {
              'range': '> 420',
              'color': AppColors.aqiHazardous,
              'rec':
                  'Tidak ada aktivitas tatap muka. Evakuasi. Investigasi sumber debu.',
            },
          ],
        ),
        _buildParameterRecommendationCard(
          title: 'CO (µg/m³)',
          rows: const [
            {
              'range': '0 – 4.000',
              'color': AppColors.aqiGood,
              'rec': 'Aman untuk perkuliahan normal.',
            },
            {
              'range': '>4.000 – 8.000',
              'color': AppColors.aqiModerate,
              'rec': 'Pastikan ventilasi mekanis/AC fresh air berjalan.',
            },
            {
              'range': '>8.000 – 15.000',
              'color': AppColors.aqiUnhealthySensitive,
              'rec':
                  'Buka jendela/pintu untuk ventilasi silang. Nyalakan exhaust fan.',
            },
            {
              'range': '>15.000 – 30.000',
              'color': AppColors.aqiUnhealthy,
              'rec':
                  'Ventilasi darurat — buka semua akses udara, exhaust maksimum.',
            },
            {
              'range': '> 30.000',
              'color': AppColors.aqiHazardous,
              'rec':
                  'Evakuasi ruangan. Investigasi segera (sistem HVAC, kebocoran).',
            },
          ],
        ),
        _buildParameterRecommendationCard(
          title: 'SO2 (μg/m³)',
          rows: const [
            {
              'range': '0 – 52',
              'color': AppColors.aqiGood,
              'rec': 'Aman untuk perkuliahan normal.',
            },
            {
              'range': '>52 – 180',
              'color': AppColors.aqiModerate,
              'rec':
                  'Pastikan ventilasi ruangan baik. Hindari sumber pembakaran di sekitar ruangan.',
            },
            {
              'range': '>180 – 400',
              'color': AppColors.aqiUnhealthySensitive,
              'rec':
                  'Nyalakan ventilasi/exhaust. Masker disarankan. Kurangi aktivitas fisik berat.',
            },
            {
              'range': '>400 – 800',
              'color': AppColors.aqiUnhealthy,
              'rec':
                  'Masker wajib. Ventilasi maksimum. Pertimbangkan relokasi kelas atau daring.',
            },
            {
              'range': '> 800',
              'color': AppColors.aqiHazardous,
              'rec': 'Evakuasi ruangan. Investigasi sumber gas sulfur segera.',
            },
          ],
        ),
        _buildParameterRecommendationCard(
          title: 'NO2 (μg/m³)',
          rows: const [
            {
              'range': '0 – 80',
              'color': AppColors.aqiGood,
              'rec': 'Aman untuk perkuliahan normal.',
            },
            {
              'range': '>80 – 200',
              'color': AppColors.aqiModerate,
              'rec':
                  'Pastikan ventilasi baik. Hindari sumber pembakaran di dalam ruangan.',
            },
            {
              'range': '>200 – 1.130',
              'color': AppColors.aqiUnhealthySensitive,
              'rec':
                  'Nyalakan exhaust/ventilasi. Masker disarankan. Kurangi kapasitas ruangan.',
            },
            {
              'range': '>1.130 – 2.260',
              'color': AppColors.aqiUnhealthy,
              'rec':
                  'Masker wajib. Ventilasi darurat. Pertimbangkan mengosongkan ruangan sementara.',
            },
            {
              'range': '> 2.260',
              'color': AppColors.aqiHazardous,
              'rec':
                  'Evakuasi ruangan. Investigasi kebocoran gas/sistem HVAC segera.',
            },
          ],
        ),
        _buildParameterRecommendationCard(
          title: 'O3 (μg/m³)',
          rows: const [
            {
              'range': '0 – 120',
              'color': AppColors.aqiGood,
              'rec': 'Aman untuk perkuliahan normal.',
            },
            {
              'range': '>120 – 235',
              'color': AppColors.aqiModerate,
              'rec':
                  'Kelompok sensitif sebaiknya mengurangi aktivitas fisik berat.',
            },
            {
              'range': '>235 – 400',
              'color': AppColors.aqiUnhealthySensitive,
              'rec':
                  'Kurangi aktivitas fisik berat. Masker disarankan. Nyalakan air purifier bila ada.',
            },
            {
              'range': '>400 – 800',
              'color': AppColors.aqiUnhealthy,
              'rec':
                  'Masker wajib. Batasi durasi tatap muka. Pertimbangkan daring.',
            },
            {
              'range': '> 800',
              'color': AppColors.aqiHazardous,
              'rec':
                  'Tidak ada aktivitas tatap muka. Evakuasi ruangan. Investigasi sumber ozon.',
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
                  'Terlalu dingin. Naikkan suhu AC atau matikan sementara, dan gunakan pakaian hangat.',
            },
            {
              'range': '20,5 – <22,8 (Sejuk Nyaman)',
              'color': AppColors.warning,
              'rec':
                  'Sejuk nyaman. Aktivitas belajar tetap aman, sesuaikan suhu AC bila terasa terlalu sejuk.',
            },
            {
              'range': '22,8 – <25,8 (Nyaman Optimal)',
              'color': AppColors.aqiGood,
              'rec':
                  'Nyaman optimal untuk belajar dan beraktivitas. Tidak perlu tindakan.',
            },
            {
              'range': '25,8 – 27,1 (Hangat Nyaman)',
              'color': AppColors.warning,
              'rec':
                  'Hangat nyaman. Pastikan sirkulasi udara baik atau nyalakan AC/kipas secukupnya.',
            },
            {
              'range': '> 27,1 (Panas)',
              'color': AppColors.aqiUnhealthy,
              'rec':
                  'Panas. Nyalakan AC/kipas, buka ventilasi bila AC tidak tersedia, dan sediakan air minum.',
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
                border: Border.all(color: color.withOpacity(0.3)),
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
          'halaman guna mempermudah Anda menggunakan aplikasi ini.',
        ),
        const SizedBox(height: 12),
        _miniHeading('Dashboard'),

        const SizedBox(height: 16),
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
                const SizedBox(height: 16),
        _guideImage(
                  'assets/images/room_card.jpeg',
                  caption: 'ketuk gambar untuk memperbesar',
                ),
        const SizedBox(height: 16),
        _paragraph(
          'Informasi ruangan ditampilkan dalam bentuk kartu yang menampilkan '
          'nama ruangan, gedung ruangan, status kesehatan ISPU, nilai ISPU, nilai '
          'konsentrasi partikel, dan waktu update terakhir Kartu ruangan '
          'dikelompokkan berdasarkan gedungnya.',
        ),
        const SizedBox(height: 8),
        _paragraph(
          'Warna pada nilai ISPU, partikel, gas, suhu, dan kelembaban akan '
          'berubah sesuai dengan kategori kualitas udara yang berlaku.',
        ),
        const SizedBox(height: 8),
        _paragraph(
          'Jika terdapat lebih dari satu ruangan, Anda dapat menggeser ke atas '
          'dan ke bawah untuk melihat ruangan lain. Kartu ruangan dapat diketuk '
          'untuk masuk ke halaman detail ruangan.',
        ),

        const SizedBox(height: 16),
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

        const SizedBox(height: 16),
        _guideImage(
                  'assets/images/red_indicator.jpeg',
                  caption: 'ketuk gambar untuk memperbesar',
                ),
        const SizedBox(height: 16),

        _paragraph(
          'indikator server akan berubah menjadi merah ketika perangkat anda tidak dapat terhubung dengan server. '
          'Hal ini bisa disebabkan karena device anda tidak memiliki koneksi internet atau sedang terjadi gangguan pada server.',
        ),

        const SizedBox(height: 16),
        _guideImage(
                  'assets/images/drawer.jpeg',
                  caption: 'ketuk gambar untuk memperbesar',
                ),
        const SizedBox(height: 16),

        _paragraph(
                  'Ketika tombol drawer ditekan, akan muncul panel samping yang menyediakan pilihan untuk pergi ke halaman lain '
                  'dan logout dari aplikasi. Logout akan mengarahkan anda kemabli ke halaman pilih mode akses.',
                ),    

        const SizedBox(height: 16),
        _guideImage(
                  'assets/images/search1.jpeg',
                  caption: 'ketuk gambar untuk memperbesar',
                ),
        const SizedBox(height: 16), 

        _paragraph(
                  'Terdapat fitur search yang dapat digunakan untuk mencari gedung atau ruangan tertentu.',
                ), 
        
        const SizedBox(height: 16),
        _guideImage(
                  'assets/images/search2.jpeg',
                  caption: 'ketuk gambar untuk memperbesar',
                ),
        const SizedBox(height: 16), 

        _paragraph(
                  'Ketika tidak ada gedung atau ruangan yang sesuai dengan kata kunci perncarian, '
                  'akan muncul pesan "tidak ada ruangan atau gedung yang cocon dengan kata kunci pencarian".',
                ), 

        const SizedBox(height: 14),
        _miniHeading('Angka ISPU & Warna'),
        const SizedBox(height: 6),
        _paragraph(
          'Angka besar di dalam kotak berwarna adalah nilai ISPU (ditampilkan '
          'hingga 2 desimal dan diringkas bila bulat atau berakhiran nol). Warna '
          'kotak mengikuti kategori (hijau = Baik, biru = Sedang, kuning = '
          'Tidak Sehat, merah = Sangat Tidak Sehat, abu-abu gelap = Berbahaya, '
          'abu-abu = Tidak Ada Data / Nilai Tidak Valid). Label di kartu memberi '
          'tahu kategori secara tertulis.',
        ),
        const SizedBox(height: 14),
        _miniHeading('Kartu Parameter'),
        const SizedBox(height: 6),
        _paragraph(
          'Kartu PM2.5, PM10, CO, SO2, O3, NO2, Suhu, dan Kelembaban menampilkan '
          'nilai terkini beserta status dan warna kategorinya. Hanya parameter '
          'yang dikirim oleh perangkat (tidak null) yang ditampilkan pada kartu. '
          'Jika perangkat mengirim nilai negatif (< 0), angka ditampilkan sebagai '
          '"-" dengan status NILAI TIDAK VALID (abu-abu), dan parameter partikel '
          'atau gas tersebut tidak ikut dihitung dalam rumus ISPU.',
        ),
        const SizedBox(height: 14),
        _miniHeading('Waktu Update'),
        const SizedBox(height: 6),
        _paragraph(
          'Di kartu ruangan tampil label seperti "UPDATE 14:30" atau '
          '"KEMARIN 18:05". Ini waktu terakhir data ruangan tersebut diperbarui '
          'secara real-time. Jika tidak diperbarui cukup lama, perangkat IoT '
          'mungkin sedang offline atau data belum berubah.',
        ),
        const SizedBox(height: 14),
        _miniHeading('Rekomendasi & Dampak Kesehatan'),
        const SizedBox(height: 6),
        _paragraph(
          'Pada halaman detail ruangan terdapat kartu Rekomendasi Kesehatan '
          'berdasarkan nilai ISPU dan setiap parameter yang tersedia. Ikon '
          'peringatan kuning atau merah akan muncul otomatis saat nilai '
          'parameter berada di luar rentang optimal.',
        ),
        const SizedBox(height: 14),
        _miniHeading('Grafik Historis, Harian & Trend Bulanan'),
        const SizedBox(height: 6),
        _paragraph(
          'Grafik Historis menampilkan data harian per interval 30 menit (WIB) '
          'yang dapat digeser dan diketuk untuk melihat detail nilai. Tersedia '
          'juga Grafik Harian per tanggal dalam satu bulan serta Trend Bulanan '
          'yang merangkum nilai tertinggi, rata-rata, dan terendah per hari '
          '(Senin–Minggu) dalam satu bulan.',
        ),
        const SizedBox(height: 14),
        _miniHeading('Indikator Server'),
        const SizedBox(height: 6),
        _paragraph(
          'Di pojok kanan bilah atas terdapat titik indikator berwarna hijau '
          'atau merah. Hijau berarti server dapat dihubungi, sedangkan merah '
          'berarti perangkat tidak memiliki akses internet atau server sedang '
          'tidak tersedia.',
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
            'IoT sedang tidak aktif, perangkat Anda tidak terhubung internet, '
            'atau server sedang tidak tersedia.',
      },
      {
        'q': 'Kenapa sebagian kartu parameter tidak muncul atau berstatus NILAI TIDAK VALID?',
        'a': 'Sistem hanya menampilkan parameter yang dikirimkan oleh sensor '
            'pada ruangan tersebut. Jika suatu parameter bernilai null (tidak '
            'dikirim perangkat), kartunya otomatis disembunyikan. Jika sensor '
            'mengirim nilai negatif (< 0), kartu menampilkan "-" dengan status '
            'NILAI TIDAK VALID (abu-abu) dan tidak ikut dihitung dalam ISPU, '
            'sehingga nilai ISPU tetap dihitung dari parameter lain yang valid.',
      },
      {
        'q': 'Kenapa grafik kosong?',
        'a': 'Ada beberapa kemungkinan: (1) tanggal atau bulan yang dipilih '
            'belum memiliki data historis, (2) server sedang offline — cek '
            'indikator titik di pojok kanan atas, (3) coba tekan tombol refresh '
            'atau pilih tanggal hari ini.',
      },
      {
        'q': 'Kenapa muncul notifikasi "Server tidak dapat dihubungi"?',
        'a': 'Aplikasi gagal melakukan request ke backend. Periksa koneksi '
            'internet Anda, lalu cek indikator server (titik hijau/merah) di '
            'bilah atas. Jika merah, kemungkinan backend sedang mati atau tidak '
            'dapat dijangkau.',
      },
      {
        'q': 'Kenapa data tidak muncul di dashboard meskipun server online?',
        'a': 'Periksa filter gedung dan kotak pencarian. Jika filter aktif dan '
            'tidak ada yang cocok, dashboard akan tampil kosong. Gunakan tombol '
            '"Reset Filter & Pencarian" untuk menampilkan semua ruangan kembali.',
      },
      {
        'q': 'Kenapa badge berubah dari "UPDATE" menjadi "KEMARIN"?',
        'a': 'Artinya data terakhir dari ruangan tersebut bukan dari hari ini. '
            'Silakan laporkan ke kontak administrator jika terdapat ruangan yang '
            'tidak aktif lebih dari 24 jam.',
      },
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        ...faqs.map(
          (f) => Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: Container(
              margin: const EdgeInsets.only(bottom: 6),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(10),
              ),
              child: ExpansionTile(
                tilePadding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                childrenPadding:
                    const EdgeInsets.only(left: 12, right: 12, bottom: 12),
                title: Text(
                  f['q']!,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    fontFamily: 'Inter',
                  ),
                ),
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      f['a']!,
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
        _paragraph(
          'UNILA Air Quality Index adalah sistem monitoring kualitas udara '
          'dalam ruangan yang dikembangkan untuk lingkungan dalam ruangan '
          'Universitas Lampung dengan mengacu pada Peraturan Menteri Lingkungan '
          'Hidup dan Kehutanan Republik Indonesia Nomor '
          'P.14/MENLHK/SETJEN/KUM.1/7/2020 tentang Indeks Standar Pencemar Udara.',
        ),
        const SizedBox(height: 16),
        _aboutRow(
            Icons.apps_rounded, 'Nama Aplikasi', 'UNILA Air Quality Index'),
        _aboutRow(Icons.tag_rounded, 'Versi', '1.0.0'),
        _aboutRow(Icons.school_rounded, 'Institusi', 'Universitas Lampung'),
        _aboutRow(Icons.gavel_rounded, 'Acuan Standar',
            'Permen LHK No. P.14/MENLHK/SETJEN/KUM.1/7/2020'),
        _aboutRow(Icons.email_outlined, 'Email',
            'fathannursidiq01@gmail.com'),
        const SizedBox(height: 16),
        Center(
          child: Text(
            '© ${DateTime.now().year} UNILA Air Quality Index',
            style: const TextStyle(
              fontSize: 11.5,
              color: AppColors.textHint,
              fontFamily: 'Inter',
            ),
          ),
        ),
      ],
    );
  }

  Widget _aboutRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        GestureDetector(
          onTap: () {
            showDialog<void>(
              context: context,
              builder: (ctx) => Dialog(
                backgroundColor: Colors.black,
                insetPadding: const EdgeInsets.all(16),
                child: Stack(
                  children: [
                    InteractiveViewer(
                      minScale: 0.8,
                      maxScale: 4.0,
                      child: Center(
                        child: Image.asset(
                          assetPath,
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
                    Positioned(
                      top: 8,
                      right: 8,
                      child: IconButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        icon: const Icon(Icons.close, color: Colors.white),
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.black54,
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
                  constraints: const BoxConstraints(maxHeight: 420),
                  child: Image.asset(
                    assetPath,
                    fit: BoxFit.contain,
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

  Widget _miniHeading(String text) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 13.5,
        fontWeight: FontWeight.w700,
        color: AppColors.primary,
        fontFamily: 'Inter',
      ),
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

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: _expanded ? widget.color.withOpacity(0.35) : AppColors.border,
          width: _expanded ? 1.5 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(_expanded ? 0.06 : 0.03),
            blurRadius: _expanded ? 10 : 6,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        children: [
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: widget.color.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: Text(widget.emoji,
                        style: const TextStyle(fontSize: 20)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      widget.title,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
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
                      size: 24,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_expanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Divider(color: widget.color.withOpacity(0.2), height: 1),
                  const SizedBox(height: 14),
                  widget.child,
                ],
              ),
            ),
        ],
      ),
    );
  }
}