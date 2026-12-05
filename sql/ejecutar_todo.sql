/*
================================================================================
Proyecto      : Bismac - Sistema de Soporte a la Decisión (INF432)
Script        : sql/ejecutar_todo.sql
Propósito     : Script maestro en T-SQL puro (sin directivas SQLCMD ':' ni
                PowerShell). Puede ejecutarse directamente desde VS Code,
                SSMS (F5) o sqlcmd sin parámetros adicionales:
                  1) Recrea bismac_dw y sus capas Bronce, Plata y Oro.
                  2) Detecta automáticamente la ruta de data\processed (o usa
                     @custom_data_dir si se indica manualmente).
                  3) Ejecuta DOS cargas completas consecutivas (idempotencia).
                  4) Concilia cifras de control y corre las 6 consultas OLAP.
Advertencia   : Recrea la base de datos bismac_dw desde cero.
================================================================================
*/

PRINT '========================================================================';
PRINT 'INICIO RECONSTRUCCIÓN COMPLETA: bismac_dw (Bronce -> Plata -> Oro)';
PRINT '========================================================================';
GO

-- >>> INICIO: sql/00_base_y_esquemas/01_init_database.sql
/*
================================================================================
Proyecto      : Bismac - Sistema de Soporte a la Decisión (INF432)
Script        : sql/00_base_y_esquemas/01_init_database.sql
Propósito     : Crea la base de datos bismac_dw, los esquemas de la arquitectura
                medallón (bronze, silver, gold) y el esquema de control (etl),
                junto con la tabla de bitácora de cargas etl.dwh_load_log y la
                tabla de configuración de rutas etl.dwh_config.
Advertencia   : Este script ELIMINA y recrea la base de datos bismac_dw si ya
                existe. No ejecutar sobre una base con datos que deban
                conservarse.
================================================================================
*/

USE master;
GO

IF DB_ID(N'bismac_dw') IS NOT NULL
BEGIN
    PRINT '>> Eliminando base de datos existente [bismac_dw]...';
    ALTER DATABASE bismac_dw SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE bismac_dw;
END;
GO

PRINT '>> Creando base de datos [bismac_dw]...';
CREATE DATABASE bismac_dw;
GO

USE bismac_dw;
GO

PRINT '>> Creando esquemas [bronze], [silver], [gold], [etl]...';
GO

CREATE SCHEMA bronze;
GO

CREATE SCHEMA silver;
GO

CREATE SCHEMA gold;
GO

CREATE SCHEMA etl;
GO

PRINT '>> Creando tablas de control en esquema [etl]...';
GO

CREATE TABLE etl.dwh_config (
    config_key          NVARCHAR(100)  NOT NULL PRIMARY KEY,
    config_value        NVARCHAR(500)  NOT NULL,
    description         NVARCHAR(300)  NULL,
    dwh_updated_at      DATETIME2(0)   NOT NULL CONSTRAINT df_dwh_config_updated DEFAULT SYSDATETIME()
);
GO

CREATE TABLE etl.dwh_load_log (
    load_log_id             INT IDENTITY(1,1) NOT NULL PRIMARY KEY,
    batch_id                UNIQUEIDENTIFIER  NOT NULL,
    layer_name              NVARCHAR(20)      NOT NULL,
    procedure_name          NVARCHAR(100)     NOT NULL,
    table_name              NVARCHAR(150)     NOT NULL,
    source_file             NVARCHAR(500)     NULL,
    rows_loaded             INT               NOT NULL CONSTRAINT df_load_log_rows_loaded DEFAULT (0),
    rows_rejected           INT               NOT NULL CONSTRAINT df_load_log_rows_rejected DEFAULT (0),
    control_sales_sum       DECIMAL(18,4)     NULL,
    control_profit_sum      DECIMAL(18,4)     NULL,
    control_quantity_sum    BIGINT            NULL,
    control_population_sum  BIGINT            NULL,
    status                  NVARCHAR(20)      NOT NULL,
    error_number            INT               NULL,
    error_state             INT               NULL,
    error_message           NVARCHAR(2048)    NULL,
    dwh_start_time          DATETIME2(3)      NOT NULL,
    dwh_end_time            DATETIME2(3)      NOT NULL,
    duration_ms             INT               NOT NULL,
    dwh_executed_by         NVARCHAR(128)     NOT NULL CONSTRAINT df_load_log_exec_by DEFAULT ORIGINAL_LOGIN()
);
GO

PRINT '>> Base de datos [bismac_dw] y esquemas creados correctamente.';
GO
-- <<< FIN: sql/00_base_y_esquemas/01_init_database.sql

-- >>> INICIO: sql/01_bronze/01_ddl_bronze.sql
/*
================================================================================
Proyecto      : Bismac - Sistema de Soporte a la Decisión (INF432)
Script        : sql/01_bronze/01_ddl_bronze.sql
Propósito     : Crea las tablas crudas de la capa Bronze en bismac_dw.
                Cada tabla refleja fielmente la estructura de su archivo CSV de
                origen en data/processed/, almacenando los valores sin limpiar
                ni transformar para garantizar trazabilidad y depuración.
Advertencia   : Recrea las tablas de bronze si ya existen (elimina su contenido).
================================================================================
*/

USE bismac_dw;
GO

PRINT '>> Creando tablas de la capa [bronze]...';
GO

IF OBJECT_ID(N'bronze.gs_sales', N'U') IS NOT NULL
    DROP TABLE bronze.gs_sales;
GO

CREATE TABLE bronze.gs_sales (
    row_id          NVARCHAR(50)   NULL,
    order_id        NVARCHAR(50)   NULL,
    order_date      NVARCHAR(50)   NULL,
    ship_date       NVARCHAR(50)   NULL,
    ship_mode       NVARCHAR(50)   NULL,
    customer_id     NVARCHAR(50)   NULL,
    person_key      NVARCHAR(50)   NULL,
    segment         NVARCHAR(50)   NULL,
    city            NVARCHAR(150)  NULL,
    state           NVARCHAR(150)  NULL,
    country         NVARCHAR(150)  NULL,
    postal_code     NVARCHAR(50)   NULL,
    market          NVARCHAR(50)   NULL,
    region          NVARCHAR(100)  NULL,
    product_id      NVARCHAR(100)  NULL,
    category        NVARCHAR(100)  NULL,
    sub_category    NVARCHAR(100)  NULL,
    product_name    NVARCHAR(500)  NULL,
    sales           NVARCHAR(50)   NULL,
    quantity        NVARCHAR(50)   NULL,
    discount        NVARCHAR(50)   NULL,
    profit          NVARCHAR(50)   NULL,
    shipping_cost   NVARCHAR(50)   NULL,
    order_priority  NVARCHAR(50)   NULL
);
GO

IF OBJECT_ID(N'bronze.wb_population', N'U') IS NOT NULL
    DROP TABLE bronze.wb_population;
GO

CREATE TABLE bronze.wb_population (
    country_name    NVARCHAR(200)  NULL,
    country_code    NVARCHAR(20)   NULL,
    indicator_name  NVARCHAR(200)  NULL,
    indicator_code  NVARCHAR(50)   NULL,
    y1960           NVARCHAR(50)   NULL,
    y1961           NVARCHAR(50)   NULL,
    y1962           NVARCHAR(50)   NULL,
    y1963           NVARCHAR(50)   NULL,
    y1964           NVARCHAR(50)   NULL,
    y1965           NVARCHAR(50)   NULL,
    y1966           NVARCHAR(50)   NULL,
    y1967           NVARCHAR(50)   NULL,
    y1968           NVARCHAR(50)   NULL,
    y1969           NVARCHAR(50)   NULL,
    y1970           NVARCHAR(50)   NULL,
    y1971           NVARCHAR(50)   NULL,
    y1972           NVARCHAR(50)   NULL,
    y1973           NVARCHAR(50)   NULL,
    y1974           NVARCHAR(50)   NULL,
    y1975           NVARCHAR(50)   NULL,
    y1976           NVARCHAR(50)   NULL,
    y1977           NVARCHAR(50)   NULL,
    y1978           NVARCHAR(50)   NULL,
    y1979           NVARCHAR(50)   NULL,
    y1980           NVARCHAR(50)   NULL,
    y1981           NVARCHAR(50)   NULL,
    y1982           NVARCHAR(50)   NULL,
    y1983           NVARCHAR(50)   NULL,
    y1984           NVARCHAR(50)   NULL,
    y1985           NVARCHAR(50)   NULL,
    y1986           NVARCHAR(50)   NULL,
    y1987           NVARCHAR(50)   NULL,
    y1988           NVARCHAR(50)   NULL,
    y1989           NVARCHAR(50)   NULL,
    y1990           NVARCHAR(50)   NULL,
    y1991           NVARCHAR(50)   NULL,
    y1992           NVARCHAR(50)   NULL,
    y1993           NVARCHAR(50)   NULL,
    y1994           NVARCHAR(50)   NULL,
    y1995           NVARCHAR(50)   NULL,
    y1996           NVARCHAR(50)   NULL,
    y1997           NVARCHAR(50)   NULL,
    y1998           NVARCHAR(50)   NULL,
    y1999           NVARCHAR(50)   NULL,
    y2000           NVARCHAR(50)   NULL,
    y2001           NVARCHAR(50)   NULL,
    y2002           NVARCHAR(50)   NULL,
    y2003           NVARCHAR(50)   NULL,
    y2004           NVARCHAR(50)   NULL,
    y2005           NVARCHAR(50)   NULL,
    y2006           NVARCHAR(50)   NULL,
    y2007           NVARCHAR(50)   NULL,
    y2008           NVARCHAR(50)   NULL,
    y2009           NVARCHAR(50)   NULL,
    y2010           NVARCHAR(50)   NULL,
    y2011           NVARCHAR(50)   NULL,
    y2012           NVARCHAR(50)   NULL,
    y2013           NVARCHAR(50)   NULL,
    y2014           NVARCHAR(50)   NULL,
    y2015           NVARCHAR(50)   NULL,
    y2016           NVARCHAR(50)   NULL,
    y2017           NVARCHAR(50)   NULL,
    y2018           NVARCHAR(50)   NULL,
    y2019           NVARCHAR(50)   NULL,
    y2020           NVARCHAR(50)   NULL,
    y2021           NVARCHAR(50)   NULL,
    y2022           NVARCHAR(50)   NULL,
    y2023           NVARCHAR(50)   NULL,
    y2024           NVARCHAR(50)   NULL,
    y2025           NVARCHAR(50)   NULL
);
GO

IF OBJECT_ID(N'bronze.wb_country_metadata', N'U') IS NOT NULL
    DROP TABLE bronze.wb_country_metadata;
GO

CREATE TABLE bronze.wb_country_metadata (
    country_code    NVARCHAR(20)   NULL,
    region          NVARCHAR(200)  NULL,
    income_group    NVARCHAR(200)  NULL,
    special_notes   NVARCHAR(MAX)  NULL,
    table_name      NVARCHAR(200)  NULL,
    trailing_empty  NVARCHAR(50)   NULL
);
GO

PRINT '>> Tablas de [bronze] creadas correctamente.';
GO
-- <<< FIN: sql/01_bronze/01_ddl_bronze.sql

-- >>> INICIO: sql/01_bronze/02_proc_load_bronze.sql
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
-- <<< FIN: sql/01_bronze/02_proc_load_bronze.sql

-- >>> INICIO: sql/02_silver/01_ddl_silver.sql
/*
================================================================================
Proyecto      : Bismac - Sistema de Soporte a la Decisión (INF432)
Script        : sql/02_silver/01_ddl_silver.sql
Propósito     : Crea las tablas tipadas y estandarizadas de la capa Silver en
                bismac_dw (una por cada tabla Bronze), además de la tabla de
                rechazos etl.dwh_rejected_rows y el catálogo de equivalencias
                etl.ref_country_mapping para conformar países entre fuentes.
Advertencia   : Recrea las tablas de silver si ya existen (elimina su contenido).
================================================================================
*/

USE bismac_dw;
GO

PRINT '>> Creando tabla de rechazos y catálogo de países en [etl]...';
GO

IF OBJECT_ID(N'etl.dwh_rejected_rows', N'U') IS NULL
BEGIN
    CREATE TABLE etl.dwh_rejected_rows (
        rejected_row_id     BIGINT IDENTITY(1,1) NOT NULL PRIMARY KEY,
        batch_id            UNIQUEIDENTIFIER     NOT NULL,
        layer_name          NVARCHAR(20)         NOT NULL,
        procedure_name      NVARCHAR(100)        NOT NULL,
        source_table        NVARCHAR(150)        NOT NULL,
        target_table        NVARCHAR(150)        NOT NULL,
        business_key        NVARCHAR(200)        NULL,
        rejection_category  NVARCHAR(50)         NOT NULL,
        rejection_reason    NVARCHAR(500)        NOT NULL,
        raw_payload         NVARCHAR(MAX)        NULL,
        dwh_rejected_at     DATETIME2(3)         NOT NULL CONSTRAINT df_rejected_at DEFAULT SYSDATETIME()
    );
END;
GO

IF OBJECT_ID(N'etl.ref_country_mapping', N'U') IS NOT NULL
    DROP TABLE etl.ref_country_mapping;
GO

CREATE TABLE etl.ref_country_mapping (
    country_name_gs     NVARCHAR(150) NOT NULL PRIMARY KEY,
    country_name_std    NVARCHAR(150) NOT NULL,
    country_code        CHAR(3)       NOT NULL,
    in_world_bank       BIT           NOT NULL,
    mapping_note        NVARCHAR(250) NULL,
    dwh_create_date     DATETIME2(0)  NOT NULL CONSTRAINT df_ref_country_create DEFAULT SYSDATETIME()
);
GO

