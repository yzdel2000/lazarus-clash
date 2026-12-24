unit ulogview;

{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, Controls, Graphics, StdCtrls, ExtCtrls, Types, Windows, LCLType,
  uutil, ugfx, umodel, ucontrols;

type
  TLogsView = class(TPanel)
  private
    FMemo: TMemo;
    FBtnPause: TFlatButton;
    FBtnClear: TFlatButton;
    FPaused: Boolean;
    FPending: array of TLogLine;
    procedure DoResize(Sender: TObject);
    procedure DoPaint(Sender: TObject);
    procedure BtnPauseClick(Sender: TObject);
    procedure BtnClearClick(Sender: TObject);
    procedure AddLine(const L: TLogLine);
    procedure ScrollToEnd;
    procedure UpdatePauseButton;
    procedure FlushPending;
  public
    constructor Create(AOwner: TComponent); override;
    procedure AppendLog(const L: TLogLine);
    procedure ClearAll;
  end;

implementation

const
  EM_SCROLLCARET_MSG = $00B7;
  MaxMemoLines = 2500;

constructor TLogsView.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  Color := COL_BG;
  BevelOuter := bvNone;
  BorderStyle := bsNone;
  DoubleBuffered := True;
  FPaused := False;
  SetLength(FPending, 0);
  OnPaint := @DoPaint;
  OnResize := @DoResize;

  FMemo := TMemo.Create(Self);
  FMemo.Parent := Self;
  FMemo.Color := COL_EDITOR;
  FMemo.Font.Name := MONO_FONT;
  FMemo.Font.Size := 10;
  FMemo.Font.Color := COL_TEXT;
  FMemo.BorderStyle := bsNone;
  FMemo.ReadOnly := True;
  FMemo.ScrollBars := ssAutoVertical;
  FMemo.WordWrap := False;
  FMemo.WantTabs := False;
  FMemo.Anchors := [];

  FBtnPause := TFlatButton.Create(Self);
  FBtnPause.Parent := Self;
  FBtnPause.Width := DIP(110);
  FBtnPause.Height := DIP(34);
  FBtnPause.Caption := '暂停滚动';
  FBtnPause.Glyph := GLYPH_PAUSE;
  FBtnPause.Style := bsSecondary;
  FBtnPause.OnClick := @BtnPauseClick;

  FBtnClear := TFlatButton.Create(Self);
  FBtnClear.Parent := Self;
  FBtnClear.Width := DIP(104);
  FBtnClear.Height := DIP(34);
  FBtnClear.Caption := '清空日志';
  FBtnClear.Glyph := GLYPH_DELETE;
  FBtnClear.Style := bsSecondary;
  FBtnClear.OnClick := @BtnClearClick;

  DoResize(Self);
end;

procedure TLogsView.DoResize(Sender: TObject);
var
  TopPad, Side: Integer;
begin
  if (FMemo = nil) or (FBtnClear = nil) then Exit;
  Side := DIP(24);
  TopPad := DIP(58);
  FMemo.SetBounds(Side, TopPad, Max(DIP(100), ClientWidth - 2 * Side), Max(DIP(80), ClientHeight - TopPad - DIP(18)));
  FBtnPause.Left := ClientWidth - Side - FBtnPause.Width;
  FBtnPause.Top := DIP(11);
  FBtnClear.Left := FBtnPause.Left - DIP(10) - FBtnClear.Width;
  FBtnClear.Top := DIP(11);
  Invalidate;
end;

procedure TLogsView.DoPaint(Sender: TObject);
var
  G: TGpGraphics;
begin
  DrawTextAt(Canvas, DIP(26), DIP(8), ClientWidth - DIP(280), DIP(26), '运行日志', 11, True, COL_TEXT);
  DrawTextAt(Canvas, DIP(26), DIP(32), ClientWidth - DIP(280), DIP(20),
    '实时显示 Concord 核心输出与客户端事件 · 最多保留 2500 行', 8, False, COL_MUTED);
  G := GfxBegin(Canvas);
  if G <> nil then
  begin
    DrawRoundRect(G, FMemo.Left - 2, FMemo.Top - 2, FMemo.Width + 3, FMemo.Height + 3, DIP(8), 1, COL_BORDER);
    GfxEnd(G);
  end;
end;

procedure TLogsView.ScrollToEnd;
begin
  if not HandleAllocated then Exit;
  FMemo.SelStart := FMemo.GetTextLen;
  FMemo.SelLength := 0;
  FMemo.Perform(EM_SCROLLCARET_MSG, 0, 0);
end;

procedure TLogsView.AddLine(const L: TLogLine);
var
  TagStr, S: string;
  I: Integer;
begin
  if L.Kind = lkCore then
    S := CleanDisplayName(L.Text)
  else
  begin
    case L.Kind of
      lkSuccess: TagStr := ' OK  ';
      lkWarn: TagStr := 'WARN ';
      lkError: TagStr := 'ERROR';
    else
      TagStr := 'INFO ';
    end;
    S := Format('[%s] %s  %s', [FormatDateTime('hh:nn:ss', L.Time), TagStr, L.Text]);
  end;

  FMemo.Lines.BeginUpdate;
  try
    FMemo.Lines.Add(S);
    if FMemo.Lines.Count > MaxMemoLines then
      for I := 1 to 500 do
        FMemo.Lines.Delete(0);
  finally
    FMemo.Lines.EndUpdate;
  end;
  ScrollToEnd;
end;

procedure TLogsView.AppendLog(const L: TLogLine);
var
  N: Integer;
begin
  if FPaused then
  begin
    N := Length(FPending);
    if N >= 3000 then
    begin
      FPending := Copy(FPending, 1000, N - 1000);
      N := Length(FPending);
    end;
    SetLength(FPending, N + 1);
    FPending[N] := L;
    Exit;
  end;
  AddLine(L);
end;

procedure TLogsView.FlushPending;
var
  I: Integer;
begin
  if Length(FPending) = 0 then Exit;
  FMemo.Lines.BeginUpdate;
  try
    for I := 0 to High(FPending) do
    begin
      // Add directly without per-line scroll for speed
      if FPending[I].Kind = lkCore then
        FMemo.Lines.Add(CleanDisplayName(FPending[I].Text))
      else
        FMemo.Lines.Add(Format('[%s] %s  %s',
          [FormatDateTime('hh:nn:ss', FPending[I].Time),
           BoolToStr(FPending[I].Kind = lkSuccess, ' OK  ',
             BoolToStr(FPending[I].Kind = lkWarn, 'WARN ',
               BoolToStr(FPending[I].Kind = lkError, 'ERROR', 'INFO '))),
           FPending[I].Text]));
    end;
    while FMemo.Lines.Count > MaxMemoLines do
      FMemo.Lines.Delete(0);
  finally
    FMemo.Lines.EndUpdate;
  end;
  SetLength(FPending, 0);
  ScrollToEnd;
end;

procedure TLogsView.UpdatePauseButton;
begin
  if FPaused then
  begin
    FBtnPause.Caption := '继续滚动';
    FBtnPause.Glyph := GLYPH_PLAY;
    FBtnPause.Style := bsSoftAccent;
  end
  else
  begin
    FBtnPause.Caption := '暂停滚动';
    FBtnPause.Glyph := GLYPH_PAUSE;
    FBtnPause.Style := bsSecondary;
  end;
end;

procedure TLogsView.BtnPauseClick(Sender: TObject);
begin
  FPaused := not FPaused;
  UpdatePauseButton;
  if not FPaused then FlushPending;
end;

procedure TLogsView.BtnClearClick(Sender: TObject);
begin
  ClearAll;
end;

procedure TLogsView.ClearAll;
begin
  SetLength(FPending, 0);
  FMemo.Lines.BeginUpdate;
  try
    FMemo.Lines.Clear;
  finally
    FMemo.Lines.EndUpdate;
  end;
end;

end.
