# mkgui

The flat GUI layer of the MK programs (mkwrite, mkpresent ...): widgets drawn with BGRABitmap in one look, so that the
programs look and behave alike and there are no copies to keep in sync. It sits next to [mkdoc](../mkdoc) (the document
layer, no GUI) and below the programs. Lazarus / LCL (gtk2 on Linux; Windows kept working), BGRAControls.
GPL-3.0-or-later.

| unit | what |
|---|---|
| uTheme | light and dark palettes (`Theme`), HiDPI scale (`S_`), colour helpers, `PickFont`, the settings file (`GetSetting`/`PutSetting`, named after the program's executable) |
| uFlat | menu bar with drop-downs and shortcuts, tool buttons, combo box, pop-up list, list view, colour palette, status strip, tooltips |
| uTabs | `TFlatTabs`, the strip of document tabs |
| uLinkDlg | the hyperlink dialog (`LinkDialog`, `NormalizeUrl`) |

## Use

A program takes the units by adding `mkgui/src` to its unit search path (a git submodule at `mkgui`, as mkdoc). Rules, as
for mkdoc and mkrtl: only add (a change must not break a program that has not taken it yet), and a program takes a
change by moving its checkout forward. `tools/check-consumers.sh` builds the programs that use mkgui against this checkout.
There are no unit tests: the widgets are checked by running the programs.
