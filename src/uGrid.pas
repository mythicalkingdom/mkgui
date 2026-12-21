unit uGrid;
{$mode objfpc}{$H+}
{ A grid of cells for any rows-and-columns data: a spreadsheet, a table of a database, a log.  The grid knows nothing about where
  the data is: it asks a TGridModel for the text, the look, the sizes and the merged cells of what it has to show, and tells it
  what the user typed.  Only the cells in view are asked for, so a model of a million rows costs nothing until it is looked at.

  Rows and columns count from 0.  Sizes are in 96 dpi pixels (the grid scales them to the screen).

  The grid has: titles on the columns and rows (letters and numbers unless the model says otherwise), frozen rows and columns,
  merged cells, a selection (a block of cells, or whole rows for browsing), keys and mouse, thin scroll bars, column and row
  sizing with the mouse, and a cell editor (typing, F2, double click) when the model allows editing. }

interface

uses
  Classes, SysUtils, Graphics, Controls, Forms, StdCtrls, ExtCtrls, LCLType, LMessages, Math, Types,
  BGRABitmap, BGRABitmapTypes, BGRAVirtualScreen, uTheme;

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
  end;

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
    { the look of a cell; st arrives as the default (DefaultGridStyle) }
    procedure CellStyle(r, c: Integer; var st: TGridCellStyle); virtual;
    { for Ctrl+arrow: stops at the edge of a block of cells that have something in them }
    function CellIsEmpty(r, c: Integer): Boolean; virtual;
    { the cell that holds the content of a merged area; False when the cell is on its own }
    function MergeAt(r, c: Integer; out r1, c1, r2, c2: Integer): Boolean; virtual;
    { a small button at the right of a cell (a filter or sort drop-down in a title cell): 0 none, 1 shown, 2 shown and in use }
    function CellButton(r, c: Integer): Integer; virtual;
    { a note on the cell: a small red corner mark, and the text shown as a hint when the pointer rests on it ('' none) }
    function CellNote(r, c: Integer): string; virtual;
    function ColWidth(c: Integer): Integer; virtual;
    function RowHeight(r: Integer): Integer; virtual;
    function ColTitle(c: Integer): string; virtual;
    function RowTitle(r: Integer): string; virtual;
    function FrozenRows: Integer; virtual;
    function FrozenCols: Integer; virtual;
    { the last cell that has something in it: Ctrl+End }
    procedure UsedExtent(out lastRow, lastCol: Integer); virtual;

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
  { a block of cells to show with a colour round it ($RRGGBB), as the references of a formula that is being typed }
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

  TGridSpan = record
    Index, Pos, Size: Integer;
  end;
  TGridSpans = array of TGridSpan;

  TFlatGrid = class(TBGRAVirtualScreen)
  private
    FModel: TGridModel;
    FRow, FCol, FAnchorR, FAnchorC: Integer;
    FTopRow, FLeftCol: Integer;
    FShowColTitles, FShowRowTitles: Boolean;
    FSelectMode: TGridSelectMode;
    FReadOnly, FOverflowText, FColSizing, FRowSizing: Boolean;
    FFontSize: Integer;
    FCols, FRows: TGridSpans;
    FLayoutOk: Boolean;
    FTitleW, FTitleH: Integer;
    FDrag: Integer;               { 0 none, 1 selecting, 2 column size, 3 row size, 4 bar v, 5 bar h, 6 column titles, 7 row titles, 8 pointing, 9 fill handle }
    FDragIndex, FDragStart, FDragOrigin: Integer;
    FEditor: TEdit;
    FEditing, FEditOnType: Boolean;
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
    FZoom: Integer;
    FOnZoom: TNotifyEvent;
    FHighlights: array of TGridHighlight;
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
    FEdgePx, FEdgeTicks: Integer;     { how far past the edge the mouse is (pixels), and how many timer ticks it has stayed there }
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
    function FitFont(B: TBGRABitmap; r, c: Integer; out txt: string; out wrap: Boolean): Boolean;
    procedure SetZoom(v: Integer);
    function ButtonRect(const rc: TRect): TRect;
    function Z(n: Integer): Integer;            { a size in 96 dpi pixels, scaled to the screen and the zoom }
    function RowH(r: Integer): Integer;
    function ColW(c: Integer): Integer;
    function RowOf(y: Integer): Integer;
    function ColOf(x: Integer): Integer;
    function SpanOf(const a: TGridSpans; i: Integer; out p: TGridSpan): Boolean;
    function BarV(out trackTop, trackBottom, thumbTop, thumbBottom: Integer): Boolean;
    function BarH(out trackLeft, trackRight, thumbLeft, thumbRight: Integer): Boolean;
    procedure Redraw(Sender: TObject; B: TBGRABitmap);
    procedure DrawCell(B: TBGRABitmap; r, c: Integer; const rc: TRect; const sel: TRect; focus: Boolean);
    procedure DrawTitles(B: TBGRABitmap; const sel: TRect);
    procedure DrawBars(B: TBGRABitmap);
    procedure DrawHighlights(B: TBGRABitmap);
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
    procedure AutoFitRow(r: Integer);
    procedure SelectAll;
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
    property EnterMode: Boolean read GetEnterMode;     { the editor was started by typing: arrows leave it }
    { keys, for the program and for tests }
    procedure PressKey(Key: Word; Shift: TShiftState = []);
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
    property OnZoom: TNotifyEvent read FOnZoom write FOnZoom;       { the zoom changed (also with Ctrl and the wheel) }
    property Zoom: Integer read FZoom write SetZoom;       { percent, 25 to 400: sizes, fonts and the titles follow }
    property FontSize: Integer read FFontSize write SetFontSize;                  { 96 dpi pixels }
    property OnSelect: TNotifyEvent read FOnSelect write FOnSelect;
    property OnTitleClick: TGridTitleEvent read FOnTitleClick write FOnTitleClick;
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

