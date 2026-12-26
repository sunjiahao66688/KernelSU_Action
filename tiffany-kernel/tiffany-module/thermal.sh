#!/system/bin/sh
# TiFFany 自控温控守护：按 CPU 温度动态限频（该移植ROM无温控，这里补上）
MODDIR=${MODDIR:-$(cd "$(dirname "$0")" && pwd)}
[ -f "$MODDIR/config.conf" ] && . "$MODDIR/config.conf"
LOG=/data/local/tmp/tiffany-thermal.log
touch "$LOG" 2>/dev/null
log(){ echo "[$(date +%H:%M:%S)] $*" >>"$LOG" 2>/dev/null; }

[ "${ENABLE_THERMAL:-1}" = "1" ] || { log "thermal disabled"; exit 0; }

ZONES=""
for z in /sys/class/thermal/thermal_zone*; do
	t=$(cat "$z/type" 2>/dev/null)
	case "$t" in *cpu*|apc*) ZONES="$ZONES $z/temp" ;; esac
done
log "zones:$ZONES"
IDLE=${CPU_MAX_FREQ:-1804800}
T1=${THERMAL_T1:-70000}; T2=${THERMAL_T2:-76000}; T3=${THERMAL_T3:-82000}
log "start idle=$IDLE T1=$T1 T2=$T2 T3=$T3"

while true; do
	m=0
	for f in $ZONES; do
		v=$(cat "$f" 2>/dev/null)
		case "$v" in ''|*[!0-9]*) continue ;; esac
		[ "$v" -gt "$m" ] && m=$v
	done
	if [ "$m" -ge "$T3" ]; then lim=652800
	elif [ "$m" -ge "$T2" ]; then lim=1036800
	elif [ "$m" -ge "$T1" ]; then lim=1401600
	else lim=$IDLE; fi
	for c in /sys/devices/system/cpu/cpu[0-7]/cpufreq/scaling_max_freq; do
		[ -w "$c" ] && echo "$lim" >"$c" 2>/dev/null
	done
	log "max=${m} lim=${lim}"
	sleep 15
done
