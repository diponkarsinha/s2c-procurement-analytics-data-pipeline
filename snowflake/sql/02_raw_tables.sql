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

-- Phase 2: Ariba sourcing. Events arrive as one document per file ({"records": [...]}) with nested bids;
-- request pages are the API's pages ({"result": [...], "meta": {...}}), one row per page.
create table if not exists ariba_sourcing_events_json (
    doc variant, _file_name varchar, _file_row number, _loaded_at timestamp_ltz
);

create table if not exists ariba_requests_json (
    doc variant, _file_name varchar, _file_row number, _loaded_at timestamp_ltz
);

create table if not exists ariba_contract_approvals (
    approval_id varchar, contract_id varchar, step varchar, approver_id varchar, approver_name varchar,
    approver_email varchar, approver_manager_id varchar, approver_title varchar, decision varchar,
    decided_at varchar,
    _file_name varchar, _file_row number, _loaded_at timestamp_ltz
);

-- Phase 3: weekly ESG and risk scores (one document per file) and the savings tracker,
-- converted from Excel to typed Parquet by the Airflow task convert_excel.
create table if not exists risk_esg_json (
    doc variant, _file_name varchar, _file_row number, _loaded_at timestamp_ltz
);

create table if not exists ref_savings (
    savings_id varchar, sourcing_event_id varchar, category_name varchar, supplier_name varchar,
    baseline_eur varchar, negotiated_eur varchar, savings_eur varchar, savings_date varchar,
    is_validated varchar, owner_name varchar, comments varchar, source_file varchar, source_row varchar,
    _file_name varchar, _file_row number, _loaded_at timestamp_ltz
);
