unit uPoseWorker;

// 카메라/비디오 파일을 읽어 포즈를 추정하고, 화면용 프레임과 통계를 만드는 작업 스레드.
// 카메라는 별도의 캡처 스레드(TCaptureThread)가 읽어 두고, 작업 스레드는 가장 최근 프레임만
// 가져간다(처리가 느리면 오래된 프레임은 건너뛴다). 비디오 파일은 모든 프레임을 처리해야 하므로
// 작업 스레드가 직접 읽는다.
// OpenCV 객체(TCVMat 등)는 만든 스레드가 아닌 곳에서는 슬롯 교환 규칙(아래)을 지킬 때만 쓴다.
// UI 로는 Queue 로만 알린다(프레임은 TFrameBuffer 를 통해 복사해 넘긴다).

interface

uses
  System.SysUtils, System.Classes, System.Math, System.SyncObjs,
  OpenCV5.Types, OpenCV5.Core, OpenCV5.Videoio, OpenCV5.Imgproc,
  uPoseCore;

type
  TSourceKind = (skCamera, skVideo);

  TWorkerConfig = record
    Kind: TSourceKind;
    CamIndex: Integer;        // CAP_MSMF 인덱스
    CamName: string;
    ReqW, ReqH: Integer;
    VideoFile: string;
    ModelPath: string;
    ModelSize: Integer;
  end;

  // 화면에 그릴 프레임(BGR 24bit, 줄 길이 4바이트 정렬). 작업 스레드가 쓰고 UI 가 읽는다.
  TFrameBuffer = class
  private
    FLock: TCriticalSection;
  public
    W, H, Stride: Integer;
    Data: TBytes;
    Valid: Boolean;
    Pending: Integer;         // UI 갱신 요청이 큐에 들어 있으면 1
    constructor Create;
    destructor Destroy; override;
    procedure Lock;
    procedure Unlock;
    procedure Clear;
  end;

  TStatsSnapshot = record
    Frames: Int64;
    SrcW, SrcH: Integer;      // 읽은 프레임 크기
    ViewW, ViewH: Integer;    // 회전 후 크기
    DispW, DispH: Integer;    // 화면에 보이는 이미지 크기(패널에 맞춘 크기)
    DispScale: Double;        // 회전 후 원영상 대비 화면 배율
    PoseW, PoseH: Integer;    // 포즈 측정에 쓴 입력 이미지 크기(회전 후)
    LetW, LetH: Integer;      // 모델 입력(정사각형) 안의 영상 영역 크기
    ModelSize: Integer;       // 모델 입력 한 변
    FpsWall: Double;          // 처리(화면 갱신)된 초당 프레임
    CapFps: Double;           // 카메라가 실제로 넘겨 준 초당 프레임(비디오 파일이면 0)
    Dropped: Int64;           // 처리가 느려 건너뛴 프레임 누계(카메라)
    Threaded: Boolean;        // 캡처 스레드 사용 여부
    MsCap, MsRot, MsPre, MsInf, MsPost, MsDraw, MsProc: Double;   // 평균(ms)
    SideDesc: string;
    Kp: TKeypoints;
  end;

  // 카메라를 읽어 3개 슬롯 중 비어 있는 곳에 쓰고, 가장 최근 프레임을 소비자에게 넘긴다.
  // 슬롯 규칙: 쓰는 슬롯은 "최신(FReady)"도 "소비 중(FRead)"도 아닌 것만 고른다.
  PCVMat = ^TCVMat;

  TCaptureThread = class(TThread)
  private
    FCfg: TWorkerConfig;
    FLock: TCriticalSection;
    FNewFrame: TEvent;        // 새 프레임이 준비됨(자동 리셋)
    FOpened: TEvent;          // 열기 시도가 끝남
    FMats: array[0..2] of TCVMat;
    FReady, FRead: Integer;
    FCaptured, FTaken: Int64;
    FError: string;
    FOpenOk: Boolean;
    FSrcFps: Double;
    function GetMat(Idx: Integer): PCVMat;
    function GetError: string;
  protected
    procedure Execute; override;
  public
    constructor Create(const ACfg: TWorkerConfig);
    destructor Destroy; override;
    // 열기가 끝날 때까지 기다린다. 열렸으면 True.
    function WaitOpen(TimeoutMs: Cardinal): Boolean;
    // 최신 프레임의 슬롯 번호를 얻는다. 제한 시간 안에 없으면 False.
    function Acquire(out Idx: Integer; TimeoutMs: Cardinal): Boolean;
    procedure ReleaseFrame;
    procedure GetCounters(out Captured, Taken: Int64);
    property Mats[Idx: Integer]: PCVMat read GetMat;
    property Error: string read GetError;
    property SrcFps: Double read FSrcFps;
  end;

  TStatsEvent = procedure(const S: TStatsSnapshot) of object;
  TFinishedEvent = procedure(const Err: string) of object;

  TPoseWorker = class(TThread)
  private
    FCfg: TWorkerConfig;
    FBuf: TFrameBuffer;
    FOnFrame: TThreadProcedure;
    FOnStats: TStatsEvent;
    FOnFinished: TFinishedEvent;
    FRotMode: Integer;
    FSideMode: Integer;
    FPace: Boolean;
    FLoop: Boolean;
    FUseCaptureThread: Boolean;
    FDispW, FDispH: Integer;
    function NowMs: Double;
    procedure RunLoop;
    function OpenVideo(out Cap: TCVVideoCapture): Boolean;
    // 값 매개변수로 받아 큐에 넣는다(호출마다 별도 복사본을 캡처하므로 안전하다)
    procedure PostStats(const S: TStatsSnapshot);
  protected
    procedure Execute; override;
  public
    constructor Create(const ACfg: TWorkerConfig; ABuf: TFrameBuffer);
    property OnFrame: TThreadProcedure read FOnFrame write FOnFrame;
    property OnStats: TStatsEvent read FOnStats write FOnStats;
    property OnFinished: TFinishedEvent read FOnFinished write FOnFinished;
    // 실행 중에도 바꿀 수 있는 값
    property RotMode: Integer read FRotMode write FRotMode;
    property SideMode: Integer read FSideMode write FSideMode;
    property Pace: Boolean read FPace write FPace;
    property Loop: Boolean read FLoop write FLoop;
    // 카메라에서 캡처 스레드를 쓸지(시작 전에만 의미가 있다). 기본 True.
    property UseCaptureThread: Boolean read FUseCaptureThread write FUseCaptureThread;
    procedure SetDisplaySize(AW, AH: Integer);
  end;

