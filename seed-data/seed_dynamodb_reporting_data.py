#!/usr/bin/env python3
"""
Seed sample e-commerce reporting data into Terraform-created DynamoDB tables.

Table naming convention:
  <environment>-reporting-customers
  <environment>-reporting-products
  ...
"""

from __future__ import annotations

import argparse
import random
import sys
import uuid
from datetime import datetime, timedelta, timezone
from decimal import Decimal
from typing import Any

import boto3
from botocore.exceptions import ClientError

SEGMENTS = ["consumer", "small_business", "enterprise", "vip"]
CATEGORIES = ["electronics", "apparel", "home", "sports", "beauty"]
BRANDS = ["Acme", "Northline", "BrightPath", "UrbanCraft", "Summit"]
ORDER_STATUSES = ["placed", "processing", "shipped", "delivered", "cancelled"]
SALES_CHANNELS = ["web", "mobile", "marketplace", "store"]
PAYMENT_METHODS = ["credit_card", "debit_card", "paypal", "gift_card"]
PAYMENT_STATUSES = ["succeeded", "failed", "refunded", "pending"]
PROCESSORS = ["stripe", "adyen", "square"]
EVENT_TYPES = ["restock", "sale", "adjustment", "return"]
WAREHOUSES = ["east-1", "west-1", "central-1"]
STATES = ["CA", "NY", "TX", "FL", "WA", "IL", "CO", "GA"]
CITIES = {
    "CA": ["San Francisco", "Los Angeles", "San Diego"],
    "NY": ["New York", "Buffalo", "Rochester"],
    "TX": ["Austin", "Dallas", "Houston"],
    "FL": ["Miami", "Orlando", "Tampa"],
    "WA": ["Seattle", "Spokane"],
    "IL": ["Chicago", "Springfield"],
    "CO": ["Denver", "Boulder"],
    "GA": ["Atlanta", "Savannah"],
}


def table_names(environment: str) -> dict[str, str]:
    prefix = f"{environment}-reporting"
    return {
        "customers": f"{prefix}-customers",
        "products": f"{prefix}-products",
        "orders": f"{prefix}-orders",
        "order_items": f"{prefix}-order-items",
        "payments": f"{prefix}-payments",
        "inventory_events": f"{prefix}-inventory-events",
    }


def money(value: float) -> Decimal:
    return Decimal(str(round(value, 2)))


def verify_tables(dynamodb_client: Any, names: dict[str, str]) -> None:
    missing = []
    for logical_name, physical_name in names.items():
        try:
            dynamodb_client.describe_table(TableName=physical_name)
        except ClientError as exc:
            if exc.response["Error"]["Code"] == "ResourceNotFoundException":
                missing.append((logical_name, physical_name))
            else:
                raise
    if missing:
        details = ", ".join(f"{logical} ({physical})" for logical, physical in missing)
        raise SystemExit(
            f"One or more DynamoDB tables do not exist: {details}. "
            "Deploy Terraform with create_sample_tables=true first."
        )


def batch_write(table: Any, items: list[dict[str, Any]], dry_run: bool) -> int:
    if dry_run:
        return len(items)
    with table.batch_writer() as writer:
        for item in items:
            writer.put_item(Item=item)
    return len(items)


def generate_customers(count: int) -> list[dict[str, Any]]:
    customers = []
    for _ in range(count):
        state = random.choice(STATES)
        customers.append(
            {
                "customer_id": str(uuid.uuid4()),
                "first_name": random.choice(["Alex", "Jordan", "Taylor", "Casey", "Riley", "Morgan"]),
                "last_name": random.choice(["Smith", "Johnson", "Lee", "Garcia", "Brown", "Davis"]),
                "email": f"user{random.randint(1000, 999999)}@example.com",
                "phone": f"+1-555-{random.randint(100, 999)}-{random.randint(1000, 9999)}",
                "city": random.choice(CITIES[state]),
                "state": state,
                "country": "US",
                "customer_segment": random.choice(SEGMENTS),
                "signup_date": (datetime.now(timezone.utc) - timedelta(days=random.randint(1, 900))).date().isoformat(),
                "marketing_opt_in": random.choice([True, False]),
            }
        )
    return customers


def generate_products(count: int) -> list[dict[str, Any]]:
    products = []
    for i in range(count):
        unit_price = round(random.uniform(5, 500), 2)
        cost = round(unit_price * random.uniform(0.35, 0.75), 2)
        products.append(
            {
                "product_id": f"prod-{i + 1:04d}",
                "product_name": f"{random.choice(BRANDS)} {random.choice(CATEGORIES).title()} {i + 1}",
                "category": random.choice(CATEGORIES),
                "brand": random.choice(BRANDS),
                "unit_price": money(unit_price),
                "cost": money(cost),
                "active": random.choice([True, False]),
            }
        )
    return products


