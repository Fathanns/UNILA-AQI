const fs = require('fs');
const path = require('path');

const envPath = path.join(__dirname, 'unila-aqi-backend', '.env');
const envContent = fs.readFileSync(envPath, 'utf8');
const match = envContent.match(/^INGEST_SECRET=(.*)$/m);
const INGEST_SECRET = match ? match[1].trim().replace(/^["']|["']$/g, '') : '';

const simulators = [
  { name: 'iot-h18', script: 'iot-simulator-h18.js', port: 3001 },
  { name: 'iot-h19', script: 'iot-simulator-h19.js', port: 3002 },
  { name: 'iot-seminarlt1', script: 'iot-simulator-ruangSeminarLantai1.js', port: 3003 },
  { name: 'iot-labKom', script: 'iot-simulator-labKom.js', port: 3004 },
  { name: 'iot-labTd', script: 'iot-simulator-labTd.js', port: 3005 },
  { name: 'iot-labTele', script: 'iot-simulator-labTele.js', port: 3006 },
];

module.exports = {
  apps: [
    {
      name: 'unila-aqi-backend',
      cwd: path.join(__dirname, 'unila-aqi-backend'),
      script: 'src/app.js',
      exec_mode: 'fork',
      instances: 1,
      autorestart: true,
      max_memory_restart: '300M',
      env: {
        NODE_ENV: 'production',
        PORT: 5000,
      },
    },
    ...simulators.map((sim) => ({
      name: sim.name,
      cwd: path.join(__dirname, 'unila-iot-simulator'),
      script: sim.script,
      exec_mode: 'fork',
      instances: 1,
      autorestart: true,
      max_memory_restart: '150M',
      env: {
        PORT: sim.port,
        INGEST_URL: 'http://127.0.0.1:5000/api/ingest/iot',
        INGEST_SECRET,
        PUBLIC_BASE_URL: `http://127.0.0.1:${sim.port}`,
      },
    })),
  ],
};