implementation

uses
  Winapi.Windows;

const
  MAT_8UC3 = 64;
  CAP_PROP_FPS_ID = 5;
  STATS_INTERVAL_MS = 500;

var
  GFreq: Int64;

function MJPGFourCC: Double;
begin
  Result := Ord('M') or (Ord('J') shl 8) or (Ord('P') shl 16) or (Int64(Ord('G')) shl 24);
end;

{ TFrameBuffer }

constructor TFrameBuffer.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
end;

destructor TFrameBuffer.Destroy;
begin
  FLock.Free;
  inherited;
end;

procedure TFrameBuffer.Lock;
begin
  FLock.Enter;
end;

procedure TFrameBuffer.Unlock;
begin
  FLock.Leave;
end;

procedure TFrameBuffer.Clear;
begin
  Lock;
  try
    Valid := False;
  finally
    Unlock;
  end;
end;

{ TCaptureThread }

constructor TCaptureThread.Create(const ACfg: TWorkerConfig);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FCfg := ACfg;
  FLock := TCriticalSection.Create;
  FNewFrame := TEvent.Create(nil, False, False, '');   // 자동 리셋
  FOpened := TEvent.Create(nil, True, False, '');      // 수동 리셋
  FReady := -1;
  FRead := -1;
end;

destructor TCaptureThread.Destroy;
begin
  FOpened.Free;
  FNewFrame.Free;
  FLock.Free;
  inherited;
