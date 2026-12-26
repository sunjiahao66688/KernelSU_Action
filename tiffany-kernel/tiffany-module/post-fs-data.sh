#!/system/bin/sh
MODDIR=${0%/*}
[ -f "$MODDIR/tune.sh" ] && sh "$MODDIR/tune.sh" early
