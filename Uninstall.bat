@echo off
setlocal
cd /d "%~dp0"
title Procedural Damage uninstaller
call "%~dp0find_gmod.cmd"
if not exist "%GMOD%\gameinfo.txt" echo Garry's Mod wasn't found. Nothing was changed.& goto end
tasklist | findstr /i "gmod.exe gmod_win64.exe hl2.exe" >nul && (echo Garry's Mod is running. Close it first.& goto end)
if exist "%GMOD%\addons\mapbreaker" rmdir /s /q "%GMOD%\addons\mapbreaker"
del /q "%GMOD%\lua\bin\gmsv_mapbreaker_win64.dll" "%GMOD%\lua\bin\gmcl_mapbreaker_win64.dll" 2>nul
echo Procedural Damage is gone. Other addons and modules were left alone.
:end
if not defined QUIET pause
