#!/bin/sh
# Menu revision 4, all passes, the 6 scored evals x 3 seeds; one model at a time (thermals).
cd "$(dirname "$0")"
for t in llama-gemma-e4b llama-qwen4b mac llama-gemma-e2b llama-qwen2b; do
  ./py fm_v4.py --target $t --cases E1,E2,E3,E4,E10,E0 --seeds 1,2,3 --passes split,facts,choose --tag menu4
done
pkill -f 'llama-server.*--port 8089'
./py summarize.py menu4 > runs/summary-menu4.md
echo "menu4 done at $(date)"
