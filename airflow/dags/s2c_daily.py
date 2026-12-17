"""s2c_daily: one delivery day through the platform.

wait for _SUCCESS → ADF ingest (files) + ADF SQL watermark copy (+ ADF API pull where S2C_API=on) → convert the savings Excel (weekly
files ride in a normal delivery; on other days the task finds no workbook and does nothing) → COPY INTO RAW →
dbt build (tests write AUDIT.DQ_RESULTS) → check DQ results → ADF archive.

Idempotent end to end: ADF overwrites raw/, COPY INTO keeps only the newest load of each file, dbt MERGEs by key,
the watermark only moves after a successful copy. Re-running a day is safe for files; the SQL copy is a watermark
copy, so a re-run copies what is newer than the watermark, not that day's rows again.
"""

from __future__ import annotations

from datetime import datetime, timedelta

from airflow.providers.microsoft.azure.operators.data_factory import (
    AzureDataFactoryRunPipelineOperator,
)
from airflow.providers.microsoft.azure.sensors.wasb import WasbBlobSensor
from airflow.providers.standard.operators.bash import BashOperator
from airflow.sdk import DAG
from s2c import config
from s2c.alerts import notify_failure

DELIVERY = "{{ ds | replace('-', '/') }}"  # the delivery date folder, YYYY/MM/DD
PY = "python"
DBT = "/opt/airflow/dbt-venv/bin/dbt"

default_args = {
    "owner": "s2c",
    "retries": 2,
    "retry_delay": timedelta(minutes=5),
    "on_failure_callback": notify_failure,  # after the last retry: email + app push via Azure Monitor
}

adf = {
    "azure_data_factory_conn_id": config.ADF_CONN_ID,
    "resource_group_name": config.RESOURCE_GROUP,
    "factory_name": config.FACTORY,
    "wait_for_termination": True,
    "deferrable": True,  # waits in the triggerer, not in a worker slot
}

with DAG(
    dag_id="s2c_daily",
    description="Daily S2C delivery: lake → Snowflake RAW → dbt marts, with DQ results and alerts",
    schedule="0 6 * * *",
    start_date=datetime(2026, 10, 31),
    catchup=False,  # backfills are run on purpose: airflow dags backfill s2c_daily ...
    max_active_runs=1,
    default_args=default_args,
    tags=["s2c", config.ENV],
    doc_md=__doc__,
) as dag:
    wait_for_delivery = WasbBlobSensor(
        task_id="wait_for_success_file",
        wasb_conn_id=config.LAKE_CONN_ID,
        container_name="landing",
        blob_name=f"_deliveries/{DELIVERY}/_SUCCESS",
        deferrable=True,
        poke_interval=300,
        timeout=6 * 3600,
    )

    ingest_files = AzureDataFactoryRunPipelineOperator(
        task_id="run_adf_ingest_files",
        pipeline_name="pl_ingest_files",
        parameters={"date": DELIVERY},
        **adf,
    )

    copy_sql = AzureDataFactoryRunPipelineOperator(
        task_id="run_adf_copy_sql",
        pipeline_name="pl_copy_sql_incremental",
        parameters={"table": "goods_receipts", "watermark_column": "updated_at"},
        **adf,
    )

    extracts = [ingest_files, copy_sql]
    if config.API_ENABLED:
        extracts.append(
            AzureDataFactoryRunPipelineOperator(
                task_id="run_adf_pull_api",
                pipeline_name="pl_pull_ariba_api",
                **adf,
            )
        )

    convert_excel = BashOperator(
        task_id="convert_excel",
        bash_command=f"{PY} {config.REPO}/scripts/convert_savings_excel.py --env {config.ENV} --date {DELIVERY}",
    )

    copy_into_raw = BashOperator(
        task_id="copy_into_raw",
        bash_command=f"{PY} {config.REPO}/scripts/snowflake_sql.py --env {config.ENV} --file 03_copy_into_raw.sql",
    )

    # dbt packages come with the image (DBT_PACKAGES_DIR), so no `dbt deps` and no download at run time.
    dbt_build = BashOperator(
        task_id="dbt_build",
        bash_command=f"cd {config.REPO}/dbt && {DBT} build --target {config.ENV}",
        env={"DBT_PROFILES_DIR": f"{config.REPO}/dbt"},
        append_env=True,
    )

    # Freshness of RAW after the load (thresholds in dbt/models/staging/_sources.yml). An error fails this
    # task, which alerts like any other failure; it runs beside the build, so the data that did arrive is
    # still built. A warning only shows in the task log.
    source_freshness = BashOperator(
        task_id="dbt_source_freshness",
        bash_command=f"cd {config.REPO}/dbt && {DBT} source freshness --target {config.ENV}",
        env={"DBT_PROFILES_DIR": f"{config.REPO}/dbt"},
        append_env=True,
    )

    check_dq = BashOperator(
        task_id="store_dq_results",
        bash_command=f"{PY} {config.REPO}/scripts/dq_summary.py --env {config.ENV}",
    )

    archive = AzureDataFactoryRunPipelineOperator(
        task_id="run_adf_archive",
        pipeline_name="pl_archive",
        parameters={"date": DELIVERY},
        **adf,
    )

    (
        wait_for_delivery
        >> extracts
        >> convert_excel
        >> copy_into_raw
        >> dbt_build
        >> check_dq
        >> archive
    )
    copy_into_raw >> source_freshness