INSERT INTO etl.ref_country_mapping (country_name_gs, country_name_std, country_code, in_world_bank, mapping_note)
VALUES
    (N'Czech Republic',                   N'Czechia',               'CZE', 1, N'Renombrado oficial en WDI'),
    (N'Cote d''Ivoire',                   N'Côte d''Ivoire',        'CIV', 1, N'Acento circunflejo en metadata WDI'),
    (N'Democratic Republic of the Congo', N'Congo, Dem. Rep.',      'COD', 1, N'Abreviatura estándar Banco Mundial'),
    (N'Egypt',                            N'Egypt, Arab Rep.',      'EGY', 1, N'Nombre oficial Banco Mundial'),
    (N'Hong Kong',                        N'Hong Kong SAR, China',  'HKG', 1, N'Nombre oficial Banco Mundial'),
    (N'Iran',                             N'Iran, Islamic Rep.',    'IRN', 1, N'Nombre oficial Banco Mundial'),
    (N'Kyrgyzstan',                       N'Kyrgyz Republic',       'KGZ', 1, N'Nombre oficial Banco Mundial'),
    (N'Macedonia',                        N'North Macedonia',       'MKD', 1, N'Renombrado oficial en WDI'),
    (N'Myanmar (Burma)',                  N'Myanmar',               'MMR', 1, N'Paréntesis omitido en Banco Mundial'),
    (N'Republic of the Congo',            N'Congo, Rep.',           'COG', 1, N'Abreviatura estándar Banco Mundial'),
    (N'Russia',                           N'Russian Federation',    'RUS', 1, N'Nombre oficial Banco Mundial'),
    (N'Slovakia',                         N'Slovak Republic',       'SVK', 1, N'Nombre oficial Banco Mundial'),
    (N'Somalia',                          N'Somalia, Fed. Rep.',    'SOM', 1, N'Nombre oficial Banco Mundial'),
    (N'South Korea',                      N'Korea, Rep.',           'KOR', 1, N'Nombre oficial Banco Mundial'),
    (N'Swaziland',                        N'Eswatini',              'SWZ', 1, N'Renombrado oficial en WDI'),
    (N'Syria',                            N'Syrian Arab Republic',  'SYR', 1, N'Nombre oficial Banco Mundial'),
    (N'Turkey',                           N'Turkiye',               'TUR', 1, N'Nombre oficial Banco Mundial'),
    (N'Venezuela',                        N'Venezuela, RB',         'VEN', 1, N'Nombre oficial Banco Mundial'),
    (N'Vietnam',                          N'Viet Nam',              'VNM', 1, N'Nombre oficial Banco Mundial'),
    (N'Yemen',                            N'Yemen, Rep.',           'YEM', 1, N'Nombre oficial Banco Mundial'),
    (N'Guadeloupe',                       N'Guadeloupe',            'GLP', 0, N'Territorio sin registro separado en WDI'),
    (N'Martinique',                       N'Martinique',            'MTQ', 0, N'Territorio sin registro separado en WDI'),
    (N'Taiwan',                           N'Taiwan',                'TWN', 0, N'Territorio sin registro separado en WDI');
GO

PRINT '>> Creando tablas de la capa [silver]...';
GO

IF OBJECT_ID(N'silver.gs_sales', N'U') IS NOT NULL
    DROP TABLE silver.gs_sales;
GO

CREATE TABLE silver.gs_sales (
    row_id              INT            NOT NULL PRIMARY KEY,
    order_id            NVARCHAR(30)   NOT NULL,
    order_date          DATE           NOT NULL,
    ship_date           DATE           NOT NULL,
    ship_mode           NVARCHAR(30)   NOT NULL,
    customer_id         NVARCHAR(20)   NOT NULL,
    person_key          NVARCHAR(20)   NOT NULL,
    segment             NVARCHAR(30)   NOT NULL,
    city                NVARCHAR(150)  NOT NULL,
    state               NVARCHAR(150)  NOT NULL,
    country_raw         NVARCHAR(150)  NOT NULL,
    country_name_std    NVARCHAR(150)  NOT NULL,
    country_code        CHAR(3)        NOT NULL,
    postal_code         NVARCHAR(20)   NULL,
    market              NVARCHAR(30)   NOT NULL,
    region              NVARCHAR(50)   NOT NULL,
    product_id          NVARCHAR(50)   NOT NULL,
    category            NVARCHAR(50)   NOT NULL,
    sub_category        NVARCHAR(50)   NOT NULL,
    product_name        NVARCHAR(500)  NOT NULL,
    sales               DECIMAL(18,4)  NOT NULL,
    quantity            INT            NOT NULL,
    discount            DECIMAL(6,4)   NOT NULL,
    profit              DECIMAL(18,4)  NOT NULL,
    shipping_cost       DECIMAL(18,4)  NOT NULL,
    order_priority      NVARCHAR(30)   NOT NULL,
    dwh_create_date     DATETIME2(0)   NOT NULL CONSTRAINT df_silver_gs_sales_create DEFAULT SYSDATETIME()
);
GO

IF OBJECT_ID(N'silver.wb_country_metadata', N'U') IS NOT NULL
    DROP TABLE silver.wb_country_metadata;
GO

CREATE TABLE silver.wb_country_metadata (
    country_code        CHAR(3)        NOT NULL PRIMARY KEY,
    country_name_wb     NVARCHAR(200)  NOT NULL,
    region              NVARCHAR(150)  NULL,
    income_group        NVARCHAR(150)  NULL,
    is_aggregate        BIT            NOT NULL,
    special_notes       NVARCHAR(MAX)  NULL,
    dwh_create_date     DATETIME2(0)   NOT NULL CONSTRAINT df_silver_wb_meta_create DEFAULT SYSDATETIME()
);
GO

IF OBJECT_ID(N'silver.wb_population', N'U') IS NOT NULL
    DROP TABLE silver.wb_population;
GO

CREATE TABLE silver.wb_population (
    country_code        CHAR(3)        NOT NULL,
    year_num            SMALLINT       NOT NULL,
    country_name_wb     NVARCHAR(200)  NOT NULL,
    indicator_code      NVARCHAR(30)   NOT NULL,
    population_total    BIGINT         NOT NULL,
    dwh_create_date     DATETIME2(0)   NOT NULL CONSTRAINT df_silver_wb_pop_create DEFAULT SYSDATETIME(),
    CONSTRAINT pk_silver_wb_population PRIMARY KEY (country_code, year_num)
);
GO

PRINT '>> Tablas de [silver] creadas correctamente.';
GO
-- <<< FIN: sql/02_silver/01_ddl_silver.sql

-- >>> INICIO: sql/02_silver/02_proc_load_silver.sql
/*
================================================================================
Proyecto      : Bismac - Sistema de Soporte a la Decisión (INF432)
Script        : sql/02_silver/02_proc_load_silver.sql
Propósito     : Crea o actualiza el procedimiento almacenado silver.load_silver.
                Limpia, tipa, estandariza, despivotea la población a país-año,
                elimina duplicados con regla documentada, registra rechazos en
                etl.dwh_rejected_rows y audita cifras de control en
                etl.dwh_load_log.
Uso           : EXEC silver.load_silver;
================================================================================
*/

USE bismac_dw;
GO

