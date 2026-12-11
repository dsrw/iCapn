#!/bin/sh
cd "$(dirname "$0")"
for t in llama-gemma-e4b llama-qwen4b mac llama-gemma-e2b llama-qwen2b; do
  ./py fm_v4.py --target $t --cases E10 --seeds 1,2,3 --passes split,facts,choose --tag menu4-e10groups
done
pkill -f 'llama-server.*--port 8089'
echo "e10 done at $(date)"
