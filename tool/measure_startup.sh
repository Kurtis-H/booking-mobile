#!/usr/bin/env bash
# Measures cold start the same way as booking-rn's CI, so the two apps compare on equal terms:
# install the release APK, then three times force-stop, launch, and read Android's own
# TotalTime from `am start -W`. Runs on a booted emulator.
set -euo pipefail

apk=${1:-build/app/outputs/flutter-apk/app-release.apk}
activity=dev.kurtish.booking_mobile/.MainActivity
out=${2:-startup.md}

adb shell settings put global hide_error_dialogs 1 || true
adb install -r "$apk" > /dev/null
# The first launch after install also pays for setup (both apps measured the same way).
adb shell am start -W -n "$activity" > /dev/null
sleep 5

{
  echo "## Cold start (release build, CI emulator)"
  echo
  echo "| Run | TotalTime (ms) |"
  echo "|---|---:|"
  for run in 1 2 3; do
    adb shell am force-stop dev.kurtish.booking_mobile
    sleep 2
    ms=$(adb shell am start -W -n "$activity" | tr -d '\r' | awk -F': ' '/TotalTime/ {print $2}')
    echo "| $run | $ms |"
  done
} | tee "$out"