end;

function TCaptureThread.GetMat(Idx: Integer): PCVMat;
begin
  Result := @FMats[Idx];
end;

function TCaptureThread.GetError: string;
begin
  FLock.Enter;
  try
    Result := FError;
  finally
    FLock.Leave;
  end;
end;

function TCaptureThread.WaitOpen(TimeoutMs: Cardinal): Boolean;
begin
  Result := (FOpened.WaitFor(TimeoutMs) = wrSignaled) and FOpenOk;
end;

function TCaptureThread.Acquire(out Idx: Integer; TimeoutMs: Cardinal): Boolean;
begin
  Idx := -1;
  Result := False;
  if FNewFrame.WaitFor(TimeoutMs) <> wrSignaled then
    Exit;
  FLock.Enter;
  try
    if FReady >= 0 then
    begin
      FRead := FReady;
      FReady := -1;
      Idx := FRead;
      Inc(FTaken);
      Result := True;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TCaptureThread.ReleaseFrame;
begin
  FLock.Enter;
  try
    FRead := -1;
  finally
    FLock.Leave;
  end;
end;

procedure TCaptureThread.GetCounters(out Captured, Taken: Int64);
begin
  FLock.Enter;
  try
    Captured := FCaptured;
    Taken := FTaken;
  finally
    FLock.Leave;
  end;
end;

procedure TCaptureThread.Execute;
var
  Cap: TCVVideoCapture;
  W, I: Integer;
  Msg: string;
begin
  Msg := '';
  try
    Cap := TCVVideoCapture.Create_2(FCfg.CamIndex, CAP_MSMF);
    if not Cap.isOpened then
      raise Exception.CreateFmt('카메라를 열 수 없습니다: %s (MSMF %d)', [FCfg.CamName, FCfg.CamIndex]);
    // 1080p 30fps 는 MJPG 로만 나온다
    Cap.setProp(CAP_PROP_FOURCC, MJPGFourCC);
    Cap.setProp(CAP_PROP_FRAME_WIDTH, FCfg.ReqW);
    Cap.setProp(CAP_PROP_FRAME_HEIGHT, FCfg.ReqH);
    Cap.setProp(CAP_PROP_FPS_ID, 30);
    FSrcFps := Cap.getProp(CAP_PROP_FPS_ID);
    for I := 0 to 2 do
      FMats[I] := TCVMat.Create_0(0, 0, MAT_8UC3);
    FOpenOk := True;
    FOpened.SetEvent;

    try
      while not Terminated do
      begin
        // 최신도 소비 중도 아닌 슬롯에 쓴다
        W := -1;
        FLock.Enter;
        try
          for I := 0 to 2 do
            if (I <> FReady) and (I <> FRead) then
            begin
              W := I;
              Break;
            end;
        finally
          FLock.Leave;
        end;
        if not Cap.read(FMats[W]) or FMats[W].empty then
          raise Exception.Create('카메라에서 프레임을 읽지 못했습니다');
        FLock.Enter;
        try
          FReady := W;       // 이전 최신 프레임은 여기서 버려진다(소비자가 못 가져간 경우)
          Inc(FCaptured);
        finally
          FLock.Leave;
        end;
        FNewFrame.SetEvent;
      end;
    finally
      Cap.Release;
    end;
  except
    on E: Exception do
      Msg := E.ClassName + ': ' + E.Message;
  end;
  if Msg <> '' then
  begin
    FLock.Enter;
    try
      FError := Msg;
    finally
      FLock.Leave;
    end;
  end;
  FOpened.SetEvent;       // 열기 실패 시에도 대기 중인 쪽을 깨운다
  FNewFrame.SetEvent;     // 오류로 끝난 경우 소비자를 깨운다
