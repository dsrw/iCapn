#!/bin/sh
# v4 (all passes) on one device: the 6 scored evals x 3 seeds.
cd "$(dirname "$0")"
./py fm_v4.py --target "$1" --cases E1,E2,E3,E4,E10,E0 --seeds 1,2,3 --passes split,facts,choose --tag main
