#!/system/bin/sh
# TiFFany 开机服务：应用 late 调优并启动各守护
MODDIR=${MODDIR:-${0%/*}}
[ -f "$MODDIR/config.conf" ] && . "$MODDIR/config.conf"

[ -f "$MODDIR/tune.sh" ] && sh "$MODDIR/tune.sh" late

start_daemon(){
	local name=$1 script=$2
	local pidf=/data/local/tmp/tiffany-$name.pid
	if [ -f "$pidf" ] && kill -0 "$(cat "$pidf" 2>/dev/null)" 2>/dev/null; then
		return 0
	fi
	if command -v nohup >/dev/null 2>&1; then
		nohup sh "$MODDIR/$script" >/dev/null 2>&1 &
	else
		sh "$MODDIR/$script" >/dev/null 2>&1 &
	fi
	echo $! > "$pidf"
}

[ "${ENABLE_THERMAL:-1}" = "1" ] && start_daemon thermal thermal.sh
[ "${ENABLE_TOMBSTONE:-1}" = "1" ] && start_daemon tombstone tombstone.sh
[ "${ENABLE_POWERLOG:-1}" = "1" ] && start_daemon powerlog powerlog.sh

# 电池充足时后台预编译，不阻塞开机
if [ "${ART_COMPILE:-1}" = "1" ]; then
	( sleep 120; sh "$MODDIR/tune.sh" art ) >/dev/null 2>&1 &
fi
