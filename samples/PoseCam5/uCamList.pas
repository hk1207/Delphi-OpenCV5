unit uCamList;

// Media Foundation(MSMF) 비디오 캡처 장치 목록.
// OpenCV 의 CAP_MSMF 인덱스는 MFEnumDeviceSources 의 순서와 같으므로, 여기서 얻은 Index 를
// 그대로 TCVVideoCapture.Create_2(Index, CAP_MSMF) 에 넘기면 된다.
// (DirectShow 인덱스와는 순서가 다를 수 있다.)

interface

uses
  System.SysUtils;

type
  TCamInfo = record
    Index: Integer;       // CAP_MSMF 인덱스
    Name: string;         // 장치 이름
    IsVirtual: Boolean;   // 가상 카메라로 보이는 이름
  end;

function EnumMsmfCameras: TArray<TCamInfo>;
function LooksVirtual(const AName: string): Boolean;

implementation

uses
  Winapi.Windows, Winapi.ActiveX;

const
  MF_VERSION = $00020070;
  MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE: TGUID = '{C60AC5FE-252A-478F-A0EF-BC8FA5F7CAD3}';
  MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE_VIDCAP_GUID: TGUID = '{8AC3587A-4AE7-42D8-99E0-0A6013EEF90F}';
  MF_DEVSOURCE_ATTRIBUTE_FRIENDLY_NAME: TGUID = '{60D0E559-52F8-4FA2-BBCE-ACDB34A8EC01}';

type
  // IMFAttributes 의 vtable 순서만 맞춘 최소 선언. 쓰지 않는 메서드는 자리 채움(Pn)이다.
  IMFAttributesLite = interface(IUnknown)
    ['{2CD2D921-C447-44A7-A13C-4ADABFC247E3}']
    function P0: HRESULT; stdcall;   // GetItem
    function P1: HRESULT; stdcall;   // GetItemType
    function P2: HRESULT; stdcall;   // CompareItem
    function P3: HRESULT; stdcall;   // Compare
    function P4: HRESULT; stdcall;   // GetUINT32
    function P5: HRESULT; stdcall;   // GetUINT64
    function P6: HRESULT; stdcall;   // GetDouble
    function P7: HRESULT; stdcall;   // GetGUID
    function P8: HRESULT; stdcall;   // GetStringLength
    function P9: HRESULT; stdcall;   // GetString
    function GetAllocatedString(const guidKey: TGUID; out ppwszValue: PWideChar;
      out pcchLength: UINT): HRESULT; stdcall;
    function P11: HRESULT; stdcall;  // GetBlobSize
    function P12: HRESULT; stdcall;  // GetBlob
    function P13: HRESULT; stdcall;  // GetAllocatedBlob
    function P14: HRESULT; stdcall;  // GetUnknown
    function P15: HRESULT; stdcall;  // SetItem
    function P16: HRESULT; stdcall;  // DeleteItem
    function P17: HRESULT; stdcall;  // DeleteAllItems
    function P18: HRESULT; stdcall;  // SetUINT32
    function P19: HRESULT; stdcall;  // SetUINT64
    function P20: HRESULT; stdcall;  // SetDouble
    function SetGUID(const guidKey: TGUID; const guidValue: TGUID): HRESULT; stdcall;
    function P22: HRESULT; stdcall;  // SetString
    function P23: HRESULT; stdcall;  // SetBlob
    function P24: HRESULT; stdcall;  // SetUnknown
    function P25: HRESULT; stdcall;  // LockStore
    function P26: HRESULT; stdcall;  // UnlockStore
    function P27: HRESULT; stdcall;  // GetCount
    function P28: HRESULT; stdcall;  // GetItemByIndex
    function P29: HRESULT; stdcall;  // CopyAllItems
  end;

  IMFActivateLite = interface(IMFAttributesLite)
    ['{7FEE9E9A-4A89-47A6-899C-B6A53A70FB67}']
    function ActivateObject: HRESULT; stdcall;
    function ShutdownObject: HRESULT; stdcall;
    function DetachObject: HRESULT; stdcall;
  end;

function MFStartup(Version: ULONG; Flags: DWORD): HRESULT; stdcall; external 'mfplat.dll';
function MFShutdown: HRESULT; stdcall; external 'mfplat.dll';
function MFCreateAttributes(out Attr: IMFAttributesLite; InitialSize: UINT): HRESULT; stdcall;
  external 'mfplat.dll';
function MFEnumDeviceSources(Attr: IMFAttributesLite; out Activates: PPointer;
  out Count: UINT): HRESULT; stdcall; external 'mf.dll';

function LooksVirtual(const AName: string): Boolean;
const
  Keys: array[0..10] of string = ('virtual', 'screen', 'snap camera', 'manycam', 'droidcam',
    'ndi', 'iriun', 'xsplit', 'epoccam', 'camo', 'nvidia broadcast');
var
  L, K: string;
begin
  L := LowerCase(AName);
  if (Pos('obs', L) = 1) or (Pos('streamlabs', L) = 1) then
    Exit(True);
  for K in Keys do
    if Pos(K, L) > 0 then
      Exit(True);
  Result := False;
end;

function EnumInner: TArray<TCamInfo>;
var
  Attr: IMFAttributesLite;
  Arr: PPointer;
  N, I, Len: UINT;
  Act: IMFActivateLite;
  P: PWideChar;
begin
  Result := nil;
  if Failed(MFCreateAttributes(Attr, 1)) then
    Exit;
  if Failed(Attr.SetGUID(MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE,
    MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE_VIDCAP_GUID)) then
    Exit;
  Arr := nil;
  N := 0;
  if Failed(MFEnumDeviceSources(Attr, Arr, N)) or (Arr = nil) then
    Exit;
  try
    SetLength(Result, N);
    for I := 0 to N - 1 do
    begin
      Result[I].Index := I;
      Result[I].Name := '(unknown)';
      Act := nil;
      // 열거자가 준 참조를 그대로 넘겨받는다(AddRef 없이 대입). Act 해제 시 짝이 맞는다.
      Pointer(Act) := PPointer(NativeUInt(Arr) + NativeUInt(I) * SizeOf(Pointer))^;
      P := nil;
      if Succeeded(Act.GetAllocatedString(MF_DEVSOURCE_ATTRIBUTE_FRIENDLY_NAME, P, Len)) and (P <> nil) then
      begin
        Result[I].Name := P;
        CoTaskMemFree(P);
      end;
      Result[I].IsVirtual := LooksVirtual(Result[I].Name);
      Act := nil;
    end;
  finally
    CoTaskMemFree(Arr);
  end;
end;

function EnumMsmfCameras: TArray<TCamInfo>;
begin
  Result := nil;
  if Failed(MFStartup(MF_VERSION, 0)) then
    Exit;
  try
    Result := EnumInner;   // COM 객체는 EnumInner 안에서 모두 해제된 뒤 MFShutdown 이 호출된다
  finally
    MFShutdown;
  end;
end;

end.
