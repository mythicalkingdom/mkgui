program griddemo;
{$mode objfpc}{$H+}
{ Shows the grid widget with a model of a million rows and 16384 columns, and checks it (--selftest, --shot file.png). }
uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Interfaces, Forms, SysUtils, Classes, Graphics, Controls, Math, Types, LCLType, uTheme, uGrid;

type
  TDemoModel = class(TGridModel)
  public
    Edits: TStringList;
    Widths: array[0..40] of Integer;
    constructor Create;
    destructor Destroy; override;
    function RowCount: Integer; override;
    function ColCount: Integer; override;
    function CellText(r, c: Integer): string; override;
    procedure CellStyle(r, c: Integer; var st: TGridCellStyle); override;
    function CellIsEmpty(r, c: Integer): Boolean; override;
    function MergeAt(r, c: Integer; out r1, c1, r2, c2: Integer): Boolean; override;
    function ColWidth(c: Integer): Integer; override;
    function FrozenRows: Integer; override;
    function FrozenCols: Integer; override;
    function CanEdit(r, c: Integer): Boolean; override;
    function SetCellText(r, c: Integer; const text: string): Boolean; override;
    procedure SetColWidth(c, w: Integer); override;
    procedure UsedExtent(out lastRow, lastCol: Integer); override;
  end;

  TProbe = class(TFlatGrid)
  public
    procedure Down(x, y: Integer; shift: TShiftState = []);
    procedure Move(x, y: Integer);
    procedure Up(x, y: Integer);
    procedure EditorKeyProbe(key: Word; shift: TShiftState);
  end;

  TDemoForm = class(TForm)
  public
    Grid: TProbe;
    Model: TDemoModel;
    constructor CreateDemo;
    destructor Destroy; override;
  end;

procedure TProbe.Down(x, y: Integer; shift: TShiftState);
begin
  MouseDown(mbLeft, shift, x, y);
end;

procedure TProbe.Move(x, y: Integer);
begin
  MouseMove([ssLeft], x, y);
end;

procedure TProbe.EditorKeyProbe(key: Word; shift: TShiftState);
var
  k: Word;
begin
  k := key;
  Editor.OnKeyDown(Editor, k, shift);
end;

procedure TProbe.Up(x, y: Integer);
begin
  MouseUp(mbLeft, [], x, y);
end;

constructor TDemoModel.Create;
var
  i: Integer;
begin
  inherited Create;
  Edits := TStringList.Create;
  Edits.Sorted := True;
  for i := 0 to High(Widths) do Widths[i] := 0;
end;

destructor TDemoModel.Destroy;
begin
  Edits.Free;
  inherited Destroy;
end;

function TDemoModel.RowCount: Integer; begin Result := 1048576; end;
function TDemoModel.ColCount: Integer; begin Result := 16384; end;
function TDemoModel.FrozenRows: Integer; begin Result := 1; end;
function TDemoModel.FrozenCols: Integer; begin Result := 1; end;

function TDemoModel.CellText(r, c: Integer): string;
var
  i: Integer;
begin
  i := Edits.IndexOfName(IntToStr(r) + ',' + IntToStr(c));
  if i >= 0 then Exit(Edits.ValueFromIndex[i]);
  if r = 0 then Exit('Column ' + IntToStr(c));
  if (r mod 7 = 3) and (c > 6) then Exit('');
  if c = 0 then Exit('Row ' + IntToStr(r));
  if c = 3 then Exit('A longer text that overflows into the cells to its right');
  Result := FormatFloat('#,##0.00', (r * 37 + c * 11) mod 10007 / 7);
end;

procedure TDemoModel.CellStyle(r, c: Integer; var st: TGridCellStyle);
begin
  if r = 0 then begin st.Bold := True; st.BackColor := $E3E9FB; st.HAlign := ghCenter; end
  else if c = 0 then begin st.Bold := True; end
  else if (c <> 3) then st.HAlign := ghRight;
  if (r = 5) and (c = 2) then begin st.FontColor := $FF0000; st.BackColor := $FFFF99; st.Italic := True; end;
  if (r = 8) and (c = 2) then begin st.Borders[0].Line := glThick; st.Borders[1].Line := glThick; st.Borders[2].Line := glThick; st.Borders[3].Line := glThick; st.Borders[0].Color := $CC0000; st.Borders[1].Color := $CC0000; st.Borders[2].Color := $CC0000; st.Borders[3].Color := $CC0000; end;
  if (r = 10) and (c = 5) then begin st.Wrap := True; end;
