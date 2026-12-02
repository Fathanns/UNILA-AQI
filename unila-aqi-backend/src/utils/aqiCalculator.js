/**
 * ISPU Calculator — Permen LHK No. P.14/MENLHK/SETJEN/KUM.1/7/2020
 * Breakpoint kontinu (tanpa celah desimal antar segmen).
 * Nilai ISPU dipertahankan hingga 2 angka di belakang koma (pembulatan standar),
 * dengan proteksi batas kategori (mis. 50.004 -> 50.01 agar tetap di kategori Sedang).
 * AQI = MAX dari semua parameter polutan yang VALID (non-null dan >= 0).
 * Jika semua null atau negatif → aqi = null, category = 'no_data'.
 */

const PM25_BREAKPOINTS = [
  { ispuLow: 0,   ispuHigh: 50,  concLow: 0,     concHigh: 15.5  },
  { ispuLow: 50,  ispuHigh: 100, concLow: 15.5,  concHigh: 55.4  },
  { ispuLow: 100, ispuHigh: 200, concLow: 55.4,  concHigh: 150.4 },
  { ispuLow: 200, ispuHigh: 300, concLow: 150.4, concHigh: 250.4 },
  { ispuLow: 300, ispuHigh: 500, concLow: 250.4, concHigh: 500   },
];
const PM10_BREAKPOINTS = [
  { ispuLow: 0,   ispuHigh: 50,  concLow: 0,   concHigh: 50  },
  { ispuLow: 50,  ispuHigh: 100, concLow: 50,  concHigh: 150 },
  { ispuLow: 100, ispuHigh: 200, concLow: 150, concHigh: 350 },
  { ispuLow: 200, ispuHigh: 300, concLow: 350, concHigh: 420 },
  { ispuLow: 300, ispuHigh: 500, concLow: 420, concHigh: 500 },
];
const CO_BREAKPOINTS = [
  { ispuLow: 0,   ispuHigh: 50,  concLow: 0,     concHigh: 4000  },
  { ispuLow: 50,  ispuHigh: 100, concLow: 4000,  concHigh: 8000  },
  { ispuLow: 100, ispuHigh: 200, concLow: 8000,  concHigh: 15000 },
  { ispuLow: 200, ispuHigh: 300, concLow: 15000, concHigh: 30000 },
  { ispuLow: 300, ispuHigh: 500, concLow: 30000, concHigh: 45000 },
];
const SO2_BREAKPOINTS = [
  { ispuLow: 0,   ispuHigh: 50,  concLow: 0,   concHigh: 52   },
  { ispuLow: 50,  ispuHigh: 100, concLow: 52,  concHigh: 180  },
  { ispuLow: 100, ispuHigh: 200, concLow: 180, concHigh: 400  },
  { ispuLow: 200, ispuHigh: 300, concLow: 400, concHigh: 800  },
  { ispuLow: 300, ispuHigh: 500, concLow: 800, concHigh: 1200 },
];
const O3_BREAKPOINTS = [
  { ispuLow: 0,   ispuHigh: 50,  concLow: 0,   concHigh: 120  },
  { ispuLow: 50,  ispuHigh: 100, concLow: 120, concHigh: 235  },
  { ispuLow: 100, ispuHigh: 200, concLow: 235, concHigh: 400  },
  { ispuLow: 200, ispuHigh: 300, concLow: 400, concHigh: 800  },
  { ispuLow: 300, ispuHigh: 500, concLow: 800, concHigh: 1000 },
];
const NO2_BREAKPOINTS = [
  { ispuLow: 0,   ispuHigh: 50,  concLow: 0,    concHigh: 80   },
  { ispuLow: 50,  ispuHigh: 100, concLow: 80,   concHigh: 200  },
  { ispuLow: 100, ispuHigh: 200, concLow: 200,  concHigh: 1130 },
  { ispuLow: 200, ispuHigh: 300, concLow: 1130, concHigh: 2260 },
  { ispuLow: 300, ispuHigh: 500, concLow: 2260, concHigh: 3000 },
];

const isValidNumber = (v) =>
  typeof v === 'number' && Number.isFinite(v) && !Number.isNaN(v);

/**
 * Pembulatan standar 2 desimal dengan proteksi batas kategori ISPU.
 * Jika nilai eksak berada di atas batas bawah segmen (50, 100, 200, 300)
 * namun pembulatan standar menurunkannya ke batas tersebut (mis. 50.004 -> 50),
 * maka dinaikkan menjadi batas + 0.01 (mis. 50.01) agar kategori tidak turun.
 */