implementation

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

procedure TGridModel.UsedExtent(out lastRow, lastCol: Integer);
begin
  lastRow := RowCount - 1;
  lastCol := ColCount - 1;
end;

function TGridModel.CanEdit(r, c: Integer): Boolean;
begin
  Result := False;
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
  end;
  Invalid;
end;

procedure TFlatGrid.SetModel(v: TGridModel);
begin
  if FModel = v then Exit;
  if FModel <> nil then FModel.RemoveListener(@ModelChanged);
  FModel := v;
  if FModel <> nil then FModel.AddListener(@ModelChanged);
  FRow := 0; FCol := 0; FAnchorR := 0; FAnchorC := 0;
  FTopRow := FrozenR; FLeftCol := FrozenC;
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
  i, x, y, n, fr, fc, digits: Integer;
  bmp: TBGRABitmap;

  procedure AddCol(c: Integer);
  begin
    if Length(FCols) <= n then SetLength(FCols, n + 16);
    FCols[n].Index := c; FCols[n].Pos := x; FCols[n].Size := ColW(c);
    Inc(x, FCols[n].Size); Inc(n);
  end;

  procedure AddRow(r: Integer);
  begin
    if Length(FRows) <= n then SetLength(FRows, n + 16);
    FRows[n].Index := r; FRows[n].Pos := y; FRows[n].Size := RowH(r);
    Inc(y, FRows[n].Size); Inc(n);
  end;

