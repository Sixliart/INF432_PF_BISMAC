r"""Utilidades compartidas de conexión a la capa Gold de bismac_dw.

Resuelve incompatibilidades entre equipos Windows / SQL Server:
- Detecta automáticamente el mejor driver ODBC disponible en el sistema
  (ODBC Driver 18/17/13/11, SQL Server Native Client o el driver nativo
  ``SQL Server`` incluido en Windows), permitiendo override con
  ``BISMAC_ODBC_DRIVER``.
- Detecta automáticamente las instancias locales instaladas vía Registro de
  Windows (p. ej. ``.\SQLEXPRESS``, ``.`` para instancia por defecto) con
  respaldo a ``localhost`` y ``(localdb)\MSSQLLocalDB``, si no se define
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

SQL_SERVER_FALLBACKS: tuple[str, ...] = (
    r".\SQLEXPRESS",
    ".",
    "localhost",
    r"(localdb)\MSSQLLocalDB",
)

_RESOLVED_CACHE: dict[tuple[str, str], str] = {}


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


def _detectar_instancias_windows() -> list[str]:
    """Consulta el Registro de Windows para listar instancias locales reales."""
    instancias: list[str] = []
    try:
        import winreg  # solo disponible en Windows

        flags = [winreg.KEY_READ]
        if hasattr(winreg, "KEY_WOW64_64KEY"):
            flags.append(winreg.KEY_READ | winreg.KEY_WOW64_64KEY)

        vistas_vistas: set[str] = set()
        for access in flags:
            try:
                with winreg.OpenKey(
                    winreg.HKEY_LOCAL_MACHINE,
                    r"SOFTWARE\Microsoft\Microsoft SQL Server\Instance Names\SQL",
                    0,
                    access,
                ) as key:
                    idx = 0
                    while True:
                        try:
                            name, _, _ = winreg.EnumValue(key, idx)
                            idx += 1
                            target = "." if name.upper() == "MSSQLSERVER" else rf".\{name}"
                            if target not in vistas_vistas:
                                vistas_vistas.add(target)
                                instancias.append(target)
                        except OSError:
                            break
            except OSError:
                continue
    except Exception:
        return []
    return instancias


def _construir_engine(server: str, database: str, driver: str, timeout: int = 12) -> Engine:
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
        connect_args={"timeout": timeout},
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
        engine = _construir_engine(srv_explicit, db, drv, timeout=15)
        with engine.connect() as conn:
            conn.execute(text("SELECT 1"))
        return engine

    cached = _RESOLVED_CACHE.get((db, drv))
    if cached:
        return _construir_engine(cached, db, drv, timeout=15)

    reg_instances = _detectar_instancias_windows()
    candidatos = reg_instances if reg_instances else list(SQL_SERVER_FALLBACKS)
    for fb in SQL_SERVER_FALLBACKS:
        if fb not in candidatos:
            candidatos.append(fb)

    errores: list[str] = []
    for candidato in candidatos:
        timeout = 12 if candidato in reg_instances else 6
        engine = _construir_engine(candidato, db, drv, timeout=timeout)
        try:
            with engine.connect() as conn:
                conn.execute(text("SELECT 1"))
            _RESOLVED_CACHE[(db, drv)] = candidato
            return engine
        except Exception as exc:  # noqa: BLE001 - se prueban instancias candidatas
            engine.dispose()
            errores.append(f"{candidato}: {exc}")

    raise RuntimeError(
        f"No se pudo conectar a '{db}' con el driver '{drv}'. "
        "Define la variable de entorno BISMAC_SQL_SERVER con el nombre de tu instancia. "
        f"Intentos: {' | '.join(errores)}"
    )
