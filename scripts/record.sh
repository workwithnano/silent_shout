#!/bin/bash
# Films one stage scenario on the pool simulator and cuts frames around each of its steps, so a
# transition can be looked at frame by frame. Called by `make record SCENARIO=<name>` inside the
# sim lane's `run`, which holds the slot, boots the pool device and exports SIM_UDID. Never boots
# a simulator of its own.
#
#   scripts/record.sh <scenario> <out dir> <xcodebuild destination>
#
# Scenarios are the ones in SilentShoutUITests/StageRecordingTests.swift (turn, done-back,
# half-turn, controls, scroll, reversal, marquee, and the options-* scenarios). Writes, in <out dir>:
#   <scenario>.mp4             H.264 at half size (portrait: the app's own orientation)
#   <scenario>-raw.mov         the simulator's own recording
#   marks.txt                  each step's time in the recording, seconds
#   <scenario>-<step>-sheet.png  frames every 1/30 s from 0.1 s before the picture starts to
#                              change after the step to 1.2 s after that
#   <scenario>-<step>-diffs.txt  frame-to-frame change across the same stretch
#   <scenario>-<step>-before.png, -after.png  full-size frames at both ends of that stretch
#   <scenario>-cpu.txt         (marquee only) CPU samples while the marquee runs
# StageRecordingTests explains the file handshake with the UI test.
set -euo pipefail

SCENARIO=${1:?usage: record.sh <scenario> <out dir> <destination>}
OUTDIR=${2:?usage: record.sh <scenario> <out dir> <destination>}
DEST=${3:?usage: record.sh <scenario> <out dir> <destination>}
: "${SIM_UDID:?run this through sim-lane.sh run (make record)}"

ROOT=$(cd "$(dirname "$0")/.." && pwd)
case "$OUTDIR" in /*) ;; *) OUTDIR="$ROOT/$OUTDIR" ;; esac
RAW="$OUTDIR/$SCENARIO-raw.mov"
OUT="$OUTDIR/$SCENARIO.mp4"
STATE="$ROOT/build/recordings/.state"
TOOL="$ROOT/build/recordings/.video-tool"
mkdir -p "$OUTDIR" "$STATE"
rm -f "$STATE"/* "$OUTDIR/$SCENARIO"* "$OUTDIR/marks.txt"

# The video tool uses only AVFoundation, CoreGraphics and CoreText.
xcrun swiftc -O -swift-version 6 -o "$TOOL" "$ROOT/scripts/video-tool.swift"

XCB_LOG="$STATE/xcodebuild.log"
REC_LOG="$STATE/recorder.log"
xcb_pid=""
rec_pid=""
cleanup() {
  # Only the processes this script started.
  if [ -n "$rec_pid" ] && kill -0 "$rec_pid" 2>/dev/null; then kill -INT "$rec_pid" 2>/dev/null || true; wait "$rec_pid" 2>/dev/null || true; fi
  if [ -n "$xcb_pid" ] && kill -0 "$xcb_pid" 2>/dev/null; then kill "$xcb_pid" 2>/dev/null || true; fi
}
trap cleanup EXIT

# Waits until a file exists, or gives up after $2 seconds (returns 1).
wait_for() {
  local file=$1 limit=$2 waited=0
  while [ ! -e "$file" ]; do
    if [ -n "$xcb_pid" ] && ! kill -0 "$xcb_pid" 2>/dev/null; then echo "record: xcodebuild ended before $(basename "$file")" >&2; return 1; fi
    [ "$waited" -ge $((limit * 5)) ] && { echo "record: no $(basename "$file") after ${limit}s" >&2; return 1; }
    perl -e 'select(undef, undef, undef, 0.2)'
    waited=$((waited + 1))
  done
}

echo "record: running StageRecordingTests, scenario $SCENARIO (log: $XCB_LOG)"
TEST_RUNNER_RECORD_DIR="$STATE" TEST_RUNNER_RECORD_SCENARIO="$SCENARIO" perl -e 'alarm 600; exec @ARGV' -- \
  xcodebuild -project "$ROOT/SilentShout.xcodeproj" -scheme SilentShout \
  -only-testing:SilentShoutUITests/StageRecordingTests \
  -destination "$DEST" -derivedDataPath "$ROOT/build" -parallel-testing-enabled NO test \
  > "$XCB_LOG" 2>&1 &
xcb_pid=$!

wait_for "$STATE/ready" 400

xcrun simctl io "$SIM_UDID" recordVideo --codec=h264 --force "$RAW" > "$REC_LOG" 2>&1 &
rec_pid=$!
# The recorder prints this once frames are being written.
n=0
until grep -q "Recording started" "$REC_LOG" 2>/dev/null; do
  kill -0 "$rec_pid" 2>/dev/null || { echo "record: recorder exited:"; cat "$REC_LOG"; exit 1; }
  [ "$n" -ge 150 ] && { echo "record: recorder did not start in 30 s" >&2; exit 1; }
  perl -e 'select(undef, undef, undef, 0.2)'; n=$((n + 1))
done
rec_start=$(perl -MTime::HiRes=time -e 'printf "%.3f", time')
echo "$rec_start" > "$OUTDIR/recording-start.txt"
touch "$STATE/recording"

if [ "$SCENARIO" = marquee ]; then
  wait_for "$STATE/shouting" 60
  # CPU while the marquee runs. Simulator apps are host processes. `top` gives instantaneous
  # figures from its second sample on, so take 11 and drop the first. The simulator's render
  # server (backboardd) does Core Animation's work, so it is sampled too.
  app_pid=$(pgrep -f '/SilentShout\.app/SilentShout( |$)' | head -1 || true)
  bb_pid=$(pgrep -f "Devices/$SIM_UDID/.*backboardd|CoreSimulator.*/backboardd$" | head -1 || true)
  [ -z "$bb_pid" ] && bb_pid=$(pgrep -x backboardd | head -1 || true)
  {
    echo "app pid: ${app_pid:-not found}   simulator backboardd pid: ${bb_pid:-not found}"
    if [ -n "$app_pid" ]; then
      args=(-pid "$app_pid"); [ -n "$bb_pid" ] && args+=(-pid "$bb_pid")
      top -l 11 -s 1 "${args[@]}" -stats pid,cpu,command 2>/dev/null \
        | awk -v app="$app_pid" -v bb="$bb_pid" '
            /^PID/ { sample++; next }
            sample > 1 && $1 == app { a[++na] = $2 }
            sample > 1 && bb != "" && $1 == bb { b[++nb] = $2 }
            END {
              line = "app %CPU samples:"; s = 0; for (i = 1; i <= na; i++) { line = line " " a[i]; s += a[i] }
              print line; if (na) printf "app mean: %.1f%% over %d samples\n", s / na, na
              if (nb) { line = "backboardd %CPU samples:"; s = 0; for (i = 1; i <= nb; i++) { line = line " " b[i]; s += b[i] }
                print line; printf "backboardd mean: %.1f%% over %d samples\n", s / nb, nb }
            }'
    fi
  } | tee "$OUTDIR/$SCENARIO-cpu.txt"
