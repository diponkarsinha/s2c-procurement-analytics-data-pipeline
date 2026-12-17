"""DAG import test (runs in the Airflow image in CI) and unit tests for the alert and DQ helpers."""

import sys
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "airflow" / "dags"))
sys.path.insert(0, str(REPO / "scripts"))


def test_error_line_is_last_line_with_type():
    from s2c.alerts import error_line

    exc = RuntimeError(
        "COPY failed\n  file: x.csv\nNumber of columns in file (18) does not match (17)"
    )
    assert (
        error_line(exc)
        == "RuntimeError: Number of columns in file (18) does not match (17)"
    )
    assert error_line(None).startswith("unknown error")
    assert len(error_line(ValueError("x" * 2000))) <= 500


def test_failure_row_has_alert_dimensions():
    from s2c.alerts import failure_row

    class TI:
        dag_id, task_id, run_id, try_number, log_url = (
            "s2c_daily",
            "copy_into_raw",
            "manual__1",
            3,
            "http://x",
        )

    row = failure_row(
        {"task_instance": TI(), "run_id": "manual__1", "exception": KeyError("k")}
    )
    assert {
        "TimeGenerated",
        "Env",
        "DagId",
        "TaskId",
        "RunId",
        "TryNumber",
        "ErrorLine",
        "LogUrl",
    } == set(row)
    assert row["TaskId"] == "copy_into_raw" and row["TryNumber"] == 3


def test_dq_summary_fails_on_error_rules_and_empty_runs():
    from dq_summary import evaluate

    assert evaluate([])[0] == 1
    ok = [
        ("POI_NETWR_CALC", "warn", "warn", 4, "x"),
        ("ARC_DATES_ORDER", "error", "pass", 0, ""),
    ]
    assert evaluate(ok)[0] == 0
    bad = ok + [("SUP_VAT_PRESENT", "error", "fail", 2, "")]
    assert evaluate(bad)[0] == 1


def test_dagbag_imports_without_errors():
    pytest.importorskip(
        "airflow.models"
    )  # real Airflow only (the repo has an airflow/ folder)
    from airflow.models import DagBag

    bag = DagBag(
        dag_folder=str(REPO / "airflow" / "dags")
    )  # Airflow 3.4: examples are off by config
    assert bag.import_errors == {}
    dag = bag.dags.get("s2c_daily")  # parsed DAGs; get_dag() would need the metadata DB
    assert dag is not None
    assert dag.catchup is False
    assert dag.default_args["retries"] == 2
    order = (
        [t.task_id for t in dag.topological_sort()]
        if hasattr(dag, "topological_sort")
        else list(dag.task_ids)
    )
    assert order[0] == "wait_for_success_file" and order[-1] == "run_adf_archive"
    assert dag.get_task("copy_into_raw").upstream_task_ids == {"convert_excel"}


@pytest.mark.parametrize("api", ["off", "on"])
def test_api_pull_runs_only_where_the_api_exists(api, monkeypatch):
    pytest.importorskip("airflow.models")
    from airflow.models import DagBag

    monkeypatch.setenv("S2C_API", api)
    for name in [m for m in sys.modules if m == "s2c" or m.startswith("s2c.")]:
        monkeypatch.delitem(sys.modules, name)  # re-read config with the new S2C_API
    dag = DagBag(dag_folder=str(REPO / "airflow" / "dags")).dags["s2c_daily"]
    extracts = {"run_adf_ingest_files", "run_adf_copy_sql"}
    if api == "on":
        extracts.add("run_adf_pull_api")
        assert dag.get_task("run_adf_pull_api").upstream_task_ids == {
            "wait_for_success_file"
        }
    else:
        assert "run_adf_pull_api" not in dag.task_ids
    assert dag.get_task("convert_excel").upstream_task_ids == extracts
