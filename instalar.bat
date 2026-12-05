@echo off
setlocal
rem Uso: doble clic, o desde una terminal:  instalar.bat NombreServidor
rem ADVERTENCIA: borra y vuelve a crear la base bismac_dw.

cd /d "%~dp0"
set "SERVER=%~1"
if "%SERVER%"=="" set "SERVER=.\SQLEXPRESS"
rem Primera ruta que busca sql\ejecutar_todo.sql
set "DESTINO=C:\sql\bismac_dw\data\processed"

where sqlcmd >nul 2>nul
if errorlevel 1 goto sin_sqlcmd

echo Copiando los CSV a %DESTINO% ...
if not exist "%DESTINO%" mkdir "%DESTINO%"
copy /y "data\processed\*.csv" "%DESTINO%\" >nul
if errorlevel 1 goto sin_copia

echo Reconstruyendo bismac_dw en %SERVER% ...
sqlcmd -S "%SERVER%" -E -b -f 65001 -i "sql\ejecutar_todo.sql"
if errorlevel 1 goto fallo

echo LISTO. La base se creo correctamente.
pause
exit /b 0

:sin_sqlcmd
echo No se encontro sqlcmd. Instale las utilidades de linea de comandos de SQL Server.
pause
exit /b 1

:sin_copia
echo No se pudieron copiar los CSV. Descomprima todo el proyecto antes de ejecutar.
pause
exit /b 1

:fallo
echo FALLO. Copie el mensaje de error de arriba y envielo al grupo.
pause
exit /b 1
