#!/system/bin/sh
# TiFFany 耗电记录：每 POWERLOG_INTERVAL 秒记录电量/电流/温度/屏幕/冻结数/zram
MODDIR=${MODDIR:-$(cd "$(dirname "$0")" && pwd)}
[ -f "$MODDIR/config.conf" ] && . "$MODDIR/config.conf"
LOG=/data/local/tmp/tiffany-power.log
FROZEN=/data/local/tmp/tiffany-tombstone.frozen
touch "$LOG" 2>/dev/null

screen_state(){
	local out
	out=$(timeout 8 dumpsys power 2>/dev/null)
	case "$out" in
		*'mWakefulness=Awake'*|*'Display Power: state=ON'*) echo 1 ;;
		'') echo 1 ;;
		*) echo 0 ;;
	esac
}

zram_used_mb(){
	local b
	b=$(awk '{print $1}' /sys/block/zram0/mm_stat 2>/dev/null)
	[ -n "$b" ] || return 0
	echo $((b / 1048576))
}

while true; do
	lvl=$(cat /sys/class/power_supply/battery/capacity 2>/dev/null)
	cur=$(cat /sys/class/power_supply/battery/current_now 2>/dev/null)
	tmp=$(cat /sys/class/power_supply/battery/temp 2>/dev/null)
	scr=$(screen_state)
	fz=$(wc -l < "$FROZEN" 2>/dev/null)
	zu=$(zram_used_mb)
	echo "$(date +%s)|$(date +%H:%M)|${lvl:-?}|${cur:-0}|${tmp:-0}|${scr:-?}|${fz:-0}|${zu:-0}" >> "$LOG"
	# 保留最近 2000 行
	tail -n 2000 "$LOG" > "$LOG.tmp" 2>/dev/null && mv "$LOG.tmp" "$LOG"
	sleep "${POWERLOG_INTERVAL:-300}"
done
