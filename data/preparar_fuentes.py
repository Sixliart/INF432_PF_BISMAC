"""Preparación previa de fuentes antes de la carga a Bronze.

Reemplaza la columna personal ``Customer Name`` de Global Superstore por una
clave de persona estable y determinista (``person_key``) y deposita las fuentes
listas para Bronze en ``data/processed/`` sin alterar ningún otro dato.
"""

from __future__ import annotations

import csv
import hashlib
import shutil
from pathlib import Path

# Sal fija del proyecto (no es una credencial) para generar person_key determinista.
PERSON_KEY_NAMESPACE = "bismac_dw_person_v1"
GLOBAL_SUPERSTORE_FILENAME = "Global_Superstore2.csv"
GLOBAL_SUPERSTORE_OUTPUT = "global_superstore_seudonimizado.csv"
WORLD_BANK_POP_PATTERN = "API_SP.POP.TOTL_*.csv"
WORLD_BANK_POP_OUTPUT = "banco_mundial_poblacion.csv"
WORLD_BANK_META_PATTERN = "Metadata_Country_API_SP.POP.TOTL_*.csv"
WORLD_BANK_META_OUTPUT = "banco_mundial_metadata_pais.csv"


def generar_person_key(customer_name: str) -> str:
    """Genera una clave de persona estable y seudonimizada a partir del nombre."""
    normalizado = " ".join(customer_name.strip().lower().split())
    digest = hashlib.sha256(
        f"{PERSON_KEY_NAMESPACE}:{normalizado}".encode("utf-8")
    ).hexdigest()[:12].upper()
    return f"PER-{digest}"


def buscar_unico_archivo(raw_dir: Path, patron: str) -> Path:
    """Busca exactamente un archivo que coincida con el patrón indicado."""
    coincidencias = sorted(raw_dir.glob(patron))
    if not coincidencias:
        raise FileNotFoundError(
            f"No se encontró ningún archivo con el patrón '{patron}' en {raw_dir}"
        )
    if len(coincidencias) > 1:
        nombres = ", ".join(p.name for p in coincidencias)
        raise ValueError(
            f"Se encontraron múltiples archivos para '{patron}' en {raw_dir}: {nombres}"
        )
    return coincidencias[0]


def seudonimizar_global_superstore(origen: Path, destino: Path) -> dict[str, object]:
    """Reemplaza Customer Name por person_key conservando formato y codificación."""
    nombres_unicos: set[str] = set()
    claves_unicas: set[str] = set()
    filas_procesadas = 0
    suma_sales = 0.0
    suma_profit = 0.0
    suma_quantity = 0

    with (
        origen.open("r", encoding="cp1252", newline="") as fin,
        destino.open("w", encoding="cp1252", newline="") as fout,
    ):
        reader = csv.reader(fin)
        writer = csv.writer(fout, lineterminator="\r\n")

        encabezado = next(reader)
        if "Customer Name" not in encabezado:
            raise ValueError("La columna 'Customer Name' no existe en el CSV de origen.")

        idx_nombre = encabezado.index("Customer Name")
        idx_sales = encabezado.index("Sales")
        idx_quantity = encabezado.index("Quantity")
        idx_profit = encabezado.index("Profit")

        nuevo_encabezado = list(encabezado)
        nuevo_encabezado[idx_nombre] = "person_key"
        writer.writerow(nuevo_encabezado)

        for fila in reader:
            nombre_original = fila[idx_nombre]
            clave = generar_person_key(nombre_original)

            nombres_unicos.add(nombre_original)
            claves_unicas.add(clave)

            nueva_fila = list(fila)
            nueva_fila[idx_nombre] = clave
            writer.writerow(nueva_fila)

            filas_procesadas += 1
            suma_sales += float(fila[idx_sales])
            suma_quantity += int(fila[idx_quantity])
            suma_profit += float(fila[idx_profit])

    if len(nombres_unicos) != len(claves_unicas):
        raise RuntimeError(
            "Colisión detectada al generar person_key: "
            f"{len(nombres_unicos)} nombres vs {len(claves_unicas)} claves."
        )

    return {
        "filas": filas_procesadas,
        "nombres_unicos": len(nombres_unicos),
        "person_keys_unicas": len(claves_unicas),
        "suma_sales": suma_sales,
        "suma_quantity": suma_quantity,
        "suma_profit": suma_profit,
    }


def copiar_sin_cambios(origen: Path, destino: Path) -> int:
    """Copia un archivo byte a byte a data/processed/ y devuelve su tamaño en bytes."""
    shutil.copy2(origen, destino)
    return destino.stat().st_size


def main() -> None:
    data_dir = Path(__file__).resolve().parent
    raw_dir = data_dir / "raw"
    processed_dir = data_dir / "processed"
    processed_dir.mkdir(parents=True, exist_ok=True)

    gs_raw = raw_dir / GLOBAL_SUPERSTORE_FILENAME
    if not gs_raw.exists():
        raise FileNotFoundError(f"No existe la fuente esperada: {gs_raw}")

    wb_pop_raw = buscar_unico_archivo(raw_dir, WORLD_BANK_POP_PATTERN)
    wb_meta_raw = buscar_unico_archivo(raw_dir, WORLD_BANK_META_PATTERN)

    gs_proc = processed_dir / GLOBAL_SUPERSTORE_OUTPUT
    wb_pop_proc = processed_dir / WORLD_BANK_POP_OUTPUT
    wb_meta_proc = processed_dir / WORLD_BANK_META_OUTPUT

    resumen_gs = seudonimizar_global_superstore(gs_raw, gs_proc)
    tam_wb_pop = copiar_sin_cambios(wb_pop_raw, wb_pop_proc)
    tam_wb_meta = copiar_sin_cambios(wb_meta_raw, wb_meta_proc)

    print("=== PREPARACIÓN DE FUENTES COMPLETADA ===")
    print(f"Origen GS       : {gs_raw.relative_to(data_dir.parent)}")
    print(f"Destino GS      : {gs_proc.relative_to(data_dir.parent)}")
    print(f"Filas GS        : {resumen_gs['filas']:,}")
    print(
        f"Seudonimización : {resumen_gs['nombres_unicos']} Customer Name -> "
        f"{resumen_gs['person_keys_unicas']} person_key únicas"
    )
    print(
        f"Cifras control  : Sales={resumen_gs['suma_sales']:,.2f} | "
        f"Profit={resumen_gs['suma_profit']:,.2f} | "
        f"Quantity={resumen_gs['suma_quantity']:,}"
    )
    print(
        f"Banco Mundial   : {wb_pop_raw.name} -> {wb_pop_proc.relative_to(data_dir.parent)} "
        f"({tam_wb_pop:,} bytes, copia exacta)"
    )
    print(
        f"Metadata BM     : {wb_meta_raw.name} -> {wb_meta_proc.relative_to(data_dir.parent)} "
        f"({tam_wb_meta:,} bytes, copia exacta)"
    )


if __name__ == "__main__":
    main()

