#!/system/bin/sh
# TiFFany tune.sh —— early(post-fs-data 早期) / late(service 开机后)
MODDIR=${MODDIR:-$(cd "$(dirname "$0")" && pwd)}
[ -f "$MODDIR/config.conf" ] && . "$MODDIR/config.conf"
LOG=/data/local/tmp/tiffany-tune.log
mkdir -p /data/adb 2>/dev/null
touch "$LOG" 2>/dev/null
log(){ echo "[$(date +%H:%M:%S)] $*" >>"$LOG" 2>/dev/null; }

is_miui(){
	[ -n "$(getprop ro.miui.ui.version.name 2>/dev/null)" ] && return 0
	[ -n "$(getprop ro.miui.internal.version 2>/dev/null)" ] && return 0
	return 1
}

apply_zram(){
	local dev=/dev/block/zram0
	[ -e "$dev" ] || { log "no zram device"; return; }
	local bytes=$(( ${ZRAM_SIZE_MB:-1800} * 1024 * 1024 ))
	bytes=$(( bytes / 4096 * 4096 ))
	local cur; cur=$(cat /sys/block/zram0/disksize 2>/dev/null)
	[ "$cur" = "$bytes" ] && { log "zram already ${ZRAM_SIZE_MB}MB"; return; }
	log "zram resize: $cur -> $bytes"
	swapoff "$dev" 2>/dev/null
	echo 1 > /sys/block/zram0/reset 2>/dev/null
	echo lz4 > /sys/block/zram0/comp_algorithm 2>/dev/null
	if echo "$bytes" > /sys/block/zram0/disksize 2>/dev/null; then
		mkswap "$dev" >>"$LOG" 2>&1
		swapon "$dev" >>"$LOG" 2>&1
		log "zram ok: $(cat /sys/block/zram0/disksize 2>/dev/null)"
	else
		log "zram disksize write failed"
	fi
}

apply_vm(){
	local kv
	for kv in vm.swappiness=100 vm.vfs_cache_pressure=150 vm.dirty_background_ratio=10 vm.dirty_ratio=20 vm.min_free_kbytes=32768; do
		sysctl -w "$kv" >>"$LOG" 2>&1
	done
	log "vm tuned"
}

apply_io(){
	local q
	for q in /sys/block/mmcblk*/queue/scheduler; do
		[ -f "$q" ] || continue
		if grep -q noop "$q" 2>/dev/null; then echo noop >"$q" 2>/dev/null
		elif grep -q deadline "$q" 2>/dev/null; then echo deadline >"$q" 2>/dev/null; fi
	done
	local r
	for r in /sys/block/mmcblk*/queue/read_ahead_kb; do [ -w "$r" ] && echo 512 >"$r" 2>/dev/null; done
	log "io tuned"
}

apply_cpu(){
	local f=${CPU_MAX_FREQ:-1804800} c
	for c in /sys/devices/system/cpu/cpu[0-7]/cpufreq/scaling_max_freq; do
		[ -w "$c" ] && echo "$f" >"$c" 2>/dev/null
	done
	log "cpu max -> $(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_max_freq 2>/dev/null)"
}

apply_debloat(){
	is_miui || { log "not MIUI, skip debloat"; return; }
	local base="
com.xiaomi.simactivate.service
com.xiaomi.finddevice
com.miui.cloudservice
com.miui.cloudbackup
com.xiaomi.micloud.sdk
com.miui.mishare.connectivity
com.xiaomi.mi_connect_service
com.xiaomi.mirror
com.miui.translationservice
com.miui.translation.kingsoft
com.miui.translation.xmcloud
com.miui.carlink
com.miui.vsimcore
com.miui.backup
com.miui.personalassistant
com.miui.yellowpage
com.miui.msa.global
com.miui.systemAdSolution
com.miui.analytics
com.xiaomi.mipicks
com.miui.mipicks
com.miui.bugreport
com.miui.hybrid
com.miui.hybrid.accessory
"
	local aggr="
com.xiaomi.xmsf
com.miui.aod
com.xiaomi.metoknlp
com.miui.daemon
com.miui.videoplayer
com.miui.audiomonitor
com.miui.wmsvc
com.xiaomi.touchservice
com.miui.freeform
"
	local list="$base"
	[ "${DEBLOAT_LEVEL:-normal}" = "aggressive" ] && list="$base $aggr"
	local installed p
	installed=$(pm list packages 2>/dev/null | sed 's/^package://')
	: > /data/adb/tiffany-tune-disabled.txt
	for p in $list; do
		[ -n "$p" ] || continue
		echo "$installed" | grep -qx "$p" || continue
		if pm disable-user --user 0 "$p" >>"$LOG" 2>&1; then
			echo "$p" >> /data/adb/tiffany-tune-disabled.txt
			log "disabled $p"
		fi
	done
}

