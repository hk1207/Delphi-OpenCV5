param(
    [string]$Root = $PSScriptRoot,
    [string]$Dcc = "C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc64.exe",
    [string]$Cmake = "cmake",
    [string]$OpenCVDir = $env:OpenCV_DIR,
    [string]$BuildDir = "wrapper\build\win64",
    [string]$OutputDir = "bin"
)

$ErrorActionPreference = "Stop"
$Source = Join-Path $Root "source"
$Common = Join-Path $Root "samples\common"

if (-not [IO.Path]::IsPathRooted($BuildDir)) {
    $BuildDir = Join-Path $Root $BuildDir
}
if (-not [IO.Path]::IsPathRooted($OutputDir)) {
    $OutputDir = Join-Path $Root $OutputDir
}
$Bin = (New-Item -ItemType Directory -Path $OutputDir -Force).FullName

$Configure = @("-S", (Join-Path $Root "wrapper"), "-B", $BuildDir, "-A", "x64")
if ($OpenCVDir) {
    $Configure += "-DOpenCV_DIR=$((Resolve-Path -LiteralPath $OpenCVDir).Path)"
}
& $Cmake @Configure
if ($LASTEXITCODE -ne 0) { throw "CMake configuration failed ($LASTEXITCODE)." }

& $Cmake --build $BuildDir --config Release --parallel
if ($LASTEXITCODE -ne 0) { throw "C++ wrapper build failed ($LASTEXITCODE)." }

$Dcu = (New-Item -ItemType Directory -Path (Join-Path $BuildDir "dcu") -Force).FullName

$Projects = @(
    "samples\TestOpenCV5\TestOpenCV5.dpr",
    "samples\DemoOpenCV5\DemoOpenCV5.dpr",
    "samples\DemoObjdetect5\DemoObjdetect5.dpr",
    "samples\DemoWebcam5\DemoWebcam5.dpr",
    "samples\DemoFaceDetect5\DemoFaceDetect5.dpr",
    "samples\DemoWebcamFace5\DemoWebcamFace5.dpr",
    "samples\DemoRecordWebcam5\DemoRecordWebcam5.dpr",
    "samples\DemoOpticalFlow5\DemoOpticalFlow5.dpr",
    "samples\DemoWebcamFaceId5\DemoWebcamFaceId5.dpr",
    "samples\DemoCalibrate5\DemoCalibrate5.dpr",
    "samples\DemoMatch5\DemoMatch5.dpr",
    "samples\DemoDnn5\DemoDnn5.dpr",
    "samples\DemoMl5\DemoMl5.dpr",
    "samples\DemoTrack5\DemoTrack5.dpr",
    "samples\DemoHomography5\DemoHomography5.dpr",
    "samples\DemoTemplateMatch5\DemoTemplateMatch5.dpr",
    "samples\DemoStereoDepth5\DemoStereoDepth5.dpr",
    "samples\DemoContours5\DemoContours5.dpr",
    "samples\DemoCannyHough5\DemoCannyHough5.dpr",
    "samples\DemoImencode5\DemoImencode5.dpr",
    "samples\DemoVclPreview5\DemoVclPreview5.dpr",
    "samples\DemoFarneback5\DemoFarneback5.dpr",
    "samples\DemoDnnClassify5\DemoDnnClassify5.dpr",
    "samples\DemoDnnDetect5\DemoDnnDetect5.dpr",
    "samples\DemoDnnSegment5\DemoDnnSegment5.dpr",
    "samples\DemoDnnTextEast5\DemoDnnTextEast5.dpr",
    "samples\DemoDnnPpocr5\DemoDnnPpocr5.dpr",
    "samples\DemoPointCloud5\DemoPointCloud5.dpr",
    "samples\DemoSeamlessClone5\DemoSeamlessClone5.dpr",
    "samples\DemoTrackNano5\DemoTrackNano5.dpr",
    "samples\DemoHighguiCallbacks5\DemoHighguiCallbacks5.dpr",
    "samples\DemoFmxPreview5\DemoFmxPreview5.dpr"
)

foreach ($Proj in $Projects) {
    $Path = Join-Path $Root $Proj
    $ProjDir = Split-Path $Path -Parent
    Write-Host "Compiling $Proj..."
    Push-Location $ProjDir
    try {
        & $Dcc -Q "-E$Bin" "-NU$Dcu" "-U$Source;$Common" (Split-Path $Path -Leaf)
        if ($LASTEXITCODE -ne 0) { throw "Delphi build failed for $Proj ($LASTEXITCODE)." }
    } finally {
        Pop-Location
    }
}

Copy-Item -LiteralPath (Join-Path $BuildDir "Release\opencv_delphi_wrapper.dll") -Destination $Bin -Force
$RuntimeDlls = @(Get-Content -LiteralPath (Join-Path $BuildDir "opencv-runtime-Release.txt") | Where-Object { $_ })
foreach ($Dll in $RuntimeDlls) {
    Copy-Item -LiteralPath $Dll -Destination $Bin -Force
}
foreach ($RuntimeDir in ($RuntimeDlls | Split-Path -Parent | Sort-Object -Unique)) {
    Get-ChildItem -LiteralPath $RuntimeDir -Filter "opencv_videoio_*_64.dll" -File |
        Copy-Item -Destination $Bin -Force
}

Write-Host "Done. Bin: $Bin"