begin
  if FLayoutOk then Exit;
  FLayoutOk := True;
  SetLength(FCols, 0);
  SetLength(FRows, 0);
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
  fr := FrozenR;
  fc := FrozenC;
  x := FTitleW; n := 0;
  for i := 0 to fc - 1 do begin if x >= Width then Break; AddCol(i); end;
  i := Max(FLeftCol, fc);
  while (i < FModel.ColCount) and (x < Width) do begin AddCol(i); Inc(i); end;
  SetLength(FCols, n);
  y := FTitleH; n := 0;
  for i := 0 to fr - 1 do begin if y >= Height then Break; AddRow(i); end;
  i := Max(FTopRow, fr);
  while (i < FModel.RowCount) and (y < Height) do begin AddRow(i); Inc(i); end;
  SetLength(FRows, n);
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
  for k := 0 to High(FCols) do
    if (X >= FCols[k].Pos) and (X < FCols[k].Pos + FCols[k].Size) then c := FCols[k].Index;
  for k := 0 to High(FRows) do
    if (Y >= FRows[k].Pos) and (Y < FRows[k].Pos + FRows[k].Size) then r := FRows[k].Index;
  Result := (r >= 0) and (c >= 0);
end;

function TFlatGrid.RowOf(y: Integer): Integer;
var
  k: Integer;
begin
  Result := -1;
  BuildLayout;
  for k := 0 to High(FRows) do
    if (y >= FRows[k].Pos) and (y < FRows[k].Pos + FRows[k].Size) then Result := FRows[k].Index;
end;

function TFlatGrid.ColOf(x: Integer): Integer;
var
  k: Integer;
begin
  Result := -1;
  BuildLayout;
  for k := 0 to High(FCols) do
    if (x >= FCols[k].Pos) and (x < FCols[k].Pos + FCols[k].Size) then Result := FCols[k].Index;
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

procedure TFlatGrid.Redraw(Sender: TObject; B: TBGRABitmap);
var
  k, m, r, c, r1, c1, r2, c2: Integer;
  rc: TRect;
  sel: TRect;
  done: array of Int64;
  nd, key: Int64;
  seen: Boolean;
  i: Integer;
  pass: Integer;
begin
  B.Fill(Pix(Theme.Bg));
  B.FontQuality := fqFineAntialiasing;
  B.FontName := Theme.SansName;
  if FModel = nil then Exit;
  BuildLayout;
  sel := Selection;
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
  { the lines between the frozen part and the rest }
  if (FrozenC > 0) and (FrozenC < Length(FCols)) then
    B.DrawLineAntialias(FCols[FrozenC].Pos, FTitleH, FCols[FrozenC].Pos, Height, Pix(Theme.Muted), 1);
  if (FrozenR > 0) and (FrozenR < Length(FRows)) then
    B.DrawLineAntialias(FTitleW, FRows[FrozenR].Pos, Width, FRows[FrozenR].Pos, Pix(Theme.Muted), 1);
  DrawHighlights(B);
  DrawFill(B);
  DrawTitles(B, sel);
  DrawBars(B);
end;

