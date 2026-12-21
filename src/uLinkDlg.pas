unit uLinkDlg;
{$mode objfpc}{$H+}
{ The hyperlink dialog: the address, and the text of a new link when no text is selected. }

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, LCLType, uTheme, uFlat;

type
  TLinkResult = (lrCancel, lrOk, lrRemove);

{ URL and Text are UTF-8. AskText: a new link has no selected text to put it on, so it needs text of its own.
  CanRemove: there is a link to take away. }
function LinkDialog(Owner: TComponent; var URL, Text: string; AskText, CanRemove: Boolean): TLinkResult;

{ what a person typed as an address, made into one: mail addresses get mailto:, bare host names http:// }
function NormalizeUrl(const s: string): string;

implementation

type
  TEnterKey = class
    procedure KeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
  end;

{ Enter in either field confirms the dialog }
procedure TEnterKey.KeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if Key = VK_RETURN then
  begin
    (GetParentForm(Sender as TControl)).ModalResult := mrOk;
    Key := 0;
  end;
end;

var
  EnterKey: TEnterKey;

function NormalizeUrl(const s: string): string;
begin
  Result := Trim(s);
  if (Result = '') or (Result[1] = '#') or (Pos(':', Result) > 0) then Exit;
  if Pos('@', Result) > 0 then Result := 'mailto:' + Result
  else Result := 'http://' + Result;
end;

function LinkDialog(Owner: TComponent; var URL, Text: string; AskText, CanRemove: Boolean): TLinkResult;
var
  f: TForm;
  eUrl, eText: TEdit;
  y: Integer;
begin
  Result := lrCancel;
  f := TForm.CreateNew(Owner);
  try
    f.Scaled := False;
    f.Caption := 'Link';
    f.BorderStyle := bsDialog;
    f.Position := poOwnerFormCenter;
    f.ClientWidth := S_(460);
    ThemeDialog(f);
    y := 20;
    eText := nil;
    if AskText then
    begin
      FlatLabel(f, 'Text', S_(20), S_(y + 6));
      eText := FlatField(f, S_(110), S_(y), S_(330));
      eText.Text := Text;
      eText.OnKeyDown := @EnterKey.KeyDown;
      Inc(y, 52);
    end;
    FlatLabel(f, 'Address', S_(20), S_(y + 6));
    eUrl := FlatField(f, S_(110), S_(y), S_(330));
    eUrl.Text := URL;
    eUrl.OnKeyDown := @EnterKey.KeyDown;
    Inc(y, 56);
    f.ClientHeight := S_(y + 40);
    FlatButton(f, 'OK', S_(260), S_(y), S_(86), True, mrOk);
    FlatButton(f, 'Cancel', S_(354), S_(y), S_(86), False, mrCancel);
    if CanRemove then FlatButton(f, 'Remove link', S_(20), S_(y), S_(110), False, mrAbort);
    if AskText then f.ActiveControl := eText else f.ActiveControl := eUrl;
    case f.ShowModal of
      mrOk:
        begin
          CloseFlatPopups;
          URL := NormalizeUrl(eUrl.Text);
          if eText <> nil then Text := eText.Text;
          if URL = '' then
          begin
            if CanRemove then Result := lrRemove;
          end
          else if AskText and (Trim(Text) = '') then
          begin
            { a link without text shows its address }
            Text := URL;
            Result := lrOk;
          end
          else Result := lrOk;
        end;
      mrAbort:
        begin
          CloseFlatPopups;
          Result := lrRemove;
        end;
    end;
  finally
    f.Free;
  end;
end;

initialization
  EnterKey := TEnterKey.Create;
finalization
  EnterKey.Free;
end.
