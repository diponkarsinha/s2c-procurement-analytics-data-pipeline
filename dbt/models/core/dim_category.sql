-- Category tree flattened: every category with its level-1 and level-2 parents.
with c as (
    select * from {{ ref('stg_ref__categories') }}
)

select
    c.category_id,
    c.category_name,
    c.category_level,
    c.material_group,
    c.unspsc_code,
    c.is_active,
    coalesce(p2.category_id, p1.category_id, c.category_id)       as level1_category_id,
    coalesce(p2.category_name, p1.category_name, c.category_name) as level1_category_name,
    case c.category_level when 3 then p1.category_id when 2 then c.category_id end     as level2_category_id,
    case c.category_level when 3 then p1.category_name when 2 then c.category_name end as level2_category_name
from c
left join c as p1 on c.parent_category_id = p1.category_id
left join c as p2 on p1.parent_category_id = p2.category_id

union all

-- Unknown member: PO lines whose material group has no category (rule POI_CATEGORY_MAPPED).
select 'UNMAPPED', 'Unmapped', 3, null, null, true, 'UNMAPPED', 'Unmapped', 'UNMAPPED', 'Unmapped'
