unit uMain;

// PoseCam5 메인 폼. 카메라(MSMF)·비디오 파일을 골라 재생하면서
// MoveNet 포즈를 추정하고 영상 위에 그리며, 초당 처리 성능과 측정 결과를 텍스트로 보여준다.

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Classes, System.Math,
  Vcl.Graphics, Vcl.Controls, Vcl.Forms, Vcl.Dialogs, Vcl.StdCtrls, Vcl.ExtCtrls,
  Vcl.ComCtrls, System.StrUtils, uCamList, uPoseCore, uPoseWorker;

type
  TfrmMain = class(TForm)
    pnlTop: TPanel;
    lblSource: TLabel;
    lblCamera: TLabel;
    lblVideo: TLabel;
    lblRes: TLabel;
    lblRot: TLabel;
    lblModel: TLabel;
    lblSide: TLabel;
    cbSource: TComboBox;
    cbCamera: TComboBox;
    btnRefresh: TButton;
    edtVideo: TEdit;
    btnBrowse: TButton;
    cbRes: TComboBox;
    cbRot: TComboBox;
    cbModel: TComboBox;
    cbSide: TComboBox;
    chkPace: TCheckBox;
    chkLoop: TCheckBox;
    btnStart: TButton;
    btnStop: TButton;
    pnlRight: TPanel;
    memLog: TMemo;
    pnlVideo: TPanel;
    pbVideo: TPaintBox;
    StatusBar1: TStatusBar;
    dlgOpen: TOpenDialog;
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormClose(Sender: TObject; var Action: TCloseAction);
    procedure cbSourceChange(Sender: TObject);
    procedure btnRefreshClick(Sender: TObject);
    procedure btnBrowseClick(Sender: TObject);
    procedure btnStartClick(Sender: TObject);
    procedure btnStopClick(Sender: TObject);
    procedure cbRotChange(Sender: TObject);
    procedure cbSideChange(Sender: TObject);
    procedure chkPaceClick(Sender: TObject);
    procedure pbVideoPaint(Sender: TObject);
    procedure pnlVideoResize(Sender: TObject);
    procedure cbRestartChange(Sender: TObject);
  private
    FBuf: TFrameBuffer;
    FWorker: TPoseWorker;
    FCams: TArray<TCamInfo>;       // 콤보 항목과 같은 순서(가상 카메라 제외)
    FCfg: TWorkerConfig;
    FModelDir: string;
    procedure LoadCameras;
    procedure UpdateUi;
    function Running: Boolean;
    function BuildConfig(out Cfg: TWorkerConfig): Boolean;
    procedure StartWorker;
    procedure StopWorker;
    procedure WorkerFrame;
    procedure WorkerStats(const S: TStatsSnapshot);
    procedure WorkerFinished(const Err: string);
    procedure ShowStats(const S: TStatsSnapshot);
  end;

var
  frmMain: TfrmMain;

implementation

{$R *.dfm}

const
  MODEL_FILES: array[0..1] of string = ('movenet_thunder.onnx', 'movenet_lightning.onnx');
  MODEL_SIZES: array[0..1] of Integer = (256, 192);

function ResSize(Idx: Integer; out W, H: Integer): Boolean;
begin
  Result := True;
  case Idx of
    0: begin W := 1920; H := 1080; end;     // 기본: 영상은 원본 해상도, 포즈 입력만 줄여 쓴다
    1: begin W := 1280; H := 720; end;
    2: begin W := 960; H := 540; end;
    3: begin W := 640; H := 480; end;
  else
    Result := False;
  end;
end;

procedure TfrmMain.FormCreate(Sender: TObject);
begin
  FBuf := TFrameBuffer.Create;
  FModelDir := ExtractFilePath(ParamStr(0)) + 'models\';
  pnlVideo.DoubleBuffered := True;

  cbSource.Items.Text := '카메라' + sLineBreak + '비디오 파일';
  cbSource.ItemIndex := 0;
  cbRes.Items.Text := '1920 x 1080' + sLineBreak + '1280 x 720' + sLineBreak +
    '960 x 540' + sLineBreak + '640 x 480';
  cbRes.ItemIndex := 0;
  cbRot.Items.Text := '회전 없음' + sLineBreak + '시계 90°' + sLineBreak + '반시계 90°' + sLineBreak + '180°';
  cbRot.ItemIndex := ROT_CCW;       // C920 이 옆으로 누워 있어 반시계 90° 가 기본
  cbModel.Items.Text := 'MoveNet Thunder 256 (정확)' + sLineBreak + 'MoveNet Lightning 192 (빠름)';
  cbModel.ItemIndex := 0;
  cbSide.Items.Text := '자동' + sLineBreak + '양쪽' + sLineBreak + '왼쪽만' + sLineBreak + '오른쪽만';
  cbSide.ItemIndex := 0;

  LoadCameras;
  UpdateUi;
  memLog.Lines.Text := '카메라를 고르고 [시작]을 누르세요.' + sLineBreak +
    '가상 카메라는 목록에서 제외됩니다.';
