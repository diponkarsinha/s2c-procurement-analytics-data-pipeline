-- One row per PO line, latest version wins (a line can be re-delivered after a change).
with source as (
    select * from {{ source('raw', 'sap_po_items') }}
),

typed as (
    select
        ebeln || '-' || ebelp                        as po_line_key,
        ebeln                                        as po_number,
        ebelp                                        as po_line,
        bukrs                                        as company_code,
        lifnr                                        as supplier_id,
        try_to_date(bedat, 'YYYYMMDD')               as order_date,
        matkl                                        as material_group,
        txz01                                        as line_text,
        {{ sap_decimal('menge', 3) }}                as quantity,
        meins                                        as unit,
        {{ sap_decimal('netpr', 2) }}                as net_price,
        try_to_number(peinh)                         as price_unit,
        {{ sap_decimal('netwr', 2) }}                as net_value,
        waers                                        as currency,
        nullif(trim(kostl), '')                      as cost_center_id,
        nullif(trim(konnr), '')                      as contract_id,
        coalesce(trim(loekz) = 'L', false)           as is_deleted,
        try_to_date(aedat, 'YYYYMMDD')               as changed_date,
        _file_name                                   as source_file,
        _loaded_at                                   as loaded_at
    from source
)

select * from typed
qualify row_number() over (
    partition by po_line_key
    order by changed_date desc, loaded_at desc, source_file desc
) = 1
