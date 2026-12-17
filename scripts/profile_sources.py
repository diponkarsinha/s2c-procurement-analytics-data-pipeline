"""Profile the Phase 1 source files with DuckDB and write docs/data_profile_phase1.md.

Runs the 10 checks per table: look, types, size, summary, key, duplicates,
nulls, dates, values, links. Every file is first read as text (as RAW will
land it), so the profile shows what the data contract must handle.

Usage: python scripts/profile_sources.py <source repo>/data/initial docs/data_profile_phase1.md
"""

from __future__ import annotations

import json
import sys
import xml.etree.ElementTree as ET
from dataclasses import dataclass, field
from pathlib import Path

import duckdb


@dataclass
class Table:
    name: str
    file: str
    key: list[str]
    dates: dict[str, str] = field(default_factory=dict)  # column -> strptime format
    values: list[str] = field(default_factory=list)  # low-cardinality columns
    links: dict[str, tuple[str, str]] = field(
        default_factory=dict
    )  # col -> (table, col)


TABLES = [
    Table(
        "po_items",
        "sap/po_items/*.csv",
        ["EBELN", "EBELP"],
        {"BEDAT": "%Y%m%d", "AEDAT": "%Y%m%d"},
        ["BUKRS", "MEINS", "WAERS", "LOEKZ", "MATKL"],
        {
            "LIFNR": ("suppliers", "LIFNR"),
            "KOSTL": ("cost_centers", "kostl"),
            "MATKL": ("categories", "sap_material_group"),
        },
    ),
    Table(
        "invoices",
        "sap/invoices/*.parquet",
        ["BELNR", "GJAHR", "BUZEI"],
        {"BLDAT": "%Y-%m-%d", "BUDAT": "%Y-%m-%d"},
        ["WAERS", "SHKZG"],
        {"LIFNR": ("suppliers", "LIFNR"), "EBELN": ("po_items", "EBELN")},
    ),
    Table(
        "suppliers",
        "sap/suppliers/*.xml",
        ["LIFNR"],
        {"ERDAT": "%Y%m%d", "UPDAT": "%Y%m%d"},
        ["LAND1", "KTOKK", "SPERR"],
    ),
    Table(
        "fx_rates",
        "sap/fx_rates/*.xml",
        ["month", "currency"],
        {"month": "%Y-%m"},
        ["currency", "rateType"],
    ),
    Table(
        "cost_centers",
        "sap/cost_centers/*.csv",
        ["kostl"],
        {"valid_from": "%Y-%m-%d", "valid_to": "%Y-%m-%d"},
        ["bukrs", "business_unit"],
    ),
    Table(
        "contracts",
        "ariba_contracts/contracts/*.json",
        ["contractId"],
        {"startDate": "%Y-%m-%d", "endDate": "%Y-%m-%d", "signedDate": "%Y-%m-%d"},
        ["status", "currency", "autoRenew", "isDeleted"],
        {"categoryId": ("categories", "category_id")},
    ),
    Table(
        "categories",
        "reference/categories/*.csv",
        ["category_id"],
        {"valid_from": "%Y-%m-%d"},
        ["level", "is_active"],
    ),
]


def load_suppliers(path: Path) -> list[dict]:
    rows = []
    for idoc in ET.parse(path).getroot().iter("IDOC"):
        lfa1 = idoc.find("E1LFA1M")
        row = {c.tag: (c.text or "") for c in lfa1 if len(c) == 0}
        bank = lfa1.find("E1LFBKM")
        if bank is not None:
            row.update({c.tag: (c.text or "") for c in bank})
        row["DOCNUM"] = idoc.findtext("EDI_DC40/DOCNUM", "")
        rows.append(row)
    return rows


def load_fx(path: Path) -> list[dict]:
    rows = []
    for month in ET.parse(path).getroot().findall("Cube"):
        for rate in month.findall("Cube"):
            rows.append({"month": month.get("time"), **rate.attrib})
    return rows


def load_contracts(path: Path) -> list[dict]:
    rows = []
    for c in json.loads(path.read_text())["contracts"]:
        rows.append(
            {
                "contractId": c["contractId"],
                "supplierAribaId": c["supplier"]["aribaId"],
                "supplierVat": c["supplier"]["vatNumber"],
                "categoryId": c["categoryId"],
                "amount": c["value"]["amount"],
                "currency": c["value"]["currency"],
                **{
                    k: c["term"][k]
                    for k in ("startDate", "endDate", "signedDate", "autoRenew")
                },
                "status": c["status"],
                "isDeleted": c["isDeleted"],
                "lineItems": len(c["lineItems"]),
            }
        )
    return rows


