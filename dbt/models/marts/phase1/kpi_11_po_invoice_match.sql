-- KPI 11: share of invoiced PO lines that pass the three-way match (PO, goods receipt, invoice).
select
    invoice_month,
    company_code,
    count(*)                                         as invoiced_po_lines,
    count_if(match_status = 'MATCHED')               as matched_lines,
    div0(count_if(match_status = 'MATCHED'), count(*)) as match_rate_pct,
    count_if(match_status = 'AMOUNT_MISMATCH')       as amount_mismatch_lines,
    count_if(match_status = 'QTY_OVER_RECEIPT')      as qty_over_receipt_lines,
    count_if(match_status = 'NOT_RECEIVED')          as not_received_lines
from {{ ref('fct_invoice_match') }}
where company_code is not null
group by invoice_month, company_code