CREATE OR ALTER PROCEDURE silver.load_silver
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @batch_id         UNIQUEIDENTIFIER = NEWID();
    DECLARE @batch_start_time DATETIME2(3)     = SYSDATETIME();
    DECLARE @batch_end_time   DATETIME2(3);
    DECLARE @start_time       DATETIME2(3);
    DECLARE @end_time         DATETIME2(3);
    DECLARE @duration_ms      INT;

    DECLARE @current_table    NVARCHAR(150) = N'N/A';
    DECLARE @source_table     NVARCHAR(150) = N'N/A';
    DECLARE @rows_loaded      INT;
    DECLARE @rows_rejected    INT;
    DECLARE @sum_sales        DECIMAL(18,4);
    DECLARE @sum_profit       DECIMAL(18,4);
    DECLARE @sum_quantity     BIGINT;
    DECLARE @sum_population   BIGINT;

    BEGIN TRY
        PRINT '================================================================';
        PRINT 'Cargando Capa Silver - bismac_dw';
        PRINT 'Lote (batch_id) : ' + CAST(@batch_id AS NVARCHAR(36));
        PRINT '================================================================';

        ------------------------------------------------------------------------
        -- Sección 1: Metadata de Países (Banco Mundial)
        ------------------------------------------------------------------------
        PRINT '----------------------------------------------------------------';
        PRINT 'Cargando tablas del Banco Mundial en Silver';
        PRINT '----------------------------------------------------------------';

        SET @source_table  = N'bronze.wb_country_metadata';
        SET @current_table = N'silver.wb_country_metadata';
        SET @start_time    = SYSDATETIME();

        PRINT '>> Truncando tabla: silver.wb_country_metadata';
        TRUNCATE TABLE silver.wb_country_metadata;

        ;WITH meta_base AS (
            SELECT
                UPPER(LTRIM(RTRIM(country_code)))            AS country_code_clean,
                NULLIF(LTRIM(RTRIM(region)), N'')            AS region_clean,
                NULLIF(LTRIM(RTRIM(income_group)), N'')      AS income_group_clean,
                NULLIF(LTRIM(RTRIM(special_notes)), N'')     AS special_notes_clean,
                NULLIF(LTRIM(RTRIM(table_name)), N'')        AS table_name_clean,
                ROW_NUMBER() OVER (
                    PARTITION BY UPPER(LTRIM(RTRIM(country_code)))
                    ORDER BY (SELECT NULL)
                ) AS rn
            FROM bronze.wb_country_metadata
        )
        INSERT INTO etl.dwh_rejected_rows (
            batch_id, layer_name, procedure_name, source_table, target_table,
            business_key, rejection_category, rejection_reason, raw_payload
        )
        SELECT
            @batch_id,
            N'silver',
            N'silver.load_silver',
            @source_table,
            @current_table,
            country_code_clean,
            CASE
                WHEN country_code_clean IS NULL OR LEN(country_code_clean) <> 3 OR table_name_clean IS NULL
                    THEN N'REJECTED_INVALID'
                ELSE N'REJECTED_DUPLICATE'
            END,
            CASE
                WHEN country_code_clean IS NULL OR LEN(country_code_clean) <> 3 OR table_name_clean IS NULL
                    THEN N'Código ISO-3 inválido o nombre de país nulo en metadata'
                ELSE N'Código de país duplicado en bronze.wb_country_metadata'
            END,
            CONCAT(N'code=', country_code_clean, N'; name=', table_name_clean)
        FROM meta_base
        WHERE country_code_clean IS NULL
           OR LEN(country_code_clean) <> 3
           OR table_name_clean IS NULL
           OR rn > 1;

        SET @rows_rejected = @@ROWCOUNT;

        ;WITH meta_valid AS (
            SELECT
                CAST(UPPER(LTRIM(RTRIM(country_code))) AS CHAR(3)) AS country_code,
                LTRIM(RTRIM(table_name))                           AS country_name_wb,
                NULLIF(LTRIM(RTRIM(region)), N'')                  AS region,
                NULLIF(LTRIM(RTRIM(income_group)), N'')            AS income_group,
                CAST(CASE
                    WHEN NULLIF(LTRIM(RTRIM(region)), N'') IS NULL THEN 1
                    ELSE 0
                END AS BIT)                                        AS is_aggregate,
                NULLIF(LTRIM(RTRIM(special_notes)), N'')           AS special_notes,
                ROW_NUMBER() OVER (
                    PARTITION BY UPPER(LTRIM(RTRIM(country_code)))
                    ORDER BY (SELECT NULL)
                ) AS rn
            FROM bronze.wb_country_metadata
            WHERE NULLIF(LTRIM(RTRIM(country_code)), N'') IS NOT NULL
              AND LEN(LTRIM(RTRIM(country_code))) = 3
              AND NULLIF(LTRIM(RTRIM(table_name)), N'') IS NOT NULL
        )
        INSERT INTO silver.wb_country_metadata (
            country_code, country_name_wb, region, income_group, is_aggregate, special_notes
        )
        SELECT
            country_code, country_name_wb, region, income_group, is_aggregate, special_notes
        FROM meta_valid
        WHERE rn = 1;

        SET @rows_loaded = @@ROWCOUNT;
        SET @end_time    = SYSDATETIME();
        SET @duration_ms = DATEDIFF(MILLISECOND, @start_time, @end_time);

        INSERT INTO etl.dwh_load_log (
            batch_id, layer_name, procedure_name, table_name, source_file,
            rows_loaded, rows_rejected, status, dwh_start_time, dwh_end_time, duration_ms
        )
        VALUES (
            @batch_id, N'silver', N'silver.load_silver', @current_table, @source_table,
            @rows_loaded, @rows_rejected, N'SUCCESS', @start_time, @end_time, @duration_ms
        );

        PRINT '>> silver.wb_country_metadata: ' + CAST(@rows_loaded AS NVARCHAR(20))
            + ' cargadas, ' + CAST(@rows_rejected AS NVARCHAR(20)) + ' rechazadas ('
            + CAST(@duration_ms AS NVARCHAR(20)) + ' ms)';

        ------------------------------------------------------------------------
        -- Sección 2: Población del Banco Mundial (Unpivot a País x Año 2011-2014)
        ------------------------------------------------------------------------
        SET @source_table  = N'bronze.wb_population';
        SET @current_table = N'silver.wb_population';
        SET @start_time    = SYSDATETIME();

        PRINT '>> Truncando tabla: silver.wb_population';
        TRUNCATE TABLE silver.wb_population;

        ;WITH pop_unpivoted AS (
            SELECT
                UPPER(LTRIM(RTRIM(b.country_code)))                         AS country_code_clean,
                LTRIM(RTRIM(REPLACE(b.country_name, N'"', N'')))            AS country_name_clean,
                LTRIM(RTRIM(b.indicator_code))                              AS indicator_code_clean,
                u.year_num,
                NULLIF(LTRIM(RTRIM(u.pop_raw)), N'')                        AS pop_raw_clean,
                TRY_CAST(NULLIF(LTRIM(RTRIM(u.pop_raw)), N'') AS BIGINT)    AS pop_val,
                ISNULL(m.is_aggregate, 1)                                   AS is_aggregate_flag,
                CASE WHEN m.country_code IS NULL THEN 0 ELSE 1 END          AS has_metadata,
                ROW_NUMBER() OVER (
                    PARTITION BY UPPER(LTRIM(RTRIM(b.country_code))), u.year_num
                    ORDER BY (SELECT NULL)
                ) AS rn
            FROM bronze.wb_population b
            CROSS APPLY (
                VALUES
                    (CAST(2011 AS SMALLINT), b.y2011),
                    (CAST(2012 AS SMALLINT), b.y2012),
                    (CAST(2013 AS SMALLINT), b.y2013),
                    (CAST(2014 AS SMALLINT), b.y2014)
            ) u (year_num, pop_raw)
            LEFT JOIN silver.wb_country_metadata m
                ON m.country_code = UPPER(LTRIM(RTRIM(b.country_code)))
        )
        INSERT INTO etl.dwh_rejected_rows (
            batch_id, layer_name, procedure_name, source_table, target_table,
            business_key, rejection_category, rejection_reason, raw_payload
        )
        SELECT
            @batch_id,
            N'silver',
            N'silver.load_silver',
            @source_table,
            @current_table,
            CONCAT(country_code_clean, N'|', year_num),
            CASE
                WHEN has_metadata = 1 AND is_aggregate_flag = 1 THEN N'EXCLUDED_AGGREGATE'
                WHEN rn > 1 THEN N'REJECTED_DUPLICATE'
                ELSE N'REJECTED_INVALID'
            END,
            CASE
                WHEN has_metadata = 1 AND is_aggregate_flag = 1
                    THEN N'Agregado regional o global del Banco Mundial (no es país individual)'
                WHEN has_metadata = 0
                    THEN N'Registro sin correspondencia en metadata de países (ej. INX Not classified)'
                WHEN pop_val IS NULL OR pop_val <= 0
                    THEN N'Población nula, no numérica o <= 0'
                WHEN rn > 1
                    THEN N'Clave duplicada (country_code, year_num)'
                ELSE N'Error de validación'
            END,
            CONCAT(N'country=', country_name_clean, N'; year=', year_num, N'; pop_raw=', ISNULL(pop_raw_clean, N'NULL'))
        FROM pop_unpivoted
        WHERE has_metadata = 0
           OR is_aggregate_flag = 1
           OR pop_val IS NULL
           OR pop_val <= 0
           OR rn > 1;

        SET @rows_rejected = @@ROWCOUNT;

        ;WITH pop_valid AS (
            SELECT
                CAST(UPPER(LTRIM(RTRIM(b.country_code))) AS CHAR(3))        AS country_code,
                u.year_num,
                COALESCE(m.country_name_wb, LTRIM(RTRIM(REPLACE(b.country_name, N'"', N'')))) AS country_name_wb,
                LTRIM(RTRIM(b.indicator_code))                              AS indicator_code,
                TRY_CAST(NULLIF(LTRIM(RTRIM(u.pop_raw)), N'') AS BIGINT)    AS population_total,
                ROW_NUMBER() OVER (
                    PARTITION BY UPPER(LTRIM(RTRIM(b.country_code))), u.year_num
                    ORDER BY (SELECT NULL)
                ) AS rn
            FROM bronze.wb_population b
            CROSS APPLY (
                VALUES
                    (CAST(2011 AS SMALLINT), b.y2011),
                    (CAST(2012 AS SMALLINT), b.y2012),
                    (CAST(2013 AS SMALLINT), b.y2013),
                    (CAST(2014 AS SMALLINT), b.y2014)
            ) u (year_num, pop_raw)
            INNER JOIN silver.wb_country_metadata m
                ON m.country_code = UPPER(LTRIM(RTRIM(b.country_code)))
               AND m.is_aggregate = 0
            WHERE TRY_CAST(NULLIF(LTRIM(RTRIM(u.pop_raw)), N'') AS BIGINT) > 0
        )
        INSERT INTO silver.wb_population (
            country_code, year_num, country_name_wb, indicator_code, population_total
        )
        SELECT
            country_code, year_num, country_name_wb, indicator_code, population_total
        FROM pop_valid
        WHERE rn = 1;

        SET @rows_loaded = @@ROWCOUNT;

        SELECT @sum_population = SUM(population_total)
        FROM silver.wb_population
        WHERE year_num = 2014;

        SET @end_time    = SYSDATETIME();
        SET @duration_ms = DATEDIFF(MILLISECOND, @start_time, @end_time);

        INSERT INTO etl.dwh_load_log (
            batch_id, layer_name, procedure_name, table_name, source_file,
            rows_loaded, rows_rejected, control_population_sum,
            status, dwh_start_time, dwh_end_time, duration_ms
        )
        VALUES (
            @batch_id, N'silver', N'silver.load_silver', @current_table, @source_table,
            @rows_loaded, @rows_rejected, @sum_population,
            N'SUCCESS', @start_time, @end_time, @duration_ms
        );

        PRINT '>> silver.wb_population: ' + CAST(@rows_loaded AS NVARCHAR(20))
            + ' cargadas, ' + CAST(@rows_rejected AS NVARCHAR(20)) + ' excluidas/rechazadas ('
            + CAST(@duration_ms AS NVARCHAR(20)) + ' ms)';

        ------------------------------------------------------------------------
        -- Sección 3: Ventas Global Superstore
        ------------------------------------------------------------------------
        PRINT '----------------------------------------------------------------';
        PRINT 'Cargando tablas de Global Superstore en Silver';
        PRINT '----------------------------------------------------------------';

        SET @source_table  = N'bronze.gs_sales';
        SET @current_table = N'silver.gs_sales';
        SET @start_time    = SYSDATETIME();

        PRINT '>> Truncando tabla: silver.gs_sales';
        TRUNCATE TABLE silver.gs_sales;

        -- Tabla temporal compacta de países válidos para evitar escaneos repetidos
        IF OBJECT_ID(N'tempdb..#country_lookup') IS NOT NULL DROP TABLE #country_lookup;
        CREATE TABLE #country_lookup (
            country_name_key NVARCHAR(150) NOT NULL PRIMARY KEY,
            country_name_std NVARCHAR(150) NOT NULL,
            country_code     CHAR(3)       NOT NULL
        );

        INSERT INTO #country_lookup (country_name_key, country_name_std, country_code)
        SELECT country_name_wb, country_name_wb, country_code
        FROM silver.wb_country_metadata
        WHERE is_aggregate = 0;

        MERGE #country_lookup AS tgt
        USING etl.ref_country_mapping AS src
        ON tgt.country_name_key = src.country_name_gs
        WHEN MATCHED THEN
            UPDATE SET tgt.country_name_std = src.country_name_std,
                       tgt.country_code     = src.country_code
        WHEN NOT MATCHED THEN
            INSERT (country_name_key, country_name_std, country_code)
            VALUES (src.country_name_gs, src.country_name_std, src.country_code);

        -- Materializar una sola lectura tipada de bronze.gs_sales
        IF OBJECT_ID(N'tempdb..#gs_staged') IS NOT NULL DROP TABLE #gs_staged;

        SELECT
            TRY_CAST(LTRIM(RTRIM(b.row_id)) AS INT)                  AS row_id_int,
            NULLIF(LTRIM(RTRIM(b.order_id)), N'')                    AS order_id_clean,
            TRY_CONVERT(DATE, LTRIM(RTRIM(b.order_date)), 105)       AS order_date_dt,
            TRY_CONVERT(DATE, LTRIM(RTRIM(b.ship_date)), 105)        AS ship_date_dt,
            NULLIF(LTRIM(RTRIM(b.ship_mode)), N'')                   AS ship_mode_clean,
            NULLIF(LTRIM(RTRIM(b.customer_id)), N'')                 AS customer_id_clean,
            NULLIF(LTRIM(RTRIM(b.person_key)), N'')                  AS person_key_clean,
            NULLIF(LTRIM(RTRIM(b.segment)), N'')                     AS segment_clean,
            NULLIF(LTRIM(RTRIM(b.city)), N'')                        AS city_clean,
            NULLIF(LTRIM(RTRIM(b.state)), N'')                       AS state_clean,
            NULLIF(LTRIM(RTRIM(b.country)), N'')                     AS country_clean,
            cl.country_name_std                                      AS country_name_std_clean,
            cl.country_code                                          AS country_code_clean,
            NULLIF(LTRIM(RTRIM(b.postal_code)), N'')                 AS postal_code_clean,
            NULLIF(LTRIM(RTRIM(b.market)), N'')                      AS market_clean,
            NULLIF(LTRIM(RTRIM(b.region)), N'')                      AS region_clean,
            NULLIF(LTRIM(RTRIM(b.product_id)), N'')                  AS product_id_clean,
            NULLIF(LTRIM(RTRIM(b.category)), N'')                    AS category_clean,
            NULLIF(LTRIM(RTRIM(b.sub_category)), N'')                AS sub_category_clean,
            NULLIF(LTRIM(RTRIM(b.product_name)), N'')                AS product_name_clean,
            TRY_CAST(LTRIM(RTRIM(b.sales)) AS DECIMAL(18,4))         AS sales_dec,
            TRY_CAST(LTRIM(RTRIM(b.quantity)) AS INT)                AS quantity_int,
            TRY_CAST(LTRIM(RTRIM(b.discount)) AS DECIMAL(6,4))       AS discount_dec,
            TRY_CAST(LTRIM(RTRIM(b.profit)) AS DECIMAL(18,4))        AS profit_dec,
            TRY_CAST(LTRIM(RTRIM(b.shipping_cost)) AS DECIMAL(18,4)) AS shipping_cost_dec,
            NULLIF(LTRIM(RTRIM(b.order_priority)), N'')              AS order_priority_clean,
            b.row_id                                                 AS raw_row_id,
            b.order_date                                             AS raw_order_date,
            b.sales                                                  AS raw_sales
        INTO #gs_staged
        FROM bronze.gs_sales b
        LEFT JOIN #country_lookup cl
            ON cl.country_name_key = LTRIM(RTRIM(b.country));

        ;WITH gs_ranked AS (
            SELECT
                *,
                ROW_NUMBER() OVER (
                    PARTITION BY row_id_int
                    ORDER BY order_date_dt ASC, order_id_clean ASC
                ) AS rn,
                CASE
                    WHEN row_id_int IS NULL OR row_id_int <= 0 THEN N'row_id inválido'
                    WHEN order_id_clean IS NULL THEN N'order_id vacío'
                    WHEN order_date_dt IS NULL OR ship_date_dt IS NULL THEN N'fecha inválida (esperado dd-mm-yyyy)'
                    WHEN ship_date_dt < order_date_dt THEN N'ship_date anterior a order_date'
                    WHEN customer_id_clean IS NULL OR person_key_clean IS NULL THEN N'cliente o person_key vacío'
                    WHEN product_id_clean IS NULL OR product_name_clean IS NULL THEN N'producto vacío'
                    WHEN country_clean IS NULL OR country_code_clean IS NULL THEN N'país sin mapeo ISO-3'
                    WHEN sales_dec IS NULL OR sales_dec <= 0 THEN N'sales nulo o <= 0'
                    WHEN quantity_int IS NULL OR quantity_int <= 0 THEN N'quantity nulo o <= 0'
                    WHEN discount_dec IS NULL OR discount_dec < 0 OR discount_dec > 1 THEN N'discount fuera de [0,1]'
                    WHEN profit_dec IS NULL THEN N'profit no numérico'
                    WHEN shipping_cost_dec IS NULL OR shipping_cost_dec < 0 THEN N'shipping_cost negativo o nulo'
                    ELSE NULL
                END AS invalid_reason
            FROM #gs_staged
        )
        INSERT INTO etl.dwh_rejected_rows (
            batch_id, layer_name, procedure_name, source_table, target_table,
            business_key, rejection_category, rejection_reason, raw_payload
        )
        SELECT
            @batch_id,
            N'silver',
            N'silver.load_silver',
            @source_table,
            @current_table,
            ISNULL(CAST(row_id_int AS NVARCHAR(50)), raw_row_id),
            CASE
                WHEN invalid_reason IS NOT NULL THEN N'REJECTED_INVALID'
                ELSE N'REJECTED_DUPLICATE'
            END,
            ISNULL(invalid_reason, N'row_id duplicado en origen'),
            CONCAT(N'order_id=', order_id_clean, N'; order_date=', raw_order_date, N'; country=', country_clean, N'; sales=', raw_sales)
        FROM gs_ranked
        WHERE invalid_reason IS NOT NULL
           OR rn > 1;

        SET @rows_rejected = @@ROWCOUNT;

        ;WITH gs_valid AS (
            SELECT
                *,
                ROW_NUMBER() OVER (
                    PARTITION BY row_id_int
                    ORDER BY order_date_dt ASC, order_id_clean ASC
                ) AS rn
            FROM #gs_staged
            WHERE row_id_int > 0
              AND order_id_clean IS NOT NULL
              AND order_date_dt IS NOT NULL
              AND ship_date_dt IS NOT NULL
              AND ship_date_dt >= order_date_dt
              AND customer_id_clean IS NOT NULL
              AND person_key_clean IS NOT NULL
              AND product_id_clean IS NOT NULL
              AND product_name_clean IS NOT NULL
              AND country_clean IS NOT NULL
              AND country_code_clean IS NOT NULL
              AND sales_dec > 0
              AND quantity_int > 0
              AND discount_dec BETWEEN 0 AND 1
              AND profit_dec IS NOT NULL
              AND shipping_cost_dec >= 0
        )
        INSERT INTO silver.gs_sales (
            row_id, order_id, order_date, ship_date, ship_mode,
            customer_id, person_key, segment, city, state,
            country_raw, country_name_std, country_code, postal_code,
            market, region, product_id, category, sub_category, product_name,
            sales, quantity, discount, profit, shipping_cost, order_priority
        )
        SELECT
            row_id_int, order_id_clean, order_date_dt, ship_date_dt, ship_mode_clean,
            customer_id_clean, person_key_clean, segment_clean,
            ISNULL(city_clean, N'N/D'), ISNULL(state_clean, N'N/D'),
            country_clean, country_name_std_clean, country_code_clean, postal_code_clean,
            market_clean, region_clean, product_id_clean, category_clean, sub_category_clean, product_name_clean,
            sales_dec, quantity_int, discount_dec, profit_dec, shipping_cost_dec, order_priority_clean
        FROM gs_valid
        WHERE rn = 1;

        SET @rows_loaded = @@ROWCOUNT;

        DROP TABLE #gs_staged;
        DROP TABLE #country_lookup;

        SELECT
            @sum_sales    = SUM(sales),
            @sum_profit   = SUM(profit),
            @sum_quantity = SUM(quantity)
        FROM silver.gs_sales;

        SET @end_time    = SYSDATETIME();
        SET @duration_ms = DATEDIFF(MILLISECOND, @start_time, @end_time);

        INSERT INTO etl.dwh_load_log (
            batch_id, layer_name, procedure_name, table_name, source_file,
            rows_loaded, rows_rejected,
            control_sales_sum, control_profit_sum, control_quantity_sum,
            status, dwh_start_time, dwh_end_time, duration_ms
        )
        VALUES (
            @batch_id, N'silver', N'silver.load_silver', @current_table, @source_table,
            @rows_loaded, @rows_rejected,
            @sum_sales, @sum_profit, @sum_quantity,
            N'SUCCESS', @start_time, @end_time, @duration_ms
        );

        PRINT '>> silver.gs_sales: ' + CAST(@rows_loaded AS NVARCHAR(20))
            + ' cargadas, ' + CAST(@rows_rejected AS NVARCHAR(20)) + ' rechazadas ('
            + CAST(@duration_ms AS NVARCHAR(20)) + ' ms)';

        SET @batch_end_time = SYSDATETIME();
        PRINT '================================================================';
        PRINT 'Carga de Capa Silver finalizada.';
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
        PRINT 'ERROR DURANTE LA CARGA DE LA CAPA SILVER';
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
            @batch_id, N'silver', N'silver.load_silver', @current_table, @source_table,
            0, 0, N'ERROR',
            @err_num, @err_state, @err_msg,
            ISNULL(@start_time, @batch_start_time), @err_time, @err_ms
        );

        THROW;
    END CATCH
