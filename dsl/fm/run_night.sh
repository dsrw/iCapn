#!/bin/sh
# main measurement: staged x 3 seeds, oneshot baseline x 1 seed, on one target
cd "$(dirname "$0")"
T=$1; TAG=$2
./py fm_harness.py --target $T --mode staged --cases E1,E2,E3,E4,E10,E0 --seeds 1,2,3 --tag $TAG
./py fm_harness.py --target $T --mode oneshot --cases E1,E2,E3,E4,E10,E0 --seeds 1 --tag $TAG
