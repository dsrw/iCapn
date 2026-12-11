#!/bin/sh
# Wait (up to 10 h) until a test job really runs on the iPhone (connected AND
# unlocked), then run the phone measurements. Started by the overnight agent.
cd "$(dirname "$0")"
for i in $(seq 1 600); do
  if ./py -c "import fm_device,sys; r=fm_device.run_phone([{'id':'ping','prompt':'hi'}],retries=0); sys.exit(0 if r[0].get('ok') else 1)" 2>/dev/null; then
    echo "phone usable at $(date)"
    ./py fm_patterns.py --target phone --cases E1,E2,E3,E4,E10,E0 --seeds 1,2,3 --tag main
    ./py fm_harness.py --target phone --mode staged --cases E1,E2,E3,E4,E10 --seeds 1,2,3 --tag main
    ./py fm_harness.py --target phone --mode staged --cases E0 --seeds 3 --tag main
    ./py fm_harness.py --target phone --mode oneshot --cases E1,E2,E3,E4,E10 --seeds 1 --tag main
    ./py summarize.py main > runs/summary-main.md
    echo "phone done at $(date)"
    exit 0
  fi
  sleep 60
done
echo "phone never became usable"
