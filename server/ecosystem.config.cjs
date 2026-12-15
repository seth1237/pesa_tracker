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
      // Values come from the shell that runs `pm2 start` (start-pesa-api.sh sources .env).
      env: {
        NODE_ENV: 'production',
        PORT: process.env.PORT || '3012',
        HOST: process.env.HOST || '127.0.0.1',
        DATABASE_URL: process.env.DATABASE_URL || '',
        SYNC_TOKEN: process.env.SYNC_TOKEN || '',
      },
    },
  ],
};
