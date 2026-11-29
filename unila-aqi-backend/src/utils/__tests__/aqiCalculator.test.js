/**
 * ============================================================================
 * UNIT TEST — src/utils/aqiCalculator.js
 * ============================================================================
 * Standar acuan: Permen LHK No. P.14/MENLHK/SETJEN/KUM.1/7/2020
 * Rumus: I = ((Ia - Ib) / (Xa - Xb)) * (Xx - Xb) + Ib
 * ============================================================================
 */

const { test, describe } = require('node:test');
const assert = require('node:assert');

const {
  calculateISPUFromPM25,
  calculateISPUFromPM10,
  calculateISPUFromCO,
  calculateISPUFromSO2,
  calculateISPUFromO3,
  calculateISPUFromNO2,
  calculateAQI,
  getAQICategory,
} = require('../aqiCalculator');

describe('calculateISPUFromPM25 — Permen LHK P.14/2020', () => {
  test('PM2.5 = 0 → ISPU 0', () => {
    assert.strictEqual(calculateISPUFromPM25(0), 0);
  });

  test('PM2.5 = 15.5 → ISPU 50 (batas atas Baik)', () => {
    assert.strictEqual(calculateISPUFromPM25(15.5), 50);
  });

  test('PM2.5 = 31 → ISPU 69 (contoh resmi segmen Sedang 15.5–55.4)', () => {
    // ((100 - 50) / (55.4 - 15.5)) * (31 - 15.5) + 50 = 69.42 → 69
    assert.strictEqual(calculateISPUFromPM25(31), 69);
  });

  test('PM2.5 = 55.4 → ISPU 100 (batas atas Sedang)', () => {
    assert.strictEqual(calculateISPUFromPM25(55.4), 100);
  });

  test('PM2.5 = 150.4 → ISPU 200 (batas atas Tidak Sehat)', () => {
    assert.strictEqual(calculateISPUFromPM25(150.4), 200);
  });

  test('PM2.5 = 250.4 → ISPU 300 (batas atas Sangat Tidak Sehat)', () => {
    assert.strictEqual(calculateISPUFromPM25(250.4), 300);
  });

  test('PM2.5 = 500 → ISPU 500 (batas atas Berbahaya)', () => {
    assert.strictEqual(calculateISPUFromPM25(500), 500);
  });

  test('PM2.5 = 1000 → ISPU 500 (di-clamp ke batas atas)', () => {
    assert.strictEqual(calculateISPUFromPM25(1000), 500);
  });

  test('PM2.5 negatif / NaN / null → null', () => {
    assert.strictEqual(calculateISPUFromPM25(-5), null);
    assert.strictEqual(calculateISPUFromPM25(NaN), null);
    assert.strictEqual(calculateISPUFromPM25(null), null);
  });
});

describe('calculateISPUFromPM10 — Permen LHK P.14/2020 (kontinu untuk desimal)', () => {
  test('PM10 = 50 → ISPU 50', () => {
    assert.strictEqual(calculateISPUFromPM10(50), 50);
  });

  test('PM10 = 50.4 → ISPU 50 (tidak minus/error di celah desimal)', () => {
    // ((100 - 50) / (150 - 50)) * (50.4 - 50) + 50 = 50.2 → 50
    assert.strictEqual(calculateISPUFromPM10(50.4), 50);
  });

  test('PM10 = 150 → ISPU 100', () => {
    assert.strictEqual(calculateISPUFromPM10(150), 100);
  });

  test('PM10 = 350 → ISPU 200', () => {
    assert.strictEqual(calculateISPUFromPM10(350), 200);
  });

  test('PM10 = 420 → ISPU 300', () => {
    assert.strictEqual(calculateISPUFromPM10(420), 300);
  });
});

