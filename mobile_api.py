import hashlib
import secrets
from datetime import datetime, timedelta
from functools import wraps

from flask import Blueprint, current_app, g, jsonify, request
from werkzeug.security import check_password_hash

from app import db

mobile_api = Blueprint("mobile_api", __name__, url_prefix="/api/mobile")


def _token_hash(token):
    return hashlib.sha256(token.encode("utf-8")).hexdigest()


def _user_id():
    header = request.headers.get("Authorization", "")
    if not header.startswith("Bearer "):
        return None
    token = header[7:].strip()
    if not token:
        return None
    row = db().execute(
        "SELECT user_id FROM mobile_tokens WHERE token_hash=? AND expires_at>?",
        (_token_hash(token), datetime.utcnow().isoformat())
    ).fetchone()
    return row["user_id"] if row else None


def mobile_login_required(fn):
    @wraps(fn)
    def wrapper(*args, **kwargs):
        uid = _user_id()
        if not uid:
            return jsonify({"error": "Authentication required."}), 401
        g.mobile_user_id = uid
        return fn(*args, **kwargs)
    return wrapper


@mobile_api.post("/login")
def login():
    payload = request.get_json(silent=True) or {}
    email = str(payload.get("email", "")).strip().lower()
    password = str(payload.get("password", ""))
    if not email or not password:
        return jsonify({"error": "Email and password are required."}), 400
    user = db().execute(
        "SELECT id,business,owner,email,password FROM users WHERE email=?", (email,)
    ).fetchone()
    if not user or not check_password_hash(user["password"], password):
        return jsonify({"error": "Email or password is incorrect."}), 401
    token = secrets.token_urlsafe(48)
    expires = datetime.utcnow() + timedelta(days=30)
    db().execute(
        "INSERT INTO mobile_tokens(token_hash,user_id,expires_at) VALUES(?,?,?)",
        (_token_hash(token), user["id"], expires.isoformat())
    )
    db().commit()
    return jsonify({
        "token": token,
        "expires_at": expires.isoformat() + "Z",
        "user": {"id": user["id"], "business": user["business"],
                 "owner": user["owner"], "email": user["email"]}
    })


@mobile_api.post("/logout")
@mobile_login_required
def logout():
    header = request.headers.get("Authorization", "")
    token = header[7:].strip()
    db().execute("DELETE FROM mobile_tokens WHERE token_hash=?", (_token_hash(token),))
    db().commit()
    return jsonify({"status": "ok"})


@mobile_api.get("/dashboard")
@mobile_login_required
def dashboard():
    uid = g.mobile_user_id
    stats = db().execute(
        """SELECT COUNT(*) AS invoices, COALESCE(SUM(total),0) AS sales,
        COALESCE(SUM(total-paid),0) AS due, COALESCE(SUM(paid),0) AS collected
        FROM invoices WHERE user_id=? AND date(created_at)=date('now','localtime')""", (uid,)
    ).fetchone()
    month = db().execute(
        """SELECT COALESCE(SUM(total),0) AS total FROM invoices
        WHERE user_id=? AND strftime('%Y-%m',created_at)=strftime('%Y-%m','now','localtime')""",
        (uid,)
    ).fetchone()
    return jsonify({"today": dict(stats), "month_sales": month["total"]})


@mobile_api.get("/products")
@mobile_login_required
def products():
    search = str(request.args.get("q", "")).strip()
    if search:
        pattern = "%" + search + "%"
        rows = db().execute(
            """SELECT id,name,sku,price,purchase_price,stock,unit,barcode FROM products
            WHERE user_id=? AND (name LIKE ? OR sku LIKE ? OR barcode LIKE ?) ORDER BY name LIMIT 100""",
            (g.mobile_user_id, pattern, pattern, pattern)
        ).fetchall()
    else:
        rows = db().execute(
            "SELECT id,name,sku,price,purchase_price,stock,unit,barcode FROM products WHERE user_id=? ORDER BY name LIMIT 500",
            (g.mobile_user_id,)
        ).fetchall()
    return jsonify([dict(row) for row in rows])


