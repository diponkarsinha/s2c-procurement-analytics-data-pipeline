-- Goods receipts copied by watermark; the same row can arrive again after a change: latest updated_at wins.
with source as (
    select * from {{ source('raw', 'sql_goods_receipts') }}
)

select
    mblnr || '-' || mjahr || '-' || zeile   as receipt_line_key,
    mblnr                                   as material_document,
    try_to_number(mjahr)                    as document_year,
    try_to_number(zeile)                    as document_line,
    ebeln || '-' || ebelp                   as po_line_key,
    lifnr                                   as supplier_id,
    bukrs                                   as company_code,
    bwart                                   as movement_type,
    try_to_date(budat)                      as posting_date,
    try_to_decimal(menge, 18, 3)            as quantity,
    meins                                   as unit,
    try_to_timestamp_ntz(updated_at)        as source_updated_at,
    _file_name                              as source_file,
    _loaded_at                              as loaded_at
from source
qualify row_number() over (partition by receipt_line_key order by try_to_timestamp_ntz(updated_at) desc, _loaded_at desc) = 1
