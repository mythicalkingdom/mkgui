unit uTabs;
{$mode objfpc}{$H+}
{ The strip of document tabs: a caption and a modified dot on each tab, a close button, click to select, middle click to
  close. The tabs share the width; they shrink (and the captions are cut) when there are many. The owner keeps the
  documents and answers OnSelect and OnClose. }

interface

uses
  Classes, SysUtils, Graphics, Controls, Math, Types, BGRABitmap, BGRABitmapTypes, BGRAVirtualScreen, uTheme;

type
  TTabEvent = procedure(Sender: TObject; Index: Integer) of object;

  TTabMoveEvent = procedure(Sender: TObject; From, To_: Integer) of object;

  TFlatTabs = class(TBGRAVirtualScreen)
  private
    FCaps: TStringList;
    FMods, FHidden: array of Boolean;
    FColors: array of Integer;     { $RRGGBB of a tab's stripe, -1 none }
    FIndex, FHot: Integer;
    FHotClose: Boolean;
    FOnSelect, FOnClose: TTabEvent;
    FOnContext: TTabEvent;
    FOnRename: TTabEvent;
    FOnAdd: TNotifyEvent;
    FShowAdd: Boolean;
    FOnMoved: TTabMoveEvent;
    FDragging: Boolean;
    function TabW: Integer;
    function AddLeft: Integer;
    procedure SetShowAdd(v: Boolean);
    function TabAt(X: Integer; out OnClose: Boolean): Integer;
    procedure DoRedraw(Sender: TObject; B: TBGRABitmap);
    procedure DoDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure DoMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    procedure DoLeave(Sender: TObject);
    procedure DoUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure SetIndex(v: Integer);
    function GetCount: Integer;
    procedure MoveTab(From, To_: Integer);
    function Shown: Integer;                  { how many tabs are not hidden }
    function AtPlace(place: Integer): Integer;  { the tab drawn at that place from the left, or -1 }
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure Add(const Cap: string; Modified: Boolean);
    procedure Delete(Index: Integer);
    procedure SetTab(Index: Integer; const Cap: string; Modified: Boolean);
    { a hidden tab keeps its index but is not drawn }
    procedure SetHidden(Index: Integer; Value: Boolean);
    function Hidden(Index: Integer): Boolean;
    procedure SetColor(Index, rgb: Integer);        { a stripe under the caption; -1 none }
    property Count: Integer read GetCount;
    property Index: Integer read FIndex write SetIndex;
    property OnSelect: TTabEvent read FOnSelect write FOnSelect;
    property OnClose: TTabEvent read FOnClose write FOnClose;
    property OnMoved: TTabMoveEvent read FOnMoved write FOnMoved;     { a tab was dragged to another place }
    { a right click on a tab, after it has been selected }
    property OnContext: TTabEvent read FOnContext write FOnContext;
    property OnRename: TTabEvent read FOnRename write FOnRename;      { a double click on a tab }
    property ShowAdd: Boolean read FShowAdd write SetShowAdd;          { a + after the last tab }
    property OnAdd: TNotifyEvent read FOnAdd write FOnAdd;
  end;

implementation

constructor TFlatTabs.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FCaps := TStringList.Create;
  FHot := -1;
  OnRedraw := @DoRedraw;
  OnMouseDown := @DoDown;
  OnMouseMove := @DoMove;
  OnMouseLeave := @DoLeave;
  OnMouseUp := @DoUp;
end;

destructor TFlatTabs.Destroy;
begin
  FCaps.Free;
  inherited Destroy;
end;

function TFlatTabs.GetCount: Integer;
begin
  Result := FCaps.Count;
end;

function TFlatTabs.Shown: Integer;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to FCaps.Count - 1 do
    if not FHidden[i] then Inc(Result);
end;

function TFlatTabs.AtPlace(place: Integer): Integer;
var
  i: Integer;
begin
  for i := 0 to FCaps.Count - 1 do
    if not FHidden[i] then
    begin
      if place = 0 then Exit(i);
      Dec(place);
    end;
  Result := -1;
end;

procedure TFlatTabs.SetHidden(Index: Integer; Value: Boolean);
begin
  if (Index < 0) or (Index >= FCaps.Count) or (FHidden[Index] = Value) then Exit;
  FHidden[Index] := Value;
  FHot := -1;
  DiscardBitmap;
end;

function TFlatTabs.Hidden(Index: Integer): Boolean;
begin
  Result := (Index >= 0) and (Index < FCaps.Count) and FHidden[Index];
end;

function TFlatTabs.AddLeft: Integer;
begin
  if Shown = 0 then Result := S_(4) else Result := S_(4) + Shown * TabW;
end;

procedure TFlatTabs.SetShowAdd(v: Boolean);
begin
  FShowAdd := v;
  DiscardBitmap;
end;

function TFlatTabs.TabW: Integer;
begin
  if Shown = 0 then Exit(S_(160));
  Result := Width - S_(8);
  if FShowAdd then Dec(Result, S_(32));
  Result := Max(S_(70), Min(S_(200), Result div Shown));
end;

function TFlatTabs.TabAt(X: Integer; out OnClose: Boolean): Integer;
var
  w, i: Integer;
begin
  w := TabW;
  OnClose := False;
  Result := -1;
  i := (X - S_(4)) div w;
  if (X < S_(4)) or (i >= Shown) then Exit;
  Result := AtPlace(i);
  OnClose := X >= S_(4) + (i + 1) * w - S_(24);
end;

procedure TFlatTabs.SetColor(Index, rgb: Integer);
var
  n: Integer;
begin
  if (Index < 0) or (Index >= FCaps.Count) then Exit;
  if Index > High(FColors) then
  begin
    n := Length(FColors);
    SetLength(FColors, Index + 1);
    for n := n to Index do FColors[n] := -1;
  end;
  FColors[Index] := rgb;
  DiscardBitmap;
end;

procedure TFlatTabs.Add(const Cap: string; Modified: Boolean);
begin
  FCaps.Add(Cap);
  SetLength(FMods, FCaps.Count);
  FMods[FCaps.Count - 1] := Modified;
  SetLength(FHidden, FCaps.Count);
  FHidden[FCaps.Count - 1] := False;
  DiscardBitmap;
end;

procedure TFlatTabs.Delete(Index: Integer);
var
  i: Integer;
begin
  if (Index < 0) or (Index >= FCaps.Count) then Exit;
  FCaps.Delete(Index);
  for i := Index to FCaps.Count - 1 do
  begin
    FMods[i] := FMods[i + 1];
    FHidden[i] := FHidden[i + 1];
    if i + 1 <= High(FColors) then FColors[i] := FColors[i + 1];
  end;
  if Length(FColors) > FCaps.Count then SetLength(FColors, FCaps.Count);
  SetLength(FMods, FCaps.Count);
  SetLength(FHidden, FCaps.Count);
  if FIndex >= FCaps.Count then FIndex := FCaps.Count - 1;
  FHot := -1;
  DiscardBitmap;
end;

procedure TFlatTabs.SetTab(Index: Integer; const Cap: string; Modified: Boolean);
begin
  if (Index < 0) or (Index >= FCaps.Count) then Exit;
  if (FCaps[Index] = Cap) and (FMods[Index] = Modified) then Exit;
  FCaps[Index] := Cap;
  FMods[Index] := Modified;
  DiscardBitmap;
end;

procedure TFlatTabs.SetIndex(v: Integer);
begin
  if v = FIndex then Exit;
  FIndex := v;
  DiscardBitmap;
end;

procedure TFlatTabs.DoRedraw(Sender: TObject; B: TBGRABitmap);
var
  i, place, w, x, y, cx, cy: Integer;
  txt: string;
  c: TBGRAPixel;
begin
  B.Fill(Pix(Theme.Panel));
  B.FillRect(0, Height - 1, Width, Height, Pix(Theme.Line), dmSet);
  B.FontName := Theme.SansName;
  B.FontHeight := S_(13);
  B.FontQuality := fqFineAntialiasing;
  w := TabW;
  place := 0;
  for i := 0 to FCaps.Count - 1 do
  begin
    if FHidden[i] then Continue;
    x := S_(4) + place * w;
    Inc(place);
    if i = FIndex then
    begin
      B.FillRoundRectAntialias(x, S_(4), x + w - S_(2), Height + S_(6), S_(6), S_(6), Pix(Theme.Bg));
      B.FillRect(x, Height - 1, x + w - S_(2), Height, Pix(Theme.Bg), dmSet);
      B.FillRect(x + S_(8), Height - S_(3), x + w - S_(10), Height - 1, Pix(Theme.Accent), dmSet);
    end
    else if i = FHot then
      B.FillRoundRectAntialias(x, S_(4), x + w - S_(2), Height + S_(6), S_(6), S_(6), Pix(Theme.Hover));
    if (i <= High(FColors)) and (FColors[i] >= 0) then
      B.FillRect(x + S_(8), Height - S_(6), x + w - S_(10), Height - S_(3),
        BGRA((FColors[i] shr 16) and $FF, (FColors[i] shr 8) and $FF, FColors[i] and $FF), dmSet);
    txt := FCaps[i];
    { cut the caption to the room it has }
    while (Length(txt) > 1) and (B.TextSize(txt).cx > w - S_(46)) do
    begin
      txt := Copy(txt, 1, Length(txt) - 1);
      if B.TextSize(txt + '...').cx <= w - S_(46) then begin txt := txt + '...'; Break; end;
    end;
    if i = FIndex then c := Pix(Theme.Text) else c := Pix(Theme.Muted);
    y := (Height - B.TextSize('Ag').cy) div 2;
    B.TextOut(x + S_(12), y, txt, c);
    cx := x + w - S_(14);
    cy := Height div 2;
    if (i = FHot) or (i = FIndex) or FMods[i] then
    begin
      if (i = FHot) and FHotClose then B.FillEllipseAntialias(cx, cy, S_(8), S_(8), Pix(Theme.Line));
      if FMods[i] and not ((i = FHot) and FHotClose) then
        B.FillEllipseAntialias(cx, cy, 3.5, 3.5, Pix(Theme.Accent))
      else
      begin
        B.DrawLineAntialias(cx - S_(3), cy - S_(3), cx + S_(3), cy + S_(3), c, 1.4);
        B.DrawLineAntialias(cx - S_(3), cy + S_(3), cx + S_(3), cy - S_(3), c, 1.4);
      end;
    end;
  end;
  if FShowAdd then
  begin
    cx := AddLeft + S_(16);
    cy := Height div 2;
    B.DrawLineAntialias(cx - S_(5), cy, cx + S_(5), cy, Pix(Theme.Muted), 1.6);
    B.DrawLineAntialias(cx, cy - S_(5), cx, cy + S_(5), Pix(Theme.Muted), 1.6);
  end;
end;

procedure TFlatTabs.DoDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  i: Integer;
  oc: Boolean;
begin
  if FShowAdd and (Button = mbLeft) and (X >= AddLeft) and (X < AddLeft + S_(32)) then
  begin
    if Assigned(FOnAdd) then FOnAdd(Self);
    Exit;
  end;
  i := TabAt(X, oc);
  if i < 0 then Exit;
  if (Button = mbLeft) and (ssDouble in Shift) and not oc and Assigned(FOnRename) then
  begin
    FDragging := False;
    FOnRename(Self, i);
    Exit;
  end;
  if (Button = mbMiddle) or ((Button = mbLeft) and oc) then
  begin
    if Assigned(FOnClose) then FOnClose(Self, i);
  end
  else if Button = mbLeft then
  begin
    if i <> FIndex then
    begin
      SetIndex(i);
      if Assigned(FOnSelect) then FOnSelect(Self, i);
    end;
    FDragging := True;
  end
  else if Button = mbRight then
  begin
    if i <> FIndex then
    begin
      SetIndex(i);
      if Assigned(FOnSelect) then FOnSelect(Self, i);
    end;
    if Assigned(FOnContext) then FOnContext(Self, i);
  end;
end;

procedure TFlatTabs.DoMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
var
  i: Integer;
  oc: Boolean;
begin
  i := TabAt(X, oc);
  if FDragging and (ssLeft in Shift) then
  begin
    { the tab follows the mouse past its neighbours }
    i := AtPlace(Max(0, Min(Shown - 1, (X - S_(4)) div TabW)));
    if (i >= 0) and (i <> FIndex) then
    begin
      MoveTab(FIndex, i);
      Exit;
    end;
  end;
  if (i <> FHot) or (oc <> FHotClose) then
  begin
    FHot := i;
    FHotClose := oc and (i >= 0);
    DiscardBitmap;
  end;
end;

procedure TFlatTabs.MoveTab(From, To_: Integer);
var
  m, h: Boolean;
begin
  h := FHidden[From];
  if (From <= High(FColors)) and (To_ <= High(FColors)) then
  begin
    m := False;
    FHot := FColors[From];
    if From < To_ then Move(FColors[From + 1], FColors[From], (To_ - From) * SizeOf(Integer))
    else Move(FColors[To_], FColors[To_ + 1], (From - To_) * SizeOf(Integer));
    FColors[To_] := FHot;
  end;
  if From < To_ then Move(FHidden[From + 1], FHidden[From], (To_ - From) * SizeOf(Boolean))
  else Move(FHidden[To_], FHidden[To_ + 1], (From - To_) * SizeOf(Boolean));
  FHidden[To_] := h;
  m := FMods[From];
  FCaps.Move(From, To_);
  if From < To_ then Move(FMods[From + 1], FMods[From], (To_ - From) * SizeOf(Boolean))
  else Move(FMods[To_], FMods[To_ + 1], (From - To_) * SizeOf(Boolean));
  FMods[To_] := m;
  FIndex := To_;
  FHot := To_;
  DiscardBitmap;
  if Assigned(FOnMoved) then FOnMoved(Self, From, To_);
end;

procedure TFlatTabs.DoUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  FDragging := False;
end;

procedure TFlatTabs.DoLeave(Sender: TObject);
begin
  if FHot <> -1 then begin FHot := -1; FHotClose := False; DiscardBitmap; end;
end;

end.
