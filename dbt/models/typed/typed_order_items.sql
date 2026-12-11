{{ config(materialized='ephemeral') }}

select
    trim(order_id)::bigint as order_id,
    trim(line_no)::integer as line_no,
    trim(product_id)::bigint as product_id,
    trim(quantity)::integer as quantity,
    trim(unit_price)::numeric(12,2) as unit_price,
    trim(updated_at)::timestamptz as updated_at,
    batch_id
from {{ source('stg', 'order_items') }}
where batch_id = '{{ var("batch_id") | replace("'", "''") }}'
