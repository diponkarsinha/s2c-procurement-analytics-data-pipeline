import re
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "scripts"))
import kpi_checks as k

KPI_MODELS = sorted(
    p.stem for p in (REPO / "dbt" / "models" / "marts" / "phase1").glob("kpi_*.sql")
)


def test_every_kpi_model_has_a_check_query():
    assert KPI_MODELS, "no KPI models found"
    assert [f.stem for f in k.check_files()] == KPI_MODELS


def test_every_check_compares_with_its_own_mart_table_and_has_a_status():
    for f in k.check_files():
        sql = f.read_text().lower()
        assert f"mart_phase1.{f.stem}" in sql
        assert re.search(r"'ok', 'diff'\s*\)\s*as status", sql)
        assert "full outer join" in sql  # a month missing on either side is a DIFF


def code_only(sql: str) -> str:
    return "\n".join(line.split("--")[0] for line in sql.lower().splitlines())


def test_checks_read_staging_not_the_marts_they_check():
    for f in k.check_files():
        sql = code_only(f.read_text())
        assert "staging.stg_" in sql
        assert "fct_spend" not in sql and "fct_invoice_match" not in sql


def test_every_kpi_is_in_the_power_bi_spec():
    spec = (REPO / "docs" / "powerbi_spec.md").read_text()
    for name in KPI_MODELS:
        assert f"sql/checks/{name}.sql" in spec


def test_verdict():
    assert k.verdict("x", 0, 0)[0] is False  # empty proves nothing
    assert k.verdict("x", 5, 1)[0] is False
    assert k.verdict("x", 5, 0)[0] is True
    assert k.summarize([{"status": "OK"}, {"status": "DIFF"}]) == (2, 1)
