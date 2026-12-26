#!/system/bin/sh
MODDIR=${MODDIR:-${0%/*}}
[ -f "$MODDIR/tune.sh" ] && sh "$MODDIR/tune.sh" early
