#!/bin/sh
# Pull a LoRA checkpoint from the Mac mini and score it on held-out set 2 (one answer each, greedy;
# self-check re-sampling on, so the run records both the plain first answer and the checked one).
# Usage: ./eval_ckpt.sh b2 1500   (run name, step)
cd "$(dirname "$0")"
run=$1; step=$(printf '%07d' "$2"); d=train/adapters/e2b-$run-$2
mkdir -p "$d"
rsync -a "scott@192.168.2.98:icapn-train/train/adapters/e2b-$run/${step}_adapters.safetensors" "$d/adapters.safetensors" &&
rsync -a "scott@192.168.2.98:icapn-train/train/adapters/e2b-$run/adapter_config.json" "$d/" || { echo "no checkpoint"; exit 1; }
for f in a b; do
  ./py fm_v4.py --case-file cases/heldout2-$f.jsonl --cases all --target llama-student-e2b-$run-$2 --passes plan \
    --seeds 0 --self-check 4 --tag eval-heldout2-$run-$2
done
./py bake_summary.py eval-heldout2-$run-$2
pkill -f "mlx_student_server.py"
echo "eval done: $run $2 at $(date)"