end;

{ TPoseWorker }

constructor TPoseWorker.Create(const ACfg: TWorkerConfig; ABuf: TFrameBuffer);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FCfg := ACfg;
  FBuf := ABuf;
  FRotMode := ROT_NONE;
  FSideMode := SIDE_AUTO;
  FUseCaptureThread := True;
  FDispW := 960;
  FDispH := 540;
end;

function TPoseWorker.NowMs: Double;
var
  C: Int64;
begin
  QueryPerformanceCounter(C);
  Result := C * 1000.0 / GFreq;
end;

procedure TPoseWorker.SetDisplaySize(AW, AH: Integer);
begin
  if AW > 16 then
    FDispW := AW;
  if AH > 16 then
    FDispH := AH;
end;

function TPoseWorker.OpenVideo(out Cap: TCVVideoCapture): Boolean;
begin
  Cap := TCVVideoCapture.Create_1(PAnsiChar(AnsiString(FCfg.VideoFile)), CAP_ANY);
  Result := Cap.isOpened;
end;

procedure TPoseWorker.PostStats(const S: TStatsSnapshot);
var
  Copy: TStatsSnapshot;
begin
  if not Assigned(FOnStats) then
    Exit;
  Copy := S;
  Queue(
    procedure
    begin
      if Assigned(FOnStats) then
        FOnStats(Copy);
    end);
end;

procedure TPoseWorker.Execute;
var
  Err: string;
begin
  Err := '';
  try
    RunLoop;
  except
    on E: Exception do
      Err := E.ClassName + ': ' + E.Message;
  end;
  if Assigned(FOnFinished) then
  begin
    Queue(
      procedure
      begin
        if Assigned(FOnFinished) then
          FOnFinished(Err);
      end);
  end;
end;

procedure TPoseWorker.RunLoop;
var
  Pose: TPose;
  Capt: TCaptureThread;
  VCap: TCVVideoCapture;
  Frame, Disp: TCVMat;
  Kp: TKeypoints;
  DW, DH, SideMode, Row, SrcStride, Slot, SrcW, SrcH: Integer;
  Scale, SrcFps, T0, T1, T2, T3, TWin, VideoT0, Due, SumCap, SumRot, SumPre, SumInf,
    SumPost, SumDraw, SumProc: Double;
  WinFrames, FrameNo: Integer;
  Frames, CapNow, TakenNow, CapPrev: Int64;
  Snap: TStatsSnapshot;
  SideDesc, FpsText, CapErr: string;
  Src: PByte;
  Txt: AnsiString;
  UseCapt, Got: Boolean;