end;

procedure TfrmMain.FormClose(Sender: TObject; var Action: TCloseAction);
begin
  StopWorker;
end;

procedure TfrmMain.FormDestroy(Sender: TObject);
begin
  StopWorker;
  FBuf.Free;
end;

procedure TfrmMain.LoadCameras;
var
  All: TArray<TCamInfo>;
  C: TCamInfo;
  List: TArray<TCamInfo>;
  I, Pick: Integer;
begin
  All := EnumMsmfCameras;
  SetLength(List, 0);
  for C in All do
    if not C.IsVirtual then
    begin
      SetLength(List, Length(List) + 1);
      List[High(List)] := C;
    end;
  FCams := List;

  cbCamera.Items.BeginUpdate;
  try
    cbCamera.Items.Clear;
    Pick := 0;
    for I := 0 to High(FCams) do
    begin
      cbCamera.Items.Add(Format('%d: %s', [FCams[I].Index, FCams[I].Name]));
      if Pos('c920', LowerCase(FCams[I].Name)) > 0 then
        Pick := I;          // C920 을 기본으로 고른다
    end;
  finally
    cbCamera.Items.EndUpdate;
  end;
  if cbCamera.Items.Count > 0 then
    cbCamera.ItemIndex := Pick;
end;

function TfrmMain.Running: Boolean;
begin
  Result := FWorker <> nil;
end;

procedure TfrmMain.UpdateUi;
var
  IsCam, IsRun: Boolean;
begin
  IsCam := cbSource.ItemIndex = 0;
  IsRun := Running;
  cbCamera.Enabled := IsCam and not IsRun;
  btnRefresh.Enabled := IsCam and not IsRun;
  cbRes.Enabled := IsCam and not IsRun;
  edtVideo.Enabled := (not IsCam) and not IsRun;
  btnBrowse.Enabled := (not IsCam) and not IsRun;
  cbSource.Enabled := not IsRun;
  cbModel.Enabled := not IsRun;
  chkPace.Enabled := not IsCam;
  chkLoop.Enabled := not IsCam;
  btnStart.Enabled := not IsRun;
  btnStop.Enabled := IsRun;
end;

procedure TfrmMain.cbSourceChange(Sender: TObject);
begin
  UpdateUi;
end;

procedure TfrmMain.btnRefreshClick(Sender: TObject);
begin
  LoadCameras;
end;

procedure TfrmMain.btnBrowseClick(Sender: TObject);
begin
  if dlgOpen.Execute then
    edtVideo.Text := dlgOpen.FileName;
end;

function TfrmMain.BuildConfig(out Cfg: TWorkerConfig): Boolean;
var
  W, H: Integer;
begin
  Result := False;
  Cfg := Default(TWorkerConfig);
  if cbSource.ItemIndex = 0 then
  begin
    if (cbCamera.ItemIndex < 0) or (cbCamera.ItemIndex > High(FCams)) then
    begin
      ShowMessage('사용할 수 있는 카메라가 없습니다. [새로고침]을 눌러 보세요.');
      Exit;
    end;
    Cfg.Kind := skCamera;
    Cfg.CamIndex := FCams[cbCamera.ItemIndex].Index;
    Cfg.CamName := FCams[cbCamera.ItemIndex].Name;
    if not ResSize(cbRes.ItemIndex, W, H) then
    begin
      W := 1920;
      H := 1080;
    end;
    Cfg.ReqW := W;
    Cfg.ReqH := H;
  end
  else
  begin
    if not FileExists(edtVideo.Text) then
    begin
      ShowMessage('비디오 파일을 선택하세요.');
      Exit;
    end;
    Cfg.Kind := skVideo;
    Cfg.VideoFile := edtVideo.Text;
  end;
  Cfg.ModelPath := FModelDir + MODEL_FILES[Max(0, cbModel.ItemIndex)];
  Cfg.ModelSize := MODEL_SIZES[Max(0, cbModel.ItemIndex)];
  if not FileExists(Cfg.ModelPath) then
  begin
    ShowMessage('모델 파일이 없습니다:' + sLineBreak + Cfg.ModelPath);
    Exit;
  end;
  Result := True;
end;

