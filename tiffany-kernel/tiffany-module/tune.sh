#!/system/bin/sh
# TiFFany tune.sh —— early(post-fs-data) / late(service) / 其它子命令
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

# ---------------- 机型校验（小米5X / tiffany）----------------
device_ok(){
	local d m
	d="$(getprop ro.product.device 2>/dev/null) $(getprop ro.product.vendor.device 2>/dev/null) $(getprop ro.build.product 2>/dev/null) $(getprop ro.product.name 2>/dev/null)"
	m="$(getprop ro.product.model 2>/dev/null) $(getprop ro.product.vendor.model 2>/dev/null)"
	case "$d" in *tiffany*) return 0 ;; esac
	case "$m" in *"Mi 5X"*|*"MI 5X"*|*5X*|*MDE2*) return 0 ;; esac
	return 1
}

device_info(){
	printf 'model=%s\ndevice=%s\nandroid=%s\nsdk=%s\n' \
		"$(getprop ro.product.model 2>/dev/null)" \
		"$(getprop ro.product.device 2>/dev/null)" \
		"$(getprop ro.build.version.release 2>/dev/null)" \
		"$(getprop ro.build.version.sdk 2>/dev/null)"
	device_ok && printf 'match=1\n' || printf 'match=0\n'
}

device_gate(){
	local model device
	model="$(getprop ro.product.model 2>/dev/null)"
	device="$(getprop ro.product.device 2>/dev/null)"
	if device_ok; then
		log "device ok: ${model:-?} / ${device:-?}"
		return 0
	fi
	if [ "${DEVICE_STRICT:-0}" = "1" ]; then
		log "device mismatch, strict skip: ${model:-?} / ${device:-?}"
		return 1
	fi
	log "device mismatch (warn only): ${model:-?} / ${device:-?}"
	return 0
}

# ---------------- ZRAM ----------------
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

apply_zram_extra(){
	local pc=${ZRAM_PAGE_CLUSTER:-0}
	sysctl -w "vm.page-cluster=$pc" >>"$LOG" 2>&1
	[ -w /sys/block/zram0/compact ] && echo 1 > /sys/block/zram0/compact 2>/dev/null
	log "zram extra: page-cluster=$pc"
}

# ---------------- VM / IO / CPU ----------------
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

# ---------------- 去冗余 ----------------
disable_pkg(){
	local p=$1 installed=$2
	[ -n "$p" ] || return 1
	echo "$installed" | grep -qx "$p" || return 1
	if pm disable-user --user 0 "$p" >>"$LOG" 2>&1; then
		grep -qx "$p" /data/adb/tiffany-tune-disabled.txt 2>/dev/null || echo "$p" >> /data/adb/tiffany-tune-disabled.txt
		log "disabled $p"
		return 0
	fi
	return 1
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
	for p in $list; do [ -n "$p" ] && disable_pkg "$p" "$installed"; done
}

