#!/bin/sh
# Overnight: LoRA-train Gemma 4 E2B (4-bit, MLX) on train/data-b1, then score it on the held-out
# set the way a real request runs (one answer, greedy, no corrections), next to the untuned base.
cd "$(dirname "$0")"
D=train/data-b1
A=train/adapters/e2b-b1
.venv-mlx/bin/python -I train/lora_capped.py --mem-gb 9 --model mlx-community/gemma-4-e2b-it-4bit --train --data $D \
  --iters 800 --batch-size 1 --mask-prompt --grad-checkpoint --max-seq-length 3072 --num-layers 16 \
  --learning-rate 1e-4 --steps-per-report 50 --steps-per-eval 200 --val-batches 25 --save-every 200 \
  --adapter-path $A || { echo "training failed"; exit 1; }
echo "training done at $(date)"
for t in llama-student-e2b llama-base-e2b; do
  ./py fm_v4.py --case-file cases/heldout.jsonl --cases all --target $t --passes plan --no-corrections \
    --seeds 0 --tag eval-heldout-b1
done
./py bake_summary.py eval-heldout-b1
pkill -f "mlx_student_server.py"
echo "all done at $(date)"
