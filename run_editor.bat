@echo off
rem 以 bin 为工作目录启动 Pilot 编辑器（asset / PilotEditor.ini 都用相对路径）
setlocal
cd /d "%~dp0bin"
if not exist PilotEditor.exe (
  echo [错误] 找不到 bin\PilotEditor.exe，请先按 DEPLOY_HW03.md 里的命令构建。
  pause
  exit /b 1
)
start "" PilotEditor.exe
