#!/system/bin/sh
# 卸载/禁用模块时回滚

# 1) 先解冻所有被墓碑冻结的进程，解 doze
for f in /data/local/tmp/tiffany-tombstone.pid; do
	[ -f "$f" ] && kill "$(cat "$f" 2>/dev/null)" 2>/dev/null
done
FRZ=/data/local/tmp/tiffany-tombstone.frozen
if [ -f "$FRZ" ]; then
	while read -r pid pkg; do
		[ -n "$pid" ] && kill -CONT "$pid" 2>/dev/null
	done < "$FRZ"
fi
rm -f "$FRZ"
dumpsys deviceidle unforce >/dev/null 2>&1
rm -f /data/local/tmp/tiffany-doze.forced

# 2) 停掉其它守护
for n in thermal powerlog tombstone; do
	f=/data/local/tmp/tiffany-$n.pid
	[ -f "$f" ] && kill "$(cat "$f" 2>/dev/null)" 2>/dev/null
	rm -f "$f"
done

# 3) 恢复被禁用的包
DISP=/data/adb/tiffany-tune-disabled.txt
if [ -f "$DISP" ]; then
	while read -r p; do
		[ -n "$p" ] && pm enable --user 0 "$p" >/dev/null 2>&1
	done < "$DISP"
fi
rm -f "$DISP"

# 4) 解除 app 后台压制
RES=/data/adb/tiffany-tune-restricted.txt
if [ -f "$RES" ]; then
	while read -r p; do
		[ -n "$p" ] || continue
		appops set "$p" RUN_ANY_IN_BACKGROUND allow >/dev/null 2>&1
		appops set "$p" RUN_IN_BACKGROUND allow >/dev/null 2>&1
		appops set "$p" WAKE_LOCK allow >/dev/null 2>&1
		appops set "$p" BOOT_COMPLETED allow >/dev/null 2>&1
		appops set "$p" START_FOREGROUND allow >/dev/null 2>&1
		am set-standby-bucket "$p" active >/dev/null 2>&1
	done < "$RES"
fi
rm -f "$RES"

# 5) 恢复 doze 白名单
DW=/data/adb/tiffany-doze-removed.txt
if [ -f "$DW" ]; then
	while read -r p; do
		[ -n "$p" ] && cmd deviceidle whitelist +"$p" >/dev/null 2>&1
	done < "$DW"
fi
rm -f "$DW"

# 6) 恢复 LMK
LMK=/data/adb/tiffany-lmk-orig.txt
if [ -f "$LMK" ] && [ -w /sys/module/lowmemorykiller/parameters/minfree ]; then
	cat "$LMK" > /sys/module/lowmemorykiller/parameters/minfree 2>/dev/null
fi
rm -f "$LMK"

# 7) 恢复日志/遥测/网络/界面
setprop persist.logd.size 1M 2>/dev/null
setprop persist.logd.size.main 1M 2>/dev/null
setprop persist.logd.size.system 1M 2>/dev/null
setprop persist.logd.size.crash 1M 2>/dev/null
setprop persist.traced.enable 1 2>/dev/null
start statsd >/dev/null 2>&1
settings put global wifi_scan_always_enabled 1 2>/dev/null
settings put global ble_scan_always_enabled 1 2>/dev/null
settings put global network_recommendations_enabled 1 2>/dev/null
settings put global auto_sync 1 2>/dev/null
settings put global disable_window_blurs 0 2>/dev/null
settings put global low_power 0 2>/dev/null
svc nfc enable >/dev/null 2>&1

for c in /sys/devices/system/cpu/cpu[0-7]/cpufreq/scaling_max_freq; do
	[ -w "$c" ] && echo 2016000 >"$c" 2>/dev/null
done
settings put global window_animation_scale 1 2>/dev/null
settings put global transition_animation_scale 1 2>/dev/null
settings put global animator_duration_scale 1 2>/dev/null

rm -f /data/adb/tiffany-fstrim.stamp /data/adb/tiffany-artcompile.stamp
exit 0
