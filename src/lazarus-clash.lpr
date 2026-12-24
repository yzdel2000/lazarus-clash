program LazarusClash;

{$mode objfpc}{$H+}
{$codepage utf8}

uses
  {$IFDEF UNIX}{$IFDEF UseCThreads}
  cthreads,
  {$ENDIF}{$ENDIF}
  Interfaces, Forms, Windows, SysUtils,
  uutil, ugfx, umain;

{$R *.res}
{$R appicon.res}

function SetProcessDPIAware: BOOL; stdcall; external 'user32.dll' name 'SetProcessDPIAware';
function CreateMutexW(lpMutexAttributes: Pointer; bInitialOwner: BOOL; lpName: PWideChar): THandle; stdcall;
  external 'kernel32.dll' name 'CreateMutexW';
function MessageBoxW(hWnd: HWND; lpText, lpCaption: PWideChar; uType: UINT): Integer; stdcall;
  external 'user32.dll' name 'MessageBoxW';

var
  MainForm: TMainForm;
  Mutex: THandle;
  Msg: WideString;

begin
  SetProcessDPIAware;
  Mutex := CreateMutexW(nil, True, PWideChar('Local\lazarus-clash_SingleInstance'));
  if (Mutex <> 0) and (GetLastError = 183) then
  begin
    Msg := UTF8Decode('lazarus-clash 已经在运行中。');
    MessageBoxW(0, PWideChar(Msg), PWideChar('lazarus-clash'), $00000040);
    Halt(0);
  end;

  Application.Initialize;
  Application.Title := APP_NAME;
  InitUiScale;
  GfxStartup;
  Application.CreateForm(TMainForm, MainForm);
  Application.Run;
  GfxShutdown;
end.
