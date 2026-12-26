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
    rows = db().execute(
        "SELECT id,name,sku,price,stock,unit,barcode FROM products WHERE user_id=? ORDER BY name",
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
        stock = int(data.get("stock", 0))
        if price < 0 or stock < 0:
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
        """INSERT INTO products(user_id,name,sku,price,stock,unit,barcode)
        VALUES(?,?,?,?,?,?,?)""",
        (g.mobile_user_id, name, data.get("sku"), price, stock,
         data.get("unit") or "pcs", barcode)
    )
    db().commit()
    return jsonify({"id": cur.lastrowid, "status": "created"}), 201


@mobile_api.get("/customers")
@mobile_login_required
def customers():
    rows = db().execute(
        "SELECT id,name,phone,email,address FROM customers WHERE user_id=? ORDER BY name",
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
    rows = db().execute(
        """SELECT i.id,i.invoice_no,i.total,i.paid,i.status,i.created_at,i.due_date,
        c.name AS customer FROM invoices i LEFT JOIN customers c ON c.id=i.customer_id
        WHERE i.user_id=? ORDER BY i.id DESC LIMIT 200""", (g.mobile_user_id,)
    ).fetchall()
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