procedure TfrmMain.StartWorker;
begin
  if Running then
    Exit;
  if not BuildConfig(FCfg) then
    Exit;
  FBuf.Clear;
  FWorker := TPoseWorker.Create(FCfg, FBuf);
  FWorker.RotMode := cbRot.ItemIndex;
  FWorker.SideMode := cbSide.ItemIndex;
  FWorker.Pace := chkPace.Checked;
  FWorker.Loop := chkLoop.Checked;
  FWorker.SetDisplaySize(pbVideo.Width, pbVideo.Height);
  FWorker.OnFrame := WorkerFrame;
  FWorker.OnStats := WorkerStats;
  FWorker.OnFinished := WorkerFinished;
  memLog.Lines.Text := '시작하는 중... (모델 로드)';
  StatusBar1.Panels[0].Text := '실행 중';
  FWorker.Start;
  UpdateUi;
end;

procedure TfrmMain.StopWorker;
var
  W: TPoseWorker;
begin
  if FWorker = nil then
    Exit;
  W := FWorker;
  FWorker := nil;                 // 큐에 남은 통지가 이전 작업자를 다시 건드리지 않게 먼저 끊는다
  W.OnFrame := nil;
  W.OnStats := nil;
  W.OnFinished := nil;
  W.Terminate;
  W.WaitFor;
  TThread.RemoveQueuedEvents(W);
  W.Free;
  FBuf.Pending := 0;
end;

procedure TfrmMain.btnStartClick(Sender: TObject);
begin
  StartWorker;
end;

procedure TfrmMain.btnStopClick(Sender: TObject);
begin
  StopWorker;
  StatusBar1.Panels[0].Text := '정지';
  UpdateUi;
  pbVideo.Invalidate;
end;

procedure TfrmMain.cbRotChange(Sender: TObject);
begin
  if Running then
    FWorker.RotMode := cbRot.ItemIndex;      // 실행 중에도 바로 적용
end;

procedure TfrmMain.cbSideChange(Sender: TObject);
begin
  if Running then
    FWorker.SideMode := cbSide.ItemIndex;
end;

procedure TfrmMain.chkPaceClick(Sender: TObject);
begin
  if Running then
  begin
    FWorker.Pace := chkPace.Checked;
    FWorker.Loop := chkLoop.Checked;
  end;
end;

procedure TfrmMain.cbRestartChange(Sender: TObject);
begin
  // 카메라·해상도·모델은 실행 중에 잠겨 있으므로 여기서는 할 일이 없다
end;

procedure TfrmMain.pnlVideoResize(Sender: TObject);
begin
  if Running then
    FWorker.SetDisplaySize(pbVideo.Width, pbVideo.Height);
end;

procedure TfrmMain.WorkerFrame;
begin
  FBuf.Pending := 0;
  pbVideo.Invalidate;
end;

procedure TfrmMain.WorkerStats(const S: TStatsSnapshot);
begin
  if Running then
    ShowStats(S);
end;

procedure TfrmMain.WorkerFinished(const Err: string);
var
  W: TPoseWorker;
begin
  // 작업 스레드가 스스로 끝난 경우(오류·영상 끝)
  W := FWorker;
  FWorker := nil;
  if W <> nil then
  begin
    W.OnFrame := nil;
    W.OnStats := nil;
    W.OnFinished := nil;
    W.WaitFor;
    TThread.RemoveQueuedEvents(W);
    W.Free;
  end;
  FBuf.Pending := 0;
  if Err <> '' then
  begin
    memLog.Lines.Text := '오류: ' + Err;
    StatusBar1.Panels[0].Text := '오류';
  end
  else
    StatusBar1.Panels[0].Text := '끝';
  UpdateUi;
end;

procedure TfrmMain.ShowStats(const S: TStatsSnapshot);
var
  L: TStringList;
  K, Vis: Integer;
  Src: string;
