-- Check KPI 08 request-to-PO: follow request → event → contract → first PO from RAW request pages,
-- STAGING contracts and STAGING PO lines (dbt goes through FCT_REQUESTS and FCT_SPEND).
-- One row per request month x category; status OK or DIFF.
with req as (
    select r.value as rq, s._loaded_at
    from raw.ariba_requests_json as s, lateral flatten(input => s.doc:result) as r
    qualify row_number() over (
        partition by r.value:request_id::varchar
        order by try_to_timestamp_ntz(r.value:updated_at::varchar) desc nulls last, s._loaded_at desc
    ) = 1
),

contract_for_event as (
    select sourcing_event_id, min(contract_id) as contract_id
    from staging.stg_ariba__contracts
    where sourcing_event_id is not null
    group by 1
),

-- PO lines that reach FCT_SPEND: error rules removed (quarantine), deleted lines left out
first_po as (
    select contract_id, min(order_date) as first_po_date
    from staging.stg_sap__po_items
    where contract_id is not null and not is_deleted and quantity > 0
      and supplier_id in (select supplier_id from staging.stg_sap__suppliers)
    group by 1
),

expected as (
    select
        date_trunc('month', try_to_timestamp_ntz(req.rq:created_at::varchar))::date    as request_month,
        req.rq:category_id::varchar                                                    as category_id,
        count(*)                                                                       as requests,
        count(p.first_po_date)                                                         as with_po,
        avg(datediff('day', try_to_timestamp_ntz(req.rq:created_at::varchar), p.first_po_date)) as avg_days
    from req
    left join contract_for_event as c on c.sourcing_event_id = nullif(req.rq:linked_event_id::varchar, '')
    left join first_po as p on p.contract_id = c.contract_id
    group by 1, 2
)

select
    coalesce(e.request_month, m.request_month)   as request_month,
    coalesce(e.category_id, m.category_id)       as category_id,
    e.requests                                   as check_requests,
    m.requests                                   as mart_requests,
    e.with_po                                    as check_with_po,
    m.requests_with_po                           as mart_with_po,
    e.avg_days                                   as check_avg_days,
    m.avg_request_to_po_days                     as mart_avg_days,
    iff(e.requests = m.requests and e.with_po = m.requests_with_po
        and equal_null(round(e.avg_days, 1), m.avg_request_to_po_days), 'OK', 'DIFF') as status
from expected as e
full outer join mart_phase2.kpi_08_request_to_po as m
    on e.request_month = m.request_month and equal_null(e.category_id, m.category_id)
order by 1, 2
