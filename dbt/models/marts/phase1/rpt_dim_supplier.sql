-- Golden supplier for reporting. No IBAN or bank data: REPORTER never needs them.
-- A view in MART_PHASE1 named DIM_SUPPLIER: REPORTER reads marts only, never CORE.
{{ config(materialized='view', alias='dim_supplier') }}
select supplier_key, vat_number, supplier_name, country_code, city, account_group, is_blocked,
    sap_record_count, has_duplicate_sap_records, ariba_supplier_id, first_created_date, last_changed_date
from {{ ref('dim_supplier') }}
