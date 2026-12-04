/*
================================================================================
Proyecto      : Bismac - Sistema de Soporte a la Decisión (INF432)
Script        : sql/02_silver/01_ddl_silver.sql
Propósito     : Crea las tablas tipadas y estandarizadas de la capa Silver en
                bismac_dw (una por cada tabla Bronze), además de la tabla de
                rechazos etl.dwh_rejected_rows y el catálogo de equivalencias
                etl.ref_country_mapping para conformar países entre fuentes.
Advertencia   : Recrea las tablas de silver si ya existen (elimina su contenido).
================================================================================
*/

USE bismac_dw;
GO

PRINT '>> Creando tabla de rechazos y catálogo de países en [etl]...';
GO

IF OBJECT_ID(N'etl.dwh_rejected_rows', N'U') IS NULL
BEGIN
    CREATE TABLE etl.dwh_rejected_rows (
        rejected_row_id     BIGINT IDENTITY(1,1) NOT NULL PRIMARY KEY,
        batch_id            UNIQUEIDENTIFIER     NOT NULL,
        layer_name          NVARCHAR(20)         NOT NULL,
        procedure_name      NVARCHAR(100)        NOT NULL,
        source_table        NVARCHAR(150)        NOT NULL,
        target_table        NVARCHAR(150)        NOT NULL,
        business_key        NVARCHAR(200)        NULL,
        rejection_category  NVARCHAR(50)         NOT NULL,
        rejection_reason    NVARCHAR(500)        NOT NULL,
        raw_payload         NVARCHAR(MAX)        NULL,
        dwh_rejected_at     DATETIME2(3)         NOT NULL CONSTRAINT df_rejected_at DEFAULT SYSDATETIME()
    );
END;
GO

IF OBJECT_ID(N'etl.ref_country_mapping', N'U') IS NOT NULL
    DROP TABLE etl.ref_country_mapping;
GO

CREATE TABLE etl.ref_country_mapping (
    country_name_gs     NVARCHAR(150) NOT NULL PRIMARY KEY,
    country_name_std    NVARCHAR(150) NOT NULL,
    country_code        CHAR(3)       NOT NULL,
    in_world_bank       BIT           NOT NULL,
    mapping_note        NVARCHAR(250) NULL,
    dwh_create_date     DATETIME2(0)  NOT NULL CONSTRAINT df_ref_country_create DEFAULT SYSDATETIME()
);
GO

INSERT INTO etl.ref_country_mapping (country_name_gs, country_name_std, country_code, in_world_bank, mapping_note)
VALUES
    (N'Czech Republic',                   N'Czechia',               'CZE', 1, N'Renombrado oficial en WDI'),
    (N'Cote d''Ivoire',                   N'Côte d''Ivoire',        'CIV', 1, N'Acento circunflejo en metadata WDI'),
    (N'Democratic Republic of the Congo', N'Congo, Dem. Rep.',      'COD', 1, N'Abreviatura estándar Banco Mundial'),
    (N'Egypt',                            N'Egypt, Arab Rep.',      'EGY', 1, N'Nombre oficial Banco Mundial'),
    (N'Hong Kong',                        N'Hong Kong SAR, China',  'HKG', 1, N'Nombre oficial Banco Mundial'),
    (N'Iran',                             N'Iran, Islamic Rep.',    'IRN', 1, N'Nombre oficial Banco Mundial'),
    (N'Kyrgyzstan',                       N'Kyrgyz Republic',       'KGZ', 1, N'Nombre oficial Banco Mundial'),
    (N'Macedonia',                        N'North Macedonia',       'MKD', 1, N'Renombrado oficial en WDI'),
    (N'Myanmar (Burma)',                  N'Myanmar',               'MMR', 1, N'Paréntesis omitido en Banco Mundial'),
    (N'Republic of the Congo',            N'Congo, Rep.',           'COG', 1, N'Abreviatura estándar Banco Mundial'),
    (N'Russia',                           N'Russian Federation',    'RUS', 1, N'Nombre oficial Banco Mundial'),
    (N'Slovakia',                         N'Slovak Republic',       'SVK', 1, N'Nombre oficial Banco Mundial'),
    (N'Somalia',                          N'Somalia, Fed. Rep.',    'SOM', 1, N'Nombre oficial Banco Mundial'),
    (N'South Korea',                      N'Korea, Rep.',           'KOR', 1, N'Nombre oficial Banco Mundial'),
    (N'Swaziland',                        N'Eswatini',              'SWZ', 1, N'Renombrado oficial en WDI'),
    (N'Syria',                            N'Syrian Arab Republic',  'SYR', 1, N'Nombre oficial Banco Mundial'),
    (N'Turkey',                           N'Turkiye',               'TUR', 1, N'Nombre oficial Banco Mundial'),
    (N'Venezuela',                        N'Venezuela, RB',         'VEN', 1, N'Nombre oficial Banco Mundial'),
    (N'Vietnam',                          N'Viet Nam',              'VNM', 1, N'Nombre oficial Banco Mundial'),
    (N'Yemen',                            N'Yemen, Rep.',           'YEM', 1, N'Nombre oficial Banco Mundial'),
    (N'Guadeloupe',                       N'Guadeloupe',            'GLP', 0, N'Territorio sin registro separado en WDI'),
    (N'Martinique',                       N'Martinique',            'MTQ', 0, N'Territorio sin registro separado en WDI'),
    (N'Taiwan',                           N'Taiwan',                'TWN', 0, N'Territorio sin registro separado en WDI');
