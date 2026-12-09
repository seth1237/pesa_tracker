#!/usr/bin/env bash
# Generates the Android project and adds the SMS reader. Safe to run again.
set -euo pipefail
cd "$(dirname "$0")"
flutter create --platforms=android --org com.example --project-name pesa_tracker .
rm -f test/widget_test.dart
cp android_overlay/MainActivity.kt android/app/src/main/kotlin/com/example/pesa_tracker/MainActivity.kt
m=android/app/src/main/AndroidManifest.xml
if ! grep -q READ_SMS "$m"; then
  sed -i.bak 's|<application|<uses-permission android:name="android.permission.READ_SMS"/>\n    <uses-permission android:name="android.permission.INTERNET"/>\n    <application android:allowBackup="false"|' "$m"
  rm "$m.bak"
fi
sed -i.bak 's|android:label="pesa_tracker"|android:label="Pesa Tracker"|' "$m" && rm "$m.bak"
flutter pub get
