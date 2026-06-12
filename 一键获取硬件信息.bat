@echo off
chcp 65001 >nul
title PC 硬件配置获取工具
echo ============================================================
echo   PC 硬件配置一键获取工具
echo ============================================================
echo.
echo 正在采集硬件信息，请稍候...

python "%~dp0get-hardware-info.py"

echo.
echo 按任意键退出...
pause >nul
