{{ config(materialized='ephemeral') }}

select
    trim(order_id)::bigint as order_id,
    trim(ordered_at)::timestamptz as ordered_at,
    trim(status)::text as status,
    trim(updated_at)::timestamptz as updated_at,
    batch_id
from {{ source('stg', 'orders') }}
where batch_id = '{{ var("batch_id") | replace("'", "''") }}'
