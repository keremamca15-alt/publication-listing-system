@echo off
setlocal DisableDelayedExpansion
pushd "%~dp0" || exit /b 1
set "CHECK=import sys, venv; sys.exit(sys.version_info < (3, 10))"
set "PYTHON=.venv\Scripts\python.exe"
if exist "%PYTHON%" (
    "%PYTHON%" -c "%CHECK%" >nul 2>&1 && goto run
)
py -3 -c "%CHECK%" >nul 2>&1 && goto use_launcher
set "PYTHON=python"
"%PYTHON%" -c "%CHECK%" >nul 2>&1 && goto run
set "PYTHON=%LocalAppData%\Programs\Python\Python314\python.exe"
if exist "%PYTHON%" (
    "%PYTHON%" -c "%CHECK%" >nul 2>&1 && goto run
)

echo Python 3.10 or later is required. Opening the Python installer.
powershell.exe -NoProfile -Command ^
  "$ErrorActionPreference='Stop'; $ProgressPreference='SilentlyContinue';" ^
  "$exe=Join-Path $env:TEMP ([guid]::NewGuid().ToString()+'.exe');" ^
  "try { Invoke-WebRequest -UseBasicParsing 'https://www.python.org/ftp/python/3.14.11/python-3.14.11-amd64.exe' -OutFile $exe;" ^
  "if ((Get-FileHash -Algorithm SHA256 $exe).Hash -ne '6151191bc5710e215e92edd214056313415330105e563c8028b78054539dabae') { throw 'Invalid Python installer checksum.' };" ^
  "$p=Start-Process $exe -ArgumentList 'InstallAllUsers=0 Include_test=0' -PassThru -Wait; exit $p.ExitCode" ^
  " } finally { Remove-Item $exe -ErrorAction SilentlyContinue }"
if errorlevel 1 goto failed
if exist "%PYTHON%" goto run
py -3 -c "%CHECK%" >nul 2>&1 && goto use_launcher
echo Finish installing Python, then run Start.cmd again.
goto failed

:use_launcher
py -3 app\launcher.py %*
goto done

:run
"%PYTHON%" app\launcher.py %*

:done
if errorlevel 1 goto failed
popd
exit /b 0

:failed
echo Startup failed. Review the messages above.
popd
if "%~1"=="" pause
exit /b 1
