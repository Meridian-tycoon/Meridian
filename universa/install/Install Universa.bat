@echo off
rem Double-click this on Windows to install Universa (no admin needed).
powershell -NoProfile -ExecutionPolicy Bypass -Command "iwr -UseBasicParsing https://raw.githubusercontent.com/Meridian-tycoon/Meridian/main/universa/install/install.ps1 | iex"
if errorlevel 1 pause
