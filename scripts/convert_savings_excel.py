"""Convert the hand-kept savings tracker (Excel) into typed Parquet that Snowflake can COPY.

The workbook is kept by hand, so the converter expects mess and says what it did:
- the header row is found by its first cell ("Savings ID"), title rows above it are skipped;
- rows that are not data (blank, "TOTAL") are dropped and counted;
- dates come as real dates or as dd/mm/yyyy text; both become a date;
- "Validated by Finance" comes as Yes / yes / Y / No and becomes a boolean;
- a row that cannot be typed (date or amount that does not parse, no id) is rejected with a reason
  and written to quarantine/ as JSON; it never reaches raw/.
Duplicates and the "savings = baseline - negotiated" rule are data-quality rules in dbt, not here:
the converter only types, it does not judge.

Usage:
  python scripts/convert_savings_excel.py --file tracker.xlsx --out /tmp/out        # local
  python scripts/convert_savings_excel.py --env dev --date 2026/10/30               # lake (Airflow task)
"""

from __future__ import annotations

import argparse
import io
import json
import re
import sys
from dataclasses import dataclass, field
from datetime import date, datetime
from pathlib import Path

HEADER_FIRST_CELL = "Savings ID"
COLUMNS = {  # Excel header -> typed column
    "Savings ID": "savings_id",
    "Event ID": "sourcing_event_id",
    "Category": "category_name",
    "Supplier": "supplier_name",
    "Baseline (EUR)": "baseline_eur",
    "Negotiated (EUR)": "negotiated_eur",
    "Savings (EUR)": "savings_eur",
    "Savings Date": "savings_date",
    "Validated by Finance": "is_validated",
    "Owner": "owner_name",
    "Comments": "comments",
}
AMOUNTS = ("baseline_eur", "negotiated_eur", "savings_eur")
YES = {"yes", "y", "true", "1"}
NO = {"no", "n", "false", "0"}
SAVINGS_ID = re.compile(r"^SAV-\d+$")
LAKES = {"dev": "sts2cdev", "test": "sts2ctest", "prod": "sts2cprod"}


@dataclass
class Result:
    rows: list[dict] = field(default_factory=list)
    rejected: list[dict] = field(default_factory=list)
    skipped: int = 0  # blank and summary rows


def to_date(value: object) -> date | None:
    if value is None or value == "":
        return None
    if isinstance(value, datetime):
        return value.date()
    if isinstance(value, date):
        return value
    if isinstance(value, str):
        return datetime.strptime(
            value.strip(), "%d/%m/%Y"
        ).date()  # ValueError on anything else
    raise ValueError(f"not a date: {value!r}")


def to_amount(value: object) -> float | None:
    if value is None or value == "":
        return None
    if isinstance(value, bool):
        raise TypeError(f"not an amount: {value!r}")
    if isinstance(value, (int, float)):
        return float(value)
    return float(
        str(value).replace("'", "").replace(" ", "").replace(",", "")
    )  # 1'234.50 or 1,234.50


def to_flag(value: object) -> bool | None:
    if value is None or str(value).strip() == "":
        return None
    text = str(value).strip().lower()
    if text in YES:
        return True
    if text in NO:
        return False
    raise ValueError(f"not a yes/no value: {value!r}")


def convert_rows(sheet_rows: list[tuple], source_file: str) -> Result:
    """Turn the sheet's cell values into typed rows (the testable core)."""
    result = Result()
    header_at = next(
        (i for i, r in enumerate(sheet_rows) if r and r[0] == HEADER_FIRST_CELL), None
    )
    if header_at is None:
        raise ValueError(
            f"no header row starting with {HEADER_FIRST_CELL!r} in {source_file}"
        )
    header = [str(h).strip() if h is not None else "" for h in sheet_rows[header_at]]
    missing = [h for h in COLUMNS if h not in header]
    if missing:
        raise ValueError(
            f"columns missing in {source_file}: {missing}"
        )  # broken contract: fail loudly

    for offset, cells in enumerate(
        sheet_rows[header_at + 1 :], start=header_at + 2
    ):  # Excel row number
        raw = dict(zip(header, cells, strict=False))
        first = raw.get(HEADER_FIRST_CELL)
        if all(v is None or str(v).strip() == "" for v in cells) or (
            isinstance(first, str) and first.strip().upper() == "TOTAL"
        ):
            result.skipped += 1
            continue
        row = {COLUMNS[h]: raw.get(h) for h in COLUMNS}
        try:
            if not (
                isinstance(row["savings_id"], str)
                and SAVINGS_ID.match(row["savings_id"].strip())
            ):
                raise ValueError(
                    f"savings id missing or malformed: {row['savings_id']!r}"
                )
            row["savings_id"] = row["savings_id"].strip()
            for col in AMOUNTS:
                row[col] = to_amount(row[col])
            row["savings_date"] = to_date(row["savings_date"])
            row["is_validated"] = to_flag(row["is_validated"])
            for col in (
                "sourcing_event_id",
                "category_name",
                "supplier_name",
                "owner_name",
                "comments",
            ):
                row[col] = str(row[col]).strip() if row[col] not in (None, "") else None
        except (ValueError, TypeError) as e:
            result.rejected.append(
                {"source_file": source_file, "source_row": offset, "reason": str(e),
                 "values": {k: (v.isoformat() if isinstance(v, (date, datetime)) else v) for k, v in raw.items()}}
            )  # fmt: skip
            continue
        row["source_file"] = source_file
        row["source_row"] = offset
        result.rows.append(row)
    return result


