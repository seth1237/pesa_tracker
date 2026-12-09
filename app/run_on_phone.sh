#!/usr/bin/env bash
# Run Pesa Tracker on a connected Android phone / emulator.
set -euo pipefail
cd "$(dirname "$0")"
export PATH="${HOME}/flutter/bin:${PATH}"
export ANDROID_HOME="${ANDROID_HOME:-$HOME/Android/Sdk}"
export ANDROID_SDK_ROOT="${ANDROID_SDK_ROOT:-$ANDROID_HOME}"

if ! flutter devices 2>/dev/null | grep -qi android; then
  echo "No Android device found. Plug in the phone with USB debugging on."
  flutter devices
  exit 1
fi

flutter pub get
flutter run --release
