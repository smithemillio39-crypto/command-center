@echo off
rem Quack Remote PC agent. Listens on port 8766 (Professor Quack keeps 8765).
rem Expose it with: tailscale serve --bg --https=8443 http://127.0.0.1:8766
cd /d "%~dp0"
set AGENT_PORT=8766
if not defined FFMPEG_PATH (
  for /d %%D in ("%LOCALAPPDATA%\Microsoft\WinGet\Packages\Gyan.FFmpeg_*\ffmpeg-*\bin") do (
    if exist "%%D\ffmpeg.exe" set "FFMPEG_PATH=%%D\ffmpeg.exe"
  )
)
if defined FFMPEG_PATH (
  echo Using ffmpeg: %FFMPEG_PATH%
) else (
  echo ffmpeg not found in WinGet packages. Set FFMPEG_PATH first.
)
node server.js
