#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Builds the programs that use mkgui against this checkout. Run it before a change to mkgui is taken forward.
here=$(cd "$(dirname "$0")/.." && pwd)
fail=0
for p in mkwrite mkpresent; do
  d="$here/../$p"
  [ -d "$d" ] || { echo "skip: $p is not next to mkgui"; continue; }
  echo "== $p"
  if [ "$p" = mkwrite ]; then make -C "$d" MKGUI="$here" || fail=1; else make -C "$d" gui MKGUI="$here" || fail=1; fi
done
exit $fail
