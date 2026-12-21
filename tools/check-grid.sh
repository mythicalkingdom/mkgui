#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Builds the grid demo and runs its checks headless (needs lazbuild and xvfb-run).
here=$(cd "$(dirname "$0")/.." && pwd)
cd "$here" || exit 1
lazbuild --ws=gtk2 tools/griddemo/griddemo.lpi || exit 1
xvfb-run -a -s "-screen 0 1280x800x24" ./build/griddemo --selftest
