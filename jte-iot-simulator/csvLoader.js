const fs = require('fs');
const path = require('path');

const PARAMS = ['pm25', 'pm10', 'co', 'so2', 'no2', 'o3'];

function loadWeeklyBreakpoints(deviceId) {
  const csvPath = path.join(__dirname, 'data', `${deviceId}.csv`);
  const raw = fs.readFileSync(csvPath, 'utf8').trim();
  const lines = raw.split(/\r?\n/).filter((l) => l.trim().length > 0);

  if (lines.length < 2) {
    throw new Error(`File CSV kosong atau tidak valid: ${csvPath}`);
  }

  const sep = lines[0].includes(';') ? ';' : ',';
  const headers = lines[0].split(sep).map((h) => h.trim());
  const col = (name) => headers.indexOf(name);

  const dayCol = col('day_index');
  const ptCol = col('point_index');
  const paramCols = Object.fromEntries(PARAMS.map((p) => [p, col(p)]));

  const weekly = {};
  for (let d = 0; d < 7; d++) {
    weekly[d] = {};
    for (const p of PARAMS) weekly[d][p] = new Array(49);
  }

  for (let i = 1; i < lines.length; i++) {
    const cells = lines[i].split(sep).map((c) => c.trim());
    const d = Number(cells[dayCol]);
    const pt = Number(cells[ptCol]);
    if (!Number.isInteger(d) || d < 0 || d > 6 || !Number.isInteger(pt) || pt < 0 || pt > 48) {
      throw new Error(`Baris ${i + 1} tidak valid di ${csvPath}`);
    }
    for (const p of PARAMS) {
      const val = Number(cells[paramCols[p]]);
      if (Number.isNaN(val)) {
        throw new Error(`Nilai ${p} bukan angka di baris ${i + 1} (${csvPath})`);
      }
      weekly[d][p][pt] = val;
    }
  }

  for (let d = 0; d < 7; d++) {
    for (const p of PARAMS) {
      if (weekly[d][p].some((v) => v === undefined)) {
        throw new Error(`Data tidak lengkap untuk hari ${d}, parameter ${p} di ${csvPath}`);
      }
    }
  }

  return weekly;
}

module.exports = { loadWeeklyBreakpoints };