#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Builds the programs that use mkgui against this checkout. Run it before a change to mkgui is taken forward.
# Each program is copied to a temporary folder and the source of its mkgui submodule is replaced by this one: its .lpi
# names that folder itself, which wins over MKGUI=. The programs' own folders are not touched.
# MKDOC=../mkdoc sh tools/check-consumers.sh  also replaces their mkdoc, for a change that needs a newer one.
here=$(cd "$(dirname "$0")/.." && pwd)
doc=
if [ -n "$MKDOC" ]; then
  doc=$(cd "$MKDOC" && pwd) && [ -d "$doc/src" ] || { echo "MKDOC=$MKDOC: no source there"; exit 1; }
fi
unset MKDOC MKGUI       # the programs' Makefiles must use the folders inside the copy
tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' INT TERM
failed=

# put the source of checkout $1 in place of the one in the copy's folder $2
replace() {
  rm -rf "$2/src" && mkdir -p "$2" && cp -R "$1/src" "$2/src"
}

for p in mkwrite mkpresent mkcalc mkedit; do
  [ -d "$here/../$p" ] || { echo "skip: $p is not next to mkgui"; continue; }
  echo "== $p"
  if tar -C "$here/.." --exclude="$p/build" --exclude=.git -cf - "$p" | tar -C "$tmp" -xf - &&
     replace "$here" "$tmp/$p/mkgui" &&
     { [ -z "$doc" ] || [ ! -d "$tmp/$p/mkdoc" ] || replace "$doc" "$tmp/$p/mkdoc"; }
  then
    if [ "$p" = mkwrite ]; then make -C "$tmp/$p" || failed="$failed $p"; else make -C "$tmp/$p" gui || failed="$failed $p"; fi
  else
    failed="$failed $p"
  fi
  rm -rf "$tmp/$p"
done

if [ -n "$failed" ]; then echo "FAILED:$failed"; exit 1; fi
echo "all built"
