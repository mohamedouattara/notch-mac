"""Deterministic questions about edge cases, with executable answer keys."""

import datetime as dt
import io
import sqlite3
from contextlib import closing, redirect_stdout
from decimal import Decimal, ROUND_HALF_UP


def billing(rng):
    quantity = rng.randint(17, 67)
    unit_cents = rng.randint(139, 1999)
    discount = rng.choice([7, 13, 17])
    tax = rng.choice([8, 19, 21])
    shipping = rng.randint(399, 999)
    refund = rng.randint(2, 8)

    def cents(value):
        return int(value.quantize(Decimal(1), rounding=ROUND_HALF_UP))

    discounted = Decimal(unit_cents * (100 - discount)) / 100
    subtotal = cents(discounted * quantity)
    billed = subtotal + cents(Decimal(subtotal * tax) / 100) + shipping
    refund_subtotal = refund * cents(discounted)
    net = billed - refund_subtotal - cents(Decimal(refund_subtotal * tax) / 100)
    question = (
        f"An order has {quantity} items priced at {unit_cents} cents each, with a {discount}% discount. "
        f"The invoice applies the discount to the whole item line, rounds that line to whole cents, "
        f"then adds {tax}% tax on the rounded line, rounded separately, and {shipping} cents of untaxed shipping. "
        f"Later {refund} items are returned. The refund system rounds the discounted unit price first, "
        f"multiplies it by the returned quantity, and refunds {tax}% tax on that refund subtotal, rounded separately. "
        "Shipping is retained. All rounding is half up. What is the net amount paid in cents?"
    )
    return question, str(net), "integer"


def business_dates(rng):
    start = dt.date(rng.choice([2024, 2028, 2032, 2036]), 2, rng.randint(23, 28))
    days = rng.randint(14, 24)
    blackout = sorted(rng.sample(range(2, 25), 5))
    excluded = {start + dt.timedelta(days=offset) for offset in blackout}
    end = start
    remaining = days
    while remaining:
        end += dt.timedelta(days=1)
        remaining -= end.weekday() < 5 and end not in excluded
    retries = rng.randint(3, 9)
    retry = end + dt.timedelta(days=retries)
    while retry.weekday() >= 5 or retry in excluded:
        retry += dt.timedelta(days=1)
    question = (
        f"A job is submitted on {start.isoformat()} (the submission day does not count). "
        f"It first runs on the {days}th eligible day afterward. Eligible days are Monday–Friday, excluding "
        f"{', '.join(date.isoformat() for date in sorted(excluded))}. There are no other holidays. "
        f"The run fails. Retry {retries} calendar days after the run, moving forward to the first eligible day "
        "if necessary. How many calendar days elapse from submission to retry?"
    )
    return question, str((retry - start).days), "integer"


def python_aliasing(rng):
    values = [rng.randint(-7, 12) for _ in range(5)]
    bonus = rng.randint(3, 9)
    src = f"""data = {values}
saved = [data] * 2
left_iter, right_iter = iter(saved[0]), iter(saved[1])
iters = zip(left_iter, right_iter)
total = 0
for i, (left, right) in enumerate(iters):
    total += (i + 1) * (left - right)
    if i == 0:
        saved[0][1:3] = [right + {bonus}]
        saved[1] = saved[1][:]
        saved[1].extend([left, right])
        next(right_iter)
    elif i == 1:
        data.append(right - {bonus})
    else:
        data.pop(0)
print(total + sum(data) - sum(saved[1]))"""
    out = io.StringIO()
    with redirect_stdout(out):
        exec(src, {})
    return f"What integer does Python 3 print?\n\n```python\n{src}\n```", out.getvalue().strip(), "integer"


def sql_nulls(rng):
    users = [(1, "A"), (2, "A"), (3, "B"), (4, "B"), (5, "B"), (6, "C")]
    events = [(1, None), (1, rng.randint(-8, 30)), (2, None), (3, rng.randint(1, 15)),
              (3, rng.randint(-10, 15)), (4, rng.randint(-3, 12)), (4, None), (None, 50), (99, 40)]
    floor = rng.randint(-4, 8)
    query = f"""WITH per_user AS (
  SELECT u.team, u.id, COUNT(e.amount) AS hits, SUM(e.amount) AS total
  FROM users u LEFT JOIN events e ON e.user_id = u.id AND e.amount >= {floor}
  GROUP BY u.team, u.id
), ranked AS (
  SELECT *, DENSE_RANK() OVER (PARTITION BY team ORDER BY total DESC) AS r
  FROM per_user
)
SELECT SUM(CASE WHEN r = 1 THEN COALESCE(total, 0) - hits ELSE id END)
       + 3 * COUNT(total) - COUNT(*)
FROM ranked;"""
    with closing(sqlite3.connect(":memory:")) as db:
        db.executescript("CREATE TABLE users(id INTEGER, team TEXT); CREATE TABLE events(user_id INTEGER, amount INTEGER);")
        db.executemany("INSERT INTO users VALUES (?, ?)", users)
        db.executemany("INSERT INTO events VALUES (?, ?)", events)
        result = db.execute(query).fetchone()[0]
    event_rows = ", ".join(f"({key if key is not None else 'NULL'}, {value if value is not None else 'NULL'})"
                           for key, value in events)
    question = (f"In SQLite, users(id, team) contains {users}. "
                f"events(user_id, amount) contains {event_rows}. What integer does this query return?\n\n```sql\n{query}\n```")
    return question, str(result), "integer"


HARD_FAMILIES = {"Billing & rounding": billing, "Business dates": business_dates,
                 "Python aliasing": python_aliasing, "SQL NULL & windows": sql_nulls}
