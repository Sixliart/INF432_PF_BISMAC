/*
================================================================================
Proyecto      : Bismac - Sistema de Soporte a la Decisión (INF432)
Script        : sql/01_bronze/02_proc_load_bronze.sql
Propósito     : Crea o actualiza el procedimiento almacenado bronze.load_bronze.
                Ejecuta TRUNCATE + BULK INSERT sobre cada fuente de
                data/processed/, registra tiempos, filas y sumas de control en
                etl.dwh_load_log, e incluye manejo de errores TRY...CATCH.
Uso           : EXEC bronze.load_bronze @data_dir = N'<ruta_a_data_processed>';
                O sin argumentos si data_processed_dir fue guardado en
                etl.dwh_config.
================================================================================
*/

USE bismac_dw;
GO

CREATE OR ALTER PROCEDURE bronze.load_bronze
    @data_dir NVARCHAR(500) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @batch_id         UNIQUEIDENTIFIER = NEWID();
    DECLARE @batch_start_time DATETIME2(3)     = SYSDATETIME();
    DECLARE @batch_end_time   DATETIME2(3);
    DECLARE @start_time       DATETIME2(3);
    DECLARE @end_time         DATETIME2(3);
    DECLARE @duration_ms      INT;

    DECLARE @base_dir         NVARCHAR(500);
    DECLARE @file_gs          NVARCHAR(600);
    DECLARE @file_wb_pop      NVARCHAR(600);
    DECLARE @file_wb_meta     NVARCHAR(600);
    DECLARE @sql              NVARCHAR(MAX);

    DECLARE @current_table    NVARCHAR(150) = N'N/A';
    DECLARE @current_file     NVARCHAR(500) = N'N/A';
    DECLARE @rows_loaded      INT;
    DECLARE @sum_sales        DECIMAL(18,4);
    DECLARE @sum_profit       DECIMAL(18,4);
    DECLARE @sum_quantity     BIGINT;
    DECLARE @sum_population   BIGINT;

    BEGIN TRY
        IF @data_dir IS NULL OR LTRIM(RTRIM(@data_dir)) = N''
        BEGIN
            SELECT @base_dir = config_value
            FROM etl.dwh_config
            WHERE config_key = N'data_processed_dir';
        END
        ELSE
        BEGIN
            SET @base_dir = LTRIM(RTRIM(@data_dir));
        END;

        IF @base_dir IS NULL OR LTRIM(RTRIM(@base_dir)) = N''
        BEGIN
            THROW 50001, 'No se especificó @data_dir ni existe data_processed_dir en etl.dwh_config.', 1;
        END;

        IF @base_dir LIKE N'%' + CHAR(36) + N'(%'
        BEGIN
            THROW 50002, 'La variable de ruta no fue sustituida (el script se ejecutó sin Modo SQLCMD). Ejecuta Invoke-BismacDwh desde PowerShell o llama: EXEC bronze.load_bronze @data_dir = N''<ruta_real_a_data_processed>'';', 1;
        END;

        IF RIGHT(@base_dir, 1) IN (N'\', N'/')
            SET @base_dir = LEFT(@base_dir, LEN(@base_dir) - 1);

        SET @file_gs      = @base_dir + N'\global_superstore_seudonimizado.csv';
        SET @file_wb_pop  = @base_dir + N'\banco_mundial_poblacion.csv';
        SET @file_wb_meta = @base_dir + N'\banco_mundial_metadata_pais.csv';

        PRINT '================================================================';
        PRINT 'Cargando Capa Bronze - bismac_dw';
        PRINT 'Lote (batch_id) : ' + CAST(@batch_id AS NVARCHAR(36));
        PRINT 'Carpeta origen  : ' + @base_dir;
        PRINT '================================================================';

        ------------------------------------------------------------------------
        -- Sección 1: Global Superstore (seudonimizado)
        ------------------------------------------------------------------------
        PRINT '----------------------------------------------------------------';
        PRINT 'Cargando tablas de Global Superstore';
        PRINT '----------------------------------------------------------------';

        SET @current_table = N'bronze.gs_sales';
        SET @current_file  = @file_gs;
        SET @start_time    = SYSDATETIME();

        PRINT '>> Truncando tabla: bronze.gs_sales';
        TRUNCATE TABLE bronze.gs_sales;

        PRINT '>> Insertando datos en: bronze.gs_sales';
        SET @sql = N'
            BULK INSERT bronze.gs_sales
            FROM ''' + REPLACE(@file_gs, N'''', N'''''') + N'''
            WITH (
                FORMAT = ''CSV'',
                FIRSTROW = 2,
                CODEPAGE = ''1252'',
                TABLOCK
            );';
        EXEC sys.sp_executesql @sql;

        SELECT
            @rows_loaded  = COUNT(*),
            @sum_sales    = SUM(TRY_CAST(sales AS DECIMAL(18,4))),
            @sum_profit   = SUM(TRY_CAST(profit AS DECIMAL(18,4))),
            @sum_quantity = SUM(TRY_CAST(quantity AS BIGINT))
        FROM bronze.gs_sales;

        SET @end_time    = SYSDATETIME();
        SET @duration_ms = DATEDIFF(MILLISECOND, @start_time, @end_time);

        INSERT INTO etl.dwh_load_log (
            batch_id, layer_name, procedure_name, table_name, source_file,
            rows_loaded, rows_rejected,
            control_sales_sum, control_profit_sum, control_quantity_sum,
            status, dwh_start_time, dwh_end_time, duration_ms
        )
        VALUES (
            @batch_id, N'bronze', N'bronze.load_bronze', @current_table, @current_file,
            @rows_loaded, 0,
            @sum_sales, @sum_profit, @sum_quantity,
            N'SUCCESS', @start_time, @end_time, @duration_ms
        );

        PRINT '>> Filas cargadas: ' + CAST(@rows_loaded AS NVARCHAR(20))
            + ' | Duración: ' + CAST(@duration_ms AS NVARCHAR(20)) + ' ms';

        ------------------------------------------------------------------------
        -- Sección 2: Banco Mundial (Población total y Metadata de países)
        ------------------------------------------------------------------------
        PRINT '----------------------------------------------------------------';
        PRINT 'Cargando tablas del Banco Mundial';
        PRINT '----------------------------------------------------------------';

        SET @current_table = N'bronze.wb_population';
        SET @current_file  = @file_wb_pop;
        SET @start_time    = SYSDATETIME();

        PRINT '>> Truncando tabla: bronze.wb_population';
        TRUNCATE TABLE bronze.wb_population;

        PRINT '>> Insertando datos en: bronze.wb_population';
        -- El CSV del Banco Mundial incluye 4 filas de metadatos previos, 1 fila
        -- de encabezados y comillas envolventes. Con FIELDTERMINATOR = '","',
        -- las primeras 5 líneas forman el primer registro lógico (FIRSTROW = 2).
        SET @sql = N'
            BULK INSERT bronze.wb_population
            FROM ''' + REPLACE(@file_wb_pop, N'''', N'''''') + N'''
            WITH (
                FIRSTROW = 2,
                FIELDTERMINATOR = ''","'',
                ROWTERMINATOR = ''0x0d0a'',
                CODEPAGE = ''65001'',
                TABLOCK
            );';
        EXEC sys.sp_executesql @sql;

        SELECT
            @rows_loaded    = COUNT(*),
            @sum_population = SUM(TRY_CAST(y2014 AS BIGINT))
        FROM bronze.wb_population;

        SET @end_time    = SYSDATETIME();
        SET @duration_ms = DATEDIFF(MILLISECOND, @start_time, @end_time);

        INSERT INTO etl.dwh_load_log (
            batch_id, layer_name, procedure_name, table_name, source_file,
            rows_loaded, rows_rejected, control_population_sum,
            status, dwh_start_time, dwh_end_time, duration_ms
        )
        VALUES (
            @batch_id, N'bronze', N'bronze.load_bronze', @current_table, @current_file,
            @rows_loaded, 0, @sum_population,
            N'SUCCESS', @start_time, @end_time, @duration_ms
        );

        PRINT '>> Filas cargadas: ' + CAST(@rows_loaded AS NVARCHAR(20))
            + ' | Duración: ' + CAST(@duration_ms AS NVARCHAR(20)) + ' ms';

        SET @current_table = N'bronze.wb_country_metadata';
        SET @current_file  = @file_wb_meta;
        SET @start_time    = SYSDATETIME();

        PRINT '>> Truncando tabla: bronze.wb_country_metadata';
        TRUNCATE TABLE bronze.wb_country_metadata;

        PRINT '>> Insertando datos en: bronze.wb_country_metadata';
        SET @sql = N'
            BULK INSERT bronze.wb_country_metadata
            FROM ''' + REPLACE(@file_wb_meta, N'''', N'''''') + N'''
            WITH (
                FORMAT = ''CSV'',
                FIRSTROW = 2,
                CODEPAGE = ''65001'',
                TABLOCK
            );';
        EXEC sys.sp_executesql @sql;

        SELECT @rows_loaded = COUNT(*)
        FROM bronze.wb_country_metadata;

        SET @end_time    = SYSDATETIME();
        SET @duration_ms = DATEDIFF(MILLISECOND, @start_time, @end_time);

        INSERT INTO etl.dwh_load_log (
            batch_id, layer_name, procedure_name, table_name, source_file,
            rows_loaded, rows_rejected,
            status, dwh_start_time, dwh_end_time, duration_ms
        )
        VALUES (
            @batch_id, N'bronze', N'bronze.load_bronze', @current_table, @current_file,
            @rows_loaded, 0,
            N'SUCCESS', @start_time, @end_time, @duration_ms
        );

        PRINT '>> Filas cargadas: ' + CAST(@rows_loaded AS NVARCHAR(20))
            + ' | Duración: ' + CAST(@duration_ms AS NVARCHAR(20)) + ' ms';

        SET @batch_end_time = SYSDATETIME();
        PRINT '================================================================';
        PRINT 'Carga de Capa Bronze finalizada.';
        PRINT 'Duración total del lote: '
            + CAST(DATEDIFF(MILLISECOND, @batch_start_time, @batch_end_time) AS NVARCHAR(20))
            + ' ms';
        PRINT '================================================================';
    END TRY
    BEGIN CATCH
        DECLARE @err_msg   NVARCHAR(2048) = ERROR_MESSAGE();
        DECLARE @err_num   INT            = ERROR_NUMBER();
        DECLARE @err_state INT            = ERROR_STATE();
        DECLARE @err_time  DATETIME2(3)   = SYSDATETIME();
        DECLARE @err_ms    INT            = DATEDIFF(MILLISECOND, ISNULL(@start_time, @batch_start_time), @err_time);

        PRINT '================================================================';
        PRINT 'ERROR DURANTE LA CARGA DE LA CAPA BRONZE';
        PRINT 'Tabla         : ' + @current_table;
        PRINT 'Mensaje       : ' + @err_msg;
        PRINT 'Número error  : ' + CAST(@err_num AS NVARCHAR(20));
        PRINT 'Estado error  : ' + CAST(@err_state AS NVARCHAR(20));
        PRINT '================================================================';

        INSERT INTO etl.dwh_load_log (
            batch_id, layer_name, procedure_name, table_name, source_file,
            rows_loaded, rows_rejected, status,
            error_number, error_state, error_message,
            dwh_start_time, dwh_end_time, duration_ms
        )
        VALUES (
            @batch_id, N'bronze', N'bronze.load_bronze', @current_table, @current_file,
            0, 0, N'ERROR',
            @err_num, @err_state, @err_msg,
            ISNULL(@start_time, @batch_start_time), @err_time, @err_ms
        );

        THROW;
    END CATCH
END;
GO

