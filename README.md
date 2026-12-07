# Bismac · Sistema de soporte a la decisión

INF432 · Proyecto final · Equipo **BISMAC** · Docente: **Oscar Abuawad** · Gestión II/2026  
Repositorio: https://github.com/Sixliart/FinalProySoporte

| Integrante | Registro |
|---|---|
| Rafael Montaño Roca | 220154511 |
| Jose Manuel Moya | 221020691 |
| Vargas Zeballos Elias Daniel | 222010215 |

## El negocio

**Bismac** es una tienda internacional **ficticia** de muebles (`Furniture`), artículos de oficina (`Office Supplies`) y tecnología (`Technology`). Quiere planificar su presupuesto, dirigir sus campañas y elegir qué mercado reforzar. El escenario se ubica a **fines de 2014**: se decide sobre 2015 con datos de 2011 a 2014 (51 290 líneas de venta por \$12 642 501.91 y \$1 467 457.29 de ganancia neta).

Rubro: comercio.

## Decisiones

| N.º | Decisión | Decisor | Frecuencia | KPI | Técnica |
|---|---|---|---|---|---|
| D1 | Cuánto presupuestar el próximo mes para inventario y publicidad de Tecnología | Gerente comercial | Mensual | Desviación = (venta real − pronosticada) / pronosticada | Prophet, SARIMA y Seasonal Naive |
| D2 | Qué campaña ofrecer a cada grupo de clientes | Jefe de marketing | Mensual | Actividad 90d = clientes del grupo con compra en últimos 90 días (`recency_days <= 90`) / clientes del grupo (y recompra histórica) | K-means (`k=4`) y DBSCAN |
| D3 | En qué país reforzar la inversión: Australia, Francia o Alemania | Gerencia general | Anual | Crecimiento = (ventas del año − ventas del año anterior) / ventas del año anterior; Margen = ganancia / ventas | Prophet y SARIMA por país, ventas por habitante y rentabilidad |

Preguntas analíticas:
- **D1:** ¿cuánto se venderá en Tecnología el próximo mes y con qué margen de incertidumbre?
- **D2:** ¿qué grupos de clientes existen según última compra, frecuencia, monto y rentabilidad?
- **D3:** ¿cuál de los tres países combina mejor crecimiento esperado, ventas por habitante y ganancia?

## Fuentes de datos

| Fuente | Contenido | Formato | Período | Cruce |
|---|---|---|---|---|
| Global Superstore (`Global_Superstore2.csv`) | 51 290 líneas de venta, 24 columnas | CSV, Windows-1252, fechas día-mes-año | 2011–2014 | País y año |
| [Banco Mundial, población total (`SP.POP.TOTL`)](https://data.worldbank.org/indicator/SP.POP.TOTL) | Población por país | CSV (UTF-8 con BOM) | Se usa 2011–2014 | País y año |

- Global Superstore es un **conjunto de datos de ejemplo público** (no ventas reales de una empresa), obtenido desde repositorio público de GitHub/Kaggle para fines académicos.
- **Referencias APA 7:**
  - World Bank. (2024). *Population, total (SP.POP.TOTL)* [Conjunto de datos]. World Bank Open Data (CC BY 4.0). https://data.worldbank.org/indicator/SP.POP.TOTL
  - Tableau / Kaggle Community. *Global Superstore Dataset (`Global_Superstore2.csv`)* [Conjunto de datos de ejemplo para BI]. (Repositorio público académico; enlace exacto pendiente de confirmación si el proveedor original cambia).

## Supuestos y límites
- **Regla de presupuesto publicitario (D1):** Se asigna **10 %** de las ventas proyectadas de `Technology` a publicidad (≈ \$184 133.42 para 2015 sobre \$1 841 334.21 proyectados, unos \$15 344.45/mes) y el resto a inventario/operación. **Justificación frente a 30 %:** el margen neto histórico real de `Technology` en Bismac es **13.99 %** (\$663 778.73 / \$4 744 557.50) y el global de la empresa es **11.61 %**; destinar 30 % a publicidad superaría el margen bruto/neto de contribución generando pérdidas directas (−16 % antes de costos fijos), mientras que 10 % preserva rentabilidad positiva y absorbe el margen de error del pronóstico (`MAPE = 13.96 %`).
- No hay datos históricos de gasto publicitario, inventario ni competencia.
- El pronóstico por país (D3) usa 48 meses por país y puede presentar mayor varianza ante cambios puntuales de demanda.

## Arquitectura

Fuentes (`data/raw/` → `data/processed/`) → `bronze` → `silver` → `gold` (SQL Server `bismac_dw`) → Python (`mineria/`) y Power BI (`powerbi/`)

## Requisitos previos para reproducir en otra PC

1. **Windows 10/11** con **SQL Server 2017 o superior** (Express `.\SQLEXPRESS`, Developer `.` o `LocalDB`) en ejecución y autenticación integrada de Windows (`-E`).
2. **Utilidades de línea de comandos de SQL Server (`sqlcmd`)** y un **driver ODBC para SQL Server**:
   - Recomendado: [Microsoft ODBC Driver 17 o 18 for SQL Server](https://learn.microsoft.com/en-us/sql/connect/odbc/download-odbc-driver-for-sql-server) (viene normalmente con SQL Server / SSMS).
   - `mineria/db_config.py` detecta automáticamente el driver disponible (`ODBC Driver 18`, `17`, `13`, `11`, `Native Client 11.0` o el driver nativo `SQL Server` de Windows) y la instancia local (`.\SQLEXPRESS`, `.`, `localhost`, `(localdb)\MSSQLLocalDB`).
   - Si tu entorno usa otra instancia o driver específico, puedes definir opcionalmente las variables de entorno `BISMAC_SQL_SERVER` y `BISMAC_ODBC_DRIVER` antes de ejecutar los notebooks.
3. **Python 3.10–3.13** (64 bits) con entorno virtual recomendado.
4. **Power BI Desktop** (para abrir/actualizar `powerbi/INF432_PF_BISMAC_Informes.pbix`).

## Cómo reconstruir paso a paso

1. *(Opcional si ya están en `data/processed/`)* Colocar los CSV originales en `data/raw/` y ejecutar:
   ```powershell
   python data/preparar_fuentes.py
   ```
2. Reconstruir la base de datos `bismac_dw` (Bronce → Plata → Oro + doble carga de idempotencia + 6 consultas OLAP) haciendo doble clic en `instalar.bat` o desde terminal:
   ```bat
   instalar.bat
   ```
   *(Si usas una instancia con nombre distinto, ejecuta `instalar.bat NombreInstancia`, por ejemplo `instalar.bat localhost`.)*
3. Instalar dependencias de Python y ejecutar los notebooks en orden:
   ```powershell
   pip install -r mineria/requirements.txt
   python -m nbconvert --to notebook --execute --inplace mineria/01_prophet.ipynb
   python -m nbconvert --to notebook --execute --inplace mineria/02_arima_y_comparacion.ipynb
   python -m nbconvert --to notebook --execute --inplace mineria/03_kmeans.ipynb
   python -m nbconvert --to notebook --execute --inplace mineria/04_dbscan.ipynb
   ```
4. Abrir el informe de Power BI en `powerbi/` y actualizar si se cambió la instancia del servidor (`Transformar datos -> Editar parámetros -> SqlServerInstance`).


#Proyecto terminado. no se realizan mas cambios