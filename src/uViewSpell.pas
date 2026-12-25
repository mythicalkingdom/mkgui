unit uViewSpell;
{$mode objfpc}{$H+}
{ The way the rich text view (uRichView) asks for spell checking, without knowing how it is done: the program that has a
  spell checker (mkwrite, with Hunspell) sets these procedures at start; a program that has none leaves them nil and the
  view checks nothing. }

interface

uses
  Classes;

type
  TViewSpellRange = record
    First, Last: Integer;        { 1-based offsets in the text: the word is First..Last }
  end;
  TViewSpellRanges = array of TViewSpellRange;

  TViewSpellLanguage = function: string;       { the dictionary in use, '' = none }
  TViewSpellRangesProc = procedure(const Text: UnicodeString; out R: TViewSpellRanges);   { the misspelled words of a text }
  TViewSpellSuggestProc = procedure(const Word: UnicodeString; Max: Integer; Items: TStrings);    { UTF-8 }
  TViewSpellWordProc = procedure(const Word: UnicodeString);

var
  ViewSpellLanguage: TViewSpellLanguage = nil;
  ViewSpellRanges: TViewSpellRangesProc = nil;
  ViewSpellSuggest: TViewSpellSuggestProc = nil;
  ViewSpellAdd: TViewSpellWordProc = nil;        { to the personal dictionary }
  ViewSpellIgnore: TViewSpellWordProc = nil;     { until the program ends }

{ a checker is set and has a dictionary loaded }
function ViewSpellActive: Boolean;

implementation

function ViewSpellActive: Boolean;
begin
  Result := Assigned(ViewSpellLanguage) and Assigned(ViewSpellRanges) and (ViewSpellLanguage() <> '');
end;

end.
