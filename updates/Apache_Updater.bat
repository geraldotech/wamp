@echo off
setlocal EnableExtensions DisableDelayedExpansion
chcp 65001 >nul
title Apache Updater 1.0 by GeraldoDev

rem CONFIGURACAO: 0 = pular teste httpd.exe -t; 1 = executar o teste.
set "VALIDAR_CONFIG=0"

rem Layout: WAMP\updates\update_apache.bin\update_apache.bat
rem         WAMP\updates\update_apache.bin\apache_bin\httpd.exe
rem         WAMP\Apache24\bin and WAMP\php\*.dll

rem Procura a raiz WAMP subindo a partir da pasta real deste arquivo.
rem Independe do diretorio atual (incluindo executar como administrador).
set "WAMP_ROOT="
set "SEARCH_DIR=%~dp0"
:SEARCH_WAMP
if exist "%SEARCH_DIR%Apache24\conf\httpd.conf" (
  set "WAMP_ROOT=%SEARCH_DIR%"
  goto :WAMP_FOUND
)
for %%I in ("%SEARCH_DIR%..") do set "PARENT_DIR=%%~fI\"
if /I "%PARENT_DIR%"=="%SEARCH_DIR%" goto :WAMP_NOT_FOUND
set "SEARCH_DIR=%PARENT_DIR%"
goto :SEARCH_WAMP

:WAMP_NOT_FOUND
echo [ERRO] Nao encontrei Apache24\conf\httpd.conf na pasta do .bat nem nas pastas superiores.
echo [INFO] Pasta do script: "%~dp0"
echo [INFO] Coloque este .bat dentro de WAMP\updates\update_apache.bin\.
goto :END

:WAMP_FOUND
rem Remover barra final da raiz, preservando caminhos de unidade.
for %%I in ("%WAMP_ROOT%.") do set "WAMP_ROOT=%%~fI"
set "APACHE_DIR=%WAMP_ROOT%\Apache24"
set "CURRENT_BIN=%APACHE_DIR%\bin"
set "BACKUP_BIN=%APACHE_DIR%\bin_old"
set "NEW_BIN=%~dp0apache_bin"
set "PHP_DIR=%WAMP_ROOT%\php"
set "SERVICE=Apache2.4"
set "UPDATE_STARTED=0"
set "SUCCESS=0"
set "ALREADY_UPDATED=0"

fltmc >nul 2>&1
if errorlevel 1 (
  echo [ERRO] Execute este .bat como administrador.
  goto :END
)

if not exist "%APACHE_DIR%\conf\httpd.conf" (
  echo [ERRO] Apache nao encontrado em "%APACHE_DIR%".
  goto :END
)
if not exist "%CURRENT_BIN%\httpd.exe" (
  echo [ERRO] Apache atual nao encontrado em "%CURRENT_BIN%".
  goto :END
)
if not exist "%NEW_BIN%\httpd.exe" (
  echo [ERRO] Coloque o conteudo da pasta bin do Apache novo em "%NEW_BIN%".
  goto :END
)
if not exist "%PHP_DIR%\libssh2.dll" (
  echo [ERRO] Nao encontrado: "%PHP_DIR%\libssh2.dll".
  goto :END
)
if not exist "%PHP_DIR%\libsasl.dll" (
  echo [ERRO] Nao encontrado: "%PHP_DIR%\libsasl.dll".
  goto :END
)
sc query "%SERVICE%" >nul 2>&1
if errorlevel 1 (
  echo [ERRO] Servico "%SERVICE%" nao encontrado.
  goto :END
)

rem Consulta as versoes reais dos executaveis, sem depender do nome das pastas.
call :GET_VERSION "%CURRENT_BIN%\httpd.exe" CURRENT_VERSION
call :GET_VERSION "%NEW_BIN%\httpd.exe" NEW_VERSION

echo.
echo =============================================
echo       Apache Updater 1.0 by GeraldoDev
echo =============================================
echo WAMP:    %WAMP_ROOT%
echo Apache:  %APACHE_DIR%
echo PHP:     %PHP_DIR%
echo Origem:  %NEW_BIN%
echo.
echo Apache instalado:  %CURRENT_VERSION%
echo Apache disponivel: %NEW_VERSION%
echo.

