#!/bin/sh
# Score e2b-b2 checkpoints on held-out 2 as the mini saves them.
cd "$(dirname "$0")/.."
for s in 1500 3000 4500 6000; do
  f=$(printf '%07d' $s)_adapters.safetensors
  until ssh -o BatchMode=yes -o ConnectTimeout=10 scott@192.168.2.98 "test -f icapn-train/train/adapters/e2b-b2/$f" 2>/dev/null; do sleep 300; done
  sleep 30
  ./eval_ckpt.sh b2 $s
done
echo "watch-b2 finished at $(date)"
