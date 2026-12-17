-- One row per sourcing request, followed through: request → sourcing event → contract → first PO on that contract.
with events as (
    select sourcing_event_id, awarded_at from {{ ref('stg_ariba__sourcing_events') }}
),

contracts as (
    select sourcing_event_id, min(contract_id) as contract_id
    from {{ ref('stg_ariba__contracts') }}
    where sourcing_event_id is not null
    group by sourcing_event_id
),

first_po as (
    select contract_id, min(order_date) as first_po_date
    from {{ ref('fct_spend') }}
    where contract_id is not null and not is_deleted
    group by contract_id
)

select
    r.request_id::varchar                                               as request_id,
    r.request_description::varchar                                      as request_description,
    r.category_id::varchar                                              as category_id,
    r.business_unit::varchar                                            as business_unit,
    r.request_status::varchar                                           as request_status,
    r.estimated_value::number(18, 2)                                    as estimated_value,
    r.currency::varchar                                                 as currency,
    r.created_at::timestamp_ntz                                         as created_at,
    date_trunc('month', r.created_at)::date                             as request_month,
    r.sla_due_date::date                                                as sla_due_date,
    r.sourcing_event_id::varchar                                        as sourcing_event_id,
    c.contract_id::varchar                                              as contract_id,
    e.awarded_at::timestamp_tz                                          as awarded_at,
    p.first_po_date::date                                               as first_po_date,
    datediff('day', r.created_at, e.awarded_at)::number(10, 0)          as request_to_award_days,
    datediff('day', r.created_at, p.first_po_date)::number(10, 0)       as request_to_po_days,
    iff(e.awarded_at is null, null, e.awarded_at::date <= r.sla_due_date)::boolean as is_awarded_within_sla
from {{ ref('stg_ariba__requests') }} as r
left join events as e on r.sourcing_event_id = e.sourcing_event_id
left join contracts as c on r.sourcing_event_id = c.sourcing_event_id
left join first_po as p on c.contract_id = p.contract_id
