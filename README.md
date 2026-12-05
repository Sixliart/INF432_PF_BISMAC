# Bismac · Sistema de soporte a la decisión

INF432 · Proyecto final · Grupo `G##` · Gestión II/2026

| Integrante | Registro |
|---|---|
| Rafael Montaño Roca|  220154511 | 
|Jose Manuel Moya | 221020691  | 
|Vargas Zeballos Elias Daniel |222010215 | 

## El negocio

**Bismac** es una tienda internacional **ficticia** de muebles (Furniture), artículos de oficina (Office Supplies) y tecnología (Technology). Quiere planificar su presupuesto, dirigir sus campañas y elegir qué mercado reforzar. El escenario se ubica a **fines de 2014**: se decide sobre 2015 con datos de 2011 a 2014.

Rubro: comercio.

## Decisiones

| N.º | Decisión | Decisor | Frecuencia | KPI | Técnica |
|---|---|---|---|---|---|
| D1 | Cuánto presupuestar el próximo mes para inventario y publicidad de Tecnología | Gerente comercial | Mensual | Desviación = (venta real − pronosticada) / pronosticada | Prophet y SARIMA |
| D2 | Qué campaña ofrecer a cada grupo de clientes | Jefe de marketing | Mensual | Recompra = clientes del grupo que vuelven a comprar en 90 días / clientes del grupo | K-means y DBSCAN |
| D3 | En qué país reforzar la inversión: Australia, Francia o Alemania | Gerencia general | Anual | Crecimiento = (ventas del año − ventas del año anterior) / ventas del año anterior; Margen = ganancia / ventas | Pronóstico por país, ventas por habitante y rentabilidad |

Preguntas analíticas:
- **D1:** ¿cuánto se venderá en Tecnología el próximo mes y con qué margen de incertidumbre?
- **D2:** ¿qué grupos de clientes existen según última compra, frecuencia, monto y rentabilidad?
- **D3:** ¿cuál de los tres países combina mejor crecimiento esperado, ventas por habitante y ganancia?

## Fuentes de datos

| Fuente | Contenido | Formato | Período | Cruce |
|---|---|---|---|---|
| Global Superstore (`Global_Superstore2.csv`) | 51.290 líneas de venta, 24 columnas | CSV, Windows-1252, fechas día-mes-año | 2011–2014 | País y año |
| [Banco Mundial, población total (SP.POP.TOTL)](https://data.worldbank.org/indicator/SP.POP.TOTL) | Población por país | CSV | Se usa 2011–2014 | País y año |

- Global Superstore es un **conjunto de datos de ejemplo**, no ventas reales de una empresa.
- Pendiente: anotar el enlace de Kaggle desde donde se descargue, comprobar su licencia y escribir las referencias APA de ambas fuentes.

## Supuestos y límites
- No hay datos de gasto publicitario. El porcentaje del presupuesto destinado a publicidad es una regla del escenario (por definir) y no se mide su rentabilidad.
- No hay datos de inventario ni de competencia.
- El pronóstico por país usa menos datos y puede ser más incierto.

## Arquitectura

Fuentes → Bronze → Silver → Gold (SQL Server) → Python y Power BI

## Cómo reconstruir

1. Descargar las fuentes y colocarlas en `data/raw/`.
2. Ejecutar `python data/preparar_fuentes.py` para generar los archivos seudonimizados en `data/processed/`.
3.Ejecutar instalar.bat (requiere SQL Server en .\SQLEXPRESS y sqlcmd). Borra y vuelve a crear bismac_dw.
4. Instalar `mineria/requirements.txt` y ejecutar los notebooks (`01_prophet.ipynb`, `02_arima_y_comparacion.ipynb`, `03_kmeans.ipynb`, `04_dbscan.ipynb`) en orden.
5. Abrir el informe de Power BI y actualizar.
