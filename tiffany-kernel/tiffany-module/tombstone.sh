#!/system/bin/sh
# TiFFany 自研墓碑：熄屏后冻结缓存进程(SIGSTOP)，亮屏解冻；并按时进入 doze
MODDIR=${MODDIR:-$(cd "$(dirname "$0")" && pwd)}
[ -f "$MODDIR/config.conf" ] && . "$MODDIR/config.conf"
LOG=/data/local/tmp/tiffany-tombstone.log
FROZEN=/data/local/tmp/tiffany-tombstone.frozen
UIDMAP=/data/local/tmp/tiffany-uidmap
DOZEFLAG=/data/local/tmp/tiffany-doze.forced
touch "$LOG" "$FROZEN" 2>/dev/null
log(){ echo "[$(date +%H:%M:%S)] $*" >>"$LOG" 2>/dev/null; }

screen_on(){
	local out
	out=$(timeout 10 dumpsys power 2>/dev/null)
	[ -z "$out" ] && return 0            # 读不到就当亮屏，避免误冻
	case "$out" in
		*'mWakefulness=Awake'*) return 0 ;;
		*'Display Power: state=ON'*) return 0 ;;
	esac
	return 1
}

build_uidmap(){
	pm list packages -U 2>/dev/null | sed -n 's/^package:\([^ ]*\)[[:space:]]*uid:\([0-9]*\).*/\2 \1/p' > "$UIDMAP"
	[ -s "$UIDMAP" ] || log "uidmap build empty"
}

pkg_of_uid(){
	awk -v u="$1" '$1==u{print $2; exit}' "$UIDMAP" 2>/dev/null
}

is_skip(){
	local pkg=$1 p
	for p in ${TOMBSTONE_WHITELIST:-}; do [ "$pkg" = "$p" ] && return 0; done
	for p in ${TOMBSTONE_SKIP_PREFIX:-}; do case "$pkg" in "$p"*) return 0 ;; esac; done
	return 1
}

freeze_all(){
	local adjmin=${TOMBSTONE_ADJ:-800}
	local d pid adj uid pkg st n=0
	for d in /proc/[0-9]*; do
		pid=${d#/proc/}
		[ "$pid" = "$$" ] && continue
		[ -r "$d/oom_score_adj" ] || continue
		adj=$(cat "$d/oom_score_adj" 2>/dev/null)
		case "$adj" in ''|*[!0-9-]*) continue ;; esac
		[ "$adj" -ge "$adjmin" ] 2>/dev/null || continue
		uid=$(stat -c %u "$d" 2>/dev/null)
		[ -n "$uid" ] && [ "$uid" -ge 10000 ] 2>/dev/null || continue
		pkg=$(pkg_of_uid "$uid")
		[ -n "$pkg" ] || continue
		is_skip "$pkg" && continue
		st=$(sed -n 's/^[0-9]* (.*) \([A-Za-z]\).*/\1/p' "$d/stat" 2>/dev/null)
		[ "$st" = "T" ] && continue
		if kill -STOP "$pid" 2>/dev/null; then
			echo "$pid $pkg" >> "$FROZEN"
			n=$((n + 1))
		fi
	done
	[ "$n" -gt 0 ] && log "froze $n procs (adj>=$adjmin)"
}

thaw_all(){
	local pid pkg n=0
	[ -s "$FROZEN" ] || return 0
	while read -r pid pkg; do
		[ -n "$pid" ] || continue
		kill -CONT "$pid" 2>/dev/null && n=$((n + 1))
	done < "$FROZEN"
	: > "$FROZEN"
	[ "$n" -gt 0 ] && log "thawed $n procs"
}

doze_on(){
	dumpsys deviceidle force-idle >/dev/null 2>&1 && { echo 1 > "$DOZEFLAG"; log "doze force-idle"; }
}
doze_off(){
	[ -f "$DOZEFLAG" ] || return 0
	dumpsys deviceidle unforce >/dev/null 2>&1
	rm -f "$DOZEFLAG"
	log "doze unforce"
}

# 命令行：freeze 立即冻结一次 / thaw 立即解冻 / check
case "$1" in
freeze) build_uidmap; freeze_all; exit 0 ;;
thaw) thaw_all; exit 0 ;;
esac

[ "${ENABLE_TOMBSTONE:-1}" = "1" ] || { log "tombstone disabled"; exit 0; }

trap 'thaw_all; doze_off' EXIT INT TERM
log "tombstone start delay=${TOMBSTONE_DELAY:-60}s adj=${TOMBSTONE_ADJ:-800} doze=${DOZE_DELAY:-300}s"

off_since=0
while true; do
	if screen_on; then
		thaw_all
		doze_off
		off_since=0
	else
		now=$(date +%s)
		[ "$off_since" = "0" ] && off_since=$now
		elapsed=$((now - off_since))
		if [ "$elapsed" -ge "${TOMBSTONE_DELAY:-60}" ]; then
			[ -s "$UIDMAP" ] || build_uidmap
			freeze_all
		fi
		[ "$elapsed" -ge "${DOZE_DELAY:-300}" ] && [ ! -f "$DOZEFLAG" ] && doze_on
	fi
	sleep "${TOMBSTONE_INTERVAL:-30}"
done
