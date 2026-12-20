unit uHelperDlg;
{$mode objfpc}{$H+}
{ Helpers...: the commands of the helper programs, and the key of each action they offer. }

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, Graphics, LCLType, BCButton, uHelper, uTheme, uFlat;

type
  { '' when the key is fine, else why not }
  TKeyCheck = function(const Combo: string; const Who: string): string of object;

{ Commands: the command lines; Keys: lines 'combo|helper/action'. True when OK was chosen }
function HelperDialog(AOwner: TComponent; Commands, Keys: TStringList; Check: TKeyCheck): Boolean;

implementation

const
  MaxRows = 6;

type
  TDlg = class(TForm)
  private
    FMemo: TMemo;
    FInfo: array of THelperInfo;
    FLabels: array[0..MaxRows - 1] of TLabel;
    FFields: array[0..MaxRows - 1] of TEdit;
    FOwners: array[0..MaxRows - 1] of string;
    FKeys: TStringList;
    FCheck: TKeyCheck;
    FMsg: TLabel;
    procedure CheckClick(Sender: TObject);
    procedure OkClick(Sender: TObject);
    procedure Describe;
  public
    constructor CreateDlg(AOwner: TComponent; ACommands, AKeys: TStringList; ACheck: TKeyCheck);
    procedure Collect(Commands, Keys: TStringList);
  end;

constructor TDlg.CreateDlg(AOwner: TComponent; ACommands, AKeys: TStringList; ACheck: TKeyCheck);
var
  b: TBCButton;
  i: Integer;
begin
  inherited CreateNew(AOwner);
  Scaled := False;
  FCheck := ACheck;
  FKeys := TStringList.Create;
  FKeys.Assign(AKeys);
  Caption := 'Helper Programs';
  BorderStyle := bsDialog;
  Position := poOwnerFormCenter;
  ClientWidth := S_(640);
  ClientHeight := S_(540);
  ThemeDialog(Self);
  FlatLabel(Self, 'Helper programs, one command per line (see docs/HELPERS.md)', S_(20), S_(16));
  FMemo := FlatMemo(Self, S_(20), S_(44), S_(600), S_(96));
  FMemo.Lines.Assign(ACommands);
  b := FlatButton(Self, 'Check', S_(20), S_(150), S_(100), False);
  b.OnClick := @CheckClick;
  FMsg := FlatLabel(Self, '', S_(132), S_(158));
  FMsg.Font.Color := Theme.Muted;
  FlatLabel(Self, 'Keys for the actions they offer, for example Ctrl+Alt+V or Ctrl+Shift+F9 (empty = no key)', S_(20), S_(206));
  for i := 0 to MaxRows - 1 do
  begin
    FLabels[i] := FlatLabel(Self, '', S_(20), S_(244) + i * S_(38));
    FLabels[i].Visible := False;
    FFields[i] := FlatField(Self, S_(420), S_(238) + i * S_(38), S_(200));
    FFields[i].Parent.Visible := False;
  end;
  b := FlatButton(Self, 'OK', S_(424), S_(492), S_(94), True);
  b.OnClick := @OkClick;
  FlatButton(Self, 'Cancel', S_(526), S_(492), S_(94), False, mrCancel);
  Describe;
end;

function FindKey(Keys: TStringList; const Owner: string): string;
var
  i, k: Integer;
begin
  Result := '';
  for i := 0 to Keys.Count - 1 do
  begin
    k := Pos('|', Keys[i]);
    if (k > 0) and (Copy(Keys[i], k + 1, MaxInt) = Owner) then Exit(Copy(Keys[i], 1, k - 1));
  end;
end;

{ asks every helper in the box what it offers and lists the actions }
procedure TDlg.Describe;
var
  i, j, n: Integer;
  info: THelperInfo;
  err, own: string;
  bad: Integer;
begin
  SetLength(FInfo, 0);
  n := 0;
  bad := 0;
  for i := 0 to MaxRows - 1 do
  begin
    FLabels[i].Visible := False;
    FFields[i].Parent.Visible := False;
  end;
  for i := 0 to FMemo.Lines.Count - 1 do
  begin
    if (Trim(FMemo.Lines[i]) = '') or (Trim(FMemo.Lines[i])[1] = '#') then Continue;
    if DescribeHelper(Trim(FMemo.Lines[i]), info, err) then
    begin
      SetLength(FInfo, Length(FInfo) + 1);
      FInfo[High(FInfo)] := info;
      for j := 0 to High(info.Actions) do
        if n < MaxRows then
        begin
          own := info.Name + '/' + info.Actions[j].Id;
          FOwners[n] := own;
          FLabels[n].Caption := info.Name + ':  ' + info.Actions[j].Caption;
          FFields[n].Text := FindKey(FKeys, own);
          if (FFields[n].Text = '') and (info.Actions[j].Key <> '') and (FindKey(FKeys, own) = '') then FFields[n].Hint := 'the helper suggests ' + info.Actions[j].Key;
          FLabels[n].Visible := True;
          FFields[n].Parent.Visible := True;
          Inc(n);
        end;
    end
    else Inc(bad);
  end;
  if bad > 0 then FMsg.Caption := IntToStr(Length(FInfo)) + ' found, ' + IntToStr(bad) + ' could not be used (' + err + ')'
  else FMsg.Caption := IntToStr(Length(FInfo)) + ' helper(s) found';
end;

procedure TDlg.CheckClick(Sender: TObject);
var
  i: Integer;
begin
  { keep what was typed for the actions that are still there }
  FKeys.Clear;
  for i := 0 to MaxRows - 1 do
    if FFields[i].Parent.Visible and (Trim(FFields[i].Text) <> '') then FKeys.Add(Trim(FFields[i].Text) + '|' + FOwners[i]);
  Describe;
end;

procedure TDlg.OkClick(Sender: TObject);
var
  i, j: Integer;
  e: string;
begin
  for i := 0 to MaxRows - 1 do
    if FFields[i].Parent.Visible and (Trim(FFields[i].Text) <> '') then
    begin
      e := FCheck(Trim(FFields[i].Text), FOwners[i]);
      if e = '' then
        for j := 0 to i - 1 do
          if FFields[j].Parent.Visible and SameText(Trim(FFields[j].Text), Trim(FFields[i].Text)) then e := 'used twice';
      if e <> '' then
      begin
        FMsg.Caption := Trim(FFields[i].Text) + ': ' + e;
        FFields[i].SetFocus;
        Exit;
      end;
    end;
  ModalResult := mrOk;
end;

procedure TDlg.Collect(Commands, Keys: TStringList);
var
  i: Integer;
begin
  Commands.Clear;
  for i := 0 to FMemo.Lines.Count - 1 do
    if (Trim(FMemo.Lines[i]) <> '') and (Trim(FMemo.Lines[i])[1] <> '#') then Commands.Add(Trim(FMemo.Lines[i]));
  Keys.Clear;
  for i := 0 to MaxRows - 1 do
    if FFields[i].Parent.Visible and (Trim(FFields[i].Text) <> '') then Keys.Add(Trim(FFields[i].Text) + '|' + FOwners[i]);
end;

function HelperDialog(AOwner: TComponent; Commands, Keys: TStringList; Check: TKeyCheck): Boolean;
var
  d: TDlg;
begin
  d := TDlg.CreateDlg(AOwner, Commands, Keys, Check);
  try
    Result := d.ShowModal = mrOk;
    CloseFlatPopups;
    if Result then d.Collect(Commands, Keys);
  finally
    d.FKeys.Free;
    d.Free;
  end;
end;

end.
