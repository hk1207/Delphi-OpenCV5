unit uPoseCore;

// OpenCV 5 DNN(CPU) MoveNet 단일 포즈 추론 코어.
// 입력 프레임 -> (회전) -> 레터박스 -> int32 NHWC -> 추론 -> 17개 키포인트(회전된 프레임 좌표).
// 모든 TCVMat 은 이 객체를 만든 스레드에서만 쓴다(작업 스레드 전용).

interface

uses
  System.SysUtils, System.Math,
  OpenCV5.Types, OpenCV5.Core, OpenCV5.Imgproc, OpenCV5.Dnn;
  // IfThen(Integer) 는 System.Math 에 있다

const
  SCORE_MIN = 0.3;

  KP_NAMES: array[0..16] of string = ('nose', 'l_eye', 'r_eye', 'l_ear', 'r_ear',
    'l_shoulder', 'r_shoulder', 'l_elbow', 'r_elbow', 'l_wrist', 'r_wrist',
    'l_hip', 'r_hip', 'l_knee', 'r_knee', 'l_ankle', 'r_ankle');

  // 회전 모드(콤보 순서와 같다)
  ROT_NONE = 0;
  ROT_CW = 1;
  ROT_CCW = 2;
  ROT_180 = 3;

  // 그릴 쪽: 0 = 양쪽, 1 = 왼쪽만, 2 = 오른쪽만
  // 측면 모드: 0 = 자동, 1 = 양쪽, 2 = 왼쪽, 3 = 오른쪽
  SIDE_AUTO = 0;
  SIDE_BOTH = 1;
  SIDE_LEFT = 2;
  SIDE_RIGHT = 3;

type
  TKeypoints = array[0..16, 0..2] of Single;   // x, y(회전된 프레임 픽셀), score

  TPose = class
  private
    FNet: TCVNet;
    FSz: Integer;
    FPad, FRgb, FConv, FSmall, FDispTmp, FHalf: TCVMat;
    FViewSrc: Pointer;             // 포즈 측정에 쓰는 입력(절반으로 줄인 이미지 또는 원본)
    FFull: Pointer;                // 화면 표시용 원본 프레임(해상도를 줄이지 않은 원영상)
    FSizes: array[0..3] of Integer;
    FRotMode: Integer;
    FViewW, FViewH: Integer;
    FPoseW, FPoseH: Integer;       // 포즈 측정에 쓴 입력(줄인 이미지)의 회전 후 크기
    FLetW, FLetH: Integer;         // 모델 입력 안에서 영상이 차지하는 크기
    FTRot, FTPre, FTInf, FTPost: Double;
    function NowMs: Double;
    function RotCode: Integer;
  public
    constructor Create(const AModelPath: string; ASz: Integer);
    procedure Run(const Src: TCVMat; var Kp: TKeypoints);
    // 화면에 쓸 이미지(회전 반영, 비율 유지로 DW x DH 안에 맞춤). Run 다음에 부른다.
    procedure MakeDisplay(DW, DH: Integer; var Disp: TCVMat; out Scale: Double);
    property RotMode: Integer read FRotMode write FRotMode;
    // 마지막 Run 의 회전 후(논리) 프레임 크기. 키포인트 좌표가 이 좌표계다.
    property ViewW: Integer read FViewW;
    property ViewH: Integer read FViewH;
    // 포즈 측정에 쓴 입력 이미지 크기(회전 후)와 모델 입력/영상 영역 크기
    property PoseW: Integer read FPoseW;
    property PoseH: Integer read FPoseH;
    property LetW: Integer read FLetW;
    property LetH: Integer read FLetH;
    property ModelSize: Integer read FSz;
    property TRot: Double read FTRot;
    property TPre: Double read FTPre;
    property TInf: Double read FTInf;
    property TPost: Double read FTPost;
  end;

function DetectSide(const Kp: TKeypoints; SideMode: Integer; out Desc: string): Integer;
procedure DrawPoseScaled(const Img: TCVMat; const Kp: TKeypoints; Scale: Double; Side: Integer);

implementation