@mobile_api.post("/products")
@mobile_login_required
def add_product():
    data = request.get_json(silent=True) or {}
    name = str(data.get("name", "")).strip()
    if not name:
        return jsonify({"error": "Product name is required."}), 400
    try:
        price = float(data.get("price", 0))
        purchase_price = float(data.get("purchase_price", 0))
        stock = int(data.get("stock", 0))
        if price < 0 or purchase_price < 0 or stock < 0:
            raise ValueError()
    except (TypeError, ValueError):
        return jsonify({"error": "Enter a valid price and stock quantity."}), 400
    barcode = str(data.get("barcode", "")).strip() or None
    if barcode:
        exists = db().execute(
            "SELECT id FROM products WHERE user_id=? AND barcode=?",
            (g.mobile_user_id, barcode)
        ).fetchone()
        if exists:
            return jsonify({"error": "Barcode already exists."}), 409
    cur = db().execute(
        """INSERT INTO products(user_id,name,sku,price,purchase_price,stock,unit,barcode)
        VALUES(?,?,?,?,?,?,?,?)""",
        (g.mobile_user_id, name, data.get("sku"), price, purchase_price, stock,
         data.get("unit") or "pcs", barcode)
    )
    db().commit()
    return jsonify({"id": cur.lastrowid, "status": "created"}), 201


@mobile_api.get("/customers")
@mobile_login_required
def customers():
    search = str(request.args.get("q", "")).strip()
    if search:
        pattern = "%" + search + "%"
        rows = db().execute(
            """SELECT id,name,phone,email,address FROM customers
            WHERE user_id=? AND (name LIKE ? OR phone LIKE ? OR email LIKE ?) ORDER BY name LIMIT 100""",
            (g.mobile_user_id, pattern, pattern, pattern)
        ).fetchall()
    else:
        rows = db().execute(
            "SELECT id,name,phone,email,address FROM customers WHERE user_id=? ORDER BY name LIMIT 500",
            (g.mobile_user_id,)
        ).fetchall()
    return jsonify([dict(row) for row in rows])


@mobile_api.post("/customers")
@mobile_login_required
def add_customer():
    data = request.get_json(silent=True) or {}
    name = str(data.get("name", "")).strip()
    if not name:
        return jsonify({"error": "Customer name is required."}), 400
    cur = db().execute(
        "INSERT INTO customers(user_id,name,phone,email,address) VALUES(?,?,?,?,?)",
        (g.mobile_user_id, name, data.get("phone"), data.get("email"), data.get("address"))
    )
    db().commit()
    return jsonify({"id": cur.lastrowid, "status": "created"}), 201


@mobile_api.get("/invoices")
@mobile_login_required
def invoices():
    # Optional local-date filters support historical sales lookup.
    day = str(request.args.get("date", "")).strip()
    start = str(request.args.get("from", "")).strip()
    end = str(request.args.get("to", "")).strip()
    base = """SELECT i.id,i.invoice_no,i.total,i.paid,i.status,i.created_at,i.due_date,
        c.name AS customer FROM invoices i LEFT JOIN customers c ON c.id=i.customer_id
        WHERE i.user_id=?"""
    args = [g.mobile_user_id]
    if day:
        base += " AND date(i.created_at)=date(?)"; args.append(day)
    else:
        if start:
            base += " AND date(i.created_at)>=date(?)"; args.append(start)
        if end:
            base += " AND date(i.created_at)<=date(?)"; args.append(end)
    base += " ORDER BY i.id DESC LIMIT 500"
    rows = db().execute(base, args).fetchall()
    return jsonify([dict(row) for row in rows])


@mobile_api.get("/invoices/<int:invoice_id>")
@mobile_login_required
def invoice_detail(invoice_id):
    inv = db().execute(
        """SELECT i.*,c.name AS customer,c.phone,c.email,c.address FROM invoices i
        LEFT JOIN customers c ON c.id=i.customer_id WHERE i.id=? AND i.user_id=?""",
        (invoice_id, g.mobile_user_id)
    ).fetchone()
    if not inv:
        return jsonify({"error": "Invoice not found."}), 404
    items = db().execute(
        "SELECT name,qty,price,amount FROM invoice_items WHERE invoice_id=?", (invoice_id,)
    ).fetchall()
    payments = db().execute(
        "SELECT amount,method,reference,created_at FROM payments WHERE invoice_id=? ORDER BY id DESC",
        (invoice_id,)
    ).fetchall()
    return jsonify({"invoice": dict(inv), "items": [dict(x) for x in items],
                    "payments": [dict(x) for x in payments]})


@mobile_api.post("/invoices/<int:invoice_id>/payments")
@mobile_login_required
def add_payment(invoice_id):
    inv = db().execute(
        "SELECT * FROM invoices WHERE id=? AND user_id=?",
        (invoice_id, g.mobile_user_id)
    ).fetchone()
    if not inv:
        return jsonify({"error": "Invoice not found."}), 404
    data = request.get_json(silent=True) or {}
    try:
        amount = float(data.get("amount", 0))
        if amount <= 0 or amount > float(inv["total"]) - float(inv["paid"]):
            raise ValueError()
    except (TypeError, ValueError):
        return jsonify({"error": "Payment must be greater than zero and not exceed the balance."}), 400
    method = str(data.get("method") or "Cash")
    db().execute(
        "INSERT INTO payments(invoice_id,amount,method,reference) VALUES(?,?,?,?)",
        (invoice_id, amount, method, data.get("reference"))
    )
    paid = float(inv["paid"]) + amount
    status = "Paid" if paid >= float(inv["total"]) else "Partial"
    db().execute(
        "UPDATE invoices SET paid=?,status=?,due_date=CASE WHEN ?='Paid' THEN NULL ELSE due_date END WHERE id=?",
        (paid, status, status, invoice_id)
    )
    db().commit()
    return jsonify({"status": status, "paid": paid, "balance": float(inv["total"]) - paid})