END;
GO
-- <<< FIN: sql/02_silver/02_proc_load_silver.sql

-- >>> INICIO: sql/03_gold/01_ddl_gold.sql
/*
================================================================================
Proyecto      : Bismac - Sistema de Soporte a la Decisión (INF432)
Script        : sql/03_gold/01_ddl_gold.sql
Propósito     : Crea el modelo dimensional en esquema estrella de la capa Gold
                en bismac_dw (tablas físicas de dimensiones y hechos, claves
                sustitutas, miembro desconocido -1, claves foráneas e índices).
Advertencia   : Recrea las tablas y vistas de la capa [gold] si ya existen.
================================================================================
*/

USE bismac_dw;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

PRINT '>> Eliminando vistas y tablas existentes de la capa [gold]...';
GO

IF OBJECT_ID(N'gold.vw_sales_monthly_technology', N'V') IS NOT NULL DROP VIEW gold.vw_sales_monthly_technology;
IF OBJECT_ID(N'gold.vw_customer_rfm_features', N'V') IS NOT NULL DROP VIEW gold.vw_customer_rfm_features;
IF OBJECT_ID(N'gold.vw_sales_monthly_d3_countries', N'V') IS NOT NULL DROP VIEW gold.vw_sales_monthly_d3_countries;
IF OBJECT_ID(N'gold.vw_d3_country_annual_kpis', N'V') IS NOT NULL DROP VIEW gold.vw_d3_country_annual_kpis;
GO

IF OBJECT_ID(N'gold.fact_customer_segment', N'U') IS NOT NULL DROP TABLE gold.fact_customer_segment;
IF OBJECT_ID(N'gold.fact_forecast', N'U') IS NOT NULL DROP TABLE gold.fact_forecast;
IF OBJECT_ID(N'gold.fact_population', N'U') IS NOT NULL DROP TABLE gold.fact_population;
IF OBJECT_ID(N'gold.fact_sales', N'U') IS NOT NULL DROP TABLE gold.fact_sales;
GO

IF OBJECT_ID(N'gold.dim_shipping', N'U') IS NOT NULL DROP TABLE gold.dim_shipping;
IF OBJECT_ID(N'gold.dim_geography_detail', N'U') IS NOT NULL DROP TABLE gold.dim_geography_detail;
IF OBJECT_ID(N'gold.dim_geography', N'U') IS NOT NULL DROP TABLE gold.dim_geography;
IF OBJECT_ID(N'gold.dim_product', N'U') IS NOT NULL DROP TABLE gold.dim_product;
IF OBJECT_ID(N'gold.dim_customer', N'U') IS NOT NULL DROP TABLE gold.dim_customer;
IF OBJECT_ID(N'gold.dim_date', N'U') IS NOT NULL DROP TABLE gold.dim_date;
GO

PRINT '>> Creando dimensiones físicas de la capa [gold]...';
GO

-- 1. Dimensión de Fechas (grano: 1 día + miembro desconocido -1)
CREATE TABLE gold.dim_date (
    date_key            INT          NOT NULL PRIMARY KEY,
    full_date           DATE         NULL,
    year_num            SMALLINT     NOT NULL,
    quarter_num         TINYINT      NOT NULL,
    quarter_name        VARCHAR(10)  NOT NULL,
    month_num           TINYINT      NOT NULL,
    month_name          NVARCHAR(20) NOT NULL,
    month_short         NVARCHAR(10) NOT NULL,
    year_month          CHAR(7)      NOT NULL,
    week_of_year        TINYINT      NOT NULL,
    day_of_month        TINYINT      NOT NULL,
    day_of_week         TINYINT      NOT NULL,
    day_name            NVARCHAR(20) NOT NULL,
    is_weekend          BIT          NOT NULL,
    is_year_start       BIT          NOT NULL,
    is_year_end         BIT          NOT NULL,
    dwh_create_date     DATETIME2(0) NOT NULL CONSTRAINT df_dim_date_create DEFAULT SYSDATETIME()
);
GO

INSERT INTO gold.dim_date (
    date_key, full_date, year_num, quarter_num, quarter_name,
    month_num, month_name, month_short, year_month,
    week_of_year, day_of_month, day_of_week, day_name,
    is_weekend, is_year_start, is_year_end
)
VALUES (
    -1, NULL, 0, 0, 'N/D',
    0, N'Desconocido', N'N/D', '0000-00',
    0, 0, 0, N'Desconocido',
    0, 0, 0
);
GO

-- 2. Dimensión de Clientes (grano: person_key, SCD Tipo 1)
CREATE TABLE gold.dim_customer (
    customer_key        INT IDENTITY(1,1) NOT NULL PRIMARY KEY,
    person_key          NVARCHAR(20)      NOT NULL,
    segment             NVARCHAR(30)      NOT NULL,
    dwh_create_date     DATETIME2(0)      NOT NULL CONSTRAINT df_dim_customer_create DEFAULT SYSDATETIME(),
    dwh_update_date     DATETIME2(0)      NOT NULL CONSTRAINT df_dim_customer_update DEFAULT SYSDATETIME(),
    CONSTRAINT ux_dim_customer_person_key UNIQUE (person_key)
);
GO

SET IDENTITY_INSERT gold.dim_customer ON;
INSERT INTO gold.dim_customer (customer_key, person_key, segment)
VALUES (-1, N'DESCONOCIDO', N'Desconocido');
SET IDENTITY_INSERT gold.dim_customer OFF;
GO

-- 3. Dimensión de Productos (grano: (product_id, product_name), SCD Tipo 2)
CREATE TABLE gold.dim_product (
    product_key         INT IDENTITY(1,1) NOT NULL PRIMARY KEY,
    product_id          NVARCHAR(50)      NOT NULL,
    product_name        NVARCHAR(500)     NOT NULL,
    category            NVARCHAR(50)      NOT NULL,
    sub_category        NVARCHAR(50)      NOT NULL,
    dwh_valid_from      DATE              NOT NULL,
    dwh_valid_to        DATE              NOT NULL,
    dwh_is_current      BIT               NOT NULL,
    dwh_create_date     DATETIME2(0)      NOT NULL CONSTRAINT df_dim_product_create DEFAULT SYSDATETIME(),
    dwh_update_date     DATETIME2(0)      NOT NULL CONSTRAINT df_dim_product_update DEFAULT SYSDATETIME()
);
GO

CREATE UNIQUE NONCLUSTERED INDEX ux_dim_product_bk_current
    ON gold.dim_product (product_id, product_name, dwh_is_current)
    WHERE dwh_is_current = 1;
GO

CREATE NONCLUSTERED INDEX ix_dim_product_category
    ON gold.dim_product (category, sub_category)
    INCLUDE (product_id, product_name, dwh_is_current);
GO

SET IDENTITY_INSERT gold.dim_product ON;
INSERT INTO gold.dim_product (
    product_key, product_id, product_name, category, sub_category,
    dwh_valid_from, dwh_valid_to, dwh_is_current
)
VALUES (
    -1, N'DESCONOCIDO', N'Producto desconocido', N'Desconocida', N'Desconocida',
    '1900-01-01', '9999-12-31', 1
);
SET IDENTITY_INSERT gold.dim_product OFF;
GO

-- 4. Dimensión de Geografía Conformada a nivel País (SCD Tipo 1)
CREATE TABLE gold.dim_geography (
    geography_key       INT IDENTITY(1,1) NOT NULL PRIMARY KEY,
    country_code        CHAR(3)           NOT NULL,
    country_name_std    NVARCHAR(150)     NOT NULL,
    country_name_gs     NVARCHAR(150)     NULL,
    wb_region           NVARCHAR(150)     NULL,
    wb_income_group     NVARCHAR(150)     NULL,
    has_wb_population   BIT               NOT NULL,
    in_sales_data       BIT               NOT NULL,
    dwh_create_date     DATETIME2(0)      NOT NULL CONSTRAINT df_dim_geo_create DEFAULT SYSDATETIME(),
    dwh_update_date     DATETIME2(0)      NOT NULL CONSTRAINT df_dim_geo_update DEFAULT SYSDATETIME(),
    CONSTRAINT ux_dim_geography_code UNIQUE (country_code)
);
GO

SET IDENTITY_INSERT gold.dim_geography ON;
INSERT INTO gold.dim_geography (
    geography_key, country_code, country_name_std, country_name_gs,
    wb_region, wb_income_group, has_wb_population, in_sales_data
)
VALUES (
    -1, 'UNK', N'País desconocido', N'País desconocido',
    N'Desconocida', N'Desconocido', 0, 0
);
SET IDENTITY_INSERT gold.dim_geography OFF;
GO

-- 5. Dimensión de Detalle Geográfico Comercial (SCD Tipo 1, solo para fact_sales)
CREATE TABLE gold.dim_geography_detail (
    geography_detail_key INT IDENTITY(1,1) NOT NULL PRIMARY KEY,
    country_code         CHAR(3)           NOT NULL,
    country_name_std     NVARCHAR(150)     NOT NULL,
    market               NVARCHAR(30)      NOT NULL,
    region               NVARCHAR(50)      NOT NULL,
    state                NVARCHAR(150)     NOT NULL,
    city                 NVARCHAR(150)     NOT NULL,
    postal_code          NVARCHAR(20)      NOT NULL,
    dwh_create_date      DATETIME2(0)      NOT NULL CONSTRAINT df_dim_geodet_create DEFAULT SYSDATETIME(),
    dwh_update_date      DATETIME2(0)      NOT NULL CONSTRAINT df_dim_geodet_update DEFAULT SYSDATETIME(),
    CONSTRAINT ux_dim_geography_detail_bk UNIQUE (country_code, market, region, state, city, postal_code)
);
GO

SET IDENTITY_INSERT gold.dim_geography_detail ON;
INSERT INTO gold.dim_geography_detail (
    geography_detail_key, country_code, country_name_std, market, region, state, city, postal_code
)
VALUES (
    -1, 'UNK', N'País desconocido', N'N/D', N'N/D', N'N/D', N'N/D', N'N/D'
);
SET IDENTITY_INSERT gold.dim_geography_detail OFF;
GO

-- 6. Dimensión de Envío y Prioridad (SCD Tipo 1)
CREATE TABLE gold.dim_shipping (
    shipping_key        INT IDENTITY(1,1) NOT NULL PRIMARY KEY,
    ship_mode           NVARCHAR(30)      NOT NULL,
    order_priority      NVARCHAR(30)      NOT NULL,
    dwh_create_date     DATETIME2(0)      NOT NULL CONSTRAINT df_dim_shipping_create DEFAULT SYSDATETIME(),
    dwh_update_date     DATETIME2(0)      NOT NULL CONSTRAINT df_dim_shipping_update DEFAULT SYSDATETIME(),
    CONSTRAINT ux_dim_shipping_bk UNIQUE (ship_mode, order_priority)
);
GO

SET IDENTITY_INSERT gold.dim_shipping ON;
INSERT INTO gold.dim_shipping (shipping_key, ship_mode, order_priority)
VALUES (-1, N'Desconocido', N'Desconocida');
SET IDENTITY_INSERT gold.dim_shipping OFF;
GO

PRINT '>> Creando tablas de hechos físicas de la capa [gold]...';
GO

-- 7. Hecho Principal: Ventas (grano: 1 fila por línea de pedido / row_id)
CREATE TABLE gold.fact_sales (
    sales_key               BIGINT IDENTITY(1,1) NOT NULL PRIMARY KEY,
    row_id                  INT                  NOT NULL,
    order_id                NVARCHAR(30)         NOT NULL,
    customer_id             NVARCHAR(20)         NOT NULL,
    order_date_key          INT                  NOT NULL,
    ship_date_key           INT                  NOT NULL,
    customer_key            INT                  NOT NULL,
    product_key             INT                  NOT NULL,
    geography_key           INT                  NOT NULL,
    geography_detail_key    INT                  NOT NULL,
    shipping_key            INT                  NOT NULL,
    sales_amount            DECIMAL(18,4)        NOT NULL,
    quantity                INT                  NOT NULL,
    discount_rate           DECIMAL(6,4)         NOT NULL,
    profit_amount           DECIMAL(18,4)        NOT NULL,
    shipping_cost           DECIMAL(18,4)        NOT NULL,
    dwh_create_date         DATETIME2(0)         NOT NULL CONSTRAINT df_fact_sales_create DEFAULT SYSDATETIME(),
    CONSTRAINT ux_fact_sales_row_id       UNIQUE (row_id),
    CONSTRAINT fk_fact_sales_order_date   FOREIGN KEY (order_date_key)       REFERENCES gold.dim_date (date_key),
    CONSTRAINT fk_fact_sales_ship_date    FOREIGN KEY (ship_date_key)        REFERENCES gold.dim_date (date_key),
    CONSTRAINT fk_fact_sales_customer     FOREIGN KEY (customer_key)         REFERENCES gold.dim_customer (customer_key),
    CONSTRAINT fk_fact_sales_product      FOREIGN KEY (product_key)          REFERENCES gold.dim_product (product_key),
    CONSTRAINT fk_fact_sales_geography    FOREIGN KEY (geography_key)        REFERENCES gold.dim_geography (geography_key),
    CONSTRAINT fk_fact_sales_geo_detail   FOREIGN KEY (geography_detail_key) REFERENCES gold.dim_geography_detail (geography_detail_key),
    CONSTRAINT fk_fact_sales_shipping     FOREIGN KEY (shipping_key)         REFERENCES gold.dim_shipping (shipping_key)
);
GO

