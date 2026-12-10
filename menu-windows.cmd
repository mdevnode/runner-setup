@echo off
rem Запуск меню-мастера menu-windows.ps1 (двойной клик или из cmd). Сам просит права администратора.
setlocal
chcp 65001 >nul
net session >nul 2>&1
if %errorlevel% neq 0 (
    echo Запрашиваю права администратора...
    powershell -NoProfile -Command "Start-Process -Verb RunAs -FilePath cmd.exe -ArgumentList '/c','\"%~f0\"'"
    exit /b
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0menu-windows.ps1" %*
set RC=%errorlevel%
if not "%RC%"=="0" pause
exit /b %RC%
