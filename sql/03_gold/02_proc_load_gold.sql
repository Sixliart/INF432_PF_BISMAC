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
