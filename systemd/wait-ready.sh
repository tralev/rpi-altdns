#!/bin/sh
# wait-ready.sh <container> [seconds]
# Waits until the container is running, and healthy if it has a healthcheck.
# Exit 0 = ready; 1 = it stopped, or was not ready in time (default 1200 s).
c=$1
limit=${2:-1200}
end=$(( $(date +%s) + limit ))
while [ "$(date +%s)" -lt "$end" ]; do
  s=$(docker inspect -f '{{.State.Status}} {{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' "$c" 2>/dev/null)
  case "$s" in
    "running none"|"running healthy") exit 0 ;;
    exited*|dead*|"") echo "$c: $s" >&2; exit 1 ;;
  esac
  sleep 2
done
echo "$c: not ready after ${limit}s ($s)" >&2
exit 1
