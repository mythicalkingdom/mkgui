unit uRichView;
{$mode objfpc}{$H+}
{ The page view of mkwrite: lays a TRichDoc out as word-wrapped lines on a white page (continuous, no page breaks
  yet), paints it, and handles caret, selection, mouse and typing. Menu commands (clipboard, undo, formatting) are
  public methods; the main form binds them to shortcuts. Layout is in page pixels at 96 dpi. }

interface

uses
  Classes, SysUtils, Graphics, Controls, Forms, StdCtrls, ExtCtrls, Clipbrd, LCLType, LCLIntf, Math,
  BGRABitmap, BGRABitmapTypes, uTheme, uFlat, uRich, uLayout, uToc, uClip, uSmart, uViewSpell;

type
  TIntArray = array of Integer;

  TTableOp = (toRowAbove, toRowBelow, toColLeft, toColRight, toDelRow, toDelCol, toDelTable);
  TLinkEvent = procedure(Sender: TObject; const URL: string) of object;

  TRichView = class;

  { measures text with the view's canvas, for the layout }
  TCanvasMeasurer = class(TTextMeasurer)
  private
    FView: TRichView;
  public
    constructor Create(AView: TRichView);
    function Width(const a: TCharAttrs; const s: UnicodeString): Integer; override;
    procedure Metrics(const a: TCharAttrs; out Asc, Desc: Integer); override;
  end;

  TRichView = class(TCustomControl)
  private
    FDoc: TRichDoc;
    FBmp, FMz: TBGRABitmap;      { the rendered view; a bitmap just for measuring text }
    FBmpValid: Boolean;
    FDragBar: Boolean;
    FResizing: Boolean;                 { dragging a corner of the selected picture }
    FResizeCorner: Integer;             { 0 top left, 1 top right, 2 bottom left, 3 bottom right }
    FResizeX0, FResizeW0, FResizeH0: Integer;   { where the drag began (view x) and the size then, in twips }
    FResizeFirst: Boolean;
    FMarkB, FMarkK: TDocPos;            { the block marks of ^KB and ^KK }
    FHaveB, FHaveK: Boolean;
    FPrevPos: TDocPos;                  { where the caret was before the last jump (^QP) }
    FColDrag: Boolean;                  { dragging the border to the right of a table column }
    FColTable, FColIndex: Integer;      { the table (its first paragraph) and the column }
    FColX0: Integer;
    FColProps: TTableProps;             { the table as the drag began }
    FDragOff: Integer;
    FZoom: Integer;               { percent; 100 = real size (96 dpi, scaled for the screen) }
    FZ: Double;                   { screen pixels per layout pixel }
    FScrollX: Integer;            { in layout pixels, like FScrollY }
    FDragBarH: Boolean;
    FLayout: TLayout;
    FMeasure: TCanvasMeasurer;
    FPics: array of TBGRABitmap;      { decoded pictures of the document, by number }
    FPicData: array of RawByteString; { the bytes each was made from: a different document has different bytes }
    FDirty: Boolean;
    FScrollY: Integer;
    FAnchor, FCaret: TDocPos;
    FGoalX: Integer;             { x kept while moving up and down, -1 = take from the caret }
    FPending: TRunFormat;        { format for the next typed text after a format change without selection }
    FPendingValid: Boolean;
    FCaretOn: Boolean;
    FBlink: TTimer;
    FDragging: Boolean;
    FTyping: Boolean;            { the last action was typing: more typing merges into one undo step }
    FOnState: TNotifyEvent;
    FOnPainted: TNotifyEvent;
    FOnModified: TNotifyEvent;
    FOnHeaderFooter: TNotifyEvent;
    FOnLink: TLinkEvent;
    FSpellOn: Boolean;
    FSmart: Boolean;
    FSpellTexts: array of UnicodeString;       { per paragraph: the text that was checked and the misspelled words in it }
    FSpellR: array of TViewSpellRanges;
    FSpellOk: array of Boolean;
    FSpellMenu: TFlatList;
    FSpellItems: TStringList;
    FSpellSug: TStringList;
    FSpellPara, FSpellA, FSpellB: Integer;
    procedure SetSpellOn(v: Boolean);
    function SpellFor(Para: Integer): TViewSpellRanges;
    procedure SpellPicked(Sender: TObject);
    procedure SpellMenuAt(X, Y: Integer);
  private
    FOwnsDoc, FFlat, FReadOnly: Boolean;
    FViewer: Boolean;               { a viewer: see AttachViewer }
    FStripH: Integer;               { viewer: the height of the text, in layout pixels }
    FLastX, FLastY: Integer;
    procedure FitViewer;
    procedure ViewerKey(var Key: Word; Shift: TShiftState);
    function GetScrollFraction: Double;
    procedure SetScrollFraction(V: Double);
    procedure Redraw;
    procedure RenderBitmap;
    procedure BmpFont(B: TBGRABitmap; const a: TCharAttrs; Scale: Double = 1.0);
    function Zs(v: Integer): Integer;           { a layout length on the screen }
    function WordMode(const a: TCharAttrs): Boolean;
    function SegScale(const a: TCharAttrs): Double;
    procedure SegWords(const S: TSeg; x0: Integer; out Starts, Ends, Xs: TIntArray; out XEnd: Integer; out SpW: Integer);
    function SegX0(const L: TLine; n, pl: Integer): Integer;
    function SegZX(const S: TSeg; x0, k: Integer): Integer;
    procedure DrawSegText(B: TBGRABitmap; const S: TSeg; x0, y, Base: Integer; Col: TBGRAPixel);
    function ZXOfPos(const L: TLine; off: Integer; pl: Integer): Integer;   { screen x of a position, measured as the text is drawn }
    function VW: Integer;                       { the view's size in layout pixels }
    function VH: Integer;
    procedure SetZoom(v: Integer);
    procedure UpdateZ;
    function ThumbRectH(out R: TRect): Boolean;
    procedure DragBarHTo(X: Integer);
    function ThumbRect(out R: TRect): Boolean;
    procedure DragBarTo(Y: Integer);
    procedure DrawPicture(B: TBGRABitmap; Id, x, y, w, h: Integer);
    function PictureRect(out R: TRect): Boolean;    { the selected picture in view coordinates }
    function HandleAt(X, Y: Integer): Integer;       { the corner handle of the selected picture at X, Y, or -1 }
    procedure ResizeDrag(X: Integer);
    function ColumnBorderAt(X, Y: Integer; out TableFirst, Col: Integer): Boolean;
    procedure ColumnDrag(X: Integer);
    procedure DrawLines(B: TBGRABitmap; const Arr: TLineArray; ox, oy: Integer);
    procedure DrawStories(B: TBGRABitmap; pg, pl, sy: Integer);
    function InHeaderFooterArea(x, y: Integer): Boolean;
    procedure DocChanged(Sender: TObject);
    procedure BlinkTick(Sender: TObject);
    procedure SetFontFor(const a: TCharAttrs);
    function TextW(const a: TCharAttrs; const s: UnicodeString): Integer;
    function PageTop(pg: Integer): Integer;
    function TotalH: Integer;
    function LineTop(const L: TLine): Integer;       { document y of a line }
    procedure EnsureLayout;
    procedure UpdateBar;
    function PageLeft: Integer;
    function LineIndexOf(p: TDocPos): Integer;
    function XOfPos(const L: TLine; off: Integer): Integer;
    function PosFromXY(x, y: Integer): TDocPos;
    function OffsetAtZoomed(const L: TLine; lx: Integer): Integer;
    function FloatAt(x, y: Integer): Integer;
    function PageAtY(dy: Integer): Integer;
    function LineEndCaret(const L: TLine): Integer;
    procedure SetCaret(p: TDocPos; Extend: Boolean; KeepGoal: Boolean = False);
    procedure CaretMoved;
    procedure ScrollToCaret;
    procedure StateChanged;
    function HasSel: Boolean;
    procedure SelBounds(out a, b: TDocPos);
    function InsertFormat: TRunFormat;
    procedure InsertString(const s: UnicodeString; Typing: Boolean);
    procedure DeleteSel;
    function StepLeft(p: TDocPos): TDocPos;
    function StepRight(p: TDocPos): TDocPos;
    function WordLeft(p: TDocPos): TDocPos;
    function WordRight(p: TDocPos): TDocPos;
    procedure MoveVertical(Lines: Integer; Extend: Boolean);
    function StepLine(li, Dir: Integer): Integer;
    procedure MoveToPara(p: Integer);
  protected
    procedure Paint; override;
    procedure Resize; override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    procedure UTF8KeyPress(var UTF8Key: TUTF8Char); override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure DblClick; override;
    function DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean; override;
    procedure DoEnter; override;
    procedure DoExit; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    property Doc: TRichDoc read FDoc;
    property Zoom: Integer read FZoom write SetZoom;      { percent }
    procedure ZoomFit(WholePage: Boolean);
    property SmartText: Boolean read FSmart write FSmart;             { curly quotes and em dashes as you type }
    property SpellCheck: Boolean read FSpellOn write SetSpellOn;      { underline misspelled words, suggestions on right click }
    procedure SpellFlush;                                              { check again (after another language or a word added) }
    property OnState: TNotifyEvent read FOnState write FOnState;        { caret, selection or format changed }
    property OnPainted: TNotifyEvent read FOnPainted write FOnPainted;  { after each paint: scrolled, zoomed, resized }
    property OnModified: TNotifyEvent read FOnModified write FOnModified;
    property OnMouseDown;
    property OnLinkClick: TLinkEvent read FOnLink write FOnLink;                          { Ctrl+click on a link }
    property OnHeaderFooter: TNotifyEvent read FOnHeaderFooter write FOnHeaderFooter;   { double click in a page's header or footer area }

    procedure NewDocument;
    procedure PageSetupChanged;
    procedure ThemeChanged;
    function CaretPage: Integer;
    function CaretLine: TLine;
    function PageCount: Integer;
    procedure LoadText(const s: UnicodeString);
    procedure DocumentReplaced;             { call after the document was loaded into Doc from a file }
    function CurrentAttrs: TCharAttrs;      { of the selection's first character, or what typing would get }
    function CurrentStyle: TParaStyle;       { resolved }
    function CurrentStyleName: string;
    function CurrentCharStyleName: string;
    function Caret: TDocPos;
    function SelectionText: UnicodeString;

    procedure CopyToClipboard;
    procedure CutToClipboard;
    procedure PasteFromClipboard;
    procedure PasteAsPlainText;
    procedure SelectAll;
    procedure Undo;
    procedure Redo;
    procedure ToggleFlag(f: TFontFlag);
    procedure ToggleScript(f: TFontFlag);        { ffSuper or ffSub: on, off, or the other one off }
    procedure ApplyMod(const m: TCharProps; Drop: TCharFields = []);
    procedure SetTextColor(AColor: Integer);      { $RRGGBB, -1 = automatic (the color of the style) }
    procedure DrawBorders(B: TBGRABitmap; const L: TLine; x1, y1, x2, y2: Integer);
    procedure SetHighlight(AColor: Integer);      { $RRGGBB, -1 = none }
    procedure SetAlign(a: TParaAlign);
    { the ruler: where the text area is on the screen, and the indents and tab stops of the caret's paragraph }
    procedure RulerInfo(out Origin: Integer; out PxPerTwip: Double; out PageL, PageR, TextTw: Integer);
    function RulerPara(out ALeft, AFirst, ARight: Integer; out Tabs: TTabArray; out ShowIndents: Boolean): Boolean;
    procedure SetIndents(ALeft, AFirst, ARight: Integer);
    procedure SetTabs(const Tabs: TTabArray);
    procedure SetParaStyleName(const StyleName: string);
    procedure SetCharStyleName(const StyleName: string);
    procedure ChangeIndent(Delta: Integer);        { list items change their level instead }
    procedure SetLineSpacing(Percent: Integer);     { of the paragraphs of the selection }
    procedure ParaSpacing(out Percent, BeforeTw, AfterTw: Integer);    { of the first paragraph of the selection }
    procedure SetParaSpacing(Percent, BeforeTw, AfterTw: Integer);
    { F7: the next (previous) misspelled word is selected, from the caret and round the end of the document;
      0 found, 1 none, 2 checking is off or there is no dictionary }
    function NextMisspelling(Forward: Boolean): Integer;
    function CurrentListOptions(out Kind: TListKind; out Fmt: TListFormat; out Bullet: WideChar; out Start: Integer): Boolean;
    { the paragraphs of the selection get this kind of list, with this look; the first of them starts numbering at Start }
    procedure SetListOptions(Kind: TListKind; Fmt: TListFormat; Bullet: WideChar; Start: Integer);
    procedure RestartNumbering;                    { the item at the caret is number 1 }
    procedure ToggleList(Kind: TListKind);         { the paragraphs of the selection become items of this kind of list, or stop being items }
    { pictures }
    function InsertPicture(const FileName: string; out Err: string): Boolean;     { at the caret, at its natural size or the width of the text }
    { WordStar-style editing; each returns a short message when it cannot do what was asked, else '' }
    function BlockMark(AtBegin: Boolean): string;                 { ^KB, ^KK }
    procedure BlockUnmark;                                         { ^KH }
    function BlockCopyMove(Move: Boolean): string;                 { ^KC, ^KV: the selection to the caret }
    procedure BlockDelete;                                         { ^KY }
    procedure DeleteLine;                                          { ^Y: the paragraph }
    procedure DeleteWord;                                          { ^T: from the caret to the next word }
    procedure DeleteToLineEnd;                                     { ^QY }
    procedure JumpTo(Where: Char);                                 { R start, C end of the document, S, D of the line, B, K block marks, P back }
    function CaretPara: Integer;
    function SourcePara: Integer;            { the paragraph that Edit Helper Text works on: the first one with helper text in the selection, else the caret's }
    function PageOfPara(Para: Integer): Integer;       { the page (from 1) a paragraph starts on }
    function InsertToc(Levels: Integer; Pages: Boolean): string;     { a table of contents at the caret; '' or what went wrong }
    function UpdateToc: string;
    procedure GotoParagraph(N: Integer);
    { search (Needle and Repl are UTF-8); each returns a message for the status bar }
    function FindNext(const Needle: string; Backward, MatchCase, Whole: Boolean): string;
    function ReplaceCurrent(const Needle, Repl: string; MatchCase, Whole: Boolean): string;
    function ReplaceEverywhere(const Needle, Repl: string; MatchCase, Whole: Boolean): string;
    function SelectedLine: string;                 { the selection when it is one short line, else '' }
    procedure InsertPlainText(const s: UnicodeString);
    function PictureAtSelection(out Id, WTw, HTw: Integer): Boolean;              { the selection is exactly one picture }
    function PictureWrap: TImageWrap;                                              { of the selected picture }
    procedure SetPictureSize(WTw, HTw: Integer; const Alt: string; Wrap: TImageWrap);                { of the selected picture }
    function InTable: Boolean;                          { the caret is in a table cell }
    procedure InsertTable(Rows, Cols: Integer);         { after the paragraph of the caret }
    { paragraphs from a helper program: after the caret's paragraph (in its place when that is empty), or in the place of
      EditCount paragraphs from EditFirst; '' or the reason it could not be done }
    procedure InheritFont(var Paras: TParaArray; EditFirst: Integer; Editing: Boolean);
    function InsertHelperText(const AParas: TParaArray; EditFirst, EditCount: Integer): string;
    procedure TableCommand(Op: TTableOp);
    function CurrentTableProps(out Props: TTableProps): Boolean;
    { Scope: 0 the cell the caret is in (all cells the selection reaches, if it spans cells), 1 its row, 2 its column, 3 the table;
      Shade 0 takes the background away }
    procedure ShadeCells(Scope: Integer; Shade: Cardinal);
    { the cells of the selection (in one row; with none, the cell and the one after it) become one cell; False if that cannot be done }
    function MergeCells: Boolean;
    function SplitCell: Boolean;
    procedure SelectRow;
    procedure SelectTable;
    function CurrentColumnWidth: Integer;                  { twips }
    procedure SetCurrentColumnWidth(Tw: Integer);
    procedure SetCurrentTableProps(const Props: TTableProps);
    function HasSelection: Boolean;
    function AllSelected: Boolean;                  { the whole text of the document is selected }
    function LinkAtSelection: string;               { the link at the caret, or at the start of the selection }
    { make the selection (or the link at the caret) a link to URL, '' = no link; Text: the text of a new link when
      nothing is selected and the caret is not in a link }
    procedure SetLinkTarget(const URL, LinkText: string);
    function ListLevelBy(Para, Delta: Integer): Boolean;   { move a list item to another level; False if it is no item or cannot }
    function EndListItem(Para: Integer): Boolean;           { an empty item: one level out, or no longer an item }
    { the selected text as a document of its own (same styles, fonts and page setup), for printing it; nil when nothing is selected }
    function SelectionDoc: TRichDoc;
    procedure TogglePageBreakBefore;
    procedure ToggleColumnBreakBefore;
    { lines round and a background behind the selected paragraphs; no sides and no shade takes them away }
    procedure SetParaBox(Sides: TBorderSides; LineColor, Shade: Cardinal);
    procedure ParaBox(out Sides: TBorderSides; out LineColor, Shade: Cardinal);
    procedure InsertHorizontalLine;
    { a new section starts at the paragraph of the caret, on a new page, with Cols text columns; 0 takes the section break away }
    procedure SetSection(Cols: Integer);
    function SectionHere: Integer;
    { footnotes: the text of the one at the caret (the marker just before or after it), changing it, or a new one here }
    function NoteAtCaret(out Note: string): Boolean;
    procedure SetNoteAtCaret(const Note: string);
    procedure InsertFootnote(const Note: string);
    procedure ToggleKeepWithNext;
    function UpdateStyleFromSelection: string;      { see TRichDoc.UpdateStyleFromSelection; returns what happened }
    procedure InsertField(Kind: TFieldKind);
    procedure InsertText(const S: UnicodeString);     { at the caret, replacing the selection }
    { show and edit another document, such as a header or footer, in this view; Flat lays it out as one strip as wide
      as the text area, without page frames. The view does not own that document. }
    procedure AttachDoc(ADoc: TRichDoc; AFlat: Boolean);
    property ReadOnly: Boolean read FReadOnly write FReadOnly;      { no caret, no editing: for previews }
    { a viewer shows ADoc as one strip as wide as the window (what a Markdown or HTML preview needs): zoom, a scroll bar, the
      mouse selects and Ctrl+C copies, a click on a link calls OnLinkClick, the keys scroll; nothing can be changed. The
      page width of ADoc is set to fit the window (the view does not own the document). After the text of the document was
      replaced call DocumentReplaced: a viewer keeps its place. }
    procedure AttachViewer(ADoc: TRichDoc);
    property Viewer: Boolean read FViewer;
    property ScrollFraction: Double read GetScrollFraction write SetScrollFraction;      { 0 top .. 1 end, of what can be scrolled }
    procedure ScrollToPara(Para: Integer);          { the paragraph is at the top of a viewer }
  end;

const
  PAGE_GAP = 12;

implementation

var
  GClip: TRichClip;        { the last thing copied in this program, with its formatting (any tab can paste it) }

function RGBToCol(c: Cardinal): TColor;
begin
  Result := TColor(((c and $FF) shl 16) or (c and $FF00) or ((c shr 16) and $FF));
end;

function IsWordCh(c: WideChar): Boolean;
begin
  Result := (c <> ' ') and (c <> #9) and (c <> #0);
end;

{ ===================================================================== measuring }

constructor TCanvasMeasurer.Create(AView: TRichView);
begin
  inherited Create;
  FView := AView;
end;

function TCanvasMeasurer.Width(const a: TCharAttrs; const s: UnicodeString): Integer;
begin
  Result := FView.TextW(a, s);
end;

procedure TCanvasMeasurer.Metrics(const a: TCharAttrs; out Asc, Desc: Integer);
var
  tm: TTextMetric;
begin
  FView.SetFontFor(a);
  GetTextMetrics(FView.Canvas.Handle, tm);
  Asc := tm.tmAscent;
  Desc := tm.tmDescent;
end;

{ ===================================================================== create }

constructor TRichView.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FDoc := TRichDoc.Create;
  FOwnsDoc := True;
  FDoc.OnChange := @DocChanged;
  FMeasure := TCanvasMeasurer.Create(Self);
  FLayout := TLayout.Create(FDoc, FMeasure);
  ControlStyle := ControlStyle + [csOpaque];
  DoubleBuffered := True;
  TabStop := True;
  Cursor := crIBeam;
  Color := TColor($00606060);
  FMz := TBGRABitmap.Create(1, 1);
  FBlink := TTimer.Create(Self);
  FBlink.Interval := 530;
  FBlink.OnTimer := @BlinkTick;
  FCaretOn := True;
  FGoalX := -1;
  FDirty := True;
  FZoom := 100;
  FZ := 1.0;
end;

destructor TRichView.Destroy;
var
  i: Integer;
begin
  FSpellItems.Free;
  FSpellSug.Free;
  FDoc.OnChange := nil;
  FLayout.Free;
  FMeasure.Free;
  for i := 0 to High(FPics) do FPics[i].Free;
  if FOwnsDoc then FDoc.Free;
  FBmp.Free;
  FMz.Free;
  inherited Destroy;
end;

procedure TRichView.AttachDoc(ADoc: TRichDoc; AFlat: Boolean);
begin
  FDoc.OnChange := nil;
  FLayout.Free;
  if FOwnsDoc then FDoc.Free;
  FOwnsDoc := False;
  FDoc := ADoc;
  FDoc.OnChange := @DocChanged;
  FFlat := AFlat;
  UpdateZ;
  if AFlat then Color := clWhite;
  FLayout := TLayout.Create(FDoc, FMeasure);
  FLayout.Flat := AFlat;
  FAnchor := DocPos(0, 0);
  FCaret := FAnchor;
  FScrollY := 0;
  FScrollX := 0;
  FDirty := True;
  Redraw;
end;

procedure TRichView.AttachViewer(ADoc: TRichDoc);
begin
  FViewer := True;
  FReadOnly := True;
  AttachDoc(ADoc, True);        { a strip, no page frames }
  FZoom := 100;
  UpdateZ;
  FitViewer;
end;

{ the page of the document is as wide as the window, without margins, and tall enough for any text }
procedure TRichView.FitViewer;
var
  pg: TPageSetup;
  w: Integer;
begin
  if FZ <= 0 then Exit;
  w := Max(120, Round(ClientWidth / FZ) - 16 - 12);
  pg := FDoc.PageSetup;
  if (pg.Width = w * 15) and (pg.MarginLeft = 0) and (pg.MarginRight = 0) and (pg.Height = 1000 * 15) then Exit;
  pg.Width := w * 15;
  pg.Height := 1000 * 15;
  pg.MarginLeft := 0;
  pg.MarginRight := 0;
  pg.MarginTop := 0;
  pg.MarginBottom := 0;
  pg.Columns := 1;
  FDoc.SetPageQuiet(pg);
  FDirty := True;
end;

procedure TRichView.ViewerKey(var Key: Word; Shift: TShiftState);
var
  mx, step: Integer;
begin
  EnsureLayout;
  mx := Max(0, TotalH - VH);
  step := 40;
  if ssCtrl in Shift then
  begin
    case Key of
      VK_C: begin CopyToClipboard; Key := 0; end;
      VK_A: begin SelectAll; Key := 0; end;
      VK_HOME: begin FScrollY := 0; Key := 0; end;
      VK_END: begin FScrollY := mx; Key := 0; end;
    end;
  end
  else
    case Key of
      VK_UP: begin FScrollY := FScrollY - step; Key := 0; end;
      VK_DOWN: begin FScrollY := FScrollY + step; Key := 0; end;
      VK_PRIOR: begin FScrollY := FScrollY - (VH - step); Key := 0; end;
      VK_NEXT: begin FScrollY := FScrollY + (VH - step); Key := 0; end;
      VK_HOME: begin FScrollY := 0; Key := 0; end;
      VK_END: begin FScrollY := mx; Key := 0; end;
    end;
  if Key = 0 then
  begin
    FScrollY := Max(0, Min(FScrollY, mx));
    Redraw;
  end;
end;

function TRichView.GetScrollFraction: Double;
var
  mx: Integer;
begin
  EnsureLayout;
  mx := Max(0, TotalH - VH);
  if mx = 0 then Result := 0 else Result := FScrollY / mx;
end;

procedure TRichView.SetScrollFraction(V: Double);
var
  mx: Integer;
begin
  EnsureLayout;
  mx := Max(0, TotalH - VH);
  FScrollY := Max(0, Min(mx, Round(Max(0.0, Min(1.0, V)) * mx)));
  Redraw;
end;

procedure TRichView.ScrollToPara(Para: Integer);
var
  li: Integer;
begin
  if (Para < 0) or (Para >= FDoc.ParaCount) then Exit;
  EnsureLayout;
  li := LineIndexOf(DocPos(Para, 0));
  FScrollY := Max(0, Min(LineTop(FLayout.Lines[li]), Max(0, TotalH - VH)));
  Redraw;
end;

procedure TRichView.InsertText(const S: UnicodeString);
begin
  if S <> '' then InsertString(S, False);
end;

procedure TRichView.InsertField(Kind: TFieldKind);
var
  at: TRunFormat;
begin
  at := InsertFormat;
  if HasSel then begin FDoc.Coalesce := False; DeleteSel; end;
  FCaret := FDoc.InsertField(FCaret, Kind, at);
  FAnchor := FCaret;
  FGoalX := -1;
  FTyping := False;
  FPendingValid := False;
  CaretMoved;
end;

procedure TRichView.DrawPicture(B: TBGRABitmap; Id, x, y, w, h: Integer);
var
  ms: TMemoryStream;
  src: TBGRABitmap;
  im: TDocImage;
begin
  if (Id < 1) or (Id > FDoc.ImageCount) then Exit;
  if Length(FPics) < Id then
  begin
    SetLength(FPics, Id);
    SetLength(FPicData, Id);
  end;
  im := FDoc.ImageAt(Id);
  if (FPics[Id - 1] = nil) or (Pointer(FPicData[Id - 1]) <> Pointer(im.Data)) then
  begin
    FreeAndNil(FPics[Id - 1]);
    FPicData[Id - 1] := im.Data;
    ms := TMemoryStream.Create;
    try
      ms.WriteBuffer(im.Data[1], Length(im.Data));
      ms.Position := 0;
      try
        FPics[Id - 1] := TBGRABitmap.Create(ms);
      except
        FPics[Id - 1] := nil;
      end;
    finally
      ms.Free;
    end;
  end;
  src := FPics[Id - 1];
  if src = nil then
  begin
    B.Rectangle(x, y, x + w, y + h, BGRA(160, 160, 160), dmSet);       { a picture that cannot be read }
    Exit;
  end;
  B.StretchPutImage(Rect(x, y, x + w, y + h), src, dmDrawWithTransparency);
end;

{ the lines of a paragraph's box that belong to this line: x1, y1 to x2, y2 are its corners in bitmap pixels }
procedure TRichView.DrawBorders(B: TBGRABitmap; const L: TLine; x1, y1, x2, y2: Integer);
var
  c: TBGRAPixel;
  w: Integer;
begin
  c := BGRA((L.BdColor shr 16) and $FF, (L.BdColor shr 8) and $FF, L.BdColor and $FF);
  w := Max(1, Zs(1));
  if bsTop in L.Bd then B.FillRect(x1, y1, x2, y1 + w, c, dmSet);
  if bsBottom in L.Bd then B.FillRect(x1, y2 - w, x2, y2, c, dmSet);
  if bsLeft in L.Bd then B.FillRect(x1, y1, x1 + w, y2, c, dmSet);
  if bsRight in L.Bd then B.FillRect(x2 - w, y1, x2, y2, c, dmSet);
end;

procedure TRichView.DrawLines(B: TBGRABitmap; const Arr: TLineArray; ox, oy: Integer);
var
  i, n, asc, dsc: Integer;
  c: Cardinal;
begin
  for i := 0 to High(Arr) do
  begin
    if (Arr[i].Shade <> 0) or (Arr[i].Bd <> []) then
    begin
      if Arr[i].Shade <> 0 then
        B.FillRect(Zs(ox + Arr[i].BdL), Zs(oy + Arr[i].Y), Zs(ox + Arr[i].BdR), Zs(oy + Arr[i].Y + Arr[i].H),
          BGRA((Arr[i].Shade shr 16) and $FF, (Arr[i].Shade shr 8) and $FF, Arr[i].Shade and $FF), dmSet);
      DrawBorders(B, Arr[i], Zs(ox + Arr[i].BdL), Zs(oy + Arr[i].Y), Zs(ox + Arr[i].BdR), Zs(oy + Arr[i].Y + Arr[i].H));
    end;
    if Arr[i].Marker <> '' then
    begin
      BmpFont(B, Arr[i].MarkerAttrs, FZ);
      c := Arr[i].MarkerAttrs.Color;
      FMeasure.Metrics(Arr[i].MarkerAttrs, asc, dsc);
      B.TextOut(Zs(ox + Arr[i].MarkerX), Zs(oy + Arr[i].Y + Arr[i].Asc - asc), UTF8Encode(Arr[i].Marker), BGRA((c shr 16) and $FF, (c shr 8) and $FF, c and $FF));
    end;
    for n := 0 to High(Arr[i].Segs) do
    begin
      if Arr[i].Segs[n].Image <> 0 then
      begin
        DrawPicture(B, Arr[i].Segs[n].Image, Zs(ox + Arr[i].X0 + Arr[i].Segs[n].X), Zs(oy + Arr[i].Y + Arr[i].Asc - Arr[i].Segs[n].ImgH),
          Zs(Arr[i].Segs[n].W), Zs(Arr[i].Segs[n].ImgH));
        Continue;
      end;
      if Arr[i].Segs[n].Attrs.Highlight <> 0 then
        B.FillRect(Zs(ox + Arr[i].X0 + Arr[i].Segs[n].X), Zs(oy + Arr[i].Y), Zs(ox + Arr[i].X0 + Arr[i].Segs[n].X + Arr[i].Segs[n].W), Zs(oy + Arr[i].Y + Arr[i].H),
          BGRA((Arr[i].Segs[n].Attrs.Highlight shr 16) and $FF, (Arr[i].Segs[n].Attrs.Highlight shr 8) and $FF, Arr[i].Segs[n].Attrs.Highlight and $FF), dmSet);
      BmpFont(B, Arr[i].Segs[n].Attrs, FZ);
      FMeasure.Metrics(Arr[i].Segs[n].Attrs, asc, dsc);
      DrawSegText(B, Arr[i].Segs[n], SegX0(Arr[i], n, ox), Zs(oy + Arr[i].Y + Arr[i].Asc - asc - Arr[i].Segs[n].Attrs.Rise), Zs(oy + Arr[i].Y + Arr[i].Asc - Arr[i].Segs[n].Attrs.Rise),
        BGRA((Arr[i].Segs[n].Attrs.Color shr 16) and $FF, (Arr[i].Segs[n].Attrs.Color shr 8) and $FF, Arr[i].Segs[n].Attrs.Color and $FF));
    end;
  end;
end;

{ the header and footer of one page, at the top of the page on screen sy }
procedure TRichView.DrawStories(B: TBGRABitmap; pg, pl, sy: Integer);
var
  ls: TLineArray;
  h, n: Integer;
  ps: TPageSetup;
begin
  ps := FDoc.PageSetup;
  if FDoc.HeaderFor(pg + 1) <> nil then
  begin
    FLayout.HeaderLines(pg + 1, FLayout.PageCount, ls, h);
    DrawLines(B, ls, pl + FLayout.MarginL, sy + TwipsToPx(ps.HeaderDistance));
  end;
  if FDoc.FooterFor(pg + 1) <> nil then
  begin
    FLayout.FooterLines(pg + 1, FLayout.PageCount, ls, h);
    DrawLines(B, ls, pl + FLayout.MarginL, sy + FLayout.PageH - TwipsToPx(ps.FooterDistance) - h);
  end;
  { the footnotes of the page, under a short rule }
  if (pg <= High(FLayout.NoteSep)) and (FLayout.NoteSep[pg] > 0) then
  begin
    B.FillRect(Zs(pl + FLayout.MarginL), Zs(sy + FLayout.NoteSep[pg]), Zs(pl + FLayout.MarginL + (FLayout.PageW - FLayout.MarginL - FLayout.MarginR) div 3),
      Zs(sy + FLayout.NoteSep[pg]) + Max(1, Zs(1)), BGRA(90, 90, 90), dmSet);
    for n := 0 to High(FLayout.Notes) do
      if FLayout.Notes[n].Page = pg then
        DrawLines(B, FLayout.Notes[n].Lines, pl + FLayout.MarginL, sy + FLayout.Notes[n].Top);
  end;
end;

function TRichView.InHeaderFooterArea(x, y: Integer): Boolean;
var
  dy, pg, rel: Integer;
begin
  EnsureLayout;
  dy := y + FScrollY;
  pg := PageAtY(dy);
  rel := dy - PageTop(pg);
  Result := (x >= PageLeft) and (x <= PageLeft + FLayout.PageW) and
            ((rel >= 0) and (rel < FLayout.MarginT) or (rel > FLayout.PageH - FLayout.MarginB) and (rel <= FLayout.PageH));
end;

procedure TRichView.NewDocument;
begin
  FDoc.Clear;
  FAnchor := DocPos(0, 0);
  FCaret := FAnchor;
  FPendingValid := False;
  FScrollY := 0;
  FDirty := True;
  Redraw;
  StateChanged;
end;

procedure TRichView.DocumentReplaced;
begin
  FAnchor := DocPos(0, 0);
  FCaret := FAnchor;
  FPendingValid := False;
  FTyping := False;
  if FViewer then FitViewer else FScrollY := 0;
  FDirty := True;
  Redraw;
  StateChanged;
end;

procedure TRichView.SetSpellOn(v: Boolean);
begin
  if v = FSpellOn then Exit;
  FSpellOn := v;
  Redraw;
end;

procedure TRichView.SpellFlush;
begin
  FSpellTexts := nil;
  FSpellR := nil;
  FSpellOk := nil;
  Redraw;
end;

function TRichView.SpellFor(Para: Integer): TViewSpellRanges;
var
  t: UnicodeString;
begin
  Result := nil;
  if (not FSpellOn) or (not ViewSpellActive) or (Para < 0) or (Para >= FDoc.ParaCount) then Exit;
  if Length(FSpellOk) <> FDoc.ParaCount then
  begin
    SetLength(FSpellTexts, FDoc.ParaCount);
    SetLength(FSpellR, FDoc.ParaCount);
    SetLength(FSpellOk, FDoc.ParaCount);
  end;
  t := FDoc.ParaText(Para);
  if not (FSpellOk[Para] and (FSpellTexts[Para] = t)) then
  begin
    ViewSpellRanges(t, FSpellR[Para]);
    FSpellTexts[Para] := t;
    FSpellOk[Para] := True;
  end;
  Result := FSpellR[Para];
end;

{ right click on a misspelled word: the word is selected and the suggestions are offered }
procedure TRichView.SpellMenuAt(X, Y: Integer);
var
  pos: TDocPos;
  r: TViewSpellRanges;
  i: Integer;
  f: TCustomForm;
  t: UnicodeString;
begin
  pos := PosFromXY(Round(X / FZ), Round(Y / FZ));
  r := SpellFor(pos.Para);
  for i := 0 to High(r) do
    if (pos.Offset >= r[i].First - 1) and (pos.Offset <= r[i].Last) then
    begin
      f := GetParentForm(Self);
      if f = nil then Exit;
      if FSpellMenu = nil then
      begin
        FSpellMenu := TFlatList.Create(Self);
        FSpellMenu.OnPick := @SpellPicked;
        FSpellItems := TStringList.Create;
        FSpellSug := TStringList.Create;
      end;
      CloseFlatPopups;
      t := FDoc.ParaText(pos.Para);
      FSpellPara := pos.Para;
      FSpellA := r[i].First - 1;
      FSpellB := r[i].Last;
      FAnchor := DocPos(pos.Para, FSpellA);
      FCaret := DocPos(pos.Para, FSpellB);
      FDragging := False;
      CaretMoved;
      if Assigned(ViewSpellSuggest) then ViewSpellSuggest(Copy(t, r[i].First, r[i].Last - r[i].First + 1), 6, FSpellSug);
      FSpellItems.Assign(FSpellSug);
      if FSpellItems.Count = 0 then FSpellItems.Add('(no suggestions)');
      FSpellItems.Add('Add to Dictionary');
      FSpellItems.Add('Ignore All');
      FSpellMenu.Popup(f, ClientToScreen(Point(X, Y + S_(14))), S_(220), FSpellItems, -1);
      Exit;
    end;
end;

procedure TRichView.SpellPicked(Sender: TObject);
var
  k: Integer;
  w: UnicodeString;
begin
  k := FSpellMenu.Picked;
  w := Copy(FDoc.ParaText(FSpellPara), FSpellA + 1, FSpellB - FSpellA);
  if k < 0 then Exit;
  if k = FSpellItems.Count - 2 then begin if Assigned(ViewSpellAdd) then ViewSpellAdd(w); SpellFlush; end
  else if k = FSpellItems.Count - 1 then begin if Assigned(ViewSpellIgnore) then ViewSpellIgnore(w); SpellFlush; end
  else if k < FSpellSug.Count then
  begin
    FAnchor := DocPos(FSpellPara, FSpellA);
    FCaret := DocPos(FSpellPara, FSpellB);
    FTyping := False;
    FDoc.BeginGroup;
    try
      InsertString(UTF8Decode(FSpellSug[k]), False);
    finally
      FDoc.EndGroup;
    end;
  end;
end;

procedure TRichView.LoadText(const s: UnicodeString);
begin
  FDoc.SetPlainText(s);
  DocumentReplaced;
end;

{ ===================================================================== layout }

procedure TRichView.SetFontFor(const a: TCharAttrs);
var
  st: TFontStyles;
begin
  with Canvas.Font do
  begin
    Name := a.FontName;
    Height := -Round(a.SizeHalfPt / 2 * 96 / 72);
    st := [];
    if ffBold in a.Flags then Include(st, fsBold);
    if ffItalic in a.Flags then Include(st, fsItalic);
    if ffUnderline in a.Flags then Include(st, fsUnderline);
    if ffStrike in a.Flags then Include(st, fsStrikeOut);
    Style := st;
    Color := RGBToCol(a.Color);
  end;
end;

procedure TRichView.UpdateZ;
begin
  if FFlat and not FViewer then FZ := 1.0 else FZ := FZoom / 100 * Sc;
end;

function TRichView.Zs(v: Integer): Integer;
begin
  if FZ = 1.0 then Result := v else Result := Round(v * FZ);
end;

function TRichView.VW: Integer;
begin
  Result := Max(1, Round(ClientWidth / FZ));
end;

function TRichView.VH: Integer;
begin
  Result := Max(1, Round(ClientHeight / FZ));
end;

procedure TRichView.SetZoom(v: Integer);
begin
  if v < 25 then v := 25;
  if v > 400 then v := 400;
  if v = FZoom then Exit;
  FZoom := v;
  UpdateZ;
  if FViewer then FitViewer;
  if not FDirty then UpdateBar;
  Redraw;
  StateChanged;
end;

{ fit the page to the window's width, or all of it into the window }
procedure TRichView.ZoomFit(WholePage: Boolean);
var
  z: Double;
begin
  EnsureLayout;
  z := (ClientWidth - S_(16)) / (FLayout.PageW + 2 * PAGE_GAP);
  if WholePage then z := Min(z, ClientHeight / (FLayout.PageH + 2 * PAGE_GAP));
  SetZoom(Round(z / Sc * 100));
  FScrollX := 0;
  if WholePage then ScrollToCaret;
end;

procedure TRichView.BmpFont(B: TBGRABitmap; const a: TCharAttrs; Scale: Double);
var
  st: TFontStyles;
begin
  B.FontQuality := fqFineAntialiasing;
  B.FontName := a.FontName;
  B.FontHeight := Max(1, Round(a.SizeHalfPt / 2 * 96 / 72 * Scale));
  st := [];
  if ffBold in a.Flags then Include(st, fsBold);
  if ffItalic in a.Flags then Include(st, fsItalic);
  if ffUnderline in a.Flags then Include(st, fsUnderline);
  if ffStrike in a.Flags then Include(st, fsStrikeOut);
  B.FontStyle := st;
end;

function TRichView.TextW(const a: TCharAttrs; const s: UnicodeString): Integer;
begin
  if s = '' then Exit(0);
  BmpFont(FMz, a);
  Result := FMz.TextSize(UTF8Encode(s)).cx;
end;


procedure TRichView.Redraw;
begin
  FBmpValid := False;
  Invalidate;
end;

procedure TRichView.ThemeChanged;
begin
  Redraw;
end;

procedure TRichView.EnsureLayout;
var
  i: Integer;
begin
  if not FDirty then Exit;
  FDirty := False;
  FLayout.Run;
  if FViewer then
  begin
    FStripH := 0;
    for i := 0 to High(FLayout.Lines) do
      FStripH := Max(FStripH, FLayout.Lines[i].Y + FLayout.Lines[i].H);
    Inc(FStripH, 16);
  end;
  UpdateBar;
end;

function TRichView.PageTop(pg: Integer): Integer;
begin
  if FFlat then Result := 4 else Result := PAGE_GAP + pg * (FLayout.PageH + PAGE_GAP);
end;

function TRichView.TotalH: Integer;
begin
  if FViewer then Exit(FStripH);
  Result := PageTop(FLayout.PageCount);
end;

function TRichView.LineTop(const L: TLine): Integer;
begin
  Result := PageTop(L.Page) + L.Y;
end;

function TRichView.PageAtY(dy: Integer): Integer;
begin
  Result := dy div (FLayout.PageH + PAGE_GAP);
  if Result < 0 then Result := 0;
  if Result >= FLayout.PageCount then Result := FLayout.PageCount - 1;
end;

procedure TRichView.PageSetupChanged;
begin
  FDirty := True;
  Redraw;
  StateChanged;
end;

function TRichView.PageCount: Integer;
begin
  EnsureLayout;
  Result := FLayout.PageCount;
end;

function TRichView.CaretLine: TLine;
var
  i: Integer;
begin
  i := LineIndexOf(FCaret);        { runs the layout if needed, before the array is read }
  Result := FLayout.Lines[i];
end;

function TRichView.CaretPage: Integer;
begin
  EnsureLayout;
  Result := CaretLine.Page + 1;
end;

procedure TRichView.UpdateBar;
var
  mx: Integer;
begin
  mx := Max(0, TotalH - VH);
  if FScrollY > mx then FScrollY := mx;
  if FScrollY < 0 then FScrollY := 0;
  mx := Max(0, FLayout.PageW + 2 * PAGE_GAP - VW);
  if FFlat or (VW >= FLayout.PageW + 2 * PAGE_GAP) then FScrollX := 0
  else if FScrollX > mx then FScrollX := mx;
  if FScrollX < 0 then FScrollX := 0;
end;

{ the scroll thumbs, drawn over the right and bottom edges of the view (in screen pixels) }
function TRichView.ThumbRect(out R: TRect): Boolean;
var
  total, th, ty: Integer;
begin
  total := Zs(TotalH);
  Result := ((not FFlat) or FViewer) and (total > ClientHeight);
  if not Result then Exit;
  th := Max(S_(36), ClientHeight * ClientHeight div total);
  ty := Zs(FScrollY) * (ClientHeight - th) div Max(1, total - ClientHeight);
  R := Rect(ClientWidth - S_(12), ty, ClientWidth - S_(3), ty + th);
end;

procedure TRichView.DragBarTo(Y: Integer);
var
  r: TRect;
  th, total: Integer;
begin
  if not ThumbRect(r) then Exit;
  total := Zs(TotalH);
  th := r.Bottom - r.Top;
  FScrollY := Max(0, Min(TotalH - VH, Round(Max(0, Min(total - ClientHeight, (Y - FDragOff) * (total - ClientHeight) div Max(1, ClientHeight - th))) / FZ)));
  Redraw;
end;

function TRichView.ThumbRectH(out R: TRect): Boolean;
var
  total, tw, tx: Integer;
begin
  total := Zs(FLayout.PageW + 2 * PAGE_GAP);
  Result := (not FFlat) and (total > ClientWidth);
  if not Result then Exit;
  tw := Max(S_(36), ClientWidth * ClientWidth div total);
  tx := Zs(FScrollX) * (ClientWidth - tw) div Max(1, total - ClientWidth);
  R := Rect(tx, ClientHeight - S_(12), tx + tw, ClientHeight - S_(3));
end;

procedure TRichView.DragBarHTo(X: Integer);
var
  r: TRect;
  tw, total: Integer;
begin
  if not ThumbRectH(r) then Exit;
  total := Zs(FLayout.PageW + 2 * PAGE_GAP);
  tw := r.Right - r.Left;
  FScrollX := Round(Max(0, Min(total - ClientWidth, (X - FDragOff) * (total - ClientWidth) div Max(1, ClientWidth - tw))) / FZ);
  Redraw;
end;

function TRichView.PageLeft: Integer;
begin
  if FFlat then Result := 8
  else if VW >= FLayout.PageW + 2 * PAGE_GAP then Result := (VW - FLayout.PageW) div 2
  else Result := PAGE_GAP - FScrollX;
end;

procedure TRichView.Resize;
begin
  inherited Resize;
  if FViewer then FitViewer;
  if not FDirty then UpdateBar;   { the layout is in page units and does not depend on the window size }
  Redraw;
end;

{ ===================================================================== position <-> pixels }

function TRichView.LineIndexOf(p: TDocPos): Integer;
begin
  EnsureLayout;
  Result := FLayout.LineIndexOf(p);
end;

function TRichView.XOfPos(const L: TLine; off: Integer): Integer;
begin
  Result := FLayout.XOfPos(L, off);
end;

{ the text is drawn in the zoomed font, whose width is not exactly the layout width times the zoom: the selection follows the drawing }
{ When zoomed, a font of another size has widths that are not those of the layout (the pixel size is rounded, the glyphs hinted):
  a long text would drift from the places the layout gave the other segments, and the blanks between segments would be eaten.
  So every word starts where the layout puts it (scaled) and is drawn in the font of the zoom; underlining and striking out are drawn as lines. }
function TRichView.WordMode(const a: TCharAttrs): Boolean;
begin
  Result := FZ <> 1.0;
end;

{ the factor the font's width really gets: its pixel height is a whole number, so it is not scaled by exactly the zoom }
function TRichView.SegScale(const a: TCharAttrs): Double;
var
  h: Integer;
begin
  h := Max(1, Round(a.SizeHalfPt / 2 * 96 / 72));
  Result := Max(1, Round(h * FZ)) / h;
end;

{ The words of a segment, placed for the screen: each starts where the layout puts it (scaled), but never nearer to the word before
  than the blank between them is wide in the font as it is drawn: that font is wider than the layout thinks, now and then, and a
  word drawn into the blank would stick to the next. Starts and Ends are 1-based character indexes (Ends = one past the word),
  Xs the screen x of each word and XEnd where the segment ends. }
procedure TRichView.SegWords(const S: TSeg; x0: Integer; out Starts, Ends, Xs: TIntArray; out XEnd: Integer; out SpW: Integer);
var
  i, j, n, base, prevEnd, nsp, w: Integer;
  eff: Double;
begin
  Starts := nil; Ends := nil; Xs := nil;
  eff := SegScale(S.Attrs);
  BmpFont(FBmp, S.Attrs, FZ);
  SpW := Max(1, FBmp.TextSize('| |').cx - FBmp.TextSize('||').cx);
  XEnd := x0 + Round(S.W * eff);
  prevEnd := x0;
  n := 0;
  i := 1;
  while i <= Length(S.Text) do
  begin
    nsp := 0;
    while (i <= Length(S.Text)) and (S.Text[i] = ' ') do begin Inc(i); Inc(nsp); end;
    if i > Length(S.Text) then
    begin
      XEnd := Max(XEnd, prevEnd + nsp * SpW);
      Break;
    end;
    j := i;
    while (j <= Length(S.Text)) and (S.Text[j] <> ' ') do Inc(j);
    base := x0;
    if i > 1 then Inc(base, Round((TextW(S.Attrs, Copy(S.Text, 1, i - 1) + '|') - TextW(S.Attrs, '|')) * eff));
    if n > 0 then base := Max(base, prevEnd + nsp * SpW);
    BmpFont(FBmp, S.Attrs, FZ);
    w := FBmp.TextSize(UTF8Encode(Copy(S.Text, i, j - i))).cx;
    SetLength(Starts, n + 1); SetLength(Ends, n + 1); SetLength(Xs, n + 1);
    Starts[n] := i; Ends[n] := j; Xs[n] := base;
    prevEnd := base + w;
    XEnd := Max(XEnd, prevEnd);
    Inc(n);
    i := j;
  end;
end;

{ the screen x where segment N of a line is drawn: after the segment before it, which is as wide as its font makes it }
function TRichView.SegX0(const L: TLine; n, pl: Integer): Integer;
var
  m, xe, spw: Integer;
  st, en, xs: TIntArray;
begin
  Result := Zs(pl + L.X0 + L.Segs[n].X);
  if FZ = 1.0 then Exit;
  m := n - 1;
  if (m >= 0) and (L.Segs[m].Image = 0) and (not L.Segs[m].IsTab) and (not L.Segs[m].IsField) and WordMode(L.Segs[m].Attrs) and
     (L.Segs[m].X + L.Segs[m].W = L.Segs[n].X) then
  begin
    SegWords(L.Segs[m], SegX0(L, m, pl), st, en, xs, xe, spw);
    Result := Max(Result, xe);
  end;
end;

{ the screen x of the character before which K characters of the segment text stand; x0 is the screen x of the segment }
function TRichView.SegZX(const S: TSeg; x0, k: Integer): Integer;
var
  st, en, xs: TIntArray;
  xe, spw, w, e: Integer;
begin
  if not WordMode(S.Attrs) then
  begin
    BmpFont(FBmp, S.Attrs, FZ);
    Exit(x0 + FBmp.TextSize(UTF8Encode(Copy(S.Text, 1, k))).cx);
  end;
  SegWords(S, x0, st, en, xs, xe, spw);
  Result := x0 + k * spw;
  if Length(st) = 0 then Exit(Min(Result, xe));
  if k < st[0] - 1 then Exit(Min(x0 + k * spw, xs[0]));
  BmpFont(FBmp, S.Attrs, FZ);
  for w := 0 to High(st) do
  begin
    if (k >= st[w] - 1) and (k <= en[w] - 1) then
      Exit(xs[w] + FBmp.TextSize(UTF8Encode(Copy(S.Text, st[w], k - (st[w] - 1)))).cx);
    if (w < High(st)) and (k > en[w] - 1) and (k < st[w + 1] - 1) then
    begin
      e := xs[w] + FBmp.TextSize(UTF8Encode(Copy(S.Text, st[w], en[w] - st[w]))).cx;
      Exit(Min(e + (k - (en[w] - 1)) * spw, xs[w + 1]));
    end;
  end;
  w := High(st);
  e := xs[w] + FBmp.TextSize(UTF8Encode(Copy(S.Text, st[w], en[w] - st[w]))).cx;
  Result := Min(e + (k - (en[w] - 1)) * spw, xe);
end;

procedure TRichView.DrawSegText(B: TBGRABitmap; const S: TSeg; x0, y, Base: Integer; Col: TBGRAPixel);
var
  st, en, xs: TIntArray;
  xe, spw, w, h, th: Integer;
begin
  if not WordMode(S.Attrs) then
  begin
    BmpFont(B, S.Attrs, FZ);      { the font may have been changed to place the segment }
    B.TextOut(x0, y, UTF8Encode(S.Text), Col);
    Exit;
  end;
  SegWords(S, x0, st, en, xs, xe, spw);
  BmpFont(B, S.Attrs, FZ);
  B.FontStyle := B.FontStyle - [fsUnderline, fsStrikeOut];
  for w := 0 to High(st) do
    B.TextOut(xs[w], y, UTF8Encode(Copy(S.Text, st[w], en[w] - st[w])), Col);
  { the lines run through the blanks as well, as one piece }
  h := Max(1, Round(S.Attrs.SizeHalfPt / 2 * 96 / 72 * FZ));
  th := Max(1, Round(h / 16));
  if ffUnderline in S.Attrs.Flags then B.FillRect(x0, Base + Max(1, Round(h / 10)), xe, Base + Max(1, Round(h / 10)) + th, Col, dmDrawWithTransparency);
  if ffStrike in S.Attrs.Flags then B.FillRect(x0, Base - Round(h * 0.3), xe, Base - Round(h * 0.3) + th, Col, dmDrawWithTransparency);
end;

function TRichView.ZXOfPos(const L: TLine; off: Integer; pl: Integer): Integer;
var
  n: Integer;
begin
  Result := Zs(pl + L.X0);
  for n := 0 to High(L.Segs) do
    if off <= L.Segs[n].EndOff then
    begin
      Result := Zs(pl + L.X0 + L.Segs[n].X);
      if off <= L.Segs[n].StartOff then Exit;
      if L.Segs[n].IsField then Exit(Zs(pl + L.X0 + L.Segs[n].X + L.Segs[n].W));
      Exit(SegZX(L.Segs[n], SegX0(L, n, pl), off - L.Segs[n].StartOff));
    end;
  if Length(L.Segs) > 0 then
    Result := Zs(pl + L.X0 + L.Segs[High(L.Segs)].X + L.Segs[High(L.Segs)].W);
end;

function TRichView.LineEndCaret(const L: TLine): Integer;
begin
  Result := FLayout.LineEndCaret(L);
end;

{ the floating picture at a point of the view (layout pixels), or -1 }
function TRichView.FloatAt(x, y: Integer): Integer;
var
  dy, pg, i, rx, ry: Integer;
begin
  Result := -1;
  EnsureLayout;
  dy := y + FScrollY;
  pg := PageAtY(dy);
  rx := x - PageLeft;
  ry := dy - PageTop(pg);
  for i := 0 to High(FLayout.Floats) do
    if (FLayout.Floats[i].Page = pg) and (rx >= FLayout.Floats[i].X) and (rx < FLayout.Floats[i].X + FLayout.Floats[i].W) and
       (ry >= FLayout.Floats[i].Y) and (ry < FLayout.Floats[i].Y + FLayout.Floats[i].H) then
      Exit(i);
end;

function TRichView.PosFromXY(x, y: Integer): TDocPos;
var
  dy, pg, i: Integer;
begin
  EnsureLayout;
  dy := y + FScrollY;
  pg := PageAtY(dy);
  i := FLayout.LineAtXY(pg, x - PageLeft, dy - PageTop(pg));
  Result := DocPos(FLayout.Lines[i].Para, OffsetAtZoomed(FLayout.Lines[i], x - PageLeft - FLayout.Lines[i].X0));
end;

{ the offset of a line nearest to a layout x (from the line's left edge). Zoomed, the text is drawn a little wider or narrower than
  the layout, so the places are those of the screen (ZXOfPos), not the layout's }
function TRichView.OffsetAtZoomed(const L: TLine; lx: Integer): Integer;
var
  off, last, d, best, bd: Integer;
  sx: Integer;
begin
  if FZ = 1.0 then Exit(FLayout.OffsetAtX(L, lx));
  sx := Zs(PageLeft + L.X0 + lx);
  last := FLayout.LineEndCaret(L);
  Result := L.StartOff;
  bd := Abs(ZXOfPos(L, L.StartOff, PageLeft) - sx);
  for off := L.StartOff + 1 to last do
  begin
    d := Abs(ZXOfPos(L, off, PageLeft) - sx);
    if d <= bd then begin bd := d; Result := off; end
    else if ZXOfPos(L, off, PageLeft) > sx then Break;
  end;
end;

{ ===================================================================== painting }

procedure TRichView.RenderBitmap;
var
  pl, i, n, sy, x1, x2, ly, pg, k, asc, dsc, x, y: Integer;
  L: TLine;
  sa, sb: TDocPos;
  sel: Boolean;
  lo, hi: Integer;
  sr: TViewSpellRanges;
  xs, ys: Single;
  deskc: TColor;
  tr: TRect;
  c: Cardinal;
begin
  if (FBmp = nil) or (FBmp.Width <> ClientWidth) or (FBmp.Height <> ClientHeight) then
  begin
    FBmp.Free;
    FBmp := TBGRABitmap.Create(Max(1, ClientWidth), Max(1, ClientHeight));
  end;
  if FFlat then deskc := clWhite else deskc := Theme.Desk;
  FBmp.Fill(Pix(deskc));
  pl := PageLeft;
  if not FFlat then
    for pg := 0 to FLayout.PageCount - 1 do
    begin
      sy := PageTop(pg) - FScrollY;
      if (sy + FLayout.PageH < 0) or (sy > VH) then Continue;
      for k := 1 to 5 do      { a soft shadow }
        FBmp.FillRoundRectAntialias(Zs(pl) - k + 1, Zs(sy) - k + 3, Zs(pl + FLayout.PageW) + k, Zs(sy + FLayout.PageH) + k + 2, k + 1, k + 1, PixA(Theme.Shadow, 16));
      FBmp.FillRect(Zs(pl), Zs(sy), Zs(pl + FLayout.PageW), Zs(sy + FLayout.PageH), BGRAWhite, dmSet);
      FBmp.RectangleAntialias(Zs(pl) - 0.5, Zs(sy) - 0.5, Zs(pl + FLayout.PageW) + 0.5, Zs(sy + FLayout.PageH) + 0.5, Pix(Theme.Line), 1);
      DrawStories(FBmp, pg, pl, sy);
    end;
  { table cells: a thin line around each, a fainter one for a table without borders so its cells can be seen }
  if not FFlat then
    for i := 0 to High(FLayout.Boxes) do
    begin
      sy := PageTop(FLayout.Boxes[i].Page) - FScrollY + FLayout.Boxes[i].Y;
      if (sy + FLayout.Boxes[i].H < 0) or (sy > VH) then Continue;
      if FLayout.Boxes[i].Shade <> 0 then
        FBmp.FillRect(Zs(pl + FLayout.Boxes[i].X), Zs(sy), Zs(pl + FLayout.Boxes[i].X + FLayout.Boxes[i].W + 1), Zs(sy + FLayout.Boxes[i].H + 1),
          BGRA((FLayout.Boxes[i].Shade shr 16) and $FF, (FLayout.Boxes[i].Shade shr 8) and $FF, FLayout.Boxes[i].Shade and $FF), dmSet);
      if FLayout.Boxes[i].Border then c := $FF202020 else c := $FFD0D0D0;
      FBmp.Rectangle(Zs(pl + FLayout.Boxes[i].X), Zs(sy), Zs(pl + FLayout.Boxes[i].X + FLayout.Boxes[i].W + 1), Zs(sy + FLayout.Boxes[i].H + 1),
        BGRA((c shr 16) and $FF, (c shr 8) and $FF, c and $FF), dmSet);
    end;
  sel := HasSel;
  SelBounds(sa, sb);
  { floating pictures: beside the text of their paragraph }
  for i := 0 to High(FLayout.Floats) do
  begin
    sy := PageTop(FLayout.Floats[i].Page) - FScrollY + FLayout.Floats[i].Y;
    if (sy + FLayout.Floats[i].H < 0) or (sy > VH) then Continue;
    x := pl + FLayout.Floats[i].X;
    DrawPicture(FBmp, FLayout.Floats[i].Image, Zs(x), Zs(sy), Zs(x + FLayout.Floats[i].W) - Zs(x), Zs(sy + FLayout.Floats[i].H) - Zs(sy));
    if sel and (FDoc.Compare(DocPos(FLayout.Floats[i].Para, FLayout.Floats[i].Offset), sa) >= 0) and
       (FDoc.Compare(DocPos(FLayout.Floats[i].Para, FLayout.Floats[i].Offset + 1), sb) <= 0) then
      FBmp.FillRect(Zs(x), Zs(sy), Zs(x + FLayout.Floats[i].W), Zs(sy + FLayout.Floats[i].H), PixA(Theme.Accent, 90), dmDrawWithTransparency);
  end;
  for i := 0 to High(FLayout.Lines) do
  begin
    L := FLayout.Lines[i];
    ly := LineTop(L) - FScrollY;
    if ly + L.H < 0 then Continue;
    if ly > VH then Break;
    if (L.Shade <> 0) or (L.Bd <> []) then
    begin
      if L.Shade <> 0 then
        FBmp.FillRect(Zs(pl + L.BdL), Zs(ly), Zs(pl + L.BdR), Zs(ly + L.H),
          BGRA((L.Shade shr 16) and $FF, (L.Shade shr 8) and $FF, L.Shade and $FF), dmSet);
      DrawBorders(FBmp, L, Zs(pl + L.BdL), Zs(ly), Zs(pl + L.BdR), Zs(ly + L.H));
    end;
    if sel and not L.Repeated and (FDoc.Compare(DocPos(L.Para, L.EndOff), sa) >= 0) and (FDoc.Compare(DocPos(L.Para, L.StartOff), sb) <= 0)
       and not ((FDoc.Compare(DocPos(L.Para, L.EndOff), sa) = 0) and (L.EndOff > L.StartOff)) then
    begin
      lo := L.StartOff;
      hi := L.EndOff;
      if L.Para = sa.Para then lo := Max(lo, sa.Offset);
      if L.Para = sb.Para then hi := Min(hi, sb.Offset);
      x1 := ZXOfPos(L, lo, pl);
      x2 := ZXOfPos(L, hi, pl);
      if L.Last and (L.Para < sb.Para) then Inc(x2, Zs(6));   { the paragraph mark is selected }
      if x2 > x1 then FBmp.FillRect(x1, Zs(ly), x2, Zs(ly + L.H), PixA(Theme.Accent, 70), dmDrawWithTransparency);
    end;
    if L.Marker <> '' then
    begin
      BmpFont(FBmp, L.MarkerAttrs, FZ);
      c := L.MarkerAttrs.Color;
      FMeasure.Metrics(L.MarkerAttrs, asc, dsc);
      FBmp.TextOut(Zs(pl + L.MarkerX), Zs(ly + L.Asc - asc), UTF8Encode(L.Marker), BGRA((c shr 16) and $FF, (c shr 8) and $FF, c and $FF));
    end;
    for n := 0 to High(L.Segs) do
    begin
      x := pl + L.X0 + L.Segs[n].X;
      if L.Segs[n].Image <> 0 then
      begin
        DrawPicture(FBmp, L.Segs[n].Image, Zs(x), Zs(ly + L.Asc - L.Segs[n].ImgH), Zs(x + L.Segs[n].W) - Zs(x), Zs(ly + L.Asc) - Zs(ly + L.Asc - L.Segs[n].ImgH));
        { a selected picture is tinted, so it can be seen to be selected }
        if sel and (FDoc.Compare(DocPos(L.Para, L.Segs[n].StartOff), sa) >= 0) and (FDoc.Compare(DocPos(L.Para, L.Segs[n].EndOff), sb) <= 0) then
          FBmp.FillRect(Zs(x), Zs(ly + L.Asc - L.Segs[n].ImgH), Zs(x + L.Segs[n].W), Zs(ly + L.Asc), PixA(Theme.Accent, 90), dmDrawWithTransparency);
        Continue;
      end;
      if L.Segs[n].IsTab then
      begin
        { a tab is only room, or room filled by its leader }
        if L.Segs[n].Leader <> '' then
        begin
          BmpFont(FBmp, L.Segs[n].Attrs, FZ);
          FMeasure.Metrics(L.Segs[n].Attrs, asc, dsc);
          FBmp.TextOut(Zs(x + L.Segs[n].LeaderX), Zs(ly + L.Asc - asc), UTF8Encode(L.Segs[n].Leader),
            BGRA((L.Segs[n].Attrs.Color shr 16) and $FF, (L.Segs[n].Attrs.Color shr 8) and $FF, L.Segs[n].Attrs.Color and $FF));
        end;
        Continue;
      end;
      if L.Segs[n].IsField then      { shade fields so they read as fields }
        FBmp.FillRect(Zs(x), Zs(ly), Zs(x + L.Segs[n].W), Zs(ly + L.H), BGRA(0, 0, 0, 28), dmDrawWithTransparency);
      if L.Segs[n].Attrs.Highlight <> 0 then
      begin
        c := L.Segs[n].Attrs.Highlight;
        FBmp.FillRect(Zs(x), Zs(ly), Zs(x + L.Segs[n].W), Zs(ly + L.H), BGRA((c shr 16) and $FF, (c shr 8) and $FF, c and $FF), dmSet);
      end;
      BmpFont(FBmp, L.Segs[n].Attrs, FZ);
      c := L.Segs[n].Attrs.Color;
      FMeasure.Metrics(L.Segs[n].Attrs, asc, dsc);
      DrawSegText(FBmp, L.Segs[n], SegX0(L, n, pl), Zs(ly + L.Asc - asc - L.Segs[n].Attrs.Rise), Zs(ly + L.Asc - L.Segs[n].Attrs.Rise), BGRA((c shr 16) and $FF, (c shr 8) and $FF, c and $FF));
    end;
    if FSpellOn and not L.Repeated then
    begin
      sr := SpellFor(L.Para);
      for n := 0 to High(sr) do
      begin
        lo := Max(L.StartOff, sr[n].First - 1);
        hi := Min(L.EndOff, sr[n].Last);
        if hi <= lo then Continue;
        { the word being typed is not marked until the caret leaves it }
        if (FCaret.Para = L.Para) and (FCaret.Offset >= sr[n].First - 1) and (FCaret.Offset <= sr[n].Last) and not HasSel then Continue;
        x1 := ZXOfPos(L, lo, pl);
        x2 := ZXOfPos(L, hi, pl);
        y := Zs(ly + L.Asc) + Zs(2);
        k := 0;
        while x1 < x2 do
        begin
          xs := x1;
          ys := y + (k and 1) * Max(2, Zs(2));
          x1 := Min(x2, x1 + Max(2, Zs(2)));
          Inc(k);
          FBmp.DrawLineAntialias(xs, ys, x1, y + (k and 1) * Max(2, Zs(2)), BGRA(214, 40, 40), 1);
        end;
      end;
    end;
  end;
  if (not FFlat) and PictureRect(tr) then
  begin
    { the selected picture: an outline and a handle on each corner to drag }
    tr := Rect(Zs(tr.Left), Zs(tr.Top), Zs(tr.Right), Zs(tr.Bottom));
    FBmp.Rectangle(tr.Left, tr.Top, tr.Right, tr.Bottom, Pix(Theme.Accent), dmSet);
    for k := 0 to 3 do
    begin
      if k in [0, 2] then x1 := tr.Left else x1 := tr.Right;
      if k in [0, 1] then y := tr.Top else y := tr.Bottom;
      FBmp.FillRect(x1 - S_(4), y - S_(4), x1 + S_(4), y + S_(4), BGRAWhite, dmSet);
      FBmp.Rectangle(x1 - S_(4), y - S_(4), x1 + S_(4), y + S_(4), Pix(Theme.Accent), dmSet);
    end;
  end;
  if ThumbRect(tr) then
    FBmp.FillRoundRectAntialias(tr.Left, tr.Top, tr.Right, tr.Bottom, S_(4), S_(4), PixA(Theme.Muted, 150));
  if ThumbRectH(tr) then
    FBmp.FillRoundRectAntialias(tr.Left, tr.Top, tr.Right, tr.Bottom, S_(4), S_(4), PixA(Theme.Muted, 150));
  FBmpValid := True;
end;

procedure TRichView.Paint;
var
  cl: TLine;
  cx, sy: Integer;
begin
  EnsureLayout;
  if (not FBmpValid) or (FBmp = nil) then RenderBitmap;
  FBmp.Draw(Canvas, 0, 0, True);
  if Focused and FCaretOn and (not HasSel) and (not FReadOnly) then
  begin
    cl := CaretLine;
    cx := ZXOfPos(cl, FCaret.Offset, PageLeft);          { measured as the text is drawn, which differs from the layout when zoomed }
    sy := Zs(LineTop(cl) - FScrollY);
    Canvas.Pen.Color := clBlack;
    Canvas.Pen.Width := 1;
    Canvas.Line(cx, sy, cx, sy + Zs(cl.H));
  end;
  if Assigned(FOnPainted) then FOnPainted(Self);
end;

{ ===================================================================== selection and caret }

function TRichView.HasSel: Boolean;
begin
  Result := FDoc.Compare(FAnchor, FCaret) <> 0;
end;

function TRichView.AllSelected: Boolean;
var
  a, b: TDocPos;
begin
  if not HasSel then Exit(False);
  SelBounds(a, b);
  Result := (FDoc.Compare(a, DocPos(0, 0)) = 0) and (FDoc.Compare(b, FDoc.DocEnd) = 0);
end;

procedure TRichView.SelBounds(out a, b: TDocPos);
begin
  if FDoc.Compare(FAnchor, FCaret) <= 0 then begin a := FAnchor; b := FCaret; end
  else begin a := FCaret; b := FAnchor; end;
end;

function TRichView.Caret: TDocPos;
begin
  Result := FCaret;
end;

function TRichView.SelectionText: UnicodeString;
var
  a, b: TDocPos;
begin
  SelBounds(a, b);
  Result := FDoc.GetText(a, b);
end;

procedure TRichView.StateChanged;
begin
  if Assigned(FOnState) then FOnState(Self);
end;

procedure TRichView.CaretMoved;
begin
  FCaretOn := True;
  FBlink.Enabled := False;
  FBlink.Enabled := True;
  ScrollToCaret;
  Redraw;
  StateChanged;
end;

procedure TRichView.SetCaret(p: TDocPos; Extend: Boolean; KeepGoal: Boolean);
begin
  FCaret := FDoc.Clamp(p);
  if not Extend then FAnchor := FCaret;
  if not KeepGoal then FGoalX := -1;
  FPendingValid := False;
  FTyping := False;
  CaretMoved;
end;

procedure TRichView.ScrollToCaret;
var
  L: TLine;
  ltop, bot, mx: Integer;
begin
  EnsureLayout;
  L := CaretLine;
  ltop := LineTop(L);
  bot := ltop + L.H;
  if ltop < FScrollY + 8 then FScrollY := Max(0, ltop - 8)
  else if bot > FScrollY + VH - 8 then FScrollY := bot - VH + 8;
  if ltop < FLayout.MarginT + PAGE_GAP + 8 then FScrollY := 0;      { the first line: show the top of the page }
  mx := Max(0, TotalH - VH);
  if FScrollY > mx then FScrollY := mx;
  if FScrollY < 0 then FScrollY := 0;
  { sideways, when the page is wider than the window: keep the caret in view }
  if (not FFlat) and (VW < FLayout.PageW + 2 * PAGE_GAP) then
  begin
    mx := PAGE_GAP + L.X0 + XOfPos(L, FCaret.Offset);          { the caret from the left edge of the scrolled area }
    if mx < FScrollX + 16 then FScrollX := Max(0, mx - 16)
    else if mx > FScrollX + VW - 16 then FScrollX := mx - VW + 16;
  end;
  UpdateBar;
  Redraw;
end;

procedure TRichView.BlinkTick(Sender: TObject);
begin
  FCaretOn := not FCaretOn;
  if Focused then Invalidate;       { only the caret: the rendered bitmap stays }
end;

procedure TRichView.DoEnter;
begin
  inherited DoEnter;
  FCaretOn := True;
  Redraw;
end;

procedure TRichView.DoExit;
begin
  inherited DoExit;
  Redraw;
end;

function TRichView.StepLeft(p: TDocPos): TDocPos;
begin
  Result := p;
  if p.Offset > 0 then
  begin
    Dec(Result.Offset);
    if (Result.Offset > 0) and (Ord(FDoc.ParaText(p.Para)[Result.Offset + 1]) >= $DC00) and (Ord(FDoc.ParaText(p.Para)[Result.Offset + 1]) <= $DFFF) then Dec(Result.Offset);
  end
  else if p.Para > 0 then Result := DocPos(p.Para - 1, FDoc.ParaLength(p.Para - 1));
end;

function TRichView.StepRight(p: TDocPos): TDocPos;
begin
  Result := p;
  if p.Offset < FDoc.ParaLength(p.Para) then
  begin
    Inc(Result.Offset);
    if (Ord(FDoc.ParaText(p.Para)[p.Offset + 1]) >= $D800) and (Ord(FDoc.ParaText(p.Para)[p.Offset + 1]) <= $DBFF) and (Result.Offset < FDoc.ParaLength(p.Para)) then
      Inc(Result.Offset);
  end
  else if p.Para < FDoc.ParaCount - 1 then Result := DocPos(p.Para + 1, 0);
end;

function TRichView.WordLeft(p: TDocPos): TDocPos;
var
  t: UnicodeString;
begin
  Result := p;
  if p.Offset = 0 then Exit(StepLeft(p));
  t := FDoc.ParaText(p.Para);
  while (Result.Offset > 0) and not IsWordCh(t[Result.Offset]) do Dec(Result.Offset);
  while (Result.Offset > 0) and IsWordCh(t[Result.Offset]) do Dec(Result.Offset);
end;

function TRichView.WordRight(p: TDocPos): TDocPos;
var
  t: UnicodeString;
begin
  Result := p;
  t := FDoc.ParaText(p.Para);
  if p.Offset >= Length(t) then Exit(StepRight(p));
  while (Result.Offset < Length(t)) and IsWordCh(t[Result.Offset + 1]) do Inc(Result.Offset);
  while (Result.Offset < Length(t)) and not IsWordCh(t[Result.Offset + 1]) do Inc(Result.Offset);
end;

{ the line above (Dir < 0) or below (Dir > 0) line li, or -1. In ordinary text it is the next line in the array; with table
  cells, which are side by side, it is the nearest line that is in the column the caret is aiming at. }
function TRichView.StepLine(li, Dir: Integer): Integer;
var
  j, k, bestPage, bestY: Integer;
  cur: TLine;
  ok: Boolean;
begin
  Result := li + Dir;
  if (Result < 0) or (Result > High(FLayout.Lines)) then Exit(-1);
  cur := FLayout.Lines[li];
  if not (cur.InCell or FLayout.Lines[Result].InCell) then Exit;
  Result := -1;
  bestPage := -1;
  bestY := 0;
  for j := 0 to High(FLayout.Lines) do
    with FLayout.Lines[j] do
    begin
      if Repeated or (j = li) then Continue;
      if Dir > 0 then ok := (Page > cur.Page) or ((Page = cur.Page) and (Y >= cur.Y + cur.H))
      else ok := (Page < cur.Page) or ((Page = cur.Page) and (Y + H <= cur.Y));
      if not ok then Continue;
      if not ((FGoalX >= BoxL) and (FGoalX < BoxR)) then Continue;
      if Result < 0 then k := 1
      else if Dir > 0 then
      begin
        if (Page < bestPage) or ((Page = bestPage) and (Y < bestY)) then k := 1 else k := 0;
      end
      else if (Page > bestPage) or ((Page = bestPage) and (Y > bestY)) then k := 1 else k := 0;
      if k = 1 then begin Result := j; bestPage := Page; bestY := Y; end;
    end;
end;

procedure TRichView.MoveVertical(Lines: Integer; Extend: Boolean);
var
  li, ni, t, nx: Integer;
  L: TLine;
begin
  EnsureLayout;
  li := LineIndexOf(FCaret);
  if FGoalX < 0 then FGoalX := FLayout.Lines[li].X0 + XOfPos(FLayout.Lines[li], FCaret.Offset);
  ni := li;
  for t := 1 to Abs(Lines) do
  begin
    nx := StepLine(ni, Sign(Lines));
    if nx < 0 then
    begin
      if Lines < 0 then ni := -1 else ni := High(FLayout.Lines) + 1;
      Break;
    end;
    ni := nx;
  end;
  if ni < 0 then begin SetCaret(DocPos(0, 0), Extend, True); Exit; end;
  if ni > High(FLayout.Lines) then begin SetCaret(FDoc.DocEnd, Extend, True); Exit; end;
  L := FLayout.Lines[ni];
  { aim at the middle of that line, wherever it is on the page }
  SetCaret(DocPos(L.Para, OffsetAtZoomed(L, FGoalX - L.X0)), Extend, True);
end;

{ ===================================================================== editing }

function TRichView.CurrentAttrs: TCharAttrs;
var
  a, b: TDocPos;
begin
  if HasSel then
  begin
    SelBounds(a, b);
    if a.Offset < FDoc.ParaLength(a.Para) then Result := FDoc.EffectiveAt(DocPos(a.Para, a.Offset + 1))
    else Result := FDoc.EffectiveAt(a);
  end
  else Result := FDoc.ResolveFormat(FCaret.Para, InsertFormat);
end;

function TRichView.CurrentStyle: TParaStyle;
begin
  Result := FDoc.ParaStyle(FCaret.Para);
end;

function TRichView.InsertFormat: TRunFormat;
var
  a, b: TDocPos;
begin
  if HasSel then
  begin
    SelBounds(a, b);
    if a.Offset < FDoc.ParaLength(a.Para) then Result := FDoc.FormatAt(DocPos(a.Para, a.Offset + 1))
    else Result := FDoc.FormatAt(a);
  end
  else if FPendingValid then Result := FPending
  else
  begin
    Result := FDoc.FormatAt(FCaret);
    { text typed at the edge of a link is not part of the link }
    if (Result.Link <> '') and not FDoc.LinkInside(FCaret) then
    begin
      Result.Link := '';
      if Result.Style = 'Hyperlink' then Result.Style := '';
    end;
  end;
end;

function TRichView.CurrentStyleName: string;
begin
  Result := FDoc.ParaStyleName(FCaret.Para);
end;

function TRichView.CurrentCharStyleName: string;
begin
  Result := InsertFormat.Style;
end;

procedure TRichView.DeleteSel;
var
  a, b: TDocPos;
begin
  if not HasSel then Exit;
  SelBounds(a, b);
  FDoc.DeleteRange(a, b);
  FCaret := a;
  FAnchor := a;
end;

procedure TRichView.InsertString(const s: UnicodeString; Typing: Boolean);
var
  at: TRunFormat;
  txt, ins: UnicodeString;
  del: Integer;
  at0: TDocPos;
begin
  at := InsertFormat;
  if HasSel then begin FDoc.Coalesce := False; DeleteSel; end;
  txt := s;
  { smart quotes and dashes: what is typed may be replaced by a nicer character }
  if FSmart and Typing and (Length(s) = 1) then
    if SmartReplace(Copy(FDoc.ParaText(FCaret.Para), 1, FCaret.Offset), s[1], del, ins) then
    begin
      txt := ins;
      if del > 0 then
      begin
        at0 := DocPos(FCaret.Para, FCaret.Offset - del);
        FDoc.Coalesce := False;
        FDoc.DeleteRange(at0, FCaret);
        FCaret := at0;      { the change moved the caret already: this is the place to type at }
      end;
    end;
  FDoc.Coalesce := Typing and FTyping;
  FCaret := FDoc.InsertText(FCaret, txt, at);
  FDoc.Coalesce := False;
  FAnchor := FCaret;
  FGoalX := -1;
  FTyping := Typing;
  FPending := at;
  FPendingValid := False;
  CaretMoved;
end;

procedure TRichView.DocChanged(Sender: TObject);
begin
  FDirty := True;
  FHaveB := False;       { an edit moves the text the marks were in }
  FHaveK := False;
  FCaret := FDoc.Clamp(FCaret);
  FAnchor := FDoc.Clamp(FAnchor);
  Redraw;
  if Assigned(FOnModified) then FOnModified(Self);
end;

const
  {$IFDEF WINDOWS}
  HtmlFormatName = 'HTML Format';
  RtfFormatName = 'Rich Text Format';
  {$ELSE}
  HtmlFormatName = 'text/html';
  RtfFormatName = 'text/rtf';
  {$ENDIF}

function HtmlFormat: TClipboardFormat;
begin
  Result := Clipboard.FindFormatID(HtmlFormatName);
  if Result = 0 then Result := RegisterClipboardFormat(HtmlFormatName);
end;

function RtfFormat: TClipboardFormat;
begin
  Result := Clipboard.FindFormatID(RtfFormatName);
  if Result = 0 then Result := RegisterClipboardFormat(RtfFormatName);
end;

procedure PutFormat(Fmt: TClipboardFormat; const Data: string);
var
  m: TMemoryStream;
begin
  if (Fmt = 0) or (Data = '') then Exit;
  m := TMemoryStream.Create;
  try
    m.WriteBuffer(Data[1], Length(Data));
    Clipboard.AddFormat(Fmt, m);
  finally
    m.Free;
  end;
end;

function GetFormat(Fmt: TClipboardFormat): string;
var
  m: TMemoryStream;
begin
  Result := '';
  if (Fmt = 0) or not Clipboard.HasFormat(Fmt) then Exit;
  m := TMemoryStream.Create;
  try
    if Clipboard.GetFormat(Fmt, m) and (m.Size > 0) then
    begin
      SetLength(Result, m.Size);
      m.Position := 0;
      m.ReadBuffer(Result[1], m.Size);
    end;
  finally
    m.Free;
  end;
end;

procedure TRichView.CopyToClipboard;
var
  a, b: TDocPos;
  plain: string;
begin
  if not HasSel then Exit;
  SelBounds(a, b);
  plain := UTF8Encode(SelectionText);
  ClipCapture(FDoc, a, b, plain, GClip);
  Clipboard.Open;
  try
    Clipboard.AsText := plain;
    { other programs take the formatting as HTML and RTF }
    PutFormat(HtmlFormat, {$IFDEF WINDOWS}WindowsHtml(ClipHtml(GClip)){$ELSE}ClipHtml(GClip){$ENDIF});
    PutFormat(RtfFormat, ClipRtf(GClip));
  finally
    Clipboard.Close;
  end;
end;

procedure TRichView.CutToClipboard;
begin
  if not HasSel then Exit;
  CopyToClipboard;
  FDoc.Coalesce := False;
  DeleteSel;
  FTyping := False;
  CaretMoved;
end;

procedure TRichView.PasteFromClipboard;
var
  s: UnicodeString;
  txt: string;
  paras: TParaArray;
  a, b: TDocPos;
  rich: Boolean;
  hd: string;
  other: TRichClip;
begin
  txt := Clipboard.AsText;
  { what we copied ourselves comes back with its formatting; from other programs, HTML or RTF if they gave it }
  rich := ClipMatches(GClip, txt);
  if not rich then
  begin
    hd := GetFormat(HtmlFormat);
    if (hd <> '') and ClipFromHtml(hd, other) then rich := True
    else
    begin
      hd := GetFormat(RtfFormat);
      if (hd <> '') and ClipFromRtf(hd, other) then rich := True;
    end;
    if rich then GClip := other;
  end;
  if rich and (Length(GClip.Paras) > 1) then
  begin
    SelBounds(a, b);
    if FDoc.InTable(a.Para) or FDoc.InTable(b.Para) then rich := False;      { several paragraphs do not go into a table cell }
  end;
  if rich then
  begin
    FTyping := False;
    FDoc.BeginGroup;
    try
      if HasSel then begin FDoc.Coalesce := False; DeleteSel; end;
      paras := ClipPrepare(FDoc, GClip);
      { into an empty paragraph, the first pasted paragraph brings its style }
      if (Length(paras) > 1) and (FDoc.ParaLength(FCaret.Para) = 0) then
      begin
        FDoc.SetParaStyle(FCaret.Para, FCaret.Para, paras[0].StyleName);
        if paras[0].Direct.Has <> [] then FDoc.ApplyPara(FCaret.Para, FCaret.Para, paras[0].Direct);
      end;
      FCaret := FDoc.InsertParas(FCaret, paras);
    finally
      FDoc.EndGroup;
    end;
    FAnchor := FCaret;
    FGoalX := -1;
    FPendingValid := False;
    CaretMoved;
    Exit;
  end;
  s := UTF8Decode(txt);
  if s <> '' then InsertString(s, False);
end;

procedure TRichView.PasteAsPlainText;
var
  s: UnicodeString;
begin
  s := UTF8Decode(Clipboard.AsText);
  if s <> '' then InsertString(s, False);
end;

procedure TRichView.SelectAll;
begin
  FAnchor := DocPos(0, 0);
  SetCaret(FDoc.DocEnd, True);
end;

procedure TRichView.Undo;
begin
  FTyping := False;
  FDoc.Undo;
  FAnchor := FCaret;
  CaretMoved;
end;

procedure TRichView.Redo;
begin
  FTyping := False;
  FDoc.Redo;
  FAnchor := FCaret;
  CaretMoved;
end;

procedure TRichView.ApplyMod(const m: TCharProps; Drop: TCharFields);
var
  a, b: TDocPos;
begin
  FTyping := False;
  if HasSel then
  begin
    SelBounds(a, b);
    FDoc.ApplyChar(a, b, m, Drop);
  end
  else
  begin
    FPending := InsertFormat;
    FPending.Props := OverlayChar(FPending.Props, m, Drop);
    FPendingValid := True;
    { an empty paragraph shows the format at once }
    if FDoc.ParaLength(FCaret.Para) = 0 then FDoc.ApplyChar(FCaret, FCaret, m, Drop);
  end;
  Redraw;
  StateChanged;
end;

procedure TRichView.SetTextColor(AColor: Integer);
begin
  if AColor < 0 then ApplyMod(Default(TCharProps), [cfColor]) else ApplyMod(PropsColor(AColor));
end;

procedure TRichView.SetHighlight(AColor: Integer);
begin
  if AColor < 0 then ApplyMod(Default(TCharProps), [cfHighlight]) else ApplyMod(PropsHighlight(AColor));
end;

procedure TRichView.ToggleScript(f: TFontFlag);
var
  other: TFontFlag;
begin
  if f = ffSuper then other := ffSub else other := ffSuper;
  if f in CurrentAttrs.Flags then ApplyMod(PropsFlag(f, False))
  else ApplyMod(OverlayChar(PropsFlag(f, True), PropsFlag(other, False), []));
end;

procedure TRichView.ToggleFlag(f: TFontFlag);
begin
  ApplyMod(PropsFlag(f, not (f in CurrentAttrs.Flags)));
end;

procedure TRichView.SetAlign(a: TParaAlign);
begin
  FTyping := False;
  FDoc.ApplyPara(Min(FAnchor.Para, FCaret.Para), Max(FAnchor.Para, FCaret.Para), ParaAlign(a));
  StateChanged;
end;

procedure TRichView.RulerInfo(out Origin: Integer; out PxPerTwip: Double; out PageL, PageR, TextTw: Integer);
var
  ps: TPageSetup;
begin
  EnsureLayout;
  ps := FDoc.PageSetup;
  Origin := Zs(PageLeft + FLayout.MarginL);
  PxPerTwip := FZ / 15;
  PageL := Zs(PageLeft);
  PageR := Zs(PageLeft + FLayout.PageW);
  TextTw := Max(100, ps.Width - ps.MarginLeft - ps.MarginRight);
end;

function TRichView.RulerPara(out ALeft, AFirst, ARight: Integer; out Tabs: TTabArray; out ShowIndents: Boolean): Boolean;
var
  st: TParaStyle;
begin
  st := FDoc.ParaStyle(FCaret.Para);
  ALeft := st.LeftIndent;
  AFirst := st.FirstIndent;
  ARight := st.RightIndent;
  Tabs := st.Tabs;
  ShowIndents := st.ListKind = lkNone;
  Result := not FFlat and not FDoc.InTable(FCaret.Para);
end;

procedure TRichView.SetIndents(ALeft, AFirst, ARight: Integer);
var
  pr: TParaProps;
begin
  FTyping := False;
  pr := Default(TParaProps);
  pr.Has := [pfLeft, pfFirst, pfRight];
  pr.V.LeftIndent := ALeft;
  pr.V.FirstIndent := AFirst;
  pr.V.RightIndent := ARight;
  FDoc.ApplyPara(Min(FAnchor.Para, FCaret.Para), Max(FAnchor.Para, FCaret.Para), pr);
  StateChanged;
end;

procedure TRichView.SetTabs(const Tabs: TTabArray);
var
  pr: TParaProps;
begin
  FTyping := False;
  pr := Default(TParaProps);
  pr.Has := [pfTabs];
  pr.V.Tabs := Copy(Tabs);
  FDoc.ApplyPara(Min(FAnchor.Para, FCaret.Para), Max(FAnchor.Para, FCaret.Para), pr);
  StateChanged;
end;

procedure TRichView.SetParaStyleName(const StyleName: string);
begin
  FTyping := False;
  FDoc.SetParaStyle(Min(FAnchor.Para, FCaret.Para), Max(FAnchor.Para, FCaret.Para), StyleName);
  FPendingValid := False;
  StateChanged;
end;

procedure TRichView.SetCharStyleName(const StyleName: string);
var
  a, b: TDocPos;
begin
  FTyping := False;
  if HasSel then
  begin
    SelBounds(a, b);
    FDoc.SetCharStyle(a, b, StyleName);
  end
  else
  begin
    FPending := InsertFormat;
    FPending.Style := StyleName;
    FPendingValid := True;
  end;
  Redraw;
  StateChanged;
end;

function TRichView.UpdateStyleFromSelection: string;
var
  a, b: TDocPos;
begin
  FTyping := False;
  SelBounds(a, b);
  FDoc.UpdateStyleFromSelection(a, b, Result);
  FPendingValid := False;
  StateChanged;
end;

function TRichView.SelectionDoc: TRichDoc;
var
  a, b: TDocPos;
  clip: TRichClip;
  sheet: TStyleDefArray;
  paras: TParaArray;
  i: Integer;
begin
  Result := nil;
  if not HasSel then Exit;
  SelBounds(a, b);
  ClipCapture(FDoc, a, b, '', clip);
  Result := TRichDoc.Create;
  Result.DefaultAttrs := FDoc.DefaultAttrs;
  Result.DefaultStyle := FDoc.DefaultStyle;
  Result.PageSetup := FDoc.PageSetup;
  sheet := FDoc.StyleSheet;
  for i := 0 to High(sheet) do Result.DefineStyle(sheet[i]);
  paras := ClipPrepare(Result, clip);
  Result.InsertParas(DocPos(0, 0), paras);
  { the first paragraph went into the empty one there: it brings its style and its own settings }
  if Length(paras) > 0 then
  begin
    Result.SetParaStyle(0, 0, paras[0].StyleName);
    if paras[0].Direct.Has <> [] then Result.ApplyPara(0, 0, paras[0].Direct);
  end;
  Result.ClearUndo;
end;

procedure TRichView.TogglePageBreakBefore;
var
  m: TParaProps;
  on: Boolean;
begin
  FTyping := False;
  on := not FDoc.ParaStyle(Min(FAnchor.Para, FCaret.Para)).BreakBefore;
  m := Default(TParaProps);
  m.Has := [pfBreak];
  m.V.BreakBefore := on;
  FDoc.ApplyPara(Min(FAnchor.Para, FCaret.Para), Max(FAnchor.Para, FCaret.Para), m);
  StateChanged;
end;

procedure TRichView.SetParaBox(Sides: TBorderSides; LineColor, Shade: Cardinal);
var
  m: TParaProps;
begin
  FTyping := False;
  m := Default(TParaProps);
  m.Has := [];
  if Sides <> [] then begin Include(m.Has, pfBorder); m.V.Borders := Sides; m.V.BorderColor := LineColor; end;
  if Shade <> 0 then begin Include(m.Has, pfShade); m.V.Shade := Shade; end;
  FDoc.ApplyPara(Min(FAnchor.Para, FCaret.Para), Max(FAnchor.Para, FCaret.Para), m, [pfBorder, pfShade] - m.Has);
  StateChanged;
end;

procedure TRichView.ParaBox(out Sides: TBorderSides; out LineColor, Shade: Cardinal);
var
  st: TParaStyle;
begin
  st := FDoc.ParaStyle(Min(FAnchor.Para, FCaret.Para));
  Sides := st.Borders;
  LineColor := st.BorderColor;
  Shade := st.Shade;
end;

{ a line across the page: an empty paragraph with a line under it; the caret goes on to a plain paragraph after it }
function TRichView.NoteAtCaret(out Note: string): Boolean;
var
  st: TDocPos;
begin
  Result := FDoc.NoteAt(FCaret, st, Note);
end;

procedure TRichView.SetNoteAtCaret(const Note: string);
var
  st: TDocPos;
  t: string;
begin
  if FDoc.NoteAt(FCaret, st, t) then FDoc.SetNoteText(st, Note);
  StateChanged;
end;

procedure TRichView.InsertFootnote(const Note: string);
begin
  if HasSel then begin FDoc.Coalesce := False; DeleteSel; end;
  FCaret := FDoc.InsertNote(FCaret, Note);
  FAnchor := FCaret;
  FGoalX := -1;
  FTyping := False;
  FPendingValid := False;
  CaretMoved;
end;

function TRichView.SectionHere: Integer;
begin
  Result := FDoc.ParaStyle(Min(FAnchor.Para, FCaret.Para)).SectCols;
end;

procedure TRichView.SetSection(Cols: Integer);
var
  m: TParaProps;
  a: Integer;
begin
  FTyping := False;
  a := Min(FAnchor.Para, FCaret.Para);
  if FDoc.InTable(a) then a := FDoc.CellStart(a);
  m := Default(TParaProps);
  if Cols > 0 then begin m.Has := [pfSection]; m.V.SectCols := Cols; end;
  FDoc.ApplyPara(a, a, m, [pfSection] - m.Has);
  StateChanged;
end;

procedure TRichView.InsertHorizontalLine;
var
  p: Integer;
  m: TParaProps;
begin
  FTyping := False;
  FDoc.BeginGroup;
  try
    if HasSel then DeleteSel;
    p := FCaret.Para;
    if FDoc.ParaLength(p) > 0 then
    begin
      FCaret := FDoc.InsertText(DocPos(p, FDoc.ParaLength(p)), #10, EmptyFormat);
      Inc(p);
    end;
    FCaret := FDoc.InsertText(DocPos(p, 0), #10, EmptyFormat);
    m := Default(TParaProps);
    m.Has := [pfBorder];
    m.V.Borders := [bsBottom];
    m.V.BorderColor := $808080;
    FDoc.ApplyPara(p, p, m, [pfShade]);
    FDoc.ApplyPara(p + 1, p + 1, Default(TParaProps), [pfBorder, pfShade]);
    FCaret := DocPos(p + 1, 0);
    FAnchor := FCaret;
  finally
    FDoc.EndGroup;
  end;
  CaretMoved;
  StateChanged;
end;

procedure TRichView.ToggleColumnBreakBefore;
var
  m: TParaProps;
  on: Boolean;
begin
  FTyping := False;
  on := not FDoc.ParaStyle(Min(FAnchor.Para, FCaret.Para)).ColBreak;
  m := Default(TParaProps);
  m.Has := [pfColBreak];
  m.V.ColBreak := on;
  FDoc.ApplyPara(Min(FAnchor.Para, FCaret.Para), Max(FAnchor.Para, FCaret.Para), m);
  StateChanged;
end;

procedure TRichView.ToggleKeepWithNext;
var
  m: TParaProps;
  on: Boolean;
begin
  FTyping := False;
  on := not FDoc.ParaStyle(Min(FAnchor.Para, FCaret.Para)).KeepNext;
  m := Default(TParaProps);
  m.Has := [pfKeep];
  m.V.KeepNext := on;
  FDoc.ApplyPara(Min(FAnchor.Para, FCaret.Para), Max(FAnchor.Para, FCaret.Para), m);
  StateChanged;
end;

procedure TRichView.ParaSpacing(out Percent, BeforeTw, AfterTw: Integer);
var
  st: TParaStyle;
begin
  st := FDoc.ParaStyle(Min(FAnchor.Para, FCaret.Para));
  Percent := st.LinePercent;
  if Percent <= 0 then Percent := 100;
  BeforeTw := st.SpaceBefore;
  AfterTw := st.SpaceAfter;
end;

procedure TRichView.SetParaSpacing(Percent, BeforeTw, AfterTw: Integer);
var
  m: TParaProps;
begin
  FTyping := False;
  m := Default(TParaProps);
  m.Has := [pfLine, pfBefore, pfAfter];
  m.V.LinePercent := Percent;
  m.V.SpaceBefore := BeforeTw;
  m.V.SpaceAfter := AfterTw;
  FDoc.ApplyPara(Min(FAnchor.Para, FCaret.Para), Max(FAnchor.Para, FCaret.Para), m);
  StateChanged;
end;

function TRichView.NextMisspelling(Forward: Boolean): Integer;
var
  a, b: TDocPos;
  n, k, p, i, fa, fb: Integer;
  r: TViewSpellRanges;
  found, ok: Boolean;
begin
  Result := 2;
  if (not FSpellOn) or (not ViewSpellActive) then Exit;
  Result := 1;
  SelBounds(a, b);
  n := FDoc.ParaCount;
  found := False;
  fa := 0;
  fb := 0;
  p := 0;
  { n + 1 paragraphs from the caret's: the last is the first again, for the words on the other side of the caret }
  for k := 0 to n do
  begin
    if Forward then p := (b.Para + k) mod n else p := ((a.Para - k) mod n + n) mod n;
    r := SpellFor(p);
    for i := 0 to High(r) do
    begin
      if Forward then
      begin
        if k = 0 then ok := r[i].First - 1 >= b.Offset
        else if k = n then ok := r[i].First - 1 < b.Offset
        else ok := True;
      end
      else
      begin
        if k = 0 then ok := r[i].First - 1 < a.Offset
        else if k = n then ok := r[i].First - 1 >= a.Offset
        else ok := True;
      end;
      if not ok then Continue;
      fa := r[i].First - 1;
      fb := r[i].Last;
      found := True;
      if Forward then Break;
    end;
    if found then Break;
  end;
  if not found then Exit;
  FAnchor := DocPos(p, fa);
  FCaret := DocPos(p, fb);
  FPendingValid := False;
  FGoalX := -1;
  FTyping := False;
  CaretMoved;
  Result := 0;
end;

procedure TRichView.SetLineSpacing(Percent: Integer);
var
  m: TParaProps;
begin
  FTyping := False;
  m := Default(TParaProps);
  m.Has := [pfLine];
  m.V.LinePercent := Percent;
  FDoc.ApplyPara(Min(FAnchor.Para, FCaret.Para), Max(FAnchor.Para, FCaret.Para), m);
  StateChanged;
end;

function TRichView.CurrentListOptions(out Kind: TListKind; out Fmt: TListFormat; out Bullet: WideChar; out Start: Integer): Boolean;
var
  st: TParaStyle;
begin
  st := FDoc.ParaStyle(Min(FAnchor.Para, FCaret.Para));
  Kind := st.ListKind;
  Fmt := st.ListFormat;
  Bullet := st.ListBullet;
  Start := st.ListStart;
  Result := Kind <> lkNone;
  if not Result then Kind := lkBullet;
end;

procedure TRichView.SetListOptions(Kind: TListKind; Fmt: TListFormat; Bullet: WideChar; Start: Integer);
var
  m: TParaProps;
  i, a, b: Integer;
  st: TParaStyle;
begin
  FTyping := False;
  a := Min(FAnchor.Para, FCaret.Para);
  b := Max(FAnchor.Para, FCaret.Para);
  FDoc.BeginGroup;
  try
    for i := a to b do
    begin
      st := FDoc.ParaStyle(i);
      m := Default(TParaProps);
      m.Has := [pfList, pfListFmt];
      m.V.ListKind := Kind;
      if st.ListKind <> lkNone then m.V.ListLevel := st.ListLevel;
      m.V.ListFormat := Fmt;
      m.V.ListBullet := Bullet;
      if i = a then
      begin
        m.Has := m.Has + [pfListStart];
        m.V.ListStart := Start;
        FDoc.ApplyPara(i, i, m);
      end
      else FDoc.ApplyPara(i, i, m, [pfListStart]);
    end;
  finally
    FDoc.EndGroup;
  end;
  StateChanged;
end;

procedure TRichView.RestartNumbering;
var
  m: TParaProps;
begin
  if FDoc.ParaStyle(FCaret.Para).ListKind <> lkNumber then Exit;
  FTyping := False;
  m := Default(TParaProps);
  m.Has := [pfListStart];
  m.V.ListStart := 1;
  FDoc.ApplyPara(FCaret.Para, FCaret.Para, m);
  StateChanged;
end;

procedure TRichView.ToggleList(Kind: TListKind);
var
  m: TParaProps;
  i, a, b: Integer;
  all: Boolean;
  st: TParaStyle;
begin
  FTyping := False;
  a := Min(FAnchor.Para, FCaret.Para);
  b := Max(FAnchor.Para, FCaret.Para);
  all := True;
  for i := a to b do
    if FDoc.ParaStyle(i).ListKind <> Kind then all := False;
  for i := a to b do
  begin
    st := FDoc.ParaStyle(i);
    m := Default(TParaProps);
    m.Has := [pfList];
    if all then m.V.ListKind := lkNone
    else
    begin
      m.V.ListKind := Kind;
      if st.ListKind <> lkNone then m.V.ListLevel := st.ListLevel;
    end;
    FDoc.ApplyPara(i, i, m);
  end;
  StateChanged;
end;

const
  HandleSize = 8;

function TRichView.BlockMark(AtBegin: Boolean): string;
begin
  Result := '';
  if AtBegin then begin FMarkB := FCaret; FHaveB := True; end
  else begin FMarkK := FCaret; FHaveK := True; end;
  if FHaveB and FHaveK then
  begin
    if FDoc.Compare(FMarkB, FMarkK) >= 0 then Exit('The block end is before its beginning');
    FAnchor := FMarkB;
    FCaret := FMarkK;
    FTyping := False;
    CaretMoved;
  end
  else if AtBegin then Result := 'Block begin marked: go to its end and press ^KK'
  else Result := 'Block end marked: go to its beginning and press ^KB';
end;

procedure TRichView.BlockUnmark;
begin
  FHaveB := False;
  FHaveK := False;
  FAnchor := FCaret;
  CaretMoved;
end;

function TRichView.BlockCopyMove(Move: Boolean): string;
var
  a, b, dest, e: TDocPos;
  paras: TParaArray;
  k, p1: Integer;
  bad: Boolean;
begin
  Result := '';
  if FHaveB and FHaveK then
  begin
    a := FMarkB;
    b := FMarkK;
    dest := FCaret;
  end
  else if HasSel and not Move then
  begin
    { a selected piece of text is copied to just after itself }
    SelBounds(a, b);
    dest := b;
  end
  else if Move then Exit('Mark a block with ^KB and ^KK, move the caret to where it goes, then press ^KV')
  else Exit('There is no block: mark one with ^KB and ^KK, or select text');
  if (FDoc.Compare(dest, a) > 0) and (FDoc.Compare(dest, b) < 0) then Exit('The caret is inside the block');
  { tables: a block of one paragraph can go anywhere; a longer one only between ordinary paragraphs }
  bad := False;
  if a.Para <> b.Para then
  begin
    for k := a.Para to b.Para do if FDoc.InTable(k) then bad := True;
    if FDoc.InTable(dest.Para) then bad := True;
  end;
  if bad then Exit('A block of several paragraphs cannot be copied or moved into or out of a table');
  paras := FDoc.Slice(a, b);
  FTyping := False;
  FDoc.BeginGroup;
  try
    if Move then
    begin
      if FDoc.Compare(dest, b) >= 0 then
      begin
        p1 := b.Para - a.Para;
        if dest.Para = b.Para then dest := DocPos(a.Para, a.Offset + (dest.Offset - b.Offset))
        else dest := DocPos(dest.Para - p1, dest.Offset);
      end;
      FDoc.DeleteRange(a, b);
    end;
    e := FDoc.InsertParas(dest, paras);
  finally
    FDoc.EndGroup;
  end;
  FAnchor := FDoc.Clamp(dest);
  FCaret := FDoc.Clamp(e);
  FHaveB := False;
  FHaveK := False;
  FPendingValid := False;
  FGoalX := -1;
  CaretMoved;
end;

procedure TRichView.BlockDelete;
begin
  if not HasSel then Exit;
  FTyping := False;
  FDoc.Coalesce := False;
  DeleteSel;
  CaretMoved;
end;

procedure TRichView.DeleteLine;
var
  p: Integer;
begin
  p := FCaret.Para;
  FTyping := False;
  FDoc.Coalesce := False;
  if not FDoc.DeleteParas(p, 1) then
    FDoc.DeleteRange(DocPos(p, 0), DocPos(p, FDoc.ParaLength(p)));
  FCaret := FDoc.Clamp(DocPos(Min(p, FDoc.ParaCount - 1), 0));
  FAnchor := FCaret;
  FPendingValid := False;
  FGoalX := -1;
  CaretMoved;
end;

procedure TRichView.DeleteWord;
var
  e: TDocPos;
begin
  if HasSel then begin BlockDelete; Exit; end;
  e := WordRight(FCaret);
  if FDoc.Compare(e, FCaret) = 0 then Exit;
  FTyping := False;
  FDoc.Coalesce := False;
  FDoc.DeleteRange(FCaret, e);
  FAnchor := FCaret;
  FPendingValid := False;
  FGoalX := -1;
  CaretMoved;
end;

procedure TRichView.DeleteToLineEnd;
var
  L: TLine;
  e: TDocPos;
begin
  EnsureLayout;
  L := CaretLine;
  e := DocPos(L.Para, LineEndCaret(L));
  if FDoc.Compare(e, FCaret) <= 0 then Exit;
  FTyping := False;
  FDoc.Coalesce := False;
  FDoc.DeleteRange(FCaret, e);
  FAnchor := FCaret;
  FPendingValid := False;
  FGoalX := -1;
  CaretMoved;
end;

procedure TRichView.JumpTo(Where: Char);
var
  L: TLine;
  p: TDocPos;
  here: TDocPos;
begin
  EnsureLayout;
  here := FCaret;
  case Where of
    'R': p := DocPos(0, 0);
    'C': p := FDoc.DocEnd;
    'S': begin L := CaretLine; p := DocPos(L.Para, L.StartOff); end;
    'D': begin L := CaretLine; p := DocPos(L.Para, LineEndCaret(L)); end;
    'B': if FHaveB then p := FMarkB else Exit;
    'K': if FHaveK then p := FMarkK else Exit;
    'P': p := FPrevPos;
  else
    Exit;
  end;
  p := FDoc.Clamp(p);
  if Where in ['R', 'C', 'B', 'K', 'P'] then FPrevPos := here;
  SetCaret(p, False);
end;

function TRichView.FindNext(const Needle: string; Backward, MatchCase, Whole: Boolean): string;
var
  a, b, from: TDocPos;
  wr: Boolean;
begin
  Result := '';
  if Needle = '' then Exit;
  if HasSel then
  begin
    SelBounds(a, b);
    if Backward then from := a else from := b;
  end
  else from := FCaret;
  if not FDoc.FindText(UTF8Decode(Needle), from, Backward, MatchCase, Whole, a, b, wr) then
    Exit('Not found');
  FPrevPos := FCaret;
  SetCaret(a, False);
  SetCaret(b, True);
  if wr then
    if Backward then Result := 'Went round to the end of the document'
    else Result := 'Went round to the start of the document';
end;

function TRichView.ReplaceCurrent(const Needle, Repl: string; MatchCase, Whole: Boolean): string;
var
  a, b, a2, b2, e: TDocPos;
  wr: Boolean;
begin
  Result := '';
  if Needle = '' then Exit;
  if HasSel then
  begin
    SelBounds(a, b);
    if FDoc.FindText(UTF8Decode(Needle), a, False, MatchCase, Whole, a2, b2, wr) and not wr
      and (FDoc.Compare(a, a2) = 0) and (FDoc.Compare(b, b2) = 0) then
    begin
      FTyping := False;
      FDoc.Coalesce := False;
      e := FDoc.ReplaceMatch(a, b, UTF8Decode(Repl));
      SetCaret(e, False);
    end;
  end;
  Result := FindNext(Needle, False, MatchCase, Whole);
end;

function TRichView.ReplaceEverywhere(const Needle, Repl: string; MatchCase, Whole: Boolean): string;
var
  n: Integer;
begin
  if Needle = '' then Exit('');
  FTyping := False;
  FDoc.Coalesce := False;
  n := FDoc.ReplaceAll(UTF8Decode(Needle), UTF8Decode(Repl), MatchCase, Whole);
  SetCaret(FDoc.Clamp(FCaret), False);
  if n = 0 then Result := 'Not found'
  else if n = 1 then Result := '1 replacement'
  else Result := IntToStr(n) + ' replacements';
end;

function TRichView.SelectedLine: string;
var
  a, b: TDocPos;
begin
  Result := '';
  if not HasSel then Exit;
  SelBounds(a, b);
  if (a.Para = b.Para) and (b.Offset - a.Offset <= 80) then Result := UTF8Encode(SelectionText);
  if Pos(UTF8Encode(ImageChar), Result) > 0 then Result := '';
end;

function TRichView.CaretPara: Integer;
begin
  Result := FCaret.Para;
end;

function TRichView.PageOfPara(Para: Integer): Integer;
var
  i: Integer;
begin
  EnsureLayout;
  Result := 1;
  for i := 0 to High(FLayout.Lines) do
    if FLayout.Lines[i].Para = Para then Exit(FLayout.Lines[i].Page + 1);
end;

function TRichView.InsertToc(Levels: Integer; Pages: Boolean): string;
var
  p, n: Integer;
begin
  Result := '';
  FTyping := False;
  if FDoc.InTable(FCaret.Para) then Exit('A table of contents cannot be put in a table: place the caret in an ordinary paragraph.');
  p := uToc.InsertToc(FDoc, FCaret.Para, Levels, Pages, @PageOfPara, n);
  if p < 0 then Exit('The table of contents could not be inserted here.');
  MoveToPara(p);
  StateChanged;
  if n = 0 then Result := 'No headings found: give paragraphs a Heading style, then update the table of contents';
end;

function TRichView.UpdateToc: string;
var
  n: Integer;
begin
  Result := '';
  FTyping := False;
  if not uToc.UpdateToc(FDoc, FCaret.Para, @PageOfPara, n) then Exit('There is no table of contents: Insert > Table of Contents... makes one.');
  FCaret := FDoc.Clamp(FCaret);
  FAnchor := FDoc.Clamp(FAnchor);
  StateChanged;
  if n = 1 then Result := 'Table of contents updated: 1 entry' else Result := 'Table of contents updated: ' + IntToStr(n) + ' entries';
end;

procedure TRichView.GotoParagraph(N: Integer);
begin
  if N < 1 then N := 1;
  if N > FDoc.ParaCount then N := FDoc.ParaCount;
  FPrevPos := FCaret;
  SetCaret(DocPos(N - 1, 0), False);
end;

procedure TRichView.InsertPlainText(const s: UnicodeString);
begin
  FTyping := False;
  InsertString(s, False);
end;

function TRichView.PictureRect(out R: TRect): Boolean;
var
  id, w, h, li: Integer;
  a, b: TDocPos;
  n: Integer;
  ln: TLine;
begin
  Result := False;
  R := Rect(0, 0, 0, 0);
  if not PictureAtSelection(id, w, h) then Exit;
  EnsureLayout;
  SelBounds(a, b);
  li := FLayout.LineIndexOf(a);
  ln := FLayout.Lines[li];
  for n := 0 to High(ln.Segs) do
    if (ln.Segs[n].Image <> 0) and (ln.Segs[n].StartOff = a.Offset) then
    begin
      R.Left := PageLeft + ln.X0 + ln.Segs[n].X;
      R.Top := LineTop(ln) - FScrollY + ln.Asc - ln.Segs[n].ImgH;
      R.Right := R.Left + ln.Segs[n].W;
      R.Bottom := R.Top + ln.Segs[n].ImgH;
      Exit(True);
    end;
end;

{ is X, Y on the vertical border at the right of a column of a table (view coordinates)? }
function TRichView.ColumnBorderAt(X, Y: Integer; out TableFirst, Col: Integer): Boolean;
var
  i, px, py, pg: Integer;
  b: TBox;
begin
  Result := False;
  if FFlat or FReadOnly then Exit;
  EnsureLayout;
  px := X - PageLeft;
  py := Y + FScrollY;
  pg := PageAtY(py);
  py := py - PageTop(pg);
  for i := 0 to High(FLayout.Boxes) do
  begin
    b := FLayout.Boxes[i];
    if (b.Page = pg) and (py >= b.Y) and (py < b.Y + b.H) and (Abs(px - (b.X + b.W)) <= Max(2, Round(S_(3) / FZ))) then
    begin
      TableFirst := b.First;
      Col := b.Col;
      Exit(True);
    end;
  end;
end;

{ the border moves with the mouse; the column to its right gets what the column to its left gains, so the table keeps
  its width. The right border of the last column changes the width of the table (up to the text width). }
procedure TRichView.ColumnDrag(X: Integer);
var
  dx, c, n, lo, sum, maxW, k: Integer;
  p: TTableProps;
  ps: TPageSetup;
begin
  c := FColIndex;
  n := Length(FColProps.Cols);
  p := FColProps;
  p.Cols := Copy(FColProps.Cols, 0, n);
  dx := (X - FColX0) * 15;
  lo := 600;
  if c < n - 1 then
  begin
    if dx > p.Cols[c + 1] - lo then dx := p.Cols[c + 1] - lo;
    if dx < lo - p.Cols[c] then dx := lo - p.Cols[c];
    Inc(p.Cols[c], dx);
    Dec(p.Cols[c + 1], dx);
  end
  else
  begin
    ps := FDoc.PageSetup;
    maxW := ps.Width - ps.MarginLeft - ps.MarginRight;
    sum := 0;
    for k := 0 to n - 1 do Inc(sum, p.Cols[k]);
    if sum + dx > maxW then dx := maxW - sum;
    if dx < lo - p.Cols[c] then dx := lo - p.Cols[c];
    Inc(p.Cols[c], dx);
  end;
  FDoc.Coalesce := not FResizeFirst;
  FResizeFirst := False;
  FDoc.SetTableProps(FColTable, p);
end;

function TRichView.HandleAt(X, Y: Integer): Integer;
var
  R: TRect;
  k, cx, cy: Integer;
  hs: Integer;
begin
  Result := -1;
  if FReadOnly or not PictureRect(R) then Exit;
  hs := Max(2, Round(S_(HandleSize) / FZ));
  for k := 0 to 3 do
  begin
    if k in [0, 2] then cx := R.Left else cx := R.Right;
    if k in [0, 1] then cy := R.Top else cy := R.Bottom;
    if (Abs(X - cx) <= hs) and (Abs(Y - cy) <= hs) then Exit(k);
  end;
end;

function TRichView.InsertPicture(const FileName: string; out Err: string): Boolean;
var
  fs: TFileStream;
  data: RawByteString;
  id, w, bodyW: Integer;
  ps: TPageSetup;
  im: TDocImage;
  block: Boolean;
  fi: Integer;
begin
  Result := False;
  Err := '';
  try
    fs := TFileStream.Create(FileName, fmOpenRead or fmShareDenyWrite);
    try
      if fs.Size > 40 * 1024 * 1024 then begin Err := 'The file is too large (over 40 MB)'; Exit; end;
      SetLength(data, fs.Size);
      if fs.Size > 0 then fs.ReadBuffer(data[1], fs.Size);
    finally
      fs.Free;
    end;
  except
    on E: Exception do begin Err := E.Message; Exit; end;
  end;
  id := FDoc.AddImage(data, ChangeFileExt(ExtractFileName(FileName), ''));
  if id = 0 then begin Err := 'Only PNG and JPEG pictures can be inserted'; Exit; end;
  im := FDoc.ImageAt(id);
  ps := FDoc.PageSetup;
  bodyW := ps.Width - ps.MarginLeft - ps.MarginRight;
  w := im.PxW * 15;
  if w > bodyW then w := bodyW;
  FTyping := False;
  if HasSel then begin FDoc.Coalesce := False; DeleteSel; end;
  { a picture in a paragraph of its own is a block: it gets the Figure style, which centres it and keeps it with its caption }
  block := (FDoc.ParaLength(FCaret.Para) = 0) and (FDoc.ParaStyleName(FCaret.Para) = 'Normal') and FDoc.FindStyle('Figure', fi);
  FCaret := FDoc.InsertImage(FCaret, id, w, 0, InsertFormat);
  if block then FDoc.SetParaStyle(FCaret.Para, FCaret.Para, 'Figure');
  FAnchor := FCaret;
  FGoalX := -1;
  FPendingValid := False;
  CaretMoved;
  Result := True;
end;

function TRichView.PictureAtSelection(out Id, WTw, HTw: Integer): Boolean;
var
  a, b: TDocPos;
  k, off, n: Integer;
begin
  Result := False;
  Id := 0;
  WTw := 0;
  HTw := 0;
  SelBounds(a, b);
  if (a.Para <> b.Para) or (b.Offset - a.Offset <> 1) then Exit;
  off := 0;
  for k := 0 to FDoc.RunCount(a.Para) - 1 do
  begin
    n := Length(FDoc.Run(a.Para, k).Text);
    if (off = a.Offset) and (FDoc.Run(a.Para, k).Fmt.Image <> 0) then
    begin
      Id := FDoc.Run(a.Para, k).Fmt.Image;
      WTw := FDoc.Run(a.Para, k).Fmt.ImgW;
      HTw := FDoc.Run(a.Para, k).Fmt.ImgH;
      Exit(True);
    end;
    Inc(off, n);
  end;
end;

function TRichView.PictureWrap: TImageWrap;
var
  a, b: TDocPos;
  k, n, off: Integer;
begin
  Result := iwInline;
  SelBounds(a, b);
  off := 0;
  for k := 0 to FDoc.RunCount(a.Para) - 1 do
  begin
    n := Length(FDoc.Run(a.Para, k).Text);
    if (off = a.Offset) and (FDoc.Run(a.Para, k).Fmt.Image <> 0) then Exit(FDoc.Run(a.Para, k).Fmt.Wrap);
    Inc(off, n);
  end;
end;

procedure TRichView.SetPictureSize(WTw, HTw: Integer; const Alt: string; Wrap: TImageWrap);
var
  id, w, h: Integer;
  a, b: TDocPos;
begin
  if not PictureAtSelection(id, w, h) then Exit;
  SelBounds(a, b);
  FTyping := False;
  FDoc.SetImageAlt(id, Alt);
  FDoc.BeginGroup;
  try
    FDoc.ResizeImage(a, WTw, HTw);
    FDoc.SetImageWrap(a, Wrap);
  finally
    FDoc.EndGroup;
  end;
end;

function TRichView.InTable: Boolean;
begin
  Result := FDoc.InTable(FCaret.Para);
end;

procedure TRichView.InsertTable(Rows, Cols: Integer);
var
  p: Integer;
begin
  FTyping := False;
  p := FDoc.InsertTable(FCaret.Para, Rows, Cols);
  if p >= 0 then MoveToPara(p);
  StateChanged;
end;

{ Text from a helper takes the font of the text around it (that is the font the user chose by hand), unless the style of the
  paragraph or the run says what the font is: then the style controls it, as it does for any text. Runs with a font of their own keep it. }
procedure TRichView.InheritFont(var Paras: TParaArray; EditFirst: Integer; Editing: Boolean);
var
  f: TRunFormat;
  i, j: Integer;
  nm: string;
begin
  if Editing then f := FDoc.FormatAt(DocPos(EditFirst, 0))      { the text that is changed: its font stays }
  else f := FDoc.FormatAt(FCaret);
  if not (cfName in f.Props.Has) then Exit;
  nm := f.Props.FontName;
  for i := 0 to High(Paras) do
    for j := 0 to High(Paras[i].Runs) do
      with Paras[i].Runs[j].Fmt do
        if (not (cfName in Props.Has)) and (not FDoc.StyleSetsFont(Paras[i].StyleName, Style)) then
        begin
          Include(Props.Has, cfName);
          Props.FontName := nm;
        end;
end;

function TRichView.SourcePara: Integer;
var
  a, b: TDocPos;
  p: Integer;
begin
  Result := CaretPara;
  if not HasSel then Exit;
  { a selection of a whole passage ends in the paragraph after it: the caret is there, but the text to edit is in the selection }
  SelBounds(a, b);
  if (b.Offset = 0) and (b.Para > a.Para) then Dec(b.Para);
  for p := a.Para to b.Para do
    if FDoc.ParaSource(p) <> '' then Exit(p);
end;

function TRichView.InsertHelperText(const AParas: TParaArray; EditFirst, EditCount: Integer): string;
var
  Paras: TParaArray;
  p, first: Integer;
  a, b: TDocPos;
  before, after: Boolean;
begin
  Result := '';
  if Length(AParas) = 0 then Exit;
  FTyping := False;
  Paras := Copy(AParas, 0, Length(AParas));
  InheritFont(Paras, EditFirst, EditCount > 0);
  if EditCount > 0 then
  begin
    first := EditFirst;
    FDoc.ReplaceBlock(first, EditCount, Paras);
  end
  else
  begin
    p := FCaret.Para;
    if FDoc.InTable(p) then Exit('Text from a helper cannot be put in a table: place the caret in an ordinary paragraph.');
    SelBounds(a, b);
    if HasSel and (a.Para = b.Para) and (b.Offset - a.Offset <= 200) and (Trim(string(FDoc.GetText(a, b))) <> '') then
    begin
      { the selected text (the reference the user typed) is replaced: the quote stands where it was }
      p := a.Para;
      { the blanks around it go with it, so no paragraph starts or ends with the gap }
      while (a.Offset > 0) and (FDoc.GetText(DocPos(p, a.Offset - 1), a) = ' ') do Dec(a.Offset);
      while (b.Offset < FDoc.ParaLength(p)) and (FDoc.GetText(b, DocPos(p, b.Offset + 1)) = ' ') do Inc(b.Offset);
      before := Trim(string(FDoc.GetText(DocPos(p, 0), a))) <> '';
      after := Trim(string(FDoc.GetText(b, DocPos(p, FDoc.ParaLength(p))))) <> '';
      FDoc.BeginGroup;
      try
        if (not before) and (not after) then
        begin
          first := p;
          FDoc.ReplaceBlock(p, 1, Paras);
        end
        else
        begin
          FDoc.DeleteRange(a, b);
          if before and after then
          begin
            FDoc.InsertText(a, #10, EmptyFormat);
            first := p + 1;
          end
          else if before then first := p + 1
          else first := p;
          FDoc.ReplaceBlock(first, 0, Paras);
        end;
      finally
        FDoc.EndGroup;
      end;
    end
    else
    begin
      if (FDoc.ParaLength(p) = 0) and (FDoc.ParaSource(p) = '') then first := p
      else first := p + 1;
      if first = p then FDoc.ReplaceBlock(p, 1, Paras) else FDoc.ReplaceBlock(first, 0, Paras);
    end;
  end;
  FCaret := FDoc.Clamp(DocPos(first + Length(Paras) - 1, FDoc.ParaLength(first + Length(Paras) - 1)));
  FAnchor := FCaret;
  FPendingValid := False;
  FGoalX := -1;
  FDirty := True;
  CaretMoved;
  StateChanged;
end;

procedure TRichView.MoveToPara(p: Integer);
begin
  if p < 0 then Exit;
  FCaret := FDoc.Clamp(DocPos(p, 0));
  FAnchor := FCaret;
  FPendingValid := False;
  FGoalX := -1;
  CaretMoved;
end;

procedure TRichView.TableCommand(Op: TTableOp);
var
  p: Integer;
begin
  if not InTable then Exit;
  FTyping := False;
  p := FCaret.Para;
  case Op of
    toRowAbove: p := FDoc.TableInsertRow(p, False);
    toRowBelow: p := FDoc.TableInsertRow(p, True);
    toColLeft: p := FDoc.TableInsertColumn(p, False);
    toColRight: p := FDoc.TableInsertColumn(p, True);
    toDelRow: p := FDoc.TableDeleteRow(p);
    toDelCol: p := FDoc.TableDeleteColumn(p);
    toDelTable: p := FDoc.TableDelete(p);
  end;
  MoveToPara(p);
  StateChanged;
end;

procedure TRichView.ShadeCells(Scope: Integer; Shade: Cardinal);
var
  f, l, k, a, b: Integer;
  cc: TCellRef;
  m: TParaProps;
  hit: Boolean;
begin
  if not InTable then Exit;
  FTyping := False;
  FDoc.TableExtent(FCaret.Para, f, l);
  cc := FDoc.ParaAt(FCaret.Para).Cell;
  a := Max(f, Min(FAnchor.Para, FCaret.Para));
  b := Min(l, Max(FAnchor.Para, FCaret.Para));
  m := Default(TParaProps);
  if Shade <> 0 then begin m.Has := [pfShade]; m.V.Shade := Shade; end;
  FDoc.BeginGroup;
  try
    for k := f to l do
    begin
      case Scope of
        0: if a = b then hit := (FDoc.ParaAt(k).Cell.Row = cc.Row) and (FDoc.ParaAt(k).Cell.Col = cc.Col)
           else hit := (k >= a) and (k <= b);
        1: hit := FDoc.ParaAt(k).Cell.Row = cc.Row;
        2: hit := FDoc.ParaAt(k).Cell.Col = cc.Col;
      else hit := True;
      end;
      if hit then FDoc.ApplyPara(k, k, m, [pfShade] - m.Has);
    end;
  finally
    FDoc.EndGroup;
  end;
  StateChanged;
end;

function TRichView.MergeCells: Boolean;
var
  p: Integer;
begin
  Result := False;
  if not InTable then Exit;
  FTyping := False;
  p := FDoc.TableMerge(Min(FAnchor.Para, FCaret.Para), Max(FAnchor.Para, FCaret.Para));
  if p < 0 then Exit;
  MoveToPara(p);
  StateChanged;
  Result := True;
end;

function TRichView.SplitCell: Boolean;
var
  p: Integer;
begin
  Result := False;
  if not InTable then Exit;
  FTyping := False;
  p := FDoc.TableSplit(FCaret.Para);
  if p < 0 then Exit;
  MoveToPara(p);
  StateChanged;
  Result := True;
end;

procedure TRichView.SelectRow;
var
  f, l, a, b: Integer;
  r: Integer;
begin
  if not InTable then Exit;
  FDoc.TableExtent(FCaret.Para, f, l);
  r := FDoc.ParaAt(FCaret.Para).Cell.Row;
  a := FCaret.Para;
  while (a > f) and (FDoc.ParaAt(a - 1).Cell.Row = r) do Dec(a);
  b := FCaret.Para;
  while (b < l) and (FDoc.ParaAt(b + 1).Cell.Row = r) do Inc(b);
  FAnchor := DocPos(a, 0);
  FCaret := DocPos(b, FDoc.ParaLength(b));
  FPendingValid := False;
  FGoalX := -1;
  FTyping := False;
  CaretMoved;
end;

procedure TRichView.SelectTable;
var
  f, l: Integer;
begin
  if not InTable then Exit;
  FDoc.TableExtent(FCaret.Para, f, l);
  FAnchor := DocPos(f, 0);
  FCaret := DocPos(l, FDoc.ParaLength(l));
  FPendingValid := False;
  FGoalX := -1;
  FTyping := False;
  CaretMoved;
end;

function TRichView.CurrentColumnWidth: Integer;
var
  p: TTableProps;
  c: Integer;
begin
  Result := 0;
  if not CurrentTableProps(p) then Exit;
  c := FDoc.ParaAt(FCaret.Para).Cell.Col;
  if c < Length(p.Cols) then Result := p.Cols[c];
end;

{ the column the caret is in gets the width; what the table gains over the text width is taken from the columns to its right,
  and then from those on its left, down to a minimum }
procedure TRichView.SetCurrentColumnWidth(Tw: Integer);
var
  p: TTableProps;
  c, n, k, sum, over, take, maxW: Integer;
  ps: TPageSetup;
begin
  if not CurrentTableProps(p) then Exit;
  c := FDoc.ParaAt(FCaret.Para).Cell.Col;
  n := Length(p.Cols);
  if c >= n then Exit;
  p.Cols := Copy(p.Cols, 0, n);
  ps := FDoc.PageSetup;
  maxW := ps.Width - ps.MarginLeft - ps.MarginRight;
  p.Cols[c] := Max(600, Min(Tw, maxW - 600 * (n - 1)));
  sum := 0;
  for k := 0 to n - 1 do Inc(sum, p.Cols[k]);
  over := sum - maxW;
  for k := n - 1 downto 0 do
  begin
    if (over <= 0) or (k = c) then Continue;
    take := Min(over, p.Cols[k] - 600);
    if take > 0 then begin Dec(p.Cols[k], take); Dec(over, take); end;
  end;
  SetCurrentTableProps(p);
end;

function TRichView.CurrentTableProps(out Props: TTableProps): Boolean;
begin
  Result := InTable;
  if Result then Props := FDoc.TableProps(FCaret.Para) else Props := Default(TTableProps);
end;

procedure TRichView.SetCurrentTableProps(const Props: TTableProps);
begin
  FTyping := False;
  FDoc.SetTableProps(FCaret.Para, Props);
  StateChanged;
end;

function TRichView.HasSelection: Boolean;
begin
  Result := HasSel;
end;

function TRichView.LinkAtSelection: string;
var
  a, b: TDocPos;
begin
  SelBounds(a, b);
  if HasSel then Result := FDoc.LinkAt(DocPos(a.Para, Min(a.Offset + 1, FDoc.ParaLength(a.Para))))
  else Result := FDoc.LinkAt(FCaret);
end;

procedure TRichView.SetLinkTarget(const URL, LinkText: string);
var
  a, b: TDocPos;
  f: TRunFormat;
begin
  FTyping := False;
  FPendingValid := False;
  if HasSel then
  begin
    SelBounds(a, b);
    FDoc.SetLink(a, b, URL);
  end
  else if FDoc.LinkRange(FCaret, a, b) then FDoc.SetLink(a, b, URL)
  else if (URL <> '') and (LinkText <> '') then
  begin
    f := FDoc.FormatAt(FCaret);
    f.Link := URL;
    f.Style := 'Hyperlink';
    FCaret := FDoc.InsertText(FCaret, UTF8Decode(LinkText), f);
    FAnchor := FCaret;
    CaretMoved;
  end;
  StateChanged;
end;

function TRichView.ListLevelBy(Para, Delta: Integer): Boolean;
var
  st: TParaStyle;
  m: TParaProps;
begin
  Result := False;
  st := FDoc.ParaStyle(Para);
  if st.ListKind = lkNone then Exit;
  if (st.ListLevel + Delta < 0) or (st.ListLevel + Delta > MaxListLevel) then Exit(True);
  m := Default(TParaProps);
  m.Has := [pfList];
  m.V.ListKind := st.ListKind;
  m.V.ListLevel := st.ListLevel + Delta;
  FDoc.ApplyPara(Para, Para, m);
  Result := True;
end;

function TRichView.EndListItem(Para: Integer): Boolean;
var
  st: TParaStyle;
  m: TParaProps;
begin
  st := FDoc.ParaStyle(Para);
  Result := st.ListKind <> lkNone;
  if not Result then Exit;
  if st.ListLevel > 0 then ListLevelBy(Para, -1)
  else
  begin
    m := Default(TParaProps);
    m.Has := [pfList];
    m.V.ListKind := lkNone;
    FDoc.ApplyPara(Para, Para, m);
  end;
end;

procedure TRichView.ChangeIndent(Delta: Integer);
var
  m: TParaProps;
  i: Integer;
begin
  FTyping := False;
  for i := Min(FAnchor.Para, FCaret.Para) to Max(FAnchor.Para, FCaret.Para) do
  begin
    if ListLevelBy(i, Ord(Delta > 0) - Ord(Delta < 0)) then Continue;
    m := Default(TParaProps);
    m.Has := [pfLeft];
    m.V.LeftIndent := Max(0, FDoc.ParaStyle(i).LeftIndent + Delta);
    FDoc.ApplyPara(i, i, m);
  end;
  StateChanged;
end;

{ ===================================================================== keyboard and mouse }

procedure TRichView.KeyDown(var Key: Word; Shift: TShiftState);
var
  ext, ctrl: Boolean;
  li: Integer;
  p, L0: TDocPos;
  L: TLine;
begin
  if FViewer then begin ViewerKey(Key, Shift); Exit; end;
  if FReadOnly then Exit;
  inherited KeyDown(Key, Shift);
  ext := ssShift in Shift;
  ctrl := ssCtrl in Shift;
  EnsureLayout;
  if HasSel and not ext and not ctrl and (Key in [VK_LEFT, VK_RIGHT]) then
  begin
    SelBounds(p, L0);
    if Key = VK_LEFT then SetCaret(p, False) else SetCaret(L0, False);
    Key := 0;
    Exit;
  end;
  case Key of
    VK_LEFT, VK_RIGHT, VK_HOME, VK_END, VK_UP, VK_DOWN, VK_PRIOR, VK_NEXT: ;
  else
    if not (Key in [VK_BACK, VK_DELETE, VK_RETURN, VK_TAB]) then Exit;
  end;
  case Key of
    VK_LEFT:
      if ctrl then SetCaret(WordLeft(FCaret), ext) else SetCaret(StepLeft(FCaret), ext);
    VK_RIGHT:
      if ctrl then SetCaret(WordRight(FCaret), ext) else SetCaret(StepRight(FCaret), ext);
    VK_UP: MoveVertical(-1, ext);
    VK_DOWN: MoveVertical(1, ext);
    VK_PRIOR: MoveVertical(-Max(1, ClientHeight div 20), ext);
    VK_NEXT: MoveVertical(Max(1, ClientHeight div 20), ext);
    VK_HOME:
      if ctrl then SetCaret(DocPos(0, 0), ext)
      else begin L := CaretLine; SetCaret(DocPos(L.Para, L.StartOff), ext); end;
    VK_END:
      if ctrl then SetCaret(FDoc.DocEnd, ext)
      else begin L := CaretLine; SetCaret(DocPos(L.Para, LineEndCaret(L)), ext); end;
    VK_TAB:
      begin
        { in a table: Tab goes to the next cell, and from the last cell makes a new row; Shift+Tab goes back }
        FTyping := False;
        if FDoc.InTable(FCaret.Para) then
        begin
          li := FDoc.NextCell(FCaret.Para, not ext);
          if (li < 0) and not ext then li := FDoc.TableInsertRow(FCaret.Para, True);
          MoveToPara(li);
        end
        { in a list: Tab at the start of an item moves it in, Shift+Tab out }
        else if ext then ListLevelBy(FCaret.Para, -1)
        else if (FCaret.Offset = 0) and (FDoc.ParaStyle(FCaret.Para).ListKind <> lkNone) then ListLevelBy(FCaret.Para, 1)
        else if not ext then InsertString(#9, False);        { a tab character: it goes to the next tab stop }
        StateChanged;
      end;
    VK_RETURN:
      begin
        { Enter in an empty list item ends the list instead of adding another item }
        FTyping := False;
        if not HasSel and (FDoc.ParaLength(FCaret.Para) = 0) and EndListItem(FCaret.Para) then StateChanged
        else InsertString(#10, False);
      end;
    VK_BACK:
      begin
        if HasSel then begin FDoc.Coalesce := False; DeleteSel; end
        else if (FCaret.Offset = 0) and (FDoc.ParaStyle(FCaret.Para).ListKind <> lkNone) then
        begin
          { Backspace at the start of a list item first takes the marker away }
          FTyping := False;
          EndListItem(FCaret.Para);
          while FDoc.ParaStyle(FCaret.Para).ListKind <> lkNone do EndListItem(FCaret.Para);
        end
        else if (FCaret.Para > 0) or (FCaret.Offset > 0) then
        begin
          p := StepLeft(FCaret);
          FDoc.DeleteRange(p, FCaret);
          FCaret := p;
          FAnchor := p;
        end;
        FTyping := False;
        FPendingValid := False;
        FGoalX := -1;
        CaretMoved;
      end;
    VK_DELETE:
      begin
        if HasSel then DeleteSel
        else
        begin
          p := StepRight(FCaret);
          FDoc.DeleteRange(FCaret, p);
        end;
        FTyping := False;
        FPendingValid := False;
        FGoalX := -1;
        CaretMoved;
      end;
  end;
  Key := 0;
end;

procedure TRichView.UTF8KeyPress(var UTF8Key: TUTF8Char);
begin
  if FReadOnly then Exit;
  inherited UTF8KeyPress(UTF8Key);
  if (Length(UTF8Key) = 0) or (UTF8Key[1] < ' ') or (UTF8Key[1] = #127) then Exit;
  InsertString(UTF8Decode(UTF8Key), True);
  UTF8Key := '';
end;

procedure TRichView.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  tr: TRect;
  pos: TDocPos;
  li, n, mx, my, k: Integer;
  ln: TLine;
begin
  inherited MouseDown(Button, Shift, X, Y);
  if not Focused then SetFocus;
  if (Button = mbRight) and FSpellOn and not FReadOnly then begin SpellMenuAt(X, Y); Exit; end;
  if (Button <> mbLeft) or (FReadOnly and not FViewer) then Exit;
  if ThumbRect(tr) and (X >= tr.Left - S_(4)) then
  begin
    FDragBar := True;
    if (Y < tr.Top) or (Y >= tr.Bottom) then FDragOff := (tr.Bottom - tr.Top) div 2 else FDragOff := Y - tr.Top;
    DragBarTo(Y);
    Exit;
  end;
  if ThumbRectH(tr) and (Y >= tr.Top - S_(4)) then
  begin
    FDragBarH := True;
    if (X < tr.Left) or (X >= tr.Right) then FDragOff := (tr.Right - tr.Left) div 2 else FDragOff := X - tr.Left;
    DragBarHTo(X);
    Exit;
  end;
  { from here on the position is in layout pixels }
  X := Round(X / FZ);
  Y := Round(Y / FZ);
  FLastX := X;
  FLastY := Y;
  if FViewer then
  begin
    pos := FDoc.Clamp(PosFromXY(X, Y));
    if (not (ssShift in Shift)) and Assigned(FOnLink) and (FDoc.LinkAt(pos) <> '') then
    begin
      FOnLink(Self, FDoc.LinkAt(pos));
      Exit;
    end;
    SetCaret(pos, ssShift in Shift);
    FDragging := True;
    Exit;
  end;
  if (HandleAt(X, Y) < 0) and ColumnBorderAt(X, Y, FColTable, FColIndex) then
  begin
    FColProps := FDoc.TableProps(FColTable);
    FColDrag := True;
    FResizeFirst := True;
    FColX0 := X;
    FTyping := False;
    Exit;
  end;
  k := HandleAt(X, Y);
  if k >= 0 then
  begin
    PictureAtSelection(li, FResizeW0, FResizeH0);
    FResizing := True;
    FResizeFirst := True;
    FResizeCorner := k;
    FResizeX0 := X;
    Exit;
  end;
  if (ssCtrl in Shift) and Assigned(FOnLink) then
  begin
    { Ctrl+click on a link follows it }
    pos := PosFromXY(X, Y);
    if FDoc.LinkAt(pos) <> '' then
    begin
      FOnLink(Self, FDoc.LinkAt(pos));
      Exit;
    end;
  end;
  k := FloatAt(X, Y);
  if k >= 0 then
  begin
    { a click on a floating picture selects it: the character that anchors it }
    SetCaret(DocPos(FLayout.Floats[k].Para, FLayout.Floats[k].Offset), False);
    SetCaret(DocPos(FLayout.Floats[k].Para, FLayout.Floats[k].Offset + 1), True);
    Exit;
  end;
  SetCaret(PosFromXY(X, Y), ssShift in Shift);
  FDragging := True;
  { a click on a picture selects it }
  if not (ssShift in Shift) then
  begin
    EnsureLayout;
    mx := X - PageLeft;
    my := Y + FScrollY;
    li := FLayout.LineAtXY(PageAtY(my), mx, my - PageTop(PageAtY(my)));
    ln := FLayout.Lines[li];
    for n := 0 to High(ln.Segs) do
      if (ln.Segs[n].Image <> 0) and (mx >= ln.X0 + ln.Segs[n].X) and (mx < ln.X0 + ln.Segs[n].X + ln.Segs[n].W) and
         (my >= LineTop(ln) + ln.Asc - ln.Segs[n].ImgH) and (my < LineTop(ln) + ln.Asc) then
      begin
        FAnchor := DocPos(ln.Para, ln.Segs[n].StartOff);
        FCaret := DocPos(ln.Para, ln.Segs[n].EndOff);
        FDragging := False;
        CaretMoved;
        Break;
      end;
  end;
end;

{ the mouse is at X while a corner of the picture is being dragged: the picture follows, keeping its shape. A corner
  on the left moves the left edge, so dragging left makes it larger. The picture stays where the text puts it. }
procedure TRichView.ResizeDrag(X: Integer);
var
  dx, w, h, maxW: Integer;
  a, b: TDocPos;
  ps: TPageSetup;
begin
  dx := X - FResizeX0;
  if FResizeCorner in [0, 2] then dx := -dx;
  w := FResizeW0 + dx * 15;
  ps := FDoc.PageSetup;
  maxW := ps.Width - ps.MarginLeft - ps.MarginRight;
  if w > maxW then w := maxW;
  if w < 300 then w := 300;
  h := Round(w * FResizeH0 / FResizeW0);
  SelBounds(a, b);
  { the whole drag is one step of undo: the first change starts it, the others join it }
  FDoc.Coalesce := not FResizeFirst;
  FResizeFirst := False;
  FDoc.ResizeImage(a, w, h);
end;

procedure TRichView.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  tf, tc: Integer;
begin
  inherited MouseMove(Shift, X, Y);
  if FDragBar then begin DragBarTo(Y); Exit; end;
  if FDragBarH then begin DragBarHTo(X); Exit; end;
  X := Round(X / FZ);
  Y := Round(Y / FZ);
  if FResizing then
  begin
    ResizeDrag(X);
    Exit;
  end;
  if FColDrag then
  begin
    ColumnDrag(X);
    Exit;
  end;
  case HandleAt(X, Y) of
    0, 3: Cursor := crSizeNWSE;
    1, 2: Cursor := crSizeNESW;
  else
    if ColumnBorderAt(X, Y, tf, tc) then Cursor := crHSplit
    else if ((ssCtrl in Shift) or FViewer) and Assigned(FOnLink) and (FDoc.LinkAt(PosFromXY(X, Y)) <> '') then Cursor := crHandPoint   { Ctrl+click follows it }
    else Cursor := crIBeam;
  end;
  if FDragging then
  begin
    FCaret := FDoc.Clamp(PosFromXY(X, Y));
    CaretMoved;
  end;
end;

procedure TRichView.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseUp(Button, Shift, X, Y);
  FDragging := False;
  FDragBar := False;
  FDragBarH := False;
  if FColDrag then
  begin
    FColDrag := False;
    FDoc.Coalesce := False;
    StateChanged;
  end;
  if FResizing then
  begin
    FResizing := False;
    FDoc.Coalesce := False;
    StateChanged;
  end;
end;

procedure TRichView.DblClick;
var
  t: UnicodeString;
  a, b: Integer;
begin
  inherited DblClick;
  if (not FFlat) and Assigned(FOnHeaderFooter) and InHeaderFooterArea(FLastX, FLastY) then
  begin
    FDragging := False;
    FOnHeaderFooter(Self);
    Exit;
  end;
  t := FDoc.ParaText(FCaret.Para);
  a := FCaret.Offset;
  b := FCaret.Offset;
  while (a > 0) and IsWordCh(t[a]) do Dec(a);
  while (b < Length(t)) and IsWordCh(t[b + 1]) do Inc(b);
  FAnchor := DocPos(FCaret.Para, a);
  FCaret := DocPos(FCaret.Para, b);
  FDragging := False;
  CaretMoved;
end;

function TRichView.DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean;
var
  z: Integer;
begin
  EnsureLayout;
  if (ssCtrl in Shift) and ((not FFlat) or FViewer) then
  begin
    { Ctrl + wheel zooms }
    z := FZoom + (WheelDelta div 120) * 10;
    if WheelDelta <> 0 then SetZoom(z);
  end
  else if ssShift in Shift then
  begin
    FScrollX := FScrollX - Round(WheelDelta / 2 / FZ);
    UpdateBar;
    Redraw;
  end
  else
  begin
    FScrollY := Max(0, Min(FScrollY - Round(WheelDelta / 2 / FZ), Max(0, TotalH - VH)));
    Redraw;
  end;
  Result := True;
end;


end.
