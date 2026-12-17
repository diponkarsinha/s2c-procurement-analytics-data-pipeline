import sys
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "scripts"))
import snowflake_sql as s


@pytest.mark.parametrize("env", ["dev", "test", "prod"])
def test_every_script_renders_without_placeholders(env):
    for f in sorted(s.SQL_DIR.glob("*.sql")):
        sql = s.render(f.read_text(), env)
        assert "{{" not in sql
        assert s.ENVS[env]["database"] in sql


def test_unknown_placeholder_fails():
    with pytest.raises(KeyError):
        s.render("select {{nope}}", "dev")


def test_copy_script_targets_every_raw_table():
    copy_sql = s.render((s.SQL_DIR / "03_copy_into_raw.sql").read_text(), "dev")
    targets = {s.copy_target(x) for x in s.statements(copy_sql)} - {None}
    tables_sql = (s.SQL_DIR / "02_raw_tables.sql").read_text()
    import re

    tables = set(re.findall(r"create table if not exists (\w+)", tables_sql))
    assert targets == tables


def test_statements_drop_comment_only_chunks():
    sql = "-- header\nuse schema x;\n\n-- only a comment\n;\nselect 1;"
    assert s.statements(sql) == ["-- header\nuse schema x", "select 1"]


def test_stage_points_at_the_env_lake():
    sql = s.render((s.SQL_DIR / "01_formats_and_stage.sql").read_text(), "prod")
    assert "azure://sts2cprod.blob.core.windows.net/raw/" in sql


@pytest.mark.parametrize("env", ["dev", "test", "prod"])
def test_stage_uses_only_its_own_env_integration(env):
    sql = s.render((s.SQL_DIR / "01_formats_and_stage.sql").read_text(), env)
    assert f"storage_integration = si_s2c_lake_{env}" in sql


def test_keep_latest_load_keeps_newest_per_file():
    sql = s.keep_latest_load_sql("sap_po_items").lower()
    assert sql.startswith("delete from sap_po_items")
    assert "max(_loaded_at)" in sql and "group by _file_name" in sql
    assert "t._loaded_at < x.latest" in sql


def test_render_has_an_upper_case_env_for_quoted_names():
    from snowflake_sql import render

    assert (
        render("integration = 'NI_S2C_RISK_{{ENV}}' in {{database}}", "dev")
        == "integration = 'NI_S2C_RISK_DEV' in S2C_DEV"
    )
