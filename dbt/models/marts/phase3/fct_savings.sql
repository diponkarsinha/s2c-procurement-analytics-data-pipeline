-- One row per savings entry, linked to its sourcing event (category, awarded supplier, award amount).
select
    sv.savings_id::varchar                                              as savings_id,
    sv.sourcing_event_id::varchar                                       as sourcing_event_id,
    ev.category_id::varchar                                             as category_id,
    ev.awarded_supplier_key::varchar                                    as supplier_key,
    sv.savings_date::date                                               as savings_date,
    date_trunc('month', sv.savings_date)::date                          as savings_month,
    sv.baseline_eur::number(18, 2)                                      as baseline_eur,
    sv.negotiated_eur::number(18, 2)                                    as negotiated_eur,
    sv.savings_eur::number(18, 2)                                       as savings_eur,
    coalesce(sv.is_validated, false)::boolean                           as is_validated,
    (abs(sv.baseline_eur - sv.negotiated_eur - sv.savings_eur) > 0.01)::boolean as has_amount_mismatch,
    ev.awarded_amount::number(18, 2)                                    as event_awarded_amount,
    (ev.sourcing_event_id is not null)::boolean                         as is_event_found
from {{ ref('stg_ref__savings') }} as sv
left join {{ ref('fct_sourcing_events') }} as ev on sv.sourcing_event_id = ev.sourcing_event_id
