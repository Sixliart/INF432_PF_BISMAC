/*
================================================================================
Proyecto      : Bismac - Sistema de Soporte a la Decisión (INF432)
Script        : sql/02_silver/03_validar_silver.sql
Propósito     : Ejecuta dos cargas consecutivas de silver.load_silver para
                probar idempotencia, valida calidad (las pruebas críticas deben
                devolver 0 filas), concilia cifras de control Bronze vs Silver
                y resume rechazos registrados en etl.dwh_rejected_rows.
Uso           : sqlcmd -S ".\SQLEXPRESS" -E -b -i sql/02_silver/03_validar_silver.sql
================================================================================
*/

USE bismac_dw;
GO

-- Prueba de idempotencia: dos ejecuciones seguidas sin duplicar datos
EXEC silver.load_silver;
EXEC silver.load_silver;
GO

-- 1. Completitud en Silver (referencia: 51290, 265, 868)
SELECT 'silver.gs_sales' AS tabla, COUNT(*) AS filas FROM silver.gs_sales
UNION ALL
SELECT 'silver.wb_country_metadata', COUNT(*) FROM silver.wb_country_metadata
UNION ALL
SELECT 'silver.wb_population', COUNT(*) FROM silver.wb_population;
GO

-- 2. Pruebas de calidad sobre silver.gs_sales (todas deben devolver 0 filas)
-- 2a. Duplicados o nulos en PK row_id
SELECT row_id, COUNT(*) AS cnt
FROM silver.gs_sales
GROUP BY row_id
HAVING COUNT(*) > 1 OR row_id IS NULL;

-- 2b. Fechas inválidas (ship_date < order_date)
SELECT row_id, order_id, order_date, ship_date
FROM silver.gs_sales
WHERE ship_date < order_date;

-- 2c. Importes o cantidades inválidos
SELECT row_id, sales, quantity, discount, shipping_cost
FROM silver.gs_sales
WHERE sales <= 0 OR quantity <= 0 OR discount < 0 OR discount > 1 OR shipping_cost < 0;

-- 2d. Espacios sobrantes en campos clave
SELECT row_id
FROM silver.gs_sales
WHERE order_id != LTRIM(RTRIM(order_id))
   OR country_name_std != LTRIM(RTRIM(country_name_std))
   OR product_name != LTRIM(RTRIM(product_name));

-- 2e. Países de ventas sin código ISO o sin correspondencia (salvo GLP, MTQ, TWN)
SELECT DISTINCT s.country_raw, s.country_code
FROM silver.gs_sales s
LEFT JOIN silver.wb_country_metadata m
    ON m.country_code = s.country_code
   AND m.is_aggregate = 0
WHERE m.country_code IS NULL
  AND s.country_code NOT IN ('GLP', 'MTQ', 'TWN');
GO

-- 3. Pruebas de calidad sobre silver.wb_population (deben devolver 0 filas)
-- 3a. Agregados filtrados correctamente
SELECT p.country_code, p.year_num
FROM silver.wb_population p
INNER JOIN silver.wb_country_metadata m
    ON m.country_code = p.country_code
WHERE m.is_aggregate = 1;

-- 3b. Población inválida o fuera de rango 2011-2014
SELECT country_code, year_num, population_total
FROM silver.wb_population
WHERE population_total <= 0
   OR year_num NOT BETWEEN 2011 AND 2014;
GO

-- 4. Conciliación de cifras de control Bronze vs Silver
SELECT
    N'Bronze (gs_sales)' AS origen,
    COUNT(*) AS filas,
    SUM(TRY_CAST(sales AS DECIMAL(18,4))) AS total_sales,
    SUM(TRY_CAST(profit AS DECIMAL(18,4))) AS total_profit,
    SUM(TRY_CAST(quantity AS BIGINT)) AS total_quantity
FROM bronze.gs_sales
UNION ALL
SELECT
    N'Silver (gs_sales)',
    COUNT(*),
    SUM(sales),
    SUM(profit),
    SUM(quantity)
FROM silver.gs_sales;
GO

-- 5. Resumen de rechazos/exclusiones en el último lote Silver
;WITH ultimo_lote AS (
    SELECT TOP 1 batch_id
    FROM etl.dwh_load_log
    WHERE layer_name = N'silver'
    ORDER BY load_log_id DESC
)
SELECT
    r.target_table,
    r.rejection_category,
    r.rejection_reason,
    COUNT(*) AS registros
FROM etl.dwh_rejected_rows r
INNER JOIN ultimo_lote u ON u.batch_id = r.batch_id
GROUP BY r.target_table, r.rejection_category, r.rejection_reason
ORDER BY r.target_table, registros DESC;
GO

-- 6. Bitácora ETL completa (Bronze y Silver)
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
