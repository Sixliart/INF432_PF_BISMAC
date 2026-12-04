# Diccionario de Datos — Capa Gold (`bismac_dw.gold`)

**Proyecto:** Bismac · Sistema de Soporte a la Decisión (INF432)  
**Modelo:** Esquema en estrella con tablas físicas, claves sustitutas enteras, miembro desconocido (`-1`), claves foráneas e índices no agrupados.

---

## 1. Resumen de tablas de la capa Gold

| Tabla | Tipo | Grano declarado | Clave sustituta (PK) | Clave de negocio | SCD |
|---|---|---|---|---|---|
| `gold.dim_date` | Dimensión | 1 día calendario (`2011-01-01` a `2015-12-31`) + `-1` | `date_key` (`YYYYMMDD`) | `full_date` | Estática |
| `gold.dim_customer` | Dimensión | 1 persona seudonimizada (`person_key`) + `-1` | `customer_key` | `person_key` | Tipo 1 |
| `gold.dim_product` | Dimensión | 1 producto (`product_id`, `product_name`) vigente + `-1` | `product_key` | `(product_id, product_name)` | Tipo 2 |
| `gold.dim_geography` | Dimensión conformada | 1 país ISO-3 conformado entre ambas fuentes + `-1` | `geography_key` | `country_code` | Tipo 1 |
| `gold.dim_geography_detail` | Dimensión | 1 ubicación comercial `(country_code, market, region, state, city, postal_code)` + `-1` | `geography_detail_key` | `(country_code, market, region, state, city, postal_code)` | Tipo 1 |
| `gold.dim_shipping` | Dimensión | 1 combinación `(ship_mode, order_priority)` + `-1` | `shipping_key` | `(ship_mode, order_priority)` | Tipo 1 |
| `gold.fact_sales` | Hecho transaccional | 1 línea de pedido (`row_id`) | `sales_key` | `row_id` | — |
| `gold.fact_population` | Hecho periódico | 1 país real por año (`2011–2014`) | `population_key` | `(geography_key, year_num)` | — |
| `gold.fact_forecast` | Hecho analítico (D1/D3) | 1 mes por alcance, modelo y tipo de período | `forecast_key` | `(decision_code, scope_name, model_name, period_type, date_key)` | — |
| `gold.fact_customer_segment` | Hecho analítico (D2) | 1 persona por algoritmo de agrupamiento | `customer_segment_key` | `(customer_key, algorithm_name)` | — |

---

## 2. Detalle de columnas por tabla

### `gold.dim_date`
| Columna | Tipo SQL | Nulable | Descripción |
|---|---|---|---|
| `date_key` | `INT` | No | PK en formato `YYYYMMDD` (`-1` para miembro desconocido) |
| `full_date` | `DATE` | Sí | Fecha calendario (`NULL` solo en `-1`) |
| `year_num` | `SMALLINT` | No | Año (`2011` a `2015`; `0` en `-1`) |
| `quarter_num` | `TINYINT` | No | Trimestre (`1` a `4`) |
| `quarter_name` | `VARCHAR(10)` | No | Etiqueta `Q1`–`Q4` |
| `month_num` | `TINYINT` | No | Mes (`1` a `12`) |
| `month_name` | `NVARCHAR(20)` | No | Nombre del mes en español |
| `month_short` | `NVARCHAR(10)` | No | Abreviatura de 3 letras |
| `year_month` | `CHAR(7)` | No | Período `YYYY-MM` |
| `week_of_year` | `TINYINT` | No | Semana ISO del año |
| `day_of_month` | `TINYINT` | No | Día del mes (`1`–`31`) |
| `day_of_week` | `TINYINT` | No | Día de la semana (`1`=Lunes .. `7`=Domingo) |
| `day_name` | `NVARCHAR(20)` | No | Nombre del día en español |
| `is_weekend` | `BIT` | No | `1` si es sábado o domingo |
| `is_year_start` | `BIT` | No | `1` si es 1 de enero |
| `is_year_end` | `BIT` | No | `1` si es 31 de diciembre |
| `dwh_create_date` | `DATETIME2(0)` | No | Fecha de creación técnica |

### `gold.dim_customer`
| Columna | Tipo SQL | Nulable | Descripción |
|---|---|---|---|
| `customer_key` | `INT` | No | PK sustituta (`-1` desconocido) |
| `person_key` | `NVARCHAR(20)` | No | Clave única de persona seudonimizada (`PER-...`) |
| `segment` | `NVARCHAR(30)` | No | Segmento (`Consumer`, `Corporate`, `Home Office`) |
| `dwh_create_date` | `DATETIME2(0)` | No | Fecha de creación |
| `dwh_update_date` | `DATETIME2(0)` | No | Última actualización SCD Tipo 1 |

