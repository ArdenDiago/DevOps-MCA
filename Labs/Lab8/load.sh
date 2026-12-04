#!/bin/bash
# Generate traffic against the demo app.
# Usage: ./load.sh [normal|error|slow] [seconds]
MODE=${1:-normal}
SECS=${2:-120}
case $MODE in
  normal) PATHS=("/") ;;
  error)  PATHS=("/" "/error" "/error") ;;   # ~2/3 errors -> HighErrorRate
  slow)   PATHS=("/slow") ;;                  # 1-2s each   -> HighLatency
  *) echo "Usage: $0 [normal|error|slow] [seconds]"; exit 1 ;;
esac

END=$((SECONDS + SECS))
echo "Sending '$MODE' traffic for ${SECS}s..."
while [ $SECONDS -lt $END ]; do
  curl -s -o /dev/null "http://localhost:8000${PATHS[RANDOM % ${#PATHS[@]}]}" &
  sleep 0.1
done
wait
echo "Done."