def register_mobile_api(app):
    with app.app_context():
        db().execute(
            """CREATE TABLE IF NOT EXISTS mobile_tokens(
            id INTEGER PRIMARY KEY, token_hash TEXT UNIQUE NOT NULL,
            user_id INTEGER NOT NULL, expires_at TEXT NOT NULL,
            created_at TEXT DEFAULT CURRENT_TIMESTAMP,
            FOREIGN KEY(user_id) REFERENCES users(id) ON DELETE CASCADE)"""
        )
        db().commit()
    app.register_blueprint(mobile_api)


@mobile_api.post("/invoices")
@mobile_login_required
def create_invoice():
    """Create a complete sale atomically and deduct stock."""
    from decimal import Decimal, InvalidOperation, ROUND_HALF_UP

    data = request.get_json(silent=True) or {}
    lines = data.get("items") or []
    if not isinstance(lines, list) or not lines:
        return jsonify({"error": "Add at least one product."}), 400

    uid = g.mobile_user_id
    conn = db()
    try:
        subtotal = Decimal("0.00")
        valid = []
        for line in lines:
            product_id = int(line.get("product_id", 0))
            qty = Decimal(str(line.get("qty", "0")))
            if qty <= 0:
                raise ValueError("Quantity must be greater than zero.")
            product = conn.execute(
                "SELECT id,name,price,stock FROM products WHERE id=? AND user_id=?",
                (product_id, uid)
            ).fetchone()
            if not product:
                raise ValueError("A selected product was not found.")
            if Decimal(str(product["stock"])) < qty:
                raise ValueError("Insufficient stock for " + product["name"])
            price = Decimal(str(product["price"])).quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)
            amount = (price * qty).quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)
            subtotal += amount
            valid.append((product, qty, price, amount))

        discount = Decimal(str(data.get("discount", "0"))).quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)
        if discount < 0 or discount > subtotal:
            raise ValueError("Discount must be between zero and subtotal.")
        tax_rate = Decimal(str(data.get("tax_rate", "0")))
        if tax_rate < 0 or tax_rate > 100:
            raise ValueError("Tax rate is invalid.")
        taxable = subtotal - discount
        tax = (taxable * tax_rate / Decimal("100")).quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)
        total = taxable + tax
        paid = Decimal(str(data.get("amount_paid", "0"))).quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)
        if paid < 0 or paid > total:
            raise ValueError("Payment amount is invalid.")

        customer_id = data.get("customer_id")
        if customer_id:
            customer = conn.execute(
                "SELECT id FROM customers WHERE id=? AND user_id=?", (int(customer_id), uid)
            ).fetchone()
            if not customer:
                raise ValueError("Selected customer was not found.")

        conn.execute("BEGIN IMMEDIATE")
        cur = conn.execute(
            """INSERT INTO invoices(user_id,customer_id,invoice_no,subtotal,discount,tax,total,paid,status,due_date,notes)
            VALUES(?,?,?,?,?,?,?,?,?,?,?)""",
            (uid, customer_id, "", float(subtotal), float(discount), float(tax),
             float(total), float(paid), "Paid" if paid == total else ("Partial" if paid > 0 else "Unpaid"),
             data.get("due_date"), data.get("notes"))
        )
        invoice_id = cur.lastrowid
        invoice_no = f"MC-{datetime.now():%Y%m}-{invoice_id:05d}"
        conn.execute("UPDATE invoices SET invoice_no=? WHERE id=?", (invoice_no, invoice_id))
        for product, qty, price, amount in valid:
            changed = conn.execute(
                "UPDATE products SET stock=stock-? WHERE id=? AND user_id=? AND stock>=?",
                (float(qty), product["id"], uid, float(qty))
            ).rowcount
            if changed != 1:
                raise ValueError("Stock changed. Please refresh and try again.")
            conn.execute(
                "INSERT INTO invoice_items(invoice_id,product_id,name,qty,price,amount) VALUES(?,?,?,?,?,?)",
                (invoice_id, product["id"], product["name"], float(qty), float(price), float(amount))
            )
        if paid > 0:
            conn.execute(
                "INSERT INTO payments(invoice_id,amount,method,reference) VALUES(?,?,?,?)",
                (invoice_id, float(paid), data.get("payment_method") or "Cash", data.get("payment_reference"))
            )
        conn.commit()
        return jsonify({"id": invoice_id, "invoice_no": invoice_no, "subtotal": float(subtotal),
                        "tax": float(tax), "total": float(total), "paid": float(paid),
                        "balance": float(total - paid)}), 201
    except (ValueError, TypeError, InvalidOperation, KeyError) as exc:
        conn.rollback()
        return jsonify({"error": str(exc) or "Invalid sale details."}), 400