procedure TFlatGrid.DrawCell(B: TBGRABitmap; r, c: Integer; const rc: TRect; const sel: TRect; focus: Boolean);
var
  st: TGridCellStyle;
  txt: string;
  ts: TTextStyle;
  tr, clip: TRect;
  tcol: TBGRAPixel;
  fs: TFontStyles;
  inSel: Boolean;
  tw, nc, k, x: Integer;
  r1, c1, r2, c2: Integer;
  a, b2: TBGRAPixel;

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
  { the merged area counts as selected when its cell is }
  if FModel.MergeAt(r, c, r1, c1, r2, c2) then
    inSel := not ((c2 < sel.Left) or (c1 > sel.Right) or (r2 < sel.Top) or (r1 > sel.Bottom));
  if st.BackColor >= 0 then B.FillRect(rc.Left, rc.Top, rc.Right, rc.Bottom, RgbPix(st.BackColor), dmSet)
  else B.FillRect(rc.Left, rc.Top, rc.Right, rc.Bottom, Pix(Theme.Bg), dmSet);
  { the grid lines }
  B.FillRect(rc.Left, rc.Bottom - 1, rc.Right, rc.Bottom, Pix(Theme.Line), dmSet);
  B.FillRect(rc.Right - 1, rc.Top, rc.Right, rc.Bottom, Pix(Theme.Line), dmSet);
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
    tr := Rect(rc.Left + Z(4) + Z(st.Indent), rc.Top + Z(1), rc.Right - Z(4), rc.Bottom - Z(1));
    if FModel.CellButton(r, c) > 0 then tr.Right := Min(tr.Right, ButtonRect(rc).Left - Z(2));
    { text that is wider than its cell runs over the empty cells on its right }
    if FOverflowText and (not st.Wrap) and (ts.Alignment = taLeftJustify) and (not FModel.MergeAt(r, c, r1, c1, r2, c2)) then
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
    B.TextRect(clip, clip.Left, clip.Top, txt, ts, tcol);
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
  if (not FFillHandle) or (FModel = nil) or FEditing or (FSelectMode <> gsCells) then Exit;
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
  if FDrag = 9 then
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
    for k := 0 to High(FCols) do
    begin
      i := FCols[k].Index;
      hot := (i >= sel.Left) and (i <= sel.Right);
      rc := Rect(FCols[k].Pos, 0, FCols[k].Pos + FCols[k].Size, FTitleH);
      if hot then B.FillRect(rc.Left, rc.Top, rc.Right, rc.Bottom, Pix(Theme.AccentSoft), dmSet);
      B.FillRect(rc.Right - 1, rc.Top, rc.Right, rc.Bottom, Pix(Theme.Line), dmSet);
      s := FModel.ColTitle(i);
      if hot then bg := Pix(Theme.Accent) else bg := Pix(Theme.Muted);
      B.TextRect(rc, rc.Left, rc.Top, s, ts, bg);
    end;
    B.FillRect(0, FTitleH - 1, Width, FTitleH, Pix(Theme.Line), dmSet);
  end;
  if FShowRowTitles then
  begin
    B.FillRect(0, FTitleH, FTitleW, Height, Pix(Theme.Panel), dmSet);
    for k := 0 to High(FRows) do
    begin
      i := FRows[k].Index;
      hot := (i >= sel.Top) and (i <= sel.Bottom);
      rc := Rect(0, FRows[k].Pos, FTitleW, FRows[k].Pos + FRows[k].Size);
      if hot then B.FillRect(rc.Left, rc.Top, rc.Right, rc.Bottom, Pix(Theme.AccentSoft), dmSet);
      B.FillRect(rc.Left, rc.Bottom - 1, rc.Right, rc.Bottom, Pix(Theme.Line), dmSet);
      s := FModel.RowTitle(i);
      if hot then bg := Pix(Theme.Accent) else bg := Pix(Theme.Muted);
      B.TextRect(rc, rc.Left, rc.Top, s, ts, bg);
    end;
    B.FillRect(FTitleW - 1, 0, FTitleW, Height, Pix(Theme.Line), dmSet);
  end;
  if FShowColTitles and FShowRowTitles then B.FillRect(0, 0, FTitleW, FTitleH, Pix(Theme.Panel), dmSet);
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
  trackBottom := Height - Z(10);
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
  trackRight := Width - Z(10);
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
  p: TBGRAPixel;
begin
  p := Pix(Theme.Muted);
  p.alpha := 150;
  if BarV(a, b2, c, d) then
    B.FillRoundRectAntialias(Width - Z(8), c, Width - Z(3), d, Z(2), Z(2), p);
  if BarH(a, b2, c, d) then
    B.FillRoundRectAntialias(c, Height - Z(8), d, Height - Z(3), Z(2), Z(2), p);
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
  avail := Height - FTitleH - Z(10);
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
  avail := Width - FTitleW - Z(10);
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
        if FRows[k].Pos + FRows[k].Size <= Height - Z(10) then last := FRows[k].Index;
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
        if FCols[k].Pos + FCols[k].Size <= Width - Z(10) then last := FCols[k].Index;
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
  if not extend then Origin(r, c);
  FRow := r;
  FCol := c;
  if not extend then begin FAnchorR := r; FAnchorC := c; end;
  ShowCell(r, c);
  DiscardBitmap;
  if Assigned(FOnSelect) then FOnSelect(Self);