if /I not "%CURRENT_VERSION%"=="DESCONHECIDA" if /I not "%NEW_VERSION%"=="DESCONHECIDA" if /I "%CURRENT_VERSION%"=="%NEW_VERSION%" goto :UP_TO_DATE

if exist "%BACKUP_BIN%" (
  echo [ERRO] Ja existe "%BACKUP_BIN%".
  echo [INFO] Preserve ou renomeie esse backup antes de atualizar.
  goto :END
)
if /I "%CURRENT_VERSION%"=="DESCONHECIDA" (
  echo [ERRO] Nao foi possivel ler a versao instalada.
  echo [DIAGNOSTICO] Execute manualmente:
  echo "%CURRENT_BIN%\httpd.exe" -v
  goto :END
)
if /I "%NEW_VERSION%"=="DESCONHECIDA" (
  echo [ERRO] Nao foi possivel ler a versao do pacote local.
  echo [DIAGNOSTICO] Execute manualmente:
  echo "%NEW_BIN%\httpd.exe" -v
  goto :END
)
choice /C SN /M "Confirmar atualizacao do Apache"
if errorlevel 2 goto :END

echo [1/5] Parando servico %SERVICE%...
sc query "%SERVICE%" | findstr /C:"STOPPED" >nul
if errorlevel 1 (
  net stop "%SERVICE%"
  if errorlevel 1 (
    echo [ERRO] Nao foi possivel parar o servico.
    goto :END
  )
)
call :WAIT_SERVICE STOPPED
if errorlevel 1 (
  echo [ERRO] O servico nao parou. Nenhum arquivo foi substituido.
  goto :END
)

echo [2/5] Criando backup bin_old...
move "%CURRENT_BIN%" "%BACKUP_BIN%" >nul
if errorlevel 1 (
  echo [ERRO] Falha ao renomear a pasta bin.
  goto :RECOVER_SERVICE
)
set "UPDATE_STARTED=1"

echo [3/5] Copiando nova pasta bin...
robocopy "%NEW_BIN%" "%CURRENT_BIN%" /E /R:1 /W:1 /NFL /NDL /NJH /NJS
if errorlevel 8 (
  echo [ERRO] Falha na copia do novo binario.
  goto :ROLLBACK
)

echo [4/5] Copiando DLLs do PHP...
copy /Y "%PHP_DIR%\libssh2.dll" "%CURRENT_BIN%\libssh2.dll" >nul
if errorlevel 1 goto :DLL_FAILURE
copy /Y "%PHP_DIR%\libsasl.dll" "%CURRENT_BIN%\libsasl.dll" >nul
if errorlevel 1 goto :DLL_FAILURE

if "%VALIDAR_CONFIG%"=="1" (
  echo [5/5] Verificando configuracao com httpd.exe -t...
  "%CURRENT_BIN%\httpd.exe" -t -f "%APACHE_DIR%\conf\httpd.conf" -d "%APACHE_DIR%"
  if errorlevel 1 (
    echo [ERRO] Teste de configuracao falhou.
    goto :ROLLBACK
  )
) else (
  echo [5/5] Verificacao httpd.exe -t ignorada. VALIDAR_CONFIG=0
)

