/*
================================================================================
Proyecto      : Bismac - Sistema de Soporte a la Decisión (INF432)
Script        : sql/ejecutar_todo.sql
Propósito     : Reconstruye completamente la base de datos bismac_dw desde cero
                (00_base_y_esquemas -> 01_bronze -> 02_silver -> 03_gold), ejecuta
                DOS cargas completas consecutivas para demostrar idempotencia,
                concilia cifras de control entre capas y corre las consultas
                analíticas de 04_consultas.
Uso (PowerShell, desde la raíz del repositorio):
    $dataDir = (Resolve-Path ".\data\processed").Path
    $vArg = "DATA_DIR=`"$dataDir`""
    sqlcmd -S ".\SQLEXPRESS" -E -b -v $vArg -i "sql\ejecutar_todo.sql"
Advertencia   : Recrea la base de datos bismac_dw desde cero.
================================================================================
*/

:on error exit

PRINT '========================================================================';
PRINT 'INICIO RECONSTRUCCIÓN COMPLETA: bismac_dw (Bronce -> Plata -> Oro)';
PRINT '========================================================================';
GO

-- 1. Base de datos, esquemas y tablas de control
:r sql\00_base_y_esquemas\01_init_database.sql

-- 2. Capa Bronze (DDL y procedimiento)
:r sql\01_bronze\01_ddl_bronze.sql
:r sql\01_bronze\02_proc_load_bronze.sql

-- 3. Capa Silver (DDL y procedimiento)
:r sql\02_silver\01_ddl_silver.sql
:r sql\02_silver\02_proc_load_silver.sql

-- 4. Capa Gold (DDL, procedimiento y vistas para minería)
:r sql\03_gold\01_ddl_gold.sql
:r sql\03_gold\02_proc_load_gold.sql
:r sql\03_gold\03_vistas_mineria_gold.sql

USE bismac_dw;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

-- 5. Registrar ruta relativa resuelta de data/processed/ en etl.dwh_config
MERGE etl.dwh_config AS tgt
USING (
    SELECT
        N'data_processed_dir' AS config_key,
        N'$(DATA_DIR)'        AS config_value,
        N'Ruta a data/processed/ utilizada por bronze.load_bronze' AS description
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

-- 6. Ejecución completa #1 (Bronce -> Plata -> Oro)
PRINT '>> Ejecutando CARGA COMPLETA #1...';
EXEC bronze.load_bronze;
EXEC silver.load_silver;
EXEC gold.load_gold;
GO

-- 7. Ejecución completa #2 (Prueba de idempotencia sin duplicación)
PRINT '>> Ejecutando CARGA COMPLETA #2 (prueba de idempotencia)...';
EXEC bronze.load_bronze;
EXEC silver.load_silver;
EXEC gold.load_gold;
GO

-- 8. Conciliación de cifras de control entre capas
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
GO

-- 9. Resumen de auditoría en etl.dwh_load_log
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

-- 10. Consultas analíticas sobre la capa Gold
:r sql\04_consultas\01_consultas_analiticas.sql

PRINT '========================================================================';
PRINT 'RECONSTRUCCIÓN Y VALIDACIÓN FINALIZADAS CORRECTAMENTE.';
PRINT '========================================================================';
GO
