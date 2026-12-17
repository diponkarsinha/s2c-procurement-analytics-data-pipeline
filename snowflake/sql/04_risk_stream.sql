-- Phase 3 risk stream: Snowpipe → append-only stream → task → Snowpark procedure → RISK_CURRENT.
-- Runs as LOADER_<ENV> (owner of everything in STREAM). Re-runnable: CREATE OR REPLACE only on
-- objects without data; tables use IF NOT EXISTS. Apply: python scripts/snowflake_sql.py --env dev --file 04_risk_stream.sql
-- No ';' at a line end inside the procedure body: scripts/snowflake_sql.py splits statements there.

use schema {{database}}.stream;

-- Event Hubs Capture writes Avro: Body holds the event JSON as bytes (hex in Snowflake).
-- Kept in RAW with the other file formats.
create file format if not exists {{database}}.raw.ff_avro type = avro;

-- Landing table of the pipe: one row per event, payload kept as delivered (any version).
create table if not exists risk_events_raw (
    payload         variant,
    enqueued_at     timestamp_tz,
    partition_id    varchar,
    sequence_number number,
    _file_name      varchar,
    _loaded_at      timestamp_ltz
);

-- Work table for one procedure run: filled from the stream and emptied in the same transaction.
create table if not exists risk_events_batch (payload variant, enqueued_at timestamp_tz);

-- Every event, unified to one shape (history). event_id: v3 has one; v1/v2 get a hash of the payload,
-- so an exact resend of any version gets the same id.
create table if not exists risk_events (
    event_id        varchar,
    payload_version number,
    vat_number      varchar,
    supplier_name   varchar,
    risk_score      number,
    risk_level      varchar,
    event_type      varchar,
    event_time      timestamp_tz,
    source          varchar,
    enqueued_at     timestamp_tz,
    merged_at       timestamp_ltz
);

-- Latest risk per supplier (by VAT): what dbt joins into supplier risk and Power BI shows live.
create table if not exists risk_current (
    vat_number      varchar,
    supplier_name   varchar,
    risk_score      number,
    risk_level      varchar,
    event_type      varchar,
    event_time      timestamp_tz,
    event_id        varchar,
    payload_version number,
    updated_at      timestamp_ltz
);

