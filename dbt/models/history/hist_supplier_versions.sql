{{
    config(
        materialized='incremental',
        incremental_strategy='merge',
        unique_key='version_id',
        on_schema_change='fail',
        table_format='iceberg',
        external_volume='EV_S2C_' ~ target.name | upper,
        base_location_root='history'
    )
}}
-- Supplier history (SCD type 2 versions from snap_sap_suppliers) kept as an Iceberg table in the
-- lake: open Parquet files any engine can read, with Snowflake as the catalog.
-- No bank columns on purpose: a masking policy protects a Snowflake column, not the Parquet files
-- in the lake, so the open copy must never hold IBANs or bank keys.
-- Types fit Iceberg: dates stay DATE, the load time is TIMESTAMP_LTZ(6) (microseconds).
select
    dbt_scd_id::varchar                   as version_id,
    supplier_id::varchar                  as supplier_id,
    supplier_name::varchar                as supplier_name,
    country_code::varchar                 as country_code,
    city::varchar                         as city,
    vat_number::varchar                   as vat_number,
    account_group::varchar                as account_group,
    is_blocked::boolean                   as is_blocked,
    created_date::date                    as created_date,
    changed_date::date                    as changed_date,
    dbt_valid_from::date                  as valid_from,
    dbt_valid_to::date                    as valid_to,
    (dbt_valid_to is null)                as is_current,
    loaded_at::timestamp_ltz(6)           as loaded_at
from {{ ref('snap_sap_suppliers') }}
{% if is_incremental() %}
-- new versions, and versions closed since the last run (valid_to filled in)
where dbt_scd_id not in (select version_id from {{ this }} where valid_to is not null)
{% endif %}
