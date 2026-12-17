with source as (
    select * from {{ source('raw', 'ref_categories') }}
)

select
    category_id,
    category_name,
    nullif(parent_category_id, '')    as parent_category_id,
    try_to_number(level)              as category_level,
    nullif(unspsc_code, '')           as unspsc_code,
    nullif(sap_material_group, '')    as material_group,
    is_active = 'Y'                   as is_active,
    try_to_date(valid_from)           as valid_from,
    try_to_date(valid_to)             as valid_to,
    try_to_timestamp_tz(updated_at)   as updated_at,
    _file_name                        as source_file,
    _loaded_at                        as loaded_at
from source
qualify row_number() over (partition by category_id order by try_to_timestamp_tz(updated_at) desc, _loaded_at desc) = 1