end;

procedure TFlatGrid.SelectAll;
begin
  if FModel = nil then Exit;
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

procedure TFlatGrid.KeyDown(var Key: Word; Shift: TShiftState);
var
  ext, ctrl: Boolean;
  r, c, page, k, h, lr, lc: Integer;
  p: TPoint;
  r1, c1, r2, c2: Integer;
begin
  inherited KeyDown(Key, Shift);
  if (FModel = nil) or FEditing then Exit;
  ext := ssShift in Shift;
  ctrl := ssCtrl in Shift;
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
  Key := 0;
  MoveActive(r, c, ext);
end;

procedure TFlatGrid.UTF8KeyPress(var UTF8Key: TUTF8Char);
begin
  inherited UTF8KeyPress(UTF8Key);
  if (FModel = nil) or FEditing or (UTF8Key = '') then Exit;
  if (Length(UTF8Key) = 1) and (UTF8Key[1] < #32) then Exit;
  if (Length(UTF8Key) = 1) and (UTF8Key[1] = #127) then Exit;
  TypeText(UTF8Key);
  UTF8Key := '';
end;

procedure TFlatGrid.TypeText(const s: string);
begin
  BeginEdit(s, True);
  if FEditing then FEditOnType := True;
end;

function TFlatGrid.DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean;
begin
  Result := True;
  if FModel = nil then Exit;
  if ssCtrl in Shift then
    Zoom := FZoom + Sign(WheelDelta) * 10
  else if ssShift in Shift then
    SetLeft(FLeftCol - Sign(WheelDelta) * 2)
  else
    SetTop(FTopRow - Sign(WheelDelta) * 3);
end;

function TFlatGrid.DoMouseWheelHorz(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean;
begin
  Result := True;
  if FModel <> nil then SetLeft(FLeftCol + Sign(WheelDelta) * 2);
end;

{ ---- mouse ---- }

procedure TFlatGrid.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  r, c, k, a, b, t1, t2: Integer;
  rc: TRect;
begin
  inherited MouseDown(Button, Shift, X, Y);
  if FModel = nil then Exit;
  if Button <> mbLeft then begin if not Focused then SetFocus; Exit; end;
  BuildLayout;
  if (not FEditing) and HandleRect(rc) and (X >= rc.Left - Z(2)) and (X <= rc.Right + Z(2)) and (Y >= rc.Top - Z(2)) and (Y <= rc.Bottom + Z(2)) then
  begin
    FDrag := 9;
    FFillSrc := Selection;
    FFillDst := FFillSrc;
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
  if BarV(a, b, t1, t2) and (X >= Width - Z(12)) and (Y >= a) and (Y <= b) then
  begin
    FDrag := 4;
    FDragStart := Y - t1;
    if (Y < t1) or (Y > t2) then FDragStart := (t2 - t1) div 2;
    MouseMove(Shift, X, Y);
    Exit;
  end;
  if BarH(a, b, t1, t2) and (Y >= Height - Z(12)) and (X >= a) and (X <= b) then
  begin
    FDrag := 5;
    FDragStart := X - t1;
    if (X < t1) or (X > t2) then FDragStart := (t2 - t1) div 2;
    MouseMove(Shift, X, Y);
    Exit;
  end;
  { column and row titles: a border to size, the title to select }
  if FShowColTitles and (Y < FTitleH) and (X >= FTitleW) then
  begin
    for k := 0 to High(FCols) do
      if FColSizing and (Abs(X - (FCols[k].Pos + FCols[k].Size)) <= Z(3)) then
      begin
        if Assigned(FOnSizeBegin) then FOnSizeBegin(Self);
        FDrag := 2; FDragIndex := FCols[k].Index; FDragStart := X; FDragOrigin := FCols[k].Size;
        Exit;
      end;
    c := ColOf(X);
    if c >= 0 then
    begin
      FDrag := 6;
      FDragIndex := c;
      FAnchorC := c; FAnchorR := 0; FRow := FModel.RowCount - 1; FCol := c;
      if ssShift in Shift then begin FAnchorC := FAnchorC; end;
      if FSelectMode = gsCells then
      begin
        FAnchorR := 0;
        FRow := FModel.RowCount - 1;
        FCol := c;
        { the active cell stays in view: its row is the top one }
        FRow := Max(0, Min(FRow, FModel.RowCount - 1));
      end;
      DiscardBitmap;
      if Assigned(FOnSelect) then FOnSelect(Self);
    end;
    Exit;
  end;
  if FShowRowTitles and (X < FTitleW) and (Y >= FTitleH) then
  begin
    for k := 0 to High(FRows) do
      if FRowSizing and (Abs(Y - (FRows[k].Pos + FRows[k].Size)) <= Z(3)) then
      begin
        if Assigned(FOnSizeBegin) then FOnSizeBegin(Self);
        FDrag := 3; FDragIndex := FRows[k].Index; FDragStart := Y; FDragOrigin := FRows[k].Size;
        Exit;
      end;
    r := RowOf(Y);
    if r >= 0 then
    begin
      FDrag := 7;
      FDragIndex := r;
      FAnchorR := r; FAnchorC := 0; FRow := r; FCol := FModel.ColCount - 1;
      if FSelectMode = gsRows then begin FCol := 0; end;
      DiscardBitmap;
      if Assigned(FOnSelect) then FOnSelect(Self);
    end;
    Exit;
  end;
  if CellAt(X, Y, r, c) then
  begin
    FDrag := 1;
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
  case FDrag of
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
      if FShowColTitles and (Y < FTitleH) and FColSizing then
        for k := 0 to High(FCols) do
          if Abs(X - (FCols[k].Pos + FCols[k].Size)) <= Z(3) then near := True;
      if HandleRect(hr) and (X >= hr.Left - Z(2)) and (X <= hr.Right + Z(2)) and (Y >= hr.Top - Z(2)) and (Y <= hr.Bottom + Z(2)) then Cursor := crCross
      else if near then Cursor := crSizeWE
      else
      begin
        if FShowRowTitles and (X < FTitleW) and FRowSizing then
          for k := 0 to High(FRows) do
            if Abs(Y - (FRows[k].Pos + FRows[k].Size)) <= Z(3) then near := True;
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
  if (FModel = nil) or not (FDrag in [1, 8, 9]) then begin FTimer.Enabled := False; Exit; end;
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
    r := RowOf(Min(Max(FLastY, FTitleH + 1), Height - 1));
    c := ColOf(Min(Max(FLastX, FTitleW + 1), Width - 1));
    if (r >= 0) and (c >= 0) then
    begin
      if FDrag = 9 then FillTarget(r, c) else if (r <> FPointR) or (c <> FPointC) then PointTo(r, c, True);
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

procedure TFlatGrid.DblClick;
var
  p: TPoint;
  r, c, k: Integer;
begin
  inherited DblClick;
  if FModel = nil then Exit;
  p := ScreenToClient(Mouse.CursorPos);
  { the border of a title: the size that fits }
  if FShowColTitles and FColSizing and (p.Y < FTitleH) and (p.X >= FTitleW) then
    for k := 0 to High(FCols) do
      if Abs(p.X - (FCols[k].Pos + FCols[k].Size)) <= Z(3) then
      begin
        FDrag := 0;
        AutoFitColumn(FCols[k].Index);
        Exit;
      end;
  if FShowRowTitles and FRowSizing and (p.X < FTitleW) and (p.Y >= FTitleH) then
    for k := 0 to High(FRows) do
      if Abs(p.Y - (FRows[k].Pos + FRows[k].Size)) <= Z(3) then
      begin
        FDrag := 0;
        AutoFitRow(FRows[k].Index);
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
  SelectCell(FEditR + dr, FEditC + dc);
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
    w := Min(w, Width - rc.Left - Z(14));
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
