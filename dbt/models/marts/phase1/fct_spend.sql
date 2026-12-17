{{
    config(
        materialized='incremental',
        unique_key='po_line_key',
        incremental_strategy='merge',
        on_schema_change='fail'
    )
}}
-- depends_on: {{ ref('stg_sap__fx_rates') }}
-- depends_on: {{ ref('stg_ariba__contracts') }}
-- Spend fact: one row per PO line (grain = po_line_key). Idempotent MERGE by key.
-- Incremental: lines loaded since the last run, plus lines whose EUR value used a carried-forward
-- rate (the real rate may have arrived since: late data is reprocessed, not frozen).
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
      loaded_at > (select coalesce(max(loaded_at), '1900-01-01'::timestamp_ltz) from {{ this }})
      or is_fx_carried_forward
      -- reference data that changes after the line was loaded: a revised monthly rate (treasury
      -- re-sends the month while it runs) or a contract that changed (a draft activated, a term moved)
      or order_month in (
          select rate_month from {{ ref('stg_sap__fx_rates') }}
          where loaded_at > (select coalesce(max(built_at), '1900-01-01'::timestamp_ltz) from {{ this }})
      )
      or contract_id in (
          select contract_id from {{ ref('stg_ariba__contracts') }}
          where loaded_at > (select coalesce(max(built_at), '1900-01-01'::timestamp_ltz) from {{ this }})
      )
  )
{% endif %}