CREATE NONCLUSTERED INDEX ix_fact_sales_order_date   ON gold.fact_sales (order_date_key) INCLUDE (sales_amount, profit_amount, quantity);
CREATE NONCLUSTERED INDEX ix_fact_sales_ship_date    ON gold.fact_sales (ship_date_key);
CREATE NONCLUSTERED INDEX ix_fact_sales_customer     ON gold.fact_sales (customer_key) INCLUDE (order_date_key, sales_amount, profit_amount);
CREATE NONCLUSTERED INDEX ix_fact_sales_product      ON gold.fact_sales (product_key) INCLUDE (order_date_key, sales_amount, profit_amount);
CREATE NONCLUSTERED INDEX ix_fact_sales_geography    ON gold.fact_sales (geography_key) INCLUDE (order_date_key, sales_amount, profit_amount);
CREATE NONCLUSTERED INDEX ix_fact_sales_geo_detail   ON gold.fact_sales (geography_detail_key);
CREATE NONCLUSTERED INDEX ix_fact_sales_shipping     ON gold.fact_sales (shipping_key);
GO

-- 8. Hecho Demográfico: Población Anual por País (grano: 1 fila por país y año)
CREATE TABLE gold.fact_population (
    population_key      BIGINT IDENTITY(1,1) NOT NULL PRIMARY KEY,
    date_key            INT                  NOT NULL,
    geography_key       INT                  NOT NULL,
    year_num            SMALLINT             NOT NULL,
    population_total    BIGINT               NOT NULL,
    dwh_create_date     DATETIME2(0)         NOT NULL CONSTRAINT df_fact_pop_create DEFAULT SYSDATETIME(),
    CONSTRAINT ux_fact_population_geo_year UNIQUE (geography_key, year_num),
    CONSTRAINT fk_fact_population_date     FOREIGN KEY (date_key)      REFERENCES gold.dim_date (date_key),
    CONSTRAINT fk_fact_population_geo      FOREIGN KEY (geography_key) REFERENCES gold.dim_geography (geography_key)
);
GO

CREATE NONCLUSTERED INDEX ix_fact_population_date ON gold.fact_population (date_key) INCLUDE (geography_key, population_total);
GO

-- 9. Hecho Analítico D1 y D3: Resultados de Pronósticos (Prophet, SARIMA, Referencia)
CREATE TABLE gold.fact_forecast (
    forecast_key        BIGINT IDENTITY(1,1) NOT NULL PRIMARY KEY,
    decision_code       VARCHAR(10)          NOT NULL,
    scope_name          NVARCHAR(100)        NOT NULL,
    model_name          NVARCHAR(50)         NOT NULL,
    period_type         NVARCHAR(20)         NOT NULL,
    date_key            INT                  NOT NULL,
    geography_key       INT                  NOT NULL CONSTRAINT df_fact_forecast_geo DEFAULT (-1),
    actual_sales        DECIMAL(18,4)        NULL,
    predicted_sales     DECIMAL(18,4)        NOT NULL,
    lower_ci_95         DECIMAL(18,4)        NULL,
    upper_ci_95         DECIMAL(18,4)        NULL,
    rmse                DECIMAL(18,4)        NULL,
    mape                DECIMAL(10,4)        NULL,
    is_selected_model   BIT                  NOT NULL CONSTRAINT df_fact_forecast_sel DEFAULT (0),
    dwh_create_date     DATETIME2(0)         NOT NULL CONSTRAINT df_fact_forecast_create DEFAULT SYSDATETIME(),
    CONSTRAINT ux_fact_forecast_bk  UNIQUE (decision_code, scope_name, model_name, period_type, date_key),
    CONSTRAINT fk_fact_forecast_dt  FOREIGN KEY (date_key)      REFERENCES gold.dim_date (date_key),
    CONSTRAINT fk_fact_forecast_geo FOREIGN KEY (geography_key) REFERENCES gold.dim_geography (geography_key)
);
GO

CREATE NONCLUSTERED INDEX ix_fact_forecast_scope ON gold.fact_forecast (decision_code, scope_name, date_key);
GO

-- 10. Hecho Analítico D2: Resultados de Segmentación de Clientes (K-means y DBSCAN)
CREATE TABLE gold.fact_customer_segment (
    customer_segment_key BIGINT IDENTITY(1,1) NOT NULL PRIMARY KEY,
    customer_key         INT                  NOT NULL,
    algorithm_name       NVARCHAR(30)         NOT NULL,
    cluster_id           INT                  NOT NULL,
    cluster_label        NVARCHAR(100)        NOT NULL,
    recency_days         INT                  NOT NULL,
    frequency_orders     INT                  NOT NULL,
    monetary_sales       DECIMAL(18,4)        NOT NULL,
    total_profit         DECIMAL(18,4)        NOT NULL,
    avg_discount         DECIMAL(6,4)         NOT NULL,
    repurchase_90d_flag  BIT                  NOT NULL,
    silhouette_score     DECIMAL(8,4)         NULL,
    dwh_create_date      DATETIME2(0)         NOT NULL CONSTRAINT df_fact_cust_seg_create DEFAULT SYSDATETIME(),
    CONSTRAINT ux_fact_cust_seg_bk   UNIQUE (customer_key, algorithm_name),
    CONSTRAINT fk_fact_cust_seg_cust FOREIGN KEY (customer_key) REFERENCES gold.dim_customer (customer_key)
);
GO

CREATE NONCLUSTERED INDEX ix_fact_cust_seg_alg ON gold.fact_customer_segment (algorithm_name, cluster_id);
GO

PRINT '>> Modelo físico de la capa [gold] creado correctamente.';
GO
-- <<< FIN: sql/03_gold/01_ddl_gold.sql

-- >>> INICIO: sql/03_gold/02_proc_load_gold.sql
/*
================================================================================
Proyecto      : Bismac - Sistema de Soporte a la Decisión (INF432)
Script        : sql/03_gold/02_proc_load_gold.sql
Propósito     : Crea o actualiza el procedimiento almacenado gold.load_gold.
                Carga dimensiones (con SCD Tipo 1 y SCD Tipo 2 en dim_product,
                conservando claves sustitutas y miembro desconocido -1) y hechos
                físicos desde Silver, con idempotencia, control de errores y
                registro de cifras de control en etl.dwh_load_log.
Uso           : EXEC gold.load_gold;
================================================================================
*/

