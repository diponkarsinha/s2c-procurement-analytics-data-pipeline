"""Failure alerts: one row per failed task in Log Analytics (AirflowFailures_CL).

An Azure Monitor log alert on that table sends email and a mobile app push through the action group,
with the DAG, task, run id and error line as alert dimensions. Login is Entra ID
(DefaultAzureCredential: `az login` in the codespace, managed identity on Container Instances).
The callback never raises: a broken alert path must not hide the original failure.
"""

from __future__ import annotations

import logging
import os
from datetime import UTC, datetime

log = logging.getLogger(__name__)
STREAM = "Custom-AirflowFailures"


def error_line(exc: BaseException | None) -> str:
    """The last non-empty line of the error, trimmed: what a person needs first."""
    if exc is None:
        return "unknown error (no exception in context)"
    text = str(exc).strip() or type(exc).__name__
    lines = [line.strip() for line in text.splitlines() if line.strip()]
    return f"{type(exc).__name__}: {lines[-1] if lines else text}"[:500]


def failure_row(context: dict) -> dict:
    ti = context["task_instance"]
    return {
        "TimeGenerated": datetime.now(UTC).isoformat(),
        "Env": os.environ.get("S2C_ENV", "dev"),
        "DagId": ti.dag_id,
        "TaskId": ti.task_id,
        "RunId": context.get("run_id") or ti.run_id,
        "TryNumber": int(getattr(ti, "try_number", 0) or 0),
        "ErrorLine": error_line(context.get("exception")),
        "LogUrl": getattr(ti, "log_url", "") or "",
    }


def notify_failure(context: dict) -> None:
    row = failure_row(context)
    log.error(
        "ALERT %s.%s run=%s: %s",
        row["DagId"],
        row["TaskId"],
        row["RunId"],
        row["ErrorLine"],
    )
    endpoint, rule = os.environ.get("S2C_ALERT_DCE"), os.environ.get("S2C_ALERT_DCR")
    if not endpoint or not rule:
        log.warning("S2C_ALERT_DCE / S2C_ALERT_DCR not set: alert only in the task log")
        return
    try:
        from azure.identity import DefaultAzureCredential
        from azure.monitor.ingestion import LogsIngestionClient

        client = LogsIngestionClient(
            endpoint=endpoint, credential=DefaultAzureCredential()
        )
        client.upload(rule_id=rule, stream_name=STREAM, logs=[row])
        log.info("alert row sent to Log Analytics")
    except Exception:
        log.exception("could not send the alert row")
