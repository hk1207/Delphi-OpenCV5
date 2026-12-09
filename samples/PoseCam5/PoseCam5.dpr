program PoseCam5;

// OpenCV 5 DNN(CPU) 포즈 측정 GUI. 콘솔 벤치(BenchPose5)와 별개의 VCL 프로그램이다.

uses
  Vcl.Forms,
  Winapi.Windows,
  OpenCV5.Types in '..\..\source\OpenCV5.Types.pas',
  OpenCV5.Core in '..\..\source\OpenCV5.Core.pas',
  OpenCV5.Videoio in '..\..\source\OpenCV5.Videoio.pas',
  OpenCV5.Imgproc in '..\..\source\OpenCV5.Imgproc.pas',
  OpenCV5.Dnn in '..\..\source\OpenCV5.Dnn.pas',
  uCamList in 'uCamList.pas',
  uPoseCore in 'uPoseCore.pas',
  uPoseWorker in 'uPoseWorker.pas',
  uMain in 'uMain.pas' {frmMain};

{$R *.res}

// OpenCV(C++) 는 UCRT 의 getenv 로 환경변수를 읽는다. Win32 의 SetEnvironmentVariable 만으로는
// 그 값이 보이지 않을 수 있어 UCRT 의 _putenv_s 도 함께 호출한다.
function _putenv_s(AName, AValue: PAnsiChar): Integer; cdecl; external 'ucrtbase.dll';

begin
  // MSMF 의 하드웨어 변환을 끄지 않으면 일부 카메라(C920)에서 열기가 수십 초 걸린다.
  // OpenCV videoio 가 처음 로드되기 전에 설정해야 한다.
  SetEnvironmentVariable('OPENCV_VIDEOIO_MSMF_ENABLE_HW_TRANSFORMS', '0');
  _putenv_s('OPENCV_VIDEOIO_MSMF_ENABLE_HW_TRANSFORMS', '0');
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  Application.CreateForm(TfrmMain, frmMain);
  Application.Run;
end.
