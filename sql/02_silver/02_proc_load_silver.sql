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

