-- RAW tables: everything as text or VARIANT, plus lineage columns.
-- Types are applied in dbt staging, so a changed type never breaks the load; a changed
-- column count does (file formats above), which is the contract check at load time.

use schema {{database}}.raw;

create table if not exists sap_po_items (
    ebeln varchar, ebelp varchar, bukrs varchar, lifnr varchar, bedat varchar, matkl varchar,
    txz01 varchar, menge varchar, meins varchar, netpr varchar, peinh varchar, netwr varchar,
    waers varchar, kostl varchar, konnr varchar, loekz varchar, aedat varchar,
    _file_name varchar, _file_row number, _loaded_at timestamp_ltz
);

create table if not exists sap_cost_centers (
    kostl varchar, kokrs varchar, bukrs varchar, cost_center_name varchar, business_unit varchar,
    responsible varchar, valid_from varchar, valid_to varchar, updated_at varchar,
    _file_name varchar, _file_row number, _loaded_at timestamp_ltz
);

create table if not exists ref_categories (
    category_id varchar, category_name varchar, parent_category_id varchar, level varchar,
    unspsc_code varchar, sap_material_group varchar, is_active varchar, valid_from varchar,
    valid_to varchar, updated_at varchar,
    _file_name varchar, _file_row number, _loaded_at timestamp_ltz
);

-- Parquet: loaded by column name; columns as text.
create table if not exists sap_invoices (
    belnr varchar, gjahr varchar, buzei varchar, bldat varchar, budat varchar, cpudt varchar,
    lifnr varchar, ebeln varchar, ebelp varchar, menge varchar, wrbtr varchar, waers varchar,
    shkzg varchar, xblnr varchar, stblg varchar,
    _file_name varchar, _file_row number, _loaded_at timestamp_ltz
);

create table if not exists sql_goods_receipts (
    mblnr varchar, mjahr varchar, zeile varchar, ebeln varchar, ebelp varchar, lifnr varchar,
    bukrs varchar, bwart varchar, budat varchar, menge varchar, meins varchar, source_file varchar,
    updated_at varchar, _adf_run_id varchar,
    _file_name varchar, _file_row number, _loaded_at timestamp_ltz
);

-- Semi-structured: one VARIANT per document or element.
create table if not exists sap_suppliers_xml (
    doc variant, _file_name varchar, _file_row number, _loaded_at timestamp_ltz
);

create table if not exists sap_fx_rates_xml (
    doc variant, _file_name varchar, _file_row number, _loaded_at timestamp_ltz
);

create table if not exists ariba_contracts_json (
    doc variant, _file_name varchar, _file_row number, _loaded_at timestamp_ltz
);
