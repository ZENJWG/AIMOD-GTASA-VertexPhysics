@echo off
rem ============================================================
rem  VertexPhysics build script (self-contained, 2026-12-11)
rem
rem  Output : build\VertexPhysics.asi
rem  Log    : build\compile_all.log
rem
rem  Visual Studio : found with vswhere.       Override: set VSDIR=...
rem  plugin-sdk    : searched in this order.   Override: set PLUGIN_SDK=...
rem                    <project>\..\plugin-sdk-master
rem                    B:\plugin-sdk-master
rem  SDK library   : <sdk>\output\lib\Plugin.lib if it exists, otherwise
rem                  the needed SDK sources are compiled once into
rem                  build\sdk\plugin_sa_local.lib (delete it to rebuild).
rem
rem  Runtime is /MT (release CRT). The old /MTd (debug CRT, checked STL
rem  iterators, debug heap) was only needed for the prebuilt Plugin_d.lib
rem  and made the physics code noticeably slower.
rem
rem  NOTE: ASCII only -- cmd.exe would misread UTF-8 Chinese comments.
rem ============================================================
setlocal

set "BUILD_DIR=%~dp0"
for %%I in ("%BUILD_DIR%..") do set "ROOT=%%~fI"
set "LOG=%BUILD_DIR%compile_all.log"
echo === build %DATE% %TIME% === > "%LOG%"

rem ---------------- Visual Studio ----------------
if defined VSDIR goto :have_vs
set "VSWHERE=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
if not exist "%VSWHERE%" goto :vs_fallback
for /f "usebackq delims=" %%I in (`"%VSWHERE%" -latest -products * -property installationPath`) do set "VSDIR=%%I"
if defined VSDIR goto :have_vs
:vs_fallback
if exist "B:\Visual Studio\cache\VC\Auxiliary\Build\vcvarsall.bat" set "VSDIR=B:\Visual Studio\cache"
:have_vs
if not exist "%VSDIR%\VC\Auxiliary\Build\vcvarsall.bat" goto :no_vs
call "%VSDIR%\VC\Auxiliary\Build\vcvarsall.bat" x86 >nul 2>&1
if errorlevel 1 goto :no_vs
echo Visual Studio : %VSDIR%

rem ---------------- plugin-sdk ----------------
if defined PLUGIN_SDK goto :have_sdk
if exist "%ROOT%\..\plugin-sdk-master\plugin_sa" for %%I in ("%ROOT%\..\plugin-sdk-master") do set "PLUGIN_SDK=%%~fI"
if defined PLUGIN_SDK goto :have_sdk
if exist "B:\plugin-sdk-master\plugin_sa" set "PLUGIN_SDK=B:\plugin-sdk-master"
:have_sdk
if not exist "%PLUGIN_SDK%\plugin_sa" goto :no_sdk
echo plugin-sdk    : %PLUGIN_SDK%

set DEFS=/DGTASA /DPLUGIN_SGV_10US /DRW /DWIN32 /D_WINDOWS /D_CRT_SECURE_NO_WARNINGS /D_CRT_NON_CONFORMING_SWPRINTFS /D_SILENCE_CXX17_CODECVT_HEADER_DEPRECATION_WARNING /D_DX9_SDK_INSTALLED
set INCS="/I%PLUGIN_SDK%\plugin_sa" "/I%PLUGIN_SDK%\plugin_sa\game_sa" "/I%PLUGIN_SDK%\plugin_sa\game_sa\enums" "/I%PLUGIN_SDK%\plugin_sa\game_sa\rw" "/I%PLUGIN_SDK%\shared" "/I%PLUGIN_SDK%\shared\game" "/I%PLUGIN_SDK%\shared\dxsdk" "/I%PLUGIN_SDK%\safetyhook" "/I%PLUGIN_SDK%\hooking" "/I%PLUGIN_SDK%\injector" "/I%ROOT%\src"
set OPT=/nologo /c /MP /MT /EHsc /utf-8 /O2 /Ob2 /Oi /Gy /GS- /wd4073
set CXXFLAGS=%OPT% /TP /std:c++latest %DEFS% %INCS%
set CFLAGS=%OPT% /TC %DEFS% %INCS%

rem ---------------- SDK library ----------------
set "SDKLIB=%PLUGIN_SDK%\output\lib\Plugin.lib"
if exist "%SDKLIB%" goto :have_sdklib

set "SDKLIB=%BUILD_DIR%sdk\plugin_sa_local.lib"
if exist "%SDKLIB%" goto :have_sdklib

