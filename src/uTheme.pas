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
    Red: TColor;             { a warning or an error }
    Mark: TColor;            { the background of a found word }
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
{ the two palettes (SansName 'sans'), for a window that keeps its own TTheme: mkbible's dialogs are given one }
function LightTheme: TTheme;
function DarkTheme: TTheme;
procedure StyleBtn(B: TBCButton; Accent: Boolean);
procedure StyleBtn(B: TBCButton; const Th: TTheme; Accent: Boolean);

{ settings: ~/.config/<program>/<program>.ini, %LOCALAPPDATA%\<program>\<program>.ini; the program is the name of the executable,
  so each program of the family keeps its own file (AppName can be set before the first use).
  A program that keeps its settings elsewhere (mkbible: its own configuration file, shared with its other programs) sets
  SettingsReader and SettingsWriter; GetSetting and PutSetting then use them and no .ini file is made. }
type
  TSettingsReader = function(const Key, Def: string): string;
  TSettingsWriter = procedure(const Key, Value: string);
var
  SettingsReader: TSettingsReader = nil;
  SettingsWriter: TSettingsWriter = nil;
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

function LightTheme: TTheme;
begin
  Result.Bg := RGBToColor($FD, $FC, $F9);
  Result.Panel := RGBToColor($F3, $F1, $EC);
  Result.Text := RGBToColor($26, $26, $2B);
  Result.Muted := RGBToColor($8B, $87, $7E);
  Result.Accent := RGBToColor($3B, $5B, $C9);
  Result.AccentSoft := RGBToColor($E3, $E9, $FB);
  Result.Line := RGBToColor($E4, $E0, $D8);
  Result.Hover := RGBToColor($EA, $E7, $E0);
  Result.Desk := RGBToColor($DD, $DA, $D2);
  Result.Shadow := RGBToColor($8A, $86, $7C);
  Result.Red := RGBToColor($B0, $2A, $2A);
  Result.Mark := RGBToColor($FF, $E8, $8A);
  Result.SansName := 'sans';
end;

function DarkTheme: TTheme;
begin
  Result.Bg := RGBToColor($1B, $1C, $20);
  Result.Panel := RGBToColor($23, $24, $29);
  Result.Text := RGBToColor($DC, $DA, $D3);
  Result.Muted := RGBToColor($86, $85, $80);
  Result.Accent := RGBToColor($8C, $A8, $FF);
  Result.AccentSoft := RGBToColor($2C, $34, $52);
  Result.Line := RGBToColor($33, $34, $3A);
  Result.Hover := RGBToColor($2C, $2D, $33);
  Result.Desk := RGBToColor($2B, $2C, $31);
  Result.Shadow := RGBToColor($0C, $0C, $0E);
  Result.Red := RGBToColor($FF, $8A, $80);
  Result.Mark := RGBToColor($6B, $5A, $10);
  Result.SansName := 'sans';
end;

procedure ApplyThemeColors(ADark: Boolean);
var
  sans: string;
begin
  sans := PickFont(['Lato', 'Segoe UI', 'Cantarell', 'Noto Sans', 'DejaVu Sans', 'Arial'], 'sans');
  Dark := ADark;
  if ADark then Theme := DarkTheme else Theme := LightTheme;
  Theme.SansName := sans;
end;

procedure StyleBtn(B: TBCButton; Accent: Boolean);
begin
  StyleBtn(B, Theme, Accent);
end;

procedure StyleBtn(B: TBCButton; const Th: TTheme; Accent: Boolean);
var
  c: TColor;
begin
  if B.Enabled then c := Th.Text else c := Th.Muted;
  B.Rounding.RoundX := S_(10);
  B.Rounding.RoundY := S_(10);
  B.StateNormal.Border.Style := bboNone;
  B.StateHover.Border.Style := bboNone;
  B.StateClicked.Border.Style := bboNone;
  B.StateNormal.Background.Style := bbsColor;
  B.StateHover.Background.Style := bbsColor;
  B.StateClicked.Background.Style := bbsColor;
  if Accent then B.StateNormal.Background.Color := Th.AccentSoft else B.StateNormal.Background.Color := Th.Panel;
  B.StateHover.Background.Color := Th.Hover;
  B.StateClicked.Background.Color := Th.Line;
  B.StateNormal.FontEx.Color := c;
  B.StateHover.FontEx.Color := c;
  B.StateClicked.FontEx.Color := c;
  B.StateNormal.FontEx.Name := Th.SansName;
  B.StateHover.FontEx.Name := Th.SansName;
  B.StateClicked.FontEx.Name := Th.SansName;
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
  if Assigned(SettingsReader) then Exit(SettingsReader(Key, Def));
  try
    IniFile;
    Result := IniFile.ReadString(AppName, Key, Def);
  except
    Result := Def;
  end;
end;

procedure PutSetting(const Key, Value: string);
begin
  if Assigned(SettingsWriter) then begin SettingsWriter(Key, Value); Exit; end;
  try
    IniFile;
    IniFile.WriteString(AppName, Key, Value);
  except
  end;
end;

finalization
  Ini.Free;
end.
