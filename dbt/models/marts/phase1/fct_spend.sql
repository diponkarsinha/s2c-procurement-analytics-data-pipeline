{{
    config(
        materialized='incremental',
        unique_key='po_line_key',
        incremental_strategy='merge',
        on_schema_change='fail',
        post_hook=[
            "delete from {{ this }} where po_line_key in (select po_line_key from {{ ref('int_po_lines__checked') }} where dq_error_rule is not null)"
        ]
    )
}}
-- depends_on: {{ ref('stg_sap__fx_rates') }}
-- depends_on: {{ ref('stg_ariba__contracts') }}
-- Spend fact: one row per PO line (grain = po_line_key). Idempotent MERGE by key.
-- The MERGE only upserts, so a line already here that later breaks an error rule (a re-delivery with a
-- bad value) would stay. The post-hook deletes every line that is now quarantined; the build role sees
-- all rows through the region policy, so none is missed. Test: fct_spend_has_no_quarantined_lines.
-- Incremental: lines loaded since the last run, plus lines whose EUR value used a carried-forward
-- rate (the real rate may have arrived since: late data is reprocessed, not frozen).
-- Tuning (docs/performance_phase2.md): both watermarks are read once, before the MERGE, and passed
-- in as literals. Reading {{ this }} inside the MERGE made Snowflake compile the row access policy
-- once per subquery: compile time was ~90% of the statement.
{% if is_incremental() and execute %}
    {% set wm = run_query(
        "select to_varchar(coalesce(max(loaded_at), '1900-01-01'::timestamp_ltz), 'YYYY-MM-DD HH24:MI:SS.FF9 TZHTZM'),"
        ~ " to_varchar(coalesce(max(built_at), '1900-01-01'::timestamp_ltz), 'YYYY-MM-DD HH24:MI:SS.FF9 TZHTZM')"
        ~ " from " ~ this
    ) %}
    {% set max_loaded_at = wm.columns[0].values()[0] %}
    {% set max_built_at = wm.columns[1].values()[0] %}
{% else %}
    {% set max_loaded_at = '1900-01-01 00:00:00.000000000 +0000' %}
    {% set max_built_at = '1900-01-01 00:00:00.000000000 +0000' %}
{% endif %}
select
    po_line_key,
    po_number,
    po_line,
    company_code,
    supplier_key,
    supplier_id                                 as sap_supplier_id,
    category_id,
    coalesce(cost_center_id, 'UNKNOWN')         as cost_center_id,
    contract_id,
    order_date,
    order_month,
    material_group,
    quantity,
    unit,
    unit_price,
    net_value,
    currency,
    fx_rate,
    net_value_eur,
    unit_price_eur,
    contract_unit_price_eur,
    price_variance_eur,
    is_on_valid_contract,
    is_maverick,
    is_supplier_blocked,
    is_deleted,
    is_fx_carried_forward,
    dq_flags,
    array_size(dq_flags) > 0                    as has_dq_warning,
    loaded_at,
    current_timestamp()                         as built_at
from {{ ref('int_po_lines__checked') }}
where dq_error_rule is null
{% if is_incremental() %}
  and (
      loaded_at > '{{ max_loaded_at }}'::timestamp_ltz
      or is_fx_carried_forward
      -- reference data that changes after the line was loaded: a revised monthly rate (treasury
      -- re-sends the month while it runs) or a contract that changed (a draft activated, a term moved)
      or order_month in (
          select rate_month from {{ ref('stg_sap__fx_rates') }}
          where loaded_at > '{{ max_built_at }}'::timestamp_ltz
      )
      or contract_id in (
          select contract_id from {{ ref('stg_ariba__contracts') }}
          where loaded_at > '{{ max_built_at }}'::timestamp_ltz
      )
  )
{% endif %}
