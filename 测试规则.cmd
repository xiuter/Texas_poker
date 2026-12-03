@echo off
setlocal
set "PROJECT_DIR=%~dp0."
set "GODOT_CONSOLE=D:\Godot_v4.6.2-stable_win64.exe\Godot_v4.6.2-stable_win64_console.exe"

if not exist "%PROJECT_DIR%\project.godot" goto missing_project
if not exist "%GODOT_CONSOLE%" goto missing_engine
set "TEST_LOG_DIR=%PROJECT_DIR%\.godot\demo_test_logs"
if not exist "%TEST_LOG_DIR%" mkdir "%TEST_LOG_DIR%"
if not exist "%TEST_LOG_DIR%" goto cache_failed

set "TEST_STAGE=resource import"
set "STEP_LOG=%TEST_LOG_DIR%\import.log"
echo [1/6] Importing project resources...
call :run_godot --headless --path "%PROJECT_DIR%" --import
if not "%ERRORLEVEL%"=="0" goto test_failed

set "TEST_STAGE=tests/test_evaluator.gd"
set "STEP_LOG=%TEST_LOG_DIR%\evaluator.log"
echo [2/6] Testing poker evaluation...
call :run_godot --headless --path "%PROJECT_DIR%" --script res://tests/test_evaluator.gd
if not "%ERRORLEVEL%"=="0" goto test_failed

set "TEST_STAGE=tests/test_game.gd"
set "STEP_LOG=%TEST_LOG_DIR%\game.log"
echo [3/6] Testing game rules...
call :run_godot --headless --path "%PROJECT_DIR%" --script res://tests/test_game.gd
if not "%ERRORLEVEL%"=="0" goto test_failed

set "TEST_STAGE=tests/test_ui.gd"
set "STEP_LOG=%TEST_LOG_DIR%\ui.log"
echo [4/6] Testing interface integration...
call :run_godot --headless --path "%PROJECT_DIR%" --script res://tests/test_ui.gd
if not "%ERRORLEVEL%"=="0" goto test_failed

set "TEST_STAGE=tests/test_draft_game.gd"
set "STEP_LOG=%TEST_LOG_DIR%\draft_game.log"
echo [5/6] Testing draft-mode game rules...
call :run_godot --headless --path "%PROJECT_DIR%" --script res://tests/test_draft_game.gd
if not "%ERRORLEVEL%"=="0" goto test_failed

set "TEST_STAGE=tests/test_draft_ui.gd"
set "STEP_LOG=%TEST_LOG_DIR%\draft_ui.log"
echo [6/6] Testing draft-mode interface integration...
call :run_godot --headless --path "%PROJECT_DIR%" --script res://tests/test_draft_ui.gd
if not "%ERRORLEVEL%"=="0" goto test_failed

echo.
echo PASS: All six checks completed successfully.
if /i "%~1"=="--no-pause" exit /b 0
pause
exit /b 0

:missing_project
echo ERROR: project.godot was not found next to this test launcher.
if /i "%~1"=="--no-pause" exit /b 2
pause
exit /b 2

:missing_engine
echo ERROR: Godot 4.6.2 console executable was not found.
echo Expected: "%GODOT_CONSOLE%"
echo Edit the engine path in this file to match your installation.
if /i "%~1"=="--no-pause" exit /b 2
pause
exit /b 2

:test_failed
set "TEST_EXIT=%ERRORLEVEL%"
echo.
echo FAIL: %TEST_STAGE% exited with code %TEST_EXIT%.
echo Log: "%STEP_LOG%"
if /i "%~1"=="--no-pause" exit /b %TEST_EXIT%
pause
exit /b %TEST_EXIT%

:cache_failed
echo ERROR: The test log folder could not be created.
echo Check that the project folder is writable.
if /i "%~1"=="--no-pause" exit /b 2
pause
exit /b 2

:run_godot
"%GODOT_CONSOLE%" %* > "%STEP_LOG%" 2>&1
set "STEP_EXIT=%ERRORLEVEL%"
type "%STEP_LOG%"
if not "%STEP_EXIT%"=="0" exit /b %STEP_EXIT%
findstr /c:"ERROR:" "%STEP_LOG%" >nul
if errorlevel 1 exit /b 0
exit /b 1