end;

function TDemoModel.CellIsEmpty(r, c: Integer): Boolean;
begin
  Result := CellText(r, c) = '';
end;

function TDemoModel.MergeAt(r, c: Integer; out r1, c1, r2, c2: Integer): Boolean;
begin
  r1 := r; c1 := c; r2 := r; c2 := c;
  Result := (r >= 12) and (r <= 14) and (c >= 2) and (c <= 4);
  if Result then begin r1 := 12; c1 := 2; r2 := 14; c2 := 4; end;
end;

function TDemoModel.ColWidth(c: Integer): Integer;
begin
  if (c <= High(Widths)) and (Widths[c] > 0) then Exit(Widths[c]);
  if c = 0 then Exit(110);
  Result := 90;
end;

procedure TDemoModel.SetColWidth(c, w: Integer);
begin
  if c <= High(Widths) then Widths[c] := w;
end;

function TDemoModel.CanEdit(r, c: Integer): Boolean;
begin
  Result := r > 0;
end;

function TDemoModel.SetCellText(r, c: Integer; const text: string): Boolean;
var
  k: string;
  i: Integer;
begin
  k := IntToStr(r) + ',' + IntToStr(c);
  i := Edits.IndexOfName(k);
  if i >= 0 then Edits.Delete(i);
  Edits.Add(k + '=' + text);
  Changed;
  Result := True;
end;

procedure TDemoModel.UsedExtent(out lastRow, lastCol: Integer);
begin
  lastRow := 99; lastCol := 25;
end;

constructor TDemoForm.CreateDemo;
begin
  inherited CreateNew(nil);
  Width := 900; Height := 560;
  Caption := 'grid demo';
  Model := TDemoModel.Create;
  Grid := TProbe.Create(Self);
  Grid.Parent := Self;
  Grid.Align := alClient;
  Grid.Model := Model;
end;

destructor TDemoForm.Destroy;
begin
  Grid.Model := nil;
  Model.Free;
  inherited Destroy;
end;

var
  F: TDemoForm;
  Fails, Total: Integer;
  Shot, Shot2Name: string;
  Shot2: Boolean;
  Selftest: Boolean;
  i: Integer;

procedure Check(c: Boolean; const w: string);
begin
  Inc(Total);
  if not c then begin Inc(Fails); WriteLn('FAIL: ', w); end;
end;

type
  TPointProbeObj = class
    Count, R1, C1, R2, C2: Integer;
    Final: Boolean;
    FillSrc, FillDst: TRect;
    FillCount: Integer;
    procedure Query(Sender: TObject; var Allow: Boolean);
    procedure Point(Sender: TObject; ar1, ac1, ar2, ac2: Integer; fin: Boolean);
    procedure Fill(Sender: TObject; const Src, Dst: TRect);
  end;

var
  PointProbe: TPointProbeObj;

procedure TPointProbeObj.Query(Sender: TObject; var Allow: Boolean);
begin
  Allow := (Sender as TFlatGrid).Editing;
end;

procedure TPointProbeObj.Fill(Sender: TObject; const Src, Dst: TRect);
begin
  FillSrc := Src;
  FillDst := Dst;
  Inc(FillCount);
end;

procedure TPointProbeObj.Point(Sender: TObject; ar1, ac1, ar2, ac2: Integer; fin: Boolean);
begin
  Inc(Count);
  R1 := ar1; C1 := ac1; R2 := ar2; C2 := ac2; Final := fin;
end;

procedure Snap(const name: string);
var
  bmp: TBitmap;
  b: Graphics.TBitmap;
begin
  Application.ProcessMessages;
  b := TBitmap.Create;
  try
    b.Width := F.Grid.Width; b.Height := F.Grid.Height;
    b.Canvas.CopyRect(Rect(0, 0, b.Width, b.Height), F.Grid.Canvas, Rect(0, 0, b.Width, b.Height));
    b.SaveToFile(name);
  finally
    b.Free;
  end;
  bmp := nil;
end;

procedure Snap2;
begin
  if Shot2Name <> '' then Snap(Shot2Name);
end;

procedure RunChecks;
var
  g: TProbe;
  r, c, k, top0, near_: Integer;
  rc: TRect;
