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
