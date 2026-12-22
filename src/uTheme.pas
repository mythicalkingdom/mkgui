unit uTheme;
{$mode objfpc}{$H+}
{ Colors, the screen scale and the flat look shared by the main window and the dialogs (the same look as mkbible):
  light and dark palettes, rounded flat buttons, text drawn with BGRABitmap. }

interface

uses
  Classes, SysUtils, Graphics, Forms, Math, IniFiles, BGRABitmapTypes, BCButton, BCTypes;

type
  TTheme = record
    Bg, Panel, Text, Muted, Accent, AccentSoft, Line, Hover, Desk, Shadow: TColor;
    SansName: string;
  end;

var
  Sc: Double = 1.0;          { screen scale: PixelsPerInch / 96 (HiDPI) }
  Theme: TTheme;
  Dark: Boolean = False;

function S_(N: Integer): Integer;          { a size in 96 dpi pixels, scaled to this screen }
function Pix(C: TColor): TBGRAPixel;
function PixA(C: TColor; Alpha: Byte): TBGRAPixel;
function PickFont(const Wanted: array of string; const Fallback: string): string;
procedure InitScale;
procedure ApplyThemeColors(ADark: Boolean);
procedure StyleBtn(B: TBCButton; Accent: Boolean);

{ settings: ~/.config/<program>/<program>.ini, %LOCALAPPDATA%\<program>\<program>.ini; the program is the name of the executable,
  so each program of the family keeps its own file (AppName can be set before the first use) }
var
  AppName: string = '';
  SettingsDir: string = '';        { where the settings file lives; '' the user's configuration folder (a test sets its own) }
function GetSetting(const Key, Def: string): string;
procedure PutSetting(const Key, Value: string);

implementation

function S_(N: Integer): Integer;
begin
  Result := Round(N * Sc);
end;

function Pix(C: TColor): TBGRAPixel;
begin
  Result := ColorToBGRA(ColorToRGB(C));
end;

function PixA(C: TColor; Alpha: Byte): TBGRAPixel;
begin
  Result := ColorToBGRA(ColorToRGB(C), Alpha);
end;

function PickFont(const Wanted: array of string; const Fallback: string): string;
var
  i: Integer;
begin
  Result := Fallback;
  for i := 0 to High(Wanted) do
    if Screen.Fonts.IndexOf(Wanted[i]) >= 0 then begin Result := Wanted[i]; Exit; end;
end;

procedure InitScale;
begin
  Sc := Max(1.0, Screen.PixelsPerInch / 96);
end;

procedure ApplyThemeColors(ADark: Boolean);
var
  sans: string;
begin
  sans := PickFont(['Lato', 'Segoe UI', 'Cantarell', 'Noto Sans', 'DejaVu Sans', 'Arial'], 'sans');
  Dark := ADark;
  if not ADark then
  begin
    Theme.Bg := RGBToColor($FD, $FC, $F9);
    Theme.Panel := RGBToColor($F3, $F1, $EC);
    Theme.Text := RGBToColor($26, $26, $2B);
    Theme.Muted := RGBToColor($8B, $87, $7E);
    Theme.Accent := RGBToColor($3B, $5B, $C9);
    Theme.AccentSoft := RGBToColor($E3, $E9, $FB);
    Theme.Line := RGBToColor($E4, $E0, $D8);
    Theme.Hover := RGBToColor($EA, $E7, $E0);
    Theme.Desk := RGBToColor($DD, $DA, $D2);
    Theme.Shadow := RGBToColor($8A, $86, $7C);
  end
  else
  begin
    Theme.Bg := RGBToColor($1B, $1C, $20);
    Theme.Panel := RGBToColor($23, $24, $29);
    Theme.Text := RGBToColor($DC, $DA, $D3);
    Theme.Muted := RGBToColor($86, $85, $80);
    Theme.Accent := RGBToColor($8C, $A8, $FF);
    Theme.AccentSoft := RGBToColor($2C, $34, $52);
    Theme.Line := RGBToColor($33, $34, $3A);
    Theme.Hover := RGBToColor($2C, $2D, $33);
    Theme.Desk := RGBToColor($2B, $2C, $31);
    Theme.Shadow := RGBToColor($0C, $0C, $0E);
  end;
  Theme.SansName := sans;
end;

procedure StyleBtn(B: TBCButton; Accent: Boolean);
var
  c: TColor;
begin
  if B.Enabled then c := Theme.Text else c := Theme.Muted;
  B.Rounding.RoundX := S_(10);
  B.Rounding.RoundY := S_(10);
  B.StateNormal.Border.Style := bboNone;
  B.StateHover.Border.Style := bboNone;
  B.StateClicked.Border.Style := bboNone;
  B.StateNormal.Background.Style := bbsColor;
  B.StateHover.Background.Style := bbsColor;
  B.StateClicked.Background.Style := bbsColor;
  if Accent then B.StateNormal.Background.Color := Theme.AccentSoft else B.StateNormal.Background.Color := Theme.Panel;
  B.StateHover.Background.Color := Theme.Hover;
  B.StateClicked.Background.Color := Theme.Line;
  B.StateNormal.FontEx.Color := c;
  B.StateHover.FontEx.Color := c;
  B.StateClicked.FontEx.Color := c;
  B.StateNormal.FontEx.Name := Theme.SansName;
  B.StateHover.FontEx.Name := Theme.SansName;
  B.StateClicked.FontEx.Name := Theme.SansName;
  B.StateNormal.FontEx.Shadow := False;
  B.StateHover.FontEx.Shadow := False;
  B.StateClicked.FontEx.Shadow := False;
  B.StateNormal.FontEx.Height := S_(15);
  B.StateHover.FontEx.Height := S_(15);
  B.StateClicked.FontEx.Height := S_(15);
  B.Invalidate;
end;

var
  Ini: TIniFile = nil;

function IniFile: TIniFile;
var
  d: string;
begin
  if Ini = nil then
  begin
    if SettingsDir <> '' then d := IncludeTrailingPathDelimiter(SettingsDir) else d := GetAppConfigDir(False);
    ForceDirectories(d);
    if AppName = '' then AppName := ChangeFileExt(ExtractFileName(ParamStr(0)), '');
    Ini := TIniFile.Create(d + AppName + '.ini');
  end;
  Result := Ini;
end;

function GetSetting(const Key, Def: string): string;
begin
  try
    IniFile;
    Result := IniFile.ReadString(AppName, Key, Def);
  except
    Result := Def;
  end;
end;

procedure PutSetting(const Key, Value: string);
begin
  try
    IniFile;
    IniFile.WriteString(AppName, Key, Value);
  except
  end;
end;

finalization
  Ini.Free;
end.
