#!/bin/sh
# Teacher bake-off, whole-plan mode with corrections (menu rev 6): Flash and Pro, thinking off,
# over the six original evals (3 seeds) and the 40-case training pilot. Never the held-out set.
# Cases lost to the network are re-run (fm_v4 --net-reruns); outages are waited out (deepseek.py).
cd "$(dirname "$0")"
export DEEPSEEK_CAP_USD=6
run() {  # target shards
  t=$1; n=$2; i=1
  while [ $i -le $n ]; do
    ( ./py fm_v4.py --case-file cases/reference.jsonl --cases all --target $t --passes plan --seeds 1,2,3 --tag plan3-ref --shard $i/$n
      ./py fm_v4.py --case-file cases/train-pilot.jsonl --cases all --target $t --passes plan --seeds 1 --tag plan3-pilot --shard $i/$n
    ) > runs/plan3-$t-$i.log 2>&1 &
    i=$((i + 1))
  done
}
run deepseek-flash-nothink 2
run deepseek-pro-nothink 3
wait
./py deepseek.py
echo "plan bakeoff done at $(date)"