echo Building plugin-sdk library once (a few minutes)...
set "SDKOBJ=%BUILD_DIR%sdk\obj"
if not exist "%SDKOBJ%" mkdir "%SDKOBJ%"
del /q "%SDKOBJ%\*.obj" 2>nul

set "RSP=%BUILD_DIR%sdk\sources.rsp"
type nul > "%RSP%"
for /r "%PLUGIN_SDK%\plugin_sa" %%F in (*.cpp) do echo "%%F">> "%RSP%"
for /r "%PLUGIN_SDK%\shared" %%F in (*.cpp) do if /i not "%%~nxF"=="Audio.cpp" echo "%%F">> "%RSP%"
for /r "%PLUGIN_SDK%\hooking" %%F in (*.cpp) do echo "%%F">> "%RSP%"
echo "%PLUGIN_SDK%\safetyhook\safetyhook.cpp">> "%RSP%"

echo === compile plugin-sdk === >> "%LOG%"
rem First pass. A few SDK sources only compile inside the SDK's own
rem precompiled header (they use CVector / CPed without including them),
rem so failures here are retried below with CPed.h force-included.
cl %CXXFLAGS% /W1 "/Fo%SDKOBJ%\\" @"%RSP%" >> "%LOG%" 2>&1

set "RETRY=%BUILD_DIR%sdk\retry.rsp"
type nul > "%RETRY%"
for /f "usebackq delims=" %%F in ("%RSP%") do if not exist "%SDKOBJ%\%%~nF.obj" echo %%F>> "%RETRY%"
for %%R in ("%RETRY%") do if %%~zR==0 goto :sdk_compiled
echo === retry plugin-sdk sources with /FI CPed.h === >> "%LOG%"
cl %CXXFLAGS% /W1 /FI"CPed.h" "/Fo%SDKOBJ%\\" @"%RETRY%" >> "%LOG%" 2>&1
if errorlevel 1 goto :sdk_failed
:sdk_compiled
cl %CFLAGS% /W1 "/Fo%SDKOBJ%\\" "%PLUGIN_SDK%\safetyhook\Zydis.c" >> "%LOG%" 2>&1
if errorlevel 1 goto :sdk_failed

lib /nologo "/out:%SDKLIB%" "%SDKOBJ%\*.obj" >> "%LOG%" 2>&1
if errorlevel 1 goto :sdk_failed

:have_sdklib
echo SDK library   : %SDKLIB%

rem ---------------- VertexPhysics ----------------
set "OBJDIR=%BUILD_DIR%obj"
if not exist "%OBJDIR%" mkdir "%OBJDIR%"
del /q "%OBJDIR%\*.obj" 2>nul

echo Compiling VertexPhysics...
echo === compile VertexPhysics === >> "%LOG%"
cl %CXXFLAGS% /W3 "/Fo%OBJDIR%\\" "%ROOT%\src\main.cpp" "%ROOT%\src\physics\GeometryPhysics.cpp" "%ROOT%\src\physics\EntityPhysics.cpp" "%ROOT%\src\physics\WorldCollision.cpp" "%ROOT%\src\physics\GeometryCloneTest.cpp" "%ROOT%\src\physics\AtomicCloneTest.cpp" >> "%LOG%" 2>&1
if errorlevel 1 goto :compile_failed

echo Linking...
echo === link === >> "%LOG%"
link /nologo /dll /machine:X86 /INCREMENTAL:NO /OPT:REF /OPT:ICF "/out:%BUILD_DIR%VertexPhysics.asi" "/implib:%OBJDIR%\VertexPhysics.lib" "%OBJDIR%\*.obj" "%SDKLIB%" "%PLUGIN_SDK%\shared\dxsdk\d3dx9.lib" "%PLUGIN_SDK%\shared\dxsdk\d3d9.lib" kernel32.lib user32.lib gdi32.lib winmm.lib shell32.lib ole32.lib oleaut32.lib uuid.lib advapi32.lib shlwapi.lib psapi.lib >> "%LOG%" 2>&1
if errorlevel 1 goto :link_failed

echo OK: %BUILD_DIR%VertexPhysics.asi
exit /b 0

:no_vs
echo ERROR: Visual Studio C++ x86 tools not found. Install "Desktop development with C++" or set VSDIR.
exit /b 1

:no_sdk
echo ERROR: plugin-sdk not found. Put plugin-sdk-master next to this project or set PLUGIN_SDK.
exit /b 1

:sdk_failed
del /q "%SDKLIB%" 2>nul
echo ERROR: plugin-sdk library build failed. See %LOG%
exit /b 2

:compile_failed
echo ERROR: compile failed. See %LOG%
exit /b 2

:link_failed
echo ERROR: link failed. See %LOG%
exit /b 3
