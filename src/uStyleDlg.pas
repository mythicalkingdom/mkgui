unit uStyleDlg;
{$mode objfpc}{$H+}
{ The Styles dialog: a list of the paragraph and character styles on the left, the properties of the chosen one on the
  right, with a live preview. Nothing reaches the document until OK; then the whole sheet is applied as one undoable
  step (renamed styles are followed by the paragraphs that use them). }

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, Dialogs, Graphics, Math, BCButton, uRich, uDocPreview, uTheme, uFlat;

var
  { a program that has a theme (mkpresent) sets these before it opens the dialog: the colour button then offers the eight
    colours of the theme first, and a style given one of them keeps following the theme (TCharProps.ColorSlot) }
  StyleThemeColors: array[0..7] of Cardinal;
  StyleThemeOn: Boolean = False;

{ Edits the styles of Doc and applies them to it (one undoable step). }
function StyleDialog(Owner: TComponent; Doc: TRichDoc): Boolean;
{ Edits the styles of Doc but does not change it: the new sheet and the renames are returned, for a program whose styles
  live in more than one document (mkpresent: the deck's sheet and the text of every frame). }
function StyleDialogEdit(Owner: TComponent; Doc: TRichDoc; out Sheet: TStyleDefArray; out Renames: TStyleRenames): Boolean;

implementation

type
  TWork = record
    Def: TStyleDef;
    Orig: string;             { the name in the document, '' for a style made here }
  end;

  TStyleForm = class(TForm)
  private
    FDoc: TRichDoc;
    FWork: array of TWork;
    FRowMap: array of Integer;       { list row -> index in FWork, -1 for a section header }
    FCur: Integer;
    FLoading, FChanged: Boolean;
    FList: TFlatListView;
    FName, FRole, FSize, FLeft, FRight, FFirst, FBefore, FAfter, FLine: TEdit;
    FBased, FNext, FOutline, FFont, FBold, FItalic, FUnder, FStrike, FPos, FAlign, FBreak, FListKind, FKeep, FListFmt, FListBul: TFlatCombo;
    FColorBtn, FNewP, FNewC, FDup, FDel: TBCButton;
    FColorClear: TBCButton;
    FColor, FHi: Cardinal;
    FColorSlot: Integer;             { 0 = its own colour, 1..8 = a colour of the theme (slot + 1) }
    FPal: TFlatPalette;
    FHasColor, FHasHi: Boolean;
    FHiSwatch: TPanel;
    FHiBtn, FHiClear: TBCButton;
    FPartList: TFlatListView;
    FPName: TEdit;
    FPChar, FPReq, FPPos: TFlatCombo;
    FPSep: TEdit;
    FPartIdx: Integer;
    FPreview: TDocPreview;
    FPrevDoc: TRichDoc;
    FNextL, FOutlineL, FParaHead, FPartsL: array of TControl;
    FParaControls, FParaOnly, FCharOnly: array of TControl;
    FTextBefore, FTextAfter: TEdit;
    FSwatch: TPanel;
    procedure Rebuild(Select: Integer);
    procedure ShowWork(i: Integer);
    procedure Store;
    procedure FieldChange(Sender: TObject);
    procedure ListSelect(Sender: TObject);
    procedure NewParaClick(Sender: TObject);
    procedure NewCharClick(Sender: TObject);
    procedure DupClick(Sender: TObject);
    procedure DelClick(Sender: TObject);
    procedure ColorClick(Sender: TObject);
    procedure PalPicked(Sender: TObject);
    procedure SetOwnColor(C: Cardinal; Slot: Integer);
    procedure ColorClearClick(Sender: TObject);
    procedure HiClick(Sender: TObject);
    procedure HiClearClick(Sender: TObject);
    procedure ShowParts;
    procedure PartSelect(Sender: TObject);
    procedure PartChange(Sender: TObject);
    procedure ArrangeChange(Sender: TObject);
    function BodyRow: Integer;
    function RowPart(r: Integer): Integer;
    procedure MoveRow(r, r2: Integer);
    procedure PartAdd(Sender: TObject);
    procedure PartRemove(Sender: TObject);
    procedure PartUp(Sender: TObject);
    procedure PartDown(Sender: TObject);
    procedure PartLoad;
    function UniqueName(const Base: string): string;
    procedure AddWork(const D: TStyleDef; const Orig: string);
    procedure FillRefCombos;
    procedure UpdatePreview;
    procedure SetVisible(c: array of TControl; v: Boolean);
    procedure OkClick(Sender: TObject);
    function Validate: Boolean;
  public
    constructor Build(AOwner: TComponent; ADoc: TRichDoc);
    destructor Destroy; override;
  end;

const
  Inherit = '(inherit)';
  FmtNames: array[0..8] of string = (Inherit, 'By level (1. a. i.)', '1.  2.  3.', '1)  2)  3)', 'a.  b.  c.', 'a)  b)  c)', 'A.  B.  C.', 'I.  II.  III.', 'i.  ii.  iii.');
  Bullets: array[0..9] of WideChar = (#0, #$2022, #$25E6, #$25AA, #$2013, #$27A2, #$2713, #$2605, #$25A0, #$2192);
  NoneText = '(none)';

{ ----- value <-> text }

function IntToInch(tw: Integer): string;
begin
  Result := FormatFloat('0.##', tw / 1440, DefaultFormatSettings);
end;

function IntToPt(tw: Integer): string;
begin
  Result := FormatFloat('0.#', tw / 20, DefaultFormatSettings);
end;

function ParseNum(const s: string; out v: Double): Boolean;
begin
  Result := TryStrToFloat(Trim(StringReplace(s, ',', '.', [])), v, DefaultFormatSettings);
end;

function TriIndex(const P: TCharProps; f: TCharField; fl: TFontFlag): Integer;
begin
  if not (f in P.Has) then Exit(0);
  if fl in P.Flags then Result := 1 else Result := 2;
end;

procedure TriStore(var P: TCharProps; f: TCharField; fl: TFontFlag; idx: Integer);
begin
  Exclude(P.Has, f);
  Exclude(P.Flags, fl);
  if idx = 0 then Exit;
  Include(P.Has, f);
  if idx = 1 then Include(P.Flags, fl);
end;

procedure TStyleForm.SetVisible(c: array of TControl; v: Boolean);
var
  i: Integer;
begin
  for i := 0 to High(c) do c[i].Visible := v;
end;

{ ----- construction }

constructor TStyleForm.Build(AOwner: TComponent; ADoc: TRichDoc);
const
  X0 = 250;
var
  cx, cy: Integer;
  lbls: array of TControl;

  { a labelled field: the label above, the field below }
  function Cell(const Cap: string; x, y, w: Integer; para: Boolean): TLabel;
  begin
    Result := FlatLabel(Self, Cap, S_(x), S_(y), False);
    Result.Font.Height := -S_(12);
    Result.Font.Color := Theme.Muted;
    if para then begin SetLength(FParaOnly, Length(FParaOnly) + 1); FParaOnly[High(FParaOnly)] := Result; end;
  end;

  function Fld(const Cap: string; x, y, w: Integer; para: Boolean = False): TEdit;
  begin
    Cell(Cap, x, y, w, para);
    Result := FlatField(Self, S_(x), S_(y + 17), S_(w));
    Result.OnChange := @FieldChange;
    if para then begin SetLength(FParaOnly, Length(FParaOnly) + 1); FParaOnly[High(FParaOnly)] := Result.Parent; end;
  end;

  function Cmb(const Cap: string; x, y, w: Integer; para: Boolean = False; Edit: Boolean = False): TFlatCombo;
  begin
    Cell(Cap, x, y, w, para);
    Result := TFlatCombo.Create(Self);
    Result.Parent := Self;
    Result.SetBounds(S_(x), S_(y + 17), S_(w), S_(32));
    Result.Editable := Edit;
    Result.OnSelect := @FieldChange;
    if Edit then Result.Edit.OnChange := @FieldChange;
    if para then begin SetLength(FParaOnly, Length(FParaOnly) + 1); FParaOnly[High(FParaOnly)] := Result; end;
  end;

  procedure Head(const Cap: string; y: Integer; para: Boolean);
  var
    l: TLabel;
  begin
    l := FlatLabel(Self, Cap, S_(X0), S_(y), True);
    if para then begin SetLength(FParaOnly, Length(FParaOnly) + 1); FParaOnly[High(FParaOnly)] := l; end;
  end;

  procedure CharOnly(c: TControl);
  begin
    SetLength(FCharOnly, Length(FCharOnly) + 1);
    FCharOnly[High(FCharOnly)] := c;
  end;

  procedure Tri(c: TFlatCombo);
  begin
    c.Items.Add(Inherit);
    c.Items.Add('on');
    c.Items.Add('off');
  end;

var
  y, i: Integer;
  L: TLabel;
  btn: TBCButton;
begin
  inherited CreateNew(AOwner);
  Scaled := False;
  FDoc := ADoc;
  ThemeDialog(Self);
  Caption := 'Styles';
  BorderStyle := bsDialog;
  Position := poOwnerFormCenter;
  ClientWidth := S_(X0 + 660);
  ClientHeight := S_(830);
  for i := 0 to ADoc.StyleCount - 1 do AddWork(ADoc.StyleAt(i), ADoc.StyleAt(i).Name);

  FList := TFlatListView.Create(Self);
  FList.Parent := Self;
  FList.SetBounds(S_(16), S_(16), S_(220), S_(600));
  FList.OnSelect := @ListSelect;
  FNewP := FlatButton(Self, 'New paragraph style', S_(16), S_(624), S_(220), False);
  FNewP.OnClick := @NewParaClick;
  FNewC := FlatButton(Self, 'New character style', S_(16), S_(662), S_(220), False);
  FNewC.OnClick := @NewCharClick;
  FDup := FlatButton(Self, 'Duplicate', S_(16), S_(700), S_(104), False);
  FDup.OnClick := @DupClick;
  FDel := FlatButton(Self, 'Delete', S_(132), S_(700), S_(104), False);
  FDel.OnClick := @DelClick;

  y := 12;
  FName := Fld('Name', X0, y, 230);
  FRole := Fld('Role (what it is, e.g. heading, bible-quote)', X0 + 240, y, 250);
  FOutline := Cmb('Outline level', X0 + 500, y, 130, True);
  FOutline.Items.Add('0 (not in outline)');
  for i := 1 to 9 do FOutline.Items.Add(IntToStr(i));
  Inc(y, 56);
  FBased := Cmb('Based on', X0, y, 230);
  FNext := Cmb('Next style (after Enter)', X0 + 240, y, 230, True);
  Inc(y, 60);
  Head('Character', y, False);
  Inc(y, 22);
  FFont := Cmb('Font', X0, y, 230, False, True);
  FSize := Fld('Size (pt)', X0 + 240, y, 80);
  Cell('Color', X0 + 330, y, 90, False);
  FSwatch := TPanel.Create(Self);
  FSwatch.Parent := Self;
  FSwatch.SetBounds(S_(X0 + 330), S_(y + 17), S_(32), S_(32));
  FSwatch.BevelOuter := bvNone;
  FColorBtn := FlatButton(Self, 'Pick', S_(X0 + 368), S_(y + 17), S_(60), False);
  FColorBtn.OnClick := @ColorClick;
  FColorClear := FlatButton(Self, 'Clear', S_(X0 + 434), S_(y + 17), S_(60), False);
  FColorClear.OnClick := @ColorClearClick;
  Cell('Highlight', X0 + 510, y, 90, False);
  FHiSwatch := TPanel.Create(Self);
  FHiSwatch.Parent := Self;
  FHiSwatch.SetBounds(S_(X0 + 510), S_(y + 17), S_(32), S_(32));
  FHiSwatch.BevelOuter := bvNone;
  FHiBtn := FlatButton(Self, 'Pick', S_(X0 + 548), S_(y + 17), S_(60), False);
  FHiBtn.OnClick := @HiClick;
  FHiClear := FlatButton(Self, 'Clear', S_(X0 + 614), S_(y + 17), S_(46), False);
  FHiClear.OnClick := @HiClearClick;
  Inc(y, 56);
  FBold := Cmb('Bold', X0, y, 118);       Tri(FBold);
  FItalic := Cmb('Italic', X0 + 128, y, 118); Tri(FItalic);
  FUnder := Cmb('Underline', X0 + 256, y, 118); Tri(FUnder);
  FStrike := Cmb('Strikethrough', X0 + 384, y, 118); Tri(FStrike);
  FPos := Cmb('Position', X0 + 512, y, 148);
  FPos.Items.Add(Inherit); FPos.Items.Add('superscript'); FPos.Items.Add('subscript'); FPos.Items.Add('normal');
  Inc(y, 60);
  { character styles have no paragraph part: here they get the text that is put round what a helper program sends in them }
  L := FlatLabel(Self, 'Text round it', S_(X0), S_(y), True);
  CharOnly(L);
  CharOnly(Cell('Before (for example [ )', X0, y + 22, 200, False));
  FTextBefore := FlatField(Self, S_(X0), S_(y + 22 + 17), S_(200));
  FTextBefore.OnChange := @FieldChange;
  CharOnly(FTextBefore.Parent);
  CharOnly(Cell('After (for example ] )', X0 + 210, y + 22, 200, False));
  FTextAfter := FlatField(Self, S_(X0 + 210), S_(y + 22 + 17), S_(200));
  FTextAfter.OnChange := @FieldChange;
  CharOnly(FTextAfter.Parent);
  L := FlatLabel(Self, 'Put before and after the text that a helper program sends in this style (the Bible helper: the verse numbers), as ordinary text.', S_(X0), S_(y + 84), False);
  L.Font.Height := -S_(12);
  L.Font.Color := Theme.Muted;
  CharOnly(L);
  Head('Paragraph', y, True);
  Inc(y, 22);
  FAlign := Cmb('Alignment', X0, y, 130, True);
  FAlign.Items.Add(Inherit); FAlign.Items.Add('Left'); FAlign.Items.Add('Center'); FAlign.Items.Add('Right'); FAlign.Items.Add('Justify');
  FLeft := Fld('Left indent (in)', X0 + 140, y, 100, True);
  FRight := Fld('Right indent (in)', X0 + 250, y, 100, True);
  FFirst := Fld('First line (in)', X0 + 360, y, 100, True);
  FKeep := Cmb('Keep with next', X0 + 470, y, 130, True);
  FKeep.Items.Add(Inherit); FKeep.Items.Add('yes'); FKeep.Items.Add('no');
  Inc(y, 56);
  FBefore := Fld('Space before (pt)', X0, y, 130, True);
  FAfter := Fld('Space after (pt)', X0 + 140, y, 100, True);
  FLine := Fld('Line spacing (%)', X0 + 250, y, 100, True);
  FBreak := Cmb('Page break before', X0 + 360, y, 130, True);
  FBreak.Items.Add(Inherit); FBreak.Items.Add('yes'); FBreak.Items.Add('no');
  FListKind := Cmb('List', X0 + 500, y, 130, True);
  FListKind.Items.Add(Inherit); FListKind.Items.Add('None'); FListKind.Items.Add('Bullets'); FListKind.Items.Add('Numbers');
  Inc(y, 56);
  FListFmt := Cmb('List numbers look like', X0, y, 230, True);
  for i := 0 to High(FmtNames) do FListFmt.Items.Add(FmtNames[i]);
  FListBul := Cmb('List bullet', X0 + 240, y, 130, True);
  for i := 0 to High(Bullets) do
    if Bullets[i] = #0 then FListBul.Items.Add('By level') else FListBul.Items.Add(UTF8Encode(UnicodeString(Bullets[i])));
  Inc(y, 58);
  L := FlatLabel(Self, 'Parts of an entry', S_(X0), S_(y), False);
  L.Font.Height := -S_(12);
  L.Font.Color := Theme.Muted;
  SetLength(FParaOnly, Length(FParaOnly) + 1); FParaOnly[High(FParaOnly)] := L;
  Inc(y, 17);
  FPartList := TFlatListView.Create(Self);
  FPartList.Parent := Self;
  FPartList.SetBounds(S_(X0), S_(y), S_(230), S_(132));
  FPartList.OnSelect := @PartSelect;
  SetLength(FParaOnly, Length(FParaOnly) + 1); FParaOnly[High(FParaOnly)] := FPartList;
  FPName := Fld('Part name', X0 + 240, y - 17, 200, True);
  FPName.OnChange := @PartChange;
  FPChar := Cmb('Character style', X0 + 450, y - 17, 180, True);
  FPChar.OnSelect := @PartChange;
  FPReq := Cmb('Required', X0 + 240, y + 39, 90, True);
  FPReq.Items.Add('yes'); FPReq.Items.Add('no');
  FPReq.OnSelect := @PartChange;
  FPPos := Cmb('Text from a helper', X0 + 340, y + 39, 170, True);
  FPPos.Items.Add('as it was sent'); FPPos.Items.Add('in the order listed');
  FPPos.OnSelect := @ArrangeChange;
  FPSep := Fld('Separator after', X0 + 520, y + 39, 110, True);
  FPSep.OnChange := @PartChange;
  btn := FlatButton(Self, 'Add', S_(X0 + 350), S_(y + 100), S_(60), False);
  btn.OnClick := @PartAdd;
  SetLength(FParaOnly, Length(FParaOnly) + 1); FParaOnly[High(FParaOnly)] := btn;
  btn := FlatButton(Self, 'Remove', S_(X0 + 416), S_(y + 100), S_(80), False);
  btn.OnClick := @PartRemove;
  SetLength(FParaOnly, Length(FParaOnly) + 1); FParaOnly[High(FParaOnly)] := btn;
  btn := FlatButton(Self, 'Up', S_(X0 + 502), S_(y + 100), S_(60), False);
  btn.OnClick := @PartUp;
  SetLength(FParaOnly, Length(FParaOnly) + 1); FParaOnly[High(FParaOnly)] := btn;
  btn := FlatButton(Self, 'Down', S_(X0 + 568), S_(y + 100), S_(62), False);
  btn.OnClick := @PartDown;
  SetLength(FParaOnly, Length(FParaOnly) + 1); FParaOnly[High(FParaOnly)] := btn;
  FPartIdx := -1;
  Inc(y, 144);
  L := FlatLabel(Self, 'Preview', S_(X0), S_(y), False);
  L.Font.Height := -S_(12);
  L.Font.Color := Theme.Muted;
  Inc(y, 17);
  FPrevDoc := TRichDoc.Create;
  FPreview := TDocPreview.Create(Self);
  FPreview.Parent := Self;
  FPreview.SetBounds(S_(X0), S_(y), S_(630), S_(86));
  FPreview.Attach(FPrevDoc);
  FPreview.TabStop := False;

  FlatButton(Self, 'OK', S_(X0 + 640 - 196), S_(784), S_(90), True).OnClick := @OkClick;
  FlatButton(Self, 'Cancel', S_(X0 + 640 - 98), S_(784), S_(90), False, mrCancel);

  FCur := -1;
  Rebuild(0);
  for i := 0 to High(FWork) do if FWork[i].Def.Name = 'Normal' then begin Rebuild(i); Break; end;
end;

destructor TStyleForm.Destroy;
begin
  FPrevDoc.Free;
  inherited Destroy;
end;

procedure TStyleForm.AddWork(const D: TStyleDef; const Orig: string);
begin
  SetLength(FWork, Length(FWork) + 1);
  FWork[High(FWork)].Def := D;
  FWork[High(FWork)].Orig := Orig;
end;

function TStyleForm.UniqueName(const Base: string): string;
var
  n, i: Integer;
  clash: Boolean;
begin
  n := 1;
  Result := Base;
  repeat
    clash := False;
    for i := 0 to High(FWork) do if SameText(FWork[i].Def.Name, Result) then clash := True;
    if clash then begin Inc(n); Result := Base + ' ' + IntToStr(n); end;
  until not clash;
end;

{ fill the list; Select is an index into FWork }
procedure TStyleForm.Rebuild(Select: Integer);
var
  pass, i, row: Integer;
begin
  FList.Clear;
  FRowMap := nil;
  row := -1;
  for pass := 0 to 1 do
  begin
    if pass = 0 then FList.Add('Paragraph styles', True) else FList.Add('Character styles', True);
    SetLength(FRowMap, Length(FRowMap) + 1);
    FRowMap[High(FRowMap)] := -1;
    for i := 0 to High(FWork) do
      if (FWork[i].Def.Kind = skParagraph) = (pass = 0) then
      begin
        FList.Add(FWork[i].Def.Name);
        SetLength(FRowMap, Length(FRowMap) + 1);
        FRowMap[High(FRowMap)] := i;
        if i = Select then row := High(FRowMap);
      end;
  end;
  FCur := Select;
  if row >= 0 then FList.ItemIndex := row;
  ShowWork(Select);
end;

procedure TStyleForm.ListSelect(Sender: TObject);
var
  w: Integer;
begin
  w := FRowMap[FList.ItemIndex];
  if w < 0 then Exit;
  FCur := w;
  ShowWork(w);
end;

{ the choices of the "based on" and "next style" boxes: styles of the right kind }
procedure TStyleForm.FillRefCombos;
var
  i: Integer;
  d: TStyleDef;
begin
  d := FWork[FCur].Def;
  FBased.Items.Clear;
  FBased.Items.Add(NoneText);
  FNext.Items.Clear;
  FNext.Items.Add(NoneText);
  for i := 0 to High(FWork) do
    if (FWork[i].Def.Kind = d.Kind) and (i <> FCur) then
    begin
      FBased.Items.Add(FWork[i].Def.Name);
      FNext.Items.Add(FWork[i].Def.Name);
    end;
end;

procedure TStyleForm.ShowWork(i: Integer);
var
  d: TStyleDef;
  k: Integer;
  s: string;
  isPara: Boolean;
begin
  if (i < 0) or (i > High(FWork)) then Exit;
  FLoading := True;
  try
    FCur := i;
    d := FWork[i].Def;
    isPara := d.Kind = skParagraph;
    FillRefCombos;
    FName.Text := d.Name;
    FName.Enabled := d.Name <> 'Normal';
    FRole.Text := d.Role;
    FOutline.ItemIndex := Min(9, Max(0, d.OutlineLevel));
    if d.BasedOn = '' then FBased.ItemIndex := 0 else FBased.Text := d.BasedOn;
    if d.NextStyle = '' then FNext.ItemIndex := 0 else FNext.Text := d.NextStyle;
    if cfName in d.Char.Has then FFont.Text := d.Char.FontName else FFont.Text := Inherit;
    if cfSize in d.Char.Has then FSize.Text := FormatFloat('0.#', d.Char.SizeHalfPt / 2, DefaultFormatSettings) else FSize.Text := '';
    FHasColor := cfColor in d.Char.Has;
    FColor := d.Char.Color;
    if FHasColor then FColorSlot := d.Char.ColorSlot else FColorSlot := 0;
    if FHasColor then FSwatch.Color := RGBToColor((FColor shr 16) and $FF, (FColor shr 8) and $FF, FColor and $FF)
    else FSwatch.Color := Theme.Panel;
    FHasHi := (cfHighlight in d.Char.Has) and (d.Char.Highlight <> 0);
    FHi := d.Char.Highlight and $FFFFFF;
    if FHasHi then FHiSwatch.Color := RGBToColor((FHi shr 16) and $FF, (FHi shr 8) and $FF, FHi and $FF)
    else FHiSwatch.Color := Theme.Panel;
    FBold.ItemIndex := TriIndex(d.Char, cfBold, ffBold);
    FItalic.ItemIndex := TriIndex(d.Char, cfItalic, ffItalic);
    FUnder.ItemIndex := TriIndex(d.Char, cfUnderline, ffUnderline);
    FStrike.ItemIndex := TriIndex(d.Char, cfStrike, ffStrike);
    if (cfSuper in d.Char.Has) and (ffSuper in d.Char.Flags) then FPos.ItemIndex := 1
    else if (cfSub in d.Char.Has) and (ffSub in d.Char.Flags) then FPos.ItemIndex := 2
    else if (cfSuper in d.Char.Has) or (cfSub in d.Char.Has) then FPos.ItemIndex := 3
    else FPos.ItemIndex := 0;
    if pfAlign in d.Para.Has then FAlign.ItemIndex := 1 + Ord(d.Para.V.Align) else FAlign.ItemIndex := 0;
    if pfLeft in d.Para.Has then FLeft.Text := IntToInch(d.Para.V.LeftIndent) else FLeft.Text := '';
    if pfRight in d.Para.Has then FRight.Text := IntToInch(d.Para.V.RightIndent) else FRight.Text := '';
    if pfFirst in d.Para.Has then FFirst.Text := IntToInch(d.Para.V.FirstIndent) else FFirst.Text := '';
    if pfBefore in d.Para.Has then FBefore.Text := IntToPt(d.Para.V.SpaceBefore) else FBefore.Text := '';
    if pfAfter in d.Para.Has then FAfter.Text := IntToPt(d.Para.V.SpaceAfter) else FAfter.Text := '';
    if pfLine in d.Para.Has then FLine.Text := IntToStr(d.Para.V.LinePercent) else FLine.Text := '';
    if pfBreak in d.Para.Has then FBreak.ItemIndex := 1 + Ord(not d.Para.V.BreakBefore) else FBreak.ItemIndex := 0;
    if pfKeep in d.Para.Has then FKeep.ItemIndex := 1 + Ord(not d.Para.V.KeepNext) else FKeep.ItemIndex := 0;
    if pfList in d.Para.Has then FListKind.ItemIndex := 1 + Ord(d.Para.V.ListKind) else FListKind.ItemIndex := 0;
    FListFmt.ItemIndex := 0;
    FListBul.ItemIndex := 0;
    if pfListFmt in d.Para.Has then
    begin
      FListFmt.ItemIndex := 1 + Ord(d.Para.V.ListFormat);
      for k := 0 to High(Bullets) do if Bullets[k] = d.Para.V.ListBullet then FListBul.ItemIndex := k;
    end;
    ShowParts;
    SetVisible(FParaOnly, isPara);
    SetVisible(FCharOnly, not isPara);
    FTextBefore.Text := d.TextBefore;
    FTextAfter.Text := d.TextAfter;
    FOutline.Parent.Invalidate;
    FDel.Enabled := d.Name <> 'Normal';
  finally
    FLoading := False;
  end;
  UpdatePreview;
end;

{ ----- parts }

function PartText(const P: TStylePart): string;
begin
  Result := P.Name;
  if P.CharStyle <> '' then Result := Result + '  (' + P.CharStyle + ')';
  if P.Required then Result := Result + '  *';
end;

{ the list is the parts in order with the text of the entry among them (row BodyIndex) }
function TStyleForm.BodyRow: Integer;
begin
  Result := Max(0, Min(FWork[FCur].Def.BodyIndex, Length(FWork[FCur].Def.Parts)));
end;

{ the part of a row, -1 for the row of the text }
function TStyleForm.RowPart(r: Integer): Integer;
var
  br: Integer;
begin
  br := BodyRow;
  if r < br then Result := r else if r = br then Result := -1 else Result := r - 1;
end;

procedure TStyleForm.ShowParts;
var
  k, r: Integer;
  d: TStyleDef;
begin
  d := FWork[FCur].Def;
  FPChar.Items.Clear;
  FPChar.Items.Add(NoneText);
  for k := 0 to High(FWork) do
    if FWork[k].Def.Kind = skCharacter then FPChar.Items.Add(FWork[k].Def.Name);
  FPartList.Clear;
  for r := 0 to Length(d.Parts) do
    if RowPart(r) < 0 then FPartList.Add('[ the text of the entry ]') else FPartList.Add(PartText(d.Parts[RowPart(r)]));
  FPartIdx := -1;
  FPartList.ItemIndex := 0;
  FPartIdx := 0;
  FLoading := True;
  try
    FPPos.ItemIndex := Ord(d.Arrange);
  finally
    FLoading := False;
  end;
  PartLoad;
end;

procedure TStyleForm.PartLoad;
var
  p: TStylePart;
  ok, isPart: Boolean;
begin
  ok := (FCur >= 0) and (FPartIdx >= 0) and (FPartIdx <= Length(FWork[FCur].Def.Parts));
  isPart := ok and (RowPart(FPartIdx) >= 0);
  FPName.Enabled := isPart;
  FPChar.Enabled := isPart;
  FPReq.Enabled := isPart;
  FPPos.Enabled := FCur >= 0;
  FPSep.Enabled := ok;
  FLoading := True;
  try
    if isPart then
    begin
      p := FWork[FCur].Def.Parts[RowPart(FPartIdx)];
      FPName.Text := p.Name;
      if p.CharStyle = '' then FPChar.ItemIndex := 0
      else if FPChar.Items.IndexOf(p.CharStyle) >= 0 then FPChar.ItemIndex := FPChar.Items.IndexOf(p.CharStyle)
      else FPChar.Text := p.CharStyle;
      FPReq.ItemIndex := Ord(not p.Required);
      FPSep.Text := p.Separator;
    end
    else
    begin
      FPName.Text := '';
      FPChar.ItemIndex := 0;
      FPReq.ItemIndex := 1;
      if ok then FPSep.Text := FWork[FCur].Def.BodySeparator else FPSep.Text := '';
    end;
  finally
    FLoading := False;
  end;
end;

procedure TStyleForm.PartSelect(Sender: TObject);
begin
  FPartIdx := FPartList.ItemIndex;
  PartLoad;
end;

procedure TStyleForm.ArrangeChange(Sender: TObject);
begin
  if FLoading or (FCur < 0) then Exit;
  FWork[FCur].Def.Arrange := FPPos.ItemIndex = 1;
  FChanged := True;
end;

procedure TStyleForm.PartChange(Sender: TObject);
var
  p: TStylePart;
  k: Integer;
begin
  if FLoading or (FCur < 0) or (FPartIdx < 0) or (FPartIdx > Length(FWork[FCur].Def.Parts)) then Exit;
  k := RowPart(FPartIdx);
  if k < 0 then
  begin
    FWork[FCur].Def.BodySeparator := FPSep.Text;
    FChanged := True;
    Exit;
  end;
  p.Name := Trim(FPName.Text);
  if (FPChar.Text = NoneText) or (FPChar.Text = '') then p.CharStyle := '' else p.CharStyle := FPChar.Text;
  p.Required := FPReq.ItemIndex = 0;
  p.Separator := FPSep.Text;
  FWork[FCur].Def.Parts[k] := p;
  FPartList.SetText(FPartIdx, PartText(p));
  FChanged := True;
end;

procedure TStyleForm.PartAdd(Sender: TObject);
var
  k: Integer;
  last: Boolean;
begin
  k := Length(FWork[FCur].Def.Parts);
  last := BodyRow = k;                  { the text was last: it stays last }
  SetLength(FWork[FCur].Def.Parts, k + 1);
  FWork[FCur].Def.Parts[k].Name := 'part ' + IntToStr(k + 1);
  FWork[FCur].Def.Parts[k].CharStyle := '';
  FWork[FCur].Def.Parts[k].Required := False;
  FWork[FCur].Def.Parts[k].Separator := '';
  if last then FWork[FCur].Def.BodyIndex := k + 1;
  FChanged := True;
  ShowParts;
  if last then FPartIdx := k else FPartIdx := k + 1;
  FPartList.ItemIndex := FPartIdx;
  PartLoad;
  FPName.SetFocus;
  FPName.SelectAll;
end;

procedure TStyleForm.PartRemove(Sender: TObject);
var
  k, n, r: Integer;
begin
  r := FPartIdx;
  if (r < 0) or (r > Length(FWork[FCur].Def.Parts)) then Exit;
  n := RowPart(r);
  if n < 0 then Exit;                   { the text of the entry stays }
  if n < BodyRow then Dec(FWork[FCur].Def.BodyIndex);
  for k := n to High(FWork[FCur].Def.Parts) - 1 do FWork[FCur].Def.Parts[k] := FWork[FCur].Def.Parts[k + 1];
  SetLength(FWork[FCur].Def.Parts, Length(FWork[FCur].Def.Parts) - 1);
  FChanged := True;
  ShowParts;
  FPartIdx := Min(r, Length(FWork[FCur].Def.Parts));
  FPartList.ItemIndex := FPartIdx;
  PartLoad;
end;

{ swaps two neighbouring rows of the list (parts and the text) }
procedure TStyleForm.MoveRow(r, r2: Integer);
var
  seq: array of Integer;
  parts: TStylePartArray;
  k, t, np: Integer;
begin
  np := Length(FWork[FCur].Def.Parts);
  if (r < 0) or (r2 < 0) or (r > np) or (r2 > np) then Exit;
  SetLength(seq, np + 1);
  for k := 0 to np do seq[k] := RowPart(k);
  t := seq[r]; seq[r] := seq[r2]; seq[r2] := t;
  parts := Copy(FWork[FCur].Def.Parts);
  for k := 0 to np do
    if seq[k] < 0 then FWork[FCur].Def.BodyIndex := k;
  { rebuild the parts in the new order }
  t := 0;
  for k := 0 to np do
    if seq[k] >= 0 then begin FWork[FCur].Def.Parts[t] := parts[seq[k]]; Inc(t); end;
  FChanged := True;
  ShowParts;
  FPartIdx := r2;
  FPartList.ItemIndex := r2;
  PartLoad;
end;

procedure TStyleForm.PartUp(Sender: TObject);
begin
  if FPartIdx >= 1 then MoveRow(FPartIdx, FPartIdx - 1);
end;

procedure TStyleForm.PartDown(Sender: TObject);
begin
  if (FPartIdx >= 0) and (FPartIdx < Length(FWork[FCur].Def.Parts)) then MoveRow(FPartIdx, FPartIdx + 1);
end;

{ ----- controls -> work }

procedure TStyleForm.FieldChange(Sender: TObject);
begin
  if FLoading or (FCur < 0) then Exit;
  Store;
end;

procedure TStyleForm.Store;
var
  d: TStyleDef;
  v: Double;
  i, k: Integer;
  oldName: string;
begin
  d := FWork[FCur].Def;
  oldName := d.Name;
  if d.Name <> 'Normal' then d.Name := Trim(FName.Text);
  d.Role := Trim(FRole.Text);
  if d.Kind = skCharacter then begin d.TextBefore := FTextBefore.Text; d.TextAfter := FTextAfter.Text; end;
  d.OutlineLevel := Max(0, FOutline.ItemIndex);
  if (FBased.ItemIndex = 0) or (FBased.Text = NoneText) then d.BasedOn := '' else d.BasedOn := FBased.Text;
  if (FNext.ItemIndex = 0) or (FNext.Text = NoneText) then d.NextStyle := '' else d.NextStyle := FNext.Text;
  { character properties }
  d.Char.Has := [];
  d.Char.Flags := [];
  if (Trim(FFont.Text) <> '') and (FFont.Text <> Inherit) then begin Include(d.Char.Has, cfName); d.Char.FontName := Trim(FFont.Text); end;
  if ParseNum(FSize.Text, v) and (v >= 1) and (v <= 400) then begin Include(d.Char.Has, cfSize); d.Char.SizeHalfPt := Round(v * 2); end;
  if FHasColor then begin Include(d.Char.Has, cfColor); d.Char.Color := FColor; d.Char.ColorSlot := FColorSlot; end;
  if FHasHi then begin Include(d.Char.Has, cfHighlight); d.Char.Highlight := HighlightOn or FHi; end;
  TriStore(d.Char, cfBold, ffBold, Max(0, FBold.ItemIndex));
  TriStore(d.Char, cfItalic, ffItalic, Max(0, FItalic.ItemIndex));
  TriStore(d.Char, cfUnderline, ffUnderline, Max(0, FUnder.ItemIndex));
  TriStore(d.Char, cfStrike, ffStrike, Max(0, FStrike.ItemIndex));
  { raised or lowered: normal says so explicitly, to cancel what a base style has }
  Exclude(d.Char.Has, cfSuper); Exclude(d.Char.Has, cfSub);
  Exclude(d.Char.Flags, ffSuper); Exclude(d.Char.Flags, ffSub);
  case FPos.ItemIndex of
    1: begin Include(d.Char.Has, cfSuper); Include(d.Char.Flags, ffSuper); end;
    2: begin Include(d.Char.Has, cfSub); Include(d.Char.Flags, ffSub); end;
    3: begin Include(d.Char.Has, cfSuper); Include(d.Char.Has, cfSub); end;
  end;
  if d.Kind = skParagraph then
  begin
    d.Para.Has := [];
    if FAlign.ItemIndex > 0 then begin Include(d.Para.Has, pfAlign); d.Para.V.Align := TParaAlign(FAlign.ItemIndex - 1); end;
    if ParseNum(FLeft.Text, v) then begin Include(d.Para.Has, pfLeft); d.Para.V.LeftIndent := Round(v * 1440); end;
    if ParseNum(FRight.Text, v) then begin Include(d.Para.Has, pfRight); d.Para.V.RightIndent := Round(v * 1440); end;
    if ParseNum(FFirst.Text, v) then begin Include(d.Para.Has, pfFirst); d.Para.V.FirstIndent := Round(v * 1440); end;
    if ParseNum(FBefore.Text, v) and (v >= 0) then begin Include(d.Para.Has, pfBefore); d.Para.V.SpaceBefore := Round(v * 20); end;
    if ParseNum(FAfter.Text, v) and (v >= 0) then begin Include(d.Para.Has, pfAfter); d.Para.V.SpaceAfter := Round(v * 20); end;
    if ParseNum(FLine.Text, v) and (v >= 20) and (v <= 1000) then begin Include(d.Para.Has, pfLine); d.Para.V.LinePercent := Round(v); end;
    if FBreak.ItemIndex > 0 then begin Include(d.Para.Has, pfBreak); d.Para.V.BreakBefore := FBreak.ItemIndex = 1; end;
    if FKeep.ItemIndex > 0 then begin Include(d.Para.Has, pfKeep); d.Para.V.KeepNext := FKeep.ItemIndex = 1; end;
    if FListKind.ItemIndex > 0 then begin Include(d.Para.Has, pfList); d.Para.V.ListKind := TListKind(FListKind.ItemIndex - 1); d.Para.V.ListLevel := 0; end;
    if (FListFmt.ItemIndex > 0) and (FListKind.ItemIndex > 0) then
    begin
      Include(d.Para.Has, pfListFmt);
      d.Para.V.ListFormat := TListFormat(FListFmt.ItemIndex - 1);
      d.Para.V.ListBullet := Bullets[Max(0, FListBul.ItemIndex)];
    end;
  end;
  FWork[FCur].Def := d;
  FChanged := True;
  if d.Name <> oldName then
  begin
    { the others that point to this style follow its new name }
    for i := 0 to High(FWork) do
    begin
      if FWork[i].Def.BasedOn = oldName then FWork[i].Def.BasedOn := d.Name;
      if FWork[i].Def.NextStyle = oldName then FWork[i].Def.NextStyle := d.Name;
      for k := 0 to High(FWork[i].Def.Parts) do
        if FWork[i].Def.Parts[k].CharStyle = oldName then FWork[i].Def.Parts[k].CharStyle := d.Name;
    end;
    for i := 0 to High(FRowMap) do
      if FRowMap[i] = FCur then FList.SetText(i, d.Name);
  end;
  UpdatePreview;
end;

procedure TStyleForm.SetOwnColor(C: Cardinal; Slot: Integer);
begin
  FColor := C;
  FColorSlot := Slot;
  FHasColor := True;
  FSwatch.Color := RGBToColor((C shr 16) and $FF, (C shr 8) and $FF, C and $FF);
  Store;
end;

procedure TStyleForm.PalPicked(Sender: TObject);
var
  cd: TColorDialog;
begin
  case FPal.Kind of
    pkTheme: SetOwnColor(FPal.Color, FPal.Slot + 1);
    pkColor: SetOwnColor(FPal.Color, 0);
    pkNone: ColorClearClick(nil);
    pkMore:
      begin
        cd := TColorDialog.Create(Self);
        try
          if FHasColor then cd.Color := RGBToColor((FColor shr 16) and $FF, (FColor shr 8) and $FF, FColor and $FF);
          if cd.Execute then
            SetOwnColor((Cardinal(Red(cd.Color)) shl 16) or (Cardinal(Green(cd.Color)) shl 8) or Cardinal(Blue(cd.Color)), 0);
        finally
          cd.Free;
        end;
      end;
  end;
end;

procedure TStyleForm.ColorClick(Sender: TObject);
var
  cd: TColorDialog;
begin
  if FCur < 0 then Exit;
  if StyleThemeOn then
  begin
    if FPal = nil then
    begin
      FPal := TFlatPalette.Create(Self);
      FPal.Parent := Self;
      FPal.Visible := False;
      FPal.OnPick := @PalPicked;
    end;
    FPal.SetThemeColors(StyleThemeColors);
    FPal.Popup(Self, FColorBtn.ClientToScreen(Point(0, FColorBtn.Height)), 'Automatic');
    Exit;
  end;
  cd := TColorDialog.Create(Self);
  try
    if FHasColor then cd.Color := RGBToColor((FColor shr 16) and $FF, (FColor shr 8) and $FF, FColor and $FF);
    if cd.Execute then SetOwnColor((Cardinal(Red(cd.Color)) shl 16) or (Cardinal(Green(cd.Color)) shl 8) or Cardinal(Blue(cd.Color)), 0);
  finally
    cd.Free;
  end;
end;

procedure TStyleForm.ColorClearClick(Sender: TObject);
begin
  FHasColor := False;
  FColorSlot := 0;
  FSwatch.Color := Theme.Panel;
  if not FLoading then Store;
end;

procedure TStyleForm.HiClick(Sender: TObject);
var
  cd: TColorDialog;
begin
  if FCur < 0 then Exit;
  cd := TColorDialog.Create(Self);
  try
    if FHasHi then cd.Color := RGBToColor((FHi shr 16) and $FF, (FHi shr 8) and $FF, FHi and $FF)
    else cd.Color := RGBToColor($FF, $FF, $00);
    if cd.Execute then
    begin
      FHi := (Cardinal(Red(cd.Color)) shl 16) or (Cardinal(Green(cd.Color)) shl 8) or Cardinal(Blue(cd.Color));
      FHasHi := True;
      FHiSwatch.Color := cd.Color;
      Store;
    end;
  finally
    cd.Free;
  end;
end;

procedure TStyleForm.HiClearClick(Sender: TObject);
begin
  FHasHi := False;
  FHiSwatch.Color := Theme.Panel;
  if not FLoading then Store;
end;

{ ----- list commands }

procedure TStyleForm.NewParaClick(Sender: TObject);
var
  d: TStyleDef;
begin
  d := Default(TStyleDef);
  d.Name := UniqueName('New Style');
  d.Kind := skParagraph;
  d.BasedOn := 'Normal';
  AddWork(d, '');
  FChanged := True;
  Rebuild(High(FWork));
  FName.SetFocus;
  FName.SelectAll;
end;

procedure TStyleForm.NewCharClick(Sender: TObject);
var
  d: TStyleDef;
begin
  d := Default(TStyleDef);
  d.Name := UniqueName('New Character Style');
  d.Kind := skCharacter;
  AddWork(d, '');
  FChanged := True;
  Rebuild(High(FWork));
  FName.SetFocus;
  FName.SelectAll;
end;

procedure TStyleForm.DupClick(Sender: TObject);
var
  d: TStyleDef;
begin
  if FCur < 0 then Exit;
  d := FWork[FCur].Def;
  d.Name := UniqueName(d.Name + ' copy');
  AddWork(d, '');
  FChanged := True;
  Rebuild(High(FWork));
end;

procedure TStyleForm.DelClick(Sender: TObject);
var
  i, n: Integer;
begin
  if (FCur < 0) or (FWork[FCur].Def.Name = 'Normal') then Exit;
  n := 0;
  if FWork[FCur].Orig <> '' then
  begin
    for i := 0 to FDoc.ParaCount - 1 do if FDoc.ParaStyleName(i) = FWork[FCur].Orig then Inc(n);
    if (n > 0) and (MessageDlg('Delete style', Format('%d paragraph(s) use "%s". They will become Normal. Delete it?', [n, FWork[FCur].Def.Name]),
        mtConfirmation, [mbYes, mbNo], 0) <> mrYes) then Exit;
  end;
  for i := FCur to High(FWork) - 1 do FWork[i] := FWork[i + 1];
  SetLength(FWork, Length(FWork) - 1);
  FChanged := True;
  FCur := -1;
  Rebuild(Max(0, Min(High(FWork), 0)));
end;

{ ----- preview }

procedure TStyleForm.UpdatePreview;
var
  i: Integer;
  ps: TPageSetup;
  f: TRunFormat;
  e: TDocPos;
  d: TStyleDef;
begin
  if (FCur < 0) or (FPrevDoc = nil) then Exit;
  d := FWork[FCur].Def;
  FPrevDoc.ClearStyles;
  for i := 0 to High(FWork) do FPrevDoc.DefineStyle(FWork[i].Def);
  FPrevDoc.DefaultAttrs := FDoc.DefaultAttrs;
  FPrevDoc.DefaultStyle := FDoc.DefaultStyle;
  ps := LetterPage;
  ps.Width := 8400; ps.MarginLeft := 0; ps.MarginRight := 0; ps.MarginTop := 0; ps.MarginBottom := 0;
  FPrevDoc.PageSetup := ps;
  FPrevDoc.SetPlainText('');
  f := EmptyFormat;
  if d.Kind = skParagraph then
  begin
    FPrevDoc.SetPlainText('The quick brown fox jumps over the lazy dog, and then it does so again to fill a second line.');
    FPrevDoc.SetParaStyle(0, 0, d.Name);
  end
  else
  begin
    e := FPrevDoc.InsertText(DocPos(0, 0), 'Some ordinary text, then ', f);
    f.Style := d.Name;
    e := FPrevDoc.InsertText(e, 'text in the character style', f);
    f.Style := '';
    FPrevDoc.InsertText(e, ', and ordinary text again.', f);
  end;
  FPreview.Changed;
end;

{ ----- OK }

function TStyleForm.Validate: Boolean;
var
  i, j, steps: Integer;
  cur: string;
  seen: Boolean;
begin
  Result := False;
  for i := 0 to High(FWork) do
  begin
    if FWork[i].Def.Name = '' then begin MessageDlg('Styles', 'A style has no name.', mtError, [mbOK], 0); Exit; end;
    for j := i + 1 to High(FWork) do
      if SameText(FWork[i].Def.Name, FWork[j].Def.Name) then
      begin
        MessageDlg('Styles', 'Two styles are called "' + FWork[i].Def.Name + '".', mtError, [mbOK], 0);
        Exit;
      end;
    { based-on chains must end }
    cur := FWork[i].Def.BasedOn;
    steps := 0;
    while cur <> '' do
    begin
      Inc(steps);
      if (steps > 40) or SameText(cur, FWork[i].Def.Name) then
      begin
        MessageDlg('Styles', '"' + FWork[i].Def.Name + '" is based on itself (through other styles).', mtError, [mbOK], 0);
        Exit;
      end;
      seen := False;
      for j := 0 to High(FWork) do
        if FWork[j].Def.Name = cur then begin cur := FWork[j].Def.BasedOn; seen := True; Break; end;
      if not seen then Break;
    end;
  end;
  Result := True;
end;

procedure TStyleForm.OkClick(Sender: TObject);
begin
  if Validate then ModalResult := mrOk;
end;

function StyleDialogEdit(Owner: TComponent; Doc: TRichDoc; out Sheet: TStyleDefArray; out Renames: TStyleRenames): Boolean;
var
  f: TStyleForm;
  i: Integer;
begin
  Result := False;
  Sheet := nil;
  Renames := nil;
  f := TStyleForm.Build(Owner, Doc);
  try
    if (f.ShowModal <> mrOk) or (not f.FChanged) then Exit;
    CloseFlatPopups;
    SetLength(Sheet, Length(f.FWork));
    for i := 0 to High(f.FWork) do
    begin
      Sheet[i] := f.FWork[i].Def;
      if (f.FWork[i].Orig <> '') and (f.FWork[i].Orig <> f.FWork[i].Def.Name) then
      begin
        SetLength(Renames, Length(Renames) + 1);
        Renames[High(Renames)].OldName := f.FWork[i].Orig;
        Renames[High(Renames)].NewName := f.FWork[i].Def.Name;
      end;
    end;
    Result := True;
  finally
    f.Free;
  end;
end;

function StyleDialog(Owner: TComponent; Doc: TRichDoc): Boolean;
var
  sheet: TStyleDefArray;
  rn: TStyleRenames;
begin
  Result := StyleDialogEdit(Owner, Doc, sheet, rn);
  if Result then Doc.ApplyStyleSheet(sheet, rn);
end;

end.