def register(con: duckdb.DuckDBPyConnection, t: Table, root: Path) -> None:
    files = sorted(root.glob(t.file))
    if not files:
        raise FileNotFoundError(f"{t.name}: no file matches {t.file}")
    src = files[-1]
    if src.suffix == ".csv":
        sep = ";" if t.name == "po_items" else ","
        con.execute(
            f"create table {t.name} as select * from read_csv(?, delim=?, header=true, all_varchar=true)",
            [str(src), sep],
        )
    elif src.suffix == ".parquet":
        con.execute(
            f"create table {t.name} as select * from read_parquet(?)", [str(src)]
        )
    else:
        loader = {
            "suppliers": load_suppliers,
            "fx_rates": load_fx,
            "contracts": load_contracts,
        }[t.name]
        rows = loader(src)
        cols = list(dict.fromkeys(k for r in rows for k in r))
        con.execute(
            f"create table {t.name} ({', '.join(f'"{c}" varchar' for c in cols)})"
        )
        con.executemany(
            f"insert into {t.name} values ({', '.join('?' for _ in cols)})",
            [[None if r.get(c) is None else str(r.get(c)) for c in cols] for r in rows],
        )
    con.execute(
        f"comment on table {t.name} is '{src.name} ({src.stat().st_size} bytes)'"
    )


def md_table(rel: duckdb.DuckDBPyRelation, limit: int = 20) -> str:
    cols = rel.columns
    rows = rel.limit(limit).fetchall()
    out = ["| " + " | ".join(cols) + " |", "|" + "---|" * len(cols)]
    for r in rows:
        out.append(
            "| "
            + " | ".join("" if v is None else str(v).replace("|", "/") for v in r)
            + " |"
        )
    return "\n".join(out)


def profile(con: duckdb.DuckDBPyConnection, t: Table) -> tuple[str, list[str]]:
    q = con.sql
    findings: list[str] = []
    n = con.execute(f"select count(*) from {t.name}").fetchall()[0][0]
    file_note = con.execute(
        "select comment from duckdb_tables() where table_name = ?", [t.name]
    ).fetchall()[0][0]
    out = [f"## {t.name}", "", f"File: `{file_note}`", ""]

    out += [
        "### 1. Look (first 3 rows)",
        "",
        md_table(q(f"select * from {t.name}"), 3),
        "",
    ]
    out += [
        "### 2. Types (as read)",
        "",
        md_table(q(f"select column_name, column_type from (describe {t.name})"), 50),
        "",
    ]
    ncols = len(q(f"select * from {t.name}").columns)
    out += ["### 3. Size", "", f"{n} rows, {ncols} columns.", ""]
    out += [
        "### 4. Summary",
        "",
        md_table(
            q(
                f"select column_name, approx_unique, min, max, null_percentage from (summarize {t.name})"
            ),
            50,
        ),
        "",
    ]

    key = ", ".join(f'"{k}"' for k in t.key)
    distinct = con.execute(
        f"select count(*) from (select distinct {key} from {t.name})"
    ).fetchall()[0][0]
    out += [
        "### 5. Key",
        "",
        f"Key `({', '.join(t.key)})`: {distinct} distinct of {n} rows.",
        "",
    ]
    if distinct != n:
        findings.append(
            f"{t.name}: key ({', '.join(t.key)}) not unique: {n - distinct} extra rows"
        )

    dupes = (
        n
        - con.execute(
            f"select count(*) from (select distinct * from {t.name})"
        ).fetchall()[0][0]
    )
    dup_keys = q(
        f"select {key}, count(*) as n from {t.name} group by all having count(*) > 1 order by n desc"
    )
    out += [
        "### 6. Duplicates",
        "",
        f"Fully identical rows: {dupes}. Keys seen more than once:",
        "",
    ]
    out += [md_table(dup_keys, 5) if dup_keys.limit(1).fetchall() else "none", ""]
    if dupes:
        findings.append(f"{t.name}: {dupes} fully duplicated rows")

    null_rows = []
    for c in q(f"select * from {t.name}").columns:
        nulls = con.execute(
            f'select count(*) from {t.name} where "{c}" is null or trim("{c}"::varchar) = \'\''
        ).fetchall()[0][0]
        if nulls:
            null_rows.append(f"| {c} | {nulls} | {100 * nulls / n:.1f}% |")
            if c in t.key:
                findings.append(f"{t.name}: key column {c} empty in {nulls} rows")
    out += ["### 7. Nulls and blanks", ""]
    out += (
        ["| column | empty | share |", "|---|---|---|", *null_rows]
        if null_rows
        else ["none"]
    ) + [""]

    out += [
        "### 8. Dates",
        "",
        "| column | min | max | unparseable |",
        "|---|---|---|---|",
    ]
    for c, fmt in t.dates.items():
        mn, mx, bad = con.execute(
            f"""select min(d), max(d), count(*) filter (where d is null and v is not null and trim(v) <> '')
                from (select "{c}"::varchar as v, try_strptime("{c}"::varchar, '{fmt}') as d from {t.name})"""
        ).fetchall()[0]
        out.append(f"| {c} | {mn} | {mx} | {bad} |")
        if bad:
            findings.append(f"{t.name}: {bad} values in {c} do not match {fmt}")
    out.append("")

    out += ["### 9. Values", ""]
    for c in t.values:
        vals = q(
            f'select "{c}" as value, count(*) as n from {t.name} group by 1 order by n desc'
        )
        out += [f"`{c}`:", "", md_table(vals, 15), ""]

    out += ["### 10. Links", ""]
    if not t.links:
        out += ["no outgoing links checked", ""]
    for c, (parent, pc) in t.links.items():
        orphans = con.execute(
            f"""select count(*), count(distinct c."{c}") from {t.name} c
                where nullif(trim(c."{c}"::varchar), '') is not null
                  and c."{c}"::varchar not in (select "{pc}"::varchar from {parent} where "{pc}" is not null)"""
        ).fetchall()[0]
        out.append(
            f"- `{c}` → `{parent}.{pc}`: {orphans[0]} rows ({orphans[1]} distinct values) with no match."
        )
        if orphans[0]:
            findings.append(
                f"{t.name}.{c}: {orphans[0]} rows with no match in {parent}.{pc}"
            )
    out.append("")
    return "\n".join(out), findings


