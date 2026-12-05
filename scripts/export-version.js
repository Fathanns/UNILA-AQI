/**
 * scripts/export-version.js
 *
 * Menggabungkan seluruh file kode sumber UNILA-AQI (Flutter, Backend, Simulator)
 * ke dalam satu file `version.txt` di root workspace secara otomatis.
 *
 * Aman: otomatis mengecualikan `.env`, `node_modules`, `build`, `.dart_tool`, `.git`, dll.
 * Jalankan manual: `node scripts/export-version.js`
 * Atau otomatis setiap Ctrl+S via extension VS Code "Run on Save" (emeraldwalk.RunOnSave).
 */

const fs = require('fs');
const path = require('path');

const ROOT_DIR = path.resolve(__dirname, '..');
const OUTPUT_FILE = path.join(ROOT_DIR, 'version.txt');
const SEPARATOR = '='.repeat(192);

// Folder yang selalu dilewati
const IGNORED_DIRS = new Set([
  'node_modules',
  '.git',
  '.dart_tool',
  '.vscode',
  '.idea',
  'build',
  'android',
  'ios',
  'web',
  'windows',
  'linux',
  'macos',
  'assets',
  'coverage',
  'dist',
  'scripts',
]);

// File sensitif / hasil generate yang selalu dilewati
const IGNORED_FILES = new Set([
  '.env',
  '.env.local',
  '.env.production',
  '.env.development',
  'version.txt',
  'package-lock.json',
  'pubspec.lock',
]);

// Ekstensi atau nama file spesifik yang disertakan
const ALLOWED_EXTS = new Set(['.dart', '.js']);
const ALLOWED_EXACT_FILES = new Set([
  'pubspec.yaml',
  'package.json',
  'Dockerfile',
  'ecosystem.config.js',
]);

function isIgnoredFile(filename) {
  if (IGNORED_FILES.has(filename)) return true;
  if (filename.startsWith('.env')) return true;
  return false;
}

function isIncludedFile(filename) {
  if (isIgnoredFile(filename)) return false;
  if (ALLOWED_EXACT_FILES.has(filename)) return true;
  return ALLOWED_EXTS.has(path.extname(filename).toLowerCase());
}

function collectFiles(dirPath, results = []) {
  if (!fs.existsSync(dirPath)) return results;

  const entries = fs.readdirSync(dirPath, { withFileTypes: true });
  // Urutkan alfabetis agar diff & struktur selalu konsisten
  entries.sort((a, b) => a.name.localeCompare(b.name));

  for (const entry of entries) {
    const fullPath = path.join(dirPath, entry.name);
    if (entry.isDirectory()) {
      if (!IGNORED_DIRS.has(entry.name)) {
        collectFiles(fullPath, results);
      }
    } else if (entry.isFile()) {
      if (isIncludedFile(entry.name)) {
        results.push(fullPath);
      }
    }
  }
  return results;
}

function buildSection(label, targetPaths) {
  const files = [];
  for (const rel of targetPaths) {
    const abs = path.join(ROOT_DIR, rel);
    if (!fs.existsSync(abs)) continue;
    const stat = fs.statSync(abs);
    if (stat.isDirectory()) {
      collectFiles(abs, files);
    } else if (stat.isFile() && isIncludedFile(path.basename(abs))) {
      files.push(abs);
    }
  }

  if (files.length === 0) return '';

  const chunks = [`${label}:\n`];
  for (const filePath of files) {
    const content = fs.readFileSync(filePath, 'utf8').replace(/\r\n/g, '\n');
    chunks.push(`${filePath}\n\n${content.trimEnd()}\n\n${SEPARATOR}\n`);
  }
  return chunks.join('\n');
}

function main() {
  const startedAt = Date.now();

  const sections = [
    buildSection('FRONTEND', ['unila_aqi/lib', 'unila_aqi/pubspec.yaml']),
    buildSection('BACKEND', [
      'unila-aqi-backend/src',
      'unila-aqi-backend/Dockerfile',
      'unila-aqi-backend/package.json',
    ]),
    buildSection('IOT SIMULATOR', [
      'unila-iot-simulator',
      'ecosystem.config.js',
    ]),
  ].filter(Boolean);

  const output = sections.join('\n\n');

  // Tulis ke file sementara lalu rename agar atomic (tidak korup saat dibaca)
  const tmpFile = `${OUTPUT_FILE}.tmp`;
  fs.writeFileSync(tmpFile, output, 'utf8');
  fs.renameSync(tmpFile, OUTPUT_FILE);

  const elapsed = Date.now() - startedAt;
  console.log(`✅ version.txt updated (${(Buffer.byteLength(output) / 1024).toFixed(1)} KB, ${elapsed} ms)`);
}

main();