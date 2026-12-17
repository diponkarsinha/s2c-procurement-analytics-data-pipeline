"""Check source files against the data contracts in contracts/.

Every check here is an error (the contract is broken): missing or new columns,
empty required values, values that do not parse as the promised type, values
outside the allowed list, and duplicate or empty keys.

Usage: python scripts/validate_contracts.py <delivery root> [contracts dir]
Exit code 1 if any contract is broken.
"""

from __future__ import annotations

import sys
from pathlib import Path

import duckdb
import yaml

sys.path.insert(0, str(Path(__file__).parent))
import profile_sources as ps

LOADERS = {
    "sap_suppliers": ps.load_suppliers,
    "sap_fx_rates": ps.load_fx,
    "ariba_contracts": ps.load_contracts,
}


def load(con: duckdb.DuckDBPyConnection, contract: dict, path: Path) -> None:
    """Load one file as text into table `t`, the way RAW will land it."""
    con.execute("drop table if exists t")
    fmt = contract["format"]
    if fmt == "csv":
        con.execute(
            "create table t as select * from read_csv(?, delim=?, header=true, all_varchar=true)",
            [str(path), contract["delimiter"]],
        )
    elif fmt == "parquet":
        con.execute(
            "create table t as select columns(*)::varchar from read_parquet(?)",
            [str(path)],
        )
    else:
        rows = LOADERS[contract["table"]](path)
        cols = list(dict.fromkeys(k for r in rows for k in r))
        con.execute(f"create table t ({', '.join(f'"{c}" varchar' for c in cols)})")
        con.executemany(
            f"insert into t values ({', '.join('?' for _ in cols)})",
            [[None if r.get(c) is None else str(r.get(c)) for c in cols] for r in rows],
        )


def parse_check(col: dict, decimal: str) -> str | None:
    """SQL condition that is true when a non-empty value does NOT parse as the column type."""
    v = f'trim("{col["name"]}")'
    match col["type"]:
        case "integer":
            return f"try_cast({v} as bigint) is null"
        case "decimal":
            expr = f"replace({v}, ',', '.')" if decimal == "," else v
            return f"try_cast({expr} as double) is null"
        case "date":
            return f"try_strptime({v}, '{col['format']}') is null"
        case "timestamp":
            return f"try_cast({v} as timestamptz) is null"
        case "boolean":
            return f"lower({v}) not in ('true', 'false')"
    return None


def check(con: duckdb.DuckDBPyConnection, contract: dict, path: Path) -> list[str]:
    load(con, contract, path)
    name = f"{contract['table']} ({path.name})"
    errors: list[str] = []
    got = con.sql("select * from t").columns
    want = [c["name"] for c in contract["columns"]]
    if missing := [c for c in want if c not in got]:
        errors.append(f"{name}: missing columns {missing}")
    if extra := [c for c in got if c not in want]:
        errors.append(f"{name}: columns not in the contract {extra}")
    if errors:
        return errors  # schema drift: the value checks would only repeat it

    def count(where: str) -> int:
        return con.execute(f"select count(*) from t where {where}").fetchall()[0][0]

    empty = "nullif(trim({c}), '') is null"
    for col in contract["columns"]:
        c = f'"{col["name"]}"'
        if col.get("required") and (n := count(empty.format(c=c))):
            errors.append(f"{name}: {col['name']} empty in {n} rows (required)")
        cond = parse_check(col, contract.get("decimal", "."))
        if cond and (n := count(f"not ({empty.format(c=c)}) and {cond}")):
            errors.append(
                f"{name}: {col['name']} has {n} values that are not {col['type']}"
            )
        if "allowed" in col:
            allowed = ", ".join(
                "'" + str(a).replace("'", "''") + "'" for a in col["allowed"]
            )
            if n := count(f"coalesce(trim({c}), '') not in ({allowed})"):
                errors.append(
                    f"{name}: {col['name']} has {n} values outside {col['allowed']}"
                )

    key = ", ".join(f'"{k}"' for k in contract["key"])
    dupes = con.execute(
        f"select count(*) from (select {key} from t group by all having count(*) > 1)"
    ).fetchall()[0][0]
    if dupes:
        errors.append(
            f"{name}: {dupes} key values ({', '.join(contract['key'])}) appear more than once"
        )
    return errors


def validate(root: Path, contracts_dir: Path) -> tuple[int, list[str]]:
    con = duckdb.connect()
    files_checked, errors = 0, []
    for cfile in sorted(contracts_dir.glob("*.yml")):
        contract = yaml.safe_load(cfile.read_text())
        files = sorted(root.glob(contract["file"]))
        if not files:
            errors.append(f"{contract['table']}: no file matches {contract['file']}")
        for f in files:
            files_checked += 1
            errors += check(con, contract, f)
    return files_checked, errors


def main(argv: list[str]) -> int:
    root = Path(argv[0])
    contracts_dir = (
        Path(argv[1]) if len(argv) > 1 else Path(__file__).parent.parent / "contracts"
    )
    n, errors = validate(root, contracts_dir)
    for e in errors:
        print(f"ERROR {e}")
    print(f"{n} files checked, {len(errors)} contract errors")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
