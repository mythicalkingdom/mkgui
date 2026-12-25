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
| uGrid | `TFlatGrid`, a grid of cells for any rows-and-columns data (spreadsheet, database table, log), fed by a `TGridModel`: titles, frozen rows and columns, merged cells, styles, selection, mouse and keys, thin scroll bars, column and row sizing, cell editor, floating objects (charts, pictures) that are moved and sized with the mouse |
| uRichView | `TRichView`, the page view of a `TRichDoc` (mkdoc): pages drawn into a BGRA bitmap, zoom, scrolling, caret and selection, typing and editing (or `ReadOnly`), tables, pictures, links, clipboard with HTML and RTF. Spell checking is not built in: the program sets the hooks of uViewSpell. `AttachViewer(Doc)` makes it a read-only viewer for previews (Markdown, HTML): one strip as wide as the window that re-wraps on resize and zoom, mouse selection and copy, link click (`OnLinkClick`), `ScrollFraction`, `ScrollToPara`, `DocumentReplaced` keeps the place |
| uViewSpell | the hooks (`ViewSpellRanges`, `ViewSpellSuggest` ...) through which the view asks for spell checking; nil means none |
| uDocPreview | `TDocPreview`, a small read-only strip of a document (the preview of the Styles dialog) |
| uLinkDlg | the hyperlink dialog (`LinkDialog`, `NormalizeUrl`) |

## Use

A program takes the units by adding `mkgui/src` to its unit search path (a git submodule at `mkgui`, as mkdoc). Rules, as
for mkdoc and mkrtl: only add (a change must not break a program that has not taken it yet), and a program takes a
change by moving its checkout forward. `tools/check-consumers.sh` builds the programs that use mkgui against this checkout.
There are no unit tests: the widgets are checked by running the programs. The grid has a demo that doubles as its test:
`tools/check-grid.sh` builds `tools/griddemo` (a model of a million rows by 16384 columns) and runs its checks headless under Xvfb
(`griddemo --selftest --shot file.png` also saves a picture).

### The grid

`TFlatGrid` knows nothing about its data. A program derives a `TGridModel` and says what is in the cells (`RowCount`, `ColCount`,
`CellText`), and optionally how they look (`CellStyle`: font, colours, alignment, wrap, borders), their sizes, titles, frozen rows
and columns, merged areas, and whether and how they can be edited (`CanEdit`, `EditText`, `SetCellText`). Only the cells in view are
asked for, so the model can compute them, page them in from a database, or read them from a file. `Model.Changed` redraws.
Rows and columns count from 0 and sizes are in 96 dpi pixels. A spreadsheet fills in the merge and style calls; a database browser
sets `SelectMode := gsRows`, its own `ColTitle`s and `OnTitleClick` (to sort), and leaves editing off.
