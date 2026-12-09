# Building

[← Documentation](README.md) · [Structure](project-structure.md) · [Components](components.md)

## Requirements

- **Windows 10/11**, x64
- **Embarcadero Delphi** (Win64), tested with Studio 37
- **OpenCV 5.0 or 5.1 Win64 SDK** with modules `dnn`, `videoio`, `highgui`, `objdetect`, `features`, `stereo`, `photo`, `stitching`, `ptcloud`
- **Visual Studio / MSVC**, **CMake ≥ 3.16**
- OpenCV DLLs (`opencv_world*.dll` or modules) — in `bin/` or `PATH`

## 1. C++ wrapper

```powershell
cd wrapper
cmake -B build -A x64 -D OpenCV_DIR=C:/opencv/opencv-5.0/build
cmake --build build --config Release
```

Or Visual Studio: `wrapper/build/opencv_delphi_wrapper.slnx` → **Release | x64**.

Output: `wrapper/build/Release/opencv_delphi_wrapper.dll` → copy to `bin/` together with OpenCV DLLs.

## 2. Delphi applications

```powershell
.\build_all.ps1
```

The script configures the wrapper using `OpenCV_DIR`, builds Win64 Release, and copies the SDK runtime DLLs next to the Delphi executables. To keep both versions available, use separate CMake build and output directories. Pass the SDK directory containing `OpenCVConfig.cmake`.

```powershell
.\build_all.ps1 -OpenCVDir 'C:\opencv\5.0\build' -BuildDir 'wrapper\build\5.0' -OutputDir 'bin\5.0'
.\build_all.ps1 -OpenCVDir 'C:\opencv\5.1\build' -BuildDir 'wrapper\build\5.1' -OutputDir 'bin51'
Push-Location bin
.\5.0\TestOpenCV5.exe -nopause
..\bin51\TestOpenCV5.exe -nopause
Pop-Location
```

Each executable loads the wrapper and OpenCV DLLs from its own directory. Run the samples with `bin/` as the working directory to share the existing models and images. The test banner reports the loaded OpenCV version.

On 5.0, `TCVNet.readNetFromTensorflow` loads TensorFlow models as before. On 5.1, it returns an empty network and `getLastOpenCVError` reports that the importer has been removed. Convert TensorFlow models to ONNX and call `readNetFromONNX`. The bundled EAST `.pb` model is for 5.0. On 5.1, pass an ONNX EAST model with `--model` or use the PPOCR sample.

**CI:**

```powershell
.\ci.ps1
```

Manual build (example):

```powershell
$dcc = "C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc64.exe"
$root = "D:\Work\Delphi\OpenCV\OpenCV 5.0"
$U = "-U""$root\source"""
$N = "-N""$root\samples\common"""

& $dcc -Q -E"$root\bin" $U "$root\samples\TestOpenCV5\TestOpenCV5.dpr"
& $dcc -Q -E"$root\bin" $U $N "$root\samples\DemoDnnPpocr5\DemoDnnPpocr5.dpr"
```

The default output directory is `bin/`. Run with `bin/` as the working directory so relative paths to `models\` and images work. Put CMake on `PATH` or pass `-Cmake` with the executable path.

### PoseCam5

Build `samples/PoseCam5/PoseCam5.dproj` in Delphi 13 as Win64 Release. To run with OpenCV 5.1, place `PoseCam5.exe` in `bin51/` alongside the 5.1 wrapper and OpenCV DLLs. Put `movenet_thunder.onnx` and `movenet_lightning.onnx` in `bin51/models/`. PoseCam5 resolves both model paths relative to the executable.

See [Demos and tests](demos.md) · [Models](models.md)

## Delphi packages

```powershell
.\build_package.ps1
# custom compiler path:
.\build_package.ps1 -Dcc "C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc64.exe"
```

Build order: **OpenCV5** → **OpenCV5Vcl** / **OpenCV5Fmx** → **OpenCV5Design** (design-time; may be skipped on IDE RTL link errors).

| Artifact | Directory |
|----------|-----------|
| `.bpl` | `bin\bpl\` |
| `.dcp` | `bin\dcp\` |
| `.dcu` (IDE) | `dcu\Win64\Release\` |

### IDE installation (Win64)

1. **Tools → Options → Delphi → Library → Library path** — add:
   - `…\OpenCV 5.0\source`
   - `…\OpenCV 5.0\bin\bpl`
   - `…\OpenCV 5.0\bin\dcp`
2. **Component → Install Packages** — `OpenCV5.bpl` (required), `OpenCV5Design.bpl` (Object Inspector), then `OpenCV5Vcl.bpl` and/or `OpenCV5Fmx.bpl`.

Applications can use `-Usource` (as in `build_all.ps1`) **or** installed BPLs. Design-time forms require registered components — see [Components](components.md).

### Multiple Delphi versions

- Single **`package/`** directory — shared `.dpk` and `.pas` files.
- **Separate build artifacts:** `.bpl`, `.dcp`, `.dcu` are **incompatible** across compiler versions (Studio 11, 12, 37, …).
- One version (Studio 37): `bin\bpl` and `bin\dcp` are enough.
- Multiple versions: use separate output dirs, e.g. `bin\D37\win64\bpl\`, with a dedicated Library path per IDE.
- `opencv_delphi_wrapper.dll` does **not** depend on Delphi version.

Components are **Win64 only** (`{$MESSAGE ERROR}` on Win32).

See [Troubleshooting → BPL](troubleshooting.md)
