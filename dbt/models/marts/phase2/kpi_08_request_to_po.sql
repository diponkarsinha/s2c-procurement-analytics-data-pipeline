-- KPI 08: request-to-PO cycle time, days from request creation to the first PO on the resulting contract.
select
    request_month,
    category_id,
    count(*)::number(10, 0)                         as requests,
    count(first_po_date)::number(10, 0)             as requests_with_po,
    avg(request_to_po_days)::number(10, 1)          as avg_request_to_po_days,
    median(request_to_po_days)::number(10, 1)       as median_request_to_po_days
from {{ ref('fct_requests') }}
group by request_month, category_id
