unit uproxyview;

{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, Controls, Graphics, Types, Math, Windows,
  uutil, ugfx, umodel, ucore, ubaseview;

type
  TProxyView = class(TBaseView)
  private
    FCore: TCoreManager;
    FGroups: TProxyGroupArray;
    FLoaded: Boolean;
    FScroll: Integer;
    FScrollMax: Integer;
    FContentH: Integer;
    FTesting: Boolean;
    FOnNotify: TViewNotifyEvent;
    procedure StartTestNames(Names: TStringList);
    procedure StartGroupTest(AIdx: Integer);
    procedure StartNodeTest(AIdx: Integer; const ANode: string);
    procedure StartAllTests;
  protected
    procedure Paint; override;
    procedure DoRegionClick(Index: Integer); override;
    function DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean; override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure AttachCore(ACore: TCoreManager);
    function Reload(out Err: string): Boolean;
    procedure Clear;
    procedure ApplyDelayResult(const AName: string; ADelay: Integer; AOK: Boolean);
    procedure FinishTesting;
    procedure TestAll;
    property OnNotify: TViewNotifyEvent read FOnNotify write FOnNotify;
  end;

implementation

constructor TProxyView.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FLoaded := False;
  FScroll := 0;
  FScrollMax := 0;
  FContentH := 0;
  FTesting := False;
end;

procedure TProxyView.AttachCore(ACore: TCoreManager);
begin
  FCore := ACore;
end;

function TProxyView.Reload(out Err: string): Boolean;
begin
  Result := False;
  Err := '';
  if FCore = nil then Exit;
  if not FCore.Running then
  begin
    Clear;
    Exit;
  end;
  Result := FCore.FetchProxies(FGroups, Err);
  FLoaded := Result;
  if FScroll > FScrollMax then FScroll := FScrollMax;
  if FScroll < 0 then FScroll := 0;
  Invalidate;
end;

procedure TProxyView.Clear;
begin
  SetLength(FGroups, 0);
  FLoaded := False;
  FScroll := 0;
  FScrollMax := 0;
  FContentH := 0;
  FTesting := False;
  FHoverRegion := -1;
  Invalidate;
end;

procedure TProxyView.ApplyDelayResult(const AName: string; ADelay: Integer; AOK: Boolean);
var
  I, J, D: Integer;
begin
  if AOK then D := ADelay else D := -1;
  for I := 0 to High(FGroups) do
    for J := 0 to High(FGroups[I].Nodes) do
      if FGroups[I].Nodes[J].Name = AName then
        FGroups[I].Nodes[J].Delay := D;
  Invalidate;
end;

procedure TProxyView.FinishTesting;
begin
  if FTesting then
  begin
    FTesting := False;
    Invalidate;
  end;
end;

procedure TProxyView.TestAll;
begin
  if (FCore = nil) or (not FCore.Running) then Exit;
  if FTesting or FCore.DelayTesting then Exit;
  StartAllTests;
end;

procedure TProxyView.StartTestNames(Names: TStringList);
begin
  if (FCore = nil) or (not FCore.Running) then Exit;
  if FTesting or FCore.DelayTesting then Exit;
  if Names.Count = 0 then Exit;
  if FCore.StartDelayTests(Names) then
  begin
    FTesting := True;
    Invalidate;
  end;
end;

procedure TProxyView.StartGroupTest(AIdx: Integer);
var
  L: TStringList;
  J: Integer;
begin
  if (AIdx < 0) or (AIdx > High(FGroups)) then Exit;
  L := TStringList.Create;
  try
    for J := 0 to High(FGroups[AIdx].Nodes) do
      L.Add(FGroups[AIdx].Nodes[J].Name);
    StartTestNames(L);
  finally
    L.Free;
  end;
end;

procedure TProxyView.StartNodeTest(AIdx: Integer; const ANode: string);
var
  L: TStringList;
begin
  L := TStringList.Create;
  try
    L.Add(ANode);
    StartTestNames(L);
  finally
    L.Free;
  end;
end;

procedure TProxyView.StartAllTests;
var
  L: TStringList;
  I, J: Integer;
  Seen: TStringList;
begin
  L := TStringList.Create;
  Seen := TStringList.Create;
  try
    Seen.CaseSensitive := True;
    for I := 0 to High(FGroups) do
      for J := 0 to High(FGroups[I].Nodes) do
        if Seen.IndexOf(FGroups[I].Nodes[J].Name) < 0 then
        begin
          Seen.Add(FGroups[I].Nodes[J].Name);
          L.Add(FGroups[I].Nodes[J].Name);
        end;
    StartTestNames(L);
  finally
    Seen.Free;
    L.Free;
  end;
end;

procedure TProxyView.DoRegionClick(Index: Integer);
var
  R: TViewRegion;
  Err, Msg: string;
  G: TProxyGroup;
  Node: TProxyNode;
begin
  if (FCore = nil) or (Index < 0) or (Index > High(FRegions)) then Exit;
  R := FRegions[Index];
  case R.Action of
    1:
      if not FTesting then StartGroupTest(R.A);
    2:
      begin
        if (R.A < 0) or (R.A > High(FGroups)) then Exit;
        if (R.B < 0) or (R.B > High(FGroups[R.A].Nodes)) then Exit;
        G := FGroups[R.A];
        Node := G.Nodes[R.B];
        if LowerCase(G.Kind) = 'selector' then
        begin
          if not FCore.Running then Exit;
          if FCore.SelectProxy(G.Name, Node.Name, Err) then
          begin
            FGroups[R.A].Now := Node.Name;
            Msg := '已切换「' + CleanDisplayName(G.Name) + '」→ ' + CleanDisplayName(Node.Name);
            if Assigned(FOnNotify) then FOnNotify(Msg, lkSuccess);
            Invalidate;
          end
          else if Assigned(FOnNotify) then
            FOnNotify(Err, lkError);
        end
        else
          StartNodeTest(R.A, Node.Name);
      end;
    3:
      begin
        if (R.A < 0) or (R.A > High(FGroups)) then Exit;
        if (R.B < 0) or (R.B > High(FGroups[R.A].Nodes)) then Exit;
        if not FTesting then StartNodeTest(R.A, FGroups[R.A].Nodes[R.B].Name);
      end;
    10:
      if not FTesting then StartAllTests;
  end;
end;

function TProxyView.DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean;
var
  Step: Integer;
begin
  Result := False;
  if FScrollMax <= 0 then Exit;
  Step := (WheelDelta div 120) * DIP(78);
  if Step = 0 then
  begin
    if WheelDelta > 0 then Step := DIP(40) else Step := -DIP(40);
  end;
  FScroll := ClampInt(FScroll - Step, 0, FScrollMax);
  FHoverRegion := -1;
  Invalidate;
  Result := True;
end;

procedure TProxyView.Paint;
const
  NodeBg = TColor($0022241C); // #1C2434
  GroupGap = 14;
var
  G: TGpGraphics;
  M, W, ToolbarH, ScrollTop, ViewBottom, ViewH: Integer;
  Y, CardX, CardW, Pad, InnerX, InnerW, Gap, Cols, NodeW, NodeH, Rows, GroupH: Integer;
  I, J, K, Col, Row, NX, NY, Idx, NameW, BadgeW, BtnW, BtnH, BtnX, BtnY: Integer;
  PillW, PillH, PillX, PillY, SelTextW, TestW, TestH, TestX, TestY: Integer;
  TotalNodes, GroupCount: Integer;
  Bg, Fg, Border, KindCol: TColor;
  IsHover, IsSelected, IsCurrent: Boolean;
  R: TRect;
  NameTxt, KindTxt, NowTxt, Summary, HelperText, BtnText: string;
  Del: Integer;
  TestR: TRect;
  G2: TGpGraphics;
  TestBtnHover: Boolean;
  TestBtnX: Integer;
  ColsByWidth, NameDrawW: Integer;
  X, LimitRight: Integer;

  procedure DrawMiniButton(const AX, AY, AW, AH: Integer; const ACaption: string; AGlyph: string;
    AAccent: TColor; ASoft: TColor; AHovered, ADisabled: Boolean);
  var
    GG: TGpGraphics;
    FgB, BgB: TColor;
    IW, TX, TWW, G2W: Integer;
  begin
    if ADisabled then
    begin
      BgB := COL_SURFACE2;
      FgB := COL_MUTED;
    end
    else if AHovered then
    begin
      BgB := AAccent;
      FgB := COL_BG_DEEP;
    end
    else
    begin
      BgB := ASoft;
      FgB := AAccent;
    end;
    GG := GfxBegin(Canvas);
    if GG <> nil then
    begin
      FillRoundRect(GG, AX, AY, AW, AH, DIP(9), BgB);
      if not AHovered and not ADisabled then
        DrawRoundRect(GG, AX, AY, AW - 1, AH - 1, DIP(9), 1, AAccent, 70);
      GfxEnd(GG);
    end;
    SetIconFont(Canvas, 8, FgB);
    G2W := Canvas.TextWidth(AGlyph);
    SetCanvasFont(Canvas, 9, True, FgB);
    TWW := Canvas.TextWidth(ACaption);
    IW := G2W + DIP(5) + TWW;
    TX := AX + (AW - IW) div 2;
    DrawIconAt(Canvas, TX, AY, G2W + DIP(3), AH, AGlyph, 8, FgB, taLeftJustify);
    DrawTextEx(Canvas, TX + G2W + DIP(5), AY, TWW + DIP(3), AH, ACaption, taLeftJustify, tlCenter, False);
  end;

begin
  Canvas.Brush.Color := COL_BG;
  Canvas.FillRect(ClientRect);
  ClearRegions;
  if FCore = nil then Exit;

  M := DIP(28);
  W := Width - 2 * M;
  if W < DIP(300) then Exit;
  ToolbarH := DIP(44);
  ScrollTop := ToolbarH + DIP(14);
  ViewBottom := Height - DIP(10);
  ViewH := ViewBottom - ScrollTop;
  if ViewH < DIP(80) then ViewH := DIP(80);

  GroupCount := Length(FGroups);
  TotalNodes := 0;
  for I := 0 to High(FGroups) do
    Inc(TotalNodes, Length(FGroups[I].Nodes));

  if (not FLoaded) or (GroupCount = 0) then
  begin
    // empty / not running state
    Y := ScrollTop + (ViewH div 2) - DIP(72);
    G := GfxBegin(Canvas);
    if G <> nil then
    begin
      FillCircle(G, Width div 2, Y + DIP(36), DIP(36), COL_SURFACE);
      DrawCircle(G, Width div 2, Y + DIP(36), DIP(36), COL_BORDER, 200, 1);
      GfxEnd(G);
    end;
    DrawIconAt(Canvas, Width div 2 - DIP(20), Y + DIP(16), DIP(40), DIP(40), GLYPH_GLOBE, 20, COL_ACCENT_TEXT);
    if not FCore.Running then
    begin
      DrawTextAt(Canvas, 0, Y + DIP(86), Width, DIP(28), '核心未运行', 13, True, COL_TEXT, taCenter);
      DrawTextAt(Canvas, 0, Y + DIP(116), Width, DIP(24), '启动核心后，这里会显示代理组与节点', 9, False, COL_SUBTEXT, taCenter);
    end
    else if not FLoaded then
    begin
      DrawTextAt(Canvas, 0, Y + DIP(86), Width, DIP(28), '代理数据加载失败', 13, True, COL_TEXT, taCenter);
      DrawTextAt(Canvas, 0, Y + DIP(116), Width, DIP(24), '请检查核心状态，或前往「日志」页查看详细信息', 9, False, COL_SUBTEXT, taCenter);
    end
    else
    begin
      DrawTextAt(Canvas, 0, Y + DIP(86), Width, DIP(28), '当前配置没有代理组', 13, True, COL_TEXT, taCenter);
      DrawTextAt(Canvas, 0, Y + DIP(116), Width, DIP(24), '请在订阅配置中添加 proxy-groups 后重试', 9, False, COL_SUBTEXT, taCenter);
    end;
    FContentH := 0;
    FScrollMax := 0;
    FScroll := 0;
  end
  else
  begin
    // Draw cards first; the fixed toolbar is painted afterwards on top.
    Y := ScrollTop - FScroll;
    CardX := M;
    CardW := W - DIP(10);
    Pad := DIP(18);
    InnerX := CardX + Pad;
    InnerW := CardW - 2 * Pad;
    Gap := DIP(10);
    NodeH := DIP(58);

    for I := 0 to High(FGroups) do
    begin
      if InnerW >= DIP(690) then Cols := 3
      else if InnerW >= DIP(440) then Cols := 2
      else Cols := 1;
      NodeW := (InnerW - (Cols - 1) * Gap) div Cols;
      if Length(FGroups[I].Nodes) = 0 then Rows := 0
      else Rows := (Length(FGroups[I].Nodes) + Cols - 1) div Cols;
      GroupH := Pad + DIP(30) + DIP(12) + Rows * NodeH + Max(0, Rows - 1) * Gap + Pad;
      if Rows = 0 then Inc(GroupH, DIP(30));

      if (Y + GroupH >= ScrollTop - DIP(4)) and (Y <= ViewBottom + DIP(4)) then
      begin
        // card background
        G := GfxBegin(Canvas);
        if G <> nil then
        begin
          FillRoundRect(G, CardX, Y, CardW, GroupH, DIP(16), COL_SURFACE);
          DrawRoundRect(G, CardX, Y, CardW - 1, GroupH - 1, DIP(16), 1, COL_BORDER_SOFT);
          GfxEnd(G);
        end;

        // ---- group header ----
        BtnW := DIP(68);
        BtnH := DIP(30);
        TestX := InnerX + InnerW - BtnW;
        TestY := Y + Pad - DIP(1);
        TestR.Left := TestX;
        TestR.Top := TestY;
        TestR.Right := TestX + BtnW;
        TestR.Bottom := TestY + BtnH;
        Idx := Length(FRegions);
        AddRegion(TestX, TestY, TestX + BtnW, TestY + BtnH, 1, I, 0);
        TestBtnHover := (not FTesting) and (FHoverRegion = Idx);

        PillW := DIP(68);
        PillH := DIP(24);
        PillX := TestX - DIP(8) - PillW;
        PillY := Y + Pad + DIP(2);
        Del := 0;
        for J := 0 to High(FGroups[I].Nodes) do
          if FGroups[I].Nodes[J].Name = FGroups[I].Now then
          begin
            Del := FGroups[I].Nodes[J].Delay;
            Break;
          end;
        // selected text zone
        SelTextW := DIP(200);
        if PillX - DIP(8) - SelTextW < InnerX + DIP(120) then SelTextW := 0;
        NowTxt := '当前：' + CleanDisplayName(FGroups[I].Now);

        // If the right side zones collide, hide the "current" text.
        if PillX - DIP(8) - SelTextW < InnerX + DIP(240) then
          SelTextW := 0;
        LimitRight := PillX - DIP(8);
        if SelTextW > 0 then LimitRight := LimitRight - SelTextW - DIP(10);
        // name + type badge (reserve room for the badge)
        NameW := LimitRight - InnerX - DIP(98);
        if NameW > DIP(380) then NameW := DIP(380);
        if NameW < DIP(80) then NameW := DIP(80);

        NameTxt := CleanDisplayName(FGroups[I].Name);
        DrawTextAt(Canvas, InnerX, Y + Pad - DIP(2), NameW, DIP(30), NameTxt, 12, True, COL_TEXT, taLeftJustify, UiFontName, tlCenter, True);
        // badge sits right after the measured group name
        SetCanvasFont(Canvas, 12, True, COL_TEXT);
        NameDrawW := Canvas.TextWidth(NameTxt);
        if NameDrawW > NameW then NameDrawW := NameW;
        Canvas.Font.Name := UiFontName;
        Canvas.Font.Size := 8;
        Canvas.Font.Style := [fsBold];
        KindTxt := GroupKindLabel(FGroups[I].Kind);
        BadgeW := Canvas.TextWidth(KindTxt) + DIP(18);
        if BadgeW < DIP(54) then BadgeW := DIP(54);
        if BadgeW > DIP(92) then BadgeW := DIP(92);
        X := InnerX + NameDrawW + DIP(10);
        if X + BadgeW <= LimitRight then
        begin
          G := GfxBegin(Canvas);
          if G <> nil then
            FillRoundRect(G, X, Y + Pad + DIP(4), BadgeW, DIP(22), DIP(11), COL_SURFACE2);
          GfxEnd(G);
          DrawTextAt(Canvas, X, Y + Pad + DIP(4), BadgeW, DIP(22), KindTxt, 8, True, COL_SUBTEXT, taCenter);
        end;

        if SelTextW > 0 then
          DrawTextAt(Canvas, PillX - DIP(8) - SelTextW, Y + Pad, SelTextW, DIP(30), NowTxt, 9, False,
            COL_SUBTEXT, taRightJustify, UiFontName, tlCenter, True);

        // current delay pill
        G := GfxBegin(Canvas);
        if G <> nil then
        begin
          FillRoundRect(G, PillX, PillY, PillW, PillH, PillH div 2, DelaySoftColor(Del));
          GfxEnd(G);
        end;
        DrawTextAt(Canvas, PillX, PillY, PillW, PillH, DelayText(Del), 8, True, DelayColor(Del), taCenter);

        // test button
        DrawMiniButton(TestX, TestY, BtnW, BtnH, '测速', GLYPH_REFRESH, COL_ACCENT_TEXT, COL_ACCENT_SOFT,
          TestBtnHover, FTesting);

        // ---- nodes ----
        if Rows = 0 then
        begin
          DrawTextAt(Canvas, InnerX, Y + Pad + DIP(36), InnerW, DIP(26), '该代理组暂无可用节点', 9, False, COL_MUTED);
        end
        else
        begin
          for J := 0 to High(FGroups[I].Nodes) do
          begin
            Col := J mod Cols;
            Row := J div Cols;
            NX := InnerX + Col * (NodeW + Gap);
            NY := Y + Pad + DIP(30) + DIP(12) + Row * (NodeH + Gap);
            IsSelected := FGroups[I].Nodes[J].Name = FGroups[I].Now;

            // node card region
            Idx := Length(FRegions);
            AddRegion(NX, NY, NX + NodeW, NY + NodeH, 2, I, J);
            IsHover := FHoverRegion = Idx;

            G := GfxBegin(Canvas);
            if G <> nil then
            begin
              if IsSelected then
              begin
                Bg := COL_ACCENT_SOFT;
                Border := COL_ACCENT;
                FillRoundRect(G, NX, NY, NodeW, NodeH, DIP(11), Bg);
                DrawRoundRect(G, NX, NY, NodeW - 1, NodeH - 1, DIP(11), 1, Border, 190);
                FillCircle(G, NX + DIP(18), NY + NodeH div 2, DIP(9), COL_ACCENT);
              end
              else
              begin
                if IsHover then Bg := COL_CARD_HOVER else Bg := NodeBg;
                FillRoundRect(G, NX, NY, NodeW, NodeH, DIP(11), Bg);
                if IsHover then Border := COL_BORDER else Border := COL_BORDER_SOFT;
                DrawRoundRect(G, NX, NY, NodeW - 1, NodeH - 1, DIP(11), 1, Border);
                DrawCircle(G, NX + DIP(18), NY + NodeH div 2, DIP(8), COL_BORDER, 255, 2);
                if IsHover then
                  FillCircle(G, NX + DIP(18), NY + NodeH div 2, DIP(3), COL_ACCENT_TEXT);
              end;
              GfxEnd(G);
            end;
            if IsSelected then
              DrawIconAt(Canvas, NX + DIP(18) - DIP(8), NY + NodeH div 2 - DIP(8), DIP(16), DIP(16), GLYPH_CHECK, 8, COL_WHITE, taCenter);

            PillW := DIP(64);
            PillH := DIP(22);
            PillX := NX + NodeW - DIP(10) - PillW;
            PillY := NY + (NodeH - PillH) div 2;
            Del := FGroups[I].Nodes[J].Delay;

            DrawTextAt(Canvas, NX + DIP(36), NY + DIP(8), PillX - DIP(8) - (NX + DIP(36)), DIP(24),
              CleanDisplayName(FGroups[I].Nodes[J].Name), 10, IsSelected, COL_TEXT, taLeftJustify, UiFontName, tlCenter, True);
            KindCol := KindColor(FGroups[I].Nodes[J].Kind);
            KindTxt := NodeKindLabel(FGroups[I].Nodes[J].Kind);
            DrawTextAt(Canvas, NX + DIP(36), NY + DIP(32), PillX - DIP(8) - (NX + DIP(36)), DIP(18),
              KindTxt, 8, True, KindCol);

            G := GfxBegin(Canvas);
            if G <> nil then
            begin
              FillRoundRect(G, PillX, PillY, PillW, PillH, PillH div 2, DelaySoftColor(Del));
              GfxEnd(G);
            end;
            DrawTextAt(Canvas, PillX, PillY, PillW, PillH, DelayText(Del), 8, True, DelayColor(Del), taCenter);

            // delay pill click = test just this node (added after node region, so it takes priority)
            AddRegion(PillX - DIP(2), PillY - DIP(2), PillX + PillW + DIP(2), PillY + PillH + DIP(2), 3, I, J);
          end;
        end;
      end;
      Inc(Y, GroupH + DIP(GroupGap));
    end;

    FContentH := (Y - (ScrollTop - FScroll)) + DIP(10);
    FScrollMax := FContentH - ViewH;
    if FScrollMax < 0 then FScrollMax := 0;
    if FScroll > FScrollMax then
    begin
      FScroll := FScrollMax;
      Invalidate;
    end;

    // scrollbar
    G := GfxBegin(Canvas);
    if G <> nil then
    begin
      DrawScrollbar(G, Width - DIP(11), ScrollTop, ViewH, FContentH, ViewH, FScroll);
      GfxEnd(G);
    end;

    // ---- fixed toolbar overlay ----
    Canvas.Brush.Color := COL_BG;
    R.Left := M - DIP(4);
    R.Top := 0;
    R.Right := Width;
    R.Bottom := ScrollTop - DIP(4);
    Canvas.FillRect(R);

    Summary := Format('共 %d 个代理组 · %d 个节点', [GroupCount, TotalNodes]);
    DrawTextAt(Canvas, M, DIP(6), DIP(240), ToolbarH - DIP(6), Summary, 10, True, COL_TEXT);
    Canvas.Font.Name := UiFontName;
    Canvas.Font.Size := 10;
    Canvas.Font.Style := [fsBold];
    I := Canvas.TextWidth(Summary);
    HelperText := '点击卡片切换节点 · 点击延迟标签单独测速';
    DrawTextAt(Canvas, M + I + DIP(14), DIP(6), W - I - DIP(150), ToolbarH - DIP(6), HelperText, 9, False, COL_MUTED);

    BtnW := DIP(112);
    BtnH := DIP(36);
    BtnX := M + W - BtnW;
    BtnY := DIP(5);
    Idx := Length(FRegions);
    if FCore.Running then
      AddRegion(BtnX, BtnY, BtnX + BtnW, BtnY + BtnH, 10, 0, 0);
    TestBtnHover := (not FTesting) and (Idx = FHoverRegion) and FCore.Running;
    if FTesting then BtnText := '测速中…' else BtnText := '测速全部';
    G := GfxBegin(Canvas);
    if G <> nil then
    begin
      if (not FCore.Running) then
      begin
        Bg := COL_SURFACE;
        Fg := COL_MUTED;
      end
      else if FTesting then
      begin
        Bg := COL_SURFACE2;
        Fg := COL_SUBTEXT;
      end
      else if TestBtnHover then
      begin
        Bg := COL_ACCENT;
        Fg := COL_WHITE;
      end
      else
      begin
        Bg := COL_ACCENT_SOFT;
        Fg := COL_ACCENT_TEXT;
      end;
      FillRoundRect(G, BtnX, BtnY, BtnW, BtnH, DIP(10), Bg);
      if not TestBtnHover and FCore.Running then
        DrawRoundRect(G, BtnX, BtnY, BtnW - 1, BtnH - 1, DIP(10), 1, COL_ACCENT, 90);
      GfxEnd(G);
    end;
    DrawTextAt(Canvas, BtnX, BtnY, BtnW, BtnH, BtnText, 10, True, Fg, taCenter);
  end;

  ValidateHover;
end;

end.
