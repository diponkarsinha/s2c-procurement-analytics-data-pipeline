-- Contracts that break an error rule: kept here with the rule and a readable reason, out of DIM_CONTRACT.
select
    contract_id,
    dq_error_rule                                   as rule_id,
    case dq_error_rule
        when 'ARC_DATES_ORDER' then 'Term ends ' || to_char(end_date, 'YYYY-MM-DD') || ' before it starts ' || to_char(start_date, 'YYYY-MM-DD')
        when 'ARC_CATEGORY_EXISTS' then 'Category ' || coalesce(category_id, 'empty') || ' not in the category taxonomy'
    end                                             as reason,
    source_file,
    loaded_at,
    current_timestamp()                             as quarantined_at
from {{ ref('int_contracts__checked') }}
where dq_error_rule is not null