function roundISPU(rawIspu, segmentLowerBound = 0) {
  const clamped = Math.max(0, Math.min(500, rawIspu));
  let rounded = Math.round((clamped + Number.EPSILON) * 100) / 100;
  if (segmentLowerBound > 0 && clamped > segmentLowerBound && rounded <= segmentLowerBound) {
    rounded = Number((segmentLowerBound + 0.01).toFixed(2));
  }
  return rounded;
}

function calculateISPUFromConcentration(concentration, breakpoints) {
  if (!isValidNumber(concentration) || concentration < 0) return null;

  for (const bp of breakpoints) {
    if (concentration <= bp.concHigh) {
      if (concentration === bp.concLow) return bp.ispuLow;
      if (concentration === bp.concHigh) return bp.ispuHigh;
      const concRange = bp.concHigh - bp.concLow;
      if (concRange === 0) return bp.ispuHigh;
      const ispu =
        ((bp.ispuHigh - bp.ispuLow) / concRange) *
          (concentration - bp.concLow) +
        bp.ispuLow;
      return roundISPU(ispu, bp.ispuLow);
    }
  }
  return 500;
}

const calculateISPUFromPM25 = (v) => calculateISPUFromConcentration(v, PM25_BREAKPOINTS);
const calculateISPUFromPM10 = (v) => calculateISPUFromConcentration(v, PM10_BREAKPOINTS);
const calculateISPUFromCO   = (v) => calculateISPUFromConcentration(v, CO_BREAKPOINTS);
const calculateISPUFromSO2  = (v) => calculateISPUFromConcentration(v, SO2_BREAKPOINTS);
const calculateISPUFromO3   = (v) => calculateISPUFromConcentration(v, O3_BREAKPOINTS);
const calculateISPUFromNO2  = (v) => calculateISPUFromConcentration(v, NO2_BREAKPOINTS);

/**
 * Hitung AQI (ISPU) = MAX dari semua polutan yang VALID (non-null dan >= 0).
 * Parameter bernilai negatif diabaikan dari perhitungan ISPU sehingga polutan
 * lain yang valid tetap menentukan nilai AQI.
 * Bila SEMUA null atau tidak valid (< 0) → aqi: null, category: 'no_data'.
 * Tie-breaker: CO → SO2 → O3 → NO2 → PM2.5 → PM10
 */
function calculateAQI(pm25 = null, pm10 = null, co = null, so2 = null, o3 = null, no2 = null) {
  const ispuPM25 = calculateISPUFromPM25(pm25);
  const ispuPM10 = calculateISPUFromPM10(pm10);
  const ispuCO   = calculateISPUFromCO(co);
  const ispuSO2  = calculateISPUFromSO2(so2);
  const ispuO3   = calculateISPUFromO3(o3);
  const ispuNO2  = calculateISPUFromNO2(no2);

  const ordered = [
    ...(ispuCO   !== null ? [{ name: 'co',   value: ispuCO   }] : []),
    ...(ispuSO2  !== null ? [{ name: 'so2',  value: ispuSO2  }] : []),
    ...(ispuO3   !== null ? [{ name: 'o3',   value: ispuO3   }] : []),
    ...(ispuNO2  !== null ? [{ name: 'no2',  value: ispuNO2  }] : []),
    ...(ispuPM25 !== null ? [{ name: 'pm25', value: ispuPM25 }] : []),
    ...(ispuPM10 !== null ? [{ name: 'pm10', value: ispuPM10 }] : []),
  ];

  if (ordered.length === 0) {
    const cat = getAQICategory(null);
    return {
      aqi: null,
      ispuPM25: null, ispuPM10: null, ispuCO: null,
      ispuSO2: null, ispuO3: null, ispuNO2: null,
      dominant: null,
      category: cat.category,
      color: cat.color,
      label: cat.label,
    };
  }

  const aqi = Math.max(...ordered.map((c) => c.value));
  const dominant = ordered.find((c) => c.value === aqi)?.name || null;

  const cat = getAQICategory(aqi);

  return {
    aqi,
    ispuPM25, ispuPM10, ispuCO, ispuSO2, ispuO3, ispuNO2,
    dominant,
    category: cat.category,
    color: cat.color,
    label: cat.label,
  };
}

