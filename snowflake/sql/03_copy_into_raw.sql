-- Load new files from the stage. Idempotent: Snowflake's load history (64 days) skips files
-- already loaded, so running this twice loads 0 rows the second time.
-- ON_ERROR = ABORT_STATEMENT on purpose: a file that does not parse is a broken contract and
-- must stop the load (and the DAG), not be half-loaded. Bad files were already routed to
-- quarantine/ by ADF; anything reaching raw/ is expected to load completely.

use schema {{database}}.raw;

copy into sap_po_items
from (
    select $1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, $15, $16, $17,
           metadata$filename, metadata$file_row_number, current_timestamp()
    from @stg_lake_raw/sap/po_items/
)
file_format = (format_name = ff_csv_semicolon)
pattern = '.*[.]csv'
on_error = abort_statement;

copy into sap_cost_centers
from (
    select $1, $2, $3, $4, $5, $6, $7, $8, $9,
           metadata$filename, metadata$file_row_number, current_timestamp()
    from @stg_lake_raw/sap/cost_centers/
)
file_format = (format_name = ff_csv_comma)
pattern = '.*[.]csv'
on_error = abort_statement;

copy into ref_categories
from (
    select $1, $2, $3, $4, $5, $6, $7, $8, $9, $10,
           metadata$filename, metadata$file_row_number, current_timestamp()
    from @stg_lake_raw/reference/categories/
)
file_format = (format_name = ff_csv_comma)
pattern = '.*[.]csv'
on_error = abort_statement;

copy into sap_invoices
from @stg_lake_raw/sap/invoices/
file_format = (format_name = ff_parquet)
match_by_column_name = case_insensitive
include_metadata = (_file_name = metadata$filename, _file_row = metadata$file_row_number, _loaded_at = metadata$start_scan_time)
pattern = '.*[.]parquet'
on_error = abort_statement;

copy into sql_goods_receipts
from @stg_lake_raw/sql/goods_receipts/
file_format = (format_name = ff_parquet)
match_by_column_name = case_insensitive
include_metadata = (_file_name = metadata$filename, _file_row = metadata$file_row_number, _loaded_at = metadata$start_scan_time)
pattern = '.*[.]parquet'
on_error = abort_statement;

copy into sap_suppliers_xml
from (select $1, metadata$filename, metadata$file_row_number, current_timestamp() from @stg_lake_raw/sap/suppliers/)
file_format = (format_name = ff_xml)
pattern = '.*[.]xml'
on_error = abort_statement;

copy into sap_fx_rates_xml
from (select $1, metadata$filename, metadata$file_row_number, current_timestamp() from @stg_lake_raw/sap/fx_rates/)
file_format = (format_name = ff_xml)
pattern = '.*[.]xml'
on_error = abort_statement;

copy into ariba_contracts_json
from (select $1, metadata$filename, metadata$file_row_number, current_timestamp() from @stg_lake_raw/ariba_contracts/contracts/)
file_format = (format_name = ff_json)
pattern = '.*[.]json'
on_error = abort_statement;

-- Phase 2: Ariba sourcing events, request pages (files today, the mock API's pages later) and approvals.
copy into ariba_sourcing_events_json
from (select $1, metadata$filename, metadata$file_row_number, current_timestamp() from @stg_lake_raw/ariba_sourcing/events/)
file_format = (format_name = ff_json)
pattern = '.*[.]json'
on_error = abort_statement;

copy into ariba_requests_json
from (select $1, metadata$filename, metadata$file_row_number, current_timestamp() from @stg_lake_raw/ariba_sourcing/requests/)
file_format = (format_name = ff_json)
pattern = '.*[.]json'
on_error = abort_statement;

copy into ariba_contract_approvals
from (
    select $1, $2, $3, $4, $5, $6, $7, $8, $9, $10,
           metadata$filename, metadata$file_row_number, current_timestamp()
    from @stg_lake_raw/ariba_contracts/approvals/
)
file_format = (format_name = ff_csv_comma)
pattern = '.*[.]csv'
on_error = abort_statement;

-- Phase 3: weekly ESG and risk scores, and the savings tracker as typed Parquet (never the .xlsx itself).
copy into risk_esg_json
from (select $1, metadata$filename, metadata$file_row_number, current_timestamp() from @stg_lake_raw/supplier_risk/risk_esg/)
file_format = (format_name = ff_json)
pattern = '.*[.]json'
on_error = abort_statement;

copy into ref_savings
from @stg_lake_raw/reference/savings_typed/
file_format = (format_name = ff_parquet)
match_by_column_name = case_insensitive
include_metadata = (_file_name = metadata$filename, _file_row = metadata$file_row_number, _loaded_at = metadata$start_scan_time)
pattern = '.*[.]parquet'
on_error = abort_statement;