def read_sheet(content: bytes) -> list[tuple]:
    import openpyxl

    wb = openpyxl.load_workbook(io.BytesIO(content), data_only=True, read_only=True)
    return list(wb.worksheets[0].iter_rows(values_only=True))


def to_parquet(rows: list[dict]) -> bytes:
    import pyarrow as pa
    import pyarrow.parquet as pq

    schema = pa.schema([
        ("savings_id", pa.string()), ("sourcing_event_id", pa.string()), ("category_name", pa.string()),
        ("supplier_name", pa.string()), ("baseline_eur", pa.float64()), ("negotiated_eur", pa.float64()),
        ("savings_eur", pa.float64()), ("savings_date", pa.date32()), ("is_validated", pa.bool_()),
        ("owner_name", pa.string()), ("comments", pa.string()), ("source_file", pa.string()),
        ("source_row", pa.int32()),
    ])  # fmt: skip
    buf = pa.BufferOutputStream()
    pq.write_table(pa.Table.from_pylist(rows, schema=schema), buf, compression="snappy")
    return buf.getvalue().to_pybytes()


def convert_file(content: bytes, name: str) -> tuple[Result, bytes]:
    result = convert_rows(read_sheet(content), name)
    return result, to_parquet(result.rows)


def run_lake(env: str, day: str) -> int:
    """Convert every workbook of one delivery date: raw/reference/savings_tracker/<day>/ -> typed Parquet."""
    from azure.identity import DefaultAzureCredential
    from azure.storage.blob import BlobServiceClient

    svc = BlobServiceClient(
        f"https://{LAKES[env]}.blob.core.windows.net",
        credential=DefaultAzureCredential(),
    )
    raw, quarantine = (
        svc.get_container_client("raw"),
        svc.get_container_client("quarantine"),
    )
    prefix = f"reference/savings_tracker/{day}/"
    names = [
        b.name
        for b in raw.list_blobs(name_starts_with=prefix)
        if b.name.lower().endswith(".xlsx")
    ]
    if not names:
        print(f"no savings workbook for {day}: nothing to convert")
        return 0
    for name in names:
        stem = Path(name).stem
        result, parquet = convert_file(
            raw.download_blob(name).readall(), Path(name).name
        )
        target = f"reference/savings_typed/{day}/{stem}.parquet"
        raw.upload_blob(
            target, parquet, overwrite=True
        )  # overwrite: a re-run gives the same file
        print(
            f"{name}: {len(result.rows)} rows -> raw/{target}, {result.skipped} skipped, {len(result.rejected)} rejected"
        )
        if result.rejected:
            q = f"reference/savings_tracker/{day}/{stem}_rejected.json"
            quarantine.upload_blob(
                q, json.dumps(result.rejected, indent=2, default=str), overwrite=True
            )
            print(f"  rejected rows with reasons -> quarantine/{q}")
    return 0


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    ap.add_argument("--file", type=Path, help="local workbook")
    ap.add_argument(
        "--out", type=Path, default=Path("."), help="folder for the local Parquet"
    )
    ap.add_argument("--env", choices=LAKES)
    ap.add_argument("--date", help="delivery date folder YYYY/MM/DD (lake mode)")
    args = ap.parse_args(argv)
    if args.file:
        result, parquet = convert_file(args.file.read_bytes(), args.file.name)
        args.out.mkdir(parents=True, exist_ok=True)
        (args.out / f"{args.file.stem}.parquet").write_bytes(parquet)
        print(
            f"{len(result.rows)} rows, {result.skipped} skipped, {len(result.rejected)} rejected"
        )
        for r in result.rejected:
            print(f"  row {r['source_row']}: {r['reason']}")
        return 0
    if args.env and args.date:
        return run_lake(args.env, args.date)
    ap.error("give --file, or --env and --date")
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