@mobile_api.get("/reports")
@mobile_login_required
def sales_reports():
    """Daily, weekly and monthly sales summaries for the signed-in shop."""
    from_date = str(request.args.get("from", "")).strip()
    to_date = str(request.args.get("to", "")).strip()
    period = str(request.args.get("period", "day")).strip().lower()
    if period not in ("day", "week", "month"):
        return jsonify({"error": "Period must be day, week or month."}), 400
    if bool(from_date) != bool(to_date):
        return jsonify({"error": "Provide both from and to dates."}), 400
    uid = g.mobile_user_id
    if from_date and to_date:
        try:
            datetime.strptime(from_date, "%Y-%m-%d")
            datetime.strptime(to_date, "%Y-%m-%d")
        except ValueError:
            return jsonify({"error": "Dates must use YYYY-MM-DD."}), 400
        if from_date > to_date:
            return jsonify({"error": "Start date must not be after end date."}), 400
        rows = db().execute(
            """SELECT date(created_at) AS period,COUNT(*) AS invoices,
            COALESCE(SUM(total),0) AS sales,COALESCE(SUM(paid),0) AS collected,
            COALESCE(SUM(total-paid),0) AS due
            FROM invoices WHERE user_id=? AND date(created_at)>=date(?) AND date(created_at)<=date(?)
            GROUP BY date(created_at) ORDER BY period DESC""", (uid, from_date, to_date)
        ).fetchall()
    else:
        grouping = {"day": "date(created_at)", "week": "strftime('%Y-W%W',created_at)",
                    "month": "strftime('%Y-%m',created_at)"}[period]
        rows = db().execute(
            f"""SELECT {grouping} AS period,COUNT(*) AS invoices,
            COALESCE(SUM(total),0) AS sales,COALESCE(SUM(paid),0) AS collected,
            COALESCE(SUM(total-paid),0) AS due
            FROM invoices WHERE user_id=? GROUP BY period ORDER BY period DESC LIMIT 90""", (uid,)
        ).fetchall()
    return jsonify({"period": period, "rows": [dict(row) for row in rows]})


@mobile_api.get("/backup/export")
@mobile_login_required
def export_backup():
    """Return a complete, account-scoped backup for the authenticated shop."""
    uid = g.mobile_user_id
    conn = db()
    user = conn.execute(
        "SELECT id,business,owner,email,created_at FROM users WHERE id=?", (uid,)
    ).fetchone()
    products = conn.execute(
        """SELECT id,name,sku,price,purchase_price,stock,unit,barcode
        FROM products WHERE user_id=? ORDER BY id""", (uid,)
    ).fetchall()
    customers = conn.execute(
        """SELECT id,name,phone,email,address FROM customers
        WHERE user_id=? ORDER BY id""", (uid,)
    ).fetchall()
    invoices = conn.execute(
        """SELECT id,customer_id,invoice_no,subtotal,discount,tax,total,paid,
        status,notes,created_at,due_date FROM invoices
        WHERE user_id=? ORDER BY id""", (uid,)
    ).fetchall()
    invoice_ids = [row["id"] for row in invoices]
    items = []
    payments = []
    if invoice_ids:
        placeholders = ",".join("?" for _ in invoice_ids)
        items = conn.execute(
            f"""SELECT id,invoice_id,product_id,name,qty,price,amount
            FROM invoice_items WHERE invoice_id IN ({placeholders}) ORDER BY id""",
            invoice_ids
        ).fetchall()
        payments = conn.execute(
            f"""SELECT id,invoice_id,amount,method,reference,created_at
            FROM payments WHERE invoice_id IN ({placeholders}) ORDER BY id""",
            invoice_ids
        ).fetchall()
    return jsonify({
        "format": "mobicounter-backup",
        "version": 1,
        "created_at": datetime.utcnow().isoformat() + "Z",
        "business": dict(user) if user else {},
        "data": {
            "products": [dict(row) for row in products],
            "customers": [dict(row) for row in customers],
            "invoices": [dict(row) for row in invoices],
            "invoice_items": [dict(row) for row in items],
            "payments": [dict(row) for row in payments]
        }
    })
