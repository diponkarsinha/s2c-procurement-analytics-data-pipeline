-- One row per contract approval step. The approver's e-mail is PII and is not carried forward.
with source as (
    select * from {{ source('raw', 'ariba_contract_approvals') }}
)

select
    approval_id,
    contract_id,
    try_to_number(step)                     as approval_step,
    approver_id,
    approver_title,
    decision,
    try_to_timestamp_tz(decided_at)         as decided_at,
    _file_name                              as source_file,
    _loaded_at                              as loaded_at
from source
qualify row_number() over (partition by approval_id order by try_to_timestamp_tz(decided_at) desc, _loaded_at desc) = 1
