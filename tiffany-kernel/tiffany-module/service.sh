#!/system/bin/sh
MODDIR=${MODDIR:-${0%/*}}
[ -f "$MODDIR/tune.sh" ] && sh "$MODDIR/tune.sh" late
# 启动温控守护（单实例）
PIDF=/data/local/tmp/tiffany-thermal.pid
if [ -f "$PIDF" ] && kill -0 "$(cat "$PIDF" 2>/dev/null)" 2>/dev/null; then
	:
else
	sh "$MODDIR/thermal.sh" >/dev/null 2>&1 &
	echo $! >"$PIDF"
fi
