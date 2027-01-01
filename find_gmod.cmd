rem Sets GMOD to the garrysmod folder. Used by Install.bat and Uninstall.bat.
if defined GMOD goto :eof
set "STEAM="
for /f "tokens=2,*" %%a in ('reg query "HKCU\Software\Valve\Steam" /v SteamPath 2^>nul ^| findstr "SteamPath"') do set "STEAM=%%b"
if not defined STEAM goto :eof
set "STEAM=%STEAM:/=\%"
if exist "%STEAM%\steamapps\common\GarrysMod\garrysmod\gameinfo.txt" set "GMOD=%STEAM%\steamapps\common\GarrysMod\garrysmod"
if defined GMOD goto :eof
for /f "usebackq tokens=1,2 delims=	 " %%a in ("%STEAM%\steamapps\libraryfolders.vdf") do if /i "%%~a"=="path" call :try "%%~b"
goto :eof
:try
set "LIB=%~1"
set "LIB=%LIB:\\=\%"
if exist "%LIB%\steamapps\common\GarrysMod\garrysmod\gameinfo.txt" set "GMOD=%LIB%\steamapps\common\GarrysMod\garrysmod"
goto :eof
