-- Golden supplier for reporting. A view in MART_PHASE1 named DIM_SUPPLIER: REPORTER reads marts only, never CORE.
-- IBAN: the masking policy on CORE.DIM_SUPPLIER follows the column into this view, so REPORTER
-- sees only the last 4 characters (****1234): enough to confirm a bank change, not to pay.
{{ config(materialized='view', alias='dim_supplier') }}
select supplier_key, vat_number, supplier_name, country_code, city, account_group, is_blocked,
    sap_record_count, has_duplicate_sap_records, ariba_supplier_id, first_created_date, last_changed_date,
    iban
from {{ ref('dim_supplier') }}