begin
  Snap := Default(TStatsSnapshot);
  Pose := TPose.Create(FCfg.ModelPath, FCfg.ModelSize);
  Capt := nil;
  UseCapt := (FCfg.Kind = skCamera) and FUseCaptureThread;
  try
    if UseCapt then
    begin
      Capt := TCaptureThread.Create(FCfg);
      Capt.Start;
      while not Terminated and (Capt.FOpened.WaitFor(100) <> wrSignaled) do
        ;                                   // 열기(수 초 걸릴 수 있음) 끝까지 기다린다
      if Terminated then
        Exit;
      if not Capt.WaitOpen(0) then
      begin
        CapErr := Capt.Error;
        if CapErr = '' then
          CapErr := '카메라를 열 수 없습니다';
        raise Exception.Create(CapErr);
      end;
      SrcFps := Capt.SrcFps;
    end
    else
    begin
      if FCfg.Kind = skCamera then
      begin
        // 캡처 스레드를 쓰지 않는 카메라 경로는 지원하지 않는다(UseCaptureThread=False 는 비디오용)
        raise Exception.Create('카메라는 캡처 스레드가 필요합니다');
      end;
      if not OpenVideo(VCap) then
        raise Exception.Create('비디오 파일을 열 수 없습니다: ' + FCfg.VideoFile);
      SrcFps := VCap.getProp(CAP_PROP_FPS_ID);
    end;
    if (SrcFps < 1) or (SrcFps > 240) then
      SrcFps := 30;

    try
      Frame := TCVMat.Create_0(0, 0, MAT_8UC3);
      Disp := TCVMat.Create_0(0, 0, MAT_8UC3);
      FillChar(Kp, SizeOf(Kp), 0);
      SideDesc := '';
      Frames := 0;
      FrameNo := 0;
      WinFrames := 0;
      CapPrev := 0;
      SumCap := 0; SumRot := 0; SumPre := 0; SumInf := 0; SumPost := 0; SumDraw := 0; SumProc := 0;
      TWin := NowMs;
      VideoT0 := TWin;
      Snap.Threaded := UseCapt;

      while not Terminated do
      begin
        T0 := NowMs;
        Slot := -1;
        if UseCapt then
        begin
          // 캡처 스레드가 읽어 둔 가장 최근 프레임을 가져온다(없으면 기다린다)
          repeat
            Got := Capt.Acquire(Slot, 100);
            if not Got then
            begin
              CapErr := Capt.Error;
              if CapErr <> '' then
                raise Exception.Create(CapErr);
            end;
          until Got or Terminated;
          if not Got then
            Break;
          SrcW := Capt.Mats[Slot]^.cols;
          SrcH := Capt.Mats[Slot]^.rows;
        end
        else
        begin
          if not VCap.read(Frame) or Frame.empty then
          begin
            if FLoop then
            begin
              VCap.setProp(1, 0);            // CAP_PROP_POS_FRAMES = 1 -> 처음으로
              FrameNo := 0;
              VideoT0 := NowMs;
              if not VCap.read(Frame) or Frame.empty then
                Break;
            end
            else
              Break;                          // 영상 끝
          end;
          SrcW := Frame.cols;
          SrcH := Frame.rows;
        end;
        T1 := NowMs;

        Pose.RotMode := FRotMode;
        if UseCapt then
          Pose.Run(Capt.Mats[Slot]^, Kp)
        else
          Pose.Run(Frame, Kp);
        SideMode := DetectSide(Kp, FSideMode, SideDesc);
        T2 := NowMs;

        // 화면 크기에 맞춰 줄이고(비율 유지) 그 위에 포즈를 그린다.
        // ViewHandle 이 슬롯의 Mat 을 가리킬 수 있으므로 슬롯을 돌려주기 전에 끝낸다.
        DW := FDispW;
        DH := FDispH;
        if UseCapt then
        begin
          Pose.MakeDisplay(DW, DH, Disp, Scale);
          Capt.ReleaseFrame;
        end
        else
          Pose.MakeDisplay(DW, DH, Disp, Scale);
        DrawPoseScaled(Disp, Kp, Scale, SideMode);
        if Snap.FpsWall > 0 then
        begin
          // 영상 위에 속도 표시(검은 외곽선 + 초록 글자). 마지막 0.5초 구간 값이다.
          FpsText := Format('%.1f fps  %.1f ms', [Snap.FpsWall, Snap.MsProc]);
          Txt := AnsiString(FpsText);
          putText(Disp.Handle, PAnsiChar(Txt), TCVPoint.Create(10, 26), FONT_HERSHEY_SIMPLEX, 0.7,
            TCVScalar.Create(0, 0, 0), 4, LINE_AA, False);
          putText(Disp.Handle, PAnsiChar(Txt), TCVPoint.Create(10, 26), FONT_HERSHEY_SIMPLEX, 0.7,
            TCVScalar.Create(0, 255, 0), 2, LINE_AA, False);
        end;

        // 줄 길이를 4바이트로 맞춰 버퍼에 복사
        FBuf.Lock;
        try
          FBuf.W := Disp.cols;
          FBuf.H := Disp.rows;
          FBuf.Stride := (FBuf.W * 3 + 3) and not 3;
          if Length(FBuf.Data) < FBuf.Stride * FBuf.H then
            SetLength(FBuf.Data, FBuf.Stride * FBuf.H);
          SrcStride := FBuf.W * 3;
          Src := PByte(Disp.ptr(0, 0));
          if Disp.isContinuous and (SrcStride = FBuf.Stride) then
            Move(Src^, FBuf.Data[0], SrcStride * FBuf.H)
          else
            for Row := 0 to FBuf.H - 1 do
              Move(PByte(Disp.ptr(Row, 0))^, FBuf.Data[Row * FBuf.Stride], SrcStride);
          FBuf.Valid := True;
        finally
          FBuf.Unlock;
        end;
        if Assigned(FOnFrame) and (TInterlocked.Exchange(FBuf.Pending, 1) = 0) then
          Queue(FOnFrame);
        T3 := NowMs;

        Inc(Frames);
        Inc(WinFrames);
        SumCap := SumCap + (T1 - T0);
        SumRot := SumRot + Pose.TRot;
        SumPre := SumPre + Pose.TPre;
        SumInf := SumInf + Pose.TInf;
        SumPost := SumPost + Pose.TPost;
        SumDraw := SumDraw + (T3 - T2);
        SumProc := SumProc + (T3 - T1);

        // 0.5초마다 통계를 UI 로 보낸다
        if T3 - TWin >= STATS_INTERVAL_MS then
        begin
          Snap.Frames := Frames;
          Snap.SrcW := SrcW;
          Snap.SrcH := SrcH;
          Snap.ViewW := Pose.ViewW;
          Snap.ViewH := Pose.ViewH;
          Snap.DispW := Disp.cols;
          Snap.DispH := Disp.rows;
          Snap.DispScale := Scale;
          Snap.PoseW := Pose.PoseW;
          Snap.PoseH := Pose.PoseH;
          Snap.LetW := Pose.LetW;
          Snap.LetH := Pose.LetH;
          Snap.ModelSize := Pose.ModelSize;
          Snap.FpsWall := WinFrames * 1000.0 / (T3 - TWin);
          if UseCapt then
          begin
            Capt.GetCounters(CapNow, TakenNow);
            Snap.CapFps := (CapNow - CapPrev) * 1000.0 / (T3 - TWin);
            Snap.Dropped := CapNow - TakenNow;
            CapPrev := CapNow;
          end;
          Snap.MsCap := SumCap / WinFrames;
          Snap.MsRot := SumRot / WinFrames;
          Snap.MsPre := SumPre / WinFrames;
          Snap.MsInf := SumInf / WinFrames;
          Snap.MsPost := SumPost / WinFrames;
          Snap.MsDraw := SumDraw / WinFrames;
          Snap.MsProc := SumProc / WinFrames;
          Snap.SideDesc := SideDesc;
          Snap.Kp := Kp;
          PostStats(Snap);
          TWin := T3;
          WinFrames := 0;
          SumCap := 0; SumRot := 0; SumPre := 0; SumInf := 0; SumPost := 0; SumDraw := 0; SumProc := 0;
        end;

        // 비디오 파일은 원래 속도로 재생(옵션)
        if (FCfg.Kind = skVideo) and FPace then
        begin
          Inc(FrameNo);
          Due := VideoT0 + FrameNo * 1000.0 / SrcFps;
          while (NowMs < Due) and not Terminated do
            Sleep(1);
        end;
      end;
    finally
      if not UseCapt then
        VCap.Release;
    end;
  finally
    if Capt <> nil then
    begin
      Capt.Terminate;
      Capt.WaitFor;
      Capt.Free;
    end;
    Pose.Free;
  end;
end;

initialization
  QueryPerformanceFrequency(GFreq);

end.