def extra_checks(con: duckdb.DuckDBPyConnection) -> list[str]:
    """Business-rule checks found while profiling; they become DQ rules."""
    checks = {
        "po_items: NETWR differs from MENGE × NETPR / PEINH by more than 0.05": """
            select count(*) from po_items where abs(
              try_cast(replace("NETWR", ',', '.') as double)
              - try_cast(replace("MENGE", ',', '.') as double) * try_cast(replace("NETPR", ',', '.') as double)
                / nullif(try_cast("PEINH" as double), 0)) > 0.05""",
        "po_items: decimal comma values that do not parse as numbers": """
            select count(*) from po_items where try_cast(replace("NETWR", ',', '.') as double) is null
               or try_cast(replace("MENGE", ',', '.') as double) is null""",
        "po_items: lines marked deleted (LOEKZ not blank)": """
            select count(*) from po_items where nullif(trim("LOEKZ"), '') is not null""",
        "po_items: negative or zero quantity": """
            select count(*) from po_items where try_cast(replace("MENGE", ',', '.') as double) <= 0""",
        "invoices: credit notes (SHKZG = H)": "select count(*) from invoices where \"SHKZG\" = 'H'",
        "invoices: reversed documents (STBLG set)": 'select count(*) from invoices where "STBLG" is not null',
        "invoices: posting date before document date": 'select count(*) from invoices where "BUDAT" < "BLDAT"',
        "suppliers: VAT number blank": "select count(*) from suppliers where nullif(trim(\"STCEG\"), '') is null",
        "suppliers: one VAT number on several LIFNR (golden record needed)": """
            select count(*) from (select "STCEG" from suppliers where nullif(trim("STCEG"), '') is not null
                                  group by 1 having count(distinct "LIFNR") > 1)""",
        "suppliers: blocked (SPERR set)": "select count(*) from suppliers where nullif(trim(\"SPERR\"), '') is not null",
        "contracts: end date before start date": 'select count(*) from contracts where "endDate" < "startDate"',
        "contracts: VAT not found in SAP suppliers": """
            select count(*) from contracts where "supplierVat" not in
              (select "STCEG" from suppliers where "STCEG" is not null)""",
        "po_items: currency with no FX rate": """
            select count(*) from po_items where "WAERS" <> 'EUR'
               and "WAERS" not in (select currency from fx_rates)""",
        "po_items: order month with no FX rate for its currency": """
            select count(*) from po_items p where "WAERS" <> 'EUR' and not exists (
              select 1 from fx_rates f where f.currency = p."WAERS"
                 and f.month = strftime(try_strptime(p."BEDAT", '%Y%m%d'), '%Y-%m'))""",
    }
    rows = ["| check | rows |", "|---|---|"]
    for label, sql in checks.items():
        rows.append(f"| {label} | {con.execute(sql).fetchall()[0][0]} |")
    return rows


def main(root: str, out_file: str) -> int:
    con = duckdb.connect()
    for t in TABLES:
        register(con, t, Path(root))
    sections, findings = [], []
    for t in TABLES:
        text, f = profile(con, t)
        sections.append(text)
        findings += f
    doc = [
        "# Data profile, Phase 1 sources",
        "",
        "Made by `scripts/profile_sources.py` (DuckDB) on the initial delivery in the source repo. Re-run it after a source changes; do not edit by hand.",
        "",
        "## Findings",
        "",
        *(
            [f"- {f}" for f in findings]
            or ["- no key, null, date or link problems found"]
        ),
        "",
        "## Business-rule checks",
        "",
        *extra_checks(con),
        "",
        *sections,
    ]
    Path(out_file).write_text("\n".join(doc).rstrip() + "\n")
    print(f"wrote {out_file}: {len(TABLES)} tables, {len(findings)} findings")
    return 0


if __name__ == "__main__":
    sys.exit(main(*sys.argv[1:3]))
