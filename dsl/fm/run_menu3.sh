#!/bin/sh
# Menu revision 3, all passes, the 6 scored evals x 3 seeds; one model at a time (thermals).
cd "$(dirname "$0")"
for t in llama-qwen4b llama-gemma-e2b llama-gemma-e4b llama-qwen2b mac; do
  ./py fm_v4.py --target $t --cases E1,E2,E3,E4,E10,E0 --seeds 1,2,3 --passes split,facts,choose --tag menu3
done
pkill -f 'llama-server.*--port 8089'
./py summarize.py menu3 > runs/summary-menu3.md
echo "menu3 done at $(date)"