describe('calculateISPUFromSO2, CO, O3, NO2 — Permen LHK P.14/2020', () => {
  test('SO2 batas segmen: 52 → 50, 180 → 100, 400 → 200, 800 → 300, 1200 → 500', () => {
    assert.strictEqual(calculateISPUFromSO2(52), 50);
    assert.strictEqual(calculateISPUFromSO2(180), 100);
    assert.strictEqual(calculateISPUFromSO2(400), 200);
    assert.strictEqual(calculateISPUFromSO2(800), 300);
    assert.strictEqual(calculateISPUFromSO2(1200), 500);
  });

  test('CO batas segmen: 4000 → 50, 8000 → 100, 15000 → 200, 30000 → 300, 45000 → 500', () => {
    assert.strictEqual(calculateISPUFromCO(4000), 50);
    assert.strictEqual(calculateISPUFromCO(8000), 100);
    assert.strictEqual(calculateISPUFromCO(15000), 200);
    assert.strictEqual(calculateISPUFromCO(30000), 300);
    assert.strictEqual(calculateISPUFromCO(45000), 500);
  });

  test('O3 batas segmen: 120 → 50, 235 → 100, 400 → 200, 800 → 300, 1000 → 500', () => {
    assert.strictEqual(calculateISPUFromO3(120), 50);
    assert.strictEqual(calculateISPUFromO3(235), 100);
    assert.strictEqual(calculateISPUFromO3(400), 200);
    assert.strictEqual(calculateISPUFromO3(800), 300);
    assert.strictEqual(calculateISPUFromO3(1000), 500);
  });

  test('NO2 batas segmen: 80 → 50, 200 → 100, 1130 → 200, 2260 → 300, 3000 → 500', () => {
    assert.strictEqual(calculateISPUFromNO2(80), 50);
    assert.strictEqual(calculateISPUFromNO2(200), 100);
    assert.strictEqual(calculateISPUFromNO2(1130), 200);
    assert.strictEqual(calculateISPUFromNO2(2260), 300);
    assert.strictEqual(calculateISPUFromNO2(3000), 500);
  });
});

describe('calculateAQI — AQI = MAX dari parameter tersedia', () => {
  test('PM2.5 dominan: PM2.5=31, PM10=30 → AQI 69, dominant "pm25"', () => {
    const r = calculateAQI(31, 30);
    assert.strictEqual(r.aqi, 69);
    assert.strictEqual(r.dominant, 'pm25');
    assert.strictEqual(r.category, 'sedang');
  });

  test('SO2 dominan: PM2.5=10, PM10=20, CO=1000, SO2=290 → AQI 150, dominant "so2"', () => {
    // SO2 = 290 → ((200-100)/(400-180))*(290-180)+100 = 150
    const r = calculateAQI(10, 20, 1000, 290);
    assert.strictEqual(r.aqi, 150);
    assert.strictEqual(r.dominant, 'so2');
    assert.strictEqual(r.category, 'tidak_sehat');
  });

  test('Semua null → aqi null, category "no_data"', () => {
    const r = calculateAQI(null, null, null, null, null, null);
    assert.strictEqual(r.aqi, null);
    assert.strictEqual(r.category, 'no_data');
    assert.strictEqual(r.dominant, null);
  });

  test('Input ekstrem (600, 600) → AQI 500, category "berbahaya"', () => {
    const r = calculateAQI(600, 600);
    assert.strictEqual(r.aqi, 500);
    assert.strictEqual(r.category, 'berbahaya');
  });
});

describe('getAQICategory — batas kategori Permen LHK P.14/2020', () => {
  test('Batas antar kategori: 50/51, 100/101, 200/201, 300/301, 500', () => {
    assert.strictEqual(getAQICategory(50).category, 'baik');
    assert.strictEqual(getAQICategory(51).category, 'sedang');
    assert.strictEqual(getAQICategory(100).category, 'sedang');
    assert.strictEqual(getAQICategory(101).category, 'tidak_sehat');
    assert.strictEqual(getAQICategory(200).category, 'tidak_sehat');
    assert.strictEqual(getAQICategory(201).category, 'sangat_tidak_sehat');
    assert.strictEqual(getAQICategory(300).category, 'sangat_tidak_sehat');
    assert.strictEqual(getAQICategory(301).category, 'berbahaya');
    assert.strictEqual(getAQICategory(500).category, 'berbahaya');
  });
});