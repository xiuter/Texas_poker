@echo off
setlocal
set "PROJECT_DIR=%~dp0."
set "GODOT_GUI=D:\Godot_v4.6.2-stable_win64.exe\Godot_v4.6.2-stable_win64.exe"
set "GODOT_CONSOLE=D:\Godot_v4.6.2-stable_win64.exe\Godot_v4.6.2-stable_win64_console.exe"

if not exist "%PROJECT_DIR%\project.godot" goto missing_project
if not exist "%GODOT_GUI%" goto missing_engine
if not exist "%GODOT_CONSOLE%" goto missing_engine
if not exist "%PROJECT_DIR%\.godot" mkdir "%PROJECT_DIR%\.godot"
if not exist "%PROJECT_DIR%\.godot" goto cache_failed
set "IMPORT_LOG=%PROJECT_DIR%\.godot\launcher_import.log"

echo Importing project resources...
"%GODOT_CONSOLE%" --headless --path "%PROJECT_DIR%" --import > "%IMPORT_LOG%" 2>&1
set "RUN_EXIT=%ERRORLEVEL%"
type "%IMPORT_LOG%"
if not "%RUN_EXIT%"=="0" goto import_failed
findstr /c:"ERROR:" "%IMPORT_LOG%" >nul
if errorlevel 1 goto launch_game
set "RUN_EXIT=1"
goto import_failed

:launch_game
echo Opening the game window...
"%GODOT_GUI%" --path "%PROJECT_DIR%"
set "RUN_EXIT=%ERRORLEVEL%"
if not "%RUN_EXIT%"=="0" goto run_failed
exit /b 0

:missing_project
echo ERROR: project.godot was not found next to this launcher.
echo Keep this file in the game project folder.
pause
exit /b 2

:missing_engine
echo ERROR: Godot 4.6.2 was not found at the configured location.
echo Expected GUI: "%GODOT_GUI%"
echo Expected console: "%GODOT_CONSOLE%"
echo Edit the engine paths in this file, or open project.godot in Godot.
pause
exit /b 2

:import_failed
echo ERROR: Resource import failed. See the details above.
echo Import log: "%IMPORT_LOG%"
pause
exit /b %RUN_EXIT%

:cache_failed
echo ERROR: The project cache folder could not be created.
echo Check that the project folder is writable.
pause
exit /b 2

:run_failed
echo ERROR: The game exited with code %RUN_EXIT%.
pause
exit /b %RUN_EXIT%
