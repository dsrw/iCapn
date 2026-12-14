#!/bin/sh
# On the Mac mini (~/icapn-train/repo/dsl/fm): score saved LoRA checkpoints on held-out set 2 once
# training has finished. One greedy answer per request with self-check re-sampling, so each run
# records the plain first answer and the checked one. Usage: ./eval_mini.sh b2 6000 3000 4500
cd "$(dirname "$0")"
run=$1; shift
while pgrep -f lora_capped > /dev/null; do sleep 120; done   # never share the GPU with training
for s in "$@"; do
  d=train/adapters/e2b-$run-$s
  mkdir -p "$d"
  cp ~/icapn-train/train/adapters/e2b-$run/$(printf '%07d' "$s")_adapters.safetensors "$d/adapters.safetensors" &&
  cp ~/icapn-train/train/adapters/e2b-$run/adapter_config.json "$d/" || { echo "no checkpoint $s"; continue; }
  for f in a b; do
    ./py fm_v4.py --case-file cases/heldout2-$f.jsonl --cases all --target llama-student-e2b-$run-$s --passes plan \
      --seeds 0 --self-check 4 --tag eval-heldout2-$run-$s
  done
  ./py bake_summary.py eval-heldout2-$run-$s
  pkill -f "mlx_student_server.py"
  echo "eval done: $run $s at $(date)"
done
echo "all evals done at $(date)"
