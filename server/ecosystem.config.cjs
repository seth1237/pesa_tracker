/** PM2 process file — same style as the other apps on this VPS. */
module.exports = {
  apps: [
    {
      name: 'pesa-api',
      script: 'server.js',
      cwd: __dirname,
      instances: 1,
      exec_mode: 'fork',
      autorestart: true,
      watch: false,
      max_memory_restart: '250M',
      time: true,
      env: {
        NODE_ENV: 'production',
        PORT: 3010,
      },
    },
  ],
};
