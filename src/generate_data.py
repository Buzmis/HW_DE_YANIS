import csv
import hashlib
import json
from datetime import datetime, timedelta, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
FIELDS = {
    "products": ["product_id", "product_name", "category", "price", "updated_at"],
    "orders": ["order_id", "ordered_at", "status", "updated_at"],
    "order_items": ["order_id", "line_no", "product_id", "quantity", "unit_price", "updated_at"],
}
T1 = "2026-11-01T00:00:00+00:00"
T2 = "2026-11-15T00:00:00+00:00"
T3 = "2026-11-20T00:00:00+00:00"


def product(number, changed=False):
    price = 10000 + number * 137 + (500 if changed else 0)
    return {"product_id": str(number), "product_name": f"Товар {number:03}",
            "category": "аксессуары" if changed else ["дом", "спорт", "электроника"][number % 3],
            "price": f"{price // 100}.{price % 100:02}", "updated_at": T2 if changed or number > 100 else T1}


def order(number, changed=False):
    day = datetime(2026, 11, 2, tzinfo=timezone.utc) + timedelta(days=(number - 1) % 10)
    if number > 300:
        day = datetime(2026, 11, 15, tzinfo=timezone.utc)
    return {"order_id": str(number), "ordered_at": day.isoformat(),
            "status": "cancelled" if changed else "paid",
            "updated_at": T2 if changed or number > 300 else day.isoformat()}


def items(start, stop):
    result = []
    for number in range(start, stop):
        for line in range(1, 4):
            product_id = ((number - 1) * 3 + line - 1) % (110 if number > 300 else 100) + 1
            result.append({"order_id": str(number), "line_no": str(line),
                           "product_id": str(product_id), "quantity": str(1 + (number + line) % 3),
                           "unit_price": product(product_id, number > 300 and product_id <= 20)["price"],
                           "updated_at": order(number)["updated_at"]})
    return result


def write_batch(root, batch_id, sequence, data):
    folder = root / batch_id
    folder.mkdir(parents=True, exist_ok=True)
    manifest = {"batch_id": batch_id, "batch_seq": sequence, "files": {}}
    for table, fields in FIELDS.items():
        path = folder / f"{table}.csv"
        with path.open("w", encoding="utf-8", newline="") as output:
            writer = csv.DictWriter(output, fieldnames=fields, lineterminator="\n")
            writer.writeheader()
            writer.writerows(data[table])
        manifest["files"][path.name] = {"rows": len(data[table]), "sha256": hashlib.sha256(path.read_bytes()).hexdigest()}
    (folder / "manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n")
    return manifest


def generate(root):
    first = {"products": [product(i) for i in range(1, 101)],
             "orders": [order(i) for i in range(1, 301)], "order_items": items(1, 301)}
    second = {"products": [product(i, True) for i in range(1, 21)] + [product(i) for i in range(101, 111)],
              "orders": [order(i, True) for i in range(1, 21)] + [order(i) for i in range(301, 351)],
              "order_items": items(301, 351)}
    bad_product = dict(product(1), price="-10.00", updated_at=T3)
    bad_order = dict(order(351), updated_at=T3)
    bad_item = dict(items(351, 352)[0], quantity="0", updated_at=T3)
    bad = {"products": [bad_product], "orders": [bad_order], "order_items": [bad_item]}
    for batch_id, seq, data in [("batch_001", 1, first), ("batch_002", 2, second), ("batch_bad", 3, bad)]:
        manifest = write_batch(root, batch_id, seq, data)
        print(batch_id, {name: info["rows"] for name, info in manifest["files"].items()})


if __name__ == "__main__":
    generate(ROOT / "sample_data")
