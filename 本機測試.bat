@echo off
rem 一鍵安裝與設定：開啟主視窗（會要求系統管理員權限）
start "" powershell -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0app.ps1"
