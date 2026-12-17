-- One row per sourcing request. Each RAW row is one API page {"result": [...], "meta": {...}}.
-- Values arrive as text ("787000", "2025-12-08 13:00:00"): typed here with TRY_ casts.
with source as (
    select * from {{ source('raw', 'ariba_requests_json') }}
),

requests as (
    select
        r.value             as request,
        source._file_name   as source_file,
        source._loaded_at   as loaded_at
    from source,
        lateral flatten(input => source.doc:result) as r
)

select
    request:request_id::varchar                                         as request_id,
    request:short_description::varchar                                  as request_description,
    request:category_id::varchar                                        as category_id,
    request:business_unit::varchar                                      as business_unit,
    try_to_number(request:estimated_value::varchar, 18, 2)              as estimated_value,
    request:currency::varchar                                           as currency,
    request:status::varchar                                             as request_status,
    try_to_timestamp_ntz(request:created_at::varchar)                   as created_at,
    try_to_timestamp_ntz(request:updated_at::varchar)                   as updated_at,
    try_to_date(request:sla_due_date::varchar)                          as sla_due_date,
    nullif(request:linked_event_id::varchar, '')                        as sourcing_event_id,
    source_file,
    loaded_at
from requests
qualify row_number() over (
    partition by request:request_id::varchar
    order by try_to_timestamp_ntz(request:updated_at::varchar) desc nulls last, loaded_at desc
) = 1
