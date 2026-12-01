@echo off
REM 辰光 Agent 平台 - 一键启动（使用 8090 端口，避开 NI Application Web Server 占用的 8080）
set "BACKEND_PORT=8090"
call "%~dp0start.bat"