USE bismac_dw;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER PROCEDURE gold.load_gold
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @batch_id         UNIQUEIDENTIFIER = NEWID();
    DECLARE @batch_start_time DATETIME2(3)     = SYSDATETIME();
    DECLARE @batch_end_time   DATETIME2(3);
    DECLARE @start_time       DATETIME2(3);
    DECLARE @end_time         DATETIME2(3);
    DECLARE @duration_ms      INT;
    DECLARE @today            DATE             = CAST(SYSDATETIME() AS DATE);

    DECLARE @current_table    NVARCHAR(150) = N'N/A';
    DECLARE @source_table     NVARCHAR(150) = N'silver';
    DECLARE @rows_loaded      INT;
    DECLARE @sum_sales        DECIMAL(18,4);
    DECLARE @sum_profit       DECIMAL(18,4);
    DECLARE @sum_quantity     BIGINT;
    DECLARE @sum_population   BIGINT;

    BEGIN TRY
        PRINT '================================================================';
        PRINT 'Cargando Capa Gold - bismac_dw';
        PRINT 'Lote (batch_id) : ' + CAST(@batch_id AS NVARCHAR(36));
        PRINT '================================================================';

        ------------------------------------------------------------------------
        -- 1. gold.dim_date (2011-01-01 a 2015-12-31)
        ------------------------------------------------------------------------
        SET @current_table = N'gold.dim_date';
        SET @source_table  = N'Calendario generado (2011-2015)';
        SET @start_time    = SYSDATETIME();

        IF OBJECT_ID(N'tempdb..#dates_src') IS NOT NULL DROP TABLE #dates_src;

        ;WITH e1(n) AS (SELECT 1 UNION ALL SELECT 1 UNION ALL SELECT 1 UNION ALL SELECT 1 UNION ALL SELECT 1
                        UNION ALL SELECT 1 UNION ALL SELECT 1 UNION ALL SELECT 1 UNION ALL SELECT 1 UNION ALL SELECT 1),
        e2(n) AS (SELECT 1 FROM e1 a CROSS JOIN e1 b),
        e4(n) AS (SELECT 1 FROM e2 a CROSS JOIN e2 b),
        tally AS (
            SELECT TOP (DATEDIFF(DAY, '2011-01-01', '2015-12-31') + 1)
                ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) - 1 AS n
            FROM e4
        ),
        dates_base AS (
            SELECT DATEADD(DAY, n, CAST('2011-01-01' AS DATE)) AS full_date
            FROM tally
        )
        SELECT
            YEAR(full_date) * 10000 + MONTH(full_date) * 100 + DAY(full_date) AS date_key,
            full_date,
            CAST(YEAR(full_date) AS SMALLINT)                                  AS year_num,
            CAST(DATEPART(QUARTER, full_date) AS TINYINT)                      AS quarter_num,
            CONCAT('Q', DATEPART(QUARTER, full_date))                          AS quarter_name,
            CAST(MONTH(full_date) AS TINYINT)                                  AS month_num,
            CASE MONTH(full_date)
                WHEN 1  THEN N'Enero'      WHEN 2  THEN N'Febrero'
                WHEN 3  THEN N'Marzo'      WHEN 4  THEN N'Abril'
                WHEN 5  THEN N'Mayo'       WHEN 6  THEN N'Junio'
                WHEN 7  THEN N'Julio'      WHEN 8  THEN N'Agosto'
                WHEN 9  THEN N'Septiembre' WHEN 10 THEN N'Octubre'
                WHEN 11 THEN N'Noviembre'  WHEN 12 THEN N'Diciembre'
            END                                                                AS month_name,
            CASE MONTH(full_date)
                WHEN 1  THEN N'Ene' WHEN 2  THEN N'Feb' WHEN 3  THEN N'Mar'
                WHEN 4  THEN N'Abr' WHEN 5  THEN N'May' WHEN 6  THEN N'Jun'
                WHEN 7  THEN N'Jul' WHEN 8  THEN N'Ago' WHEN 9  THEN N'Sep'
                WHEN 10 THEN N'Oct' WHEN 11 THEN N'Nov' WHEN 12 THEN N'Dic'
            END                                                                AS month_short,
            CONVERT(CHAR(7), full_date, 120)                                   AS year_month,
            CAST(DATEPART(ISO_WEEK, full_date) AS TINYINT)                     AS week_of_year,
            CAST(DAY(full_date) AS TINYINT)                                    AS day_of_month,
            CAST(((DATEDIFF(DAY, '1900-01-01', full_date) % 7) + 1) AS TINYINT) AS day_of_week,
            CASE ((DATEDIFF(DAY, '1900-01-01', full_date) % 7) + 1)
                WHEN 1 THEN N'Lunes'     WHEN 2 THEN N'Martes'
                WHEN 3 THEN N'Miércoles' WHEN 4 THEN N'Jueves'
                WHEN 5 THEN N'Viernes'   WHEN 6 THEN N'Sábado'
                WHEN 7 THEN N'Domingo'
            END                                                                AS day_name,
            CAST(CASE WHEN ((DATEDIFF(DAY, '1900-01-01', full_date) % 7) + 1) IN (6, 7) THEN 1 ELSE 0 END AS BIT) AS is_weekend,
            CAST(CASE WHEN MONTH(full_date) = 1  AND DAY(full_date) = 1  THEN 1 ELSE 0 END AS BIT) AS is_year_start,
            CAST(CASE WHEN MONTH(full_date) = 12 AND DAY(full_date) = 31 THEN 1 ELSE 0 END AS BIT) AS is_year_end
        INTO #dates_src
        FROM dates_base;

        INSERT INTO gold.dim_date (
            date_key, full_date, year_num, quarter_num, quarter_name,
            month_num, month_name, month_short, year_month,
            week_of_year, day_of_month, day_of_week, day_name,
            is_weekend, is_year_start, is_year_end
        )
        SELECT
            s.date_key, s.full_date, s.year_num, s.quarter_num, s.quarter_name,
            s.month_num, s.month_name, s.month_short, s.year_month,
            s.week_of_year, s.day_of_month, s.day_of_week, s.day_name,
            s.is_weekend, s.is_year_start, s.is_year_end
        FROM #dates_src s
        LEFT JOIN gold.dim_date t ON t.date_key = s.date_key
        WHERE t.date_key IS NULL;

        DROP TABLE #dates_src;

        SELECT @rows_loaded = COUNT(*) FROM gold.dim_date;
        SET @end_time       = SYSDATETIME();
        SET @duration_ms    = DATEDIFF(MILLISECOND, @start_time, @end_time);

        INSERT INTO etl.dwh_load_log (
            batch_id, layer_name, procedure_name, table_name, source_file,
            rows_loaded, rows_rejected, status, dwh_start_time, dwh_end_time, duration_ms
        )
        VALUES (
            @batch_id, N'gold', N'gold.load_gold', @current_table, @source_table,
            @rows_loaded, 0, N'SUCCESS', @start_time, @end_time, @duration_ms
        );
        PRINT '>> gold.dim_date: ' + CAST(@rows_loaded AS NVARCHAR(20)) + ' filas (' + CAST(@duration_ms AS NVARCHAR(20)) + ' ms)';

        ------------------------------------------------------------------------
        -- 2. gold.dim_customer (SCD Tipo 1, grano: person_key)
        ------------------------------------------------------------------------
        SET @current_table = N'gold.dim_customer';
        SET @source_table  = N'silver.gs_sales';
        SET @start_time    = SYSDATETIME();

        IF OBJECT_ID(N'tempdb..#cust_src') IS NOT NULL DROP TABLE #cust_src;
        SELECT
            person_key,
            MAX(segment) AS segment
        INTO #cust_src
        FROM silver.gs_sales
        GROUP BY person_key;

        UPDATE tgt
        SET tgt.segment         = src.segment,
            tgt.dwh_update_date = SYSDATETIME()
        FROM gold.dim_customer tgt
        INNER JOIN #cust_src src
            ON tgt.person_key = src.person_key
        WHERE tgt.segment <> src.segment;

        INSERT INTO gold.dim_customer (person_key, segment)
        SELECT src.person_key, src.segment
        FROM #cust_src src
        LEFT JOIN gold.dim_customer tgt
            ON tgt.person_key = src.person_key
        WHERE tgt.customer_key IS NULL;

        DROP TABLE #cust_src;

        SELECT @rows_loaded = COUNT(*) FROM gold.dim_customer;
        SET @end_time       = SYSDATETIME();
        SET @duration_ms    = DATEDIFF(MILLISECOND, @start_time, @end_time);

        INSERT INTO etl.dwh_load_log (
            batch_id, layer_name, procedure_name, table_name, source_file,
            rows_loaded, rows_rejected, status, dwh_start_time, dwh_end_time, duration_ms
        )
        VALUES (
            @batch_id, N'gold', N'gold.load_gold', @current_table, @source_table,
            @rows_loaded, 0, N'SUCCESS', @start_time, @end_time, @duration_ms
        );
        PRINT '>> gold.dim_customer: ' + CAST(@rows_loaded AS NVARCHAR(20)) + ' filas (' + CAST(@duration_ms AS NVARCHAR(20)) + ' ms)';

        ------------------------------------------------------------------------
        -- 3. gold.dim_product (SCD Tipo 2, grano: product_id + product_name)
        ------------------------------------------------------------------------
        SET @current_table = N'gold.dim_product';
        SET @source_table  = N'silver.gs_sales';
        SET @start_time    = SYSDATETIME();

        IF OBJECT_ID(N'tempdb..#prd_src') IS NOT NULL DROP TABLE #prd_src;
        SELECT DISTINCT
            product_id,
            product_name,
            category,
            sub_category
        INTO #prd_src
        FROM silver.gs_sales;

        UPDATE tgt
        SET
            tgt.dwh_valid_to    = DATEADD(DAY, -1, @today),
            tgt.dwh_is_current  = 0,
            tgt.dwh_update_date = SYSDATETIME()
        FROM gold.dim_product tgt
        INNER JOIN #prd_src src
            ON tgt.product_id   = src.product_id
           AND tgt.product_name = src.product_name
        WHERE tgt.dwh_is_current = 1
          AND tgt.product_key <> -1
          AND (tgt.category <> src.category OR tgt.sub_category <> src.sub_category);

        INSERT INTO gold.dim_product (
            product_id, product_name, category, sub_category,
            dwh_valid_from, dwh_valid_to, dwh_is_current
        )
        SELECT
            src.product_id,
            src.product_name,
            src.category,
            src.sub_category,
            @today,
            '9999-12-31',
            1
        FROM #prd_src src
        LEFT JOIN gold.dim_product tgt
            ON tgt.product_id     = src.product_id
           AND tgt.product_name   = src.product_name
           AND tgt.dwh_is_current = 1
        WHERE tgt.product_key IS NULL;

        DROP TABLE #prd_src;

        SELECT @rows_loaded = COUNT(*) FROM gold.dim_product;
        SET @end_time       = SYSDATETIME();
        SET @duration_ms    = DATEDIFF(MILLISECOND, @start_time, @end_time);

        INSERT INTO etl.dwh_load_log (
            batch_id, layer_name, procedure_name, table_name, source_file,
            rows_loaded, rows_rejected, status, dwh_start_time, dwh_end_time, duration_ms
        )
        VALUES (
            @batch_id, N'gold', N'gold.load_gold', @current_table, @source_table,
            @rows_loaded, 0, N'SUCCESS', @start_time, @end_time, @duration_ms
        );
        PRINT '>> gold.dim_product: ' + CAST(@rows_loaded AS NVARCHAR(20)) + ' filas (' + CAST(@duration_ms AS NVARCHAR(20)) + ' ms)';

        ------------------------------------------------------------------------
        -- 4. gold.dim_geography (SCD Tipo 1, país conformado entre ambas fuentes)
        ------------------------------------------------------------------------
        SET @current_table = N'gold.dim_geography';
        SET @source_table  = N'silver.wb_country_metadata + silver.gs_sales';
        SET @start_time    = SYSDATETIME();

        IF OBJECT_ID(N'tempdb..#geo_src') IS NOT NULL DROP TABLE #geo_src;

        ;WITH sales_countries AS (
            SELECT
                country_code,
                MAX(country_name_std) AS country_name_std,
                MAX(country_raw)      AS country_name_gs
            FROM silver.gs_sales
            GROUP BY country_code
        ),
        pop_countries AS (
            SELECT DISTINCT country_code
            FROM silver.wb_population
        )
        SELECT
            COALESCE(m.country_code, sc.country_code)             AS country_code,
            COALESCE(m.country_name_wb, sc.country_name_std)      AS country_name_std,
            sc.country_name_gs,
            m.region                                              AS wb_region,
            m.income_group                                        AS wb_income_group,
            CAST(CASE WHEN pc.country_code IS NOT NULL THEN 1 ELSE 0 END AS BIT) AS has_wb_population,
            CAST(CASE WHEN sc.country_code IS NOT NULL THEN 1 ELSE 0 END AS BIT) AS in_sales_data
        INTO #geo_src
        FROM silver.wb_country_metadata m
        FULL OUTER JOIN sales_countries sc
            ON sc.country_code = m.country_code
        LEFT JOIN pop_countries pc
            ON pc.country_code = COALESCE(m.country_code, sc.country_code)
        WHERE ISNULL(m.is_aggregate, 0) = 0;

        UPDATE tgt
        SET
            tgt.country_name_std  = src.country_name_std,
            tgt.country_name_gs   = src.country_name_gs,
            tgt.wb_region         = src.wb_region,
            tgt.wb_income_group   = src.wb_income_group,
            tgt.has_wb_population = src.has_wb_population,
            tgt.in_sales_data     = src.in_sales_data,
            tgt.dwh_update_date   = SYSDATETIME()
        FROM gold.dim_geography tgt
        INNER JOIN #geo_src src
            ON tgt.country_code = src.country_code
        WHERE tgt.country_name_std  <> src.country_name_std
           OR ISNULL(tgt.country_name_gs, N'') <> ISNULL(src.country_name_gs, N'')
           OR ISNULL(tgt.wb_region, N'')       <> ISNULL(src.wb_region, N'')
           OR ISNULL(tgt.wb_income_group, N'') <> ISNULL(src.wb_income_group, N'')
           OR tgt.has_wb_population <> src.has_wb_population
           OR tgt.in_sales_data     <> src.in_sales_data;

        INSERT INTO gold.dim_geography (
            country_code, country_name_std, country_name_gs,
            wb_region, wb_income_group, has_wb_population, in_sales_data
        )
        SELECT
            src.country_code, src.country_name_std, src.country_name_gs,
            src.wb_region, src.wb_income_group, src.has_wb_population, src.in_sales_data
        FROM #geo_src src
        LEFT JOIN gold.dim_geography tgt
            ON tgt.country_code = src.country_code
        WHERE tgt.geography_key IS NULL;

        DROP TABLE #geo_src;

        SELECT @rows_loaded = COUNT(*) FROM gold.dim_geography;
        SET @end_time       = SYSDATETIME();
        SET @duration_ms    = DATEDIFF(MILLISECOND, @start_time, @end_time);

        INSERT INTO etl.dwh_load_log (
            batch_id, layer_name, procedure_name, table_name, source_file,
            rows_loaded, rows_rejected, status, dwh_start_time, dwh_end_time, duration_ms
        )
        VALUES (
            @batch_id, N'gold', N'gold.load_gold', @current_table, @source_table,
            @rows_loaded, 0, N'SUCCESS', @start_time, @end_time, @duration_ms
        );
        PRINT '>> gold.dim_geography: ' + CAST(@rows_loaded AS NVARCHAR(20)) + ' filas (' + CAST(@duration_ms AS NVARCHAR(20)) + ' ms)';

        ------------------------------------------------------------------------
        -- 5. gold.dim_geography_detail (SCD Tipo 1, detalle comercial ventas)
        ------------------------------------------------------------------------
        SET @current_table = N'gold.dim_geography_detail';
        SET @source_table  = N'silver.gs_sales';
        SET @start_time    = SYSDATETIME();

        IF OBJECT_ID(N'tempdb..#geodet_src') IS NOT NULL DROP TABLE #geodet_src;
        SELECT DISTINCT
            country_code,
            country_name_std,
            market,
            region,
            state,
            city,
            ISNULL(postal_code, N'N/D') AS postal_code
        INTO #geodet_src
        FROM silver.gs_sales;

        UPDATE tgt
        SET
            tgt.country_name_std = src.country_name_std,
            tgt.dwh_update_date  = SYSDATETIME()
        FROM gold.dim_geography_detail tgt
        INNER JOIN #geodet_src src
            ON tgt.country_code = src.country_code
           AND tgt.market       = src.market
           AND tgt.region       = src.region
           AND tgt.state        = src.state
           AND tgt.city         = src.city
           AND tgt.postal_code  = src.postal_code
        WHERE tgt.country_name_std <> src.country_name_std;

        INSERT INTO gold.dim_geography_detail (
            country_code, country_name_std, market, region, state, city, postal_code
        )
        SELECT
            src.country_code, src.country_name_std, src.market, src.region, src.state, src.city, src.postal_code
        FROM #geodet_src src
        LEFT JOIN gold.dim_geography_detail tgt
            ON tgt.country_code = src.country_code
           AND tgt.market       = src.market
           AND tgt.region       = src.region
           AND tgt.state        = src.state
           AND tgt.city         = src.city
           AND tgt.postal_code  = src.postal_code
        WHERE tgt.geography_detail_key IS NULL;

        DROP TABLE #geodet_src;

        SELECT @rows_loaded = COUNT(*) FROM gold.dim_geography_detail;
        SET @end_time       = SYSDATETIME();
        SET @duration_ms    = DATEDIFF(MILLISECOND, @start_time, @end_time);

        INSERT INTO etl.dwh_load_log (
            batch_id, layer_name, procedure_name, table_name, source_file,
            rows_loaded, rows_rejected, status, dwh_start_time, dwh_end_time, duration_ms
        )
        VALUES (
            @batch_id, N'gold', N'gold.load_gold', @current_table, @source_table,
            @rows_loaded, 0, N'SUCCESS', @start_time, @end_time, @duration_ms
        );
        PRINT '>> gold.dim_geography_detail: ' + CAST(@rows_loaded AS NVARCHAR(20)) + ' filas (' + CAST(@duration_ms AS NVARCHAR(20)) + ' ms)';

        ------------------------------------------------------------------------
        -- 6. gold.dim_shipping (SCD Tipo 1)
        ------------------------------------------------------------------------
        SET @current_table = N'gold.dim_shipping';
        SET @source_table  = N'silver.gs_sales';
        SET @start_time    = SYSDATETIME();

        IF OBJECT_ID(N'tempdb..#ship_src') IS NOT NULL DROP TABLE #ship_src;
        SELECT DISTINCT ship_mode, order_priority
        INTO #ship_src
        FROM silver.gs_sales;

        INSERT INTO gold.dim_shipping (ship_mode, order_priority)
        SELECT src.ship_mode, src.order_priority
        FROM #ship_src src
        LEFT JOIN gold.dim_shipping tgt
            ON tgt.ship_mode      = src.ship_mode
           AND tgt.order_priority = src.order_priority
        WHERE tgt.shipping_key IS NULL;

        DROP TABLE #ship_src;

        SELECT @rows_loaded = COUNT(*) FROM gold.dim_shipping;
        SET @end_time       = SYSDATETIME();
        SET @duration_ms    = DATEDIFF(MILLISECOND, @start_time, @end_time);

        INSERT INTO etl.dwh_load_log (
            batch_id, layer_name, procedure_name, table_name, source_file,
            rows_loaded, rows_rejected, status, dwh_start_time, dwh_end_time, duration_ms
        )
        VALUES (
            @batch_id, N'gold', N'gold.load_gold', @current_table, @source_table,
            @rows_loaded, 0, N'SUCCESS', @start_time, @end_time, @duration_ms
        );
        PRINT '>> gold.dim_shipping: ' + CAST(@rows_loaded AS NVARCHAR(20)) + ' filas (' + CAST(@duration_ms AS NVARCHAR(20)) + ' ms)';

        ------------------------------------------------------------------------
        -- 7. gold.fact_population (TRUNCATE + INSERT idempotente)
        ------------------------------------------------------------------------
        SET @current_table = N'gold.fact_population';
        SET @source_table  = N'silver.wb_population';
        SET @start_time    = SYSDATETIME();

        TRUNCATE TABLE gold.fact_population;

        INSERT INTO gold.fact_population (
            date_key, geography_key, year_num, population_total
        )
        SELECT
            ISNULL(dd.date_key, -1)       AS date_key,
            ISNULL(dg.geography_key, -1)  AS geography_key,
            p.year_num,
            p.population_total
        FROM silver.wb_population p
        LEFT JOIN gold.dim_date dd
            ON dd.date_key = (CAST(p.year_num AS INT) * 10000 + 101)
        LEFT JOIN gold.dim_geography dg
            ON dg.country_code = p.country_code;

        SET @rows_loaded = @@ROWCOUNT;

        SELECT @sum_population = SUM(population_total)
        FROM gold.fact_population
        WHERE year_num = 2014;

        SET @end_time    = SYSDATETIME();
        SET @duration_ms = DATEDIFF(MILLISECOND, @start_time, @end_time);

        INSERT INTO etl.dwh_load_log (
            batch_id, layer_name, procedure_name, table_name, source_file,
            rows_loaded, rows_rejected, control_population_sum,
            status, dwh_start_time, dwh_end_time, duration_ms
        )
        VALUES (
            @batch_id, N'gold', N'gold.load_gold', @current_table, @source_table,
            @rows_loaded, 0, @sum_population,
            N'SUCCESS', @start_time, @end_time, @duration_ms
        );
        PRINT '>> gold.fact_population: ' + CAST(@rows_loaded AS NVARCHAR(20)) + ' filas (' + CAST(@duration_ms AS NVARCHAR(20)) + ' ms)';

        ------------------------------------------------------------------------
        -- 8. gold.fact_sales (TRUNCATE + INSERT idempotente con lookups)
        ------------------------------------------------------------------------
        SET @current_table = N'gold.fact_sales';
        SET @source_table  = N'silver.gs_sales';
        SET @start_time    = SYSDATETIME();

        TRUNCATE TABLE gold.fact_sales;

        INSERT INTO gold.fact_sales (
            row_id, order_id, customer_id,
            order_date_key, ship_date_key, customer_key, product_key,
            geography_key, geography_detail_key, shipping_key,
            sales_amount, quantity, discount_rate, profit_amount, shipping_cost
        )
        SELECT
            s.row_id,
            s.order_id,
            s.customer_id,
            ISNULL(dd_ord.date_key, -1)           AS order_date_key,
            ISNULL(dd_shp.date_key, -1)           AS ship_date_key,
            ISNULL(dc.customer_key, -1)           AS customer_key,
            ISNULL(dp.product_key, -1)            AS product_key,
            ISNULL(dg.geography_key, -1)          AS geography_key,
            ISNULL(dgd.geography_detail_key, -1)  AS geography_detail_key,
            ISNULL(ds.shipping_key, -1)           AS shipping_key,
            s.sales,
            s.quantity,
            s.discount,
            s.profit,
            s.shipping_cost
        FROM silver.gs_sales s
        LEFT JOIN gold.dim_date dd_ord
            ON dd_ord.full_date = s.order_date
        LEFT JOIN gold.dim_date dd_shp
            ON dd_shp.full_date = s.ship_date
        LEFT JOIN gold.dim_customer dc
            ON dc.person_key = s.person_key
        LEFT JOIN gold.dim_product dp
            ON dp.product_id     = s.product_id
           AND dp.product_name   = s.product_name
           AND dp.dwh_is_current = 1
        LEFT JOIN gold.dim_geography dg
            ON dg.country_code = s.country_code
        LEFT JOIN gold.dim_geography_detail dgd
            ON dgd.country_code = s.country_code
           AND dgd.market       = s.market
           AND dgd.region       = s.region
           AND dgd.state        = s.state
           AND dgd.city         = s.city
           AND dgd.postal_code  = ISNULL(s.postal_code, N'N/D')
        LEFT JOIN gold.dim_shipping ds
            ON ds.ship_mode      = s.ship_mode
           AND ds.order_priority = s.order_priority;

        SET @rows_loaded = @@ROWCOUNT;

        SELECT
            @sum_sales    = SUM(sales_amount),
            @sum_profit   = SUM(profit_amount),
            @sum_quantity = SUM(quantity)
        FROM gold.fact_sales;

        SET @end_time    = SYSDATETIME();
        SET @duration_ms = DATEDIFF(MILLISECOND, @start_time, @end_time);

        INSERT INTO etl.dwh_load_log (
            batch_id, layer_name, procedure_name, table_name, source_file,
            rows_loaded, rows_rejected,
            control_sales_sum, control_profit_sum, control_quantity_sum,
            status, dwh_start_time, dwh_end_time, duration_ms
        )
        VALUES (
            @batch_id, N'gold', N'gold.load_gold', @current_table, @source_table,
            @rows_loaded, 0,
            @sum_sales, @sum_profit, @sum_quantity,
            N'SUCCESS', @start_time, @end_time, @duration_ms
        );
        PRINT '>> gold.fact_sales: ' + CAST(@rows_loaded AS NVARCHAR(20)) + ' filas (' + CAST(@duration_ms AS NVARCHAR(20)) + ' ms)';

        SET @batch_end_time = SYSDATETIME();
        PRINT '================================================================';
        PRINT 'Carga de Capa Gold finalizada.';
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
        PRINT 'ERROR DURANTE LA CARGA DE LA CAPA GOLD';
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
            @batch_id, N'gold', N'gold.load_gold', @current_table, @source_table,
            0, 0, N'ERROR',
            @err_num, @err_state, @err_msg,
            ISNULL(@start_time, @batch_start_time), @err_time, @err_ms
        );

        THROW;
    END CATCH
