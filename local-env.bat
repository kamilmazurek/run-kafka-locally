@echo off
SETLOCAL

:: Point Docker Compose to its configuration
SET "COMPOSE_FILE=docker\docker-compose.yml"

CALL :route "%~1"
EXIT /B %ERRORLEVEL%

:help
    echo.
    echo ========================================================
    echo   Local Environment Manager
    echo ========================================================
    echo Usage: local-env [command]
    echo.
    echo Commands:
    echo   start     - Starts the environment in the background
    echo   stop      - Stops the environment without deleting data
    echo   clean     - Stops the environment and deletes volumes
    echo   status    - Shows the status of the containers
    echo   logs      - Tails the logs for all services
    echo   ksql      - Opens the interactive ksqlDB CLI
    echo   seed-data - Loads seed data into the environment
    echo.
    EXIT /B 0

:start
    echo Starting local environment...
    docker compose up -d --wait

    IF %ERRORLEVEL% NEQ 0 (
        echo.
        echo Error: Failed to start the local environment.
        echo Please check if the Docker Desktop/daemon is running or run 'local-env logs' to see what went wrong.
        EXIT /B 1
    )

    echo.
    echo Environment is up!
    echo - Kafka Broker:    localhost:9092
    echo - Schema Registry: http://localhost:8081
    echo - AKHQ UI:         http://localhost:8080  (no login required)
    echo - ksqlDB Server:   http://localhost:8088
    echo.
    echo Type 'local-env help' to see available commands.
    EXIT /B 0

:stop
    echo Stopping local environment...
    docker compose down
    EXIT /B

:clean
    echo Stopping and deleting data volumes...
    docker compose down -v
    echo Environment cleaned up.
    EXIT /B

:status
    echo Container Status:
    docker compose ps
    EXIT /B

:logs
    echo Tailing logs (Press Ctrl+C to exit)...
    docker compose logs -f --tail=50
    EXIT /B

:ksql
    echo Opening ksqlDB CLI (type exit to quit)...
    docker exec -it ksqldb-cli ksql http://ksqldb-server:8088
    EXIT /B

:seed-data
    echo Loading seed data via ksqlDB...

    IF NOT EXIST seed-data\seed-data.sql (
        echo Error: seed-data\seed-data.sql not found!
        EXIT /B 1
    )

    :: Do not load seed data twice, so that no duplicate messages are added (MORE converts line endings for FINDSTR)
    docker exec kafka kafka-topics --bootstrap-server localhost:9092 --list 2>nul | MORE | FINDSTR /X /C:"seed-data-loaded" >nul

    IF %ERRORLEVEL% EQU 0 (
        echo Seed data is already loaded.
        echo Skipping load. To load it again, run 'local-env clean' ^(warning: this deletes local data^), 'local-env start' and 'local-env seed-data'.
        EXIT /B 0
    )

    :: Pipe the file into the ksqldb container
    SET "KSQL_OUTPUT=%TEMP%\local-env-seed-data-%RANDOM%.txt"
    type seed-data\seed-data.sql | docker exec -i ksqldb-cli ksql http://ksqldb-server:8088 > "%KSQL_OUTPUT%" 2>&1
    type "%KSQL_OUTPUT%"

    :: ksqlDB CLI exits with 0 even if a statement fails, but it prints errors in red
    FINDSTR /L /C:"[31m" "%KSQL_OUTPUT%" >nul
    SET "ERRORS_NOT_FOUND=%ERRORLEVEL%"
    DEL "%KSQL_OUTPUT%"

    IF %ERRORS_NOT_FOUND% EQU 0 (
        echo.
        echo Error: Failed to load seed data. See the ksqlDB output above.
        echo Some data may already be loaded. Run 'local-env clean' before trying again ^(warning: this deletes local data^).
        EXIT /B 1
    )

    :: Mark seed data as loaded
    docker exec kafka kafka-topics --bootstrap-server localhost:9092 --create --topic seed-data-loaded --partitions 1 --replication-factor 1 >nul 2>&1

    IF %ERRORLEVEL% NEQ 0 (
        echo.
        echo Error: Failed to load seed data. Is the environment running?
        EXIT /B 1
    )

    echo.
    echo Seed data loaded successfully!
    echo View it in AKHQ (http://localhost:8080) or query it using 'local-env ksql'.
    EXIT /B 0

:route
    SET "COMMAND=%~1"

    IF /I "%COMMAND%"=="start" (
        CALL :start
    ) ELSE IF /I "%COMMAND%"=="stop" (
        CALL :stop
    ) ELSE IF /I "%COMMAND%"=="clean" (
        CALL :clean
    ) ELSE IF /I "%COMMAND%"=="status" (
        CALL :status
    ) ELSE IF /I "%COMMAND%"=="logs" (
        CALL :logs
    ) ELSE IF /I "%COMMAND%"=="ksql" (
        CALL :ksql
    ) ELSE IF /I "%COMMAND%"=="seed-data" (
        CALL :seed-data
    ) ELSE (
        CALL :help
    )

    EXIT /B %ERRORLEVEL%
