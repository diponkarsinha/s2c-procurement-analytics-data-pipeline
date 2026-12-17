import os
import sys
from datetime import date, datetime
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts"))
from convert_savings_excel import (
    convert_file,
    convert_rows,
    to_amount,
    to_date,
    to_flag,
)

HEADER = ("Savings ID", "Event ID", "Category", "Supplier", "Baseline (EUR)", "Negotiated (EUR)",
          "Savings (EUR)", "Savings Date", "Validated by Finance", "Owner", "Comments")  # fmt: skip


def sheet(*rows):
    return [
        ("Procurement savings tracker", None),
        ("Do not change column order.", None),
        HEADER,
        *rows,
    ]


def row(
    sid="SAV-0001",
    when=datetime(2026, 7, 13),
    valid="yes",
    base=100.0,
    neg=80.0,
    sav=20.0,
):
    return (
        sid,
        "Doc6100001",
        "Consulting",
        "Harbor GmbH",
        base,
        neg,
        sav,
        when,
        valid,
        "Mila K",
        None,
    )


def test_types_and_both_date_styles():
    result = convert_rows(sheet(row(), row("SAV-0002", "03/10/2026", "Y")), "t.xlsx")
    assert [r["savings_date"] for r in result.rows] == [
        date(2026, 7, 13),
        date(2026, 10, 3),
    ]  # dd/mm/yyyy
    assert [r["is_validated"] for r in result.rows] == [True, True]
    assert (
        result.rows[0]["source_row"] == 4
    )  # Excel row number, for tracing back to the sheet


def test_blank_and_total_rows_are_skipped_not_rejected():
    result = convert_rows(
        sheet(row(), (None,) * 11, ("TOTAL", None, None, None, 100.0)), "t.xlsx"
    )
    assert (len(result.rows), result.skipped, len(result.rejected)) == (1, 2, 0)


def test_bad_row_is_rejected_with_a_reason():
    result = convert_rows(
        sheet(row(), row("SAV-0003", "2026-13-45"), row(None)), "t.xlsx"
    )
    assert len(result.rows) == 1
    reasons = [r["reason"] for r in result.rejected]
    assert "does not match format" in reasons[0]
    assert "savings id missing" in reasons[1]
    assert result.rejected[0]["source_row"] == 5


def test_missing_column_fails_loudly():
    with pytest.raises(ValueError, match="columns missing"):
        convert_rows([HEADER[:-1]], "t.xlsx")


def test_value_helpers():
    assert to_amount("1'234.50") == 1234.5 and to_amount(None) is None
    assert to_flag("No") is False and to_flag(None) is None
    with pytest.raises(ValueError):
        to_flag("maybe")
    assert to_date("01/02/2026") == date(2026, 2, 1)


@pytest.mark.skipif(
    not os.environ.get("SOURCE_DATA"), reason="needs the source repo (SOURCE_DATA)"
)
def test_the_real_tracker():
    pq = pytest.importorskip("pyarrow.parquet")
    pa = pytest.importorskip("pyarrow")
    path = next(
        Path(os.environ["SOURCE_DATA"]).glob("reference/savings_tracker/*.xlsx")
    )
    result, parquet = convert_file(path.read_bytes(), path.name)
    table = pq.read_table(pa.BufferReader(parquet))
    assert (
        table.num_rows == len(result.rows) == 63
    )  # 65 rows below the header: 1 blank + 1 TOTAL
    assert result.rejected == []
    assert table.schema.field("savings_date").type == pa.date32()
