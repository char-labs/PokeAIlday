#!/bin/sh
# Samples CPU and memory of a running PokeAIlday process every 10 seconds.
# usage: scripts/measure-macos-idle.sh <minutes> <out.csv> [process-name | pid]
# Writes CSV rows (unix time, cpu %, rss KB, footprint KB) and prints the average and maximum.
set -eu

minutes=${1:-}
out=${2:-}
name=${3:-PokeAIlday}
interval=10

case "$minutes" in
    '' | *[!0-9]* | 0) echo "minutes must be a positive integer" >&2; exit 2 ;;
esac
[ -n "$out" ] || { echo "usage: $0 <minutes> <out.csv> [process-name | pid]" >&2; exit 2; }

case "$name" in
    *[!0-9]*) pid=$(pgrep -x "$name" | head -1 || true) ;;
    *) pid=$name ;;
esac
[ -n "$pid" ] && kill -0 "$pid" 2>/dev/null || { echo "no running process $name" >&2; exit 1; }

echo "time,cpu_percent,rss_kb,footprint_kb" > "$out"
samples=$((minutes * 60 / interval))
i=0
while [ "$i" -lt "$samples" ]; do
    kill -0 "$pid" 2>/dev/null || { echo "process $pid exited" >&2; exit 1; }
    set -- $(ps -o %cpu=,rss= -p "$pid")
    footprint_kb=$(footprint -p "$pid" 2>/dev/null | awk '/phys_footprint:/ { v=$2; u=$3; if (u ~ /^G/) v*=1048576; else if (u ~ /^M/) v*=1024; printf "%d", v; exit }')
    echo "$(date +%s),$1,$2,${footprint_kb:-0}" >> "$out"
    i=$((i + 1))
    [ "$i" -lt "$samples" ] && sleep "$interval"
done

awk -F, 'NR > 1 { n++; c += $2; r += $3; f += $4; if ($2 > mc) mc = $2; if ($4 > mf) mf = $4 }
    END { printf "samples=%d cpu_avg=%.2f cpu_max=%.2f rss_avg_mb=%.1f footprint_avg_mb=%.1f footprint_max_mb=%.1f\n", n, c/n, mc, r/n/1024, f/n/1024, mf/1024 }' "$out"