apply_anim(){
	local s=${ANIM_SCALE:-0.5}
	settings put global window_animation_scale "$s" 2>/dev/null
	settings put global transition_animation_scale "$s" 2>/dev/null
	settings put global animator_duration_scale "$s" 2>/dev/null
	log "anim scale=$s"
}

apply_powersave(){
	settings put global adaptive_battery_management_enabled 1 2>/dev/null
	settings put global app_standby_enabled 1 2>/dev/null
	if [ "${FORCE_LOW_POWER:-0}" = "1" ]; then
		settings put global low_power 1 2>/dev/null
		log "low_power forced on"
	fi
	log "powersave flags set"
}

apply_charge(){
	local lim=${CHARGE_LIMIT_UA:-1500000}
	[ "$lim" = "0" ] && { log "charge limit skipped"; return; }
	local n
	for n in \
		/sys/class/power_supply/battery/constant_charge_current_max \
		/sys/class/power_supply/battery/constant_charge_current \
		/sys/class/power_supply/battery/fast_charge_current \
		/sys/class/power_supply/battery/input_current_max \
		/sys/class/power_supply/main/constant_charge_current_max \
		/sys/class/power_supply/usb/current_max \
		/sys/class/power_supply/usb/input_current_max \
		/sys/class/power_supply/pc_port/current_max \
		/sys/class/power_supply/ac/current_max ; do
		[ -w "$n" ] || continue
		echo "$lim" >"$n" 2>/dev/null && log "charge_limit $n=$lim"
	done
	# 小米部分机型需要同时关掉“快充上限自增”
	[ -w /sys/class/power_supply/battery/charge_control_limit ] && \
		echo 0 > /sys/class/power_supply/battery/charge_control_limit 2>/dev/null
}

# ---- Freezeit / Thanox 墓碑检测 ----
detect_freezer(){
	pm list packages 2>/dev/null | grep -Eq 'package:(com\.freezeit|com\.yzy\.freezeit|io\.github\.tornaco\.thanox)'
}

# ---- App 后台压制：appops + standby bucket ----
apply_app_restrict(){
	[ "${APP_RESTRICT:-1}" = "1" ] || { log "app restrict disabled"; return; }
	local tier=${RESTRICT_TIER:-normal} p i is_im has_freezer=0
	local installed; installed=$(pm list packages 2>/dev/null | sed 's/^package://')
	[ "${FREEZE_COMPAT:-1}" = "1" ] && detect_freezer && has_freezer=1
	local rec=/data/adb/tiffany-tune-restricted.txt
	: > "$rec"
	log "app restrict: tier=$tier freezer=$has_freezer"
	for p in ${APP_RESTRICT_LIST:-}; do
		[ -n "$p" ] || continue
		echo "$installed" | grep -qx "$p" || { log "skip(未安装) $p"; continue; }
		is_im=0
		for i in ${APP_IM_LIST:-}; do [ "$i" = "$p" ] && is_im=1; done
		# 有墓碑 + IM：交给 Freezeit 冻结，不抢它的控制
		if [ "$is_im" = "1" ] && [ "$has_freezer" = "1" ]; then
			log "skip(墓碑接管) $p"; continue
		fi
		if [ "$is_im" = "1" ] && [ "$tier" != "aggressive" ]; then
			# IM 保留推送：只降待机桶到 rare，不动唤醒/前台服务
			am set-standby-bucket "$p" rare >>"$LOG" 2>&1
			appops set "$p" RUN_ANY_IN_BACKGROUND allow >>"$LOG" 2>&1
			log "rare(保留推送) $p"
		else
			# 非 IM 或 aggressive：关自启/关联唤醒，从源头少起子进程
			appops set "$p" BOOT_COMPLETED ignore >>"$LOG" 2>&1
			appops set "$p" START_FOREGROUND ignore >>"$LOG" 2>&1
			appops set "$p" WAKE_LOCK ignore >>"$LOG" 2>&1
			appops set "$p" RUN_IN_BACKGROUND ignore >>"$LOG" 2>&1
			am set-standby-bucket "$p" restricted >>"$LOG" 2>&1
			appops set "$p" RUN_ANY_IN_BACKGROUND ignore >>"$LOG" 2>&1
			log "restricted $p"
		fi
		echo "$p" >> "$rec"
	done
}

# ---- 立刻清一次后台进程(轻量，只杀可杀的后台) ----
trim_bg(){
	local p
	for p in ${APP_RESTRICT_LIST:-}; do
		[ -n "$p" ] || continue
		am kill "$p" >/dev/null 2>&1
	done
	log "trim_bg done"
}

case "$1" in
early) apply_zram; apply_vm; apply_io; apply_cpu ;;
late)  apply_debloat; apply_anim; apply_powersave; apply_charge; apply_app_restrict ;;
restrict) apply_app_restrict ;;
trim) trim_bg ;;
apply) apply_zram; apply_vm; apply_io; apply_cpu; apply_powersave; apply_charge; apply_app_restrict ;;
*) log "usage: tune.sh early|late|restrict|trim|apply" ;;
esac