uses
  Winapi.Windows;

const
  // OpenCV 5 타입 인코딩: CV_CN_SHIFT = 5 (OpenCV 4 는 3), 따라서 CV_8UC3 = 64
  MAT_8UC3 = 64;
  MAT_32S = 4;
  MAT_32SC3 = 68;

  // COCO 17 키포인트 연결
  EDGES: array[0..15, 0..1] of Integer = (
    (0, 1), (0, 2), (1, 3), (2, 4), (5, 6), (5, 7), (7, 9), (6, 8), (8, 10),
    (5, 11), (6, 12), (11, 12), (11, 13), (13, 15), (12, 14), (14, 16));

var
  GFreq: Int64;

{ TPose }

function TPose.NowMs: Double;
var
  C: Int64;
begin
  QueryPerformanceCounter(C);
  Result := C * 1000.0 / GFreq;
end;

constructor TPose.Create(const AModelPath: string; ASz: Integer);
begin
  inherited Create;
  FSz := ASz;
  if not FileExists(AModelPath) then
    raise Exception.Create('모델 파일이 없습니다: ' + AModelPath);
  FNet := TCVNet.readNetFromONNX(PAnsiChar(AnsiString(AModelPath)), DNN_BACKEND_DEFAULT, DNN_TARGET_CPU);
  if FNet.empty then
    raise Exception.Create('모델을 읽지 못했습니다: ' + AModelPath);

  FSmall := TCVMat.Create_0(0, 0, MAT_8UC3);
  FDispTmp := TCVMat.Create_0(0, 0, MAT_8UC3);
  FHalf := TCVMat.Create_0(0, 0, MAT_8UC3);
  FRgb := TCVMat.Create_0(0, 0, MAT_8UC3);
  FConv := TCVMat.Create_0(0, 0, MAT_32SC3);
  FPad := TCVMat.Create_2(FSz, FSz, MAT_8UC3, TCVScalar.Create(0, 0, 0));
  FSizes[0] := 1;
  FSizes[1] := FSz;
  FSizes[2] := FSz;
  FSizes[3] := 3;
end;

function TPose.RotCode: Integer;
begin
  case FRotMode of
    ROT_CW: Result := ROTATE_90_CLOCKWISE;
    ROT_CCW: Result := ROTATE_90_COUNTERCLOCKWISE;
  else
    Result := 1;                   // ROTATE_180
  end;
end;

procedure TPose.MakeDisplay(DW, DH: Integer; var Disp: TCVMat; out Scale: Double);
var
  OW, OH: Integer;
begin
  // 화면용: 원본을 먼저 (회전 전 방향으로) 화면 크기까지 줄인 뒤 작은 이미지를 회전한다.
  // 큰 프레임을 통째로 회전하지 않으므로 싸다.
  Scale := Min(DW / FViewW, DH / FViewH);
  if Scale <= 0 then
    Scale := 1;
  OW := Max(2, Round(FViewW * Scale));       // 회전 후 크기
  OH := Max(2, Round(FViewH * Scale));
  if FRotMode = ROT_NONE then
    resize(FFull, Disp.Handle, TCVSize.Create(OW, OH), 0, 0,
      IfThen(Scale < 1, INTER_AREA, INTER_LINEAR))
  else
  begin
    if FRotMode = ROT_180 then
      resize(FFull, FDispTmp.Handle, TCVSize.Create(OW, OH), 0, 0,
        IfThen(Scale < 1, INTER_AREA, INTER_LINEAR))
    else
      resize(FFull, FDispTmp.Handle, TCVSize.Create(OH, OW), 0, 0,
        IfThen(Scale < 1, INTER_AREA, INTER_LINEAR));
    rotate(FDispTmp.Handle, Disp.Handle, RotCode);
  end;
end;

procedure TPose.Run(const Src: TCVMat; var Kp: TKeypoints);
var
  Roi, Blob, Outp, Flat: TCVMat;
  Scale: Double;
  PW, PH, OX, OY, K, SW, SH: Integer;
  P: PSingle;
  T0, T1, T2, T3, T4, TR0, TR1: Double;
