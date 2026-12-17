-- One row per contract approval step, with the time since the previous step.
select
    a.approval_id::varchar                                              as approval_id,
    a.contract_id::varchar                                              as contract_id,
    a.approval_step::number(10, 0)                                      as approval_step,
    a.approver_id::varchar                                              as approver_id,
    a.approver_title::varchar                                           as approver_title,
    a.decision::varchar                                                 as decision,
    a.decided_at::timestamp_tz                                          as decided_at,
    datediff('hour',
        lag(a.decided_at) over (partition by a.contract_id order by a.approval_step),
        a.decided_at)::number(10, 0)                                    as hours_since_previous_step,
    (a.approval_step = max(a.approval_step) over (partition by a.contract_id))::boolean as is_final_step
from {{ ref('stg_ariba__approvals') }} as a
