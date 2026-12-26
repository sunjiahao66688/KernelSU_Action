#!/system/bin/sh
# tiffany-untune.sh —— 回滚 tiffany-tune.sh 的全部改动
# 用法(需 root)： su -c 'sh /sdcard/tiffany-untune.sh'
DISP=/data/adb/tiffany-tune-disabled.txt
: > /data/local/tmp/tiffany-untune.log
log() { echo "$*" | tee -a /data/local/tmp/tiffany-untune.log; }

# 1) 恢复被禁用的包
if [ -f "$DISP" ]; then
    while read -r p; do
        [ -n "$p" ] || continue
        pm enable --user 0 "$p" >>/data/local/tmp/tiffany-untune.log 2>&1 && log "enabled $p"
    done < "$DISP"
else
    log "no disabled list, skip debloat revert"
fi

# 2) 恢复满频
for c in /sys/devices/system/cpu/cpu[0-7]/cpufreq/scaling_max_freq; do
    [ -w "$c" ] && echo 2016000 > "$c" 2>/dev/null
done
log "cpu max -> $(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_max_freq 2>/dev/null)"

# 3) 恢复动画
settings put global window_animation_scale 1
settings put global transition_animation_scale 1
settings put global animator_duration_scale 1
log "animation scales -> 1"

log "untune done"
