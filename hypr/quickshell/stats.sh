#!/bin/sh
# prints: cpu% ram% temp(C) disk%   (cpu is measured over one second)
cpu() { awk '/^cpu /{print $2+$3+$4+$5+$6+$7+$8, $5}' /proc/stat; }
a=$(cpu); sleep 1; b=$(cpu)
c=$(echo "$a $b" | awk '{dt=$3-$1; di=$4-$2; printf "%d", (dt > 0 ? 100*(dt-di)/dt : 0)}')
r=$(awk '/MemTotal/{t=$2} /MemAvailable/{a=$2} END{printf "%d", 100*(t-a)/t}' /proc/meminfo)
t=$(cat /sys/class/thermal/thermal_zone*/temp 2>/dev/null | sort -n | tail -1 | awk '{printf "%d", $1/1000}')
d=$(df --output=pcent / | tail -1 | tr -dc 0-9)
echo "$c $r ${t:-0} $d"
