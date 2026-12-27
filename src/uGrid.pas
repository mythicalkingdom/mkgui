unit uGrid;
{$mode objfpc}{$H+}
{$modeswitch nestedprocvars}
{ A grid of cells for any rows-and-columns data: a spreadsheet, a table of a database, a log.  The grid knows nothing about where
  the data is: it asks a TGridModel for the text, the look, the sizes and the merged cells of what it has to show, and tells it
  what the user typed.  Only the cells in view are asked for, so a model of a million rows costs nothing until it is looked at.

  Rows and columns count from 0.  Sizes are in 96 dpi pixels (the grid scales them to the screen).

  The grid has: titles on the columns and rows (letters and numbers unless the model says otherwise), frozen rows and columns,
  merged cells, a selection (a block of cells, or whole rows for browsing), keys and mouse, thin scroll bars, column and row
  sizing with the mouse, and a cell editor (typing, F2, double click) when the model allows editing. }

interface

uses LazUTF8,
  Classes, SysUtils, Graphics, Controls, Forms, StdCtrls, ExtCtrls, LCLType, LMessages, Math, Types,
  BGRABitmap, BGRABitmapTypes, BGRAVirtualScreen, uTheme, uFlat;

type
  TGridHAlign = (ghAuto, ghLeft, ghCenter, ghRight);
  TGridVAlign = (gvTop, gvMiddle, gvBottom);
  TGridLineStyle = (glNone, glThin, glMedium, glThick, glDashed, glDotted, glDouble);

  TGridBorder = record
    Line: TGridLineStyle;
    Color: Integer;               { $RRGGBB, -1: the grid's line colour }
  end;

  { how one cell looks; the model fills in what differs from the default }
  TGridCellStyle = record
    FontName: string;             { '' the grid's }
    FontSize: Double;             { points, 0 the grid's }
    Bold, Italic, Underline, Strike: Boolean;
    FontColor: Integer;           { $RRGGBB, -1 the theme's text colour }
    BackColor: Integer;           { $RRGGBB, -1 none }
    HAlign: TGridHAlign;          { ghAuto: left }
    VAlign: TGridVAlign;
    Wrap: Boolean;
    Indent: Integer;              { 96 dpi pixels }
    Borders: array[0..3] of TGridBorder;     { left, right, top, bottom }
    BarPart: Double;              { a bar behind the text, as a part 0..1 of the cell's width; -1 none }
    BarColor: Integer;
    IconSet, Icon: Integer;       { a small sign at the left: the set (0 arrows, 1 lights, 2 marks in circles, 3 flags, 4 grey arrows,
                                    5 lights with a rim, 6 signs, 7 marks, 8 and 9 four arrows, 10 red to black, 11 four bars,
                                    12 four lights, 13 and 14 five arrows, 15 five ratings, 16 quarters); Icon from 0 the lowest, -1 none }
    { a tiny chart behind the text: the values (NaN leaves a gap); SparkKind 0 a line, 1 columns, 2 gain or loss }
    Spark: array of Double;
    SparkKind: Integer;
    SparkColor, SparkMarkColor: Integer;
    { a text whose parts look different (drawn on one line); nil: all alike }
    Parts: array of record
      Text: string;
      Bold, Italic, Underline, Strike: Boolean;
      Color: Integer;             { $RRGGBB, -1 as the cell }
    end;
    SparkMarks: set of (gsMarkers, gsHigh, gsLow, gsFirst, gsLast, gsNegative);
  end;

  { one filled shape of a cell's sign, in a square of side 1 }
  TGridIconShape = record
    Color: Integer;
    Pts: array of TPointF;
  end;
  TGridIconShapes = array of TGridIconShape;

  TGridModel = class
  private
    FListeners: TList;
  public
    constructor Create;
    destructor Destroy; override;
    procedure AddListener(Event: TNotifyEvent);
    procedure RemoveListener(Event: TNotifyEvent);
    { call when the data or the sizes changed: the grids that show this model draw again }
    procedure Changed;

    function RowCount: Integer; virtual; abstract;
    function ColCount: Integer; virtual; abstract;
    function CellText(r, c: Integer): string; virtual; abstract;
    { a figure (a number, a date) is never shown cut off, where part of it would read as another value }
    function CellIsFigure(r, c: Integer): Boolean; virtual;
    { a shorter way to write a figure that does not fit: the step'th from 1, each tried in turn; '' when there
      are no more, and the cell is then filled with # }
    function CellShorter(r, c, step: Integer): string; virtual;
    { the look of a cell; st arrives as the default (DefaultGridStyle) }
    procedure CellStyle(r, c: Integer; var st: TGridCellStyle); virtual;
    { before the cells are drawn: what a model works out once for all of them is worked out afresh }
    procedure BeginPaint; virtual;
    { for Ctrl+arrow: stops at the edge of a block of cells that have something in them }
    function CellIsEmpty(r, c: Integer): Boolean; virtual;
    { the cell that holds the content of a merged area; False when the cell is on its own }
    function MergeAt(r, c: Integer; out r1, c1, r2, c2: Integer): Boolean; virtual;
    { a small button at the right of a cell (a filter or sort drop-down in a title cell): 0 none, 1 shown, 2 shown and in use }
    function CellButton(r, c: Integer): Integer; virtual;
    { a note on the cell: a small red corner mark, and the text shown as a hint when the pointer rests on it ('' none) }
    function CellNote(r, c: Integer): string; virtual;
    { a message to show beside the cell while it is the current one; False none }
    function CellPrompt(r, c: Integer; out title, text: string): Boolean; virtual;
    function ColWidth(c: Integer): Integer; virtual;
    function RowHeight(r: Integer): Integer; virtual;
    function ColTitle(c: Integer): string; virtual;
    function RowTitle(r: Integer): string; virtual;
    { grouped rows and columns.  Grouped: does the sheet have any (the headings then get a margin for them); GroupMark: how
      deep line i is grouped, and in mark whether it carries the button of a group (1 open, 2 folded) }
    function Grouped(isRow: Boolean): Boolean; virtual;
    function ShowLines: Boolean; virtual;     { are the lines between the cells drawn? }
    function GroupMark(isRow: Boolean; i: Integer; out mark: Integer): Integer; virtual;
    procedure ToggleGroup(isRow: Boolean; i: Integer); virtual;
    function FrozenRows: Integer; virtual;
    function FrozenCols: Integer; virtual;
    { a view split into panes that scroll apart: the rows and columns the upper and the left pane hold (0 none).  Not used
      while something is frozen.  SetSplit: the user dragged or double-clicked the divider }
    function SplitRows: Integer; virtual;
    function SplitCols: Integer; virtual;
    procedure SetSplit(rows, cols: Integer); virtual;
    { the last cell that has something in it: Ctrl+End }
    procedure UsedExtent(out lastRow, lastCol: Integer); virtual;

    { things that float over the cells (charts, pictures), drawn in order, the last on top.  An object's top left corner is
      (dx, dy) inside cell (r, c); dx, dy, w, h are pixels at 96 dpi and 100 %.  The grid selects, moves and sizes them
      with the mouse and keys and says so with SetObjectPlace }
    function ObjectCount: Integer; virtual;
    procedure ObjectPlace(i: Integer; out r, c, dx, dy, w, h: Integer); virtual;
    procedure SetObjectPlace(i, r, c, dx, dy, w, h: Integer); virtual;
    { draws object i into rc of B (B clips to the cells); scale is screen pixels for one pixel at 96 dpi and 100 % }
    procedure DrawObject(i: Integer; B: TBGRABitmap; const rc: TRect; scale: Double); virtual;
    { a left click on object i: True when the object did something of its own (a button), so that it is not selected }
    function ObjectClick(i: Integer): Boolean; virtual;
  public
    { where in the object the click fell, and its size on the screen, set before ObjectClick }
    ClickX, ClickY, ClickW, ClickH: Integer;

    { editing: CanEdit says yes or no for a cell; EditText is what the editor starts with (the formula, not its value);
      SetCellText gets what the user typed and returns False to refuse it }
    function CanEdit(r, c: Integer): Boolean; virtual;
    function EditText(r, c: Integer): string; virtual;
    function SetCellText(r, c: Integer; const text: string): Boolean; virtual;
    { the user pulled a column or row to a new size }
    procedure SetColWidth(c, w: Integer); virtual;
    procedure SetRowHeight(r, h: Integer); virtual;
  end;

  TGridSelectMode = (gsCells, gsRows);
  { where a right click fell }
  TGridArea = (gaCell, gaColTitle, gaRowTitle);
  TGridContextEvent = procedure(Sender: TObject; Area: TGridArea; const AtScreen: TPoint) of object;
  { a block dragged by its edge: where its top left is to go, and whether it is to be copied (Ctrl) }
  TGridMoveEvent = procedure(Sender: TObject; const Src: TRect; toR, toC: Integer; copying: Boolean) of object;
  { a block of cells to show with a colour round it ($RRGGBB), as the references of a formula that is being typed }
  { an arrow from the middle of a cell or block to the middle of a cell, drawn over the grid }
  TGridArrow = record
    R1, C1, R2, C2: Integer;     { where it starts: a box is drawn round a block }
    Row, Col: Integer;           { where it points }
  end;

  TGridHighlight = record
    R1, C1, R2, C2: Integer;
    Color: Integer;
  end;
  TGridFillEvent = procedure(Sender: TObject; const Src, Dst: TRect) of object;
  TGridQueryPointEvent = procedure(Sender: TObject; var Allow: Boolean) of object;
  TGridPointEvent = procedure(Sender: TObject; r1, c1, r2, c2: Integer; Final: Boolean) of object;
  TGridEditKeyEvent = procedure(Sender: TObject; var Key: Word; Shift: TShiftState) of object;
  TGridTitleEvent = procedure(Sender: TObject; IsColumn: Boolean; Index: Integer; Button: TMouseButton) of object;
  TGridCellEvent = procedure(Sender: TObject; r, c: Integer) of object;
  TGridObjectEvent = procedure(Sender: TObject; Index: Integer) of object;

  TGridSpan = record
    Index, Pos, Size: Integer;
  end;
  TGridSpans = array of TGridSpan;

  { where the panes of a view are scrolled to, and which one is worked in (kept by a program for each sheet) }
  TGridView = record
    TopRow, LeftCol: Integer;            { of the pane worked in }
    OtherTop, OtherLeft: Integer;
    PaneV, PaneH: Integer;               { 0 the upper (left) pane, 1 the lower (right) }
  end;

  TFlatGrid = class(TBGRAVirtualScreen)
  private
    { the panes.  FRows, FCols, FTopRow and FLeftCol are those of the pane being worked in (or drawn); FAllRows and
      FAllCols are what is on screen altogether }
    FPaneRows, FPaneCols: array[0..1] of TGridSpans;
    FAllRows, FAllCols: TGridSpans;
    FPaneV, FPaneH, FOtherTop, FOtherLeft: Integer;
    FSplitH, FSplitW: Integer;           { pixels of the upper and the left pane, 0 not split }
    FModel: TGridModel;
    FRow, FCol, FAnchorR, FAnchorC: Integer;
    { the areas selected before the one being worked on (Ctrl+click); FKeepAreas: the next new selection adds to them }
    FAreas: array of TRect;
    FKeepAreas: Boolean;
    FTopRow, FLeftCol: Integer;
    FShowColTitles, FShowRowTitles: Boolean;
    FSelectMode: TGridSelectMode;
    FOnContext: TGridContextEvent;
    FOnMove: TGridMoveEvent;
    FOnPicked: TNotifyEvent;
    FGrabRow, FGrabCol: Integer;      { which cell of the dragged block the mouse holds }
    FReadOnly, FOverflowText, FColSizing, FRowSizing: Boolean;
    FFontSize: Integer;
    FCols, FRows: TGridSpans;
    FLayoutOk: Boolean;
    FTitleW, FTitleH: Integer;
    FDrag: Integer;               { 0 none, 1 selecting, 2 column size, 3 row size, 4 bar v, 5 bar h, 6 column titles, 7 row titles, 8 pointing, 9 fill handle }
    FDragIndex, FDragStart, FDragOrigin: Integer;
    FEditor: TEdit;
    FEditing, FEditOnType: Boolean;
    { Tab along a row and then Enter goes back under where the tabbing began }
    FTabFrom, FTabRow, FTabCol: Integer;
    FMarginW, FMarginH: Integer;      { of the headings, for groups }
    FEditR, FEditC: Integer;
    FTimer: TTimer;
    FOnSelect: TNotifyEvent;
    FOnTitleClick: TGridTitleEvent;
    FOnCellDblClick, FOnEdited: TGridCellEvent;
    FOnCellButton: TGridCellEvent;
    FHintR, FHintC: Integer;
    FOnClear: TNotifyEvent;
    FOnEditState: TNotifyEvent;
    FScrollBars: Boolean;
    FBarWidth: Integer;
    FZoom: Integer;
    FOnZoom: TNotifyEvent;
    FHighlights: array of TGridHighlight;
    FArrows: array of TGridArrow;
    FPointing, FPointDrag: Boolean;
    FPointR, FPointC, FPointAR, FPointAC: Integer;
    FOnQueryPoint: TGridQueryPointEvent;
    FOnPoint: TGridPointEvent;
    FOnEditorKey: TGridEditKeyEvent;
    FOnEditChange: TNotifyEvent;
    FOnSizeBegin: TNotifyEvent;
    FFillHandle: Boolean;
    FFillSrc, FFillDst: TRect;
    FOnFill: TGridFillEvent;
    FLastX, FLastY: Integer;
    FObj: Integer;                    { the selected object, -1 none }
    FObjRect, FObjFrom: TRect;        { while one is dragged: where it is now, and where the drag began }
    FObjHandle: Integer;              { while one is sized: the handle, 0..7 clockwise from the top left }
    FGrabX, FGrabY: Integer;
    FOnObjectSelect: TNotifyEvent;
    FOnObjectDblClick, FOnObjectDelete: TGridObjectEvent;
    FEdgePx, FEdgeTicks: Integer;     { how far past the edge the mouse is (pixels), and how many timer ticks it has stayed there }
    function ColLeft(c: Integer): Integer;
    function RowTop(r: Integer): Integer;
    procedure PlaceAt(x, y: Integer; out r, c, dx, dy: Integer);
    function ObjectAt(X, Y: Integer): Integer;
    function HandleAt(X, Y: Integer): Integer;
    procedure DrawObjects(B: TBGRABitmap);
    procedure DragObject(X, Y: Integer);
    procedure PutObject(const rc: TRect; sized: Boolean);
    function ObjectKey(var Key: Word; Shift: TShiftState): Boolean;
    procedure SetObj(v: Integer);
    function EdgeStep(limit: Integer): Integer;
    procedure EdgeTimer(X, Y: Integer);
    function HandleRect(out rc: TRect): Boolean;
    procedure DrawFill(B: TBGRABitmap);
    procedure FillTarget(r, c: Integer);
    procedure EditorChanged(Sender: TObject);
    function QueryPoint: Boolean;
    procedure FirePoint(final: Boolean);
    function SpanRect(r1, c1, r2, c2: Integer; out rc: TRect): Boolean;
    procedure RefocusEditor(Data: PtrInt);
    function GetEnterMode: Boolean;
    procedure ModelChanged(Sender: TObject);
    procedure SetModel(v: TGridModel);
    procedure SetTop(v: Integer);
    procedure SetLeft(v: Integer);
    procedure SetShowColTitles(v: Boolean);
    procedure SetShowRowTitles(v: Boolean);
    procedure Invalid;
    procedure BuildLayout;
    function FrozenR: Integer;
    function FrozenC: Integer;
    function SplitR: Integer;
    function SplitC: Integer;
    function SplitBar: Integer;
    function OrgX: Integer;                    { where the cells of the pane begin and end }
    function OrgY: Integer;
    function EndX: Integer;
    function EndY: Integer;
    procedure SetPane(v, h: Integer);
    procedure PaneAt(x, y: Integer; out v, h: Integer);
    function OnDivider(x, y: Integer): Integer;       { 0 no, 1 the one between upper and lower, 2 left and right, 3 where they cross }
    procedure DragDivider(x, y: Integer);
    procedure DrawSheet(B: TBGRABitmap; const sel: TRect);
    function GetView: TGridView;
    procedure SetView(const v: TGridView);
    function FitFont(B: TBGRABitmap; r, c: Integer; out txt: string; out wrap: Boolean): Boolean;
    procedure SetZoom(v: Integer);
    function ButtonRect(const rc: TRect): TRect;
    function Z(n: Integer): Integer;            { a size in 96 dpi pixels, scaled to the screen and the zoom }
    function RowH(r: Integer): Integer;
    function ColW(c: Integer): Integer;
    function RowOf(y: Integer): Integer;
    function ColOf(x: Integer): Integer;
    function SpanOf(const a: TGridSpans; i: Integer; out p: TGridSpan): Boolean;
    function BarSpace: Integer;                          { kept free for a bar at the right and the bottom }
    function BarReach: Integer;                          { how far from the edge a click is on a bar }
    function BarV(out trackTop, trackBottom, thumbTop, thumbBottom: Integer): Boolean;
    function OnSelectionEdge(X, Y: Integer): Boolean;
    procedure MoveTarget(r, c: Integer);
    function BarH(out trackLeft, trackRight, thumbLeft, thumbRight: Integer): Boolean;
    procedure Redraw(Sender: TObject; B: TBGRABitmap);
    procedure DrawCell(B: TBGRABitmap; r, c: Integer; const rc: TRect; const sel: TRect; focus: Boolean);
    procedure DrawTitles(B: TBGRABitmap; const sel: TRect);
    procedure DrawBars(B: TBGRABitmap);
    procedure DrawHighlights(B: TBGRABitmap);
    procedure DrawSpark(B: TBGRABitmap; const rc: TRect; const st: TGridCellStyle);
    procedure DrawParts(B: TBGRABitmap; const rc: TRect; const st: TGridCellStyle; ts: TTextStyle; const tcol: TBGRAPixel);
    procedure DrawArrows(B: TBGRABitmap);
    procedure DrawPrompt(B: TBGRABitmap);
    procedure EditorKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure EditorExit(Sender: TObject);
    procedure TimerTick(Sender: TObject);
    procedure Origin(var r, c: Integer);
    procedure MoveActive(r, c: Integer; extend: Boolean);
    procedure FitTop(r: Integer);
    procedure FitLeft(c: Integer);
    function Jump(r, c, dr, dc: Integer): TPoint;
    procedure SetFontSize(v: Integer);
    function GetSelection: TRect;
    procedure NewSelection;
    function InSelection(c1, r1, c2, r2: Integer): Boolean;
  protected
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure DblClick; override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    procedure UTF8KeyPress(var UTF8Key: TUTF8Char); override;
    function DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean; override;
    function DoMouseWheelHorz(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean; override;
    procedure CMWantSpecialKey(var Message: TLMessage); message CM_WANTSPECIALKEY;
    procedure Resize; override;
    procedure DoExit; override;
    procedure MouseLeave; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    { the cell at a place of the control; False outside the cells }
    function CellAt(X, Y: Integer; out r, c: Integer): Boolean;
    { where a cell is drawn (the merged area when it is one); False when it is not in view }
    function CellRect(r, c: Integer; out rc: TRect): Boolean;
    procedure SelectCell(r, c: Integer; extend: Boolean = False);
    procedure AutoFitColumn(c: Integer);
    { widens the column when the figure in the cell does not fit it; never narrows }
    procedure WidenForFigure(r, c: Integer);
    procedure AutoFitRow(r: Integer);
    { what a double click on a border does: that column or row, or when it is one of the selected whole columns or
      rows, all of those }
    procedure AutoFitSelected(columns: Boolean; index: Integer);
    { what a double click on the fill handle does: fills down as far as the column beside goes }
    procedure FillToNeighbour;
    procedure SelectAll;
    { whole columns or rows from a to b; the active cell is in the first row or column, as in other spreadsheets }
    procedure SelectCols(a, b: Integer);
    procedure SelectRows(a, b: Integer);
    procedure ShowCell(r, c: Integer);                 { scrolls it into view }
    { Pointing: while a formula is typed (in the cell editor or in a field of the program) a click or drag on cells, or the arrow keys
      in the editor in enter mode, do not move the selection but report the block (OnPoint, Final when the mouse is let go or after
      each key); OnQueryPoint says whether pointing is on now (the program looks at the text and the caret).  The program puts the
      address into its text.  EndPoint when something else is typed. }
    procedure PointTo(r, c: Integer; extend: Boolean);
    procedure PointMove(dr, dc: Integer; extend: Boolean);
    procedure EndPoint;
    { blocks drawn with a colour round them (the references of the formula being typed) }
    procedure SetHighlights(const h: array of TGridHighlight);
    procedure SetArrows(const a: array of TGridArrow);
    function ArrowCount: Integer;
    property EnterMode: Boolean read GetEnterMode;     { the editor was started by typing: arrows leave it }
    { floating objects (see TGridModel.ObjectCount): the selected one (-1 none), where one is on the control }
    property SelectedObject: Integer read FObj write SetObj;
    function ObjectRect(i: Integer): TRect;
    property OnObjectSelect: TNotifyEvent read FOnObjectSelect write FOnObjectSelect;
    property OnObjectDblClick: TGridObjectEvent read FOnObjectDblClick write FOnObjectDblClick;   { also the Enter key }
    property OnObjectDelete: TGridObjectEvent read FOnObjectDelete write FOnObjectDelete;          { the Delete key }
    { keys, for the program and for tests }
    procedure PressKey(Key: Word; Shift: TShiftState = []);
    procedure Advance(r, c, dr, dc: Integer);
    procedure DrawGroupMark(B: TBGRABitmap; isRow: Boolean; i: Integer; const rc: TRect);
    procedure TypeText(const s: string);
    procedure BeginEdit(const initial: string = ''; replace: Boolean = False);
    procedure CommitEdit;
    procedure CancelEdit;
    property Editing: Boolean read FEditing;
    property Editor: TEdit read FEditor;
    property Model: TGridModel read FModel write SetModel;
    property Row: Integer read FRow;
    property Col: Integer read FCol;
    { the selected block: Left, Top, Right, Bottom as columns and rows (inclusive) }
    property Selection: TRect read GetSelection;
    { every selected area, the one with the cursor last.  AddArea: what is selected now stays when the next cell, row or
      column is picked }
    function AreaCount: Integer;
    function AreaAt(i: Integer): TRect;
    procedure AddArea;
    { splits above and to the left of the current cell (in the middle of the view from its first cell), or takes the split
      away }
    procedure ToggleSplit;
    property View: TGridView read GetView write SetView;
    property TopRow: Integer read FTopRow write SetTop;
    property LeftCol: Integer read FLeftCol write SetLeft;
    property ShowColTitles: Boolean read FShowColTitles write SetShowColTitles;
    property ShowRowTitles: Boolean read FShowRowTitles write SetShowRowTitles;
    property SelectMode: TGridSelectMode read FSelectMode write FSelectMode;
    property ReadOnly: Boolean read FReadOnly write FReadOnly;
    property OverflowText: Boolean read FOverflowText write FOverflowText;       { text runs over empty cells on its right }
    property ColSizing: Boolean read FColSizing write FColSizing;
    property RowSizing: Boolean read FRowSizing write FRowSizing;
    property ScrollBars: Boolean read FScrollBars write FScrollBars;
    { 0: thin bars that lie over the cells.  Else solid bars this wide (96 dpi pixels), the same at every zoom. }
    property ScrollBarWidth: Integer read FBarWidth write FBarWidth;
    property OnZoom: TNotifyEvent read FOnZoom write FOnZoom;       { the zoom changed (also with Ctrl and the wheel) }
    property Zoom: Integer read FZoom write SetZoom;       { percent, 25 to 400: sizes, fonts and the titles follow }
    property FontSize: Integer read FFontSize write SetFontSize;                  { 96 dpi pixels }
    property OnSelect: TNotifyEvent read FOnSelect write FOnSelect;
    property OnTitleClick: TGridTitleEvent read FOnTitleClick write FOnTitleClick;
    { a right click: the clicked cell, row or column is selected first, unless it was inside the selection }
    property OnContext: TGridContextEvent read FOnContext write FOnContext;
    { set, the selection can be dragged by its edge; the program does the moving }
    property OnMove: TGridMoveEvent read FOnMove write FOnMove;
    { the mouse was let go after selecting cells, rows or columns }
    property OnPicked: TNotifyEvent read FOnPicked write FOnPicked;
    property OnCellDblClick: TGridCellEvent read FOnCellDblClick write FOnCellDblClick;
    property OnCellButton: TGridCellEvent read FOnCellButton write FOnCellButton;      { the button of a cell (see TGridModel.CellButton) was clicked }
    property OnEdited: TGridCellEvent read FOnEdited write FOnEdited;
    property OnClear: TNotifyEvent read FOnClear write FOnClear;                  { the Delete key }
    property OnQueryPoint: TGridQueryPointEvent read FOnQueryPoint write FOnQueryPoint;
    property OnPoint: TGridPointEvent read FOnPoint write FOnPoint;
    { the small square at the bottom right of the selection: dragging it down or to the right asks the program to fill (OnFill gets
      the selection and the larger block, which becomes the selection) }
    property FillHandle: Boolean read FFillHandle write FFillHandle default False;
    property OnFill: TGridFillEvent read FOnFill write FOnFill;
    property OnSizeBegin: TNotifyEvent read FOnSizeBegin write FOnSizeBegin;       { a column or row border is grabbed: the program may remember the sizes }
    property OnEditChange: TNotifyEvent read FOnEditChange write FOnEditChange;      { the text in the cell editor changed }
    property OnEditorKey: TGridEditKeyEvent read FOnEditorKey write FOnEditorKey;     { first look at the keys of the cell editor }
    property OnEditState: TNotifyEvent read FOnEditState write FOnEditState;     { the cell editor opened or closed (Editing) }
  end;

function DefaultGridStyle: TGridCellStyle;
function GridColumnLetters(c: Integer): string;
function GridIconShapes(iconSet, icon: Integer): TGridIconShapes;

type
  TGridMeasure = function(const s: string): Double is nested;

{ the text of a figure as it can be shown in the width avail, as measure gives the width of a text }
function GridFitFigure(model: TGridModel; r, c: Integer; const txt: string; avail: Double; measure: TGridMeasure): string;

implementation

function GridIconShapes(iconSet, icon: Integer): TGridIconShapes;
const
  Red = $D9433A;
  Amber = $E8A21A;
  Green = $2F9E57;
  Grey = $777777;
  Pale = $CCCCCC;
  Blue = $3D5A8A;
  Three: array[0..2] of Integer = (Red, Amber, Green);

  procedure Add(color: Integer; const xy: array of Double);
  var
    n, k: Integer;
  begin
    n := Length(Result);
    SetLength(Result, n + 1);
    Result[n].Color := color;
    SetLength(Result[n].Pts, Length(xy) div 2);
    for k := 0 to High(Result[n].Pts) do Result[n].Pts[k] := PointF(xy[2 * k], xy[2 * k + 1]);
  end;

  { a disc, or the part of it from the top round to the given quarter }
  procedure Disc(color: Integer; radius: Double = 0.46; quarters: Integer = 4);
  var
    n, k, steps: Integer;
    ang: Double;
  begin
    n := Length(Result);
    SetLength(Result, n + 1);
    Result[n].Color := color;
    steps := quarters * 4;
    SetLength(Result[n].Pts, steps + Ord(quarters < 4) * 2);
    for k := 0 to steps - Ord(quarters = 4) do
    begin
      ang := k * Pi / 8 - Pi / 2;
      Result[n].Pts[k] := PointF(0.5 + radius * Cos(ang), 0.5 + radius * Sin(ang));
    end;
    if quarters < 4 then Result[n].Pts[steps + 1] := PointF(0.5, 0.5);
  end;

  { an arrow pointing up, turned clockwise by so many degrees }
  procedure Arrow(color, degrees: Integer);
  const
    Up: array[0..13] of Double = (0.5, 0.02, 0.92, 0.46, 0.68, 0.46, 0.68, 0.96, 0.32, 0.96, 0.32, 0.46, 0.08, 0.46);
  var
    n, k: Integer;
    s, c, x, y: Double;
  begin
    n := Length(Result);
    SetLength(Result, n + 1);
    Result[n].Color := color;
    SetLength(Result[n].Pts, 7);
    s := Sin(degrees * Pi / 180);
    c := Cos(degrees * Pi / 180);
    for k := 0 to 6 do
    begin
      x := Up[2 * k] - 0.5;
      y := Up[2 * k + 1] - 0.5;
      Result[n].Pts[k] := PointF(0.5 + x * c - y * s, 0.5 + x * s + y * c);
    end;
  end;

  { cross, exclamation, tick }
  procedure Mark(which, color: Integer; size: Double);
  var
    first, k, p: Integer;
  begin
    first := Length(Result);
    case which of
      0: Add(color, [0.22, 0.08, 0.5, 0.36, 0.78, 0.08, 0.92, 0.22, 0.64, 0.5, 0.92, 0.78, 0.78, 0.92, 0.5, 0.64,
           0.22, 0.92, 0.08, 0.78, 0.36, 0.5, 0.08, 0.22]);
      1: begin
           Add(color, [0.38, 0.05, 0.62, 0.05, 0.58, 0.66, 0.42, 0.66]);
           Add(color, [0.38, 0.76, 0.62, 0.76, 0.62, 0.97, 0.38, 0.97]);
         end;
    else
      Add(color, [0.05, 0.52, 0.2, 0.38, 0.4, 0.58, 0.8, 0.14, 0.95, 0.28, 0.4, 0.88]);
    end;
    for k := first to High(Result) do
      for p := 0 to High(Result[k].Pts) do
        Result[k].Pts[p] := PointF(0.5 + (Result[k].Pts[p].x - 0.5) * size, 0.5 + (Result[k].Pts[p].y - 0.5) * size);
  end;

  { four bars of growing height, the first few filled }
  procedure Bars(filled: Integer);
  var
    k, color: Integer;
    x, top: Double;
  begin
    for k := 0 to 3 do
    begin
      if k < filled then color := Blue else color := Pale;
      x := 0.02 + k * 0.25;
      top := 0.72 - k * 0.22;
      Add(color, [x, top, x + 0.19, top, x + 0.19, 0.96, x, 0.96]);
    end;
  end;

const
  Turns3: array[0..2] of Integer = (180, 90, 0);
  Turns4: array[0..3] of Integer = (180, 135, 45, 0);
  Turns5: array[0..4] of Integer = (180, 135, 90, 45, 0);
  Four: array[0..3] of Integer = (Red, Amber, Amber, Green);
  Five: array[0..4] of Integer = (Red, Amber, Amber, Amber, Green);
  ToBlack: array[0..3] of Integer = ($333333, $999999, $EE9C97, Red);
  Lights4: array[0..3] of Integer = ($333333, Red, Amber, Green);
begin
  Result := nil;
  if (icon < 0) or (icon > 4) then exit;
  if (icon > 3) and not (iconSet in [13..16]) then exit;
  if (icon > 2) and not (iconSet in [8..16]) then exit;
  case iconSet of
    1: Disc(Three[icon]);
    2: begin
         Disc(Three[icon], 0.5);
         Mark(icon, $FFFFFF, 0.62);
       end;
    3: begin
         Add($555555, [0.12, 0.05, 0.24, 0.05, 0.24, 0.97, 0.12, 0.97]);
         Add(Three[icon], [0.24, 0.08, 0.94, 0.3, 0.24, 0.54]);
       end;
    4: Arrow(Grey, Turns3[icon]);
    5: begin
         Disc($333333, 0.5);
         Disc(Three[icon], 0.34);
       end;
    6: case icon of
         0: Add(Red, [0.5, 0.02, 0.98, 0.5, 0.5, 0.98, 0.02, 0.5]);
         1: Add(Amber, [0.5, 0.05, 0.98, 0.92, 0.02, 0.92]);
       else
         Disc(Green);
       end;
    7: Mark(icon, Three[icon], 1);
    8: Arrow(Four[icon], Turns4[icon]);
    9: Arrow(Grey, Turns4[icon]);
    10: Disc(ToBlack[icon]);
    11: Bars(icon + 1);
    12: Disc(Lights4[icon]);
    13: Arrow(Five[icon], Turns5[icon]);
    14: Arrow(Grey, Turns5[icon]);
    15: Bars(icon);
    16: begin
          Disc($555555, 0.48);
          Disc($FFFFFF, 0.38);
          if icon = 4 then Disc($555555, 0.48)
          else if icon > 0 then Disc($555555, 0.48, icon);
        end;
  else
    Arrow(Three[icon], Turns3[icon]);
  end;
end;

procedure TGridModel.BeginPaint;
begin
end;

function DefaultGridStyle: TGridCellStyle;
var
  i: Integer;
begin
  Result.FontName := '';
  Result.FontSize := 0;
  Result.Bold := False;
  Result.Italic := False;
  Result.Underline := False;
  Result.Strike := False;
  Result.FontColor := -1;
  Result.BackColor := -1;
  Result.BarPart := -1;
  Result.BarColor := -1;
  Result.IconSet := 0;
  Result.Icon := -1;
  Result.Parts := nil;
  Result.Spark := nil;
  Result.SparkKind := 0;
  Result.SparkColor := -1;
  Result.SparkMarkColor := -1;
  Result.SparkMarks := [];
  Result.HAlign := ghAuto;
  Result.VAlign := gvMiddle;
  Result.Wrap := False;
  Result.Indent := 0;
  for i := 0 to 3 do
  begin
    Result.Borders[i].Line := glNone;
    Result.Borders[i].Color := -1;
  end;
end;

function GridColumnLetters(c: Integer): string;
begin
  Result := '';
  Inc(c);
  while c > 0 do
  begin
    Result := Chr(65 + (c - 1) mod 26) + Result;
    c := (c - 1) div 26;
  end;
end;

{ $RRGGBB to a colour of the grid }
function PlainTextStyle: TTextStyle;
begin
  FillChar(Result, SizeOf(Result), 0);
  Result.Alignment := taLeftJustify;
  Result.Layout := tlTop;
  Result.SingleLine := True;
  Result.Clipping := True;
end;

function RgbPix(c: Integer): TBGRAPixel;
begin
  Result := BGRA((c shr 16) and $FF, (c shr 8) and $FF, c and $FF);
end;

{ ===================================================================== TGridModel }

constructor TGridModel.Create;
begin
  inherited Create;
  FListeners := TList.Create;
end;

destructor TGridModel.Destroy;
var
  i: Integer;
begin
  for i := 0 to FListeners.Count - 1 do Dispose(PMethod(FListeners[i]));
  FListeners.Free;
  inherited Destroy;
end;

procedure TGridModel.AddListener(Event: TNotifyEvent);
var
  p: PMethod;
begin
  New(p);
  p^ := TMethod(Event);
  FListeners.Add(p);
end;

procedure TGridModel.RemoveListener(Event: TNotifyEvent);
var
  i: Integer;
  m: TMethod;
begin
  m := TMethod(Event);
  for i := FListeners.Count - 1 downto 0 do
    if (PMethod(FListeners[i])^.Code = m.Code) and (PMethod(FListeners[i])^.Data = m.Data) then
    begin
      Dispose(PMethod(FListeners[i]));
      FListeners.Delete(i);
    end;
end;

procedure TGridModel.Changed;
var
  i: Integer;
begin
  for i := 0 to FListeners.Count - 1 do TNotifyEvent(PMethod(FListeners[i])^)(Self);
end;

procedure TGridModel.CellStyle(r, c: Integer; var st: TGridCellStyle);
begin
end;

function TGridModel.CellIsEmpty(r, c: Integer): Boolean;
begin
  Result := CellText(r, c) = '';
end;

function TGridModel.MergeAt(r, c: Integer; out r1, c1, r2, c2: Integer): Boolean;
begin
  r1 := r; c1 := c; r2 := r; c2 := c;
  Result := False;
end;

function TGridModel.CellPrompt(r, c: Integer; out title, text: string): Boolean;
begin
  title := '';
  text := '';
  Result := False;
end;

function TGridModel.CellNote(r, c: Integer): string;
begin
  Result := '';
end;

function TGridModel.CellButton(r, c: Integer): Integer;
begin
  Result := 0;
end;

function TGridModel.ColWidth(c: Integer): Integer;
begin
  Result := 90;
end;

function TGridModel.RowHeight(r: Integer): Integer;
begin
  Result := 24;
end;

function TGridModel.ColTitle(c: Integer): string;
begin
  Result := GridColumnLetters(c);
end;

function TGridModel.ShowLines: Boolean;
begin
  Result := True;
end;

function TGridModel.Grouped(isRow: Boolean): Boolean;
begin
  Result := False;
end;

function TGridModel.GroupMark(isRow: Boolean; i: Integer; out mark: Integer): Integer;
begin
  mark := 0;
  Result := 0;
end;

procedure TGridModel.ToggleGroup(isRow: Boolean; i: Integer);
begin
end;

function TGridModel.RowTitle(r: Integer): string;
begin
  Result := IntToStr(r + 1);
end;

function TGridModel.FrozenRows: Integer;
begin
  Result := 0;
end;

function TGridModel.FrozenCols: Integer;
begin
  Result := 0;
end;

function TGridModel.SplitRows: Integer;
begin
  Result := 0;
end;

function TGridModel.SplitCols: Integer;
begin
  Result := 0;
end;

procedure TGridModel.SetSplit(rows, cols: Integer);
begin
end;

function TGridModel.ObjectClick(i: Integer): Boolean;
begin
  Result := False;
end;

function TGridModel.ObjectCount: Integer;
begin
  Result := 0;
end;

procedure TGridModel.ObjectPlace(i: Integer; out r, c, dx, dy, w, h: Integer);
begin
  r := 0; c := 0; dx := 0; dy := 0; w := 0; h := 0;
end;

procedure TGridModel.SetObjectPlace(i, r, c, dx, dy, w, h: Integer);
begin
end;

procedure TGridModel.DrawObject(i: Integer; B: TBGRABitmap; const rc: TRect; scale: Double);
begin
end;

procedure TGridModel.UsedExtent(out lastRow, lastCol: Integer);
begin
  lastRow := RowCount - 1;
  lastCol := ColCount - 1;
end;

function TGridModel.CanEdit(r, c: Integer): Boolean;
begin
  Result := False;
end;

function TGridModel.CellIsFigure(r, c: Integer): Boolean;
begin
  Result := False;
end;

function TGridModel.CellShorter(r, c, step: Integer): string;
begin
  Result := '';
end;

function GridFitFigure(model: TGridModel; r, c: Integer; const txt: string; avail: Double; measure: TGridMeasure): string;
var
  step, n: Integer;
begin
  Result := txt;
  step := 0;
  while (Result <> '') and (measure(Result) > avail) do
  begin
    Inc(step);
    Result := model.CellShorter(r, c, step);
  end;
  if Result <> '' then exit;
  n := 1;
  while (n < 500) and (measure(StringOfChar('#', n + 1)) <= avail) do Inc(n);
  Result := StringOfChar('#', n);
end;

function TGridModel.EditText(r, c: Integer): string;
begin
  Result := CellText(r, c);
end;

function TGridModel.SetCellText(r, c: Integer; const text: string): Boolean;
begin
  Result := False;
end;

procedure TGridModel.SetColWidth(c, w: Integer);
begin
end;

procedure TGridModel.SetRowHeight(r, h: Integer);
begin
end;

{ ===================================================================== TFlatGrid }

constructor TFlatGrid.Create(AOwner: TComponent);
begin
  FObj := -1;
  inherited Create(AOwner);
  FHintR := -1;
  FHintC := -1;
  FShowColTitles := True;
  FShowRowTitles := True;
  FColSizing := True;
  FRowSizing := True;
  FOverflowText := True;
  FScrollBars := True;
  FZoom := 100;
  FFontSize := 14;
  FAnchorR := 0;
  FAnchorC := 0;
  TabStop := True;
  OnRedraw := @Redraw;
  FEditor := TEdit.Create(Self);
  FEditor.Parent := Self;
  FEditor.Visible := False;
  FEditor.BorderStyle := bsNone;
  FEditor.OnKeyDown := @EditorKeyDown;
  FEditor.OnExit := @EditorExit;
  FEditor.OnChange := @EditorChanged;
  FTimer := TTimer.Create(Self);
  FTimer.Enabled := False;
  FTimer.Interval := 60;
  FTimer.OnTimer := @TimerTick;
end;

destructor TFlatGrid.Destroy;
begin
  if FModel <> nil then FModel.RemoveListener(@ModelChanged);
  inherited Destroy;
end;

function TFlatGrid.Z(n: Integer): Integer;
begin
  if FZoom = 100 then Result := S_(n) else Result := Round(S_(n) * FZoom / 100);
end;

procedure TFlatGrid.SetZoom(v: Integer);
begin
  v := Max(25, Min(400, v));
  if v = FZoom then Exit;
  FZoom := v;
  if FEditing then CommitEdit;
  Invalid;
  if Assigned(FOnSelect) then FOnSelect(Self);
  if Assigned(FOnZoom) then FOnZoom(Self);
end;

procedure TFlatGrid.Invalid;
begin
  FLayoutOk := False;
  DiscardBitmap;
end;

procedure TFlatGrid.ModelChanged(Sender: TObject);
begin
  if FEditing then CancelEdit;
  if FModel <> nil then
  begin
    FRow := Max(0, Min(FRow, FModel.RowCount - 1));
    FCol := Max(0, Min(FCol, FModel.ColCount - 1));
    FTopRow := Max(FrozenR, Min(FTopRow, Max(FrozenR, FModel.RowCount - 1)));
    FLeftCol := Max(FrozenC, Min(FLeftCol, Max(FrozenC, FModel.ColCount - 1)));
    if FObj >= FModel.ObjectCount then FObj := -1;
  end;
  Invalid;
end;

procedure TFlatGrid.SetModel(v: TGridModel);
begin
  if FModel = v then Exit;
  if FModel <> nil then FModel.RemoveListener(@ModelChanged);
  FModel := v;
  FObj := -1;
  if FModel <> nil then FModel.AddListener(@ModelChanged);
  FRow := 0; FCol := 0; FAnchorR := 0; FAnchorC := 0;
  SetLength(FAreas, 0); FKeepAreas := False;
  FTopRow := FrozenR; FLeftCol := FrozenC;
  { a split view starts with the second pane carrying on where the first one ends }
  FPaneV := 0; FPaneH := 0;
  FOtherTop := SplitR; FOtherLeft := SplitC;
  Invalid;
end;

procedure TFlatGrid.SetFontSize(v: Integer);
begin
  FFontSize := Max(6, v);
  Invalid;
end;

procedure TFlatGrid.SetShowColTitles(v: Boolean);
begin
  FShowColTitles := v;
  Invalid;
end;

procedure TFlatGrid.SetShowRowTitles(v: Boolean);
begin
  FShowRowTitles := v;
  Invalid;
end;

function TFlatGrid.FrozenR: Integer;
begin
  if FModel = nil then Result := 0 else Result := Max(0, Min(FModel.FrozenRows, FModel.RowCount));
end;

function TFlatGrid.FrozenC: Integer;
begin
  if FModel = nil then Result := 0 else Result := Max(0, Min(FModel.FrozenCols, FModel.ColCount));
end;

function TFlatGrid.SplitR: Integer;
begin
  if (FModel = nil) or (FrozenR > 0) or (FrozenC > 0) then Result := 0
  else Result := Max(0, Min(FModel.SplitRows, FModel.RowCount - 1));
end;

function TFlatGrid.SplitC: Integer;
begin
  if (FModel = nil) or (FrozenR > 0) or (FrozenC > 0) then Result := 0
  else Result := Max(0, Min(FModel.SplitCols, FModel.ColCount - 1));
end;

function TFlatGrid.SplitBar: Integer;
begin
  Result := Max(4, Z(5));
end;

function TFlatGrid.OrgX: Integer;
begin
  Result := FTitleW;
  if (FSplitW > 0) and (FPaneH = 1) then Inc(Result, FSplitW + SplitBar);
end;

function TFlatGrid.OrgY: Integer;
begin
  Result := FTitleH;
  if (FSplitH > 0) and (FPaneV = 1) then Inc(Result, FSplitH + SplitBar);
end;

function TFlatGrid.EndX: Integer;
begin
  if (FSplitW > 0) and (FPaneH = 0) then Result := FTitleW + FSplitW else Result := Width;
end;

function TFlatGrid.EndY: Integer;
begin
  if (FSplitH > 0) and (FPaneV = 0) then Result := FTitleH + FSplitH else Result := Height;
end;

procedure TFlatGrid.SetPane(v, h: Integer);
var
  t: Integer;
begin
  BuildLayout;
  if FSplitH = 0 then v := 0;
  if FSplitW = 0 then h := 0;
  if v <> FPaneV then
  begin
    t := FTopRow; FTopRow := FOtherTop; FOtherTop := t;
    FPaneV := v;
    FRows := FPaneRows[v];
  end;
  if h <> FPaneH then
  begin
    t := FLeftCol; FLeftCol := FOtherLeft; FOtherLeft := t;
    FPaneH := h;
    FCols := FPaneCols[h];
  end;
end;

procedure TFlatGrid.PaneAt(x, y: Integer; out v, h: Integer);
begin
  BuildLayout;
  v := FPaneV;
  h := FPaneH;
  if (FSplitH > 0) and (y >= FTitleH) then v := Ord(y >= FTitleH + FSplitH);
  if (FSplitW > 0) and (x >= FTitleW) then h := Ord(x >= FTitleW + FSplitW);
end;

function TFlatGrid.OnDivider(x, y: Integer): Integer;
begin
  BuildLayout;
  Result := 0;
  if (FSplitH > 0) and (y >= FTitleH + FSplitH - 1) and (y <= FTitleH + FSplitH + SplitBar) and (x < Width - BarReach) then
    Result := 1;
  if (FSplitW > 0) and (x >= FTitleW + FSplitW - 1) and (x <= FTitleW + FSplitW + SplitBar) and (y < Height - BarReach) then
    Inc(Result, 2);
end;

{ the divider follows the mouse from row border to row border; dragged to the headings it takes that split away }
procedure TFlatGrid.DragDivider(x, y: Integer);
var
  rows, cols, at, want: Integer;
begin
  rows := FModel.SplitRows;
  cols := FModel.SplitCols;
  if FDrag in [13, 15] then
  begin
    want := y - FTitleH;
    rows := 0; at := 0;
    while (rows < FModel.RowCount - 1) and (at + RowH(rows) div 2 < want) and (at < Height - FTitleH - Z(60)) do
    begin Inc(at, RowH(rows)); Inc(rows); end;
  end;
  if FDrag in [14, 15] then
  begin
    want := x - FTitleW;
    cols := 0; at := 0;
    while (cols < FModel.ColCount - 1) and (at + ColW(cols) div 2 < want) and (at < Width - FTitleW - Z(100)) do
    begin Inc(at, ColW(cols)); Inc(cols); end;
  end;
  if (rows <> FModel.SplitRows) or (cols <> FModel.SplitCols) then
  begin
    FModel.SetSplit(rows, cols);
    Invalid;
  end;
end;

procedure TFlatGrid.ToggleSplit;
var
  r, c, rows, cols, k: Integer;
begin
  if FModel = nil then Exit;
  BuildLayout;
  if (FModel.SplitRows > 0) or (FModel.SplitCols > 0) then
  begin
    { the view stays where the upper left pane was }
    SetPane(0, 0);
    FModel.SetSplit(0, 0);
    Invalid;
    Exit;
  end;
  r := Max(0, FRow - FTopRow);
  c := Max(0, FCol - FLeftCol);
  if (r = 0) and (c = 0) then
  begin
    r := Max(1, Length(FRows) div 2);
    c := Max(1, Length(FCols) div 2);
  end;
  { the pane holds as many rows and columns as lie above and left of the cell }
  rows := r;
  cols := c;
  FModel.SetSplit(rows, cols);
  FOtherTop := FTopRow;
  FOtherLeft := FLeftCol;
  FPaneV := Ord(rows > 0);
  FPaneH := Ord(cols > 0);
  if rows > 0 then begin k := FTopRow + rows; FTopRow := Min(k, FModel.RowCount - 1); end;
  if cols > 0 then begin k := FLeftCol + cols; FLeftCol := Min(k, FModel.ColCount - 1); end;
  Invalid;
end;

function TFlatGrid.GetView: TGridView;
begin
  Result.TopRow := FTopRow;
  Result.LeftCol := FLeftCol;
  Result.OtherTop := FOtherTop;
  Result.OtherLeft := FOtherLeft;
  Result.PaneV := FPaneV;
  Result.PaneH := FPaneH;
end;

procedure TFlatGrid.SetView(const v: TGridView);
begin
  FTopRow := Max(0, v.TopRow);
  FLeftCol := Max(0, v.LeftCol);
  FOtherTop := Max(0, v.OtherTop);
  FOtherLeft := Max(0, v.OtherLeft);
  FPaneV := v.PaneV and 1;
  FPaneH := v.PaneH and 1;
  Invalid;
end;

function TFlatGrid.RowH(r: Integer): Integer;
begin
  if FModel.RowHeight(r) <= 0 then Result := 0       { hidden }
  else Result := Max(Z(6), Z(FModel.RowHeight(r)));
end;

function TFlatGrid.ColW(c: Integer): Integer;
begin
  if FModel.ColWidth(c) <= 0 then Result := 0
  else Result := Max(Z(6), Z(FModel.ColWidth(c)));
end;

procedure TFlatGrid.SetTop(v: Integer);
begin
  if FModel = nil then Exit;
  v := Max(FrozenR, Min(v, Max(FrozenR, FModel.RowCount - 1)));
  if v <> FTopRow then begin FTopRow := v; Invalid; end;
end;

procedure TFlatGrid.SetLeft(v: Integer);
begin
  if FModel = nil then Exit;
  v := Max(FrozenC, Min(v, Max(FrozenC, FModel.ColCount - 1)));
  if v <> FLeftCol then begin FLeftCol := v; Invalid; end;
end;

procedure TFlatGrid.BuildLayout;
var
  stopX, stopY: Integer;
  i, x, y, n, fr, fc, digits, sr, sc, p: Integer;
  bmp: TBGRABitmap;

  procedure AddCol(c: Integer);
  begin
    if Length(FCols) <= n then SetLength(FCols, n + 16);
    FCols[n].Index := c; FCols[n].Pos := x; FCols[n].Size := Min(ColW(c), stopX - x);
    Inc(x, FCols[n].Size); Inc(n);
  end;

  procedure AddRow(r: Integer);
  begin
    if Length(FRows) <= n then SetLength(FRows, n + 16);
    FRows[n].Index := r; FRows[n].Pos := y; FRows[n].Size := Min(RowH(r), stopY - y);
    Inc(y, FRows[n].Size); Inc(n);
  end;

begin
  if FLayoutOk then Exit;
  FLayoutOk := True;
  SetLength(FCols, 0);
  SetLength(FRows, 0);
  for i := 0 to 1 do begin FPaneRows[i] := nil; FPaneCols[i] := nil; end;
  FAllRows := nil;
  FAllCols := nil;
  FSplitH := 0;
  FSplitW := 0;
  FTitleW := 0;
  FTitleH := 0;
  if FModel = nil then Exit;
  if FShowColTitles then FTitleH := Z(FFontSize + 10);
  if FShowRowTitles then
  begin
    digits := Length(IntToStr(FModel.RowCount));
    bmp := nil;
    FTitleW := Z(14 + FFontSize * Max(2, digits) * 6 div 10 + 6);
    if FModel.RowTitle(Max(0, FModel.RowCount - 1)) <> IntToStr(FModel.RowCount) then
      FTitleW := Max(FTitleW, Z(14 + FFontSize * Length(FModel.RowTitle(Max(0, FModel.RowCount - 1))) * 6 div 10));
  end;
  FMarginW := 0;
  FMarginH := 0;
  if FShowRowTitles and FModel.Grouped(True) then FMarginW := Z(14);
  if FShowColTitles and FModel.Grouped(False) then FMarginH := Z(14);
  Inc(FTitleW, FMarginW);
  Inc(FTitleH, FMarginH);
  fr := FrozenR;
  fc := FrozenC;
  { the size of the upper and left pane: that of the first rows and columns, wherever the pane is scrolled to }
  sr := SplitR;
  sc := SplitC;
  for i := 0 to sr - 1 do if FSplitH < Height then Inc(FSplitH, RowH(i));
  for i := 0 to sc - 1 do if FSplitW < Width then Inc(FSplitW, ColW(i));
  if sr > 0 then FSplitH := Max(Z(6), Min(FSplitH, Height - FTitleH - Z(60)));
  if sc > 0 then FSplitW := Max(Z(6), Min(FSplitW, Width - FTitleW - Z(100)));
  if FSplitH = 0 then FPaneV := 0;
  if FSplitW = 0 then FPaneH := 0;

  for p := 0 to Ord(FSplitW > 0) do
  begin
    FCols := nil;
    n := 0;
    x := FTitleW;
    if p = 1 then x := FTitleW + FSplitW + SplitBar;
    stopX := MaxInt div 2;
    if (FSplitW > 0) and (p = 0) then stopX := FTitleW + FSplitW;
    if p = 0 then for i := 0 to fc - 1 do begin if x >= Width then Break; AddCol(i); end;
    if p = FPaneH then i := Max(FLeftCol, fc) else i := Max(FOtherLeft, 0);
    while (i < FModel.ColCount) and (x < Min(stopX, Width)) do begin AddCol(i); Inc(i); end;
    SetLength(FCols, n);
    FPaneCols[p] := FCols;
  end;
  for p := 0 to Ord(FSplitH > 0) do
  begin
    FRows := nil;
    n := 0;
    y := FTitleH;
    if p = 1 then y := FTitleH + FSplitH + SplitBar;
    stopY := MaxInt div 2;
    if (FSplitH > 0) and (p = 0) then stopY := FTitleH + FSplitH;
    if p = 0 then for i := 0 to fr - 1 do begin if y >= Height then Break; AddRow(i); end;
    if p = FPaneV then i := Max(FTopRow, fr) else i := Max(FOtherTop, 0);
    while (i < FModel.RowCount) and (y < Min(stopY, Height)) do begin AddRow(i); Inc(i); end;
    SetLength(FRows, n);
    FPaneRows[p] := FRows;
  end;
  FCols := FPaneCols[FPaneH];
  FRows := FPaneRows[FPaneV];
  FAllCols := Concat(FPaneCols[0], FPaneCols[1]);
  FAllRows := Concat(FPaneRows[0], FPaneRows[1]);
end;

function TFlatGrid.SpanOf(const a: TGridSpans; i: Integer; out p: TGridSpan): Boolean;
var
  k: Integer;
begin
  for k := 0 to High(a) do
    if a[k].Index = i then begin p := a[k]; Exit(True); end;
  Result := False;
end;

function TFlatGrid.CellAt(X, Y: Integer; out r, c: Integer): Boolean;
var
  k: Integer;
begin
  r := -1; c := -1;
  if FModel = nil then Exit(False);
  BuildLayout;
  for k := 0 to High(FAllCols) do
    if (X >= FAllCols[k].Pos) and (X < FAllCols[k].Pos + FAllCols[k].Size) then c := FAllCols[k].Index;
  for k := 0 to High(FAllRows) do
    if (Y >= FAllRows[k].Pos) and (Y < FAllRows[k].Pos + FAllRows[k].Size) then r := FAllRows[k].Index;
  Result := (r >= 0) and (c >= 0);
end;

function TFlatGrid.RowOf(y: Integer): Integer;
var
  k: Integer;
begin
  Result := -1;
  BuildLayout;
  for k := 0 to High(FAllRows) do
    if (y >= FAllRows[k].Pos) and (y < FAllRows[k].Pos + FAllRows[k].Size) then Result := FAllRows[k].Index;
end;

function TFlatGrid.ColOf(x: Integer): Integer;
var
  k: Integer;
begin
  Result := -1;
  BuildLayout;
  for k := 0 to High(FAllCols) do
    if (x >= FAllCols[k].Pos) and (x < FAllCols[k].Pos + FAllCols[k].Size) then Result := FAllCols[k].Index;
end;

function TFlatGrid.SpanRect(r1, c1, r2, c2: Integer; out rc: TRect): Boolean;
var
  k: Integer;
begin
  Result := False;
  if FModel = nil then Exit;
  BuildLayout;
  rc := Rect(MaxInt, MaxInt, -1, -1);
  for k := 0 to High(FCols) do
    if (FCols[k].Index >= c1) and (FCols[k].Index <= c2) then
    begin
      rc.Left := Min(rc.Left, FCols[k].Pos);
      rc.Right := Max(rc.Right, FCols[k].Pos + FCols[k].Size);
    end;
  for k := 0 to High(FRows) do
    if (FRows[k].Index >= r1) and (FRows[k].Index <= r2) then
    begin
      rc.Top := Min(rc.Top, FRows[k].Pos);
      rc.Bottom := Max(rc.Bottom, FRows[k].Pos + FRows[k].Size);
    end;
  Result := (rc.Right >= 0) and (rc.Bottom >= 0) and (rc.Left <> MaxInt) and (rc.Top <> MaxInt);
end;

function TFlatGrid.CellRect(r, c: Integer; out rc: TRect): Boolean;
var
  r1, c1, r2, c2: Integer;
begin
  Result := False;
  if FModel = nil then Exit;
  if not FModel.MergeAt(r, c, r1, c1, r2, c2) then begin r1 := r; c1 := c; r2 := r; c2 := c; end;
  Result := SpanRect(r1, c1, r2, c2, rc);
end;

function TFlatGrid.AreaCount: Integer;
begin
  Result := Length(FAreas) + 1;
end;

function TFlatGrid.AreaAt(i: Integer): TRect;
begin
  if (i >= 0) and (i < Length(FAreas)) then Result := FAreas[i] else Result := Selection;
end;

procedure TFlatGrid.AddArea;
begin
  if (FModel = nil) or (FSelectMode <> gsCells) then Exit;
  SetLength(FAreas, Length(FAreas) + 1);
  FAreas[High(FAreas)] := Selection;
  FKeepAreas := True;
end;

{ a new selection is starting: the other areas go, unless it is being added to them }
procedure TFlatGrid.NewSelection;
begin
  if FKeepAreas then FKeepAreas := False else SetLength(FAreas, 0);
end;

{ whether any part of the block is in any selected area }
function TFlatGrid.InSelection(c1, r1, c2, r2: Integer): Boolean;
var
  i: Integer;
  a: TRect;
begin
  Result := False;
  for i := 0 to AreaCount - 1 do
  begin
    a := AreaAt(i);
    if (c2 >= a.Left) and (c1 <= a.Right) and (r2 >= a.Top) and (r1 <= a.Bottom) then Exit(True);
  end;
end;

function TFlatGrid.GetSelection: TRect;
begin
  if FSelectMode = gsRows then
  begin
    Result := Rect(0, Min(FRow, FAnchorR), Max(0, FModel.ColCount - 1), Max(FRow, FAnchorR));
    Exit;
  end;
  Result := Rect(Min(FCol, FAnchorC), Min(FRow, FAnchorR), Max(FCol, FAnchorC), Max(FRow, FAnchorR));
end;

{ ---- drawing ---- }

procedure TFlatGrid.DrawSheet(B: TBGRABitmap; const sel: TRect);
var
  k, m, r, c, r1, c1, r2, c2: Integer;
  rc: TRect;
  done: array of Int64;
  nd, key: Int64;
  seen: Boolean;
  i: Integer;
  pass: Integer;
begin
  SetLength(done, 0);
  nd := 0;
  for pass := 0 to 1 do                 { the cells, then the selection and the grid on top of them }
  begin
    if pass = 1 then Break;
    for k := 0 to High(FRows) do
      for m := 0 to High(FCols) do
      begin
        r := FRows[k].Index;
        c := FCols[m].Index;
        if FModel.MergeAt(r, c, r1, c1, r2, c2) then
        begin
          key := (Int64(r1) shl 32) or c1;
          seen := False;
          for i := 0 to nd - 1 do if done[i] = key then begin seen := True; Break; end;
          if seen then Continue;
          if nd >= Length(done) then SetLength(done, nd + 16);
          done[nd] := key;
          Inc(nd);
          if not CellRect(r1, c1, rc) then Continue;
          DrawCell(B, r1, c1, rc, sel, (r1 = FRow) and (c1 = FCol));
        end
        else
          DrawCell(B, r, c, Rect(FCols[m].Pos, FRows[k].Pos, FCols[m].Pos + FCols[m].Size, FRows[k].Pos + FRows[k].Size), sel,
            (r = FRow) and (c = FCol));
      end;
  end;
end;

procedure TFlatGrid.Redraw(Sender: TObject; B: TBGRABitmap);
var
  sel, whole: TRect;
  v, h, wasV, wasH, x, y: Integer;
begin
  B.Fill(Pix(Theme.Bg));
  B.FontQuality := fqFineAntialiasing;
  B.FontName := Theme.SansName;
  if FModel = nil then Exit;
  FModel.BeginPaint;
  BuildLayout;
  sel := Selection;
  wasV := FPaneV;
  wasH := FPaneH;
  whole := B.ClipRect;
  { each pane draws what it shows, the one worked in last }
  for v := Ord(FSplitH > 0) downto 0 do
    for h := Ord(FSplitW > 0) downto 0 do
    begin
      SetPane(v xor (wasV and Ord(FSplitH > 0)), h xor (wasH and Ord(FSplitW > 0)));
      if (FSplitH > 0) or (FSplitW > 0) then B.ClipRect := Rect(OrgX, OrgY, EndX, EndY);
      DrawSheet(B, sel);
      DrawHighlights(B);
      DrawArrows(B);
      DrawFill(B);
      DrawObjects(B);
    end;
  SetPane(wasV, wasH);
  B.ClipRect := whole;
  { the lines between the frozen part and the rest }
  if (FrozenC > 0) and (FrozenC < Length(FCols)) then
    B.DrawLineAntialias(FCols[FrozenC].Pos, FTitleH, FCols[FrozenC].Pos, Height, Pix(Theme.Muted), 1);
  if (FrozenR > 0) and (FrozenR < Length(FRows)) then
    B.DrawLineAntialias(FTitleW, FRows[FrozenR].Pos, Width, FRows[FrozenR].Pos, Pix(Theme.Muted), 1);
  DrawTitles(B, sel);
  { the dividers of a split view }
  if FSplitH > 0 then
  begin
    y := FTitleH + FSplitH;
    B.FillRect(0, y, Width, y + SplitBar, Pix(Theme.Panel), dmSet);
    B.FillRect(0, y, Width, y + 1, Pix(Theme.Muted), dmSet);
    B.FillRect(0, y + SplitBar - 1, Width, y + SplitBar, Pix(Theme.Muted), dmSet);
  end;
  if FSplitW > 0 then
  begin
    x := FTitleW + FSplitW;
    B.FillRect(x, 0, x + SplitBar, Height, Pix(Theme.Panel), dmSet);
    B.FillRect(x, 0, x + 1, Height, Pix(Theme.Muted), dmSet);
    B.FillRect(x + SplitBar - 1, 0, x + SplitBar, Height, Pix(Theme.Muted), dmSet);
  end;
  DrawPrompt(B);
  DrawBars(B);
end;

procedure TFlatGrid.DrawCell(B: TBGRABitmap; r, c: Integer; const rc: TRect; const sel: TRect; focus: Boolean);
var
  figure: Boolean;
  st: TGridCellStyle;
  txt: string;
  ts: TTextStyle;
  tr, clip: TRect;
  tcol: TBGRAPixel;
  fs: TFontStyles;
  inSel: Boolean;
  tw, nc, k, x: Integer;
  r1, c1, r2, c2: Integer;
  shapes: TGridIconShapes;
  pts: array of TPointF;
  s, p, iconW: Integer;
  a, b2: TBGRAPixel;

  function Wide(const s: string): Double;
  begin
    Result := B.TextSize(s).cx;
  end;

  procedure Side(i: Integer);
  var
    cc: TBGRAPixel;
    w: Integer;
  begin
    if st.Borders[i].Line = glNone then Exit;
    if st.Borders[i].Color >= 0 then cc := RgbPix(st.Borders[i].Color) else cc := Pix(Theme.Text);
    case st.Borders[i].Line of
      glMedium: w := Max(2, Z(2));
      glThick, glDouble: w := Max(3, Z(3));
    else
      w := Max(1, Z(1));
    end;
    case i of
      0: B.FillRect(rc.Left, rc.Top, rc.Left + w, rc.Bottom, cc, dmSet);
      1: B.FillRect(rc.Right - w, rc.Top, rc.Right, rc.Bottom, cc, dmSet);
      2: B.FillRect(rc.Left, rc.Top, rc.Right, rc.Top + w, cc, dmSet);
      3: B.FillRect(rc.Left, rc.Bottom - w, rc.Right, rc.Bottom, cc, dmSet);
    end;
  end;

begin
  st := DefaultGridStyle;
  FModel.CellStyle(r, c, st);
  inSel := (c >= sel.Left) and (c <= sel.Right) and (r >= sel.Top) and (r <= sel.Bottom);
  if Length(FAreas) > 0 then inSel := InSelection(c, r, c, r);
  { the merged area counts as selected when its cell is }
  if FModel.MergeAt(r, c, r1, c1, r2, c2) then
    begin
    inSel := not ((c2 < sel.Left) or (c1 > sel.Right) or (r2 < sel.Top) or (r1 > sel.Bottom));
    if Length(FAreas) > 0 then inSel := InSelection(c1, r1, c2, r2);
  end;
  if st.BackColor >= 0 then B.FillRect(rc.Left, rc.Top, rc.Right, rc.Bottom, RgbPix(st.BackColor), dmSet)
  else B.FillRect(rc.Left, rc.Top, rc.Right, rc.Bottom, Pix(Theme.Bg), dmSet);
  { the grid lines }
  if FModel.ShowLines then
  begin
    B.FillRect(rc.Left, rc.Bottom - 1, rc.Right, rc.Bottom, Pix(Theme.Line), dmSet);
    B.FillRect(rc.Right - 1, rc.Top, rc.Right, rc.Bottom, Pix(Theme.Line), dmSet);
  end;
  if st.BarPart >= 0 then
  begin
    a := RgbPix(st.BarColor);
    a.alpha := 120;
    B.FillRect(rc.Left + Z(2), rc.Top + Z(2), rc.Left + Z(2) + Round((rc.Right - rc.Left - Z(5)) * st.BarPart), rc.Bottom - Z(3),
      a, dmDrawWithTransparency);
  end;
  if st.Spark <> nil then DrawSpark(B, rc, st);
  iconW := 0;
  if st.Icon >= 0 then
  begin
    iconW := Max(4, Min(Z(12), rc.Bottom - rc.Top - Z(5)));
    shapes := GridIconShapes(st.IconSet, st.Icon);
    for s := 0 to High(shapes) do
    begin
      SetLength(pts, Length(shapes[s].Pts));
      for p := 0 to High(pts) do
        pts[p] := PointF(rc.Left + Z(4) + shapes[s].Pts[p].x * iconW, (rc.Top + rc.Bottom - iconW) / 2 + shapes[s].Pts[p].y * iconW);
      B.FillPolyAntialias(pts, RgbPix(shapes[s].Color));
    end;
    Inc(iconW, Z(4));
  end;
  txt := FModel.CellText(r, c);
  if txt <> '' then
  begin
    if st.FontColor >= 0 then tcol := RgbPix(st.FontColor) else tcol := Pix(Theme.Text);
    fs := [];
    if st.Bold then Include(fs, fsBold);
    if st.Italic then Include(fs, fsItalic);
    if st.Underline then Include(fs, fsUnderline);
    if st.Strike then Include(fs, fsStrikeOut);
    B.FontStyle := fs;
    if st.FontName <> '' then B.FontName := st.FontName else B.FontName := Theme.SansName;
    if st.FontSize > 0 then B.FontHeight := Max(6, Z(Round(st.FontSize * 96 / 72))) else B.FontHeight := Z(FFontSize);
    ts := PlainTextStyle;
    ts.Clipping := True;
    ts.SingleLine := not st.Wrap;
    ts.Wordbreak := st.Wrap;
    ts.Opaque := False;
    case st.VAlign of
      gvTop: ts.Layout := tlTop;
      gvBottom: ts.Layout := tlBottom;
    else
      ts.Layout := tlCenter;
    end;
    case st.HAlign of
      ghCenter: ts.Alignment := taCenter;
      ghRight: ts.Alignment := taRightJustify;
    else
      ts.Alignment := taLeftJustify;
    end;
    tr := Rect(rc.Left + Z(4) + Z(st.Indent) + iconW, rc.Top + Z(1), rc.Right - Z(4), rc.Bottom - Z(1));
    if FModel.CellButton(r, c) > 0 then tr.Right := Min(tr.Right, ButtonRect(rc).Left - Z(2));
    figure := FModel.CellIsFigure(r, c);
    if figure then
    begin
      ts.SingleLine := True;
      ts.Wordbreak := False;
      { the margins are given up before the figure is }
      if B.TextSize(txt).cx > tr.Right - tr.Left then
      begin
        tr.Left := Max(rc.Left + Z(1), tr.Left - Z(3));
        tr.Right := Min(rc.Right - Z(1), tr.Right + Z(3));
        txt := GridFitFigure(FModel, r, c, txt, tr.Right - tr.Left, @Wide);
      end;
    end;
    { text that is wider than its cell runs over the empty cells on its right }
    if FOverflowText and (not figure) and (not st.Wrap) and (ts.Alignment = taLeftJustify) and (not FModel.MergeAt(r, c, r1, c1, r2, c2)) then
    begin
      tw := B.TextSize(txt).cx + Z(8);
      if tw > rc.Right - rc.Left then
      begin
        nc := c + 1;
        x := tr.Right;
        while (x < Width) and (nc < FModel.ColCount) and (x < tr.Left + tw) and FModel.CellIsEmpty(r, nc) do
        begin
          Inc(x, ColW(nc));
          Inc(nc);
        end;
        tr.Right := Min(x, Width) - Z(2);
      end;
    end;
    clip := tr;
    if (st.Parts <> nil) and (not st.Wrap) and (not figure) then DrawParts(B, clip, st, ts, tcol)
    else B.TextRect(clip, clip.Left, clip.Top, txt, ts, tcol);
  end;
  for k := 0 to 3 do Side(k);
  if FModel.CellNote(r, c) <> '' then
    B.FillPolyAntialias([PointF(rc.Right - Z(7), rc.Top + 1), PointF(rc.Right - 1, rc.Top + 1), PointF(rc.Right - 1, rc.Top + Z(7))], BGRA(210, 50, 50));
  k := FModel.CellButton(r, c);
  if k > 0 then
  begin
    tr := ButtonRect(rc);
    if k = 2 then a := Pix(Theme.Accent) else a := Pix(Theme.Muted);
    b2 := Pix(Theme.Panel);
    B.FillRect(tr.Left, tr.Top, tr.Right, tr.Bottom, b2, dmSet);
    B.RectangleAntialias(tr.Left + 0.5, tr.Top + 0.5, tr.Right - 0.5, tr.Bottom - 0.5, a, 1);
    B.FillPolyAntialias([PointF((tr.Left + tr.Right) / 2 - Z(4), (tr.Top + tr.Bottom) / 2 - Z(2)),
      PointF((tr.Left + tr.Right) / 2 + Z(4), (tr.Top + tr.Bottom) / 2 - Z(2)),
      PointF((tr.Left + tr.Right) / 2, (tr.Top + tr.Bottom) / 2 + Z(3))], a);
  end;
  if inSel then
  begin
    a := Pix(Theme.Accent);
    a.alpha := 46;
    B.FillRect(rc.Left, rc.Top, rc.Right, rc.Bottom, a, dmDrawWithTransparency);
  end;
  if focus then
  begin
    b2 := Pix(Theme.Accent);
    B.Rectangle(rc.Left, rc.Top, rc.Right, rc.Bottom, b2, dmSet);
    B.Rectangle(rc.Left + 1, rc.Top + 1, rc.Right - 1, rc.Bottom - 1, b2, dmSet);
  end;
end;

function TFlatGrid.ButtonRect(const rc: TRect): TRect;
var
  sz: Integer;
begin
  sz := Min(Z(18), rc.Bottom - rc.Top - Z(4));
  Result := Rect(rc.Right - sz - Z(2), rc.Top + (rc.Bottom - rc.Top - sz) div 2, rc.Right - Z(2), rc.Top + (rc.Bottom - rc.Top - sz) div 2 + sz);
end;

function TFlatGrid.HandleRect(out rc: TRect): Boolean;
var
  sel: TRect;
  k, x, y: Integer;
  fx, fy: Boolean;
  hs: Integer;
begin
  Result := False;
  if (not FFillHandle) or (FModel = nil) or FEditing or (FSelectMode <> gsCells) or (Length(FAreas) > 0) then Exit;
  BuildLayout;
  sel := Selection;
  fx := False; fy := False;
  x := 0; y := 0;
  for k := 0 to High(FCols) do
    if FCols[k].Index = sel.Right then begin x := FCols[k].Pos + FCols[k].Size; fx := True; end;
  for k := 0 to High(FRows) do
    if FRows[k].Index = sel.Bottom then begin y := FRows[k].Pos + FRows[k].Size; fy := True; end;
  if not (fx and fy) then Exit;
  hs := Z(4);
  rc := Rect(x - hs, y - hs, x + hs, y + hs);
  Result := (rc.Right <= Width) and (rc.Bottom <= Height);
end;

procedure TFlatGrid.DrawFill(B: TBGRABitmap);
var
  rc: TRect;
  p: TBGRAPixel;
begin
  if (FDrag = 9) or (FDrag = 12) then
  begin
    if SpanRect(FFillDst.Top, FFillDst.Left, FFillDst.Bottom, FFillDst.Right, rc) then
    begin
      p := Pix(Theme.Accent);
      B.Rectangle(rc.Left, rc.Top, rc.Right, rc.Bottom, p, dmSet);
      B.Rectangle(rc.Left + 1, rc.Top + 1, rc.Right - 1, rc.Bottom - 1, p, dmSet);
      B.Rectangle(rc.Left + 2, rc.Top + 2, rc.Right - 2, rc.Bottom - 2, BGRA(255, 255, 255, 120), dmDrawWithTransparency);
    end;
    Exit;
  end;
  if HandleRect(rc) then
  begin
    B.FillRect(rc.Left - 1, rc.Top - 1, rc.Right + 1, rc.Bottom + 1, BGRA(255, 255, 255), dmSet);
    B.FillRect(rc.Left, rc.Top, rc.Right, rc.Bottom, Pix(Theme.Accent), dmSet);
  end;
end;

{ the block that dragging to (r, c) makes: the selection grows down or to the right, along the way that is farther }
procedure TFlatGrid.FillTarget(r, c: Integer);
var
  dy, dx: Integer;
begin
  FFillDst := FFillSrc;
  dy := r - FFillSrc.Bottom;
  dx := c - FFillSrc.Right;
  if (dy <= 0) and (dx <= 0) then Exit;
  if dy >= dx then FFillDst.Bottom := r else FFillDst.Right := c;
end;

{ the current cell's message, in a box to its right; to its left or under it when there is no room }
procedure TFlatGrid.DrawPrompt(B: TBGRABitmap);
const
  MaxLines = 12;
var
  head, body, line, w_: string;
  lines: TStringList;
  rc: TRect;
  x, y, w, h, lh, i, inner: Integer;
  heading: Boolean;

  procedure Wrap(const s: string);
  var
    words: TStringArray;
    k: Integer;
    cur, one: string;
  begin
    words := s.Split([' ']);
    cur := '';
    for k := 0 to High(words) do
    begin
      one := words[k];
      if (cur <> '') and (B.TextSize(cur + ' ' + one).cx > inner) then
      begin
        lines.Add(cur);
        cur := '';
      end;
      { a word wider than the box is cut }
      while (cur = '') and (UTF8Length(one) > 1) and (B.TextSize(one).cx > inner) do
      begin
        w_ := one;
        while (UTF8Length(w_) > 1) and (B.TextSize(w_).cx > inner) do w_ := UTF8Copy(w_, 1, UTF8Length(w_) - 1);
        lines.Add(w_);
        one := UTF8Copy(one, UTF8Length(w_) + 1, MaxInt);
      end;
      if cur = '' then cur := one else cur := cur + ' ' + one;
    end;
    lines.Add(cur);
  end;

begin
  if (FModel = nil) or not FModel.CellPrompt(FRow, FCol, head, body) or not CellRect(FRow, FCol, rc) then exit;
  B.FontName := Theme.SansName;
  B.FontHeight := S_(14);
  B.FontStyle := [];
  w := S_(240);
  inner := w - S_(20);
  lines := TStringList.Create;
  try
    heading := head <> '';
    if heading then Wrap(head);
    i := lines.Count;                    { the title's lines come first }
    for line in body.Split([#10]) do Wrap(line);
    while lines.Count > MaxLines do lines.Delete(lines.Count - 1);
    lh := B.TextSize('Ag').cy + S_(2);
    h := lines.Count * lh + S_(16);
    x := rc.Right + S_(8);
    y := rc.Top;
    if x + w > Width then x := rc.Left - w - S_(8);
    if x < FTitleW then
    begin
      x := Max(FTitleW, Min(rc.Left, Width - w));
      y := rc.Bottom + S_(6);
    end;
    if y + h > Height then y := Max(FTitleH, Height - h);
    B.FillRect(x, y, x + w, y + h, Pix(Theme.Panel), dmSet);
    B.Rectangle(x, y, x + w, y + h, Pix(Theme.Muted), dmSet);
    for h := 0 to lines.Count - 1 do
      if heading and (h < i) then B.TextOut(x + S_(10), y + S_(8) + h * lh, lines[h], Pix(Theme.Accent))
      else B.TextOut(x + S_(10), y + S_(8) + h * lh, lines[h], Pix(Theme.Text));
  finally
    lines.Free;
  end;
end;

procedure TFlatGrid.DrawHighlights(B: TBGRABitmap);
var
  i: Integer;
  rc: TRect;
  p, f: TBGRAPixel;
  pr: TGridHighlight;

  procedure One(const h: TGridHighlight; pointer: Boolean);
  begin
    if not SpanRect(Min(h.R1, h.R2), Min(h.C1, h.C2), Max(h.R1, h.R2), Max(h.C1, h.C2), rc) then Exit;
    if pointer then p := Pix(Theme.Accent) else p := RgbPix(h.Color);
    f := p;
    f.alpha := 28;
    B.FillRect(rc.Left, rc.Top, rc.Right, rc.Bottom, f, dmDrawWithTransparency);
    B.Rectangle(rc.Left, rc.Top, rc.Right, rc.Bottom, p, dmSet);
    B.Rectangle(rc.Left + 1, rc.Top + 1, rc.Right - 1, rc.Bottom - 1, p, dmSet);
    if pointer then B.Rectangle(rc.Left + 2, rc.Top + 2, rc.Right - 2, rc.Bottom - 2, BGRA(255, 255, 255), dmSet);
  end;

begin
  for i := 0 to High(FHighlights) do One(FHighlights[i], False);
  if FPointing then
  begin
    pr.R1 := FPointAR; pr.C1 := FPointAC; pr.R2 := FPointR; pr.C2 := FPointC; pr.Color := 0;
    One(pr, True);
  end;
end;

procedure TFlatGrid.DrawTitles(B: TBGRABitmap; const sel: TRect);
var
  k, i: Integer;
  rc: TRect;
  ts: TTextStyle;
  s: string;
  hot: Boolean;
  bg: TBGRAPixel;
begin
  ts := PlainTextStyle;
  ts.Clipping := True;
  ts.SingleLine := True;
  ts.Alignment := taCenter;
  ts.Layout := tlCenter;
  ts.Opaque := False;
  B.FontStyle := [];
  B.FontName := Theme.SansName;
  B.FontHeight := Z(Max(10, FFontSize - 1));
  if FShowColTitles then
  begin
    B.FillRect(0, 0, Width, FTitleH, Pix(Theme.Panel), dmSet);
    for k := 0 to High(FAllCols) do
    begin
      i := FAllCols[k].Index;
      hot := InSelection(i, 0, i, MaxInt);
      if Length(FAreas) = 0 then hot := (i >= sel.Left) and (i <= sel.Right);
      rc := Rect(FAllCols[k].Pos, 0, FAllCols[k].Pos + FAllCols[k].Size, FTitleH);
      if hot then B.FillRect(rc.Left, rc.Top, rc.Right, rc.Bottom, Pix(Theme.AccentSoft), dmSet);
      B.FillRect(rc.Right - 1, rc.Top, rc.Right, rc.Bottom, Pix(Theme.Line), dmSet);
      s := FModel.ColTitle(i);
      if hot then bg := Pix(Theme.Accent) else bg := Pix(Theme.Muted);
      if FMarginH > 0 then
      begin
        DrawGroupMark(B, False, i, Rect(rc.Left, 0, rc.Right, FMarginH));
        rc.Top := FMarginH;
      end;
      B.TextRect(rc, rc.Left, rc.Top, s, ts, bg);
    end;
    B.FillRect(0, FTitleH - 1, Width, FTitleH, Pix(Theme.Line), dmSet);
  end;
  if FShowRowTitles then
  begin
    B.FillRect(0, FTitleH, FTitleW, Height, Pix(Theme.Panel), dmSet);
    for k := 0 to High(FAllRows) do
    begin
      i := FAllRows[k].Index;
      hot := InSelection(0, i, MaxInt, i);
      if Length(FAreas) = 0 then hot := (i >= sel.Top) and (i <= sel.Bottom);
      rc := Rect(0, FAllRows[k].Pos, FTitleW, FAllRows[k].Pos + FAllRows[k].Size);
      if hot then B.FillRect(rc.Left, rc.Top, rc.Right, rc.Bottom, Pix(Theme.AccentSoft), dmSet);
      B.FillRect(rc.Left, rc.Bottom - 1, rc.Right, rc.Bottom, Pix(Theme.Line), dmSet);
      s := FModel.RowTitle(i);
      if hot then bg := Pix(Theme.Accent) else bg := Pix(Theme.Muted);
      if FMarginW > 0 then
      begin
        DrawGroupMark(B, True, i, Rect(0, rc.Top, FMarginW, rc.Bottom));
        rc.Left := FMarginW;
      end;
      B.TextRect(rc, rc.Left, rc.Top, s, ts, bg);
    end;
    B.FillRect(FTitleW - 1, 0, FTitleW, Height, Pix(Theme.Line), dmSet);
  end;
  if FShowColTitles and FShowRowTitles then B.FillRect(0, 0, FTitleW, FTitleH, Pix(Theme.Panel), dmSet);
end;

function TFlatGrid.BarSpace: Integer;
begin
  if FBarWidth = 0 then Result := Z(10) else Result := S_(FBarWidth);
end;

function TFlatGrid.BarReach: Integer;
begin
  if FBarWidth = 0 then Result := Z(12) else Result := S_(FBarWidth);
end;

function TFlatGrid.BarV(out trackTop, trackBottom, thumbTop, thumbBottom: Integer): Boolean;
var
  first, total, vis, h, th, tl: Integer;
begin
  Result := False;
  if (FModel = nil) or not FScrollBars then Exit;
  BuildLayout;
  first := FrozenR;
  total := FModel.RowCount - first;
  vis := Max(1, Length(FRows) - first);
  if total <= vis then Exit;
  trackTop := FTitleH;
  trackBottom := Height - BarSpace;
  h := trackBottom - trackTop;
  th := Max(Z(24), h * vis div total);
  tl := trackTop + (h - th) * (FTopRow - first) div Max(1, total - 1);
  thumbTop := tl;
  thumbBottom := tl + th;
  Result := True;
end;

function TFlatGrid.BarH(out trackLeft, trackRight, thumbLeft, thumbRight: Integer): Boolean;
var
  first, total, vis, w, tw, tl: Integer;
begin
  Result := False;
  if (FModel = nil) or not FScrollBars then Exit;
  BuildLayout;
  first := FrozenC;
  total := FModel.ColCount - first;
  vis := Max(1, Length(FCols) - first);
  if total <= vis then Exit;
  trackLeft := FTitleW;
  trackRight := Width - BarSpace;
  w := trackRight - trackLeft;
  tw := Max(Z(24), w * vis div total);
  tl := trackLeft + (w - tw) * (FLeftCol - first) div Max(1, total - 1);
  thumbLeft := tl;
  thumbRight := tl + tw;
  Result := True;
end;

procedure TFlatGrid.DrawBars(B: TBGRABitmap);
var
  a, b2, c, d: Integer;
  w: Integer;
  p: TBGRAPixel;
begin
  p := Pix(Theme.Muted);
  p.alpha := 150;
  if FBarWidth = 0 then
  begin
    if BarV(a, b2, c, d) then
      B.FillRoundRectAntialias(Width - Z(8), c, Width - Z(3), d, Z(2), Z(2), p);
    if BarH(a, b2, c, d) then
      B.FillRoundRectAntialias(c, Height - Z(8), d, Height - Z(3), Z(2), Z(2), p);
    Exit;
  end;
  w := BarSpace;
  if BarV(a, b2, c, d) then
  begin
    B.FillRect(Width - w, a, Width, Height, Pix(Theme.Panel), dmSet);
    B.FillRect(Width - w, a, Width - w + 1, Height, Pix(Theme.Line), dmSet);
    B.FillRoundRectAntialias(Width - w + S_(3), c, Width - S_(2), d, S_(4), S_(4), p);
  end;
  if BarH(a, b2, c, d) then
  begin
    B.FillRect(0, Height - w, b2, Height, Pix(Theme.Panel), dmSet);
    B.FillRect(0, Height - w, b2, Height - w + 1, Pix(Theme.Line), dmSet);
    B.FillRoundRectAntialias(c, Height - w + S_(3), d, Height - S_(2), S_(4), S_(4), p);
  end;
end;

{ ---- selection and movement ---- }

procedure TFlatGrid.Origin(var r, c: Integer);
var
  r1, c1, r2, c2: Integer;
begin
  if FModel.MergeAt(r, c, r1, c1, r2, c2) then begin r := r1; c := c1; end;
end;

procedure TFlatGrid.FitTop(r: Integer);
var
  avail, h, t, k: Integer;
begin
  { the row r is the last one that is wholly in view: the first row of the view is found going up from it }
  avail := Min(EndY, Height - BarSpace) - OrgY;
  for k := 0 to FrozenR - 1 do Dec(avail, RowH(k));
  h := RowH(r);
  t := r;
  while (t - 1 >= FrozenR) and (h + RowH(t - 1) <= avail) do begin Dec(t); Inc(h, RowH(t)); end;
  FTopRow := Max(t, FrozenR);
end;

procedure TFlatGrid.FitLeft(c: Integer);
var
  avail, w, t, k: Integer;
begin
  avail := Min(EndX, Width - BarSpace) - OrgX;
  for k := 0 to FrozenC - 1 do Dec(avail, ColW(k));
  w := ColW(c);
  t := c;
  while (t - 1 >= FrozenC) and (w + ColW(t - 1) <= avail) do begin Dec(t); Inc(w, ColW(t)); end;
  FLeftCol := Max(t, FrozenC);
end;

procedure TFlatGrid.ShowCell(r, c: Integer);
var
  rc: TRect;
  k, last: Integer;
begin
  if FModel = nil then Exit;
  BuildLayout;
  if r >= FrozenR then
  begin
    if r < FTopRow then FTopRow := r
    else
    begin
      last := -1;
      for k := 0 to High(FRows) do
        if FRows[k].Pos + RowH(FRows[k].Index) <= Min(EndY, Height - BarSpace) then last := FRows[k].Index;
      if (r > last) then FitTop(r);
    end;
  end;
  if c >= FrozenC then
  begin
    if c < FLeftCol then FLeftCol := c
    else
    begin
      last := -1;
      for k := 0 to High(FCols) do
        if FCols[k].Pos + ColW(FCols[k].Index) <= Min(EndX, Width - BarSpace) then last := FCols[k].Index;
      if (c > last) then FitLeft(c);
    end;
  end;
  Invalid;
end;

procedure TFlatGrid.SelectCell(r, c: Integer; extend: Boolean);
begin
  if (FModel = nil) or (FModel.RowCount = 0) or (FModel.ColCount = 0) then Exit;
  r := Max(0, Min(r, FModel.RowCount - 1));
  c := Max(0, Min(c, FModel.ColCount - 1));
  if FEditing then CommitEdit;
  if not extend then NewSelection;
  if not extend then Origin(r, c);
  FRow := r;
  FCol := c;
  if not extend then begin FAnchorR := r; FAnchorC := c; end;
  ShowCell(r, c);
  DiscardBitmap;
  if Assigned(FOnSelect) then FOnSelect(Self);
end;

procedure TFlatGrid.SelectCols(a, b: Integer);
var
  t: Integer;
begin
  if (FModel = nil) or (FModel.RowCount = 0) then Exit;
  if FEditing then CommitEdit;
  NewSelection;
  t := 0;
  while (t < FModel.RowCount - 1) and (FModel.RowHeight(t) <= 0) do Inc(t);
  Origin(t, a);
  FRow := t; FCol := a;
  FAnchorR := FModel.RowCount - 1; FAnchorC := b;
  DiscardBitmap;
  if Assigned(FOnSelect) then FOnSelect(Self);
end;

procedure TFlatGrid.SelectRows(a, b: Integer);
var
  l: Integer;
begin
  if (FModel = nil) or (FModel.ColCount = 0) then Exit;
  if FEditing then CommitEdit;
  NewSelection;
  l := 0;
  while (l < FModel.ColCount - 1) and (FModel.ColWidth(l) <= 0) do Inc(l);
  Origin(a, l);
  FRow := a; FCol := l;
  FAnchorR := b; FAnchorC := FModel.ColCount - 1;
  DiscardBitmap;
  if Assigned(FOnSelect) then FOnSelect(Self);
end;

procedure TFlatGrid.SelectAll;
begin
  if FModel = nil then Exit;
  SetLength(FAreas, 0);
  FKeepAreas := False;
  FAnchorR := 0; FAnchorC := 0;
  FRow := FModel.RowCount - 1; FCol := FModel.ColCount - 1;
  DiscardBitmap;
  if Assigned(FOnSelect) then FOnSelect(Self);
end;

procedure TFlatGrid.MoveActive(r, c: Integer; extend: Boolean);
begin
  SelectCell(r, c, extend);
end;

{ Ctrl+arrow: to the edge of the block of cells that have something in them, or to the next block }
function TFlatGrid.Jump(r, c, dr, dc: Integer): TPoint;
var
  nr, nc, steps: Integer;
  startEmpty, nextEmpty: Boolean;
begin
  nr := r; nc := c;
  startEmpty := FModel.CellIsEmpty(r, c);
  nextEmpty := True;
  steps := 0;
  while True do
  begin
    if (nr + dr < 0) or (nr + dr >= FModel.RowCount) or (nc + dc < 0) or (nc + dc >= FModel.ColCount) then Break;
    nextEmpty := FModel.CellIsEmpty(nr + dr, nc + dc);
    Inc(steps);
    if steps > 2000000 then Break;
    if (not startEmpty) and (steps = 1) and nextEmpty then
    begin
      { from the edge of a block: over the gap to the next block }
      startEmpty := True;
      Inc(nr, dr); Inc(nc, dc);
      Continue;
    end;
    if startEmpty then
    begin
      Inc(nr, dr); Inc(nc, dc);
      if not nextEmpty then Break;
    end
    else
    begin
      if nextEmpty then Break;
      Inc(nr, dr); Inc(nc, dc);
    end;
  end;
  Result := Point(nc, nr);
end;

procedure TFlatGrid.CMWantSpecialKey(var Message: TLMessage);
begin
  { the grid takes the keys that move around: the form does not use them for the focus }
  if TLMKey(Message).CharCode in [VK_TAB, VK_RETURN, VK_ESCAPE, VK_UP, VK_DOWN, VK_LEFT, VK_RIGHT] then Message.Result := 1
  else inherited;
end;

procedure TFlatGrid.PressKey(Key: Word; Shift: TShiftState);
begin
  KeyDown(Key, Shift);
end;

{ on from r, c after Tab (dc) or Enter (dr) }
procedure TFlatGrid.Advance(r, c, dr, dc: Integer);
var
  from: Integer;
  going: Boolean;
begin
  going := (FTabFrom > 0) and (r = FTabRow) and (c = FTabCol);    { (FTabFrom is one more than the column) }
  from := FTabFrom;
  FTabFrom := 0;
  if dc <> 0 then
  begin
    if not going then from := c + 1;
    SelectCell(r + dr, c + dc);
    FTabFrom := from;
    FTabRow := FRow;
    FTabCol := FCol;
  end
  else if going and (dr > 0) then SelectCell(r + dr, from - 1)
  else SelectCell(r + dr, c);
end;

procedure TFlatGrid.KeyDown(var Key: Word; Shift: TShiftState);
var
  ext, ctrl: Boolean;
  r, c, page, k, h, lr, lc: Integer;
  p: TPoint;
  r1, c1, r2, c2: Integer;
begin
  inherited KeyDown(Key, Shift);
  if (FModel = nil) or FEditing then Exit;
  if (FObj >= 0) and ObjectKey(Key, Shift) then Exit;
  ext := ssShift in Shift;
  ctrl := ssCtrl in Shift;
  { Ctrl+Space the columns of the selection, Shift+Space its rows, both together everything }
  if (Key = VK_SPACE) and (ctrl or ext) then
  begin
    with Selection do
      if ctrl and ext then
      begin
        SelectCell(0, 0);
        SelectCell(FModel.RowCount - 1, FModel.ColCount - 1, True);
      end
      else if ctrl then SelectCols(Left, Right)
      else SelectRows(Top, Bottom);
    Key := 0;
    Exit;
  end;
  r := FRow; c := FCol;
  { moving from a merged area goes past it }
  if FModel.MergeAt(r, c, r1, c1, r2, c2) and (not ext) then
  begin
    case Key of
      VK_DOWN: r := r2;
      VK_RIGHT: c := c2;
    end;
  end;
  BuildLayout;
  case Key of
    VK_UP: if ctrl then begin p := Jump(r, c, -1, 0); r := p.Y; end
           else begin Dec(r); while (r > 0) and (FModel.RowHeight(r) <= 0) do Dec(r); if FModel.RowHeight(r) <= 0 then r := FRow; end;
    VK_DOWN: if ctrl then begin p := Jump(r, c, 1, 0); r := p.Y; end
             else begin Inc(r); while (r < FModel.RowCount - 1) and (FModel.RowHeight(r) <= 0) do Inc(r); if FModel.RowHeight(r) <= 0 then r := FRow; end;
    VK_LEFT: if ctrl then begin p := Jump(r, c, 0, -1); c := p.X; end
             else begin Dec(c); while (c > 0) and (FModel.ColWidth(c) <= 0) do Dec(c); if FModel.ColWidth(c) <= 0 then c := FCol; end;
    VK_RIGHT: if ctrl then begin p := Jump(r, c, 0, 1); c := p.X; end
              else begin Inc(c); while (c < FModel.ColCount - 1) and (FModel.ColWidth(c) <= 0) do Inc(c); if FModel.ColWidth(c) <= 0 then c := FCol; end;
    VK_PRIOR, VK_NEXT:
      begin
        page := 0; h := 0;
        for k := FrozenR to High(FRows) do begin Inc(h, FRows[k].Size); Inc(page); end;
        page := Max(1, page - 1);
        if Key = VK_PRIOR then Dec(r, page) else Inc(r, page);
        if (r >= 0) and (r < FModel.RowCount) then
        begin
          if Key = VK_PRIOR then FTopRow := Max(FrozenR, FTopRow - page) else FTopRow := Min(Max(FrozenR, FModel.RowCount - 1), FTopRow + page);
        end;
      end;
    VK_HOME:
      if ctrl then begin r := 0; c := 0; SetTop(FrozenR); SetLeft(FrozenC); end
      else c := 0;
    VK_END:
      if ctrl then
      begin
        FModel.UsedExtent(lr, lc);
        r := lr; c := lc;
      end
      else
      begin
        FModel.UsedExtent(lr, lc);
        c := lc;
      end;
    VK_TAB:
      begin
        if ssShift in Shift then Dec(c) else Inc(c);
        if c >= FModel.ColCount then begin c := 0; Inc(r); end
        else if c < 0 then begin c := FModel.ColCount - 1; Dec(r); end;
        ext := False;
      end;
    VK_RETURN:
      begin
        if ssShift in Shift then Dec(r) else Inc(r);
        ext := False;
      end;
    VK_BACK:
      begin
        BeginEdit('', True);
        if FEditing then FEditOnType := True;
        Key := 0;
        Exit;
      end;
    VK_F2:
      begin
        BeginEdit;
        Key := 0;
        Exit;
      end;
    VK_DELETE:
      begin
        if Assigned(FOnClear) then FOnClear(Self);
        Key := 0;
        Exit;
      end;
    VK_A:
      if ctrl then begin SelectAll; Key := 0; Exit; end else Exit;
    VK_ESCAPE: Exit;
  else
    Exit;
  end;
  if (Key = VK_TAB) or (Key = VK_RETURN) then
  begin
    if (r >= 0) and (c >= 0) and (r < FModel.RowCount) then
    begin
      Key := 0;
      Advance(FRow, FCol, r - FRow, c - FCol);
      Exit;
    end;
  end
  else FTabFrom := 0;
  Key := 0;
  MoveActive(r, c, ext);
end;

procedure TFlatGrid.UTF8KeyPress(var UTF8Key: TUTF8Char);
begin
  SetObj(-1);
  inherited UTF8KeyPress(UTF8Key);
  if (FModel = nil) or FEditing or (UTF8Key = '') then Exit;
  if (Length(UTF8Key) = 1) and (UTF8Key[1] < #32) then Exit;
  if (Length(UTF8Key) = 1) and (UTF8Key[1] = #127) then Exit;
  if (UTF8Key = ' ') and (GetKeyShiftState * [ssShift, ssCtrl] <> []) then Exit;    { selects: see KeyDown }
  TypeText(UTF8Key);
  UTF8Key := '';
end;

procedure TFlatGrid.TypeText(const s: string);
begin
  BeginEdit(s, True);
  if FEditing then FEditOnType := True;
end;

function TFlatGrid.DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean;
var
  v, h, wasV, wasH: Integer;
begin
  Result := True;
  if FModel = nil then Exit;
  if ssCtrl in Shift then
  begin
    Zoom := FZoom + Sign(WheelDelta) * 10;
    Exit;
  end;
  wasV := FPaneV;
  wasH := FPaneH;
  PaneAt(MousePos.X, MousePos.Y, v, h);
  SetPane(v, h);
  if ssShift in Shift then SetLeft(FLeftCol - Sign(WheelDelta) * 2)
  else SetTop(FTopRow - Sign(WheelDelta) * 3);
  SetPane(wasV, wasH);
end;

function TFlatGrid.DoMouseWheelHorz(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean;
var
  v, h, wasV, wasH: Integer;
begin
  Result := True;
  if FModel = nil then Exit;
  wasV := FPaneV;
  wasH := FPaneH;
  PaneAt(MousePos.X, MousePos.Y, v, h);
  SetPane(v, h);
  SetLeft(FLeftCol + Sign(WheelDelta) * 2);
  SetPane(wasV, wasH);
end;

{ ---- mouse ---- }

{ a line through the grouped rows (columns) and a box with - or + where a group is folded or opened }
procedure TFlatGrid.DrawGroupMark(B: TBGRABitmap; isRow: Boolean; i: Integer; const rc: TRect);
var
  level, mark, cx, cy, h: Integer;
begin
  level := FModel.GroupMark(isRow, i, mark);
  cx := (rc.Left + rc.Right) div 2;
  cy := (rc.Top + rc.Bottom) div 2;
  if mark > 0 then
  begin
    h := Z(5);
    B.FillRect(cx - h, cy - h, cx + h + 1, cy + h + 1, Pix(Theme.Bg), dmSet);
    B.Rectangle(cx - h, cy - h, cx + h + 1, cy + h + 1, Pix(Theme.Muted), dmSet);
    B.FillRect(cx - h + 2, cy, cx + h - 1, cy + 1, Pix(Theme.Text), dmSet);
    if mark = 2 then B.FillRect(cx, cy - h + 2, cx + 1, cy + h - 1, Pix(Theme.Text), dmSet);
  end
  else if level > 0 then
    if isRow then B.FillRect(cx, rc.Top, cx + 2, rc.Bottom, Pix(Theme.Muted), dmSet)
    else B.FillRect(rc.Left, cy, rc.Right, cy + 2, Pix(Theme.Muted), dmSet);
end;

procedure TFlatGrid.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  r, c, k, a, b, t1, t2, v, h: Integer;
  rc: TRect;
begin
  FTabFrom := 0;
  inherited MouseDown(Button, Shift, X, Y);
  CloseFlatPopups;
  if FModel = nil then Exit;
  BuildLayout;
  if (Button = mbLeft) and (OnDivider(X, Y) > 0) then
  begin
    if FEditing then CommitEdit;
    if not Focused then SetFocus;
    FDrag := 12 + OnDivider(X, Y);
    Exit;
  end;
  { the pane clicked in is the one worked in; a click on a scroll bar stays with the one before }
  if ((FSplitH > 0) or (FSplitW > 0)) and (X < Width - BarReach) and (Y < Height - BarReach) then
  begin
    PaneAt(X, Y, v, h);
    if (v <> FPaneV) or (h <> FPaneH) then
    begin
      if FEditing and not QueryPoint then CommitEdit;
      SetPane(v, h);
      DiscardBitmap;
    end;
  end;
  if (X >= FTitleW) and (Y >= FTitleH) and ((FModel.ObjectCount > 0) or (FObj >= 0)) and not (FEditing and QueryPoint) then
  begin
    k := -1;
    if (FObj >= 0) and (Button = mbLeft) then k := HandleAt(X, Y);
    if k >= 0 then r := FObj else r := ObjectAt(X, Y);
    if r >= 0 then
    begin
      if FEditing then CommitEdit;
      if not Focused then SetFocus;
      if (Button = mbLeft) and (k < 0) and (FObj <> r) then
      begin
        with ObjectRect(r) do
        begin
          FModel.ClickX := X - Left; FModel.ClickY := Y - Top;
          FModel.ClickW := Right - Left; FModel.ClickH := Bottom - Top;
        end;
        if FModel.ObjectClick(r) then Exit;
      end;
      SetObj(r);
      if Button <> mbLeft then Exit;
      FObjFrom := ObjectRect(r);
      FObjRect := FObjFrom;
      FObjHandle := k;
      FGrabX := X;
      FGrabY := Y;
      if k >= 0 then FDrag := 11 else FDrag := 10;
      Exit;
    end;
    SetObj(-1);
  end;
  { the button of a group, in the margin of the headings }
  if (Button = mbLeft) and (((X < FMarginW) and (Y >= FTitleH)) or ((Y < FMarginH) and (X >= FTitleW))) then
  begin
    if FEditing then CommitEdit;
    if X < FMarginW then begin r := RowOf(Y); if r >= 0 then FModel.GroupMark(True, r, k); end
    else begin r := ColOf(X); if r >= 0 then FModel.GroupMark(False, r, k); end;
    if (r >= 0) and (k > 0) then
    begin
      FModel.ToggleGroup(X < FMarginW, r);
      Changed;
    end;
    Exit;
  end;
  if (Button = mbRight) and Assigned(FOnContext) then
  begin
    if FEditing then CommitEdit;
    if not Focused then SetFocus;
    k := -1;
    if FShowColTitles and (Y < FTitleH) and (X >= FTitleW) then
    begin
      c := ColOf(X);
      if c < 0 then Exit;
      with Selection do
        if not ((c >= Left) and (c <= Right) and (Top = 0) and (Bottom >= FModel.RowCount - 1)) then SelectCols(c, c);
      k := Ord(gaColTitle);
    end
    else if FShowRowTitles and (X < FTitleW) and (Y >= FTitleH) then
    begin
      r := RowOf(Y);
      if r < 0 then Exit;
      with Selection do
        if not ((r >= Top) and (r <= Bottom) and (Left = 0) and (Right >= FModel.ColCount - 1)) then SelectRows(r, r);
      k := Ord(gaRowTitle);
    end
    else if (X >= FTitleW) and (Y >= FTitleH) and CellAt(X, Y, r, c) then
    begin
      if not InSelection(c, r, c, r) then SelectCell(r, c);
      k := Ord(gaCell);
    end;
    if k >= 0 then FOnContext(Self, TGridArea(k), ClientToScreen(Point(X, Y)));
    Exit;
  end;
  if Button <> mbLeft then begin if not Focused then SetFocus; Exit; end;
  BuildLayout;
  if (not FEditing) and HandleRect(rc) and (X >= rc.Left - Z(2)) and (X <= rc.Right + Z(2)) and (Y >= rc.Top - Z(2)) and (Y <= rc.Bottom + Z(2)) then
  begin
    FDrag := 9;
    FFillSrc := Selection;
    FFillDst := FFillSrc;
    Exit;
  end;
  if Assigned(FOnMove) and (not FEditing) and OnSelectionEdge(X, Y) and CellAt(X, Y, r, c) then
  begin
    FFillSrc := Selection;
    FFillDst := FFillSrc;
    FGrabRow := Max(0, Min(r - FFillSrc.Top, FFillSrc.Bottom - FFillSrc.Top));
    FGrabCol := Max(0, Min(c - FFillSrc.Left, FFillSrc.Right - FFillSrc.Left));
    FDrag := 12;
    Exit;
  end;
  { the button of a cell }
  if (X >= FTitleW) and (Y >= FTitleH) and CellAt(X, Y, r, c) and (FModel.CellButton(r, c) > 0) and CellRect(r, c, rc) then
  begin
    rc := ButtonRect(rc);
    if (X >= rc.Left) and (X <= rc.Right) and (Y >= rc.Top) and (Y <= rc.Bottom) then
    begin
      if not Focused then SetFocus;
      if Assigned(FOnCellButton) then FOnCellButton(Self, r, c);
      Exit;
    end;
  end;
  { pointing: a click on a cell while a formula is typed puts the cell into the formula }
  if (X >= FTitleW) and (Y >= FTitleH) and CellAt(X, Y, r, c) and QueryPoint then
  begin
    FDrag := 8;
    FPointDrag := True;
    PointTo(r, c, ssShift in Shift);
    Exit;
  end;
  if not Focused then SetFocus;
  if FEditing then CommitEdit;
  FDrag := 0;
  { the scroll bars }
  if BarV(a, b, t1, t2) and (X >= Width - BarReach) and (Y >= a) and (Y <= b) then
  begin
    FDrag := 4;
    FDragStart := Y - t1;
    if (Y < t1) or (Y > t2) then FDragStart := (t2 - t1) div 2;
    MouseMove(Shift, X, Y);
    Exit;
  end;
  if BarH(a, b, t1, t2) and (Y >= Height - BarReach) and (X >= a) and (X <= b) then
  begin
    FDrag := 5;
    FDragStart := X - t1;
    if (X < t1) or (X > t2) then FDragStart := (t2 - t1) div 2;
    MouseMove(Shift, X, Y);
    Exit;
  end;
  { the corner between them selects everything }
  if FShowColTitles and FShowRowTitles and (X < FTitleW) and (Y < FTitleH) and (FSelectMode = gsCells) then
  begin
    SelectAll;
    Exit;
  end;
  { column and row titles: a border to size, the title to select }
  if FShowColTitles and (Y < FTitleH) and (X >= FTitleW) then
  begin
    for k := 0 to High(FAllCols) do
      if FColSizing and (Abs(X - (FAllCols[k].Pos + FAllCols[k].Size)) <= Z(3)) then
      begin
        if Assigned(FOnSizeBegin) then FOnSizeBegin(Self);
        FDrag := 2; FDragIndex := FAllCols[k].Index; FDragStart := X; FDragOrigin := FAllCols[k].Size;
        Exit;
      end;
    c := ColOf(X);
    if c >= 0 then
    begin
      if ssCtrl in Shift then AddArea;
      FDrag := 6;
      FDragIndex := c;
      { Shift: from the column the selection started at to this one }
      if ssShift in Shift then SelectCols(FCol, c) else SelectCols(c, c);
    end;
    Exit;
  end;
  if FShowRowTitles and (X < FTitleW) and (Y >= FTitleH) then
  begin
    for k := 0 to High(FAllRows) do
      if FRowSizing and (Abs(Y - (FAllRows[k].Pos + FAllRows[k].Size)) <= Z(3)) then
      begin
        if Assigned(FOnSizeBegin) then FOnSizeBegin(Self);
        FDrag := 3; FDragIndex := FAllRows[k].Index; FDragStart := Y; FDragOrigin := FAllRows[k].Size;
        Exit;
      end;
    r := RowOf(Y);
    if r >= 0 then
    begin
      if ssCtrl in Shift then AddArea;
      FDrag := 7;
      FDragIndex := r;
      if FSelectMode = gsRows then
      begin
        FAnchorR := r; FRow := r; FCol := 0; FAnchorC := 0;
        DiscardBitmap;
        if Assigned(FOnSelect) then FOnSelect(Self);
      end
      else if ssShift in Shift then SelectRows(FRow, r)
      else SelectRows(r, r);
    end;
    Exit;
  end;
  if CellAt(X, Y, r, c) then
  begin
    FDrag := 1;
    if (ssCtrl in Shift) and not (ssShift in Shift) then AddArea;
    SelectCell(r, c, ssShift in Shift);
  end;
end;

{ the mouse is at an edge of the grid while dragging: the timer scrolls it on (1 down, 2 right, 3 up, 4 left) }
procedure TFlatGrid.EdgeTimer(X, Y: Integer);
var
  dir, d: Integer;
begin
  FLastX := X;
  FLastY := Y;
  dir := 0;
  d := 0;
  if (Y >= Height - Z(6)) then begin dir := 1; d := Y - (Height - Z(6)); end
  else if (X >= Width - Z(6)) then begin dir := 2; d := X - (Width - Z(6)); end
  else if (Y < FTitleH + Z(2)) and (FTopRow > FrozenR) then begin dir := 3; d := FTitleH + Z(2) - Y; end
  else if (X < FTitleW + Z(2)) and (FLeftCol > FrozenC) then begin dir := 4; d := FTitleW + Z(2) - X; end;
  if dir = 0 then begin FTimer.Enabled := False; FEdgeTicks := 0; Exit; end;
  if (not FTimer.Enabled) or (FTimer.Tag <> dir) then FEdgeTicks := 0;
  FTimer.Tag := dir;
  FEdgePx := Max(0, d);
  FTimer.Enabled := True;
end;

{ rows or columns to scroll in one tick: one at the edge, then faster and faster the farther the mouse is past it (steeply: about
  2.5 % more for every pixel) and the longer it stays; limit is the most that makes sense }
function TFlatGrid.EdgeStep(limit: Integer): Integer;
var
  v: Double;
begin
  v := Power(1.025, Min(400, FEdgePx * 96 div Max(1, Z(96)))) * (1 + FEdgeTicks / 20);
  if v > limit then v := limit;
  Result := Max(1, Round(v));
end;

procedure TFlatGrid.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  r, c, k, a, b, t1, t2, h, nr: Integer;
  near: Boolean;
  hr: TRect;
begin
  inherited MouseMove(Shift, X, Y);
  if FModel = nil then Exit;
  if (FDrag = 0) and (X >= FTitleW) and (Y >= FTitleH) and CellAt(X, Y, r, c) then
  begin
    if (r <> FHintR) or (c <> FHintC) then
    begin
      FHintR := r; FHintC := c;
      Hint := FModel.CellNote(r, c);
      ShowHint := Hint <> '';
      Application.CancelHint;
    end;
  end;
  if (FDrag = 0) and (OnDivider(X, Y) > 0) then
  begin
    case OnDivider(X, Y) of
      1: Cursor := crSizeNS;
      2: Cursor := crSizeWE;
    else
      Cursor := crSizeAll;
    end;
    Exit;
  end;
  case FDrag of
    13, 14, 15: DragDivider(X, Y);
    10, 11:
      begin
        if FDrag = 10 then EdgeTimer(X, Y);
        DragObject(X, Y);
      end;
    1:
      begin
        r := RowOf(Y);
        c := ColOf(X);
        EdgeTimer(X, Y);
        if (r >= 0) and (c >= 0) and ((r <> FRow) or (c <> FCol)) then
        begin
          FRow := r; FCol := c;
          DiscardBitmap;
          if Assigned(FOnSelect) then FOnSelect(Self);
        end;
      end;
    9:
      begin
        EdgeTimer(X, Y);
        r := RowOf(Y);
        c := ColOf(X);
        if (r >= 0) and (c >= 0) then begin FillTarget(r, c); DiscardBitmap; end;
      end;
    12:
      begin
        EdgeTimer(X, Y);
        r := RowOf(Y);
        c := ColOf(X);
        if (r >= 0) and (c >= 0) then MoveTarget(r, c);
      end;
    8:
      begin
        EdgeTimer(X, Y);
        r := RowOf(Y);
        c := ColOf(X);
        if (r >= 0) and (c >= 0) and ((r <> FPointR) or (c <> FPointC)) then PointTo(r, c, True);
      end;
    2:
      begin
        FModel.SetColWidth(FDragIndex, Max(8, (FDragOrigin + X - FDragStart) * 96 div Max(1, Z(96))));
        Invalid;
      end;
    3:
      begin
        FModel.SetRowHeight(FDragIndex, Max(8, (FDragOrigin + Y - FDragStart) * 96 div Max(1, Z(96))));
        Invalid;
      end;
    4:
      if BarV(a, b, t1, t2) then
      begin
        h := (t2 - t1);
        nr := FrozenR + Round((Y - FDragStart - a) / Max(1, (b - a) - h) * Max(1, FModel.RowCount - FrozenR - 1));
        SetTop(nr);
      end;
    5:
      if BarH(a, b, t1, t2) then
      begin
        h := (t2 - t1);
        nr := FrozenC + Round((X - FDragStart - a) / Max(1, (b - a) - h) * Max(1, FModel.ColCount - FrozenC - 1));
        SetLeft(nr);
      end;
    6:
      begin
        c := ColOf(X);
        if (c >= 0) and (c <> FCol) then begin FCol := c; DiscardBitmap; if Assigned(FOnSelect) then FOnSelect(Self); end;
      end;
    7:
      begin
        r := RowOf(Y);
        if (r >= 0) and (r <> FRow) then begin FRow := r; DiscardBitmap; if Assigned(FOnSelect) then FOnSelect(Self); end;
      end;
  else
    begin
      near := False;
      BuildLayout;
      if (X >= FTitleW) and (Y >= FTitleH) and (FModel.ObjectCount > 0) then
      begin
        k := -1;
        if FObj >= 0 then k := HandleAt(X, Y);
        case k of
          0, 4: begin Cursor := crSizeNWSE; Exit; end;
          2, 6: begin Cursor := crSizeNESW; Exit; end;
          1, 5: begin Cursor := crSizeNS; Exit; end;
          3, 7: begin Cursor := crSizeWE; Exit; end;
        end;
        if ObjectAt(X, Y) >= 0 then
        begin
          Cursor := crSizeAll;
          FHintR := -1; ShowHint := False;
          Exit;
        end;
      end;
      if FShowColTitles and (Y < FTitleH) and FColSizing then
        for k := 0 to High(FAllCols) do
          if Abs(X - (FAllCols[k].Pos + FAllCols[k].Size)) <= Z(3) then near := True;
      if HandleRect(hr) and (X >= hr.Left - Z(2)) and (X <= hr.Right + Z(2)) and (Y >= hr.Top - Z(2)) and (Y <= hr.Bottom + Z(2)) then Cursor := crCross
      else if Assigned(FOnMove) and (not FEditing) and OnSelectionEdge(X, Y) then Cursor := crSizeAll
      else if near then Cursor := crSizeWE
      else
      begin
        if FShowRowTitles and (X < FTitleW) and FRowSizing then
          for k := 0 to High(FAllRows) do
            if Abs(Y - (FAllRows[k].Pos + FAllRows[k].Size)) <= Z(3) then near := True;
        if near then Cursor := crSizeNS else Cursor := crDefault;
      end;
    end;
  end;
end;

procedure TFlatGrid.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  was: Integer;
begin
  inherited MouseUp(Button, Shift, X, Y);
  was := FDrag;
  FDrag := 0;
  FTimer.Enabled := False;
  if FModel = nil then Exit;
  if (was = 10) or (was = 11) then
  begin
    { a click without a drag changes nothing }
    if (Abs(X - FGrabX) > Z(3)) or (Abs(Y - FGrabY) > Z(3)) or (was = 11) then
    begin
      if not ((FObjRect.Left = FObjFrom.Left) and (FObjRect.Top = FObjFrom.Top) and (FObjRect.Right = FObjFrom.Right) and
        (FObjRect.Bottom = FObjFrom.Bottom)) then PutObject(FObjRect, was = 11);
    end;
    DiscardBitmap;
    Exit;
  end;
  if was = 9 then
  begin
    if (FFillDst.Bottom > FFillSrc.Bottom) or (FFillDst.Right > FFillSrc.Right) then
    begin
      SelectCell(FFillDst.Top, FFillDst.Left);
      SelectCell(FFillDst.Bottom, FFillDst.Right, True);
      if Assigned(FOnFill) then FOnFill(Self, FFillSrc, FFillDst);
    end;
    DiscardBitmap;
    Exit;
  end;
  if was = 12 then
  begin
    if (FFillDst.Top <> FFillSrc.Top) or (FFillDst.Left <> FFillSrc.Left) then
      if Assigned(FOnMove) then FOnMove(Self, FFillSrc, FFillDst.Top, FFillDst.Left, ssCtrl in Shift);
    DiscardBitmap;
    Exit;
  end;
  if (was in [1, 6, 7]) and (Button = mbLeft) and Assigned(FOnPicked) then FOnPicked(Self);
  if was = 8 then
  begin
    FPointDrag := False;
    FirePoint(True);
    if FEditing then Application.QueueAsyncCall(@RefocusEditor, 0);
    Exit;
  end;
  if (was = 6) and Assigned(FOnTitleClick) then FOnTitleClick(Self, True, FDragIndex, Button)
  else if (was = 7) and Assigned(FOnTitleClick) then FOnTitleClick(Self, False, FDragIndex, Button);
  if (was = 0) and (Button = mbLeft) then Exit;
end;

procedure TFlatGrid.MouseLeave;
begin
  inherited MouseLeave;
  if FDrag = 0 then Cursor := crDefault;
end;

procedure TFlatGrid.TimerTick(Sender: TObject);
var
  r, c, n: Integer;
begin
  if (FModel = nil) or not (FDrag in [1, 8, 9, 10]) then begin FTimer.Enabled := False; Exit; end;
  Inc(FEdgeTicks);
  if FDrag <> 1 then
  begin
    { filling or pointing: the view goes on, and the cell under the mouse is the new end of the drag }
    case FTimer.Tag of
      1: SetTop(FTopRow + EdgeStep(FModel.RowCount));
      2: SetLeft(FLeftCol + EdgeStep(FModel.ColCount));
      3: SetTop(FTopRow - EdgeStep(FModel.RowCount));
      4: SetLeft(FLeftCol - EdgeStep(FModel.ColCount));
    end;
    if FDrag = 10 then begin DiscardBitmap; Exit; end;     { a dragged object stays under the mouse }
    r := RowOf(Min(Max(FLastY, FTitleH + 1), Height - 1));
    c := ColOf(Min(Max(FLastX, FTitleW + 1), Width - 1));
    if (r >= 0) and (c >= 0) then
    begin
      if FDrag = 9 then FillTarget(r, c) else if FDrag = 12 then MoveTarget(r, c) else if (r <> FPointR) or (c <> FPointC) then PointTo(r, c, True);
    end;
    DiscardBitmap;
    Exit;
  end;
  case FTimer.Tag of
    1: begin n := EdgeStep(FModel.RowCount); SetTop(FTopRow + n); FRow := Min(FModel.RowCount - 1, FRow + n); end;
    2: begin n := EdgeStep(FModel.ColCount); SetLeft(FLeftCol + n); FCol := Min(FModel.ColCount - 1, FCol + n); end;
    3: begin n := EdgeStep(FModel.RowCount); SetTop(FTopRow - n); FRow := Max(0, FRow - n); end;
    4: begin n := EdgeStep(FModel.ColCount); SetLeft(FLeftCol - n); FCol := Max(0, FCol - n); end;
  end;
  DiscardBitmap;
  if Assigned(FOnSelect) then FOnSelect(Self);
end;

{ ---- floating objects ---- }

{ where column c begins on the control, also when it is scrolled out of view }
function TFlatGrid.ColLeft(c: Integer): Integer;
var
  i, fc: Integer;
begin
  fc := FrozenC;
  Result := OrgX;
  for i := 0 to Min(c, fc) - 1 do Inc(Result, ColW(i));
  if c <= fc then exit;
  if c >= Max(FLeftCol, fc) then
    for i := Max(FLeftCol, fc) to c - 1 do Inc(Result, ColW(i))
  else
    for i := c to Max(FLeftCol, fc) - 1 do Dec(Result, ColW(i));
end;

function TFlatGrid.RowTop(r: Integer): Integer;
var
  i, fr: Integer;
begin
  fr := FrozenR;
  Result := OrgY;
  for i := 0 to Min(r, fr) - 1 do Inc(Result, RowH(i));
  if r <= fr then exit;
  if r >= Max(FTopRow, fr) then
    for i := Max(FTopRow, fr) to r - 1 do Inc(Result, RowH(i))
  else
    for i := r to Max(FTopRow, fr) - 1 do Dec(Result, RowH(i));
end;

{ the cell and offset of a place on the control }
procedure TFlatGrid.PlaceAt(x, y: Integer; out r, c, dx, dy: Integer);
var
  p, fc, fr, split: Integer;
begin
  fc := FrozenC;
  split := ColLeft(fc);
  if (fc > 0) and (x < split) then begin c := 0; p := OrgX; end
  else begin c := Max(FLeftCol, fc); p := split; end;
  while (x < p) and (c > fc) do begin Dec(c); Dec(p, ColW(c)); end;
  while (c < FModel.ColCount - 1) and (x >= p + ColW(c)) do begin Inc(p, ColW(c)); Inc(c); end;
  dx := Max(0, x - p) * 96 div Max(1, Z(96));
  fr := FrozenR;
  split := RowTop(fr);
  if (fr > 0) and (y < split) then begin r := 0; p := OrgY; end
  else begin r := Max(FTopRow, fr); p := split; end;
  while (y < p) and (r > fr) do begin Dec(r); Dec(p, RowH(r)); end;
  while (r < FModel.RowCount - 1) and (y >= p + RowH(r)) do begin Inc(p, RowH(r)); Inc(r); end;
  dy := Max(0, y - p) * 96 div Max(1, Z(96));
end;

function TFlatGrid.ObjectRect(i: Integer): TRect;
var
  r, c, dx, dy, w, h, x, y: Integer;
begin
  BuildLayout;
  FModel.ObjectPlace(i, r, c, dx, dy, w, h);
  x := ColLeft(c) + Z(dx);
  y := RowTop(r) + Z(dy);
  Result := Rect(x, y, x + Max(1, Z(w)), y + Max(1, Z(h)));
end;

{ the part of the control an object shows in: an object that starts in a frozen row or column may lie over it }
function TFlatGrid.ObjectAt(X, Y: Integer): Integer;
var
  i, r, c, dx, dy, w, h: Integer;
  rc: TRect;
begin
  for i := FModel.ObjectCount - 1 downto 0 do
  begin
    rc := ObjectRect(i);
    FModel.ObjectPlace(i, r, c, dx, dy, w, h);
    if (c >= FrozenC) then rc.Left := Max(rc.Left, ColLeft(FrozenC));
    if (r >= FrozenR) then rc.Top := Max(rc.Top, RowTop(FrozenR));
    if (X >= rc.Left) and (X < rc.Right) and (Y >= rc.Top) and (Y < rc.Bottom) then exit(i);
  end;
  Result := -1;
end;

{ the handle of the selected object under the mouse: 0..7 clockwise from the top left, -1 none }
function TFlatGrid.HandleAt(X, Y: Integer): Integer;
var
  rc: TRect;
  k, hx, hy: Integer;
begin
  Result := -1;
  if (FObj < 0) or (FObj >= FModel.ObjectCount) then exit;
  rc := ObjectRect(FObj);
  for k := 0 to 7 do
  begin
    case k of
      0, 6, 7: hx := rc.Left;
      1, 5: hx := (rc.Left + rc.Right) div 2;
    else
      hx := rc.Right;
    end;
    case k of
      0, 1, 2: hy := rc.Top;
      3, 7: hy := (rc.Top + rc.Bottom) div 2;
    else
      hy := rc.Bottom;
    end;
    if (Abs(X - hx) <= Z(6)) and (Abs(Y - hy) <= Z(6)) then exit(k);
  end;
end;

procedure TFlatGrid.DrawObjects(B: TBGRABitmap);
var
  i, r, c, dx, dy, w, h, k, hx, hy, s: Integer;
  rc, area, keep: TRect;
  a: TBGRAPixel;
begin
  if FModel.ObjectCount = 0 then exit;
  keep := B.ClipRect;
  for i := 0 to FModel.ObjectCount - 1 do
  begin
    FModel.ObjectPlace(i, r, c, dx, dy, w, h);
    if (i = FObj) and ((FDrag = 10) or (FDrag = 11)) then rc := FObjRect else rc := ObjectRect(i);
    area := Rect(OrgX, OrgY, EndX, EndY);
    if c >= FrozenC then area.Left := ColLeft(FrozenC);
    if r >= FrozenR then area.Top := RowTop(FrozenR);
    if (rc.Right <= area.Left) or (rc.Left >= area.Right) or (rc.Bottom <= area.Top) or (rc.Top >= area.Bottom) then Continue;
    B.ClipRect := area;
    FModel.DrawObject(i, B, rc, Z(960) / 960);
    if i = FObj then
    begin
      a := Pix(Theme.Accent);
      B.Rectangle(rc.Left - 1, rc.Top - 1, rc.Right + 1, rc.Bottom + 1, a, dmSet);
      s := Max(3, Z(4));
      for k := 0 to 7 do
      begin
        case k of
          0, 6, 7: hx := rc.Left;
          1, 5: hx := (rc.Left + rc.Right) div 2;
        else
          hx := rc.Right;
        end;
        case k of
          0, 1, 2: hy := rc.Top;
          3, 7: hy := (rc.Top + rc.Bottom) div 2;
        else
          hy := rc.Bottom;
        end;
        B.FillRect(hx - s, hy - s, hx + s, hy + s, a, dmSet);
      end;
    end;
    B.ClipRect := keep;
  end;
end;

procedure TFlatGrid.DragObject(X, Y: Integer);
var
  dx, dy, minW, minH: Integer;
begin
  dx := X - FGrabX;
  dy := Y - FGrabY;
  FObjRect := FObjFrom;
  if FDrag = 10 then
  begin
    FObjRect.Left := FObjFrom.Left + dx; FObjRect.Right := FObjFrom.Right + dx;
    FObjRect.Top := FObjFrom.Top + dy; FObjRect.Bottom := FObjFrom.Bottom + dy;
  end
  else
  begin
    minW := Z(80);
    minH := Z(60);
    if FObjHandle in [0, 6, 7] then FObjRect.Left := Min(FObjFrom.Left + dx, FObjFrom.Right - minW);
    if FObjHandle in [2, 3, 4] then FObjRect.Right := Max(FObjFrom.Right + dx, FObjFrom.Left + minW);
    if FObjHandle in [0, 1, 2] then FObjRect.Top := Min(FObjFrom.Top + dy, FObjFrom.Bottom - minH);
    if FObjHandle in [4, 5, 6] then FObjRect.Bottom := Max(FObjFrom.Bottom + dy, FObjFrom.Top + minH);
  end;
  DiscardBitmap;
end;

{ the selected object goes to rc }
procedure TFlatGrid.PutObject(const rc: TRect; sized: Boolean);
var
  r, c, dx, dy, w, h, nw, nh, r0, c0, dx0, dy0: Integer;
  now: TRect;
begin
  if (FObj < 0) or (FObj >= FModel.ObjectCount) then exit;
  FModel.ObjectPlace(FObj, r0, c0, dx0, dy0, w, h);
  now := ObjectRect(FObj);
  PlaceAt(rc.Left, rc.Top, r, c, dx, dy);
  { a corner that did not move keeps its cell and offset exactly }
  if rc.Left = now.Left then begin c := c0; dx := dx0; end;
  if rc.Top = now.Top then begin r := r0; dy := dy0; end;
  nw := w; nh := h;
  if sized then
  begin
    if rc.Right - rc.Left <> now.Right - now.Left then nw := (rc.Right - rc.Left) * 96 div Max(1, Z(96));
    if rc.Bottom - rc.Top <> now.Bottom - now.Top then nh := (rc.Bottom - rc.Top) * 96 div Max(1, Z(96));
  end;
  FModel.SetObjectPlace(FObj, r, c, dx, dy, nw, nh);
  Invalid;
end;

procedure TFlatGrid.SetObj(v: Integer);
begin
  if (FModel = nil) or (v >= FModel.ObjectCount) then v := -1;
  if v = FObj then exit;
  FObj := v;
  DiscardBitmap;
  if Assigned(FOnObjectSelect) then FOnObjectSelect(Self);
end;

{ the keys of a selected object; False: the key is for the cells (and the object is let go) }
function TFlatGrid.ObjectKey(var Key: Word; Shift: TShiftState): Boolean;
var
  rc: TRect;
  step, ddx, ddy: Integer;
begin
  Result := True;
  if ssShift in Shift then step := Z(10) else step := Max(1, Z(1));
  ddx := 0; ddy := 0;
  case Key of
    VK_ESCAPE: SetObj(-1);
    VK_DELETE, VK_BACK: if Assigned(FOnObjectDelete) then FOnObjectDelete(Self, FObj);
    VK_RETURN: if Assigned(FOnObjectDblClick) then FOnObjectDblClick(Self, FObj);
    VK_LEFT: ddx := -step;
    VK_RIGHT: ddx := step;
    VK_UP: ddy := -step;
    VK_DOWN: ddy := step;
    VK_SHIFT, VK_CONTROL, VK_MENU: exit(False);
  else
    begin
      SetObj(-1);
      exit(False);
    end;
  end;
  if (ddx <> 0) or (ddy <> 0) then
  begin
    rc := ObjectRect(FObj);
    Inc(rc.Left, ddx); Inc(rc.Right, ddx); Inc(rc.Top, ddy); Inc(rc.Bottom, ddy);
    PutObject(rc, False);
  end;
  Key := 0;
end;

{ sets the font of B for the cell and gives its text; False when the cell is empty }
function TFlatGrid.FitFont(B: TBGRABitmap; r, c: Integer; out txt: string; out wrap: Boolean): Boolean;
var
  st: TGridCellStyle;
  fs: TFontStyles;
begin
  txt := FModel.CellText(r, c);
  st := DefaultGridStyle;
  FModel.CellStyle(r, c, st);
  wrap := st.Wrap;
  Result := txt <> '';
  fs := [];
  if st.Bold then Include(fs, fsBold);
  if st.Italic then Include(fs, fsItalic);
  B.FontStyle := fs;
  if st.FontName <> '' then B.FontName := st.FontName else B.FontName := Theme.SansName;
  if st.FontSize > 0 then B.FontHeight := Max(6, Z(Round(st.FontSize * 96 / 72))) else B.FontHeight := Z(FFontSize);
end;

{ the width that shows the longest text of the column (what a double click on its border sets) }
procedure TFlatGrid.AutoFitColumn(c: Integer);
var
  r, lr, lc, w, best: Integer;
  txt: string;
  wrap: Boolean;
  B: TBGRABitmap;
begin
  if (FModel = nil) or (c < 0) or (c >= FModel.ColCount) then Exit;
  FModel.UsedExtent(lr, lc);
  B := TBGRABitmap.Create(1, 1);
  try
    best := 0;
    for r := 0 to Min(lr, FModel.RowCount - 1) do
      if FitFont(B, r, c, txt, wrap) and not wrap then
      begin
        w := B.TextSize(txt).cx + Z(12);
        if w > best then best := w;
      end;
  finally
    B.Free;
  end;
  if best = 0 then Exit;
  FModel.SetColWidth(c, Max(20, Min(700, Round(best * 100 / Max(1, Z(100))))));
  DiscardBitmap;
  Invalid;
end;

procedure TFlatGrid.WidenForFigure(r, c: Integer);
var
  w: Integer;
  txt: string;
  wrap: Boolean;
  B: TBGRABitmap;
begin
  if (FModel = nil) or (r < 0) or (c < 0) or (r >= FModel.RowCount) or (c >= FModel.ColCount) then Exit;
  if not FModel.CellIsFigure(r, c) then Exit;
  B := TBGRABitmap.Create(1, 1);
  try
    if not FitFont(B, r, c, txt, wrap) then Exit;
    w := B.TextSize(txt).cx + Z(12);
  finally
    B.Free;
  end;
  if w <= ColW(c) then Exit;
  FModel.SetColWidth(c, Min(700, Round(w * 100 / Max(1, Z(100))) + 1));
  DiscardBitmap;
  Invalid;
end;

{ the height that shows the tallest text of the row, wrapped text over several lines }
procedure TFlatGrid.AutoFitRow(r: Integer);
var
  c, lr, lc, h, best, cw: Integer;
  txt: string;
  wrap: Boolean;
  B: TBGRABitmap;
begin
  if (FModel = nil) or (r < 0) or (r >= FModel.RowCount) then Exit;
  FModel.UsedExtent(lr, lc);
  B := TBGRABitmap.Create(1, 1);
  try
    best := 0;
    for c := 0 to Min(lc, FModel.ColCount - 1) do
      if FitFont(B, r, c, txt, wrap) then
      begin
        if wrap then
        begin
          cw := Max(Z(20), ColW(c) - Z(8));
          h := B.TextSize(txt, cw).cy + Z(6);
        end
        else h := B.TextSize('Hg').cy + Z(6);
        if h > best then best := h;
      end;
  finally
    B.Free;
  end;
  if best = 0 then Exit;
  FModel.SetRowHeight(r, Max(10, Round(best * 100 / Max(1, Z(100)))));
  DiscardBitmap;
  Invalid;
end;

procedure TFlatGrid.AutoFitSelected(columns: Boolean; index: Integer);
var
  a, i, lr, lc, first, last: Integer;
  sel: TRect;
  among: Boolean;

  { the columns or rows area a takes whole; False when it is not of whole ones }
  function Whole(a: Integer): Boolean;
  begin
    sel := AreaAt(a);
    if columns then
    begin
      Result := (sel.Top = 0) and (sel.Bottom >= FModel.RowCount - 1);
      first := sel.Left; last := sel.Right;
    end
    else
    begin
      Result := (sel.Left = 0) and (sel.Right >= FModel.ColCount - 1);
      first := sel.Top; last := sel.Bottom;
    end;
  end;

begin
  if FModel = nil then Exit;
  among := False;
  for a := 0 to AreaCount - 1 do
    if Whole(a) and (index >= first) and (index <= last) then among := True;
  if not among then
  begin
    if columns then AutoFitColumn(index) else AutoFitRow(index);
    Exit;
  end;
  FModel.UsedExtent(lr, lc);
  for a := 0 to AreaCount - 1 do
    if Whole(a) then
      { beyond the last filled one there is nothing to fit; hidden ones stay hidden }
      if columns then
      begin
        for i := first to Min(last, lc) do
          if FModel.ColWidth(i) > 0 then AutoFitColumn(i);
      end
      else
        for i := first to Min(last, lr) do
          if FModel.RowHeight(i) > 0 then AutoFitRow(i);
end;

procedure TFlatGrid.FillToNeighbour;
var
  sel, dst: TRect;
  c, r, side: Integer;

  function FreeRow(row: Integer): Boolean;
  var
    k: Integer;
  begin
    for k := sel.Left to sel.Right do
      if FModel.EditText(row, k) <> '' then Exit(False);
    Result := True;
  end;

begin
  if (FModel = nil) or not Assigned(FOnFill) then Exit;
  sel := Selection;
  { the column to the left when it goes on below the selection, else the one to the right }
  side := -1;
  for c in [0, 1] do
  begin
    if c = 0 then r := sel.Left - 1 else r := sel.Right + 1;
    if (side < 0) and (r >= 0) and (r < FModel.ColCount) and (sel.Bottom + 1 < FModel.RowCount)
       and (FModel.EditText(sel.Bottom + 1, r) <> '') then side := r;
  end;
  if side < 0 then Exit;
  r := sel.Bottom;
  { as far as the neighbour goes, and no further than the cells below the selection are free }
  while (r + 1 < FModel.RowCount) and (FModel.EditText(r + 1, side) <> '') and FreeRow(r + 1) do Inc(r);
  if r = sel.Bottom then Exit;
  dst := sel;
  dst.Bottom := r;
  FOnFill(Self, sel, dst);
  SelectCell(sel.Top, sel.Left);
  SelectCell(r, sel.Right, True);
end;

{ on the border of the selected block, a few pixels either side (the fill handle keeps its corner) }
function TFlatGrid.OnSelectionEdge(X, Y: Integer): Boolean;
var
  a, b: TRect;
  sel: TRect;
  l, t, r, btm, d: Integer;
begin
  Result := False;
  if (FModel = nil) or (FSelectMode <> gsCells) or (X < FTitleW) or (Y < FTitleH) then Exit;
  sel := Selection;
  { whole rows and columns are not dragged }
  if (sel.Bottom >= FModel.RowCount - 1) or (sel.Right >= FModel.ColCount - 1) then Exit;
  BuildLayout;
  if not (CellRect(sel.Top, sel.Left, a) and CellRect(sel.Bottom, sel.Right, b)) then Exit;
  l := a.Left; t := a.Top; r := b.Right; btm := b.Bottom;
  d := Z(3);
  Result := (X >= l - d) and (X <= r + d) and (Y >= t - d) and (Y <= btm + d) and
    ((Abs(X - l) <= d) or (Abs(X - r) <= d) or (Abs(Y - t) <= d) or (Abs(Y - btm) <= d));
end;

procedure TFlatGrid.MoveTarget(r, c: Integer);
var
  h, w: Integer;
begin
  h := FFillSrc.Bottom - FFillSrc.Top;
  w := FFillSrc.Right - FFillSrc.Left;
  r := Max(0, Min(r - FGrabRow, FModel.RowCount - 1 - h));
  c := Max(0, Min(c - FGrabCol, FModel.ColCount - 1 - w));
  FFillDst := Rect(c, r, c + w, r + h);
  DiscardBitmap;
end;

procedure TFlatGrid.DblClick;
var
  p: TPoint;
  r, c, k: Integer;
  rc: TRect;
begin
  inherited DblClick;
  if FModel = nil then Exit;
  p := ScreenToClient(Mouse.CursorPos);
  { a divider goes }
  k := OnDivider(p.X, p.Y);
  if k > 0 then
  begin
    FDrag := 0;
    SetPane(0, 0);
    FModel.SetSplit(FModel.SplitRows * Ord(k = 2), FModel.SplitCols * Ord(k = 1));
    Invalid;
    Exit;
  end;
  { the fill handle: down as far as the column beside goes }
  if HandleRect(rc) and (p.X >= rc.Left - Z(2)) and (p.X <= rc.Right + Z(2)) and (p.Y >= rc.Top - Z(2)) and (p.Y <= rc.Bottom + Z(2)) then
  begin
    FDrag := 0;
    FillToNeighbour;
    Exit;
  end;
  { the border of a title: the size that fits }
  if FShowColTitles and FColSizing and (p.Y < FTitleH) and (p.X >= FTitleW) then
    for k := 0 to High(FAllCols) do
      if Abs(p.X - (FAllCols[k].Pos + FAllCols[k].Size)) <= Z(3) then
      begin
        FDrag := 0;
        AutoFitSelected(True, FAllCols[k].Index);
        Exit;
      end;
  if FShowRowTitles and FRowSizing and (p.X < FTitleW) and (p.Y >= FTitleH) then
    for k := 0 to High(FAllRows) do
      if Abs(p.Y - (FAllRows[k].Pos + FAllRows[k].Size)) <= Z(3) then
      begin
        FDrag := 0;
        AutoFitSelected(False, FAllRows[k].Index);
        Exit;
      end;
  if (p.X >= FTitleW) and (p.Y >= FTitleH) and (ObjectAt(p.X, p.Y) >= 0) then
  begin
    FDrag := 0;
    SetObj(ObjectAt(p.X, p.Y));
    if Assigned(FOnObjectDblClick) then FOnObjectDblClick(Self, FObj);
    Exit;
  end;
  if CellAt(p.X, p.Y, r, c) then
  begin
    if Assigned(FOnCellDblClick) then FOnCellDblClick(Self, r, c);
    BeginEdit;
  end;
end;

procedure TFlatGrid.Resize;
begin
  inherited Resize;
  Invalid;
end;

procedure TFlatGrid.DoExit;
begin
  inherited DoExit;
  DiscardBitmap;
end;

{ ---- pointing ---- }

function TFlatGrid.QueryPoint: Boolean;
begin
  Result := False;
  if Assigned(FOnQueryPoint) then FOnQueryPoint(Self, Result);
end;

procedure TFlatGrid.FirePoint(final: Boolean);
begin
  DiscardBitmap;
  if Assigned(FOnPoint) then
    FOnPoint(Self, Min(FPointAR, FPointR), Min(FPointAC, FPointC), Max(FPointAR, FPointR), Max(FPointAC, FPointC), final);
end;

procedure TFlatGrid.SetArrows(const a: array of TGridArrow);
var
  i: Integer;
begin
  SetLength(FArrows, Length(a));
  for i := 0 to High(a) do FArrows[i] := a[i];
  DiscardBitmap;
end;

function TFlatGrid.ArrowCount: Integer;
begin
  Result := Length(FArrows);
end;

{ one piece after another, each in its own look; the whole is placed as one text would be }
procedure TFlatGrid.DrawParts(B: TBGRABitmap; const rc: TRect; const st: TGridCellStyle; ts: TTextStyle; const tcol: TBGRAPixel);
var
  i, x, total: Integer;
  w: array of Integer;
  ink: TBGRAPixel;
  piece: TRect;

  procedure Use(k: Integer);
  var
    fs: TFontStyles;
  begin
    fs := [];
    if st.Parts[k].Bold then Include(fs, fsBold);
    if st.Parts[k].Italic then Include(fs, fsItalic);
    if st.Parts[k].Underline then Include(fs, fsUnderline);
    if st.Parts[k].Strike then Include(fs, fsStrikeOut);
    B.FontStyle := fs;
  end;

begin
  SetLength(w, Length(st.Parts));
  total := 0;
  for i := 0 to High(st.Parts) do
  begin
    Use(i);
    w[i] := B.TextSize(st.Parts[i].Text).cx;
    Inc(total, w[i]);
  end;
  x := rc.Left;
  if (ts.Alignment = taCenter) and (total < rc.Right - rc.Left) then x := (rc.Left + rc.Right - total) div 2
  else if (ts.Alignment = taRightJustify) and (total < rc.Right - rc.Left) then x := rc.Right - total;
  ts.Alignment := taLeftJustify;
  for i := 0 to High(st.Parts) do
  begin
    if x >= rc.Right then break;
    Use(i);
    if st.Parts[i].Color >= 0 then ink := RgbPix(st.Parts[i].Color) else ink := tcol;
    piece := Rect(x, rc.Top, Min(rc.Right, x + w[i] + Z(2)), rc.Bottom);
    B.TextRect(piece, piece.Left, piece.Top, st.Parts[i].Text, ts, ink);
    Inc(x, w[i]);
  end;
end;

procedure TFlatGrid.DrawSpark(B: TBGRABitmap; const rc: TRect; const st: TGridCellStyle);
var
  i, n, x0, y0, x1, y1, w, h: Integer;
  lo, hi, v, slot, x, y, base, px, py: Double;
  iHi, iLo, iFirst, iLast: Integer;
  joined: Boolean;
  line, mark: TBGRAPixel;

  function Marked(k: Integer): Boolean;
  begin
    Result := ((gsHigh in st.SparkMarks) and (st.Spark[k] = hi)) or ((gsLow in st.SparkMarks) and (st.Spark[k] = lo)) or
      ((gsFirst in st.SparkMarks) and (k = iFirst)) or ((gsLast in st.SparkMarks) and (k = iLast)) or
      ((gsNegative in st.SparkMarks) and (st.Spark[k] < 0));
  end;

  function Gap(k: Integer): Boolean;
  begin
    Result := IsNan(st.Spark[k]);
  end;

begin
  n := Length(st.Spark);
  x0 := rc.Left + Z(3);
  x1 := rc.Right - Z(4);
  y0 := rc.Top + Z(3);
  y1 := rc.Bottom - Z(4);
  w := x1 - x0;
  h := y1 - y0;
  if (n = 0) or (w < 4) or (h < 4) then Exit;
  iFirst := -1; iLast := -1; iHi := -1; iLo := -1;
  lo := 0; hi := 0;
  for i := 0 to n - 1 do
  begin
    if Gap(i) then continue;
    v := st.Spark[i];
    if iFirst < 0 then begin iFirst := i; lo := v; hi := v; end;
    iLast := i;
    if v < lo then lo := v;
    if v > hi then hi := v;
  end;
  if iFirst < 0 then Exit;
  if st.SparkColor >= 0 then line := RgbPix(st.SparkColor) else line := Pix(Theme.Accent);
  if st.SparkMarkColor >= 0 then mark := RgbPix(st.SparkMarkColor) else mark := line;
  slot := w / n;
  if st.SparkKind = 0 then
  begin
    { a line from the lowest to the highest value }
    joined := False;
    px := 0; py := 0;
    for i := 0 to n - 1 do
    begin
      if Gap(i) then continue;
      if n = 1 then x := x0 + w / 2 else x := x0 + w * i / (n - 1);
      if hi = lo then y := y0 + h / 2 else y := y1 - h * (st.Spark[i] - lo) / (hi - lo);
      if joined then B.DrawLineAntialias(px, py, x, y, line, Max(1.0, Z(13) / 10), True);
      px := x; py := y;
      joined := True;
    end;
    for i := 0 to n - 1 do
    begin
      if Gap(i) then continue;
      if not ((gsMarkers in st.SparkMarks) or Marked(i)) then continue;
      if n = 1 then x := x0 + w / 2 else x := x0 + w * i / (n - 1);
      if hi = lo then y := y0 + h / 2 else y := y1 - h * (st.Spark[i] - lo) / (hi - lo);
      if Marked(i) then B.FillEllipseAntialias(x, y, Z(2), Z(2), mark)
      else B.FillEllipseAntialias(x, y, Z(2), Z(2), line);
    end;
  end
  else
  begin
    { columns stand on zero; gain or loss are all the same height, up or down }
    if st.SparkKind = 2 then base := y0 + h / 2
    else if lo >= 0 then base := y1
    else if hi <= 0 then base := y0
    else base := y0 + h * hi / (hi - lo);
    for i := 0 to n - 1 do
    begin
      if Gap(i) or ((st.SparkKind = 2) and (st.Spark[i] = 0)) then continue;
      v := st.Spark[i];
      if st.SparkKind = 2 then
      begin
        if v > 0 then y := y0 else y := y1;
      end
      else if (lo >= 0) and (hi > 0) then
      begin
        { with nothing below zero the least still shows }
        if lo = hi then y := y0 else y := y1 - h * (0.15 + 0.85 * (v - lo) / (hi - lo));
      end
      else if hi <= 0 then
      begin
        if lo = 0 then y := base else y := y0 + h * v / lo;
      end
      else y := base - h * v / (hi - lo);
      if Marked(i) then B.FillRect(Round(x0 + slot * i), Round(Min(y, base)), Round(x0 + slot * (i + 1)) - 1, Round(Max(y, base)) + 1, mark, dmSet)
      else B.FillRect(Round(x0 + slot * i), Round(Min(y, base)), Round(x0 + slot * (i + 1)) - 1, Round(Max(y, base)) + 1, line, dmSet);
    end;
  end;
end;

procedure TFlatGrid.DrawArrows(B: TBGRABitmap);
var
  i: Integer;
  from_, to_, box: TRect;
  p: TBGRAPixel;
  x1, y1, x2, y2, dx, dy, len, head: Double;

  { the middle of a cell, or where it would be when it is scrolled out of sight }
  function Middle(r, c: Integer): TRect;
  var
    x, y: Integer;
  begin
    if SpanRect(r, c, r, c, Result) then exit;
    x := ColLeft(c) + ColW(c) div 2;
    y := FTitleH;
    if (Length(FRows) > 0) and (r > FRows[High(FRows)].Index) then y := Height;
    if SpanRect(r, FCols[0].Index, r, FCols[0].Index, box) then y := (box.Top + box.Bottom) div 2;
    Result := Rect(x, y, x, y);
  end;

begin
  if (Length(FArrows) = 0) or (Length(FCols) = 0) then exit;
  p := RgbPix($1F4FD8);
  for i := 0 to High(FArrows) do
    with FArrows[i] do
    begin
      if ((R1 <> R2) or (C1 <> C2)) and SpanRect(R1, C1, R2, C2, box) then
        B.Rectangle(box.Left, box.Top, box.Right, box.Bottom, p, dmSet);
      from_ := Middle(R1, C1);
      to_ := Middle(Row, Col);
      x1 := (from_.Left + from_.Right) / 2; y1 := (from_.Top + from_.Bottom) / 2;
      x2 := (to_.Left + to_.Right) / 2; y2 := (to_.Top + to_.Bottom) / 2;
      dx := x2 - x1; dy := y2 - y1;
      len := Sqrt(dx * dx + dy * dy);
      if len < 1 then continue;
      dx := dx / len; dy := dy / len;
      head := Z(9);
      B.FillEllipseAntialias(x1, y1, Z(3), Z(3), p);
      B.DrawLineAntialias(x1, y1, x2 - dx * head, y2 - dy * head, p, Max(1, Z(1)) + 0.4);
      B.FillPolyAntialias([PointF(x2, y2), PointF(x2 - dx * head - dy * head * 0.45, y2 - dy * head + dx * head * 0.45),
        PointF(x2 - dx * head + dy * head * 0.45, y2 - dy * head - dx * head * 0.45)], p);
    end;
end;

procedure TFlatGrid.SetHighlights(const h: array of TGridHighlight);
var
  i: Integer;
begin
  SetLength(FHighlights, Length(h));
  for i := 0 to High(h) do FHighlights[i] := h[i];
  DiscardBitmap;
end;

procedure TFlatGrid.EndPoint;
begin
  if FPointing then begin FPointing := False; DiscardBitmap; end;
end;

procedure TFlatGrid.PointTo(r, c: Integer; extend: Boolean);
begin
  if FModel = nil then Exit;
  r := Max(0, Min(r, FModel.RowCount - 1));
  c := Max(0, Min(c, FModel.ColCount - 1));
  if (not FPointing) or (not extend) then
  begin
    FPointing := True;
    FPointAR := r;
    FPointAC := c;
  end;
  FPointR := r;
  FPointC := c;
  ShowCell(r, c);
  FirePoint(not FPointDrag);
end;

procedure TFlatGrid.PointMove(dr, dc: Integer; extend: Boolean);
var
  r, c: Integer;
begin
  if FModel = nil then Exit;
  if FPointing then begin r := FPointR; c := FPointC; end else begin r := FRow; c := FCol; end;
  PointTo(r + dr, c + dc, extend and FPointing);
end;

function TFlatGrid.GetEnterMode: Boolean;
begin
  Result := FEditing and FEditOnType;
end;

procedure TFlatGrid.RefocusEditor(Data: PtrInt);
begin
  if FEditing and FEditor.CanFocus and not FEditor.Focused then
  begin
    FEditor.SetFocus;
    FEditor.SelStart := Length(FEditor.Text);
  end;
end;

{ ---- the editor ---- }

procedure TFlatGrid.BeginEdit(const initial: string; replace: Boolean);
var
  rc: TRect;
  r, c: Integer;
  st: TGridCellStyle;
begin
  if (FModel = nil) or FReadOnly or FEditing then Exit;
  r := FRow; c := FCol;
  if not FModel.CanEdit(r, c) then Exit;
  if not CellRect(r, c, rc) then begin ShowCell(r, c); if not CellRect(r, c, rc) then Exit; end;
  FEditR := r; FEditC := c;
  st := DefaultGridStyle;
  FModel.CellStyle(r, c, st);
  FEditor.Font.Name := Theme.SansName;
  FEditor.Font.Height := -Z(FFontSize);
  FEditor.Color := Theme.Bg;
  FEditor.Font.Color := Theme.Text;
  if replace then FEditor.Text := initial else FEditor.Text := FModel.EditText(r, c) + initial;
  FEditor.SetBounds(rc.Left + 2, rc.Top + 2, Max(Z(60), rc.Right - rc.Left - 3), Max(Z(16), rc.Bottom - rc.Top - 4));
  FEditor.Visible := True;
  FEditing := True;
  FEditOnType := replace;
  FEditor.SetFocus;
  FEditor.SelStart := Length(FEditor.Text);
  FEditor.SelLength := 0;
  DiscardBitmap;
  if Assigned(FOnEditState) then FOnEditState(Self);
end;

procedure TFlatGrid.CommitEdit;
var
  s: string;
  ok: Boolean;
begin
  if not FEditing then Exit;
  FEditing := False;
  FPointing := False;
  SetLength(FHighlights, 0);
  s := FEditor.Text;
  FEditor.Visible := False;
  ok := FModel.SetCellText(FEditR, FEditC, s);
  if ok and Assigned(FOnEdited) then FOnEdited(Self, FEditR, FEditC);
  if Visible and CanFocus then SetFocus;
  Invalid;
  if Assigned(FOnEditState) then FOnEditState(Self);
end;

procedure TFlatGrid.CancelEdit;
begin
  if not FEditing then Exit;
  FEditing := False;
  FPointing := False;
  SetLength(FHighlights, 0);
  FEditor.Visible := False;
  if Visible and CanFocus then SetFocus;
  DiscardBitmap;
  if Assigned(FOnEditState) then FOnEditState(Self);
end;

procedure TFlatGrid.EditorKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
var
  dr, dc: Integer;
begin
  if Assigned(FOnEditorKey) then
  begin
    FOnEditorKey(Self, Key, Shift);
    if Key = 0 then Exit;
  end;
  { in enter mode the arrows point at a cell when the text allows an address there }
  if FEditOnType and (Key in [VK_UP, VK_DOWN, VK_LEFT, VK_RIGHT]) and QueryPoint then
  begin
    case Key of
      VK_UP: PointMove(-1, 0, ssShift in Shift);
      VK_DOWN: PointMove(1, 0, ssShift in Shift);
      VK_LEFT: PointMove(0, -1, ssShift in Shift);
      VK_RIGHT: PointMove(0, 1, ssShift in Shift);
    end;
    Key := 0;
    Exit;
  end;
  dr := 0; dc := 0;
  case Key of
    VK_ESCAPE: begin CancelEdit; Key := 0; Exit; end;
    VK_RETURN: if ssShift in Shift then dr := -1 else dr := 1;
    VK_TAB: if ssShift in Shift then dc := -1 else dc := 1;
    VK_UP: if FEditOnType then dr := -1 else Exit;
    VK_DOWN: if FEditOnType then dr := 1 else Exit;
    VK_LEFT: if FEditOnType then dc := -1 else Exit;
    VK_RIGHT: if FEditOnType then dc := 1 else Exit;
  else
    begin
      { editing the text: the arrows move inside it from now on }
      if (Key = VK_BACK) or (Key = VK_DELETE) or (Key = VK_HOME) or (Key = VK_END) then FEditOnType := False;
      Exit;
    end;
  end;
  Key := 0;
  CommitEdit;
  Advance(FEditR, FEditC, dr, dc);
end;

procedure TFlatGrid.EditorChanged(Sender: TObject);
var
  rc: TRect;
  w: Integer;
  bmp: TBGRABitmap;
begin
  { the editor grows to the right with what is typed }
  if FEditing and CellRect(FEditR, FEditC, rc) then
  begin
    bmp := TBGRABitmap.Create(1, 1);
    try
      bmp.FontName := Theme.SansName;
      bmp.FontHeight := Z(FFontSize);
      w := bmp.TextSize(FEditor.Text).cx + Z(24);
    finally
      bmp.Free;
    end;
    w := Max(w, rc.Right - rc.Left - 3);
    w := Min(w, Width - rc.Left - BarSpace - Z(4));
    if w <> FEditor.Width then FEditor.Width := Max(Z(60), w);
  end;
  if Assigned(FOnEditChange) then FOnEditChange(Self);
end;

procedure TFlatGrid.EditorExit(Sender: TObject);
begin
  if FPointDrag then begin Application.QueueAsyncCall(@RefocusEditor, 0); Exit; end;
  if FEditing then CommitEdit;
end;

end.
