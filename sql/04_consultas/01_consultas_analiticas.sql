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

