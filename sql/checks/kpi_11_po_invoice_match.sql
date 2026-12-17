-- Check KPI 11 PO-to-invoice match: recompute it from STAGING by a separate route and compare
-- with MART_PHASE1.KPI_11_PO_INVOICE_MATCH. One row per invoice month x company code; status OK or DIFF.
-- Separate route: PO lines, invoices and goods receipts read from staging here (dbt reads FCT_SPEND).
-- Three-way match: same currency, amount within 2 % of PO value, invoiced qty <= received qty,
-- reversed documents never MATCHED. Definition: docs/kpi_definitions.md.
with po as (
    select p.*, date_trunc('month', p.order_date)::date as order_month
    from staging.stg_sap__po_items as p
),

priced as (
    select po.*, fx.rate
    from po
    asof join staging.stg_sap__fx_rates as fx
        match_condition (po.order_month >= fx.rate_month)
        on po.currency = fx.currency
),

-- PO lines that reach FCT_SPEND: error rules removed. Deleted lines stay (they can be invoiced).
po_lines as (
    select po_line_key, company_code, currency, net_value
    from priced
    where supplier_id in (select supplier_id from staging.stg_sap__suppliers)
      and quantity > 0
      and net_value is not null
      and (currency = 'EUR' or nullif(rate, 0) is not null)
),

invoices as (
    select
        po_line_key,
        sum(amount)                                as invoiced_amount,
        sum(iff(is_credit_note, 0, quantity))      as invoiced_quantity,
        min(currency)                              as invoice_currency,
        boolor_agg(is_reversed)                    as has_reversal,
        date_trunc('month', min(posting_date))::date as invoice_month
    from staging.stg_sap__invoices
    where po_line_key is not null
    group by po_line_key
),

receipts as (
    select po_line_key, sum(quantity) as received_quantity
    from staging.stg_sql__goods_receipts
    group by po_line_key
),

matched as (
    select
        i.invoice_month,
        p.company_code,
        not i.has_reversal
        and i.invoice_currency = p.currency
        and abs(i.invoiced_amount - p.net_value) <= 0.02 * abs(p.net_value)
        and r.received_quantity is not null
        and i.invoiced_quantity <= r.received_quantity          as is_matched
    from invoices as i
    inner join po_lines as p on i.po_line_key = p.po_line_key
    left join receipts as r on i.po_line_key = r.po_line_key
),

expected as (
    select
        invoice_month,
        company_code,
        count(*)                       as invoiced_po_lines,
        count_if(is_matched)           as matched_lines
    from matched
    group by invoice_month, company_code
)

select
    coalesce(e.invoice_month, m.invoice_month)          as invoice_month,
    coalesce(e.company_code, m.company_code)            as company_code,
    e.invoiced_po_lines                                 as check_invoiced_po_lines,
    m.invoiced_po_lines                                 as mart_invoiced_po_lines,
    e.matched_lines                                     as check_matched_lines,
    m.matched_lines                                     as mart_matched_lines,
    div0(e.matched_lines, e.invoiced_po_lines)          as check_pct,
    m.match_rate_pct                                    as mart_pct,
    iff(
        e.invoice_month is not null and m.invoice_month is not null
        and e.invoiced_po_lines = m.invoiced_po_lines
        and e.matched_lines = m.matched_lines,
        'OK', 'DIFF'
    )                                                   as status
from expected as e
full outer join mart_phase1.kpi_11_po_invoice_match as m
    on e.invoice_month = m.invoice_month and e.company_code = m.company_code
order by invoice_month, company_code
