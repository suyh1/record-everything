@echo off
setlocal EnableExtensions DisableDelayedExpansion
pushd "%~dp0" || exit /b 1

set /p "sdk_version="<".flutter-version"
if defined FLUTTER_ROOT if exist "%FLUTTER_ROOT%\bin\flutter.bat" set "PATH=%FLUTTER_ROOT%\bin;%PATH%"
where.exe flutter.bat >nul 2>&1
if errorlevel 1 (
    if exist "%~d0\.cache\flutter-%sdk_version%\bin\flutter.bat" (
        set "FLUTTER_ROOT=%~d0\.cache\flutter-%sdk_version%"
        set "PATH=%~d0\.cache\flutter-%sdk_version%\bin;%PATH%"
    ) else if exist "%USERPROFILE%\.cache\flutter-%sdk_version%\bin\flutter.bat" (
        set "FLUTTER_ROOT=%USERPROFILE%\.cache\flutter-%sdk_version%"
        set "PATH=%USERPROFILE%\.cache\flutter-%sdk_version%\bin;%PATH%"
    )
)
where.exe flutter.bat >nul 2>&1
if errorlevel 1 (
    echo Flutter %sdk_version% is required. Set FLUTTER_ROOT to the SDK directory or add its bin directory to PATH. 1>&2
    goto :failed
)

call flutter.bat pub get --enforce-lockfile
if errorlevel 1 goto :failed
call flutter.bat run --debug --no-pub -d windows
if errorlevel 1 goto :failed
popd
exit /b 0

:failed
echo Preview could not start or finish. Run flutter doctor -v to check your Windows toolchain. 1>&2
if not defined CI pause
popd
exit /b 1
