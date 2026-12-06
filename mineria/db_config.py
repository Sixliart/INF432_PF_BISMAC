r"""Utilidades compartidas de conexión a la capa Gold de bismac_dw.

Resuelve incompatibilidades entre equipos Windows / SQL Server:
- Detecta automáticamente el mejor driver ODBC disponible en el sistema
  (ODBC Driver 18/17/13/11, SQL Server Native Client o el driver nativo
  ``SQL Server`` incluido en Windows), permitiendo override con
  ``BISMAC_ODBC_DRIVER``.
- Detecta automáticamente la instancia local de SQL Server (``.\SQLEXPRESS``,
  ``.``, ``localhost``, ``(localdb)\MSSQLLocalDB``) si no se define
  ``BISMAC_SQL_SERVER``.
- Usa autenticación integrada de Windows por defecto y admite credenciales
  opcionales únicamente mediante variables de entorno (nunca en código).
"""

from __future__ import annotations

import os
import urllib.parse

import pyodbc
from sqlalchemy import create_engine, text
from sqlalchemy.engine import Engine

ODBC_DRIVER_PRIORITY: tuple[str, ...] = (
    "ODBC Driver 18 for SQL Server",
    "ODBC Driver 17 for SQL Server",
    "ODBC Driver 13 for SQL Server",
    "ODBC Driver 11 for SQL Server",
    "SQL Server Native Client 11.0",
    "SQL Server Native Client 10.0",
    "SQL Server",
)

SQL_SERVER_CANDIDATES: tuple[str, ...] = (
    r".\SQLEXPRESS",
    ".",
    "localhost",
    r"(localdb)\MSSQLLocalDB",
)


def detectar_driver_odbc(driver: str | None = None) -> str:
    """Devuelve el mejor driver ODBC para SQL Server instalado en el equipo."""
    if driver:
        return driver

    env_driver = os.getenv("BISMAC_ODBC_DRIVER", "").strip()
    if env_driver:
        return env_driver

    instalados = set(pyodbc.drivers())
    for candidato in ODBC_DRIVER_PRIORITY:
        if candidato in instalados:
            return candidato

    for d in sorted(instalados):
        if "sql server" in d.lower():
            return d

    raise RuntimeError(
        "No se encontró ningún driver ODBC para SQL Server. "
        f"Drivers detectados: {sorted(instalados)}. "
        "Instala 'ODBC Driver 17 for SQL Server' o 'ODBC Driver 18 for SQL Server'."
    )


def _construir_engine(server: str, database: str, driver: str) -> Engine:
    user = os.getenv("BISMAC_SQL_USER", "").strip()
    pwd = os.getenv("BISMAC_SQL_PASSWORD", "").strip()
    auth = f"UID={user};PWD={pwd};" if user and pwd else "Trusted_Connection=yes;"

    extra = ""
    if "18" in driver or "17" in driver:
        extra = "Encrypt=yes;TrustServerCertificate=yes;"

    params = urllib.parse.quote_plus(
        f"DRIVER={{{driver}}};"
        f"SERVER={server};"
        f"DATABASE={database};"
        f"{auth}"
        f"{extra}"
    )
    return create_engine(
        f"mssql+pyodbc:///?odbc_connect={params}",
        fast_executemany=True,
        connect_args={"timeout": 3},
    )


def crear_engine_gold(
    server: str | None = None,
    database: str | None = None,
    driver: str | None = None,
) -> Engine:
    """Crea un Engine SQLAlchemy conectado exclusivamente a bismac_dw (capa Gold)."""
    db = (database or os.getenv("BISMAC_SQL_DATABASE", "bismac_dw")).strip()
    drv = detectar_driver_odbc(driver)

    srv_explicit = (server or os.getenv("BISMAC_SQL_SERVER", "")).strip()
    if srv_explicit:
        engine = _construir_engine(srv_explicit, db, drv)
        with engine.connect() as conn:
            conn.execute(text("SELECT 1"))
        return engine

    errores: list[str] = []
    for candidato in SQL_SERVER_CANDIDATES:
        engine = _construir_engine(candidato, db, drv)
        try:
            with engine.connect() as conn:
                conn.execute(text("SELECT 1"))
            return engine
        except Exception as exc:  # noqa: BLE001 - se prueban instancias candidatas
            engine.dispose()
            errores.append(f"{candidato}: {exc}")

    raise RuntimeError(
        f"No se pudo conectar a '{db}' con el driver '{drv}'. "
        "Define la variable de entorno BISMAC_SQL_SERVER con el nombre de tu instancia. "
        f"Intentos: {' | '.join(errores)}"
    )
