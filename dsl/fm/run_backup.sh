#!/bin/sh
# Pro on the pilot cases Flash (no thinking) failed; then retry Flash's crashed T0004 with the fixed bridge.
cd "$(dirname "$0")"
./py fm_v4.py --case-file cases/train-pilot.jsonl --cases "$(cat runs/nothink-failed.txt)" --target deepseek-pro-nothink --seeds 1 --tag bake-pilot-pro-backup
./py fm_v4.py --case-file cases/train-pilot.jsonl --cases T0004 --target deepseek-flash-nothink --seeds 1 --tag bake-pilot-retry
echo "backup done"