-- AUTO_INGEST: Event Grid (BlobCreated on raw/stream/*.avro) → queue → this integration → pipe.
create pipe if not exists pipe_risk_events
    auto_ingest = true
    integration = 'NI_S2C_RISK_{{ENV}}'
    comment = 'Risk events captured by Event Hubs (Avro) into raw/stream/'
as
copy into risk_events_raw
from (
    select
        try_parse_json(hex_decode_string($1:Body::varchar)),
        try_to_timestamp_tz($1:EnqueuedTimeUtc::varchar),
        split_part(metadata$filename, '/', 4),
        $1:SequenceNumber::number,
        metadata$filename,
        current_timestamp()
    from @{{database}}.raw.stg_lake_raw/stream/
)
file_format = (format_name = '{{database}}.raw.ff_avro')
pattern = '.*[.]avro';

-- Only new rows matter: an append-only stream is cheaper than a standard one.
create stream if not exists risk_events_new on table risk_events_raw append_only = true;

-- The v1/v2/v3 unification, in Python (Snowpark): one place where the payload contract is coded.
create or replace procedure merge_risk_events()
returns varchar
language python
runtime_version = '3.12'
packages = ('snowflake-snowpark-python')
handler = 'run'
execute as owner
as
$$
from snowflake.snowpark import Window
from snowflake.snowpark import functions as F

HIGH, MEDIUM = 70, 40


def unify(df):
    """Map payload versions 1, 2 and 3 to one row shape."""
    p = F.col("PAYLOAD")
    version = F.coalesce(p["schemaVersion"], p["schema_version"], p["version"]).cast("number")
    score = F.coalesce(p["riskScore"], p["score"], p["risk"]["score"]).cast("number")
    derived_level = F.when(score >= HIGH, F.lit("HIGH")).when(score >= MEDIUM, F.lit("MEDIUM")).otherwise(F.lit("LOW"))
    event_time = F.coalesce(
        F.call_builtin("try_to_timestamp_tz", p["occurredAt"].cast("string")),
        F.call_builtin("try_to_timestamp_tz", p["eventTime"].cast("string")),
        F.call_builtin("to_timestamp_tz", p["ts"].cast("number"), F.lit(3)),
    )
    return df.select(
        F.coalesce(p["eventId"].cast("string"), F.sha2(F.call_builtin("to_json", p), 256)).alias("EVENT_ID"),
        version.alias("PAYLOAD_VERSION"),
        F.upper(F.replace(F.coalesce(p["supplierVat"], p["supplier"]["vat"], p["supplier"]["vatNumber"]).cast("string"), " ", "")).alias("VAT_NUMBER"),
        p["supplier"]["name"].cast("string").alias("SUPPLIER_NAME"),
        score.alias("RISK_SCORE"),
        F.coalesce(p["risk"]["level"].cast("string"), derived_level).alias("RISK_LEVEL"),
        F.coalesce(p["eventType"], p["category"]).cast("string").alias("EVENT_TYPE"),
        event_time.alias("EVENT_TIME"),
        p["source"].cast("string").alias("SOURCE"),
        F.col("ENQUEUED_AT"),
    )


def run(session):
    # One transaction, DML only (DDL would commit it early): the stream's offset moves only when the
    # transaction commits, so a failure leaves the events in the stream for the next run.
    session.sql("begin").collect()
    try:
        session.sql(
            "insert into risk_events_batch (payload, enqueued_at) select payload, enqueued_at from risk_events_new"
        ).collect()
        batch = unify(session.table("risk_events_batch")).filter(F.col("VAT_NUMBER").is_not_null())
        first = Window.partition_by("EVENT_ID").order_by(F.col("ENQUEUED_AT").asc_nulls_last())
        batch = batch.with_column("RN", F.row_number().over(first)).filter(F.col("RN") == 1).drop("RN")

        # History: events not seen before (an at-least-once sender may resend the same event).
        seen = session.table("risk_events").select("EVENT_ID")
        new_events = batch.join(seen, on="EVENT_ID", how="leftanti").with_column("MERGED_AT", F.current_timestamp())
        new_events.write.save_as_table("risk_events", mode="append", column_order="name")

        # Current: latest event per supplier; an older or equal event never overwrites a newer one.
        newest = Window.partition_by("VAT_NUMBER").order_by(F.col("EVENT_TIME").desc(), F.col("EVENT_ID").desc())
        latest = batch.with_column("RN", F.row_number().over(newest)).filter(F.col("RN") == 1).drop("RN")
        target = session.table("risk_current")
        cols = ["SUPPLIER_NAME", "RISK_SCORE", "RISK_LEVEL", "EVENT_TYPE", "EVENT_TIME", "EVENT_ID", "PAYLOAD_VERSION"]
        values = {c: latest[c] for c in cols}
        values["SUPPLIER_NAME"] = F.coalesce(latest["SUPPLIER_NAME"], target["SUPPLIER_NAME"])
        result = target.merge(
            latest,
            target["VAT_NUMBER"] == latest["VAT_NUMBER"],
            [
                F.when_matched(latest["EVENT_TIME"] > target["EVENT_TIME"]).update({**values, "UPDATED_AT": F.current_timestamp()}),
                F.when_not_matched().insert({"VAT_NUMBER": latest["VAT_NUMBER"], **{c: latest[c] for c in cols}, "UPDATED_AT": F.current_timestamp()}),
            ],
        )
        session.sql("delete from risk_events_batch").collect()
        session.sql("commit").collect()
    except Exception:
        session.sql("rollback").collect()
        raise
    return f"risk_current: {result.rows_inserted} inserted, {result.rows_updated} updated"
$$;

-- Runs every minute, but only when the stream has new rows (no warehouse time otherwise).
-- Created suspended (Snowflake default). Resume once EXECUTE TASK is granted (snowflake/bootstrap.sql step 5):
--   alter task {{database}}.stream.task_merge_risk_events resume
create or replace task task_merge_risk_events
    warehouse = WH_S2C_XS
    schedule = '1 minute'
    comment = 'Unify v1/v2/v3 risk events and merge into RISK_CURRENT'
    when system$stream_has_data('{{database}}.stream.risk_events_new')
as
    call merge_risk_events();
