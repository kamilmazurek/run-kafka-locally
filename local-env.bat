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
    echo   start       - Starts the environment in the background
    echo   stop        - Stops the environment without deleting data
    echo   clean       - Stops the environment and deletes volumes
    echo   status      - Shows the status of the containers
    echo   logs        - Tails the logs for all services
    echo   ksql        - Opens the interactive ksqlDB CLI
    echo   sample-data - Loads sample data into the environment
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

:sample-data
    echo Loading sample data via ksqlDB...

    IF NOT EXIST sample-data\sample-data.sql (
        echo Error: sample-data\sample-data.sql not found!
        EXIT /B 1
    )

    :: Do not load sample data twice, so that no duplicate messages are added (MORE converts line endings for FINDSTR)
    docker exec kafka kafka-topics --bootstrap-server localhost:9092 --list 2>nul | MORE | FINDSTR /X /C:"items" >nul

    IF %ERRORLEVEL% EQU 0 (
        echo Sample data topic already exists: items
        echo Skipping load. Run 'local-env clean' first to reset and reload ^(warning: this deletes local data^).
        EXIT /B 0
    )

    :: Pipe the file into the ksqldb container
    type sample-data\sample-data.sql | docker exec -i ksqldb-cli ksql http://ksqldb-server:8088

    :: Make sure messages were added
    docker exec kafka kafka-get-offsets --bootstrap-server localhost:9092 --topic items 2>nul | FINDSTR /R /C:"^items:0:[1-9]" >nul

    IF %ERRORLEVEL% NEQ 0 (
        echo.
        echo Error: Failed to load sample data. Is the environment running?
        EXIT /B 1
    )

    echo.
    echo Sample data loaded successfully!
    echo View it in AKHQ (http://localhost:8080) or run 'local-env ksql' and type: SELECT * FROM items EMIT CHANGES;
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
    ) ELSE IF /I "%COMMAND%"=="sample-data" (
        CALL :sample-data
    ) ELSE (
        CALL :help
    )

    EXIT /B %ERRORLEVEL%
