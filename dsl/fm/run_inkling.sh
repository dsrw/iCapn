#!/bin/sh
# Inkling 2 Mini (LookAtMyQuant 5.4 GB) on the menu-4 suite, comparable with the RESULTS.md table:
# E1-E4 and the demo under tag menu4; E10 (with the amp-group device fact) under menu4-e10groups.
cd "$(dirname "$0")"
./py fm_v4.py --target llama-inkling54 --cases E4,E1,E2,E3,E0 --seeds 1,2,3 --passes split,facts,choose --tag menu4
./py fm_v4.py --target llama-inkling54 --cases E10 --seeds 1,2,3 --passes split,facts,choose --tag menu4-e10groups
pkill -f 'lamq_server.py.*--port 8090'
./py summarize.py menu4 > runs/summary-menu4.md
echo "inkling done at $(date)"