END;
GO
-- <<< FIN: sql/03_gold/02_proc_load_gold.sql

-- >>> INICIO: sql/03_gold/03_vistas_mineria_gold.sql
/*
================================================================================
Proyecto      : Bismac - Sistema de Soporte a la Decisión (INF432)
Script        : sql/03_gold/03_vistas_mineria_gold.sql
Propósito     : Crea las vistas en la capa Gold que alimentan directamente los
                notebooks de minería de datos en Python (D1, D2 y D3), evitando
                que la minería lea de Silver o Bronze.
================================================================================
*/

USE bismac_dw;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

PRINT '>> Creando vistas de minería en [gold]...';
GO

-- D1: Serie mensual de ventas de Technology (2011-2014)
CREATE OR ALTER VIEW gold.vw_sales_monthly_technology AS
SELECT
    dd.year_num,
    dd.month_num,
    dd.year_month,
    DATEFROMPARTS(dd.year_num, dd.month_num, 1)                 AS month_start_date,
    SUM(fs.sales_amount)                                        AS total_sales,
    SUM(fs.profit_amount)                                       AS total_profit,
    SUM(fs.quantity)                                            AS total_quantity,
    COUNT(DISTINCT CONCAT(fs.order_id, N'|', fs.customer_id, N'|', fs.order_date_key)) AS order_count,
    COUNT(*)                                                    AS line_count
FROM gold.fact_sales fs
INNER JOIN gold.dim_date dd
    ON dd.date_key = fs.order_date_key
INNER JOIN gold.dim_product dp
    ON dp.product_key = fs.product_key
WHERE dp.category = N'Technology'
GROUP BY dd.year_num, dd.month_num, dd.year_month;
GO

-- D2: Variables RFM, rentabilidad y recompra a 90 días por persona (person_key)
CREATE OR ALTER VIEW gold.vw_customer_rfm_features AS
WITH customer_orders AS (
    SELECT
        fs.customer_key,
        dc.person_key,
        dc.segment,
        fs.order_id,
        fs.customer_id,
        dd.full_date AS order_date
    FROM gold.fact_sales fs
    INNER JOIN gold.dim_customer dc
        ON dc.customer_key = fs.customer_key
    INNER JOIN gold.dim_date dd
        ON dd.date_key = fs.order_date_key
    WHERE fs.customer_key <> -1
    GROUP BY fs.customer_key, dc.person_key, dc.segment, fs.order_id, fs.customer_id, dd.full_date
),
order_gaps AS (
    SELECT
        customer_key,
        DATEDIFF(DAY, LAG(order_date) OVER (PARTITION BY customer_key ORDER BY order_date, order_id), order_date) AS days_since_prev_order
    FROM customer_orders
),
repurchase_flags AS (
    SELECT
        customer_key,
        CAST(MAX(CASE WHEN days_since_prev_order IS NOT NULL AND days_since_prev_order <= 90 THEN 1 ELSE 0 END) AS BIT) AS repurchase_90d_flag
    FROM order_gaps
    GROUP BY customer_key
),
customer_metrics AS (
    SELECT
        fs.customer_key,
        dc.person_key,
        dc.segment,
        DATEDIFF(DAY, MAX(dd.full_date), CAST('2014-12-31' AS DATE)) AS recency_days,
        COUNT(DISTINCT CONCAT(fs.order_id, N'|', fs.customer_id, N'|', fs.order_date_key)) AS frequency_orders,
        SUM(fs.sales_amount)                                         AS monetary_sales,
        SUM(fs.profit_amount)                                        AS total_profit,
        AVG(fs.discount_rate)                                        AS avg_discount,
        SUM(fs.quantity)                                             AS total_quantity,
        MIN(dd.full_date)                                            AS first_order_date,
        MAX(dd.full_date)                                            AS last_order_date
    FROM gold.fact_sales fs
    INNER JOIN gold.dim_customer dc
        ON dc.customer_key = fs.customer_key
    INNER JOIN gold.dim_date dd
        ON dd.date_key = fs.order_date_key
    WHERE fs.customer_key <> -1
    GROUP BY fs.customer_key, dc.person_key, dc.segment
)
SELECT
    cm.customer_key,
    cm.person_key,
    cm.segment,
    cm.recency_days,
    cm.frequency_orders,
    cm.monetary_sales,
    cm.total_profit,
    CAST(cm.avg_discount AS DECIMAL(6,4)) AS avg_discount,
    cm.total_quantity,
    cm.first_order_date,
    cm.last_order_date,
    ISNULL(rf.repurchase_90d_flag, 0)     AS repurchase_90d_flag
FROM customer_metrics cm
LEFT JOIN repurchase_flags rf
    ON rf.customer_key = cm.customer_key;
GO

-- D3: Series mensuales por país (Australia, Francia, Alemania)
CREATE OR ALTER VIEW gold.vw_sales_monthly_d3_countries AS
SELECT
    dg.geography_key,
    dg.country_code,
    dg.country_name_std,
    dd.year_num,
    dd.month_num,
    dd.year_month,
    DATEFROMPARTS(dd.year_num, dd.month_num, 1) AS month_start_date,
    SUM(fs.sales_amount)                        AS total_sales,
    SUM(fs.profit_amount)                       AS total_profit,
    SUM(fs.quantity)                            AS total_quantity
FROM gold.fact_sales fs
INNER JOIN gold.dim_date dd
    ON dd.date_key = fs.order_date_key
INNER JOIN gold.dim_geography dg
    ON dg.geography_key = fs.geography_key
WHERE dg.country_code IN ('AUS', 'FRA', 'DEU')
GROUP BY dg.geography_key, dg.country_code, dg.country_name_std, dd.year_num, dd.month_num, dd.year_month;
GO

-- D3: Resumen anual integrado (Ventas + Población) para KPIs por país
CREATE OR ALTER VIEW gold.vw_d3_country_annual_kpis AS
WITH annual_sales AS (
    SELECT
        fs.geography_key,
        dd.year_num,
        SUM(fs.sales_amount)  AS total_sales,
        SUM(fs.profit_amount) AS total_profit,
        SUM(fs.quantity)      AS total_quantity
    FROM gold.fact_sales fs
    INNER JOIN gold.dim_date dd
        ON dd.date_key = fs.order_date_key
    GROUP BY fs.geography_key, dd.year_num
)
SELECT
    dg.geography_key,
    dg.country_code,
    dg.country_name_std,
    s.year_num,
    s.total_sales,
    s.total_profit,
    s.total_quantity,
    fp.population_total,
    CAST(s.total_profit / NULLIF(s.total_sales, 0) AS DECIMAL(10,6))                AS profit_margin,
    CAST(s.total_sales / NULLIF(CAST(fp.population_total AS DECIMAL(18,4)), 0) AS DECIMAL(18,6)) AS sales_per_capita,
    LAG(s.total_sales) OVER (PARTITION BY dg.geography_key ORDER BY s.year_num)     AS prev_year_sales,
    CAST(
        (s.total_sales - LAG(s.total_sales) OVER (PARTITION BY dg.geography_key ORDER BY s.year_num))
        / NULLIF(LAG(s.total_sales) OVER (PARTITION BY dg.geography_key ORDER BY s.year_num), 0)
        AS DECIMAL(10,6)
    ) AS yoy_sales_growth
FROM annual_sales s
INNER JOIN gold.dim_geography dg
    ON dg.geography_key = s.geography_key
LEFT JOIN gold.fact_population fp
    ON fp.geography_key = s.geography_key
   AND fp.year_num      = s.year_num
WHERE dg.geography_key <> -1;
GO

PRINT '>> Vistas de minería en [gold] creadas correctamente.';
GO
-- <<< FIN: sql/03_gold/03_vistas_mineria_gold.sql


USE bismac_dw;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

-- =============================================================================
-- DETECCIÓN AUTOMÁTICA DE LA CARPETA data\processed
-- Si tu carpeta está en una ubicación distinta o Windows bloquea el acceso a
-- tu carpeta de usuario, copia data\processed a C:\sql\bismac_dw\data\processed
-- o asigna @custom_data_dir abajo (ej. N'D:\Proyecto\data\processed').
-- =============================================================================
DECLARE @custom_data_dir NVARCHAR(500) = NULL;

