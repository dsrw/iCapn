#!/bin/sh
# Training-data generation: DeepSeek Flash (thinking off, plan mode with corrections) over one
# case file, two independent seeds per request, 3 runner shards. Network outages are waited out
# and lost cases re-run. Usage: ./run_gen.sh cases/train-b1-loop.jsonl gen-b1-loop
cd "$(dirname "$0")"
export DEEPSEEK_CAP_USD=12
f=$1; tag=$2
./py cases.py "$f" > "runs/$tag-check.log" 2>&1 || { echo "case file failed validation"; cat "runs/$tag-check.log"; exit 1; }
for i in 1 2 3; do
  ./py fm_v4.py --case-file "$f" --cases all --target deepseek-flash-nothink --passes plan --seeds 1,2 \
    --tag "$tag" --shard $i/3 > "runs/$tag-$i.log" 2>&1 &
done
wait
./py bake_summary.py "$tag"
./py deepseek.py
echo "gen done: $tag at $(date)"