### `gold.dim_product`
| Columna | Tipo SQL | Nulable | Descripción |
|---|---|---|---|
| `product_key` | `INT` | No | PK sustituta (`-1` desconocido) |
| `product_id` | `NVARCHAR(50)` | No | Código de producto origen |
| `product_name` | `NVARCHAR(500)` | No | Nombre del producto |
| `category` | `NVARCHAR(50)` | No | Categoría (`Furniture`, `Office Supplies`, `Technology`) |
| `sub_category` | `NVARCHAR(50)` | No | Subcategoría |
| `dwh_valid_from` | `DATE` | No | Inicio de vigencia (SCD Tipo 2) |
| `dwh_valid_to` | `DATE` | No | Fin de vigencia (`9999-12-31` si está vigente) |
| `dwh_is_current` | `BIT` | No | `1` versión vigente, `0` histórica |
| `dwh_create_date` | `DATETIME2(0)` | No | Fecha de creación |
| `dwh_update_date` | `DATETIME2(0)` | No | Última actualización |

### `gold.dim_geography`
| Columna | Tipo SQL | Nulable | Descripción |
|---|---|---|---|
| `geography_key` | `INT` | No | PK sustituta (`-1` desconocido) |
| `country_code` | `CHAR(3)` | No | Código ISO-3 único del país |
| `country_name_std` | `NVARCHAR(150)` | No | Nombre estandarizado (Banco Mundial / territorio) |
| `country_name_gs` | `NVARCHAR(150)` | Sí | Nombre en Global Superstore (`NULL` si no tuvo ventas) |
| `wb_region` | `NVARCHAR(150)` | Sí | Región del Banco Mundial |
| `wb_income_group` | `NVARCHAR(150)` | Sí | Nivel de ingreso del Banco Mundial |
| `has_wb_population` | `BIT` | No | `1` si posee datos en `fact_population` |
| `in_sales_data` | `BIT` | No | `1` si registra ventas en `fact_sales` |
| `dwh_create_date` | `DATETIME2(0)` | No | Fecha de creación |
| `dwh_update_date` | `DATETIME2(0)` | No | Última actualización |

### `gold.dim_geography_detail`
| Columna | Tipo SQL | Nulable | Descripción |
|---|---|---|---|
| `geography_detail_key` | `INT` | No | PK sustituta (`-1` desconocido) |
| `country_code` | `CHAR(3)` | No | Código ISO-3 del país |
| `country_name_std` | `NVARCHAR(150)` | No | Nombre estandarizado del país |
| `market` | `NVARCHAR(30)` | No | Mercado comercial (`APAC`, `EU`, `US`, `LATAM`, `EMEA`, `Africa`, `Canada`) |
| `region` | `NVARCHAR(50)` | No | Subregión comercial |
| `state` | `NVARCHAR(150)` | No | Estado o provincia |
| `city` | `NVARCHAR(150)` | No | Ciudad |
| `postal_code` | `NVARCHAR(20)` | No | Código postal (`N/D` si venía vacío) |
| `dwh_create_date` | `DATETIME2(0)` | No | Fecha de creación |
| `dwh_update_date` | `DATETIME2(0)` | No | Última actualización |

### `gold.dim_shipping`
| Columna | Tipo SQL | Nulable | Descripción |
|---|---|---|---|
| `shipping_key` | `INT` | No | PK sustituta (`-1` desconocido) |
| `ship_mode` | `NVARCHAR(30)` | No | Modo de envío |
| `order_priority` | `NVARCHAR(30)` | No | Prioridad del pedido |
| `dwh_create_date` | `DATETIME2(0)` | No | Fecha de creación |
| `dwh_update_date` | `DATETIME2(0)` | No | Última actualización |

### `gold.fact_sales`
| Columna | Tipo SQL | Nulable | Descripción |
|---|---|---|---|
| `sales_key` | `BIGINT` | No | PK sustituta |
| `row_id` | `INT` | No | Clave de negocio única de línea (`1`–`51290`) |
| `order_id` | `NVARCHAR(30)` | No | Atributo degenerado de pedido |
| `customer_id` | `NVARCHAR(20)` | No | Atributo degenerado de cuenta cliente origen |
| `order_date_key` | `INT` | No | FK → `gold.dim_date(date_key)` |
| `ship_date_key` | `INT` | No | FK → `gold.dim_date(date_key)` (role-playing) |
| `customer_key` | `INT` | No | FK → `gold.dim_customer(customer_key)` |
| `product_key` | `INT` | No | FK → `gold.dim_product(product_key)` |
| `geography_key` | `INT` | No | FK → `gold.dim_geography(geography_key)` |
| `geography_detail_key` | `INT` | No | FK → `gold.dim_geography_detail(geography_detail_key)` |
| `shipping_key` | `INT` | No | FK → `gold.dim_shipping(shipping_key)` |
| `sales_amount` | `DECIMAL(18,4)` | No | Importe de venta |
| `quantity` | `INT` | No | Unidades vendidas |
| `discount_rate` | `DECIMAL(6,4)` | No | Tasa de descuento (`0` a `0.85`) |
| `profit_amount` | `DECIMAL(18,4)` | No | Ganancia neta de la línea |
| `shipping_cost` | `DECIMAL(18,4)` | No | Costo de envío |
| `dwh_create_date` | `DATETIME2(0)` | No | Fecha de carga |