function getAQICategory(aqi) {
  if (!isValidNumber(aqi) || aqi < 0) {
    return { category: 'no_data', color: '#BDBDBD', label: 'Tidak Ada Data' };
  }
  if (aqi <= 50)  return { category: 'baik',               color: '#00E400', label: 'Baik' };
  if (aqi <= 100) return { category: 'sedang',             color: '#0000FF', label: 'Sedang' };
  if (aqi <= 200) return { category: 'tidak_sehat',        color: '#FFFF00', label: 'Tidak Sehat' };
  if (aqi <= 300) return { category: 'sangat_tidak_sehat', color: '#FF0000', label: 'Sangat Tidak Sehat' };
  return { category: 'berbahaya', color: '#000000', label: 'Berbahaya' };
}

function aqiToConcentration(aqi, breakpoints) {
  if (!isValidNumber(aqi) || aqi <= 0) return 0;
  const target = Math.min(500, aqi);
  for (const bp of breakpoints) {
    if (target <= bp.ispuHigh) {
      const ispuRange = bp.ispuHigh - bp.ispuLow;
      if (ispuRange === 0) return bp.concLow;
      const ratio = (target - bp.ispuLow) / ispuRange;
      return Math.round(bp.concLow + ratio * (bp.concHigh - bp.concLow));
    }
  }
  return 500;
}

const aqiToPm25 = (v) => aqiToConcentration(v, PM25_BREAKPOINTS);
const aqiToSO2  = (v) => aqiToConcentration(v, SO2_BREAKPOINTS);
const aqiToO3   = (v) => aqiToConcentration(v, O3_BREAKPOINTS);
const aqiToNO2  = (v) => aqiToConcentration(v, NO2_BREAKPOINTS);

const evaluateParameter = (type, value) => {
  const catFor = (ispu) => getAQICategory(ispu);
  switch (type) {
    case 'pm25': { const i = calculateISPUFromPM25(value); const c = catFor(i); return { status: c.category, color: c.color, ispu: i }; }
    case 'pm10': { const i = calculateISPUFromPM10(value); const c = catFor(i); return { status: c.category, color: c.color, ispu: i }; }
    case 'co':   { const i = calculateISPUFromCO(value);   const c = catFor(i); return { status: c.category, color: c.color, ispu: i }; }
    case 'so2':  { const i = calculateISPUFromSO2(value);  const c = catFor(i); return { status: c.category, color: c.color, ispu: i }; }
    case 'o3':   { const i = calculateISPUFromO3(value);   const c = catFor(i); return { status: c.category, color: c.color, ispu: i }; }
    case 'no2':  { const i = calculateISPUFromNO2(value);  const c = catFor(i); return { status: c.category, color: c.color, ispu: i }; }
    case 'temperature':
      if (!isValidNumber(value) || value < 0) return { status: 'invalid', color: '#BDBDBD' };
      if (value < 20.5) return { status: 'dingin', color: '#2196F3' };
      if (value < 22.8) return { status: 'sejuk_nyaman', color: '#FFC107' };
      if (value < 25.8) return { status: 'nyaman_optimal', color: '#28A745' };
      if (value <= 27.1) return { status: 'hangat_nyaman', color: '#FFC107' };
      return { status: 'panas', color: '#DC3545' };
    case 'humidity':
      if (!isValidNumber(value) || value < 0) return { status: 'invalid', color: '#BDBDBD' };
      if (value < 40) return { status: 'kurang_lembab', color: '#DC3545' };
      if (value <= 60) return { status: 'baik', color: '#28A745' };
      return { status: 'lembab', color: '#DC3545' };
    default:
      return { status: 'unknown', color: '#CCCCCC' };
  }
};

module.exports = {
  calculateISPUFromPM25,
  calculateISPUFromPM10,
  calculateISPUFromCO,
  calculateISPUFromSO2,
  calculateISPUFromO3,
  calculateISPUFromNO2,
  calculateAQI,
  getAQICategory,
  evaluateParameter,
  aqiToPm25,
  aqiToSO2,
  aqiToO3,
  aqiToNO2,
  calculateAQIFromPM25: (pm25) => {
    const ispu = calculateISPUFromPM25(pm25);
    if (ispu == null) {
      const cat = getAQICategory(null);
      return { aqi: null, category: cat.category, color: cat.color };
    }
    const cat = getAQICategory(ispu);
    return { aqi: ispu, category: cat.category, color: cat.color };
  },
};