@echo off
chcp 936 >nul 2>nul
setlocal EnableDelayedExpansion
cd /d "%~dp0"

set "ROOT=%CD%"
set "PY=%ROOT%\.venv\Scripts\python.exe"
REM 与 Python 3.x 默认控制台编码一致（GBK 下为 gbk），避免中文乱码
set "PYTHONIOENCODING=gbk"

REM 可覆盖的服务端口（本机 8080 可能被 NI Application Web Server 等程序占用，
REM 可 set BACKEND_PORT=8090 后运行本脚本，或双击 start_8090.bat）
if not defined BACKEND_PORT set "BACKEND_PORT=8080"
if not defined FRONTEND_PORT set "FRONTEND_PORT=5173"

echo ================================================
echo   辰光 Agent 平台 - 一键启动
echo   数据库: SQLite    缓存: fakeredis  (无需 Docker)
echo   后端端口: %BACKEND_PORT%    前端端口: %FRONTEND_PORT%
echo ================================================
echo.

REM ==================== 1. Python 环境 ====================
echo [1/5] 检查 Python 环境 ...
set "SYS_PY="
where python >nul 2>&1
if not errorlevel 1 (
    set "SYS_PY=python"
) else (
    where py >nul 2>&1
    if not errorlevel 1 set "SYS_PY=py -3"
)

if not defined SYS_PY (
    echo.
    echo [错误] 未检测到 Python。请安装 Python 3.10 或更高版本，
    echo        安装时勾选 "Add Python to PATH"。
    echo.
    pause
    exit /b 1
)

REM 虚拟环境损坏检测（例如 .venv 从别的机器拷贝而来，其 pyvenv.cfg
REM 仍指向原机器的 Python 解释器路径）。能正常导入依赖才算可用。
set "VENV_OK=0"
if exist "%PY%" (
    "%PY%" -c "import fastapi, uvicorn, aiosqlite, fakeredis, alembic, sqlalchemy, minio" >nul 2>&1
    if not errorlevel 1 set "VENV_OK=1"
)
if "!VENV_OK!"=="1" (
    echo       虚拟环境可用
) else (
    if exist "%ROOT%\.venv" (
        echo       虚拟环境缺失或损坏（可能来自其他机器），正在重建 .venv ...
        rmdir /s /q "%ROOT%\.venv"
    ) else (
        echo       首次运行，正在创建虚拟环境 .venv ...
    )
    %SYS_PY% -m venv "%ROOT%\.venv"
    if errorlevel 1 (
        echo.
        echo [错误] 虚拟环境创建失败，请确认 Python 安装完整。
        pause
        exit /b 1
    )
    echo       虚拟环境已重建
)

REM ==================== 2. 依赖检查 ====================
echo [2/5] 检查依赖 ...
"%PY%" -c "import fastapi, uvicorn, aiosqlite, fakeredis, alembic, sqlalchemy, minio" >nul 2>&1
if errorlevel 1 (
    echo       正在安装依赖（首次运行可能需要几分钟） ...
    "%PY%" -m pip install -r requirements.txt
    if errorlevel 1 (
        echo.
        echo [错误] 依赖安装失败。可尝试切换国内镜像源后重试：
        echo        pip config set global.index-url https://pypi.tuna.tsinghua.edu.cn/simple
        echo.
        pause
        exit /b 1
    )
)
echo       依赖检查通过

REM ==================== 3. 数据库 ====================
echo [3/5] 准备数据库 ...
"%PY%" bootstrap_db.py
if errorlevel 1 (
    echo.
    echo [错误] 数据库初始化失败，请查看上方日志。
    pause
    exit /b 1
)

REM ==================== 4. 前端依赖 ====================
echo [4/5] 检查前端依赖 ...
if not exist "%ROOT%\app\node_modules" (
    echo       首次运行，正在安装 npm 依赖（请耐心等待） ...
    pushd "%ROOT%\app"
    call npm.cmd install
    popd
    if errorlevel 1 (
        echo.
        echo [错误] npm 依赖安装失败。请确认已安装 Node.js 18 或更高版本
        echo        （旧版 Node 14 无法运行 Vite 5 以上，会报 SyntaxError: ??=）。
        echo        下载地址: https://nodejs.org/
        pause
        exit /b 1
    )
) else (
    echo       前端依赖已就绪
)

REM 后端端口非默认 8080 时，同步前端 API 地址（.env.local 已被 git 忽略）
if not "%BACKEND_PORT%"=="8080" (
    echo       后端使用端口 %BACKEND_PORT%，同步更新前端 API 地址 ...
    echo VITE_API_BASE=http://localhost:%BACKEND_PORT%/api/v1> "%ROOT%\app\.env.local"
    echo VITE_USE_MOCK=false>> "%ROOT%\app\.env.local"
)

REM ==================== 5. 启动服务 ====================
echo [5/5] 启动服务 ...

call :port_busy %BACKEND_PORT%
if "!BUSY!"=="1" (
    echo       端口 %BACKEND_PORT% 已被占用，请关闭占用进程或 set BACKEND_PORT=其他端口 后重试
    echo.
    pause
    exit /b 1
) else (
    start "辰光Agent-后端 %BACKEND_PORT%" cmd /k "cd /d ""%ROOT%"" && ""%PY%"" -m uvicorn src.main:app --host 127.0.0.1 --port %BACKEND_PORT%"
    echo       后端启动中 ...
)

call :port_busy %FRONTEND_PORT%
if "!BUSY!"=="1" (
    echo       端口 %FRONTEND_PORT% 已被占用，请关闭占用进程或 set FRONTEND_PORT=其他端口 后重试
    echo.
    pause
    exit /b 1
) else (
    start "辰光Agent-前端 %FRONTEND_PORT%" cmd /k "cd /d ""%ROOT%\app"" && npm.cmd run dev"
    echo       前端启动中 ...
)

echo.
echo       等待服务就绪 ...
"%PY%" wait_ready.py %BACKEND_PORT% %FRONTEND_PORT% 120
set "READY=!ERRORLEVEL!"

echo.
echo ================================================
echo   后端 API 文档: http://localhost:%BACKEND_PORT%/docs
echo   后端健康检查:  http://localhost:%BACKEND_PORT%/health
echo   前端界面:      http://localhost:%FRONTEND_PORT%
echo   默认账号:      admin / 123456
echo.
if "!READY!"=="0" (
    echo   启动完成，正在打开浏览器 ...
    start "" "http://localhost:%FRONTEND_PORT%"
) else (
    echo   部分服务未能就绪，请查看各服务窗口中的错误日志排查。
)
echo.
echo   停止服务请直接关闭对应的服务窗口
echo ================================================
echo.
pause
exit /b 0

REM ==================== 子程序：检测端口占用 ====================
:port_busy
set "BUSY=0"
netstat -ano | findstr /R /C:":%~1 .*LISTENING" >nul 2>&1
if not errorlevel 1 set "BUSY=1"
exit /b 0
