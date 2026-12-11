{{ config(materialized='ephemeral') }}

select
    trim(product_id)::bigint as product_id,
    trim(product_name)::text as product_name,
    trim(category)::text as category,
    trim(price)::numeric(12,2) as price,
    trim(updated_at)::timestamptz as updated_at,
    batch_id
from {{ source('stg', 'products') }}
where batch_id = '{{ var("batch_id") | replace("'", "''") }}'
