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

## Run the sync server (local)
Create a file named `.env` next to `docker-compose.yml`:

    DB_PASSWORD=<long random letters and digits>
    # Optional legacy token (24+ chars). New installs use email accounts instead.
    SYNC_TOKEN=

Then `docker compose up -d`. The API binds to `127.0.0.1:3000` only.

## Deploy the sync **server only** (VPS)
The phone app is **not** hosted on the VPS. You only run the Node + Postgres sync API
behind HTTPS. Install Elevate APKs on phones separately.

DNS A record for `pesa.codewithseth.co.ke` → your VPS IP (`102.68.86.194`).

On the VPS (as root):

    apt update
    apt install -y nginx certbot python3-certbot-nginx
    # Docker: https://docs.docker.com/engine/install/ubuntu/

    cd ~/pesa_tracker
    # You only need server/, docker-compose.yml, .env, deploy/ — not a Flutter build
    bash deploy/vps.sh

That starts Postgres + the API on localhost:3000, nginx for `pesa.codewithseth.co.ke`,
and Let's Encrypt HTTPS.

In the Elevate app on your phone, server address:

    https://pesa.codewithseth.co.ke

Check: `curl -fsS https://pesa.codewithseth.co.ke/health` → `{"ok":true}`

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
- Cloud account create/login needs network; day-to-day use and PIN unlock work offline.
- Sync is automatic when online (and via the Sync button).
- Raw message text is not stored or uploaded; names and phone numbers in payee fields are.
- APKs from different build machines are signed with different debug keys, so a new GitHub
  build needs the old app uninstalled first. Sync before doing that, or set up your own signing key.
# pesa_tracker