# ---------------- 界面 / 省电 ----------------
apply_anim(){
	local s=${ANIM_SCALE:-0.5}
	settings put global window_animation_scale "$s" 2>/dev/null
	settings put global transition_animation_scale "$s" 2>/dev/null
	settings put global animator_duration_scale "$s" 2>/dev/null
	[ "${DISABLE_BLUR:-1}" = "1" ] && settings put global disable_window_blurs 1 2>/dev/null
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

# ---------------- 充电限流 ----------------
apply_charge(){
	local lim=${CHARGE_LIMIT_UA:-1500000}
	[ "$lim" = "0" ] && { log "charge limit skipped"; return; }
	# 实测节点：battery/constant_charge_current_max、input_current_max、current_max、flash_current_max
	local n
	for n in \
		/sys/class/power_supply/battery/constant_charge_current_max \
		/sys/class/power_supply/battery/input_current_max \
		/sys/class/power_supply/battery/current_max \
		/sys/class/power_supply/battery/flash_current_max \
		/sys/class/power_supply/usb/current_max \
		/sys/class/power_supply/typec/current_max ; do
		[ -w "$n" ] || continue
		echo "$lim" >"$n" 2>/dev/null && log "charge_limit $n=$lim"
	done
	[ -w /sys/class/power_supply/battery/input_current_limited ] && \
		echo 1 > /sys/class/power_supply/battery/input_current_limited 2>/dev/null && \
		log "input_current_limited=1"
}

# ---------------- Freezeit / 墓碑检测 ----------------
detect_freezer(){
	pm list packages 2>/dev/null | grep -Eq 'package:(com\.freezeit|com\.yzy\.freezeit|io\.github\.tornaco\.thanox)'
}

# ---------------- App 后台压制 ----------------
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
		if [ "$is_im" = "1" ] && [ "$has_freezer" = "1" ]; then
			log "skip(墓碑接管) $p"; continue
		fi
		if [ "$is_im" = "1" ] && [ "$tier" != "aggressive" ]; then
			am set-standby-bucket "$p" rare >>"$LOG" 2>&1
			appops set "$p" RUN_ANY_IN_BACKGROUND allow >>"$LOG" 2>&1
			log "rare(保留推送) $p"
		else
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

trim_bg(){
	local p
	for p in ${APP_RESTRICT_LIST:-}; do
		[ -n "$p" ] || continue
		am kill "$p" >/dev/null 2>&1
	done
	log "trim_bg done"
}

# ---------------- 日志 / 遥测 ----------------
apply_logs(){
	local sz=${LOGD_SIZE:-256K}
	setprop persist.logd.size "$sz" 2>/dev/null
	setprop persist.logd.size.main "$sz" 2>/dev/null
	setprop persist.logd.size.system "$sz" 2>/dev/null
	setprop persist.logd.size.crash "$sz" 2>/dev/null
	logcat -G "$sz" 2>/dev/null
	log "logd size=$sz"

	if [ "${DISABLE_TRACED:-1}" = "1" ]; then
		setprop persist.traced.enable 0 2>/dev/null
		stop traced 2>/dev/null
		log "traced disabled"
	fi
	if [ "${CLEAN_DROPBOX:-1}" = "1" ]; then
		rm -rf /data/system/dropbox/* 2>/dev/null
		log "dropbox cleaned"
	fi
	if [ "${DISABLE_STATSD:-1}" = "1" ]; then
		stop statsd 2>/dev/null
		log "statsd stopped"
	fi
	if [ "${PURGE_MIUI_TELEMETRY:-1}" = "1" ] && is_miui; then
		local installed p
		installed=$(pm list packages 2>/dev/null | sed 's/^package://')
		for p in com.miui.analytics com.xiaomi.onetrack com.miui.msa.global \
			com.miui.systemAdSolution com.xiaomi.mipicks com.miui.mipicks com.miui.bugreport; do
			disable_pkg "$p" "$installed"
		done
	fi
}

# ---------------- 电池 / 网络 ----------------
clean_doze_whitelist(){
	local keep=" ${DEVICEIDLE_KEEP:-} " removed=/data/adb/tiffany-doze-removed.txt
	local list p
	list=$(dumpsys deviceidle whitelist 2>/dev/null | sed -n 's/^ *user,//p')
	for p in $list; do
		[ -n "$p" ] || continue
		case "$keep" in *" $p "*) continue ;; esac
		if cmd deviceidle whitelist -"$p" >/dev/null 2>&1 || dumpsys deviceidle whitelist -"$p" >/dev/null 2>&1; then
			grep -qx "$p" "$removed" 2>/dev/null || echo "$p" >> "$removed"
			log "doze whitelist removed $p"
		fi
	done
}

apply_battery_net(){
	if [ "${DISABLE_SCAN_ALWAYS:-1}" = "1" ]; then
		settings put global wifi_scan_always_enabled 0 2>/dev/null
		settings put global ble_scan_always_enabled 0 2>/dev/null
		settings put global network_recommendations_enabled 0 2>/dev/null
		settings put global wifi_wakeup_enabled 0 2>/dev/null
		log "scan always off"
	fi
	[ -n "${MOBILE_DATA_ALWAYS_ACTIVE:-}" ] && settings put global mobile_data_always_active "${MOBILE_DATA_ALWAYS_ACTIVE}" 2>/dev/null
	if [ "${LIMIT_CACHED_PROCESSES:-1}" = "1" ]; then
		local cur; cur=$(settings get global activity_manager_constants 2>/dev/null)
		case "$cur" in
			*max_cached_processes*) ;;
			null|'') settings put global activity_manager_constants "max_cached_processes=${MAX_CACHED_PROCESSES:-32}" 2>/dev/null ;;
			*) settings put global activity_manager_constants "$cur,max_cached_processes=${MAX_CACHED_PROCESSES:-32}" 2>/dev/null ;;
		esac
		log "max_cached_processes=${MAX_CACHED_PROCESSES:-32}"
	fi
	if [ "${DISABLE_NFC:-1}" = "1" ]; then svc nfc disable 2>/dev/null; log "nfc off"; fi
	if [ "${DISABLE_AUTO_SYNC:-1}" = "1" ]; then settings put global auto_sync 0 2>/dev/null; log "auto_sync off"; fi
	[ "${CLEAN_DOZE_WHITELIST:-1}" = "1" ] && clean_doze_whitelist
}

# ---------------- 性能微调 ----------------
apply_perf(){
	[ "${DISABLE_BLUR:-1}" = "1" ] && settings put global disable_window_blurs 1 2>/dev/null
	local f
	for f in /sys/module/msm_performance/parameters/touchboost \
		/sys/module/cpu_boost/parameters/input_boost_enabled \
		/sys/module/msm_performance/parameters/cpu_boost ; do
		[ -w "$f" ] && echo 0 >"$f" 2>/dev/null && log "boost off $f"
	done
	log "perf tweaks done"
}

# ---------------- LMK 轻度调节 ----------------
apply_lmk_mild(){
	[ "${LMK_MILD:-1}" = "1" ] || return
	local f=/sys/module/lowmemorykiller/parameters/minfree
	local orig=/data/adb/tiffany-lmk-orig.txt
	[ -w "$f" ] || { log "no lmk minfree node"; return; }
	[ -f "$orig" ] || cat "$f" > "$orig" 2>/dev/null
	local base; base=$(cat "$orig" 2>/dev/null)
	[ -n "$base" ] || return
	local out; out=$(echo "$base" | awk -F, '{for(i=1;i<=NF;i++){printf "%d%s", int($i*1.10), (i<NF?",":"")}}')
	[ -n "$out" ] && echo "$out" > "$f" 2>/dev/null && log "lmk minfree $base -> $out"
}

# ---------------- 每周 fstrim ----------------
fstrim_weekly(){
	[ "${ENABLE_FSTRIM:-1}" = "1" ] || return
	local stamp=/data/adb/tiffany-fstrim.stamp now last
	now=$(date +%s); last=$(cat "$stamp" 2>/dev/null || echo 0)
	[ $((now - last)) -lt 604800 ] && return
	fstrim /data >/dev/null 2>&1
	fstrim /cache >/dev/null 2>&1
	echo "$now" > "$stamp"
	log "fstrim done"
}

# ---------------- ART 预编译（电量充足时） ----------------
art_compile(){
	[ "${ART_COMPILE:-1}" = "1" ] || return
	local lvl chg
	lvl=$(cat /sys/class/power_supply/battery/capacity 2>/dev/null)
	chg=$(cat /sys/class/power_supply/battery/status 2>/dev/null)
	if [ "$chg" != "Charging" ] && [ "$chg" != "Full" ] && [ "${lvl:-0}" -lt "${ART_MIN_LEVEL:-60}" ]; then
		log "art compile skipped (battery=$lvl status=$chg)"; return
	fi
	local stamp=/data/adb/tiffany-artcompile.stamp now last
	now=$(date +%s); last=$(cat "$stamp" 2>/dev/null || echo 0)
	[ $((now - last)) -lt 604800 ] && { log "art compile recent"; return; }
	local installed p
	installed=$(pm list packages 2>/dev/null | sed 's/^package://')
	for p in ${ART_COMPILE_LIST:-}; do
		echo "$installed" | grep -qx "$p" || continue
		log "art compile $p"
		cmd package compile -m speed -f "$p" >>"$LOG" 2>&1
	done
	echo "$now" > "$stamp"
}

# ---------------- 自检 ----------------
check(){
	p(){ printf '%s|%s\n' "$1" "$2"; }
	if is_miui; then p OK "MIUI 检测通过 ($(getprop ro.miui.ui.version.name 2>/dev/null))"; else p WARN "非 MIUI，部分功能会跳过"; fi
	if device_ok; then
		p OK "机型校验通过 ($(getprop ro.product.model 2>/dev/null) / $(getprop ro.product.device 2>/dev/null))"
	else
		p WARN "机型不是小米5X(tiffany)，当前 $(getprop ro.product.model 2>/dev/null) / $(getprop ro.product.device 2>/dev/null)"
	fi

	local dsz
	dsz=$(cat /sys/block/zram0/disksize 2>/dev/null)
	if [ -n "$dsz" ] && [ "$dsz" -gt 0 ] 2>/dev/null; then
		if grep -q '/dev/block/zram0' /proc/swaps 2>/dev/null; then
			p OK "ZRAM $((dsz / 1048576))MB 已挂载 swap"
		else p FAIL "ZRAM 存在但 swap 未挂载"; fi
	else p FAIL "ZRAM 未启用"; fi

	local cf
	cf=$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_max_freq 2>/dev/null)
	[ -n "$cf" ] && p OK "CPU 最高频 ${cf}Hz" || p FAIL "读不到 CPU 频率"

	local pf=/data/local/tmp/tiffany-thermal.pid
	if [ -f "$pf" ] && kill -0 "$(cat "$pf" 2>/dev/null)" 2>/dev/null; then p OK "温控守护运行中"; else p WARN "温控守护未运行"; fi
	local tf=/data/local/tmp/tiffany-tombstone.pid
	if [ -f "$tf" ] && kill -0 "$(cat "$tf" 2>/dev/null)" 2>/dev/null; then p OK "墓碑守护运行中"; else p WARN "墓碑守护未运行"; fi
	local lf=/data/local/tmp/tiffany-powerlog.pid
	if [ -f "$lf" ] && kill -0 "$(cat "$lf" 2>/dev/null)" 2>/dev/null; then p OK "耗电记录运行中"; else p WARN "耗电记录未运行"; fi

	sleep 30 &
	local tp=$!
	kill -STOP "$tp" 2>/dev/null
	local st; st=$(sed -n 's/^[0-9]* (.*) \([A-Za-z]\).*/\1/p' "/proc/$tp/stat" 2>/dev/null)
	kill -CONT "$tp" 2>/dev/null; kill "$tp" 2>/dev/null
	[ "$st" = "T" ] && p OK "SIGSTOP 冻结可用" || p FAIL "SIGSTOP 冻结不可用(state=$st)"

	local n cnt=0
	for n in /sys/class/power_supply/battery/constant_charge_current_max \
		/sys/class/power_supply/battery/input_current_max \
		/sys/class/power_supply/battery/current_max ; do
		[ -w "$n" ] && cnt=$((cnt + 1))
	done
	[ "$cnt" -gt 0 ] && p OK "充电限流节点可写(${cnt} 个)" || p FAIL "充电限流节点不可写"

	local first ap
	first=$(echo ${APP_RESTRICT_LIST:-} | awk '{print $1}')
	if [ -n "$first" ]; then
		ap=$(appops get "$first" RUN_ANY_IN_BACKGROUND 2>/dev/null)
		case "$ap" in
			*ignore*) p OK "appops 压制已生效($first)" ;;
			*allow*) p WARN "appops 未生效($first)" ;;
			*) p WARN "读不到 appops($first)" ;;
		esac
	fi

	local ls; ls=$(getprop persist.logd.size 2>/dev/null)
	[ -n "$ls" ] && p OK "logd 缓冲 $ls" || p WARN "logd 缓冲未设置"

	local dw; dw=$(dumpsys deviceidle whitelist 2>/dev/null | sed -n 's/^ *user,//p' | wc -l)
	p OK "doze 白名单用户项 ${dw} 个"
	p DONE "自检完成"
}

case "$1" in
early) device_gate || exit 0; apply_zram; apply_zram_extra; apply_vm; apply_io; apply_cpu ;;
late)  device_gate || exit 0; apply_debloat; apply_anim; apply_powersave; apply_charge; apply_app_restrict; \
       apply_logs; apply_battery_net; apply_perf; apply_lmk_mild; fstrim_weekly ;;
restrict) apply_app_restrict ;;
trim) trim_bg ;;
art) art_compile ;;
check) check ;;
device) device_info ;;
apply) device_gate || exit 0; apply_zram; apply_zram_extra; apply_vm; apply_io; apply_cpu; apply_debloat; apply_anim; \
       apply_powersave; apply_charge; apply_app_restrict; apply_logs; apply_battery_net; \
       apply_perf; apply_lmk_mild ;;
*) log "usage: tune.sh early|late|restrict|trim|art|check|device|apply" ;;
esac