echo Iniciando %SERVICE%...
net start "%SERVICE%"
if errorlevel 1 (
  echo [ERRO] Falha ao iniciar o Apache novo.
  goto :ROLLBACK
)
call :WAIT_SERVICE RUNNING
if errorlevel 1 (
  echo [ERRO] O Apache nao permaneceu em execucao.
  goto :ROLLBACK
)
echo.
echo [VERIFICACAO FINAL] Conferindo versao instalada apos o reinicio...
call :GET_VERSION "%CURRENT_BIN%\httpd.exe" VERIFIED_VERSION
echo Versao anterior:  %CURRENT_VERSION%
echo Versao esperada:  %NEW_VERSION%
echo Versao instalada: %VERIFIED_VERSION%
if /I not "%VERIFIED_VERSION%"=="%NEW_VERSION%" (
  echo [ERRO] Versao instalada nao confere com o pacote de atualizacao.
  goto :ROLLBACK
)
sc query "%SERVICE%" | findstr /C:"RUNNING" >nul
if errorlevel 1 (
  echo [ERRO] O servico nao esta em execucao na verificacao final.
  goto :ROLLBACK
)
set "SUCCESS=1"
echo.
echo [OK] Versao do Apache confirmada: %VERIFIED_VERSION%
echo [OK] Servico %SERVICE% em execucao.
echo [OK] Atualizacao concluida com sucesso.
echo [INFO] Backup anterior preservado em: "%BACKUP_BIN%"
goto :END

:UP_TO_DATE
set "ALREADY_UPDATED=1"
echo [OK] Seu Apache ja esta atualizado com a versao local: %CURRENT_VERSION%.
echo [INFO] Nenhuma alteracao foi realizada e o servico nao foi interrompido.
goto :END

:DLL_FAILURE
echo [ERRO] Falha ao copiar DLL do PHP.
goto :ROLLBACK

:ROLLBACK
echo.
echo [ROLLBACK] Restaurando Apache anterior...
net stop "%SERVICE%" >nul 2>&1
call :WAIT_SERVICE STOPPED
if errorlevel 1 (
  echo [CRITICO] Nao foi possivel parar o servico. Restauracao manual necessaria.
  goto :END
)
if exist "%CURRENT_BIN%" (
  rmdir /S /Q "%CURRENT_BIN%"
  if exist "%CURRENT_BIN%" (
    echo [CRITICO] Nao foi possivel excluir a nova pasta bin. Restauracao manual necessaria.
    goto :END
  )
)
move "%BACKUP_BIN%" "%CURRENT_BIN%" >nul
if errorlevel 1 (
  echo [CRITICO] Nao foi possivel restaurar bin_old. Restauracao manual necessaria.
  goto :END
)
:RECOVER_SERVICE
echo Reiniciando o Apache antigo...
net start "%SERVICE%"
if errorlevel 1 (
  echo [CRITICO] O Apache antigo nao iniciou. Confira o Event Viewer e os logs.
) else (
  call :WAIT_SERVICE RUNNING
  if errorlevel 1 (
    echo [AVISO] Verifique o servico: nao foi confirmado como RUNNING.
  ) else (
    echo [OK] Apache antigo restaurado e em execucao.
  )
)
goto :END

:GET_VERSION
rem Execute httpd.exe -v inside its own directory. This avoids
rem cmd.exe nested-quote issues when FOR /F launches a command.
setlocal DisableDelayedExpansion
set "DETECTED_VERSION=DESCONHECIDA"
if not exist "%~1" goto :GET_VERSION_DONE
pushd "%~dp1" >nul 2>&1
if errorlevel 1 goto :GET_VERSION_DONE
for /f "tokens=3" %%V in ('.\httpd.exe -v 2^>nul ^| findstr /B /C:"Server version:"') do (
  for /f "tokens=2 delims=/" %%X in ("%%V") do set "DETECTED_VERSION=%%X"
)
popd
:GET_VERSION_DONE
endlocal & set "%~2=%DETECTED_VERSION%"
exit /b 0

:WAIT_SERVICE
rem Aguarda ate 30 segundos por transicao de estado.
set "EXPECTED_STATE=%~1"
for /L %%N in (1,1,30) do (
  sc query "%SERVICE%" | findstr /C:"%EXPECTED_STATE%" >nul && exit /b 0
  timeout /t 1 /nobreak >nul
)
exit /b 1

:END
echo.
if "%SUCCESS%"=="1" (
  echo Resultado: SUCESSO
) else if "%ALREADY_UPDATED%"=="1" (
  echo Resultado: JA ATUALIZADO
) else (
  echo Resultado: NAO CONCLUIDO - verifique as mensagens acima.
)
pause
endlocal