fi

wait_for "$STATE/done" 120
kill -INT "$rec_pid"
wait "$rec_pid" || true
rec_pid=""

# Let the test finish (it terminates the app and turns the phone back upright).
wait "$xcb_pid" || echo "record: xcodebuild exited non-zero; see $XCB_LOG" >&2
xcb_pid=""
grep -E "Test Case .*(passed|failed|skipped)|TEST (SUCCEEDED|FAILED)|error: " "$XCB_LOG" | tail -5 || true

# The app's own log lines (the `shout` category, and `perf` when the scenario turns it on)
# from the start of the recording.
log_start=$(perl -e 'my @t = localtime(int($ARGV[0]) - 30); printf "%04d-%02d-%02d %02d:%02d:%02d", $t[5] + 1900, $t[4] + 1, @t[3, 2, 1, 0]' "$rec_start")
xcrun simctl spawn "$SIM_UDID" log show --start "$log_start" --style compact \
  --predicate 'subsystem == "com.corduroying.silentshout"' > "$OUTDIR/$SCENARIO-log.txt" 2>&1 || true
echo "record: $(grep -c . "$OUTDIR/$SCENARIO-log.txt") log lines in $SCENARIO-log.txt"

"$TOOL" transcode "$RAW" "$OUT"
"$TOOL" info "$OUT"

# Each step's time in the recording, then frames around it.
if [ -f "$STATE/marks.txt" ]; then
  awk -v start="$rec_start" '{ printf "%s %.3f\n", $1, $2 - start }' "$STATE/marks.txt" > "$OUTDIR/marks.txt"
  cat "$OUTDIR/marks.txt"
  while read -r step at; do
    # Where the picture starts to change in the 3 s after the step (a tap or a turn takes a
    # moment to arrive): the first frame differing from the one before by more than 0.09 (still frames differ by up to about 0.08).
    moved=$("$TOOL" diffs "$RAW" "$at" "$(perl -e "printf '%.3f', $at + 3")" 0.0333 | awk '$2 > 0.09 { print $1; exit }')
    [ -z "$moved" ] && moved=$at
    from=$(perl -e "printf '%.3f', $moved - 0.1")
    to=$(perl -e "printf '%.3f', $moved + 1.2")
    "$TOOL" sheet "$RAW" "$OUTDIR/$SCENARIO-$step-sheet.png" "$from" "$to" 0.0333 8 150
    "$TOOL" diffs "$RAW" "$from" "$to" 0.0333 > "$OUTDIR/$SCENARIO-$step-diffs.txt"
    "$TOOL" frames "$RAW" "$OUTDIR/$SCENARIO-$step" "$from" "$to" > /dev/null
    mv "$OUTDIR/$SCENARIO-$step-1.png" "$OUTDIR/$SCENARIO-$step-before.png"
    mv "$OUTDIR/$SCENARIO-$step-2.png" "$OUTDIR/$SCENARIO-$step-after.png"
  done < "$OUTDIR/marks.txt"
fi
ls -l "$OUTDIR"