def generate_orders(customers: list[dict[str, Any]], products: list[dict[str, Any]], count: int) -> tuple[list[dict], list[dict], list[dict], list[dict]]:
    orders: list[dict[str, Any]] = []
    order_items: list[dict[str, Any]] = []
    payments: list[dict[str, Any]] = []
    inventory_events: list[dict[str, Any]] = []

    for _ in range(count):
        customer = random.choice(customers)
        order_id = str(uuid.uuid4())
        order_dt = datetime.now(timezone.utc) - timedelta(days=random.randint(0, 120))
        order_date = order_dt.date().isoformat()

        line_count = random.randint(1, 4)
        subtotal = Decimal("0")
        selected_products = random.sample(products, k=min(line_count, len(products)))

        for idx, product in enumerate(selected_products, start=1):
            quantity = random.randint(1, 3)
            unit_price = product["unit_price"]
            line_total = money(float(unit_price) * quantity)
            subtotal += line_total
            order_items.append(
                {
                    "order_id": order_id,
                    "line_item_id": f"line-{idx:03d}",
                    "product_id": product["product_id"],
                    "product_name": product["product_name"],
                    "category": product["category"],
                    "quantity": quantity,
                    "unit_price": unit_price,
                    "line_total": line_total,
                }
            )
            inventory_events.append(
                {
                    "product_id": product["product_id"],
                    "event_timestamp": order_dt.isoformat(),
                    "event_type": "sale",
                    "quantity_change": -quantity,
                    "warehouse": random.choice(WAREHOUSES),
                    "reason": "order_fulfillment",
                }
            )

        tax = money(float(subtotal) * 0.08)
        shipping_fee = money(random.uniform(0, 15))
        discount_amount = money(random.uniform(0, 25) if random.random() < 0.2 else 0)
        order_total = money(float(subtotal) + float(tax) + float(shipping_fee) - float(discount_amount))
        status = random.choices(ORDER_STATUSES, weights=[10, 15, 20, 45, 10], k=1)[0]

        orders.append(
            {
                "order_id": order_id,
                "customer_id": customer["customer_id"],
                "order_date": order_date,
                "order_timestamp": order_dt.isoformat(),
                "order_status": status,
                "sales_channel": random.choice(SALES_CHANNELS),
                "shipping_city": customer["city"],
                "shipping_state": customer["state"],
                "subtotal": subtotal,
                "tax": tax,
                "shipping_fee": shipping_fee,
                "discount_amount": discount_amount,
                "order_total": order_total,
            }
        )

        payment_status = "failed" if status == "cancelled" and random.random() < 0.5 else random.choices(
            PAYMENT_STATUSES, weights=[85, 5, 5, 5], k=1
        )[0]
        payments.append(
            {
                "payment_id": str(uuid.uuid4()),
                "order_id": order_id,
                "payment_date": order_date,
                "payment_method": random.choice(PAYMENT_METHODS),
                "payment_status": payment_status,
                "amount": order_total,
                "processor": random.choice(PROCESSORS),
            }
        )

    return orders, order_items, payments, inventory_events


def generate_inventory_events(products: list[dict[str, Any]], events_per_product: int) -> list[dict[str, Any]]:
    events: list[dict[str, Any]] = []
    for product in products:
        for _ in range(events_per_product):
            event_dt = datetime.now(timezone.utc) - timedelta(days=random.randint(0, 90))
            event_type = random.choice(EVENT_TYPES)
            qty = random.randint(5, 50)
            if event_type in {"sale", "return"}:
                qty = -qty if event_type == "sale" else qty
            events.append(
                {
                    "product_id": product["product_id"],
                    "event_timestamp": event_dt.isoformat(),
                    "event_type": event_type,
                    "quantity_change": qty,
                    "warehouse": random.choice(WAREHOUSES),
                    "reason": f"{event_type}_event",
                }
            )
    return events


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Seed DynamoDB reporting sample data")
    parser.add_argument("--profile", default=None, help="AWS profile name")
    parser.add_argument("--region", default=None, help="AWS region")
    parser.add_argument("--environment", default="dev", help="Environment prefix used in table names")
    parser.add_argument("--customers-count", type=int, default=100)
    parser.add_argument("--products-count", type=int, default=50)
    parser.add_argument("--orders-count", type=int, default=500)
    parser.add_argument("--inventory-events-per-product", type=int, default=5)
    parser.add_argument("--dry-run", action="store_true", help="Generate data without writing to DynamoDB")
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    session_kwargs: dict[str, Any] = {}
    if args.profile:
        session_kwargs["profile_name"] = args.profile
    if args.region:
        session_kwargs["region_name"] = args.region

    session = boto3.Session(**session_kwargs)
    dynamodb = session.resource("dynamodb")
    dynamodb_client = session.client("dynamodb")

    names = table_names(args.environment)
    if not args.dry_run:
        verify_tables(dynamodb_client, names)

    customers = generate_customers(args.customers_count)
    products = generate_products(args.products_count)
    orders, order_items, payments, sale_inventory_events = generate_orders(customers, products, args.orders_count)
    restock_events = generate_inventory_events(products, args.inventory_events_per_product)
    inventory_events = sale_inventory_events + restock_events

    summary = {
        "customers": batch_write(dynamodb.Table(names["customers"]), customers, args.dry_run),
        "products": batch_write(dynamodb.Table(names["products"]), products, args.dry_run),
        "orders": batch_write(dynamodb.Table(names["orders"]), orders, args.dry_run),
        "order_items": batch_write(dynamodb.Table(names["order_items"]), order_items, args.dry_run),
        "payments": batch_write(dynamodb.Table(names["payments"]), payments, args.dry_run),
        "inventory_events": batch_write(dynamodb.Table(names["inventory_events"]), inventory_events, args.dry_run),
    }

    mode = "DRY RUN" if args.dry_run else "WRITE"
    print(f"Seed complete ({mode})")
    for table, count in summary.items():
        print(f"  {table}: {count} records")


if __name__ == "__main__":
    try:
        main()
    except ClientError as exc:
        print(f"AWS error: {exc}", file=sys.stderr)
        sys.exit(1)
