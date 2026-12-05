/*
================================================================================
Proyecto      : Bismac - Sistema de Soporte a la Decisión (INF432)
Script        : sql/01_bronze/03_validar_bronze.sql
Propósito     : Ejecuta dos cargas consecutivas de bronze.load_bronze para
                verificar idempotencia (sin duplicación), revisa la completitud
                por tabla, valida el alineamiento de columnas y consulta la
                bitácora etl.dwh_load_log.
Uso en sqlcmd : sqlcmd -S ".\SQLEXPRESS" -E -v DATA_DIR="ruta\a\data\processed" -i sql/01_bronze/03_validar_bronze.sql
Nota          : Si se ejecuta desde SSMS, reemplazar $(DATA_DIR) o configurar
                etl.dwh_config previamente y ejecutar EXEC bronze.load_bronze.
================================================================================
*/

USE bismac_dw;
GO

-- Registrar la ruta de trabajo recibida por sqlcmd en etl.dwh_config (solo si fue sustituida)
DECLARE @resolved_dir NVARCHAR(500) = N'$(DATA_DIR)';
IF @resolved_dir NOT LIKE N'%' + CHAR(36) + N'(%' AND LTRIM(RTRIM(@resolved_dir)) <> N''
BEGIN
    MERGE etl.dwh_config AS tgt
    USING (
        SELECT
            N'data_processed_dir' AS config_key,
            @resolved_dir         AS config_value,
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
END
ELSE
BEGIN
    PRINT '>> AVISO: DATA_DIR no fue sustituida por SQLCMD; se usará el valor existente en etl.dwh_config.';
END;
GO

-- Prueba de idempotencia: dos ejecuciones seguidas sin duplicar registros
EXEC bronze.load_bronze;
EXEC bronze.load_bronze;
GO

-- 1. Validación de completitud (referencia: 51290, 266, 265)
SELECT 'bronze.gs_sales' AS tabla, COUNT(*) AS filas FROM bronze.gs_sales
UNION ALL
SELECT 'bronze.wb_population', COUNT(*) FROM bronze.wb_population
UNION ALL
SELECT 'bronze.wb_country_metadata', COUNT(*) FROM bronze.wb_country_metadata;
GO

-- 2. Validación de esquema: muestra de columnas clave y ausencia de Customer Name
SELECT TOP 5
    row_id, order_id, order_date, customer_id, person_key,
    country, product_id, sales, quantity, profit
FROM bronze.gs_sales;

SELECT TOP 5
    country_name, country_code, indicator_code, y2011, y2012, y2013, y2014
FROM bronze.wb_population
WHERE country_code IN ('AUS', 'FRA', 'DEU', 'COD', 'ABW');

SELECT TOP 5
    country_code, region, income_group, table_name
FROM bronze.wb_country_metadata
WHERE country_code IN ('AUS', 'FRA', 'DEU', 'WLD', 'AFE');
GO

-- 3. Validación de cifras de control y bitácora ETL
SELECT
    load_log_id,
    batch_id,
    layer_name,
    table_name,
    rows_loaded,
    control_sales_sum,
    control_profit_sum,
    control_quantity_sum,
    control_population_sum,
    status,
    duration_ms
FROM etl.dwh_load_log
ORDER BY load_log_id;
GO

