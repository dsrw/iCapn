#!/bin/sh
# Wait (up to 6 h) for the iPhone to reappear, then run the phone measurements.
cd "$(dirname "$0")"
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
for i in $(seq 1 360); do
  if xcrun devicectl list devices 2>/dev/null | grep 00008140-000205101ABB001C | grep -q 'available (paired)'; then
    echo "phone back at $(date)"
    ./py fm_patterns.py --target phone --cases E1,E2,E3,E4,E10,E0 --seeds 1,2,3 --tag main
    ./py fm_harness.py --target phone --mode staged --cases E1,E2,E3,E4,E10,E0 --seeds 1,2,3 --tag main
    ./py fm_harness.py --target phone --mode oneshot --cases E1,E2,E3,E4,E10 --seeds 1 --tag main
    echo "phone done at $(date)"
    exit 0
  fi
  sleep 60
done
echo "phone never came back"
