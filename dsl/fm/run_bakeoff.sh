#!/bin/sh
# Teacher bake-off: DeepSeek Flash (thinking on/off) and V4 Pro over the original six evals
# (3 seeds) and the 40-case training pilot. Never the held-out set.
cd "$(dirname "$0")"
for t in deepseek-flash deepseek-flash-nothink deepseek-pro; do
  ( ./py fm_v4.py --case-file cases/reference.jsonl --cases all --target $t --seeds 1,2,3 --tag bake-ref
    ./py fm_v4.py --case-file cases/train-pilot.jsonl --cases all --target $t --seeds 1 --tag bake-pilot ) > runs/bake-$t.log 2>&1 &
done
wait
./py deepseek.py
echo "bakeoff done at $(date)"
