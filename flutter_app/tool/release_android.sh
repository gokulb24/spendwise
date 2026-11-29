#!/usr/bin/env bash
# Build a signed release APK and send it to the family via Firebase App
# Distribution. Family members get a notification + email to update.
#
#   tool/release_android.sh "What changed in this version"
#
# Needs: android/key.properties (the release key, never committed), the
# Firebase CLI signed in (`firebase login`), and a version bump in
# pubspec.yaml (Android only installs a higher versionCode, the +N part).
set -euo pipefail
cd "$(dirname "$0")/.."

APP_ID="1:765758847064:android:8b36c0d82899f26a30322d"
PROJECT="family-expenses-2b31c"
GROUP="family"
NOTES="${1:-}"
FIREBASE="${FIREBASE:-firebase}"

[ -f android/key.properties ] || { echo "Missing android/key.properties (release key)."; exit 1; }
[ -n "$NOTES" ] || { echo 'Usage: tool/release_android.sh "What changed"'; exit 1; }

echo "Building $(grep '^version:' pubspec.yaml)…"
flutter build apk --release

"$FIREBASE" appdistribution:distribute build/app/outputs/flutter-apk/app-release.apk \
  --app "$APP_ID" --project "$PROJECT" \
  --groups "$GROUP" --release-notes "$NOTES"