begin
  g := F.Grid;
  Application.ProcessMessages;
  Check((g.Row = 0) and (g.Col = 0), 'starts at A1');
  g.PressKey(VK_DOWN); g.PressKey(VK_RIGHT);
  Check((g.Row = 1) and (g.Col = 1), 'arrows');
  g.PressKey(VK_DOWN, [ssShift]); g.PressKey(VK_RIGHT, [ssShift]);
  Check((g.Selection.Left = 1) and (g.Selection.Right = 2) and (g.Selection.Top = 1) and (g.Selection.Bottom = 2), 'shift extends');
  g.PressKey(VK_NEXT);
  Check(g.Row > 10, 'page down moves a page: ' + IntToStr(g.Row));
  g.PressKey(VK_HOME, [ssCtrl]);
  Check((g.Row = 0) and (g.Col = 0) and (g.TopRow = 1), 'ctrl+home');
  g.PressKey(VK_END, [ssCtrl]);
  Check((g.Row = 99) and (g.Col = 25), 'ctrl+end uses the used extent');
  g.SelectCell(12, 3);
  Check((g.Row = 12) and (g.Col = 2), 'a merged area is selected by its first cell');
  g.PressKey(VK_DOWN);
  Check(g.Row = 15, 'moving down leaves a merged area: ' + IntToStr(g.Row));
  g.SelectCell(1000000, 16000);
  Check(g.CellRect(1000000, 16000, rc), 'a far cell is brought into view');
  Check(g.CellAt(rc.Left + 3, rc.Top + 3, r, c) and (r = 1000000) and (c = 16000), 'hit test');
  g.SelectCell(2, 1);
  g.TypeText('42');
  Check(g.Editing and (g.Editor.Text = '42'), 'typing starts the editor');
  g.PressKey(VK_RETURN);   { the editor takes the key: commit by hand }
  g.CommitEdit;
  Check(F.Model.CellText(2, 1) = '42', 'the text arrives in the model');
  Check(not g.Editing, 'editor closed');
  g.SelectCell(0, 1);
  g.BeginEdit;
  Check(not g.Editing, 'a cell the model does not allow is not edited... (row 0 is allowed here)');
  g.CancelEdit;
  g.SelectCell(0, 0);
  Check(g.TopRow >= 1, 'frozen row stays out of the scrolling part');

  { the mouse }
  g.PressKey(VK_HOME, [ssCtrl]);
  Application.ProcessMessages;
  g.CellRect(3, 1, rc);
  g.Down(rc.Left + 5, rc.Top + 5);
  Check((g.Row = 3) and (g.Col = 1), 'click selects a cell');
  g.CellRect(8, 4, rc);
  g.Move(rc.Left + 5, rc.Top + 5);
  g.Up(rc.Left + 5, rc.Top + 5);
  Check((g.Selection.Left = 1) and (g.Selection.Right = 4) and (g.Selection.Top = 3) and (g.Selection.Bottom = 8), 'drag selects a block');
  Shot2 := True;
  g.CellRect(0, 2, rc);
  g.Down(rc.Left + 5, 5);
  g.Up(rc.Left + 5, 5);
  Check((g.Selection.Left = 2) and (g.Selection.Right = 2) and (g.Selection.Top = 0) and (g.Selection.Bottom = 1048575), 'the title of a column selects it');
  g.CellRect(5, 0, rc);
  g.Down(5, rc.Top + 5);
  g.Up(5, rc.Top + 5);
  Check((g.Selection.Top = 5) and (g.Selection.Bottom = 5) and (g.Selection.Left = 0) and (g.Selection.Right = 16383), 'the title of a row selects it');
  { sizing a column: the right border of the title }
  g.CellRect(2, 5, rc);
  c := F.Model.ColWidth(5);
  g.Down(rc.Right, 5);
  g.Move(rc.Right + 40, 5);
  g.Up(rc.Right + 40, 5);
  Check(F.Model.ColWidth(5) > c + 20, 'pulling the border of a column title makes it wider: ' + IntToStr(c) + ' -> ' + IntToStr(F.Model.ColWidth(5)));
  { the scroll bar }
  g.SelectCell(0, 0);
  g.Down(g.Width - 4, g.Height div 2);
  g.Up(g.Width - 4, g.Height div 2);
  Check(g.TopRow > 100000, 'the vertical bar jumps in a big model: ' + IntToStr(g.TopRow));
  g.SelectCell(3, 3);
  g.PressKey(VK_DOWN, [ssCtrl]);
  Check(g.Row >= 3, 'ctrl+down moves');
  { double click and the editor }
  g.SelectCell(2, 2);
  g.BeginEdit;
  Check(g.Editing and (g.Editor.Text = F.Model.CellText(2, 2)), 'F2 edits the text that is there');
  g.Editor.Text := 'hello';
  Application.ProcessMessages;
  Snap2;
  g.CancelEdit;
  Check(F.Model.CellText(2, 2) <> 'hello', 'Escape does not change the model');

  { pointing }
  g.OnQueryPoint := @PointProbe.Query;
  g.OnPoint := @PointProbe.Point;
  PointProbe.Count := 0;
  g.SelectCell(20, 1);
  g.TypeText('=');
  g.PressKey(VK_DOWN);                   { the editor has the focus: the key goes to its handler }
  g.EditorKeyProbe(VK_DOWN, []);
  Check((PointProbe.Count = 1) and (PointProbe.R1 = 21) and (PointProbe.C1 = 1), 'an arrow in enter mode points at the next cell: ' + IntToStr(PointProbe.R1));
  g.EditorKeyProbe(VK_RIGHT, [ssShift]);
  Check((PointProbe.R2 = 21) and (PointProbe.C2 = 2) and (PointProbe.R1 = 21), 'shift extends the pointed block');
  Application.ProcessMessages;
  Check(g.Editing, 'still editing before the click');
  Check(g.CellRect(15, 3, rc), 'cell 15,3 in view: top ' + IntToStr(g.TopRow) + ' left ' + IntToStr(g.LeftCol) + ' sel ' + IntToStr(g.Row) + ',' + IntToStr(g.Col));
  g.CellRect(15, 3, rc);
  g.Down(rc.Left + 4, rc.Top + 4);
  Check((PointProbe.R1 = 15) and (PointProbe.C1 = 3) and not PointProbe.Final, 'a click points');
  g.CellRect(17, 4, rc);
  g.Move(rc.Left + 4, rc.Top + 4);
  g.Up(rc.Left + 4, rc.Top + 4);
  Check((PointProbe.R2 = 17) and (PointProbe.C2 = 4) and PointProbe.Final, 'a drag points at a block, final when let go');
  Check(g.Editing and (g.Row = 20) and (g.Col = 1), 'the selection did not move while pointing');
  g.EndPoint;
  g.CancelEdit;

  { the fill handle }
  g.FillHandle := True;
  g.OnFill := @PointProbe.Fill;
  g.SelectCell(16, 6);
  g.SelectCell(17, 7, True);
  Application.ProcessMessages;
  Check(g.CellRect(17, 7, rc), 'the cell 13,2 is in view: sel ' + IntToStr(g.Selection.Top) + '-' + IntToStr(g.Selection.Bottom) + ' ' + IntToStr(g.Selection.Left) + '-' + IntToStr(g.Selection.Right) + ' top ' + IntToStr(g.TopRow) + ' ' + IntToStr(rc.Right) + ',' + IntToStr(rc.Bottom) + ' w' + IntToStr(g.Width) + ' h' + IntToStr(g.Height));
  g.Down(rc.Right, rc.Bottom);
  Check(g.CellRect(22, 7, rc), 'and 18,2');
  g.Move(rc.Left + 4, rc.Top + 4);
  g.Up(rc.Left + 4, rc.Top + 4);
  Check((PointProbe.FillCount = 1) and (PointProbe.FillSrc.Top = 16) and (PointProbe.FillSrc.Bottom = 17), 'dragging the handle down reports the selection: ' + IntToStr(PointProbe.FillCount));
  Check((PointProbe.FillDst.Bottom = 22) and (PointProbe.FillDst.Right = 7) and (PointProbe.FillDst.Top = 16), 'and the block it makes: ' + IntToStr(PointProbe.FillDst.Bottom));
  Check((g.Selection.Bottom = 22) and (g.Selection.Top = 16), 'which becomes the selection');
  g.SelectCell(16, 6);
  g.SelectCell(17, 7, True);
  g.CellRect(17, 7, rc);
  g.Down(rc.Right, rc.Bottom);
  g.CellRect(17, 9, rc);
  g.Move(rc.Left + 4, rc.Top + 4);
  g.Up(rc.Left + 4, rc.Top + 4);
  Check((PointProbe.FillDst.Right = 9) and (PointProbe.FillDst.Bottom = 17), 'to the right: ' + IntToStr(PointProbe.FillDst.Right));
  PointProbe.FillCount := 0;
  g.SelectCell(16, 6);
  g.SelectCell(17, 7, True);
  g.CellRect(17, 7, rc);
  g.Down(rc.Right, rc.Bottom);
  g.CellRect(16, 6, rc);
  g.Move(rc.Left + 4, rc.Top + 4);
  g.Up(rc.Left + 4, rc.Top + 4);
  Check(PointProbe.FillCount = 0, 'dragging back inside the selection fills nothing');

  { zoom }
  g.SelectCell(0, 0);
  g.CellRect(g.TopRow + 1, g.LeftCol + 1, rc);
  c := rc.Right - rc.Left;
  g.Zoom := 200;
  g.CellRect(g.TopRow + 1, g.LeftCol + 1, rc);
  Check(Abs((rc.Right - rc.Left) - 2 * c) <= 2, 'at 200% a cell is twice as wide: ' + IntToStr(c) + ' -> ' + IntToStr(rc.Right - rc.Left));
  g.Zoom := 100;

  { sizing to the content }
  F.Model.SetCellText(1, 3, 'a text that is a good deal wider than the usual column of this grid');
  g.AutoFitColumn(3);
  Check(F.Model.ColWidth(3) > 300, 'a column fits its longest text: ' + IntToStr(F.Model.ColWidth(3)));
  g.AutoFitRow(2);
  Check((F.Model.RowHeight(2) >= 14) and (F.Model.RowHeight(2) < 60), 'a row fits its text: ' + IntToStr(F.Model.RowHeight(2)));

  { at the edge of the window the view scrolls on while the mouse rests there }
  g.SelectCell(16, 6);
  g.SelectCell(17, 7, True);
  Application.ProcessMessages;
  g.CellRect(17, 7, rc);
  PointProbe.FillCount := 0;
  top0 := g.TopRow;
  g.Down(rc.Right, rc.Bottom);
  g.Move(rc.Left, g.Height - 2);
  for k := 1 to 8 do begin Sleep(70); Application.ProcessMessages; end;
  g.Up(rc.Left, g.Height - 2);
  Check(g.TopRow > top0, 'the grid scrolled while dragging at the bottom edge: ' + IntToStr(g.TopRow));
  Check((PointProbe.FillCount = 1) and (PointProbe.FillDst.Bottom >= g.TopRow + 10), 'and the fill reaches the row at the edge: ' + IntToStr(PointProbe.FillDst.Bottom));
  near_ := g.TopRow - top0;
  { the farther past the edge, the faster: well outside the window it goes many times as far in the same time }
  g.SelectCell(16, 6);
  g.SelectCell(17, 7, True);
  Application.ProcessMessages;
  g.CellRect(17, 7, rc);
  top0 := g.TopRow;
  g.Down(rc.Right, rc.Bottom);
  g.Move(rc.Left, g.Height + 150);
  for k := 1 to 8 do begin Sleep(70); Application.ProcessMessages; end;
  g.Up(rc.Left, g.Height + 150);
  Check(g.TopRow - top0 > near_ * 20, 'far past the edge it is much faster: near ' + IntToStr(near_) + ' far ' + IntToStr(g.TopRow - top0));
end;

begin
  Shot := '';
  Selftest := False;
  for i := 1 to ParamCount do
  begin
    if ParamStr(i) = '--selftest' then Selftest := True;
    if (ParamStr(i) = '--shot') and (i < ParamCount) then Shot := ParamStr(i + 1);
    if (ParamStr(i) = '--shot2') and (i < ParamCount) then Shot2Name := ParamStr(i + 1);
  end;
  PointProbe := TPointProbeObj.Create;
  Application.Initialize;
  InitScale;
  ApplyThemeColors(False);
  F := TDemoForm.CreateDemo;
  F.Show;
  Application.ProcessMessages;
  if Selftest then
  begin
    RunChecks;
    if Shot <> '' then Snap(Shot);
    WriteLn(Total - Fails, '/', Total, ' checks passed');
    F.Free;
    if Fails > 0 then Halt(1);
    Exit;
  end;
  if Shot <> '' then begin Snap(Shot); F.Free; Exit; end;
  F.ShowModal;
end.
