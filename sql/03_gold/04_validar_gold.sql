/*
================================================================================
Proyecto      : Bismac - Sistema de Soporte a la Decisión (INF432)
Script        : sql/03_gold/04_validar_gold.sql
Propósito     : Ejecuta dos cargas consecutivas de gold.load_gold para verificar
                idempotencia y estabilidad de claves sustitutas, valida
                integridad referencial, concilia cifras Silver vs Gold, verifica
                las vistas de minería y consulta etl.dwh_load_log.
Uso           : sqlcmd -S ".\SQLEXPRESS" -E -b -i sql/03_gold/04_validar_gold.sql
================================================================================
*/

USE bismac_dw;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

-- Prueba de idempotencia: dos cargas consecutivas sin duplicación
EXEC gold.load_gold;
EXEC gold.load_gold;
GO

-- 1. Conteo de dimensiones (incluyendo miembro desconocido -1) y hechos
SELECT 'gold.dim_date' AS tabla, COUNT(*) AS filas FROM gold.dim_date
UNION ALL
SELECT 'gold.dim_customer', COUNT(*) FROM gold.dim_customer
UNION ALL
SELECT 'gold.dim_product', COUNT(*) FROM gold.dim_product
UNION ALL
SELECT 'gold.dim_geography', COUNT(*) FROM gold.dim_geography
UNION ALL
SELECT 'gold.dim_geography_detail', COUNT(*) FROM gold.dim_geography_detail
UNION ALL
SELECT 'gold.dim_shipping', COUNT(*) FROM gold.dim_shipping
UNION ALL
SELECT 'gold.fact_sales', COUNT(*) FROM gold.fact_sales
UNION ALL
SELECT 'gold.fact_population', COUNT(*) FROM gold.fact_population;
GO

-- 2. Verificar presencia del miembro desconocido (-1) en todas las dimensiones
SELECT 'dim_date' AS dimension, COUNT(*) AS tiene_menos_1 FROM gold.dim_date WHERE date_key = -1
UNION ALL
SELECT 'dim_customer', COUNT(*) FROM gold.dim_customer WHERE customer_key = -1
UNION ALL
SELECT 'dim_product', COUNT(*) FROM gold.dim_product WHERE product_key = -1
UNION ALL
SELECT 'dim_geography', COUNT(*) FROM gold.dim_geography WHERE geography_key = -1
UNION ALL
SELECT 'dim_geography_detail', COUNT(*) FROM gold.dim_geography_detail WHERE geography_detail_key = -1
UNION ALL
SELECT 'dim_shipping', COUNT(*) FROM gold.dim_shipping WHERE shipping_key = -1;
GO

-- 3. Integridad referencial y mapeos faltantes hacia -1 en hechos (deben ser 0)
SELECT
    SUM(CASE WHEN order_date_key = -1 THEN 1 ELSE 0 END)       AS unk_order_date,
    SUM(CASE WHEN ship_date_key = -1 THEN 1 ELSE 0 END)        AS unk_ship_date,
    SUM(CASE WHEN customer_key = -1 THEN 1 ELSE 0 END)         AS unk_customer,
    SUM(CASE WHEN product_key = -1 THEN 1 ELSE 0 END)          AS unk_product,
    SUM(CASE WHEN geography_key = -1 THEN 1 ELSE 0 END)        AS unk_geography,
    SUM(CASE WHEN geography_detail_key = -1 THEN 1 ELSE 0 END) AS unk_geo_detail,
    SUM(CASE WHEN shipping_key = -1 THEN 1 ELSE 0 END)         AS unk_shipping
FROM gold.fact_sales;

SELECT
    SUM(CASE WHEN date_key = -1 THEN 1 ELSE 0 END)      AS unk_pop_date,
    SUM(CASE WHEN geography_key = -1 THEN 1 ELSE 0 END) AS unk_pop_geo
FROM gold.fact_population;
GO

-- 4. Conciliación Silver vs Gold
SELECT
    N'Silver (gs_sales)' AS capa,
    COUNT(*) AS filas,
    SUM(sales) AS total_sales,
    SUM(profit) AS total_profit,
    SUM(quantity) AS total_quantity
FROM silver.gs_sales
UNION ALL
SELECT
    N'Gold (fact_sales)',
    COUNT(*),
    SUM(sales_amount),
    SUM(profit_amount),
    SUM(quantity)
FROM gold.fact_sales;

SELECT
    N'Silver (wb_population 2014)' AS capa,
    COUNT(*) AS filas_2014,
    SUM(population_total) AS total_pop_2014
FROM silver.wb_population
WHERE year_num = 2014
UNION ALL
SELECT
    N'Gold (fact_population 2014)',
    COUNT(*),
    SUM(population_total)
FROM gold.fact_population
WHERE year_num = 2014;
GO

-- 5. Validación rápida de vistas de minería (D1, D2, D3)
SELECT COUNT(*) AS meses_d1_technology, MIN(year_month) AS desde, MAX(year_month) AS hasta, SUM(total_sales) AS ventas_tech
FROM gold.vw_sales_monthly_technology;

SELECT COUNT(*) AS clientes_d2, SUM(CAST(repurchase_90d_flag AS INT)) AS clientes_recompra_90d, SUM(monetary_sales) AS ventas_clientes
FROM gold.vw_customer_rfm_features;

SELECT country_name_std, year_num, total_sales, total_profit, profit_margin, yoy_sales_growth, population_total, sales_per_capita
FROM gold.vw_d3_country_annual_kpis
WHERE country_code IN ('AUS', 'FRA', 'DEU')
ORDER BY country_name_std, year_num;
GO

-- 6. Resumen de últimas cargas Gold en etl.dwh_load_log
SELECT TOP 16
    load_log_id,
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
WHERE layer_name = N'gold'
ORDER BY load_log_id DESC;
GO
