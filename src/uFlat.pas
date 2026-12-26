unit uFlat;
{$mode objfpc}{$H+}
{ The flat, themed widgets of the MK programs, drawn with BGRABitmap in the style of mkbible: a menu bar with drop-down menus,
  tool buttons, combo boxes with a pop-up list, and a status strip. Colors come from uTheme. }

interface

uses
  Classes, SysUtils, Graphics, Controls, Forms, StdCtrls, ExtCtrls, LCLType, LCLIntf, LMessages, Math, Types, BGRABitmap, BGRABitmapTypes, BGRAVirtualScreen, BCButton, uTheme;

type
  TFlatCommandEvent = procedure(Cmd: Integer) of object;
  TFlatMenuEvent = procedure(Sender: TObject; Index: Integer) of object;

  { ---- pop-up list, used by the combo box and the menus ---- }
  TFlatPopup = class(TBGRAVirtualScreen)
  private
    FLeaveDelay: Integer;       { ms the mouse may be outside before it closes; 0 = closes at once }
    FLeaveTimer: TTimer;
    procedure LeaveExpired(Sender: TObject);
    procedure CancelLeave;
  protected
    FEntered: Boolean;
    FHover: Integer;
    FOnClosed: TNotifyEvent;
    procedure MouseEnter; override;
    procedure MouseLeave; override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure Close; virtual;
    property OnClosed: TNotifyEvent read FOnClosed write FOnClosed;
  end;

  TFlatList = class(TFlatPopup)
  private
    FItems: TStrings;
    FTop, FSelected: Integer;
    FOnPick: TNotifyEvent;
    FPicked: Integer;
    function RowH: Integer;
    function VisibleRows: Integer;
    procedure DoRedraw(Sender: TObject; B: TBGRABitmap);
    procedure DoMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    procedure DoUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure DoWheel(Sender: TObject; Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint; var Handled: Boolean);
  public
    constructor Create(AOwner: TComponent); override;
    procedure Popup(AForm: TCustomForm; const AnchorScreen: TPoint; AWidth: Integer; Items: TStrings; Selected: Integer);
    property Picked: Integer read FPicked;
    property OnPick: TNotifyEvent read FOnPick write FOnPick;
  end;

  { ---- a grid of colours, with a choice for none (or automatic) and one for other colours ---- }
  TPaletteKind = (pkNone, pkColor, pkMore, pkTheme);

  TFlatPalette = class(TFlatPopup)
  private
    FNoneCap: string;
    FKind: TPaletteKind;
    FColor: Cardinal;
    FOnPick: TNotifyEvent;
    FTheme: array[0..7] of Cardinal;
    FHasTheme: Boolean;
    FSlot: Integer;
    function TopShift: Integer;
    procedure DoRedraw(Sender: TObject; B: TBGRABitmap);
    procedure DoMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    procedure DoUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    function CellAt(X, Y: Integer): Integer;
    function CellRect(i: Integer): TRect;
  public
    constructor Create(AOwner: TComponent); override;
    procedure Popup(AForm: TCustomForm; const AnchorScreen: TPoint; const NoneCaption: string);
    { a row of the colours of a theme above the others (eight, $RRGGBB); picking one gives Kind = pkTheme, its Slot and Color.
      Without this call there is no such row. }
    procedure SetThemeColors(const Colors: array of Cardinal);
    procedure ClearThemeColors;
    property Kind: TPaletteKind read FKind;
    property Color: Cardinal read FColor;                { $RRGGBB, when Kind = pkColor or pkTheme }
    property Slot: Integer read FSlot;                   { 0..7, when Kind = pkTheme }
    property OnPick: TNotifyEvent read FOnPick write FOnPick;
  end;

  { ---- a list that stays open: rows can be section headers (not selectable) ---- }
  TFlatListView = class(TBGRAVirtualScreen)
  private
    FItems: TStringList;
    FHeader: array of Boolean;
    FTop, FIndex, FHover: Integer;
    FOnSelect: TNotifyEvent;
    function GetCount: Integer;
    function RowH: Integer;
    function Rows: Integer;
    procedure DoRedraw(Sender: TObject; B: TBGRABitmap);
    procedure DoMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    procedure DoUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure DoWheel(Sender: TObject; Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint; var Handled: Boolean);
    procedure SetIndex(v: Integer);
    function RowAt(Y: Integer): Integer;
  protected
    procedure MouseLeave; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure Clear;
    function Add(const S: string; IsHeader: Boolean = False): Integer;
    procedure SetText(i: Integer; const S: string);
    procedure ScrollTo(i: Integer);
    property ItemIndex: Integer read FIndex write SetIndex;
    property Count: Integer read GetCount;
    property OnSelect: TNotifyEvent read FOnSelect write FOnSelect;
  end;

  { ---- tool button, optionally a toggle ---- }
  { tooltips drawn without the GTK theme: the theme's own painting of the hint window fails on desktops with a compositor
    ("gtk_paint_flat_box: assertion 'style->depth == ...' failed") }
  TFlatHint = class(THintWindow)
  protected
    procedure Paint; override;
  end;

  { a picture instead of text: the lines of text of the four alignments }
  TToolGlyph = (tgNone, tgLeft, tgCenter, tgRight, tgJustify, tgBorder, tgWrap);

  TFlatTool = class(TBGRAVirtualScreen)
  private
    FBar: Integer;                  { a bar of this colour under the text ($RRGGBB), -1 = none }
    FGlyph: TToolGlyph;
    FText: string;
    FDown, FHover: Boolean;
    FStyle: TFontStyles;
    procedure DoRedraw(Sender: TObject; B: TBGRABitmap);
    procedure SetDown(v: Boolean);
    procedure SetBar(v: Integer);
  protected
    procedure MouseEnter; override;
    procedure MouseLeave; override;
  public
    constructor Create(AOwner: TComponent); override;
    property Text: string read FText write FText;
    property FontStyle: TFontStyles read FStyle write FStyle;
    property Down: Boolean read FDown write SetDown;
    property Glyph: TToolGlyph read FGlyph write FGlyph;
    property Bar: Integer read FBar write SetBar;
  end;

  { ---- combo box: a drop-down list, optionally with an edit field ---- }
  TFlatCombo = class(TBGRAVirtualScreen)
  private
    FItems: TStringList;
    FIndex: Integer;
    FText: string;
    FEdit: TEdit;
    FEditable: Boolean;
    FOnSelect: TNotifyEvent;
    FList: TFlatList;
    procedure DoRedraw(Sender: TObject; B: TBGRABitmap);
    procedure DoUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure EditKey(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure Picked(Sender: TObject);
    procedure SetIndex(v: Integer);
    procedure SetText(const v: string);
    function GetText: string;
    procedure SetEditable(v: Boolean);
    procedure EnabledChanged(var Msg: TLMessage); message CM_ENABLEDCHANGED;
    procedure LayoutEdit;
    procedure Toggle;
  protected
    procedure Resize; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure ApplyTheme;
    property Items: TStringList read FItems;
    property ItemIndex: Integer read FIndex write SetIndex;
    property Text: string read GetText write SetText;
    property Editable: Boolean read FEditable write SetEditable;
    property OnSelect: TNotifyEvent read FOnSelect write FOnSelect;
    property Edit: TEdit read FEdit;
  end;

  { ---- menu bar with drop-down menus; also keeps the keyboard shortcuts ---- }
  TMenuEntry = record
    Cap, KeyText: string;
    Cmd: Integer;
    Sep: Boolean;
    Check, Checked: Boolean;     { a check box item, and whether it is on }
    Radio: Boolean;              { with Check: a round mark (one of several choices) instead of a box }
    VK: Word;
    Shift: TShiftState;
  end;

  TFlatMenuBar = class(TBGRAVirtualScreen)
  private
    FTitles: array of string;
    FKeys: array of Char;                { Alt+letter opens the menu }
    FItems: array of array of TMenuEntry;
    FRects: array of TRect;
    FOpen, FHover: Integer;
    FDrop: TFlatPopup;
    FDropRects: array of TRect;      { where each item of the open menu is drawn }
    FDropHover: Integer;
    FDropEntered: Boolean;
    FOnCommand: TFlatCommandEvent;
    FOnMenuOpen: TFlatMenuEvent;
    FTarget: Integer;                    { the menu that AddItem and the others add to (the last one unless ClearMenu named one) }
    FSaveShown, FSaveAlert, FSaveHover: Boolean;     { the disk icon at the right end: shown, and drawn in the accent when there is something to save }
    FSaveRect: TRect;
    FOnSave: TNotifyEvent;
    function Target: Integer;
    procedure SetSaveAlert(v: Boolean);
    procedure SetSaveShown(v: Boolean);
    procedure DoRedraw(Sender: TObject; B: TBGRABitmap);
    procedure DoMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    procedure DoLeave(Sender: TObject);
    procedure DoUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure DropRedraw(Sender: TObject; B: TBGRABitmap);
    procedure DropMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    procedure DropUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure OpenMenu(Idx: Integer);
    function DropItemH(const e: TMenuEntry): Integer;
    procedure DropClosed(Sender: TObject);
  public
    constructor Create(AOwner: TComponent); override;
    procedure AddMenu(const Title: string; Key: Char = #0);
    { Alt+letter opens a menu; with a menu open: arrows move, Left and Right change menu, Enter runs the item }
    function HandleKey(Key: Word; Shift: TShiftState): Boolean;
    procedure AddItem(const Cap: string; Cmd: Integer; VK: Word = 0; Shift: TShiftState = []);
    procedure AddSep;
    procedure AddCheck(const Cap: string; Cmd: Integer);
    { an item with the text of its shortcut as the program shows it (the program handles the key itself), and optionally a
      check box (Kind 1) or a round choice mark (Kind 2) that is on or off }
    procedure AddEntry(const Cap: string; Cmd: Integer; const KeyText: string = ''; Kind: Integer = 0; On: Boolean = False);
    { empty a menu (OnMenuOpen can then build it again from the state of the program); Idx from 0 in the order of AddMenu }
    procedure ClearMenu(Idx: Integer);
    function IsOpen: Boolean;      { a menu is open }
    procedure ShowMenu(Idx: Integer);      { open a menu as a click on its title does }
    procedure SetChecked(Cmd: Integer; v: Boolean);
    procedure SetCaption(Cmd: Integer; const Cap: string);
    { items that change while the program runs (a list of recent files): remove the entries (and separators) whose command
      is in the range, put an entry or a separator after the entry of another command; do it in OnMenuOpen }
    procedure RemoveItems(CmdFrom, CmdTo: Integer);
    procedure InsertItemAfter(AfterCmd: Integer; const Cap: string; Cmd: Integer; Sep: Boolean = False; VK: Word = 0; Shift: TShiftState = []);
    function FindShortcut(Key: Word; Shift: TShiftState; out Cmd: Integer): Boolean;
    procedure CloseDrop;
    procedure ApplyTheme;
    property OnCommand: TFlatCommandEvent read FOnCommand write FOnCommand;
    { a menu is opened (by the mouse or the keys): its number, from 0 in the order of AddMenu; a program can show the tools of that menu elsewhere }
    property OnMenuOpen: TFlatMenuEvent read FOnMenuOpen write FOnMenuOpen;
    property SaveShown: Boolean read FSaveShown write SetSaveShown;
    property SaveAlert: Boolean read FSaveAlert write SetSaveAlert;      { there are changes that are not saved }
    property OnSave: TNotifyEvent read FOnSave write FOnSave;
  end;

  { ---- a menu at the pointer, for a right click ---- }
  TFlatContextMenu = class(TFlatPopup)
  private
    FItems: array of TMenuEntry;
    FOnCommand: TFlatCommandEvent;
    function ItemH(i: Integer): Integer;
    function ItemAt(y: Integer): Integer;
    procedure DoRedraw(Sender: TObject; B: TBGRABitmap);
    procedure DoMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    procedure DoUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
  public
    constructor Create(AOwner: TComponent); override;
    procedure Clear;
    procedure AddItem(const Cap: string; Cmd: Integer; const KeyText: string = '');
    procedure AddSep;
    { at a place on the screen, kept inside the form }
    procedure Popup(AForm: TCustomForm; const AtScreen: TPoint);
    { while it is shown: the arrows move, Enter runs the item }
    function HandleKey(Key: Word): Boolean;
    function Count: Integer;
    function Caption(i: Integer): string;
    property OnCommand: TFlatCommandEvent read FOnCommand write FOnCommand;
  end;

  { ---- status strip ---- }
  TFlatStatus = class(TBGRAVirtualScreen)
  private
    FLeft, FRight: string;
    procedure DoRedraw(Sender: TObject; B: TBGRABitmap);
    procedure SetLeft(const v: string);
    procedure SetRight(const v: string);
  public
    constructor Create(AOwner: TComponent); override;
    property LeftText: string read FLeft write SetLeft;
    property RightText: string read FRight write SetRight;
  end;

{ 'Ctrl+Alt+V', 'Shift+F9' as a key and shift state; a key without Ctrl or Alt (other than F1-F12) is refused, it would be text }
function ParseShortcut(const Text: string; out VK: Word; out Shift: TShiftState): Boolean;

{ dialog helpers in the same style }
procedure ThemeDialog(F: TCustomForm);
function FlatMemo(AParent: TWinControl; x, y, w, h: Integer): TMemo;
function FlatLabel(AParent: TWinControl; const Cap: string; x, y: Integer; Bold: Boolean = False): TLabel;
function FlatField(AParent: TWinControl; x, y, w: Integer): TEdit;
{ a rounded flat button; Modal <> mrNone closes the dialog with that result when clicked }
function FlatButton(AParent: TWinControl; const Cap: string; x, y, w: Integer; Accent: Boolean; Modal: TModalResult = mrNone): TBCButton;

{ close every open pop-up (list or menu), e.g. after a click elsewhere }
procedure CloseFlatPopups;
function FlatPopupOpen: Boolean;

implementation

type
  { a button that shows when it is disabled: greying the picture does nothing to these colours }
  TFlatBtn = class(TBCButton)
  protected
    procedure SetEnabled(Value: Boolean); override;
  end;

var
  OpenPops: TList;

procedure TFlatBtn.SetEnabled(Value: Boolean);
var
  c: TColor;
begin
  inherited SetEnabled(Value);
  if Value then c := Theme.Text else c := Theme.Muted;
  StateNormal.FontEx.Color := c;
  StateHover.FontEx.Color := c;
  StateClicked.FontEx.Color := c;
  Invalidate;
end;

procedure CloseFlatPopups;
var
  i: Integer;
begin
  for i := OpenPops.Count - 1 downto 0 do
    if i < OpenPops.Count then TFlatPopup(OpenPops[i]).Close;
end;

function FlatPopupOpen: Boolean;
begin
  Result := OpenPops.Count > 0;
end;

function ShortcutText(VK: Word; Shift: TShiftState): string;
begin
  Result := '';
  if VK = 0 then Exit;
  if ssCtrl in Shift then Result := 'Ctrl+';
  if ssAlt in Shift then Result := Result + 'Alt+';
  if ssShift in Shift then Result := Result + 'Shift+';
  case VK of
    VK_RETURN: Result := Result + 'Enter';
    VK_TAB: Result := Result + 'Tab';
    VK_A..VK_Z, VK_0..VK_9: Result := Result + Chr(VK);
    VK_OEM_PLUS: Result := Result + '=';
    VK_OEM_MINUS: Result := Result + '-';
    VK_OEM_1: Result := Result + ';';
    VK_OEM_7: Result := Result + '''';
    VK_LEFT: Result := Result + 'Left';
    VK_RIGHT: Result := Result + 'Right';
    VK_UP: Result := Result + 'Up';
    VK_DOWN: Result := Result + 'Down';
    VK_PRIOR: Result := Result + 'PgUp';
    VK_NEXT: Result := Result + 'PgDn';
    VK_DELETE: Result := Result + 'Del';
    VK_SPACE: Result := Result + 'Space';
    VK_OEM_3: Result := Result + '`';
    VK_F1..VK_F12: Result := Result + 'F' + IntToStr(VK - VK_F1 + 1);
  else
    Result := Result + '?';
  end;
end;

function ParseShortcut(const Text: string; out VK: Word; out Shift: TShiftState): Boolean;
var
  parts: TStringList;
  i: Integer;
  s: string;
  n: Integer;
begin
  Result := False;
  VK := 0;
  Shift := [];
  parts := TStringList.Create;
  try
    parts.Delimiter := '+';
    parts.StrictDelimiter := True;
    parts.DelimitedText := Trim(Text);
    if parts.Count = 0 then Exit;
    for i := 0 to parts.Count - 2 do
    begin
      s := LowerCase(Trim(parts[i]));
      if (s = 'ctrl') or (s = 'control') then Include(Shift, ssCtrl)
      else if s = 'alt' then Include(Shift, ssAlt)
      else if s = 'shift' then Include(Shift, ssShift)
      else Exit;
    end;
    s := UpperCase(Trim(parts[parts.Count - 1]));
    if (Length(s) = 1) and (s[1] in ['A'..'Z', '0'..'9']) then VK := Ord(s[1])
    else if (Length(s) >= 2) and (s[1] = 'F') and TryStrToInt(Copy(s, 2, 2), n) and (n >= 1) and (n <= 12) then VK := VK_F1 + n - 1
    else Exit;
    { plain letters, and Shift+letters, are text }
    if (VK < VK_F1) and not ((ssCtrl in Shift) or (ssAlt in Shift)) then Exit;
    Result := True;
  finally
    parts.Free;
  end;
end;

{ ===================================================================== TFlatPopup }

constructor TFlatPopup.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Visible := False;
  FHover := -1;
end;

procedure TFlatPopup.MouseEnter;
begin
  inherited MouseEnter;
  CancelLeave;
end;

procedure TFlatPopup.MouseLeave;
begin
  inherited MouseLeave;
  if not FEntered then Exit;
  if FLeaveDelay <= 0 then begin Close; Exit; end;
  if FLeaveTimer = nil then
  begin
    FLeaveTimer := TTimer.Create(Self);
    FLeaveTimer.OnTimer := @LeaveExpired;
  end;
  { start the full delay again }
  FLeaveTimer.Enabled := False;
  FLeaveTimer.Interval := FLeaveDelay;
  FLeaveTimer.Enabled := True;
end;

procedure TFlatPopup.LeaveExpired(Sender: TObject);
begin
  Close;
end;

procedure TFlatPopup.CancelLeave;
begin
  if FLeaveTimer <> nil then FLeaveTimer.Enabled := False;
end;

procedure TFlatPopup.Close;
begin
  CancelLeave;
  OpenPops.Remove(Self);
  FEntered := False;
  Visible := False;
  if Assigned(FOnClosed) then FOnClosed(Self);
end;

{ ===================================================================== TFlatList }

constructor TFlatList.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  OnRedraw := @DoRedraw;
  OnMouseMove := @DoMove;
  OnMouseUp := @DoUp;
  OnMouseWheel := @DoWheel;
end;

function TFlatList.RowH: Integer;
begin
  Result := S_(28);
end;

function TFlatList.VisibleRows: Integer;
begin
  Result := Min(FItems.Count, 14);
end;

procedure TFlatList.Popup(AForm: TCustomForm; const AnchorScreen: TPoint; AWidth: Integer; Items: TStrings; Selected: Integer);
var
  p: TPoint;
  h: Integer;
begin
  FItems := Items;
  FSelected := Selected;
  FPicked := -1;
  FHover := -1;
  FTop := Max(0, Min(Selected - VisibleRows div 2, FItems.Count - VisibleRows));
  Parent := AForm;
  h := VisibleRows * RowH + S_(8);
  p := AForm.ScreenToClient(AnchorScreen);
  if p.Y + h > AForm.ClientHeight then p.Y := Max(0, AForm.ClientHeight - h);
  SetBounds(p.X, p.Y, AWidth, h);
  Visible := True;
  BringToFront;
  FEntered := False;
  if OpenPops.IndexOf(Self) < 0 then OpenPops.Add(Self);
  DiscardBitmap;
end;

procedure TFlatList.DoRedraw(Sender: TObject; B: TBGRABitmap);
var
  i, y: Integer;
begin
  B.Fill(Pix(Theme.Line));
  B.FillRect(1, 1, Width - 1, Height - 1, Pix(Theme.Bg), dmSet);
  B.FontQuality := fqFineAntialiasing;
  B.FontName := Theme.SansName;
  B.FontHeight := S_(15);
  B.FontStyle := [];
  y := S_(4);
  for i := FTop to Min(FItems.Count - 1, FTop + VisibleRows - 1) do
  begin
    if i = FHover then B.FillRoundRectAntialias(S_(4), y, Width - S_(4), y + RowH, S_(7), S_(7), Pix(Theme.Hover))
    else if i = FSelected then B.FillRoundRectAntialias(S_(4), y, Width - S_(4), y + RowH, S_(7), S_(7), Pix(Theme.AccentSoft));
    B.TextOut(S_(14), y + (RowH - B.TextSize('Ag').cy) div 2, FItems[i], Pix(Theme.Text));
    Inc(y, RowH);
  end;
  if FItems.Count > VisibleRows then      { a thin scroll thumb }
    B.FillRoundRectAntialias(Width - S_(7), S_(4) + (Height - S_(8)) * FTop div FItems.Count, Width - S_(3),
      S_(4) + (Height - S_(8)) * (FTop + VisibleRows) div FItems.Count, S_(2), S_(2), Pix(Theme.Muted));
end;

procedure TFlatList.DoMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
var
  h: Integer;
begin
  FEntered := True;
  h := FTop + (Y - S_(4)) div RowH;
  if (h < FTop) or (h >= FItems.Count) or (h > FTop + VisibleRows - 1) then h := -1;
  if h <> FHover then begin FHover := h; DiscardBitmap; end;
end;

procedure TFlatList.DoUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  DoMove(Sender, Shift, X, Y);
  if FHover < 0 then Exit;
  FPicked := FHover;
  Close;
  if Assigned(FOnPick) then FOnPick(Self);
end;

procedure TFlatList.DoWheel(Sender: TObject; Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint; var Handled: Boolean);
begin
  FTop := Max(0, Min(FItems.Count - VisibleRows, FTop - Sign(WheelDelta) * 3));
  Handled := True;
  DiscardBitmap;
end;

{ ===================================================================== TFlatListView }

constructor TFlatListView.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FItems := TStringList.Create;
  FIndex := -1;
  FHover := -1;
  OnRedraw := @DoRedraw;
  OnMouseMove := @DoMove;
  OnMouseUp := @DoUp;
  OnMouseWheel := @DoWheel;
end;

destructor TFlatListView.Destroy;
begin
  FItems.Free;
  inherited Destroy;
end;

function TFlatListView.GetCount: Integer;
begin
  Result := FItems.Count;
end;

function TFlatListView.RowH: Integer;
begin
  Result := S_(30);
end;

function TFlatListView.Rows: Integer;
begin
  Result := Max(1, Height div RowH);
end;

procedure TFlatListView.Clear;
begin
  FItems.Clear;
  FHeader := nil;
  FIndex := -1;
  FTop := 0;
  DiscardBitmap;
end;

function TFlatListView.Add(const S: string; IsHeader: Boolean): Integer;
begin
  Result := FItems.Add(S);
  SetLength(FHeader, FItems.Count);
  FHeader[Result] := IsHeader;
  DiscardBitmap;
end;

procedure TFlatListView.SetText(i: Integer; const S: string);
begin
  FItems[i] := S;
  DiscardBitmap;
end;

procedure TFlatListView.ScrollTo(i: Integer);
begin
  if i < FTop then FTop := i
  else if i >= FTop + Rows then FTop := i - Rows + 1;
  FTop := Max(0, Min(FTop, Max(0, FItems.Count - Rows)));
  DiscardBitmap;
end;

procedure TFlatListView.SetIndex(v: Integer);
begin
  FIndex := v;
  if v >= 0 then ScrollTo(v);
  DiscardBitmap;
end;

function TFlatListView.RowAt(Y: Integer): Integer;
begin
  Result := FTop + Y div RowH;
  if (Result < 0) or (Result >= FItems.Count) then Result := -1;
end;

procedure TFlatListView.DoRedraw(Sender: TObject; B: TBGRABitmap);
var
  i, y: Integer;
begin
  B.Fill(Pix(Theme.Panel));
  B.FontQuality := fqFineAntialiasing;
  B.FontName := Theme.SansName;
  y := 0;
  for i := FTop to FItems.Count - 1 do
  begin
    if y > Height then Break;
    if FHeader[i] then
    begin
      B.FontHeight := S_(12);
      B.FontStyle := [fsBold];
      B.TextOut(S_(12), y + (RowH - B.TextSize('Ag').cy) div 2 + S_(3), UpperCase(FItems[i]), Pix(Theme.Muted));
    end
    else
    begin
      if i = FIndex then B.FillRoundRectAntialias(S_(4), y + 1, Width - S_(4), y + RowH - 1, S_(7), S_(7), Pix(Theme.AccentSoft))
      else if i = FHover then B.FillRoundRectAntialias(S_(4), y + 1, Width - S_(4), y + RowH - 1, S_(7), S_(7), Pix(Theme.Hover));
      B.FontHeight := S_(15);
      B.FontStyle := [];
      B.TextOut(S_(14), y + (RowH - B.TextSize('Ag').cy) div 2, FItems[i], Pix(Theme.Text));
    end;
    Inc(y, RowH);
  end;
  if FItems.Count > Rows then
    B.FillRoundRectAntialias(Width - S_(7), Height * FTop div FItems.Count, Width - S_(3),
      Height * Min(FItems.Count, FTop + Rows) div FItems.Count, S_(2), S_(2), Pix(Theme.Muted));
end;

procedure TFlatListView.DoMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
var
  r: Integer;
begin
  r := RowAt(Y);
  if (r >= 0) and FHeader[r] then r := -1;
  if r <> FHover then begin FHover := r; DiscardBitmap; end;
end;

procedure TFlatListView.MouseLeave;
begin
  inherited MouseLeave;
  if FHover <> -1 then begin FHover := -1; DiscardBitmap; end;
end;

procedure TFlatListView.DoUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  r: Integer;
begin
  r := RowAt(Y);
  if (r < 0) or FHeader[r] then Exit;
  FIndex := r;
  DiscardBitmap;
  if Assigned(FOnSelect) then FOnSelect(Self);
end;

procedure TFlatListView.DoWheel(Sender: TObject; Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint; var Handled: Boolean);
begin
  FTop := Max(0, Min(FItems.Count - Rows, FTop - Sign(WheelDelta) * 3));
  Handled := True;
  DiscardBitmap;
end;

{ ===================================================================== TFlatHint }

procedure TFlatHint.Paint;
var
  r: TRect;
begin
  { the colours are taken now, so the dark theme is followed; the font is reset by the library when a hint is shown }
  r := ClientRect;
  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := Theme.Panel;
  Canvas.Pen.Color := Theme.Line;
  Canvas.Rectangle(r);
  Canvas.Brush.Style := bsClear;
  Canvas.Font.Color := Theme.Text;
  InflateRect(r, -5, -3);
  DrawText(Canvas.GetUpdatedHandle([csFontValid, csBrushValid]), PChar(Caption), Length(Caption), r,
    DT_NOPREFIX or DT_VCENTER or DT_WORDBREAK or DT_LEFT);
end;

{ ===================================================================== TFlatTool }

constructor TFlatTool.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FBar := -1;
  OnRedraw := @DoRedraw;
  Cursor := crHandPoint;
  ControlStyle := ControlStyle + [csClickEvents];
end;

procedure TFlatTool.SetBar(v: Integer);
begin
  if v = FBar then Exit;
  FBar := v;
  DiscardBitmap;
end;

procedure TFlatTool.MouseEnter;
begin
  inherited MouseEnter;
  FHover := True;
  DiscardBitmap;
end;

procedure TFlatTool.MouseLeave;
begin
  inherited MouseLeave;
  FHover := False;
  DiscardBitmap;
end;

procedure TFlatTool.SetDown(v: Boolean);
begin
  if FDown = v then Exit;
  FDown := v;
  DiscardBitmap;
end;

procedure TFlatTool.DoRedraw(Sender: TObject; B: TBGRABitmap);
var
  c: TBGRAPixel;
  sz: TSize;
  i, gw, lw, lx, ly: Integer;
begin
  B.Fill(Pix(Theme.Bg));
  if FDown then B.FillRoundRectAntialias(0, 0, Width, Height, S_(8), S_(8), Pix(Theme.AccentSoft))
  else if FHover then B.FillRoundRectAntialias(0, 0, Width, Height, S_(8), S_(8), Pix(Theme.Hover));
  B.FontQuality := fqFineAntialiasing;
  B.FontName := Theme.SansName;
  B.FontHeight := S_(16);
  B.FontStyle := FStyle;
  if FDown then c := Pix(Theme.Accent) else c := Pix(Theme.Text);
  if FGlyph = tgWrap then
  begin
    { a long line of text, then an arrow that bends down and back under it to a short second line }
    gw := S_(18);
    lx := (Width - gw) div 2;
    ly := (Height - S_(16)) div 2;
    B.FillRect(lx, ly, lx + gw, ly + Max(1, S_(2)), BGRA(c.red, c.green, c.blue, 170), dmDrawWithTransparency);
    B.FillRect(lx + gw - S_(2), ly, lx + gw, ly + S_(9), c, dmSet);
    B.FillRect(lx + S_(6), ly + S_(8), lx + gw, ly + S_(10), c, dmSet);
    B.FillPolyAntialias([PointF(lx + S_(2), ly + S_(9)), PointF(lx + S_(8), ly + S_(5)), PointF(lx + S_(8), ly + S_(13))], c);
    B.FillRect(lx, ly + S_(14), lx + S_(10), ly + S_(14) + Max(1, S_(2)), BGRA(c.red, c.green, c.blue, 170), dmDrawWithTransparency);
    Exit;
  end;
  if FGlyph = tgBorder then
  begin
    { a square with its cross dotted, and a small arrow: the list of borders opens under it }
    gw := S_(15);
    lx := (Width - gw) div 2 - S_(5);
    ly := (Height - gw) div 2;
    B.RectangleAntialias(lx + 0.5, ly + 0.5, lx + gw - 0.5, ly + gw - 0.5, c, Max(1, S_(2)) * 0.8);
    for i := 0 to 2 do
    begin
      B.FillRect(lx + gw div 2, ly + 2 + i * S_(5), lx + gw div 2 + 1, ly + 2 + i * S_(5) + S_(2), BGRA(c.red, c.green, c.blue, 150), dmDrawWithTransparency);
      B.FillRect(lx + 2 + i * S_(5), ly + gw div 2, lx + 2 + i * S_(5) + S_(2), ly + gw div 2 + 1, BGRA(c.red, c.green, c.blue, 150), dmDrawWithTransparency);
    end;
    lw := lx + gw + S_(6);
    B.FillPolyAntialias([PointF(lw, Height / 2 - S_(2)), PointF(lw + S_(8), Height / 2 - S_(2)), PointF(lw + S_(4), Height / 2 + S_(2))], c);
    Exit;
  end;
  if FGlyph <> tgNone then
  begin
    { five lines of "text", long and short in turn, set against the left, the middle, the right, or filling the width }
    gw := S_(16);
    for i := 0 to 4 do
    begin
      if (FGlyph = tgJustify) or (i mod 2 = 0) then lw := gw else lw := S_(10);
      case FGlyph of
        tgCenter: lx := (Width - lw) div 2;
        tgRight: lx := (Width + gw) div 2 - lw;
      else lx := (Width - gw) div 2;
      end;
      ly := (Height - S_(14)) div 2 + i * S_(3) - 0;
      B.FillRect(lx, ly, lx + lw, ly + Max(1, S_(2)), BGRA(c.red, c.green, c.blue, 170), dmDrawWithTransparency);   { a little lighter than the text }
    end;
    Exit;
  end;
  sz := B.TextSize(FText);
  if FBar <> -1 then
  begin
    B.TextOut((Width - sz.cx) div 2, (Height - sz.cy) div 2 - S_(3), FText, c);
    if FBar = -2 then B.FillRect((Width - S_(18)) div 2, Height - S_(9), (Width + S_(18)) div 2, Height - S_(5), Pix(Theme.Text), dmSet)
    else B.FillRect((Width - S_(18)) div 2, Height - S_(9), (Width + S_(18)) div 2, Height - S_(5),
      BGRA((FBar shr 16) and $FF, (FBar shr 8) and $FF, FBar and $FF), dmSet);
  end
  else B.TextOut((Width - sz.cx) div 2, (Height - sz.cy) div 2, FText, c);
end;

{ ===================================================================== TFlatPalette }

const
  PaletteColors: array[0..27] of Cardinal = (
    $C00000, $FF0000, $FF8000, $FFC000, $FFFF00, $92D050, $00B050,
    $00B0F0, $0070C0, $002060, $7030A0, $FF66CC, $996633, $000000,
    $FFFF99, $CCFFCC, $B7F0FF, $FFD6E7, $FFE0B3, $E0CCFF, $D9D9D9,
    $404040, $7F7F7F, $A6A6A6, $BFBFBF, $D9D9D9, $F2F2F2, $FFFFFF);
  PalCols = 7;

constructor TFlatPalette.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  OnRedraw := @DoRedraw;
  OnMouseMove := @DoMove;
  OnMouseUp := @DoUp;
end;

procedure TFlatPalette.SetThemeColors(const Colors: array of Cardinal);
var
  i: Integer;
begin
  FHasTheme := Length(Colors) >= 8;
  if FHasTheme then
    for i := 0 to 7 do FTheme[i] := Colors[Low(Colors) + i];
end;

procedure TFlatPalette.ClearThemeColors;
begin
  FHasTheme := False;
end;

function TFlatPalette.TopShift: Integer;
begin
  if FHasTheme then Result := S_(24) + S_(4) + S_(8) else Result := 0;
end;

{ 0..27 a colour, 100 the choice for none, 101 more colours, 200..207 the colours of the theme }
function TFlatPalette.CellRect(i: Integer): TRect;
var
  c, g, m, tw: Integer;
begin
  c := S_(24); g := S_(4); m := S_(8);
  if i >= 200 then
  begin
    tw := (PalCols * c + (PalCols - 1) * g - 7 * g) div 8;
    Result.Left := m + (i - 200) * (tw + g);
    Result.Top := m;
    Result.Right := Result.Left + tw;
    Result.Bottom := Result.Top + c;
    Exit;
  end;
  if i < 100 then
  begin
    Result.Left := m + (i mod PalCols) * (c + g);
    Result.Top := TopShift + m + (i div PalCols) * (c + g);
    Result.Right := Result.Left + c;
    Result.Bottom := Result.Top + c;
  end
  else
  begin
    Result.Left := m;
    Result.Right := Width - m;
    Result.Top := TopShift + m + 4 * (c + g) + (i - 100) * S_(30);
    Result.Bottom := Result.Top + S_(28);
  end;
end;

function TFlatPalette.CellAt(X, Y: Integer): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to 27 do if PtInRect(CellRect(i), Point(X, Y)) then Exit(i);
  for i := 100 to 101 do if PtInRect(CellRect(i), Point(X, Y)) then Exit(i);
  if FHasTheme then
    for i := 200 to 207 do if PtInRect(CellRect(i), Point(X, Y)) then Exit(i);
end;

procedure TFlatPalette.Popup(AForm: TCustomForm; const AnchorScreen: TPoint; const NoneCaption: string);
var
  p: TPoint;
  w, h: Integer;
begin
  FNoneCap := NoneCaption;
  FHover := -1;
  Parent := AForm;
  w := 2 * S_(8) + PalCols * S_(24) + (PalCols - 1) * S_(4);
  h := TopShift + 2 * S_(8) + 4 * S_(28) + 2 * S_(30);
  p := AForm.ScreenToClient(AnchorScreen);
  if p.X + w > AForm.ClientWidth then p.X := Max(0, AForm.ClientWidth - w);
  if p.Y + h > AForm.ClientHeight then p.Y := Max(0, AForm.ClientHeight - h);
  SetBounds(p.X, p.Y, w, h);
  Visible := True;
  BringToFront;
  FEntered := False;
  if OpenPops.IndexOf(Self) < 0 then OpenPops.Add(Self);
  DiscardBitmap;
end;

procedure TFlatPalette.DoRedraw(Sender: TObject; B: TBGRABitmap);
var
  i: Integer;
  r: TRect;
  c: Cardinal;
begin
  B.Fill(Pix(Theme.Line));
  B.FillRect(1, 1, Width - 1, Height - 1, Pix(Theme.Bg), dmSet);
  B.FontQuality := fqFineAntialiasing;
  B.FontName := Theme.SansName;
  B.FontHeight := S_(15);
  B.FontStyle := [];
  for i := 0 to 27 do
  begin
    r := CellRect(i);
    c := PaletteColors[i];
    B.FillRoundRectAntialias(r.Left, r.Top, r.Right, r.Bottom, S_(5), S_(5), BGRA((c shr 16) and $FF, (c shr 8) and $FF, c and $FF));
    B.RoundRectAntialias(r.Left, r.Top, r.Right, r.Bottom, S_(5), S_(5), Pix(Theme.Line), 1);
    if i = FHover then B.RoundRectAntialias(r.Left - 2, r.Top - 2, r.Right + 2, r.Bottom + 2, S_(6), S_(6), Pix(Theme.Accent), 2);
  end;
  if FHasTheme then
    for i := 200 to 207 do
    begin
      r := CellRect(i);
      c := FTheme[i - 200];
      B.FillRoundRectAntialias(r.Left, r.Top, r.Right, r.Bottom, S_(5), S_(5), BGRA((c shr 16) and $FF, (c shr 8) and $FF, c and $FF));
      B.RoundRectAntialias(r.Left, r.Top, r.Right, r.Bottom, S_(5), S_(5), Pix(Theme.Line), 1);
      if i = FHover then B.RoundRectAntialias(r.Left - 2, r.Top - 2, r.Right + 2, r.Bottom + 2, S_(6), S_(6), Pix(Theme.Accent), 2);
    end;
  for i := 100 to 101 do
  begin
    r := CellRect(i);
    if i = FHover then B.FillRoundRectAntialias(r.Left, r.Top, r.Right, r.Bottom, S_(7), S_(7), Pix(Theme.Hover));
    if i = 100 then B.TextOut(r.Left + S_(8), r.Top + (S_(28) - B.TextSize('Ag').cy) div 2, FNoneCap, Pix(Theme.Text))
    else B.TextOut(r.Left + S_(8), r.Top + (S_(28) - B.TextSize('Ag').cy) div 2, 'More Colors...', Pix(Theme.Text));
  end;
end;

procedure TFlatPalette.DoMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
var
  h: Integer;
begin
  FEntered := True;
  h := CellAt(X, Y);
  if h <> FHover then begin FHover := h; DiscardBitmap; end;
end;

procedure TFlatPalette.DoUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  DoMove(Sender, Shift, X, Y);
  if FHover < 0 then Exit;
  if FHover = 100 then FKind := pkNone
  else if FHover = 101 then FKind := pkMore
  else if FHover >= 200 then begin FKind := pkTheme; FSlot := FHover - 200; FColor := FTheme[FSlot]; end
  else begin FKind := pkColor; FColor := PaletteColors[FHover]; end;
  Close;
  if Assigned(FOnPick) then FOnPick(Self);
end;

{ ===================================================================== TFlatCombo }

constructor TFlatCombo.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FItems := TStringList.Create;
  FIndex := -1;
  OnRedraw := @DoRedraw;
  OnMouseUp := @DoUp;
  Cursor := crHandPoint;
  FList := TFlatList.Create(Self);
  FList.OnPick := @Picked;
end;

destructor TFlatCombo.Destroy;
begin
  FItems.Free;
  inherited Destroy;
end;

procedure TFlatCombo.EnabledChanged(var Msg: TLMessage);
begin
  inherited;
  DiscardBitmap;
end;

procedure TFlatCombo.SetEditable(v: Boolean);
begin
  if v = FEditable then Exit;
  FEditable := v;
  if v and (FEdit = nil) then
  begin
    FEdit := TEdit.Create(Self);
    FEdit.Parent := Self;
    FEdit.BorderStyle := bsNone;
    FEdit.OnKeyDown := @EditKey;
    FEdit.Text := FText;
  end;
  if FEdit <> nil then FEdit.Visible := v;
  ApplyTheme;
  LayoutEdit;
  DiscardBitmap;
end;

procedure TFlatCombo.ApplyTheme;
begin
  if FEdit <> nil then
  begin
    FEdit.Color := Theme.Panel;
    FEdit.Font.Color := Theme.Text;
    FEdit.Font.Name := Theme.SansName;
    FEdit.Font.Height := -S_(15);
  end;
  LayoutEdit;
  DiscardBitmap;
end;

procedure TFlatCombo.LayoutEdit;
var
  h: Integer;
begin
  if FEdit = nil then Exit;
  h := FEdit.Height;
  FEdit.SetBounds(S_(10), Max(0, (Height - h) div 2), Max(10, Width - S_(10) - S_(26)), h);
end;

procedure TFlatCombo.Resize;
begin
  inherited Resize;
  LayoutEdit;
end;

procedure TFlatCombo.SetIndex(v: Integer);
begin
  FIndex := v;
  if (v >= 0) and (v < FItems.Count) then SetText(FItems[v])
  else if (v < 0) and not FEditable then SetText('')        { nothing chosen shows nothing }
  else DiscardBitmap;
end;

procedure TFlatCombo.SetText(const v: string);
begin
  FText := v;
  if FEdit <> nil then FEdit.Text := v;
  DiscardBitmap;
end;

function TFlatCombo.GetText: string;
begin
  if (FEdit <> nil) and FEditable then Result := FEdit.Text else Result := FText;
end;

procedure TFlatCombo.DoRedraw(Sender: TObject; B: TBGRABitmap);
var
  x, y, m: Integer;
begin
  B.Fill(Pix(Theme.Bg));
  B.FillRoundRectAntialias(0, 0, Width, Height, S_(8), S_(8), Pix(Theme.Panel));
  B.FontQuality := fqFineAntialiasing;
  B.FontName := Theme.SansName;
  B.FontHeight := S_(15);
  B.FontStyle := [];
  if not FEditable then
    if Enabled then B.TextOut(S_(12), (Height - B.TextSize('Ag').cy) div 2, FText, Pix(Theme.Text))
    else B.TextOut(S_(12), (Height - B.TextSize('Ag').cy) div 2, FText, Pix(Theme.Muted));
  { the chevron }
  x := Width - S_(15);
  y := Height div 2;
  m := S_(3);
  B.DrawLineAntialias(x - m - 1, y - m div 2, x, y + m div 2 + 1, Pix(Theme.Muted), Max(1.2, S_(2) * 0.8));
  B.DrawLineAntialias(x, y + m div 2 + 1, x + m + 1, y - m div 2, Pix(Theme.Muted), Max(1.2, S_(2) * 0.8));
end;

procedure TFlatCombo.Toggle;
var
  f: TCustomForm;
  w: Integer;
begin
  if FList.Visible then begin FList.Close; Exit; end;
  CloseFlatPopups;
  f := GetParentForm(Self);
  if (f = nil) or (FItems.Count = 0) then Exit;
  w := Max(Width, S_(150));
  FList.Popup(f, ClientToScreen(Point(0, Height + S_(2))), w, FItems, FIndex);
end;

procedure TFlatCombo.DoUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  if FEditable and (X < Width - S_(26)) then Exit;
  Toggle;
end;

procedure TFlatCombo.EditKey(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if Key = VK_RETURN then
  begin
    FText := FEdit.Text;
    FIndex := FItems.IndexOf(FText);
    Key := 0;
    if Assigned(FOnSelect) then FOnSelect(Self);
  end
  else if Key = VK_ESCAPE then CloseFlatPopups;
end;

procedure TFlatCombo.Picked(Sender: TObject);
begin
  SetIndex(FList.Picked);
  if Assigned(FOnSelect) then FOnSelect(Self);
end;

{ ===================================================================== TFlatMenuBar }

constructor TFlatMenuBar.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FTarget := -1;
  OnRedraw := @DoRedraw;
  OnMouseMove := @DoMove;
  OnMouseLeave := @DoLeave;
  OnMouseUp := @DoUp;
  FOpen := -1;
  FHover := -1;
  FDrop := TFlatPopup.Create(Self);
  FDrop.FLeaveDelay := 400;     { a moment off the path to an item must not lose the menu }
  FDrop.OnRedraw := @DropRedraw;
  FDrop.OnMouseMove := @DropMove;
  FDrop.OnMouseUp := @DropUp;
  FDrop.OnClosed := @DropClosed;
end;

procedure TFlatMenuBar.DropClosed(Sender: TObject);
begin
  if FOpen <> -1 then begin FOpen := -1; DiscardBitmap; end;
end;

function TFlatMenuBar.Target: Integer;
begin
  if FTarget >= 0 then Result := FTarget else Result := High(FItems);
end;

procedure TFlatMenuBar.AddMenu(const Title: string; Key: Char);
begin
  FTarget := -1;
  SetLength(FTitles, Length(FTitles) + 1);
  FTitles[High(FTitles)] := Title;
  SetLength(FKeys, Length(FKeys) + 1);
  if Key = #0 then Key := Title[1];
  FKeys[High(FKeys)] := UpCase(Key);
  SetLength(FItems, Length(FItems) + 1);
  SetLength(FRects, Length(FRects) + 1);
end;

procedure TFlatMenuBar.AddItem(const Cap: string; Cmd: Integer; VK: Word; Shift: TShiftState);
var
  m, n: Integer;
begin
  m := Target;
  n := Length(FItems[m]);
  SetLength(FItems[m], n + 1);
  FItems[m][n].Cap := Cap;
  FItems[m][n].Cmd := Cmd;
  FItems[m][n].VK := VK;
  FItems[m][n].Shift := Shift;
  FItems[m][n].KeyText := ShortcutText(VK, Shift);
  FItems[m][n].Sep := False;
end;

procedure TFlatMenuBar.AddEntry(const Cap: string; Cmd: Integer; const KeyText: string; Kind: Integer; On: Boolean);
var
  m, n: Integer;
begin
  AddItem(Cap, Cmd);
  m := Target;
  n := High(FItems[m]);
  FItems[m][n].KeyText := KeyText;
  FItems[m][n].Check := Kind > 0;
  FItems[m][n].Radio := Kind = 2;
  FItems[m][n].Checked := On;
end;

procedure TFlatMenuBar.ClearMenu(Idx: Integer);
begin
  if (Idx >= 0) and (Idx <= High(FItems)) then begin SetLength(FItems[Idx], 0); FTarget := Idx; end;
end;

procedure TFlatMenuBar.ShowMenu(Idx: Integer);
begin
  if (Idx >= 0) and (Idx <= High(FItems)) then OpenMenu(Idx);
end;

function TFlatMenuBar.IsOpen: Boolean;
begin
  Result := (FOpen >= 0) and FDrop.Visible;
end;

procedure TFlatMenuBar.AddSep;
var
  m, n: Integer;
begin
  m := Target;
  n := Length(FItems[m]);
  SetLength(FItems[m], n + 1);
  FItems[m][n] := Default(TMenuEntry);
  FItems[m][n].Sep := True;
end;

procedure TFlatMenuBar.AddCheck(const Cap: string; Cmd: Integer);
begin
  AddItem(Cap, Cmd);
  FItems[Target][High(FItems[Target])].Check := True;
end;

procedure TFlatMenuBar.SetChecked(Cmd: Integer; v: Boolean);
var
  m, i: Integer;
begin
  for m := 0 to High(FItems) do
    for i := 0 to High(FItems[m]) do
      if (not FItems[m][i].Sep) and (FItems[m][i].Cmd = Cmd) then FItems[m][i].Checked := v;
end;

procedure TFlatMenuBar.SetCaption(Cmd: Integer; const Cap: string);
var
  m, i: Integer;
begin
  for m := 0 to High(FItems) do
    for i := 0 to High(FItems[m]) do
      if (not FItems[m][i].Sep) and (FItems[m][i].Cmd = Cmd) then FItems[m][i].Cap := Cap;
end;

procedure TFlatMenuBar.RemoveItems(CmdFrom, CmdTo: Integer);
var
  m, i, j: Integer;
begin
  for m := 0 to High(FItems) do
  begin
    j := 0;
    for i := 0 to High(FItems[m]) do
      if (FItems[m][i].Cmd >= CmdFrom) and (FItems[m][i].Cmd <= CmdTo) then Continue
      else begin FItems[m][j] := FItems[m][i]; Inc(j); end;
    SetLength(FItems[m], j);
  end;
end;

procedure TFlatMenuBar.InsertItemAfter(AfterCmd: Integer; const Cap: string; Cmd: Integer; Sep: Boolean; VK: Word; Shift: TShiftState);
var
  m, i, k: Integer;
  e: TMenuEntry;
begin
  e := Default(TMenuEntry);
  e.Cap := Cap;
  e.Cmd := Cmd;
  e.Sep := Sep;
  e.VK := VK;
  e.Shift := Shift;
  if VK <> 0 then e.KeyText := ShortcutText(VK, Shift);
  for m := 0 to High(FItems) do
    for i := 0 to High(FItems[m]) do
      if FItems[m][i].Cmd = AfterCmd then
      begin
        SetLength(FItems[m], Length(FItems[m]) + 1);
        for k := High(FItems[m]) downto i + 2 do FItems[m][k] := FItems[m][k - 1];
        FItems[m][i + 1] := e;
        Exit;
      end;
end;

function TFlatMenuBar.FindShortcut(Key: Word; Shift: TShiftState; out Cmd: Integer): Boolean;
var
  m, i: Integer;
  sh: TShiftState;
begin
  Result := False;
  sh := Shift * [ssCtrl, ssAlt, ssShift];
  for m := 0 to High(FItems) do
    for i := 0 to High(FItems[m]) do
      if (FItems[m][i].VK = Key) and (FItems[m][i].VK <> 0) and (FItems[m][i].Shift = sh) then
      begin
        Cmd := FItems[m][i].Cmd;
        Exit(True);
      end;
end;

procedure TFlatMenuBar.ApplyTheme;
begin
  DiscardBitmap;
  FDrop.DiscardBitmap;
end;

procedure TFlatMenuBar.DoRedraw(Sender: TObject; B: TBGRABitmap);
var
  i, x, w, k, ux: Integer;
begin
  B.Fill(Pix(Theme.Bg));
  B.FontQuality := fqFineAntialiasing;
  B.FontName := Theme.SansName;
  B.FontHeight := S_(15);
  B.FontStyle := [];
  x := S_(10);
  for i := 0 to High(FTitles) do
  begin
    w := B.TextSize(FTitles[i]).cx + S_(28);
    FRects[i] := Rect(x, S_(4), x + w, Height - S_(2));
    if (i = FOpen) or (i = FHover) then
      B.FillRoundRectAntialias(x, S_(4), x + w, Height - S_(2), S_(8), S_(8), Pix(Theme.Hover));
    B.TextOut(x + S_(14), (Height - B.TextSize('Ag').cy) div 2, FTitles[i], Pix(Theme.Text));
    { the letter of Alt+letter is underlined }
    k := Pos(LowerCase(FKeys[i]), LowerCase(FTitles[i]));
    if k > 0 then
    begin
      ux := x + S_(14) + B.TextSize(Copy(FTitles[i], 1, k - 1)).cx;
      B.FillRect(ux, Height - S_(8), ux + B.TextSize(Copy(FTitles[i], k, 1)).cx, Height - S_(7), Pix(Theme.Text), dmSet);
    end;
    Inc(x, w + S_(2));
  end;
  if FSaveShown then
  begin
    { a disk: in the accent colour, filled, when there are changes to save; else an outline in the muted colour }
    FSaveRect := Rect(Width - S_(44), S_(3), Width - S_(10), Height - S_(1));
    if FSaveHover then
      B.FillRoundRectAntialias(FSaveRect.Left, FSaveRect.Top, FSaveRect.Right, FSaveRect.Bottom, S_(8), S_(8), Pix(Theme.Hover));
    w := S_(18);
    x := (FSaveRect.Left + FSaveRect.Right - w) div 2;
    k := (FSaveRect.Top + FSaveRect.Bottom - w) div 2;
    if FSaveAlert then
    begin
      B.FillRoundRectAntialias(x, k, x + w, k + w, S_(3), S_(3), BGRA($72, $8B, $B5));      { a soft slate blue }
      B.FillRect(x + S_(4), k, x + w - S_(4), k + S_(6), BGRA(255, 255, 255), dmSet);               { the shutter }
      B.FillRect(x + S_(4), k + w - S_(8), x + w - S_(4), k + w, BGRA(255, 255, 255), dmSet);        { the label }
    end
    else
    begin
      B.RectangleAntialias(x + 0.5, k + 0.5, x + w - 0.5, k + w - 0.5, Pix(Theme.Muted), Max(1.3, S_(2) * 0.8));
      B.FillRect(x + S_(5), k + S_(1), x + w - S_(5), k + S_(6), Pix(Theme.Muted), dmSet);
      B.RectangleAntialias(x + S_(4) + 0.5, k + w - S_(8) + 0.5, x + w - S_(4) - 0.5, k + w - 0.5, Pix(Theme.Muted), Max(1.2, S_(2) * 0.7));
    end;
  end;
end;

procedure TFlatMenuBar.DoMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
var
  i, h: Integer;
begin
  h := -1;
  for i := 0 to High(FRects) do
    if PtInRect(FRects[i], Point(X, Y)) then h := i;
  if FSaveShown and (PtInRect(FSaveRect, Point(X, Y)) <> FSaveHover) then
  begin
    FSaveHover := not FSaveHover;
    if FSaveHover then Hint := 'Save (Ctrl+S)' else Hint := '';
    DiscardBitmap;
  end;
  if h <> FHover then begin FHover := h; DiscardBitmap; end;
  if (h >= 0) and (FOpen >= 0) and (h <> FOpen) then OpenMenu(h)
  else if (h >= 0) and (h = FOpen) then FDrop.CancelLeave;     { back up on its own title }
end;

procedure TFlatMenuBar.DoLeave(Sender: TObject);
begin
  if FHover <> -1 then begin FHover := -1; DiscardBitmap; end;
  if FSaveHover then begin FSaveHover := False; Hint := ''; DiscardBitmap; end;
end;

procedure TFlatMenuBar.SetSaveAlert(v: Boolean);
begin
  if v = FSaveAlert then Exit;
  FSaveAlert := v;
  DiscardBitmap;
end;

procedure TFlatMenuBar.SetSaveShown(v: Boolean);
begin
  if v = FSaveShown then Exit;
  FSaveShown := v;
  ShowHint := v;
  DiscardBitmap;
end;

procedure TFlatMenuBar.DoUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  i: Integer;
begin
  if FSaveShown and PtInRect(FSaveRect, Point(X, Y)) then
  begin
    CloseDrop;
    if Assigned(FOnSave) then FOnSave(Self);
    Exit;
  end;
  for i := 0 to High(FRects) do
    if PtInRect(FRects[i], Point(X, Y)) then
    begin
      if FOpen = i then CloseDrop else OpenMenu(i);
      Exit;
    end;
  CloseDrop;
end;

function TFlatMenuBar.DropItemH(const e: TMenuEntry): Integer;
begin
  if e.Sep then Result := S_(13) else Result := S_(32);
end;

procedure TFlatMenuBar.OpenMenu(Idx: Integer);
var
  i, h, w, k, y, brk, best: Integer;
  mz: TBGRABitmap;
  f: TCustomForm;
  p: TPoint;
begin
  CloseFlatPopups;
  f := GetParentForm(Self);
  if f = nil then Exit;
  if Assigned(FOnMenuOpen) then FOnMenuOpen(Self, Idx);
  h := S_(10);
  w := S_(260);
  { wide enough for the longest caption plus its shortcut }
  mz := TBGRABitmap.Create(1, 1);
  try
    mz.FontName := Theme.SansName;
    for i := 0 to High(FItems[Idx]) do
    begin
      mz.FontHeight := S_(15);
      k := mz.TextSize(FItems[Idx][i].Cap).cx + S_(36) + S_(30);
      if FItems[Idx][i].Check then Inc(k, S_(26));
      if FItems[Idx][i].KeyText <> '' then
      begin
        mz.FontHeight := S_(13);
        k := k + mz.TextSize(FItems[Idx][i].KeyText).cx;
      end;
      if k > w then w := k;
    end;
  finally
    mz.Free;
  end;
  for i := 0 to High(FItems[Idx]) do Inc(h, DropItemH(FItems[Idx][i]));
  FOpen := Idx;
  FDropHover := -1;
  FDropEntered := False;
  FDrop.Parent := f;
  p := f.ScreenToClient(ClientToScreen(Point(FRects[Idx].Left, Height)));
  { a menu longer than the window is high goes into two columns, broken at the separator nearest the middle }
  brk := Length(FItems[Idx]);
  if p.Y + h > f.ClientHeight then
  begin
    y := 0; best := MaxInt;
    for i := 0 to High(FItems[Idx]) do
    begin
      if FItems[Idx][i].Sep and (Abs(2 * y - (h - S_(10))) < best) then begin best := Abs(2 * y - (h - S_(10))); brk := i; end;
      Inc(y, DropItemH(FItems[Idx][i]));
    end;
  end;
  SetLength(FDropRects, Length(FItems[Idx]));
  y := S_(5); k := 0; h := 0;
  for i := 0 to High(FItems[Idx]) do
  begin
    if i = brk then begin y := S_(5); k := w; FDropRects[i] := Rect(0, 0, 0, 0); Continue; end;
    FDropRects[i] := Rect(k, y, k + w, y + DropItemH(FItems[Idx][i]));
    Inc(y, DropItemH(FItems[Idx][i]));
    if y + S_(5) > h then h := y + S_(5);
  end;
  if brk < Length(FItems[Idx]) then w := w * 2;
  if p.X + w > f.ClientWidth then p.X := Max(0, f.ClientWidth - w);
  FDrop.SetBounds(p.X, p.Y, w, h);
  FDrop.Visible := True;
  FDrop.BringToFront;
  FDrop.DiscardBitmap;
  DiscardBitmap;
  if OpenPops.IndexOf(FDrop) < 0 then OpenPops.Add(FDrop);
end;

function TFlatMenuBar.HandleKey(Key: Word; Shift: TShiftState): Boolean;
var
  i, n, d: Integer;

  procedure Hover(v: Integer);
  begin
    FDropHover := v;
    FDropEntered := True;
    FDrop.DiscardBitmap;
  end;

  function FirstItem: Integer;
  begin
    Result := 0;
    while (Result <= High(FItems[FOpen])) and FItems[FOpen][Result].Sep do Inc(Result);
    if Result > High(FItems[FOpen]) then Result := -1;
  end;

begin
  Result := False;
  if (Shift = [ssAlt]) and (Key >= Ord('A')) and (Key <= Ord('Z')) then
  begin
    for i := 0 to High(FKeys) do
      if FKeys[i] = Chr(Key) then
      begin
        if (Length(FItems[i]) = 0) then Exit;
        OpenMenu(i);
        Hover(FirstItem);
        Exit(True);
      end;
    Exit;
  end;
  if (FOpen < 0) or not FDrop.Visible or (Shift <> []) then Exit;
  n := Length(FItems[FOpen]);
  case Key of
    VK_DOWN, VK_UP:
      begin
        if Key = VK_DOWN then d := 1 else d := -1;
        i := FDropHover;
        repeat
          i := i + d;
          if i >= n then i := 0;
          if i < 0 then i := n - 1;
        until (not FItems[FOpen][i].Sep) or (i = FDropHover);
        Hover(i);
        Result := True;
      end;
    VK_LEFT, VK_RIGHT:
      begin
        if Key = VK_RIGHT then d := 1 else d := -1;
        i := FOpen + d;
        if i >= Length(FItems) then i := 0;
        if i < 0 then i := High(FItems);
        OpenMenu(i);
        Hover(FirstItem);
        Result := True;
      end;
    VK_RETURN:
      begin
        Result := True;
        if FDropHover >= 0 then
        begin
          i := FItems[FOpen][FDropHover].Cmd;
          CloseDrop;
          if Assigned(FOnCommand) then FOnCommand(i);
        end;
      end;
  end;
end;

procedure TFlatMenuBar.CloseDrop;
begin
  if FDrop.Visible then FDrop.Close;
  if FOpen <> -1 then begin FOpen := -1; DiscardBitmap; end;
end;

procedure TFlatMenuBar.DropRedraw(Sender: TObject; B: TBGRABitmap);
var
  i, y, ih, x0, x1: Integer;
  e: TMenuEntry;
begin
  if FOpen < 0 then Exit;
  B.Fill(Pix(Theme.Line));
  B.FillRect(1, 1, FDrop.Width - 1, FDrop.Height - 1, Pix(Theme.Bg), dmSet);
  B.FontQuality := fqFineAntialiasing;
  B.FontName := Theme.SansName;
  for i := 0 to High(FItems[FOpen]) do
  begin
    e := FItems[FOpen][i];
    if FDropRects[i].Right = 0 then Continue;       { the separator where the columns break }
    x0 := FDropRects[i].Left; x1 := FDropRects[i].Right;
    y := FDropRects[i].Top;
    ih := DropItemH(e);
    if e.Sep then
    begin
      B.FillRect(x0 + S_(12), y + S_(6), x1 - S_(12), y + S_(7), Pix(Theme.Line), dmSet);
      Continue;
    end;
    if i = FDropHover then B.FillRoundRectAntialias(x0 + S_(6), y, x1 - S_(6), y + ih, S_(8), S_(8), Pix(Theme.AccentSoft));
    B.FontHeight := S_(15);
    if e.Check then
    begin
      { a small box, filled with a tick when on }
      if e.Radio then
      begin
        B.EllipseAntialias(x0 + S_(23), y + ih / 2, S_(7), S_(7), Pix(Theme.Muted), 1);
        if e.Checked then B.FillEllipseAntialias(x0 + S_(23), y + ih / 2, S_(4), S_(4), Pix(Theme.Accent));
      end
      else
      begin
        B.Rectangle(x0 + S_(16), y + (ih - S_(14)) div 2, x0 + S_(30), y + (ih + S_(14)) div 2, Pix(Theme.Muted), dmSet);
        if e.Checked then
          B.FillRect(x0 + S_(19), y + (ih - S_(14)) div 2 + S_(3), x0 + S_(27), y + (ih + S_(14)) div 2 - S_(3), Pix(Theme.Accent), dmSet);
      end;
      B.FontHeight := S_(15);
      B.TextOut(x0 + S_(42), y + (ih - B.TextSize('Ag').cy) div 2, e.Cap, Pix(Theme.Text));
    end
    else B.TextOut(x0 + S_(18), y + (ih - B.TextSize('Ag').cy) div 2, e.Cap, Pix(Theme.Text));
    if e.KeyText <> '' then
    begin
      B.FontHeight := S_(13);
      B.TextOut(x1 - S_(18), y + (ih - B.TextSize('Ag').cy) div 2, e.KeyText, Pix(Theme.Muted), taRightJustify);
    end;
  end;
end;

procedure TFlatMenuBar.DropMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
var
  i, hov: Integer;
begin
  if FOpen < 0 then Exit;
  FDropEntered := True;
  FDrop.FEntered := True;
  hov := -1;
  for i := 0 to High(FItems[FOpen]) do
    if (not FItems[FOpen][i].Sep) and PtInRect(FDropRects[i], Point(X, Y)) then hov := i;
  if hov <> FDropHover then begin FDropHover := hov; FDrop.DiscardBitmap; end;
end;

procedure TFlatMenuBar.DropUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  cmd: Integer;
begin
  DropMove(Sender, Shift, X, Y);
  if (FOpen < 0) or (FDropHover < 0) then Exit;
  cmd := FItems[FOpen][FDropHover].Cmd;
  CloseDrop;
  if Assigned(FOnCommand) then FOnCommand(cmd);
end;

{ ===================================================================== TFlatContextMenu }

constructor TFlatContextMenu.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  OnRedraw := @DoRedraw;
  OnMouseMove := @DoMove;
  OnMouseUp := @DoUp;
end;

procedure TFlatContextMenu.Clear;
begin
  FItems := nil;
end;

procedure TFlatContextMenu.AddItem(const Cap: string; Cmd: Integer; const KeyText: string);
begin
  SetLength(FItems, Length(FItems) + 1);
  FItems[High(FItems)] := Default(TMenuEntry);
  FItems[High(FItems)].Cap := Cap;
  FItems[High(FItems)].Cmd := Cmd;
  FItems[High(FItems)].KeyText := KeyText;
end;

procedure TFlatContextMenu.AddSep;
begin
  if (Length(FItems) = 0) or FItems[High(FItems)].Sep then Exit;
  SetLength(FItems, Length(FItems) + 1);
  FItems[High(FItems)] := Default(TMenuEntry);
  FItems[High(FItems)].Sep := True;
end;

function TFlatContextMenu.Count: Integer;
begin
  Result := Length(FItems);
end;

function TFlatContextMenu.Caption(i: Integer): string;
begin
  Result := FItems[i].Cap;
end;

function TFlatContextMenu.ItemH(i: Integer): Integer;
begin
  if FItems[i].Sep then Result := S_(9) else Result := S_(26);
end;

function TFlatContextMenu.ItemAt(y: Integer): Integer;
var
  i, t: Integer;
begin
  Result := -1;
  t := S_(5);
  for i := 0 to High(FItems) do
  begin
    if (not FItems[i].Sep) and (y >= t) and (y < t + ItemH(i)) then Result := i;
    Inc(t, ItemH(i));
  end;
end;

procedure TFlatContextMenu.Popup(AForm: TCustomForm; const AtScreen: TPoint);
var
  p, lim: TPoint;
  i, w, h, k: Integer;
  mz: TBGRABitmap;
begin
  CloseFlatPopups;
  w := S_(200);
  h := S_(10);
  mz := TBGRABitmap.Create(1, 1);
  try
    mz.FontName := Theme.SansName;
    for i := 0 to High(FItems) do
    begin
      Inc(h, ItemH(i));
      mz.FontHeight := S_(15);
      k := mz.TextSize(FItems[i].Cap).cx + S_(66);
      if FItems[i].KeyText <> '' then
      begin
        mz.FontHeight := S_(13);
        Inc(k, mz.TextSize(FItems[i].KeyText).cx);
      end;
      if k > w then w := k;
    end;
  finally
    mz.Free;
  end;
  Parent := AForm;
  p := AForm.ScreenToClient(AtScreen);
  { inside the form, and on the screen when the form hangs over its edge }
  lim := AForm.ScreenToClient(Point(Screen.Width, Screen.Height));
  lim.X := Min(lim.X, AForm.ClientWidth);
  lim.Y := Min(lim.Y, AForm.ClientHeight);
  if p.X + w > lim.X then p.X := Max(0, p.X - w);
  if p.Y + h > lim.Y then p.Y := Max(0, lim.Y - h);
  SetBounds(p.X, p.Y, w, h);
  FHover := -1;
  FEntered := False;
  Visible := True;
  BringToFront;
  DiscardBitmap;
  if OpenPops.IndexOf(Self) < 0 then OpenPops.Add(Self);
end;

procedure TFlatContextMenu.DoRedraw(Sender: TObject; B: TBGRABitmap);
var
  i, y, ih: Integer;
begin
  B.Fill(Pix(Theme.Line));
  B.FillRect(1, 1, Width - 1, Height - 1, Pix(Theme.Bg), dmSet);
  B.FontQuality := fqFineAntialiasing;
  B.FontName := Theme.SansName;
  y := S_(5);
  for i := 0 to High(FItems) do
  begin
    ih := ItemH(i);
    if FItems[i].Sep then
      B.FillRect(S_(12), y + S_(4), Width - S_(12), y + S_(5), Pix(Theme.Line), dmSet)
    else
    begin
      if i = FHover then B.FillRoundRectAntialias(S_(6), y, Width - S_(6), y + ih, S_(8), S_(8), Pix(Theme.AccentSoft));
      B.FontHeight := S_(15);
      B.TextOut(S_(18), y + (ih - B.TextSize('Ag').cy) div 2, FItems[i].Cap, Pix(Theme.Text));
      if FItems[i].KeyText <> '' then
      begin
        B.FontHeight := S_(13);
        B.TextOut(Width - S_(18), y + (ih - B.TextSize('Ag').cy) div 2, FItems[i].KeyText, Pix(Theme.Muted), taRightJustify);
      end;
    end;
    Inc(y, ih);
  end;
end;

procedure TFlatContextMenu.DoMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
var
  h: Integer;
begin
  h := ItemAt(Y);
  if h <> FHover then begin FHover := h; DiscardBitmap; end;
end;

procedure TFlatContextMenu.DoUp(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  i, cmd: Integer;
begin
  i := ItemAt(Y);
  if i < 0 then Exit;
  cmd := FItems[i].Cmd;
  Close;
  if Assigned(FOnCommand) then FOnCommand(cmd);
end;

function TFlatContextMenu.HandleKey(Key: Word): Boolean;
var
  i, d, n, cmd: Integer;
begin
  Result := False;
  n := Length(FItems);
  if (not Visible) or (n = 0) then Exit;
  case Key of
    VK_DOWN, VK_UP:
      begin
        if Key = VK_DOWN then d := 1 else d := -1;
        i := FHover;
        repeat
          i := (i + d + n) mod n;
          if (FHover < 0) and (d < 0) then i := n - 1;
        until not FItems[i].Sep;
        FHover := i;
        DiscardBitmap;
        Result := True;
      end;
    VK_RETURN:
      begin
        Result := True;
        if FHover < 0 then Exit;
        cmd := FItems[FHover].Cmd;
        Close;
        if Assigned(FOnCommand) then FOnCommand(cmd);
      end;
  end;
end;

{ ===================================================================== TFlatStatus }

constructor TFlatStatus.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  OnRedraw := @DoRedraw;
end;

procedure TFlatStatus.SetLeft(const v: string);
begin
  if v = FLeft then Exit;
  FLeft := v;
  DiscardBitmap;
end;

procedure TFlatStatus.SetRight(const v: string);
begin
  if v = FRight then Exit;
  FRight := v;
  DiscardBitmap;
end;

procedure TFlatStatus.DoRedraw(Sender: TObject; B: TBGRABitmap);
begin
  B.Fill(Pix(Theme.Panel));
  B.FillRect(0, 0, Width, 1, Pix(Theme.Line), dmSet);
  B.FontQuality := fqFineAntialiasing;
  B.FontName := Theme.SansName;
  B.FontHeight := S_(13);
  B.FontStyle := [];
  B.TextOut(S_(12), (Height - B.TextSize('Ag').cy) div 2, FLeft, Pix(Theme.Muted));
  B.TextOut(Width - S_(12), (Height - B.TextSize('Ag').cy) div 2, FRight, Pix(Theme.Muted), taRightJustify);
end;

type
  TDlgHelper = class
    procedure ButtonClick(Sender: TObject);
  end;

var
  Helper: TDlgHelper;

procedure TDlgHelper.ButtonClick(Sender: TObject);
var
  f: TCustomForm;
begin
  f := GetParentForm(Sender as TControl);
  if f <> nil then f.ModalResult := (Sender as TControl).Tag;
end;

procedure ThemeDialog(F: TCustomForm);
begin
  F.Color := Theme.Bg;
  F.Font.Name := Theme.SansName;
  F.Font.Color := Theme.Text;
end;

function FlatMemo(AParent: TWinControl; x, y, w, h: Integer): TMemo;
var
  p: TPanel;
begin
  p := TPanel.Create(AParent);
  p.Parent := AParent;
  p.SetBounds(x, y, w, h);
  p.BevelOuter := bvNone;
  p.Color := Theme.Panel;
  Result := TMemo.Create(p);
  Result.Parent := p;
  Result.BorderStyle := bsNone;
  Result.Color := Theme.Panel;
  Result.Font.Name := Theme.SansName;
  Result.Font.Height := -S_(15);
  Result.Font.Color := Theme.Text;
  Result.ScrollBars := ssAutoVertical;
  Result.SetBounds(S_(8), S_(6), w - S_(16), h - S_(12));
end;

function FlatLabel(AParent: TWinControl; const Cap: string; x, y: Integer; Bold: Boolean): TLabel;
begin
  Result := TLabel.Create(AParent);
  Result.Parent := AParent;
  Result.Left := x;
  Result.Top := y;
  Result.Caption := Cap;
  Result.Font.Name := Theme.SansName;
  Result.Font.Height := -S_(15);
  Result.Font.Color := Theme.Text;
  if Bold then Result.Font.Style := [fsBold];
end;

function FlatField(AParent: TWinControl; x, y, w: Integer): TEdit;
var
  p: TPanel;
begin
  p := TPanel.Create(AParent);
  p.Parent := AParent;
  p.SetBounds(x, y, w, S_(32));
  p.BevelOuter := bvNone;
  p.Color := Theme.Panel;
  Result := TEdit.Create(p);
  Result.Parent := p;
  Result.BorderStyle := bsNone;
  Result.Color := Theme.Panel;
  Result.Font.Name := Theme.SansName;
  Result.Font.Height := -S_(15);
  Result.Font.Color := Theme.Text;
  Result.SetBounds(S_(10), (p.Height - Result.Height) div 2, w - S_(20), Result.Height);
end;

function FlatButton(AParent: TWinControl; const Cap: string; x, y, w: Integer; Accent: Boolean; Modal: TModalResult): TBCButton;
begin
  Result := TFlatBtn.Create(AParent);
  Result.Parent := AParent;
  Result.SetBounds(x, y, w, S_(34));
  Result.Caption := Cap;
  Result.Tag := Modal;
  if Modal <> mrNone then Result.OnClick := @Helper.ButtonClick;
  StyleBtn(Result, Accent);
end;

initialization
  HintWindowClass := TFlatHint;
  Helper := TDlgHelper.Create;
  OpenPops := TList.Create;
finalization
  Helper.Free;
  OpenPops.Free;
end.
