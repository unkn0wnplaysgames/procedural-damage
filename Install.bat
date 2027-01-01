@echo off
setlocal
cd /d "%~dp0"
title Procedural Damage installer
call "%~dp0find_gmod.cmd"
if not defined GMOD (
  echo Garry's Mod wasn't found. Drag your "garrysmod" folder in here and press Enter:
  set /p "GMOD="
)
if defined GMOD set "GMOD=%GMOD:"=%"
if not exist "%GMOD%\gameinfo.txt" echo That is not a garrysmod folder. Nothing was changed.& goto end
tasklist | findstr /i "gmod.exe gmod_win64.exe hl2.exe" >nul && (echo Garry's Mod is running. Close it first, then start this again.& goto end)
echo Installing to %GMOD%
if exist "%GMOD%\addons\mapbreaker" rmdir /s /q "%GMOD%\addons\mapbreaker"
xcopy /e /i /q /y "files\mapbreaker" "%GMOD%\addons\mapbreaker" >nul || goto bad
if not exist "%GMOD%\lua\bin" mkdir "%GMOD%\lua\bin"
copy /y "files\bin\gmsv_mapbreaker_win64.dll" "%GMOD%\lua\bin\" >nul || goto bad
copy /y "files\bin\gmcl_mapbreaker_win64.dll" "%GMOD%\lua\bin\" >nul || goto bad
echo Done. The DLL needs the 64-bit version of the game (Steam, Properties, Betas, x86-64).
goto end
:bad
echo Something couldn't be copied. Is the game closed?
:end
if not defined QUIET pause
