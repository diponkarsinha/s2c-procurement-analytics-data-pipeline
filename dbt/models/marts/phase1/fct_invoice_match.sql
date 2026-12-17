-- Three-way match per invoiced PO line: PO value vs invoiced amount vs received quantity.
with invoices as (
    select
        po_line_key,
        count(*)                                   as invoice_lines,
        sum(amount)                                as invoiced_amount,
        sum(iff(is_credit_note, 0, quantity))      as invoiced_quantity,
        min(currency)                              as invoice_currency,  -- deterministic, unlike any_value
        boolor_agg(is_reversed)                    as has_reversal,
        min(posting_date)                          as first_posting_date
    from {{ ref('stg_sap__invoices') }}
    where po_line_key is not null
    group by po_line_key
),

receipts as (
    select po_line_key, sum(quantity) as received_quantity, max(posting_date) as last_receipt_date
    from {{ ref('stg_sql__goods_receipts') }}
    group by po_line_key
)

select
    i.po_line_key,
    s.company_code,
    s.supplier_key,
    date_trunc('month', i.first_posting_date)::date          as invoice_month,
    i.invoice_lines,
    i.invoiced_amount,
    i.invoiced_quantity,
    s.net_value                                               as po_value,
    s.quantity                                                as po_quantity,
    r.received_quantity,
    case
        when s.po_line_key is null then 'PO_NOT_FOUND'
        when i.has_reversal then 'REVERSED'
        when i.invoice_currency <> s.currency then 'CURRENCY_MISMATCH'
        when abs(i.invoiced_amount - s.net_value) > {{ var('invoice_match_tolerance') }} * abs(s.net_value)
            then 'AMOUNT_MISMATCH'
        when r.received_quantity is null then 'NOT_RECEIVED'
        when i.invoiced_quantity > r.received_quantity then 'QTY_OVER_RECEIPT'
        else 'MATCHED'
    end                                                       as match_status
from invoices as i
left join {{ ref('fct_spend') }} as s on i.po_line_key = s.po_line_key
left join receipts as r on i.po_line_key = r.po_line_key
