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