DECLARE @win_user NVARCHAR(128) = CASE
    WHEN CHARINDEX(N'\', SUSER_SNAME()) > 0
    THEN RIGHT(SUSER_SNAME(), LEN(SUSER_SNAME()) - CHARINDEX(N'\', SUSER_SNAME()))
    ELSE SUSER_SNAME()
END;

DECLARE @candidates TABLE (ord INT, dir_path NVARCHAR(500));
IF @custom_data_dir IS NOT NULL AND LTRIM(RTRIM(@custom_data_dir)) <> N''
    INSERT INTO @candidates (ord, dir_path) VALUES (0, LTRIM(RTRIM(@custom_data_dir)));

INSERT INTO @candidates (ord, dir_path) VALUES
    (1,  N'C:\sql\bismac_dw\data\processed'),
    (2,  N'D:\sql\bismac_dw\data\processed'),
    (3,  N'C:\Users\' + @win_user + N'\Documents\GitHub\FinalProySoporte\data\processed'),
    (4,  N'C:\Users\' + @win_user + N'\Documents\FinalProySoporte\data\processed'),
    (5,  N'C:\Users\' + @win_user + N'\Desktop\FinalProySoporte\data\processed'),
    (6,  N'C:\Users\' + @win_user + N'\Downloads\FinalProySoporte\data\processed'),
    (7,  N'C:\Users\' + @win_user + N'\OneDrive\Documents\GitHub\FinalProySoporte\data\processed'),
    (8,  N'C:\Users\' + @win_user + N'\OneDrive\Documentos\GitHub\FinalProySoporte\data\processed'),
    (9,  N'C:\Users\' + @win_user + N'\source\repos\FinalProySoporte\data\processed'),
    (10, N'C:\Users\Public\bismac_dw_data');

DECLARE @found_dir NVARCHAR(500) = NULL;
DECLARE @ord INT;
DECLARE @cand_dir NVARCHAR(500);
DECLARE @probe_sql NVARCHAR(MAX);

DECLARE cur_dir CURSOR LOCAL FAST_FORWARD FOR
    SELECT ord, dir_path FROM @candidates ORDER BY ord;
OPEN cur_dir;
FETCH NEXT FROM cur_dir INTO @ord, @cand_dir;
WHILE @@FETCH_STATUS = 0 AND @found_dir IS NULL
BEGIN
    BEGIN TRY
        SET @probe_sql = N'DECLARE @sz BIGINT; SELECT @sz = DATALENGTH(BulkColumn) FROM OPENROWSET(BULK N'''
            + REPLACE(@cand_dir + N'\banco_mundial_poblacion.csv', N'''', N'''''')
            + N''', SINGLE_BLOB) AS x;';
        EXEC sys.sp_executesql @probe_sql;
        SET @found_dir = @cand_dir;
    END TRY
    BEGIN CATCH
    END CATCH;
    FETCH NEXT FROM cur_dir INTO @ord, @cand_dir;
END;
CLOSE cur_dir;
DEALLOCATE cur_dir;

IF @found_dir IS NULL
BEGIN
    DECLARE @err_path_msg NVARCHAR(1000) =
        N'No se pudo leer data\processed automáticamente para el usuario [' + @win_user
        + N']. Solución: copia la carpeta data\processed a C:\sql\bismac_dw\data\processed (recomendado para permisos de SQL Server) o asigna tu ruta local en @custom_data_dir.';
    THROW 50010, @err_path_msg, 1;
END;

PRINT '>> Carpeta de datos detectada: ' + @found_dir;

MERGE etl.dwh_config AS tgt
USING (
    SELECT
        N'data_processed_dir' AS config_key,
        @found_dir            AS config_value,
        N'Ruta a data/processed/ detectada automáticamente para bronze.load_bronze' AS description
) AS src
ON tgt.config_key = src.config_key
WHEN MATCHED THEN
    UPDATE SET
        tgt.config_value   = src.config_value,
        tgt.description    = src.description,
        tgt.dwh_updated_at = SYSDATETIME()
WHEN NOT MATCHED THEN
    INSERT (config_key, config_value, description)
    VALUES (src.config_key, src.config_value, src.description);
GO

-- =============================================================================
-- CARGA COMPLETA #1 (Bronce -> Plata -> Oro)
-- =============================================================================
PRINT '>> Ejecutando CARGA COMPLETA #1...';
EXEC bronze.load_bronze;
EXEC silver.load_silver;
EXEC gold.load_gold;
GO

-- =============================================================================
-- CARGA COMPLETA #2 (Prueba de idempotencia sin duplicación)
-- =============================================================================
PRINT '>> Ejecutando CARGA COMPLETA #2 (prueba de idempotencia)...';
EXEC bronze.load_bronze;
EXEC silver.load_silver;
EXEC gold.load_gold;
GO

-- =============================================================================
-- CONCILIACIÓN DE CIFRAS DE CONTROL BRONZE -> SILVER -> GOLD
-- =============================================================================
PRINT '>> Conciliación Bronze -> Silver -> Gold:';
SELECT
    N'1. Bronze (gs_sales)' AS capa,
    COUNT(*)                AS filas,
    SUM(TRY_CAST(sales AS DECIMAL(18,4)))  AS total_sales,
    SUM(TRY_CAST(profit AS DECIMAL(18,4))) AS total_profit,
    SUM(TRY_CAST(quantity AS BIGINT))      AS total_quantity
FROM bronze.gs_sales
UNION ALL
SELECT
    N'2. Silver (gs_sales)',
    COUNT(*),
    SUM(sales),
    SUM(profit),
    SUM(quantity)
FROM silver.gs_sales
UNION ALL
SELECT
    N'3. Gold (fact_sales)',
    COUNT(*),
    SUM(sales_amount),
    SUM(profit_amount),
    SUM(quantity)
FROM gold.fact_sales;

SELECT
    N'2. Silver (wb_population 2014)' AS capa,
    COUNT(*)                          AS paises_2014,
    SUM(population_total)             AS poblacion_2014
FROM silver.wb_population
WHERE year_num = 2014
UNION ALL
SELECT
    N'3. Gold (fact_population 2014)',
    COUNT(*),
    SUM(population_total)
FROM gold.fact_population
WHERE year_num = 2014;

SELECT
    load_log_id,
    layer_name,
    table_name,
    rows_loaded,
    rows_rejected,
    control_sales_sum,
    control_profit_sum,
    control_quantity_sum,
    control_population_sum,
    status,
    duration_ms
FROM etl.dwh_load_log
ORDER BY load_log_id;
GO

-- >>> INICIO: sql/04_consultas/01_consultas_analiticas.sql
/*
================================================================================
Proyecto      : Bismac - Sistema de Soporte a la Decisión (INF432)
Script        : sql/04_consultas/01_consultas_analiticas.sql
Propósito     : Consultas analíticas sobre la capa Gold con operaciones OLAP
                (ROLLUP, CUBE) y funciones de ventana (LAG, RANK, DENSE_RANK,
                NTILE, SUM/AVG OVER) alineadas a las decisiones D1, D2 y D3.
================================================================================
*/

USE bismac_dw;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

--------------------------------------------------------------------------------
-- Consulta 1 (D1): Ventas y ganancia por año y categoría con ROLLUP y acumulado
--------------------------------------------------------------------------------
WITH cat_anual AS (
    SELECT
        dd.year_num,
        dp.category,
        SUM(fs.sales_amount)  AS ventas,
        SUM(fs.profit_amount) AS ganancia,
        SUM(fs.quantity)      AS unidades
    FROM gold.fact_sales fs
    INNER JOIN gold.dim_date dd
        ON dd.date_key = fs.order_date_key
    INNER JOIN gold.dim_product dp
        ON dp.product_key = fs.product_key
    GROUP BY ROLLUP (dd.year_num, dp.category)
)
SELECT
    CASE WHEN year_num IS NULL THEN N'TOTAL GENERAL' ELSE CAST(year_num AS NVARCHAR(20)) END AS anio,
    ISNULL(category, N'SUBTOTAL AÑO')                                                        AS categoria,
    ventas,
    ganancia,
    CAST(ganancia / NULLIF(ventas, 0) * 100.0 AS DECIMAL(8,2))                               AS margen_pct,
    unidades,
    CASE
        WHEN year_num IS NOT NULL AND category IS NOT NULL
        THEN CAST(ventas / NULLIF(SUM(CASE WHEN year_num IS NOT NULL AND category IS NOT NULL THEN ventas ELSE 0 END)
             OVER (PARTITION BY year_num), 0) * 100.0 AS DECIMAL(8,2))
        ELSE NULL
    END                                                                                      AS pct_del_anio,
    CASE
        WHEN year_num IS NOT NULL AND category IS NOT NULL
        THEN SUM(ventas) OVER (PARTITION BY category ORDER BY year_num ROWS UNBOUNDED PRECEDING)
        ELSE NULL
    END                                                                                      AS ventas_acum_categoria
FROM cat_anual
ORDER BY ISNULL(year_num, 9999), CASE WHEN category IS NULL THEN 1 ELSE 0 END, category;
GO

--------------------------------------------------------------------------------
-- Consulta 2 (D1): Serie mensual de Technology (media móvil 3m y variación YoY)
--------------------------------------------------------------------------------
SELECT
    year_month,
    total_sales,
    total_profit,
    CAST(total_profit / NULLIF(total_sales, 0) * 100.0 AS DECIMAL(8,2))                     AS margen_pct,
    CAST(AVG(total_sales) OVER (ORDER BY year_month ROWS BETWEEN 2 PRECEDING AND CURRENT ROW) AS DECIMAL(18,2)) AS media_movil_3m,
    SUM(total_sales) OVER (PARTITION BY year_num ORDER BY month_num ROWS UNBOUNDED PRECEDING) AS acum_anual,
    LAG(total_sales, 12) OVER (ORDER BY year_month)                                         AS ventas_mismo_mes_anio_ant,
    CAST(
        (total_sales - LAG(total_sales, 12) OVER (ORDER BY year_month))
        / NULLIF(LAG(total_sales, 12) OVER (ORDER BY year_month), 0) * 100.0
        AS DECIMAL(8,2)
    )                                                                                       AS var_interanual_pct
FROM gold.vw_sales_monthly_technology
ORDER BY year_month;
GO

--------------------------------------------------------------------------------
-- Consulta 3 (D2): Matriz Segmento x Modo de Envío con CUBE y participación
--------------------------------------------------------------------------------
WITH seg_ship AS (
    SELECT
        dc.segment,
        ds.ship_mode,
        COUNT(*)                  AS lineas,
        COUNT(DISTINCT dc.person_key) AS clientes_unicos,
        SUM(fs.sales_amount)      AS ventas,
        SUM(fs.profit_amount)     AS ganancia,
        AVG(fs.discount_rate)     AS descuento_prom
    FROM gold.fact_sales fs
    INNER JOIN gold.dim_customer dc
        ON dc.customer_key = fs.customer_key
    INNER JOIN gold.dim_shipping ds
        ON ds.shipping_key = fs.shipping_key
    GROUP BY CUBE (dc.segment, ds.ship_mode)
)
SELECT
    ISNULL(segment, N'TODOS LOS SEGMENTOS')   AS segmento,
    ISNULL(ship_mode, N'TODOS LOS MODOS')     AS modo_envio,
    lineas,
    clientes_unicos,
    ventas,
    ganancia,
    CAST(ganancia / NULLIF(ventas, 0) * 100.0 AS DECIMAL(8,2))      AS margen_pct,
    CAST(descuento_prom * 100.0 AS DECIMAL(6,2))                    AS descuento_prom_pct,
    CASE
        WHEN segment IS NOT NULL AND ship_mode IS NOT NULL
        THEN RANK() OVER (PARTITION BY segment, CASE WHEN ship_mode IS NULL THEN 1 ELSE 0 END ORDER BY ventas DESC)
        ELSE NULL
    END                                                             AS ranking_en_segmento
FROM seg_ship
ORDER BY
    CASE WHEN segment IS NULL THEN 1 ELSE 0 END,
    segment,
    CASE WHEN ship_mode IS NULL THEN 1 ELSE 0 END,
    ventas DESC;
GO

--------------------------------------------------------------------------------
-- Consulta 4 (D2): Quintiles de valor de clientes (NTILE + Pareto acumulado)
--------------------------------------------------------------------------------
WITH clientes_ranked AS (
    SELECT
        person_key,
        segment,
        recency_days,
        frequency_orders,
        monetary_sales,
        total_profit,
        avg_discount,
        NTILE(5) OVER (ORDER BY monetary_sales DESC) AS quintil_valor,
        DENSE_RANK() OVER (ORDER BY total_profit DESC) AS ranking_ganancia,
        SUM(monetary_sales) OVER (ORDER BY monetary_sales DESC ROWS UNBOUNDED PRECEDING)
            / NULLIF(SUM(monetary_sales) OVER (), 0) * 100.0 AS pct_acum_ventas
    FROM gold.vw_customer_rfm_features
)
SELECT
    quintil_valor,
    COUNT(*)                                                                AS clientes,
    SUM(CASE WHEN recency_days <= 90 THEN 1 ELSE 0 END)                     AS activos_ult_90d,
    CAST(AVG(CAST(recency_days AS DECIMAL(10,2))) AS DECIMAL(10,1))         AS recencia_prom_dias,
    CAST(AVG(CAST(frequency_orders AS DECIMAL(10,2))) AS DECIMAL(10,2))     AS frecuencia_prom,
    SUM(monetary_sales)                                                     AS ventas_totales,
    SUM(total_profit)                                                       AS ganancia_total,
    CAST(MAX(pct_acum_ventas) AS DECIMAL(8,2))                              AS pareto_acum_pct
FROM clientes_ranked
GROUP BY quintil_valor
ORDER BY quintil_valor;
GO

--------------------------------------------------------------------------------
-- Consulta 5 (D3): Mercados y Top países por mercado con ROLLUP y RANK
--------------------------------------------------------------------------------
WITH geo_ventas AS (
    SELECT
        dgd.market,
        dg.country_name_std,
        SUM(fs.sales_amount)  AS ventas,
        SUM(fs.profit_amount) AS ganancia,
        SUM(fs.quantity)      AS unidades
    FROM gold.fact_sales fs
    INNER JOIN gold.dim_geography dg
        ON dg.geography_key = fs.geography_key
    INNER JOIN gold.dim_geography_detail dgd
        ON dgd.geography_detail_key = fs.geography_detail_key
    GROUP BY ROLLUP (dgd.market, dg.country_name_std)
),
geo_ranked AS (
    SELECT
        market,
        country_name_std,
        ventas,
        ganancia,
        unidades,
        CAST(ganancia / NULLIF(ventas, 0) * 100.0 AS DECIMAL(8,2)) AS margen_pct,
        CASE
            WHEN market IS NOT NULL AND country_name_std IS NOT NULL
            THEN RANK() OVER (PARTITION BY market, CASE WHEN country_name_std IS NULL THEN 1 ELSE 0 END ORDER BY ventas DESC)
            ELSE NULL
        END AS rank_en_mercado
    FROM geo_ventas
)
SELECT
    ISNULL(market, N'TOTAL GLOBAL')           AS mercado,
    ISNULL(country_name_std, N'SUBTOTAL MERCADO') AS pais,
    ventas,
    ganancia,
    margen_pct,
    unidades,
    rank_en_mercado
FROM geo_ranked
WHERE rank_en_mercado IS NULL OR rank_en_mercado <= 3
ORDER BY
    CASE WHEN market IS NULL THEN 1 ELSE 0 END,
    market,
    CASE WHEN country_name_std IS NULL THEN 1 ELSE 0 END,
    rank_en_mercado;
GO

--------------------------------------------------------------------------------
-- Consulta 6 (D3): Comparativo integrado Australia vs Francia vs Alemania
--------------------------------------------------------------------------------
SELECT
    year_num,
    country_name_std,
    total_sales,
    total_profit,
    CAST(profit_margin * 100.0 AS DECIMAL(8,2))                                   AS margen_pct,
    CAST(yoy_sales_growth * 100.0 AS DECIMAL(8,2))                                AS crec_interanual_pct,
    population_total,
    sales_per_capita,
    RANK() OVER (PARTITION BY year_num ORDER BY total_sales DESC)                 AS rank_ventas,
    RANK() OVER (PARTITION BY year_num ORDER BY profit_margin DESC)               AS rank_margen,
    RANK() OVER (PARTITION BY year_num ORDER BY sales_per_capita DESC)            AS rank_per_capita
FROM gold.vw_d3_country_annual_kpis
WHERE country_code IN ('AUS', 'FRA', 'DEU')
ORDER BY year_num, rank_ventas;
GO
-- <<< FIN: sql/04_consultas/01_consultas_analiticas.sql


PRINT '========================================================================';
PRINT 'RECONSTRUCCIÓN Y VALIDACIÓN FINALIZADAS CORRECTAMENTE.';
PRINT '========================================================================';
GO
