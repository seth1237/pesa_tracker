# Pesa Tracker

Android app (Flutter) that reads M-PESA messages, stores transactions on the phone (SQLite)
and syncs them to your own server (Node + PostgreSQL).

## Get the APK
**Without installing anything:** push this folder to a private GitHub repository. Open
**Actions → Build APK**, wait for it to finish and download `pesa-tracker-apk`.

**On your computer** (Flutter installed):

    cd app
    ./setup_android.sh      # on Windows, run it from Git Bash
    flutter test
    flutter build apk --release

The APK is in `app/build/app/outputs/flutter-apk/`.

## Install
Open the APK on the phone and allow installing from that source. Allow SMS access when asked.
If Android greys the permission out: Settings → Apps → Pesa Tracker → ⋮ → Allow restricted settings.

## Run the sync server
Create a file named `.env` next to `docker-compose.yml`:

    DB_PASSWORD=<long random letters and digits>
    SYNC_TOKEN=<at least 24 random characters>

Then `docker compose up -d`. The server listens on this machine only. To reach it from the phone,
put it behind HTTPS (a reverse proxy such as Caddy, or a tunnel). Android blocks plain `http://`
in release builds. Enter the `https://` address and the token under Settings in the app, then tap Sync.

Server tests: `cd server && npm install && DATABASE_URL=postgres://... npm test`

## What it does
- Reads messages from the `MPESA` sender when you open or return to the app.
- Understands send, pay bill, till, receive, withdraw, deposit, airtime, M-Shwari/KCB M-PESA
  transfers and reversals.
- Shows money in and out, categories, top payees, budgets and notes on your habits.
- Tap a transaction to change its category.

## Limits of this version
- Fuliza borrowing and charges are not tracked. Bank messages are not parsed.
- Budgets stay on the phone and are not synced.
- Sync is manual and for one person (one token).
- Raw message text is not stored or uploaded; names and phone numbers in payee fields are.
- APKs from different build machines are signed with different debug keys, so a new GitHub
  build needs the old app uninstalled first. Sync before doing that, or set up your own signing key.
# pesa_tracker
