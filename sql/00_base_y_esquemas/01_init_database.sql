/*
================================================================================
Proyecto      : Bismac - Sistema de Soporte a la Decisión (INF432)
Script        : sql/00_base_y_esquemas/01_init_database.sql
Propósito     : Crea la base de datos bismac_dw, los esquemas de la arquitectura
                medallón (bronze, silver, gold) y el esquema de control (etl),
                junto con la tabla de bitácora de cargas etl.dwh_load_log y la
                tabla de configuración de rutas etl.dwh_config.
Advertencia   : Este script ELIMINA y recrea la base de datos bismac_dw si ya
                existe. No ejecutar sobre una base con datos que deban
                conservarse.
================================================================================
*/

USE master;
GO

IF DB_ID(N'bismac_dw') IS NOT NULL
BEGIN
    PRINT '>> Eliminando base de datos existente [bismac_dw]...';
    ALTER DATABASE bismac_dw SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE bismac_dw;
END;
GO

PRINT '>> Creando base de datos [bismac_dw]...';
CREATE DATABASE bismac_dw;
GO

USE bismac_dw;
GO

PRINT '>> Creando esquemas [bronze], [silver], [gold], [etl]...';
GO

CREATE SCHEMA bronze;
GO

CREATE SCHEMA silver;
GO

CREATE SCHEMA gold;
GO

CREATE SCHEMA etl;
GO

PRINT '>> Creando tablas de control en esquema [etl]...';
GO

CREATE TABLE etl.dwh_config (
    config_key          NVARCHAR(100)  NOT NULL PRIMARY KEY,
    config_value        NVARCHAR(500)  NOT NULL,
    description         NVARCHAR(300)  NULL,
    dwh_updated_at      DATETIME2(0)   NOT NULL CONSTRAINT df_dwh_config_updated DEFAULT SYSDATETIME()
);
GO

CREATE TABLE etl.dwh_load_log (
    load_log_id             INT IDENTITY(1,1) NOT NULL PRIMARY KEY,
    batch_id                UNIQUEIDENTIFIER  NOT NULL,
    layer_name              NVARCHAR(20)      NOT NULL,
    procedure_name          NVARCHAR(100)     NOT NULL,
    table_name              NVARCHAR(150)     NOT NULL,
    source_file             NVARCHAR(500)     NULL,
    rows_loaded             INT               NOT NULL CONSTRAINT df_load_log_rows_loaded DEFAULT (0),
    rows_rejected           INT               NOT NULL CONSTRAINT df_load_log_rows_rejected DEFAULT (0),
    control_sales_sum       DECIMAL(18,4)     NULL,
    control_profit_sum      DECIMAL(18,4)     NULL,
    control_quantity_sum    BIGINT            NULL,
    control_population_sum  BIGINT            NULL,
    status                  NVARCHAR(20)      NOT NULL,
    error_number            INT               NULL,
    error_state             INT               NULL,
    error_message           NVARCHAR(2048)    NULL,
    dwh_start_time          DATETIME2(3)      NOT NULL,
    dwh_end_time            DATETIME2(3)      NOT NULL,
    duration_ms             INT               NOT NULL,
    dwh_executed_by         NVARCHAR(128)     NOT NULL CONSTRAINT df_load_log_exec_by DEFAULT ORIGINAL_LOGIN()
);
GO

PRINT '>> Base de datos [bismac_dw] y esquemas creados correctamente.';
GO