begin
  T0 := NowMs;
  // 회전 후(논리) 프레임 크기. 큰 프레임은 실제로 회전하지 않는다.
  if FRotMode in [ROT_CW, ROT_CCW] then
  begin
    FViewW := Src.rows;
    FViewH := Src.cols;
  end
  else
  begin
    FViewW := Src.cols;
    FViewH := Src.rows;
  end;

  // 레터박스: 긴 변을 FSz 에 맞추고 나머지는 0 으로 둔다(FPad 의 테두리는 항상 0)
  Scale := FSz / Max(FViewW, FViewH);
  PW := Round(FViewW * Scale);
  PH := Round(FViewH * Scale);
  OX := (FSz - PW) div 2;
  OY := (FSz - PH) div 2;
  Roi := TCVMat.Create_8(FPad, TCVRect.Create(OX, OY, PW, PH));
  TR0 := 0;
  TR1 := 0;

  FFull := Src.Handle;     // 화면에는 원영상(줄이지 않은 해상도)을 쓴다

  // 1단계: 포즈 측정용으로만 큰 프레임(약 1000px 이상)을 정확히 절반(2x2 평균, INTER_AREA)으로 줄인다.
  // 모델 입력은 256 이라 결과 차이는 프레임 높이의 0.03% 수준이고, 한 번에 줄이는 것보다 빠르다.
  // 화면용 이미지(MakeDisplay)는 이 축소본이 아니라 원영상에서 만든다.
  if Max(Src.cols, Src.rows) >= 1000 then
  begin
    SW := Src.cols div 2;
    SH := Src.rows div 2;
    resize(Src.Handle, FHalf.Handle, TCVSize.Create(SW, SH), 0, 0, INTER_AREA);
    FViewSrc := FHalf.Handle;
  end
  else
  begin
    SW := Src.cols;
    SH := Src.rows;
    FViewSrc := Src.Handle;
  end;
  // 화면 표시용 정보: 포즈 입력 이미지(회전 후)와 모델 입력 안의 영상 영역 크기
  if FRotMode in [ROT_CW, ROT_CCW] then
  begin
    FPoseW := SH;
    FPoseH := SW;
  end
  else
  begin
    FPoseW := SW;
    FPoseH := SH;
  end;
  FLetW := PW;
  FLetH := PH;

  if FRotMode = ROT_NONE then
    resize(FViewSrc, Roi.Handle, TCVSize.Create(PW, PH), 0, 0, INTER_AREA)
  else
  begin
    // 회전 전 방향으로 줄이고(AREA), 작은 이미지를 회전해 ROI 에 바로 쓴다
    if FRotMode = ROT_180 then
      resize(FViewSrc, FSmall.Handle, TCVSize.Create(PW, PH), 0, 0, INTER_AREA)
    else
      resize(FViewSrc, FSmall.Handle, TCVSize.Create(PH, PW), 0, 0, INTER_AREA);
    TR0 := NowMs;
    rotate(FSmall.Handle, Roi.Handle, RotCode);
    TR1 := NowMs;
  end;
  cvtColor(FPad.Handle, FRgb.Handle, COLOR_BGR2RGB, 0, 0);
  FRgb.convertTo(FConv.Handle, MAT_32S, 1, 0);      // MoveNet 입력은 int32 NHWC
  Blob := FConv.reshape(1, 4, @FSizes[0]);
  T2 := NowMs;
  T1 := T0 + (TR1 - TR0);        // 회전에 쓴 시간만 따로 센다

  FNet.setInput(Blob.Handle);
  Outp := FNet.forwardOutput(nil);
  T3 := NowMs;

  Flat := Outp.reshape(1, 17);                       // 17 x 3 = (y, x, score)
  P := PSingle(Flat.ptr(0, 0));
  for K := 0 to 16 do
  begin
    Kp[K, 0] := ((PSingle(PByte(P) + (K * 3 + 1) * SizeOf(Single))^ * FSz) - OX) / Scale;
    Kp[K, 1] := ((PSingle(PByte(P) + (K * 3 + 0) * SizeOf(Single))^ * FSz) - OY) / Scale;
    Kp[K, 2] := PSingle(PByte(P) + (K * 3 + 2) * SizeOf(Single))^;
  end;
  T4 := NowMs;

  FTRot := T1 - T0;
  FTPre := T2 - T1;
  FTInf := T3 - T2;
  FTPost := T4 - T3;
