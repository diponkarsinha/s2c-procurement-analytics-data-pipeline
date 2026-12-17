-- Agreed unit price per contract and material group (from the contract line items).
select
    c.contract_id,
    li.value:materialGroup::varchar        as material_group,
    li.value:lineNo::number                as contract_line,
    li.value:unitPrice::number(18, 4)      as contract_unit_price,
    li.value:uom::varchar                  as unit,
    c.currency
from {{ ref('stg_ariba__contracts') }} c,
    lateral flatten(input => c.line_items) li
qualify row_number() over (partition by c.contract_id, material_group order by contract_line) = 1
