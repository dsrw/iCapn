#!/bin/sh
# Kill the lamq server if memory runs away: its footprint (top's MEM, includes GPU buffers) over
# LIMIT_MB, or macOS's system-wide free memory under MIN_FREE percent. (Swap growth alone is not a
# signal: a 7-8 GB model on a 16 GB Mac pages idle apps out, harmlessly.)
LIMIT_MB=${LIMIT_MB:-9216}; MIN_FREE=${MIN_FREE:-12}
while :; do
  pid=$(pgrep -f 'lamq_server.py' | head -1)
  if [ -n "$pid" ]; then
    mb=$(top -l 1 -pid "$pid" -stats mem | tail -1 | awk '/G/ {sub(/G.*/,""); print int($1*1024); next} /M/ {sub(/M.*/,""); print int($1); next} {print 0}')
    free=$(memory_pressure | sed -nE 's/.*free percentage: ([0-9]+)%.*/\1/p')
    if [ "$mb" -gt "$LIMIT_MB" ] || [ "${free:-100}" -lt "$MIN_FREE" ]; then
      echo "$(date +%T) KILL lamq_server pid=$pid mem=${mb}MB free=${free}%"
      kill -9 "$pid"
    fi
  fi
  sleep 2
done
