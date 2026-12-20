unit uDocPreview;
{$mode objfpc}{$H+}
{ A small read-only view of a TRichDoc on a white sheet: the preview of the Styles dialog. The text is laid out as one
  strip as wide as the page setup of the document (Flat) and drawn from the top left; what does not fit is cut off. }

interface

uses
  Classes, SysUtils, Graphics, Controls, Math, BGRABitmap, BGRABitmapTypes, BGRAVirtualScreen, uRich, uLayout, uTheme;

type
  TDocPreview = class(TBGRAVirtualScreen)
  private
    FDoc: TRichDoc;
    FMz: TBGRABitmap;
    FMeasure: TTextMeasurer;
    procedure DoRedraw(Sender: TObject; B: TBGRABitmap);
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure Attach(ADoc: TRichDoc);          { not owned }
    procedure Changed;                         { the document changed: draw again }
    function TextWidth(const a: TCharAttrs; const s: UnicodeString): Integer;
    procedure SetFont(B: TBGRABitmap; const a: TCharAttrs);
  end;

implementation

type
  TBgraMeasurer = class(TTextMeasurer)
  private
    FView: TDocPreview;
  public
    constructor Create(AView: TDocPreview);
    function Width(const a: TCharAttrs; const s: UnicodeString): Integer; override;
    procedure Metrics(const a: TCharAttrs; out Asc, Desc: Integer); override;
  end;

constructor TBgraMeasurer.Create(AView: TDocPreview);
begin
  inherited Create;
  FView := AView;
end;

function TBgraMeasurer.Width(const a: TCharAttrs; const s: UnicodeString): Integer;
begin
  Result := FView.TextWidth(a, s);
end;

procedure TBgraMeasurer.Metrics(const a: TCharAttrs; out Asc, Desc: Integer);
var
  h: Integer;
begin
  h := Max(1, Round(a.SizeHalfPt / 2 * 96 / 72));
  { the usual proportions of a text font; the same numbers are used to place the text when it is drawn }
  Asc := Round(h * 0.93);
  Desc := Max(1, Round(h * 0.25));
end;

constructor TDocPreview.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FMz := TBGRABitmap.Create(1, 1);
  FMeasure := TBgraMeasurer.Create(Self);
  OnRedraw := @DoRedraw;
end;

destructor TDocPreview.Destroy;
begin
  FMeasure.Free;
  FMz.Free;
  inherited Destroy;
end;

procedure TDocPreview.SetFont(B: TBGRABitmap; const a: TCharAttrs);
var
  st: TFontStyles;
begin
  B.FontQuality := fqFineAntialiasing;
  B.FontName := a.FontName;
  B.FontHeight := Max(1, Round(a.SizeHalfPt / 2 * 96 / 72));
  st := [];
  if ffBold in a.Flags then Include(st, fsBold);
  if ffItalic in a.Flags then Include(st, fsItalic);
  if ffUnderline in a.Flags then Include(st, fsUnderline);
  if ffStrike in a.Flags then Include(st, fsStrikeOut);
  B.FontStyle := st;
end;

function TDocPreview.TextWidth(const a: TCharAttrs; const s: UnicodeString): Integer;
begin
  if s = '' then Exit(0);
  SetFont(FMz, a);
  Result := FMz.TextSize(UTF8Encode(s)).cx;
end;

procedure TDocPreview.Attach(ADoc: TRichDoc);
begin
  FDoc := ADoc;
  DiscardBitmap;
end;

procedure TDocPreview.Changed;
begin
  DiscardBitmap;
end;

function Pix(c: Cardinal): TBGRAPixel;
begin
  Result := BGRA((c shr 16) and $FF, (c shr 8) and $FF, c and $FF);
end;

procedure TDocPreview.DoRedraw(Sender: TObject; B: TBGRABitmap);
var
  lay: TLayout;
  i, n, asc, dsc, pad, h: Integer;
  L: TLine;
  s: TSeg;
begin
  B.Fill(BGRA(255, 255, 255));
  B.Rectangle(0, 0, B.Width, B.Height, PixA(Theme.Line, 255), dmSet);
  if FDoc = nil then Exit;
  pad := S_(8);
  lay := TLayout.Create(FDoc, FMeasure);
  try
    lay.Flat := True;
    lay.Run;
    for i := 0 to High(lay.Lines) do
    begin
      L := lay.Lines[i];
      if pad + L.Y > B.Height then Break;
      if L.Shade <> 0 then B.FillRect(pad + L.BdL, pad + L.Y, pad + L.BdR, pad + L.Y + L.H, Pix(L.Shade), dmSet);
      if L.Marker <> '' then
      begin
        SetFont(B, L.MarkerAttrs);
        FMeasure.Metrics(L.MarkerAttrs, asc, dsc);
        B.TextOut(pad + L.MarkerX, pad + L.Y + L.Asc - asc, UTF8Encode(L.Marker), Pix(L.MarkerAttrs.Color));
      end;
      for n := 0 to High(L.Segs) do
      begin
        s := L.Segs[n];
        if (s.Text = '') or s.IsTab or (s.Image <> 0) then Continue;
        FMeasure.Metrics(s.Attrs, asc, dsc);
        h := L.H;
        if s.Attrs.Highlight <> 0 then
          B.FillRect(pad + L.X0 + s.X, pad + L.Y, pad + L.X0 + s.X + s.W, pad + L.Y + h, Pix(s.Attrs.Highlight), dmSet);
        SetFont(B, s.Attrs);
        B.TextOut(pad + L.X0 + s.X, pad + L.Y + L.Asc - asc - s.Attrs.Rise, UTF8Encode(s.Text), Pix(s.Attrs.Color));
      end;
    end;
  finally
    lay.Free;
  end;
end;

end.
