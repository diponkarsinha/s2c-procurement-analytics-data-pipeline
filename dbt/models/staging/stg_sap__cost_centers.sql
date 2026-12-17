with source as (
    select * from {{ source('raw', 'sap_cost_centers') }}
)

select
    kostl                             as cost_center_id,
    kokrs                             as controlling_area,
    bukrs                             as company_code,
    cost_center_name,
    business_unit,
    responsible                       as responsible_person,
    try_to_date(valid_from)           as valid_from,
    try_to_date(valid_to)             as valid_to,
    try_to_timestamp_tz(updated_at)   as updated_at,
    _file_name                        as source_file,
    _loaded_at                        as loaded_at
from source
qualify row_number() over (partition by kostl order by try_to_timestamp_tz(updated_at) desc, _loaded_at desc) = 1
