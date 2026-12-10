#!/usr/bin/env bash
# Run the QA skill's Android path for real: two of this app's Maestro flows as test
# cases through qa-agent-skills' android-run.sh (screen video, screenshots, JUnit), then
# its report.py, which refuses a report missing a video or an outcome.
# Runs on CI's emulator after the Maestro suite, with the app installed.
#   tool/qa_skill_android.sh
set -euo pipefail
# Pinned to a commit of qa-agent-skills, so a change there can't change this run.
KIT_SHA=7eefdecdfec7ae07d06566584939b9d2c511c22c
kit_url="https://raw.githubusercontent.com/Kurtis-H/qa-agent-skills/$KIT_SHA/skills/test-and-report-on-pr/kit"
run=qa-run
rm -rf "$run" && mkdir -p "$run/kit"
for f in android-run.sh report.py; do curl -fsSL "$kit_url/$f" -o "$run/kit/$f"; done
chmod +x "$run/kit/android-run.sh"

cat > "$run/plan.json" <<'JSON'
{
  "pr": {"repo": "Kurtis-H/booking-mobile", "number": 0, "title": "The QA skill's Android path, on CI's emulator", "head_sha": "", "base": "main"},
  "platforms": ["android"],
  "cases": [
    {"id": "TC-A1", "title": "Sign-in explains each error", "why": "Proves the Android path end to end on a flow that changes nothing",
     "kind": "automated", "platforms": ["android"], "steps": ["Open the app", "Sign in with empty fields, a wrong password and an unknown key"],
     "expected": "Each error is named on the sign-in screen"},
    {"id": "TC-A2", "title": "An 11th seat can't be picked", "why": "A boundary of the seat limit, on a phone",
     "kind": "automated", "platforms": ["android"], "steps": ["Open event 5", "Pick 10 seats", "Try an 11th"],
     "expected": "The 11th isn't selected and the app says the limit is 10"}
  ]
}
JSON
status=0
"$run/kit/android-run.sh" "$run" TC-A1 .maestro/sign_in_errors.yaml || status=1
"$run/kit/android-run.sh" "$run" TC-A2 .maestro/seat_limit.yaml || status=1
python3 "$run/kit/report.py" "$run"
cat "$run/report.md" >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
ls -la "$run"/results/android/*/
exit "$status"