begin
  Vis := 0;
  for K := 0 to 16 do
    if S.Kp[K, 2] > SCORE_MIN then
      Inc(Vis);

  if FCfg.Kind = skCamera then
    Src := Format('카메라 %d  %s', [FCfg.CamIndex, FCfg.CamName])
  else
    Src := '비디오 ' + ExtractFileName(FCfg.VideoFile);

  L := TStringList.Create;
  try
    L.Add('입력      ' + Src);
    L.Add(Format('모델      %s', [ExtractFileName(FCfg.ModelPath)]));
    L.Add('보는 면    ' + S.SideDesc);
    L.Add('');
    L.Add('해상도');
    L.Add(Format('  원영상      %d x %d  (회전 후 %d x %d)', [S.SrcW, S.SrcH, S.ViewW, S.ViewH]));
    L.Add(Format('  보이는 영상 %d x %d  (원영상의 %.0f%%, 패널에 맞춤)',
      [S.DispW, S.DispH, S.DispScale * 100]));
    L.Add(Format('  포즈 입력   %d x %d  (회전 후, 원영상의 %.0f%%)',
      [S.PoseW, S.PoseH, IfThen(S.ViewW > 0, S.PoseW / S.ViewW * 100, 0)]));
    L.Add(Format('  모델 입력   %d x %d  (영상 영역 %d x %d, 나머지 0 패딩)',
      [S.ModelSize, S.ModelSize, S.LetW, S.LetH]));
    L.Add('');
    L.Add(Format('화면 갱신   %6.1f fps   (실제로 처리해 그린 프레임)', [S.FpsWall]));
    if S.Threaded then
      L.Add(Format('카메라 캡처 %6.1f fps   (캡처 스레드, 건너뜀 누계 %d)', [S.CapFps, S.Dropped]));
    if S.MsProc > 0 then
      L.Add(Format('처리 성능   %6.1f fps   (캡처 대기 제외 %.1f ms)', [1000.0 / S.MsProc, S.MsProc]));
    L.Add('');
    L.Add('단계별 평균 (ms)');
    L.Add(Format('  캡처 대기   %7.2f', [S.MsCap]));
    L.Add(Format('  회전        %7.2f', [S.MsRot]));
    L.Add(Format('  전처리      %7.2f', [S.MsPre]));
    L.Add(Format('  추론        %7.2f', [S.MsInf]));
    L.Add(Format('  후처리      %7.2f', [S.MsPost]));
    L.Add(Format('  그리기/복사 %7.2f', [S.MsDraw]));
    L.Add(Format('  누적 프레임 %d', [S.Frames]));
    L.Add('');
    L.Add(Format('키포인트 (점수 > %.1f: %d / 17)', [SCORE_MIN, Vis]));
    L.Add(Format('  좌표 = 회전 후 원영상 %d x %d 픽셀 기준 (측정은 줄인 입력, 좌표는 원영상으로 환산)',
      [S.ViewW, S.ViewH]));
    for K := 0 to 16 do
      L.Add(Format('  %-11s x=%7.1f y=%7.1f  %.2f%s',
        [KP_NAMES[K], S.Kp[K, 0], S.Kp[K, 1], S.Kp[K, 2],
         IfThen(S.Kp[K, 2] > SCORE_MIN, '', ' (낮음)')]));
    memLog.Lines.BeginUpdate;
    try
      memLog.Lines.Assign(L);
    finally
      memLog.Lines.EndUpdate;
    end;
  finally
    L.Free;
  end;
  StatusBar1.Panels[0].Text := '실행 중';
  StatusBar1.Panels[1].Text := Format('%.1f fps', [S.FpsWall]);
  StatusBar1.Panels[2].Text := Format('처리 %.1f ms', [S.MsProc]);
end;

procedure TfrmMain.pbVideoPaint(Sender: TObject);
var
  C: TCanvas;
  Bi: TBitmapInfo;
  X, Y: Integer;
begin
  C := pbVideo.Canvas;
  C.Brush.Color := clBlack;
  FBuf.Lock;
  try
    if not FBuf.Valid then
    begin
      C.FillRect(Rect(0, 0, pbVideo.Width, pbVideo.Height));
      Exit;
    end;
    X := Max(0, (pbVideo.Width - FBuf.W) div 2);
    Y := Max(0, (pbVideo.Height - FBuf.H) div 2);
    // 영상 둘레만 검게 칠한다(영상 영역을 지웠다 그리지 않아 깜빡임이 적다)
    C.FillRect(Rect(0, 0, pbVideo.Width, Y));
    C.FillRect(Rect(0, Y + FBuf.H, pbVideo.Width, pbVideo.Height));
    C.FillRect(Rect(0, Y, X, Y + FBuf.H));
    C.FillRect(Rect(X + FBuf.W, Y, pbVideo.Width, Y + FBuf.H));

    FillChar(Bi, SizeOf(Bi), 0);
    Bi.bmiHeader.biSize := SizeOf(TBitmapInfoHeader);
    Bi.bmiHeader.biWidth := FBuf.W;
    Bi.bmiHeader.biHeight := -FBuf.H;        // 위에서 아래 순서
    Bi.bmiHeader.biPlanes := 1;
    Bi.bmiHeader.biBitCount := 24;
    Bi.bmiHeader.biCompression := BI_RGB;
    SetDIBitsToDevice(C.Handle, X, Y, FBuf.W, FBuf.H, 0, 0, 0, FBuf.H,
      @FBuf.Data[0], Bi, DIB_RGB_COLORS);
  finally
    FBuf.Unlock;
  end;
end;

end.
