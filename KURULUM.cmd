@echo off
setlocal
pushd "%~dp0" || goto failed_directory

if not exist "app\requirements.txt" (
    echo HATA: app\requirements.txt bulunamadi.
    goto failed
)

set "PLS_PY=%CD%\.venv\Scripts\python.exe"
if exist "%PLS_PY%" goto dependencies

echo Projeye ozel Python sanal ortami olusturuluyor...
where py >nul 2>&1
if errorlevel 1 goto use_python
py -3 -m venv ".venv"
if errorlevel 1 goto failed
goto dependencies

:use_python
where python >nul 2>&1
if errorlevel 1 goto python_missing
python -m venv ".venv"
if errorlevel 1 goto failed

:dependencies
echo Python paketleri kontrol ediliyor...
"%PLS_PY%" -m pip --disable-pip-version-check --no-input install -r "app\requirements.txt"
if errorlevel 1 goto failed

echo.
echo Kurulum tamamlandi. Mevcut paketler yeniden kurulmaz.
echo Sanal ortam: .venv
popd
pause
exit /b 0

:python_missing
echo HATA: Python 3 bulunamadi. Once Python 3 kurun.
goto failed

:failed
echo.
echo Kurulum basarisiz. Yukaridaki hata mesajini kontrol edin.
popd
pause
exit /b 1

:failed_directory
echo HATA: Proje klasoru acilamadi.
pause
exit /b 1