end;

{ 측면 판정/그리기 }

function DetectSide(const Kp: TKeypoints; SideMode: Integer; out Desc: string): Integer;
var
  ShoulderW, Torso, EarX: Single;
begin
  Desc := '정면/후면 (양쪽)';
  Result := 0;
  case SideMode of
    SIDE_BOTH:
      begin
        Desc := '양쪽 (지정)';
        Exit;
      end;
    SIDE_LEFT:
      begin
        Desc := '왼쪽 (지정)';
        Exit(1);
      end;
    SIDE_RIGHT:
      begin
        Desc := '오른쪽 (지정)';
        Exit(2);
      end;
  end;

  if (Kp[5, 2] < 0.2) or (Kp[6, 2] < 0.2) or (Kp[11, 2] < 0.2) or (Kp[12, 2] < 0.2) then
    Exit;
  ShoulderW := Abs(Kp[5, 0] - Kp[6, 0]);
  Torso := Abs((Kp[11, 1] + Kp[12, 1]) / 2 - (Kp[5, 1] + Kp[6, 1]) / 2);
  if (Torso < 1) or (ShoulderW >= 0.35 * Torso) then
    Exit;

  // 측면: 코가 귀보다 앞 -> 오른쪽을 보면 카메라에 피험자의 오른쪽이 보인다
  EarX := (Kp[3, 0] + Kp[4, 0]) / 2;
  if Kp[0, 0] > EarX then
  begin
    Desc := '오른쪽 측면 (오른쪽을 봄)';
    Result := 2;
  end
  else
  begin
    Desc := '왼쪽 측면 (왼쪽을 봄)';
    Result := 1;
  end;
end;

function OnSide(K, Side: Integer): Boolean;
begin
  // 코(0)는 양쪽 공통, 홀수 = 왼쪽, 짝수 = 오른쪽
  Result := (Side = 0) or (K = 0) or ((Side = 1) and Odd(K)) or ((Side = 2) and not Odd(K));
end;

procedure DrawPoseScaled(const Img: TCVMat; const Kp: TKeypoints; Scale: Double; Side: Integer);
var
  K, A, B, Thick, Rad: Integer;
  C: TCVScalar;
begin
  Thick := Max(2, Round(Max(Img.cols, Img.rows) / 400));
  Rad := Max(3, Round(Max(Img.cols, Img.rows) / 170));
  for K := 0 to High(EDGES) do
  begin
    A := EDGES[K, 0];
    B := EDGES[K, 1];
    if OnSide(A, Side) and OnSide(B, Side) and (Kp[A, 2] > SCORE_MIN) and (Kp[B, 2] > SCORE_MIN) then
      line(Img.Handle, TCVPoint.Create(Round(Kp[A, 0] * Scale), Round(Kp[A, 1] * Scale)),
        TCVPoint.Create(Round(Kp[B, 0] * Scale), Round(Kp[B, 1] * Scale)),
        TCVScalar.Create(0, 255, 0), Thick, LINE_8, 0);
  end;
  for K := 0 to 16 do
    if OnSide(K, Side) and (Kp[K, 2] > SCORE_MIN) then
    begin
      // 왼쪽 파랑, 오른쪽 빨강, 코 초록
      if K = 0 then
        C := TCVScalar.Create(0, 255, 0)
      else if Odd(K) then
        C := TCVScalar.Create(255, 128, 0)
      else
        C := TCVScalar.Create(0, 0, 255);
      circle(Img.Handle, TCVPoint.Create(Round(Kp[K, 0] * Scale), Round(Kp[K, 1] * Scale)),
        Rad, C, -1, LINE_8, 0);
    end;
end;

initialization
  QueryPerformanceFrequency(GFreq);

end.
