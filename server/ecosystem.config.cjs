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
        SMTP_HOST: process.env.SMTP_HOST || '',
        SMTP_PORT: process.env.SMTP_PORT || '587',
        SMTP_USER: process.env.SMTP_USER || '',
        SMTP_PASS: process.env.SMTP_PASS || '',
        SMTP_FROM: process.env.SMTP_FROM || '',
        SYSTEM_FROM_NAME: process.env.SYSTEM_FROM_NAME || 'ElevateApp',
        PUBLIC_BASE: process.env.PUBLIC_BASE || 'https://pesa.codewithseth.co.ke',
      },
    },
  ],
};