### `gold.fact_population`
| Columna | Tipo SQL | Nulable | Descripción |
|---|---|---|---|
| `population_key` | `BIGINT` | No | PK sustituta |
| `date_key` | `INT` | No | FK → `gold.dim_date(date_key)` (`1 de enero` de cada año) |
| `geography_key` | `INT` | No | FK → `gold.dim_geography(geography_key)` |
| `year_num` | `SMALLINT` | No | Año (`2011`–`2014`) |
| `population_total` | `BIGINT` | No | Población total anual (`SP.POP.TOTL`) |
| `dwh_create_date` | `DATETIME2(0)` | No | Fecha de carga |

### `gold.fact_forecast` *(Resultados D1 y D3)*
| Columna | Tipo SQL | Nulable | Descripción |
|---|---|---|---|
| `forecast_key` | `BIGINT` | No | PK sustituta |
| `decision_code` | `VARCHAR(10)` | No | `D1` o `D3` |
| `scope_name` | `NVARCHAR(100)` | No | `Technology`, `Australia`, `France`, `Germany` |
| `model_name` | `NVARCHAR(50)` | No | `Prophet`, `SARIMA`, `Seasonal_Naive` |
| `period_type` | `NVARCHAR(20)` | No | `TEST_2014` o `FORECAST_2015` |
| `date_key` | `INT` | No | FK → `gold.dim_date(date_key)` (primer día del mes) |
| `geography_key` | `INT` | No | FK → `gold.dim_geography(geography_key)` (`-1` en D1) |
| `actual_sales` | `DECIMAL(18,4)` | Sí | Venta real en período de prueba (`NULL` en 2015) |
| `predicted_sales` | `DECIMAL(18,4)` | No | Valor pronosticado |
| `lower_ci_95` | `DECIMAL(18,4)` | Sí | Límite inferior IC 95 % |
| `upper_ci_95` | `DECIMAL(18,4)` | Sí | Límite superior IC 95 % |
| `rmse` | `DECIMAL(18,4)` | Sí | Error RMSE de evaluación |
| `mape` | `DECIMAL(10,4)` | Sí | Error MAPE de evaluación |
| `is_selected_model` | `BIT` | No | `1` si fue el modelo ganador |
| `dwh_create_date` | `DATETIME2(0)` | No | Fecha de registro |

### `gold.fact_customer_segment` *(Resultados D2)*
| Columna | Tipo SQL | Nulable | Descripción |
|---|---|---|---|
| `customer_segment_key` | `BIGINT` | No | PK sustituta |
| `customer_key` | `INT` | No | FK → `gold.dim_customer(customer_key)` |
| `algorithm_name` | `NVARCHAR(30)` | No | `KMeans` o `DBSCAN` |
| `cluster_id` | `INT` | No | Identificador numérico de grupo (`-1` ruido DBSCAN) |
| `cluster_label` | `NVARCHAR(100)` | No | Descripción de negocio del grupo |
| `recency_days` | `INT` | No | Días desde última compra hasta `2014-12-31` |
| `frequency_orders` | `INT` | No | Pedidos distintos realizados |
| `monetary_sales` | `DECIMAL(18,4)` | No | Ventas acumuladas |
| `total_profit` | `DECIMAL(18,4)` | No | Ganancia acumulada |
| `avg_discount` | `DECIMAL(6,4)` | No | Descuento promedio |
| `repurchase_90d_flag` | `BIT` | No | `1` si recompró en ≤ 90 días |
| `silhouette_score` | `DECIMAL(8,4)` | Sí | Coeficiente de silueta del algoritmo |
| `dwh_create_date` | `DATETIME2(0)` | No | Fecha de registro |

---

## 3. Vistas de Gold para Minería

* `gold.vw_sales_monthly_technology` — Serie mensual `2011–2014` de ventas, ganancia, cantidad y pedidos de `Technology` (D1).
* `gold.vw_customer_rfm_features` — Tabla agregada por `customer_key` / `person_key` con recencia, frecuencia de pedidos, monto, ganancia, descuento promedio y bandera de recompra en 90 días (D2).
* `gold.vw_sales_monthly_d3_countries` — Series mensuales `2011–2014` para `Australia`, `France` y `Germany` (D3).
* `gold.vw_d3_country_annual_kpis` — Integración anual de `fact_sales` y `fact_population` con crecimiento interanual (`yoy_sales_growth`), margen (`profit_margin`) y ventas por habitante (`sales_per_capita`) (D3).

