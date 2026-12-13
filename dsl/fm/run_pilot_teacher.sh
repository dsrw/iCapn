#!/bin/sh
# After the held-out Gemma check finishes: Inkling (teacher) over the 40-case training pilot.
cd "$(dirname "$0")"
until grep -q '^done' runs/heldout-check.log 2>/dev/null; do sleep 20; done
pgrep -f mem_watchdog.sh >/dev/null || (LIMIT_MB=10240 MIN_FREE=5 ./mem_watchdog.sh >> runs/mem-watchdog.log 2>&1 &)
./py fm_v4.py --case-file cases/train-pilot.jsonl --cases all --target llama-inkling54 --seeds 1 --tag pilot-inkling
pkill -f 'lamq_server.py.*--port 8090'
pkill -f mem_watchdog.sh
echo "pilot done at $(date)"
