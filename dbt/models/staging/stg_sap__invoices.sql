-- Credit notes (SHKZG = H) become negative amounts (rule INV_CREDIT_NOTE_SIGN).
with source as (
    select * from {{ source('raw', 'sap_invoices') }}
),

typed as (
    select
        belnr || '-' || gjahr || '-' || lpad(buzei, 3, '0')       as invoice_line_key,
        belnr                                                       as invoice_number,
        try_to_number(gjahr)                                        as fiscal_year,
        try_to_number(buzei)                                        as invoice_line,
        try_to_date(bldat)                                          as document_date,
        try_to_date(budat)                                          as posting_date,
        lifnr                                                       as supplier_id,
        nullif(ebeln, '')                                           as po_number,
        nullif(ebelp, '')                                           as po_line,
        iff(nullif(ebeln, '') is null, null, ebeln || '-' || ebelp) as po_line_key,
        try_to_decimal(menge, 18, 3)                                as quantity,
        iff(shkzg = 'H', -1, 1) * try_to_decimal(wrbtr, 18, 2)      as amount,
        waers                                                       as currency,
        shkzg = 'H'                                                 as is_credit_note,
        nullif(xblnr, '')                                           as supplier_reference,
        nullif(stblg, '')                                           as reversal_document,
        nullif(stblg, '') is not null                               as is_reversed,
        _file_name                                                  as source_file,
        _loaded_at                                                  as loaded_at
    from source
)

select * from typed
qualify row_number() over (partition by invoice_line_key order by loaded_at desc, source_file desc) = 1
