-- File formats and the external stage on this environment's raw/ container.
-- Placeholders {{database}} and {{lake}} are filled per environment by scripts/snowflake_sql.py.
-- Re-runnable: CREATE OR REPLACE on objects that hold no data.

use schema {{database}}.raw;

-- SAP CSV: semicolon, decimal comma kept as text (typed in dbt staging).
-- error_on_column_count_mismatch: a new or missing column fails the load (schema drift is loud).
create or replace file format ff_csv_semicolon
    type = csv
    field_delimiter = ';'
    skip_header = 1
    field_optionally_enclosed_by = '"'
    empty_field_as_null = true
    trim_space = false
    error_on_column_count_mismatch = true
    encoding = 'UTF8';

create or replace file format ff_csv_comma
    type = csv
    field_delimiter = ','
    skip_header = 1
    field_optionally_enclosed_by = '"'
    empty_field_as_null = true
    error_on_column_count_mismatch = true
    encoding = 'UTF8';

-- use_logical_type: Parquet DATE/TIMESTAMP arrive as dates, not as day or epoch numbers.
create or replace file format ff_parquet
    type = parquet
    use_logical_type = true
    use_vectorized_scanner = true;

-- One row per file: the JSON documents are objects ({"contracts": [...]}), not arrays;
-- dbt flattens them. strip_outer_array is used for array files (Phase 2).
create or replace file format ff_json
    type = json
    strip_outer_array = false;

create or replace file format ff_json_array
    type = json
    strip_outer_array = true;

-- XML: strip the root element, so each IDOC (suppliers) or month Cube (FX) is one row.
create or replace file format ff_xml
    type = xml
    strip_outer_element = true;

-- No keys: access through the storage integration (Snowflake's app has Storage Blob Data Reader on raw/).
create stage if not exists stg_lake_raw
    url = 'azure://{{lake}}.blob.core.windows.net/raw/'
    storage_integration = si_s2c_lake_{{env}}
    comment = 'raw/ container of the {{env}} lake';
