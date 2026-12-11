import sys
from pathlib import Path

root = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(root / "src"))

from generate_data import product, order, items, write_batch

date = "2026-11-20T00:00:00+00:00"

#тут я создаю новый товар
new_product = dict(product(111), updated_at=date)

#тут я создаю новый оплаченный заказ
new_order = dict(
    order(351),
    ordered_at=date,
    updated_at=date
)

#тут я отменяю существующий заказ
cancelled_order = dict(
    order(21),
    status="cancelled",
    updated_at=date
)

#тут я добавляю позицию нового заказа
new_item = {
    "order_id": "351",
    "line_no": "1",
    "product_id": "111",
    "quantity": "3",
    "unit_price": new_product["price"],
    "updated_at": date
}

#тут я увеличиваю количество товара в старом заказе
changed_item = dict(
    items(301, 302)[0],
    quantity="5",
    updated_at=date
)

data = {
    "products": [new_product],
    "orders": [new_order, cancelled_order],
    "order_items": [new_item, changed_item]
}

manifest = write_batch(
    root / "sample_data",
    "batch_003",
    3,
    data
)

print("пакет batch_003 создан")

for name, info in manifest["files"].items():
    print(name, info["rows"])
