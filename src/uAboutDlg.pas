unit uAboutDlg;
{$mode objfpc}{$H+}
{ Help > About (shared by the mk programs): name, version, licence, and the Mythical Kingdom logo (pixel art, scaled without smoothing). }

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, Graphics, BGRABitmap, BGRABitmapTypes, BGRAVirtualScreen, LCLIntf, uTheme, uFlat;

procedure AboutDialog(Owner: TComponent; const Version: string; const AppName, Url, Blurb: string);

implementation

{$I logo.inc}

type
  TLogoHolder = class(TComponent)
  public
    Bmp: TBGRABitmap;
    Url: string;
    procedure UrlClick(Sender: TObject);
    procedure Redraw(Sender: TObject; Bitmap: TBGRABitmap);
  end;

procedure TLogoHolder.UrlClick(Sender: TObject);
begin
  OpenURL('https://' + Url);
end;

procedure TLogoHolder.Redraw(Sender: TObject; Bitmap: TBGRABitmap);
begin
  Bitmap.Fill(ColorToBGRA(ColorToRGB(Theme.Bg)));
  if Bmp <> nil then Bitmap.PutImage(0, 0, Bmp, dmDrawWithTransparency);
end;

procedure AboutDialog(Owner: TComponent; const Version: string; const AppName, Url, Blurb: string);
var
  f: TForm;
  l: TLabel;
  ms: TMemoryStream;
  src: TBGRABitmap;
  logo: TLogoHolder;
  vs: TBGRAVirtualScreen;
  w, h: Integer;
begin
  f := TForm.CreateNew(Owner);
  logo := TLogoHolder.Create(f);
  logo.Url := Url;
  try
    f.Scaled := False;
    f.Caption := 'About ' + AppName;
    f.BorderStyle := bsDialog;
    f.Position := poOwnerFormCenter;
    f.ClientWidth := S_(500);
    f.ClientHeight := S_(364);
    ThemeDialog(f);
    l := FlatLabel(f, AppName, S_(24), S_(24), True);
    l.Font.Size := 24;
    FlatLabel(f, 'Version ' + Version, S_(24), S_(76));
    ms := TMemoryStream.Create;
    src := TBGRABitmap.Create;
    try
      ms.WriteBuffer(LogoPng[0], SizeOf(LogoPng));
      ms.Position := 0;
      src.LoadFromStream(ms);
      w := S_(150);
      h := w * src.Height div src.Width;
      logo.Bmp := src.Resample(w, h, rmSimpleStretch) as TBGRABitmap;
    finally
      src.Free;
      ms.Free;
    end;
    vs := TBGRAVirtualScreen.Create(f);
    vs.Parent := f;
    vs.SetBounds(f.ClientWidth - S_(24) - w, S_(22), w, h);
    vs.OnRedraw := @logo.Redraw;
    FlatLabel(f, 'Free software, GNU GPL version 3.', S_(24), S_(140));
    l := FlatLabel(f, Url, S_(24), S_(176));
    l.Font.Color := Theme.Accent;
    l.Cursor := crHandPoint;
    l.OnClick := @logo.UrlClick;
    l := FlatLabel(f, Blurb, S_(24), S_(212));
    l.Font.Color := Theme.Muted;
    l.AutoSize := False;
    l.WordWrap := True;
    l.SetBounds(S_(24), S_(212), S_(452), S_(80));
    FlatButton(f, 'Close', S_(376), S_(318), S_(100), True, mrCancel);
    f.ShowModal;
    CloseFlatPopups;
  finally
    logo.Bmp.Free;
    f.Free;
  end;
end;

end.
