#!/usr/bin/env bash
# Measures cold start the same way as booking-rn's CI, so the two apps compare on equal terms:
# install the release APK, then ten times force-stop, launch, and read Android's own
# TotalTime from `am start -W`; report the median. Runs on a booted emulator.
set -euo pipefail

apk=${1:-build/app/outputs/flutter-apk/app-release.apk}
activity=dev.kurtish.booking_mobile/.MainActivity
out=${2:-startup.md}

adb shell settings put global hide_error_dialogs 1 || true
adb install -r "$apk" > /dev/null
# The first launch after install also pays for setup (both apps measured the same way).
adb shell am start -W -n "$activity" > /dev/null
sleep 5

# Ten launches: a CI emulator is noisy, so the median is the number to compare.
times=()
for _ in $(seq 1 10); do
  adb shell am force-stop dev.kurtish.booking_mobile
  sleep 2
  times+=("$(adb shell am start -W -n "$activity" | tr -d '\r' | awk -F': ' '/TotalTime/ {print $2}')")
done
sorted=$(printf '%s\n' "${times[@]}" | sort -n | tr '\n' ' ')
read -r -a s <<< "$sorted"
{
  echo "## Cold start (release build, CI emulator, 10 launches)"
  echo
  echo "Median $(( (s[4] + s[5]) / 2 )) ms, fastest ${s[0]} ms, slowest ${s[9]} ms. All: ${times[*]}"
  echo
} | tee "$out"
