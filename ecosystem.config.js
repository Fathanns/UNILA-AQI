const fs = require('fs');
const path = require('path');

const envPath = path.join(__dirname, 'unila-aqi-backend', '.env');
const envContent = fs.readFileSync(envPath, 'utf8');
const match = envContent.match(/^INGEST_SECRET=(.*)$/m);
const INGEST_SECRET = match ? match[1].trim().replace(/^["']|["']$/g, '') : '';

const simulators = [
  { name: 'iot-h18', script: 'iot-simulator-h18.js', port: 3001, subdomain: 'h18-simulator-server' },
  { name: 'iot-h19', script: 'iot-simulator-h19.js', port: 3002, subdomain: 'h19-simulator-server' },
  { name: 'iot-seminarlt1', script: 'iot-simulator-ruangSeminarLantai1.js', port: 3003, subdomain: 'ruangseminarlt1-simulator-server' },
  { name: 'iot-labKom', script: 'iot-simulator-labKom.js', port: 3004, subdomain: 'labkom-simulator-server' },
  { name: 'iot-labTd', script: 'iot-simulator-labTd.js', port: 3005, subdomain: 'labtd-simulator-server' },
  { name: 'iot-labTele', script: 'iot-simulator-labTele.js', port: 3006, subdomain: 'labtele-simulator-server' },
  { name: 'iot-sedang', script: 'iot-simulator-sedang.js', port: 3007, subdomain: 'sedang-simulator-server' },
  { name: 'iot-tidakSehat', script: 'iot-simulator-tidakSehat.js', port: 3008, subdomain: 'tidaksehat-simulator-server' },
  { name: 'iot-sangatTidakSehat', script: 'iot-simulator-sangatTidakSehat.js', port: 3009, subdomain: 'sangattidaksehat-simulator-server' },
  { name: 'iot-berbahaya', script: 'iot-simulator-berbahaya.js', port: 3010, subdomain: 'berbahaya-simulator-server' },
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
        INGEST_URL: 'https://api.vynsx.my.id/api/ingest/iot',
        INGEST_SECRET,
        PUBLIC_BASE_URL: `https://${sim.subdomain}.vynsx.my.id`,
      },
    })),
  ],
};