#!/system/bin/sh
# tiffany-tune.sh —— 小米5X (msm8953) MIUI14/Android13 + KernelSU 安全调优
# 用法(需 root)：  su -c 'sh /sdcard/tiffany-tune.sh'
# 回滚：           su -c 'sh /sdcard/tiffany-untune.sh'
# 说明：全部可逆；先手动跑观察效果，确认有收益后再做开机自动执行。
# 目标：降低 MIUI 后台内存占用 / 减少 zram 换页 / 温和降温，从而省电。

LOG=/data/local/tmp/tiffany-tune.log
DISP=/data/adb/tiffany-tune-disabled.txt
mkdir -p /data/adb
: > "$LOG"
log() { echo "$*" | tee -a "$LOG"; }

log "==== tiffany-tune $(date) ===="
log "--- BEFORE ---"
grep -E 'MemTotal|MemAvailable|SwapFree' /proc/meminfo | tee -a "$LOG"

# ---------------------------------------------------------------- 1) 精简后台
# 只禁用「确认不影响系统核心/权限/桌面/电话/系统UI」的 MIUI 后台服务。
# 每个都会记录到 $DISP，方便 untune 一键恢复。
PKGS="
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
"
# 进阶项（更省电但可能影响某些 MIUI 功能：小米推送/始终显示/网络定位/MIUI设备守护）
# 想要更猛就取消下面几行注释：
#PKGS="$PKGS
#com.xiaomi.xmsf
#com.miui.aod
#com.xiaomi.metoknlp
#com.miui.daemon
#"

: > "$DISP"
INSTALLED=$(pm list packages 2>/dev/null | sed 's/^package://')
for p in $PKGS; do
    [ -n "$p" ] || continue
    echo "$INSTALLED" | grep -qx "$p" || { log "skip(未安装) $p"; continue; }
    if pm disable-user --user 0 "$p" >>"$LOG" 2>&1; then
        echo "$p" >> "$DISP"
        log "disabled $p"
    else
        log "FAIL disable $p"
    fi
done

# ---------------------------------------------------------------- 2) VM 参数
# 低内存设备：保持较高 swappiness 充分利用 zram，降低回写抖动。
sysctl -w vm.swappiness=100            >>"$LOG" 2>&1
sysctl -w vm.vfs_cache_pressure=150    >>"$LOG" 2>&1
sysctl -w vm.dirty_background_ratio=10 >>"$LOG" 2>&1
sysctl -w vm.dirty_ratio=20            >>"$LOG" 2>&1
sysctl -w vm.min_free_kbytes=32768     >>"$LOG" 2>&1
log "vm tuned"

# ---------------------------------------------------------------- 3) IO 调度
for q in /sys/block/mmcblk*/queue/scheduler; do
    [ -f "$q" ] || continue
    if grep -q '\[noop\]\|noop' "$q" 2>/dev/null; then echo noop > "$q" 2>/dev/null
    elif grep -q deadline "$q" 2>/dev/null; then echo deadline > "$q" 2>/dev/null; fi
    log "sched $(dirname "$q") -> $(cat "$q" 2>/dev/null)"
done
# 提升读预取（eMMC 顺序读更顺）
for r in /sys/block/mmcblk*/queue/read_ahead_kb; do [ -w "$r" ] && echo 512 > "$r"; done

# ---------------------------------------------------------------- 4) LMK 阈值
# 4GB 设备：让后台更早被回收，减少 free=128MB 这种濒死状态（若该节点存在才生效）
MF=/sys/module/lowmemorykiller/parameters/minfree
if [ -w "$MF" ]; then
    echo "18432,23040,27648,32256,36864,46080" > "$MF" && log "lmk minfree tuned"
fi

# ---------------------------------------------------------------- 5) 温和限频
# 默认把最高频压到 1.8GHz（比 2.0 只低一档，体感几乎无损，但降温/省电）。
# 想恢复满频：untune 会写回 2016000。
for c in /sys/devices/system/cpu/cpu[0-7]/cpufreq/scaling_max_freq; do
    [ -w "$c" ] && echo 1804800 > "$c" 2>/dev/null
done
log "cpu max -> $(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_max_freq 2>/dev/null)"

# ---------------------------------------------------------------- 6) 动画 0.5x
settings put global window_animation_scale 0.5
settings put global transition_animation_scale 0.5
settings put global animator_duration_scale 0.5
log "animation scales -> 0.5"

log "--- AFTER ---"
grep -E 'MemTotal|MemAvailable|SwapFree' /proc/meminfo | tee -a "$LOG"
log "done. 回滚: su -c 'sh /sdcard/tiffany-untune.sh'"
