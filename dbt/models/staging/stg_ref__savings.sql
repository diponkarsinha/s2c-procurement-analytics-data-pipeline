-- One row per savings entry from the tracker (already typed by convert_excel; cast again here
-- because RAW keeps text). A savings id that appears twice keeps its last row in the sheet.
with source as (
    select * from {{ source('raw', 'ref_savings') }}
)

select
    savings_id,
    sourcing_event_id,
    category_name,
    supplier_name,
    try_to_number(baseline_eur, 18, 2)                      as baseline_eur,
    try_to_number(negotiated_eur, 18, 2)                    as negotiated_eur,
    try_to_number(savings_eur, 18, 2)                       as savings_eur,
    try_to_date(savings_date)                               as savings_date,
    try_to_boolean(is_validated)                            as is_validated,
    owner_name,
    comments,
    count(*) over (partition by savings_id) > 1             as is_duplicate_id,
    try_to_number(source_row)                               as source_row,
    _file_name                                              as source_file,
    _loaded_at                                              as loaded_at
from source
qualify row_number() over (partition by savings_id order by _loaded_at desc, try_to_number(source_row) desc) = 1
