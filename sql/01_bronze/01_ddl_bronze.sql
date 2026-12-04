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

