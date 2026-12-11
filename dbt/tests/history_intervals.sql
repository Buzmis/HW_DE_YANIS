with history as (
    select *, lead(valid_from) over (partition by product_id order by valid_from) as next_from
    from {{ source('ods_history', 'product_history') }}
)
select * from history
where (next_from is not null and valid_to is distinct from next_from)
   or (next_from is null and (not is_current or valid_to is not null))
   or valid_to <= valid_from