GO

PRINT '>> Creando tablas de la capa [silver]...';
GO

IF OBJECT_ID(N'silver.gs_sales', N'U') IS NOT NULL
    DROP TABLE silver.gs_sales;
GO

CREATE TABLE silver.gs_sales (
    row_id              INT            NOT NULL PRIMARY KEY,
    order_id            NVARCHAR(30)   NOT NULL,
    order_date          DATE           NOT NULL,
    ship_date           DATE           NOT NULL,
    ship_mode           NVARCHAR(30)   NOT NULL,
    customer_id         NVARCHAR(20)   NOT NULL,
    person_key          NVARCHAR(20)   NOT NULL,
    segment             NVARCHAR(30)   NOT NULL,
    city                NVARCHAR(150)  NOT NULL,
    state               NVARCHAR(150)  NOT NULL,
    country_raw         NVARCHAR(150)  NOT NULL,
    country_name_std    NVARCHAR(150)  NOT NULL,
    country_code        CHAR(3)        NOT NULL,
    postal_code         NVARCHAR(20)   NULL,
    market              NVARCHAR(30)   NOT NULL,
    region              NVARCHAR(50)   NOT NULL,
    product_id          NVARCHAR(50)   NOT NULL,
    category            NVARCHAR(50)   NOT NULL,
    sub_category        NVARCHAR(50)   NOT NULL,
    product_name        NVARCHAR(500)  NOT NULL,
    sales               DECIMAL(18,4)  NOT NULL,
    quantity            INT            NOT NULL,
    discount            DECIMAL(6,4)   NOT NULL,
    profit              DECIMAL(18,4)  NOT NULL,
    shipping_cost       DECIMAL(18,4)  NOT NULL,
    order_priority      NVARCHAR(30)   NOT NULL,
    dwh_create_date     DATETIME2(0)   NOT NULL CONSTRAINT df_silver_gs_sales_create DEFAULT SYSDATETIME()
);
GO

IF OBJECT_ID(N'silver.wb_country_metadata', N'U') IS NOT NULL
    DROP TABLE silver.wb_country_metadata;
GO

CREATE TABLE silver.wb_country_metadata (
    country_code        CHAR(3)        NOT NULL PRIMARY KEY,
    country_name_wb     NVARCHAR(200)  NOT NULL,
    region              NVARCHAR(150)  NULL,
    income_group        NVARCHAR(150)  NULL,
    is_aggregate        BIT            NOT NULL,
    special_notes       NVARCHAR(MAX)  NULL,
    dwh_create_date     DATETIME2(0)   NOT NULL CONSTRAINT df_silver_wb_meta_create DEFAULT SYSDATETIME()
);
GO

IF OBJECT_ID(N'silver.wb_population', N'U') IS NOT NULL
    DROP TABLE silver.wb_population;
GO

CREATE TABLE silver.wb_population (
    country_code        CHAR(3)        NOT NULL,
    year_num            SMALLINT       NOT NULL,
    country_name_wb     NVARCHAR(200)  NOT NULL,
    indicator_code      NVARCHAR(30)   NOT NULL,
    population_total    BIGINT         NOT NULL,
    dwh_create_date     DATETIME2(0)   NOT NULL CONSTRAINT df_silver_wb_pop_create DEFAULT SYSDATETIME(),
    CONSTRAINT pk_silver_wb_population PRIMARY KEY (country_code, year_num)
);
GO

PRINT '>> Tablas de [silver] creadas correctamente.';
GO

