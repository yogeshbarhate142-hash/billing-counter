import os, sqlite3, secrets
from datetime import datetime, date
from functools import wraps
from flask import Flask, render_template, request, redirect, url_for, session, flash, g
from werkzeug.security import generate_password_hash, check_password_hash

app = Flask(__name__)
app.secret_key = os.environ.get("SECRET_KEY", secrets.token_hex(32))
DB_PATH = os.environ.get("DATABASE_PATH", "billing_counter.db")

def db():
    if "db" not in g:
        g.db = sqlite3.connect(DB_PATH)
        g.db.row_factory = sqlite3.Row
        g.db.execute("PRAGMA foreign_keys = ON")
    return g.db

@app.teardown_appcontext
def close_db(_):
    conn = g.pop("db", None)
    if conn: conn.close()

def init_db():
    conn = sqlite3.connect(DB_PATH)
    conn.executescript("""
    CREATE TABLE IF NOT EXISTS users(id INTEGER PRIMARY KEY, business TEXT NOT NULL, owner TEXT NOT NULL, email TEXT UNIQUE NOT NULL, password TEXT NOT NULL, created_at TEXT DEFAULT CURRENT_TIMESTAMP);
    CREATE TABLE IF NOT EXISTS products(id INTEGER PRIMARY KEY, user_id INTEGER NOT NULL, name TEXT NOT NULL, sku TEXT, price REAL NOT NULL DEFAULT 0, stock INTEGER NOT NULL DEFAULT 0, unit TEXT DEFAULT 'pcs', FOREIGN KEY(user_id) REFERENCES users(id));
    CREATE TABLE IF NOT EXISTS customers(id INTEGER PRIMARY KEY, user_id INTEGER NOT NULL, name TEXT NOT NULL, phone TEXT, email TEXT, address TEXT, FOREIGN KEY(user_id) REFERENCES users(id));
    CREATE TABLE IF NOT EXISTS invoices(id INTEGER PRIMARY KEY, user_id INTEGER NOT NULL, customer_id INTEGER, invoice_no TEXT NOT NULL, subtotal REAL NOT NULL, discount REAL DEFAULT 0, tax REAL DEFAULT 0, total REAL NOT NULL, paid REAL DEFAULT 0, status TEXT DEFAULT 'Unpaid', notes TEXT, created_at TEXT DEFAULT CURRENT_TIMESTAMP, FOREIGN KEY(user_id) REFERENCES users(id), FOREIGN KEY(customer_id) REFERENCES customers(id));
    CREATE TABLE IF NOT EXISTS invoice_items(id INTEGER PRIMARY KEY, invoice_id INTEGER NOT NULL, product_id INTEGER, name TEXT NOT NULL, qty REAL NOT NULL, price REAL NOT NULL, amount REAL NOT NULL, FOREIGN KEY(invoice_id) REFERENCES invoices(id), FOREIGN KEY(product_id) REFERENCES products(id));
    CREATE TABLE IF NOT EXISTS payments(id INTEGER PRIMARY KEY, invoice_id INTEGER NOT NULL, amount REAL NOT NULL, method TEXT DEFAULT 'Cash', reference TEXT, created_at TEXT DEFAULT CURRENT_TIMESTAMP, FOREIGN KEY(invoice_id) REFERENCES invoices(id));
    """)
    product_columns = [row[1] for row in conn.execute("PRAGMA table_info(products)").fetchall()]
    if "barcode" not in product_columns:
        conn.execute("ALTER TABLE products ADD COLUMN barcode TEXT")
    if "purchase_price" not in product_columns:
        conn.execute("ALTER TABLE products ADD COLUMN purchase_price REAL NOT NULL DEFAULT 0")
    columns = [row[1] for row in conn.execute("PRAGMA table_info(invoices)").fetchall()]
    if "due_date" not in columns:
        conn.execute("ALTER TABLE invoices ADD COLUMN due_date TEXT")
    conn.commit(); conn.close()

def login_required(fn):
    @wraps(fn)
    def wrapper(*a, **kw):
        if not session.get("user_id"): return redirect(url_for("login"))
        return fn(*a, **kw)
    return wrapper

@app.context_processor
def inject():
    return {"business_name": session.get("business_name", "Billing Counter"), "today": date.today()}

@app.route("/")
def home():
    return redirect(url_for("dashboard") if session.get("user_id") else url_for("login"))

@app.route("/register", methods=["GET","POST"])
def register():
    if request.method == "POST":
        business=request.form.get("business","").strip(); owner=request.form.get("owner","").strip()
        email=request.form.get("email","").strip().lower(); password=request.form.get("password","")
        if not all([business,owner,email]) or len(password)<8:
            flash("Complete all fields. Password must be at least 8 characters.", "error")
        else:
            try:
                cur=db().execute("INSERT INTO users(business,owner,email,password) VALUES(?,?,?,?)",(business,owner,email,generate_password_hash(password)))
                db().commit(); session["user_id"]=cur.lastrowid; session["business_name"]=business
                return redirect(url_for("dashboard"))
            except sqlite3.IntegrityError: flash("An account with this email already exists.", "error")
    return render_template("auth.html", mode="register")

@app.route("/login", methods=["GET","POST"])
def login():
    if request.method=="POST":
        user=db().execute("SELECT * FROM users WHERE email=?",(request.form.get("email","").strip().lower(),)).fetchone()
        if user and check_password_hash(user["password"],request.form.get("password","")):
            session.clear(); session["user_id"]=user["id"]; session["business_name"]=user["business"]
            return redirect(url_for("dashboard"))
        flash("Email or password is incorrect.", "error")
    return render_template("auth.html", mode="login")

@app.route("/logout")
def logout():
    session.clear(); return redirect(url_for("login"))

@app.route("/dashboard")
@login_required
def dashboard():
    uid=session["user_id"]
    stats=db().execute("""SELECT COUNT(*) invoices, COALESCE(SUM(total),0) sales, COALESCE(SUM(total-paid),0) due,
      COALESCE(SUM(paid),0) collected FROM invoices WHERE user_id=? AND date(created_at)=date('now','localtime')""",(uid,)).fetchone()
    month=db().execute("SELECT COALESCE(SUM(total),0) total FROM invoices WHERE user_id=? AND strftime('%Y-%m',created_at)=strftime('%Y-%m','now','localtime')",(uid,)).fetchone()["total"]
    recent=db().execute("""SELECT i.*, c.name customer FROM invoices i LEFT JOIN customers c ON c.id=i.customer_id WHERE i.user_id=? ORDER BY i.id DESC LIMIT 8""",(uid,)).fetchall()
    low=db().execute("SELECT * FROM products WHERE user_id=? AND stock<=5 ORDER BY stock LIMIT 5",(uid,)).fetchall()
    return render_template("dashboard.html",stats=stats,month=month,recent=recent,low=low)

@app.route("/products", methods=["GET","POST"])
@login_required
def products():
    uid=session["user_id"]
    if request.method=="POST":
        barcode=(request.form.get("barcode") or "").strip()
        exists=db().execute("SELECT id FROM products WHERE user_id=? AND barcode=?",(uid,barcode)).fetchone() if barcode else None
        if exists:
            flash("This barcode is already assigned to another product.", "error"); return redirect(url_for("products"))
        db().execute("INSERT INTO products(user_id,name,sku,price,stock,unit,barcode) VALUES(?,?,?,?,?,?,?)",(uid,request.form["name"].strip(),request.form.get("sku"),float(request.form.get("price") or 0),int(request.form.get("stock") or 0),request.form.get("unit") or "pcs",barcode or None)); db().commit()
        flash("Product added.", "success"); return redirect(url_for("products"))
    items=db().execute("SELECT * FROM products WHERE user_id=? ORDER BY name",(uid,)).fetchall()
    return render_template("products.html",items=items)

@app.route("/api/product-by-barcode")
@login_required
def product_by_barcode():
    code=(request.args.get("barcode") or "").strip()
    if not code: return {"error":"Enter or scan a barcode."},400
    p=db().execute("SELECT id,name,price,stock,unit FROM products WHERE user_id=? AND barcode=?",(session["user_id"],code)).fetchone()
    if not p: return {"error":"Barcode not found. Add it to a product first."},404
    return dict(p)

@app.route("/products/<int:pid>/delete",methods=["POST"])
@login_required
def delete_product(pid):
    db().execute("DELETE FROM products WHERE id=? AND user_id=?",(pid,session["user_id"])); db().commit()
    flash("Product deleted.", "success"); return redirect(url_for("products"))

@app.route("/customers", methods=["GET","POST"])
@login_required
def customers():
    uid=session["user_id"]
    if request.method=="POST":
        db().execute("INSERT INTO customers(user_id,name,phone,email,address) VALUES(?,?,?,?,?)",(uid,request.form["name"].strip(),request.form.get("phone"),request.form.get("email"),request.form.get("address"))); db().commit()
        flash("Customer saved.", "success"); return redirect(url_for("customers"))
    items=db().execute("SELECT * FROM customers WHERE user_id=? ORDER BY name",(uid,)).fetchall()
    return render_template("customers.html",items=items)

@app.route("/invoices")
@login_required
def invoices():
    rows=db().execute("""SELECT i.*,c.name customer FROM invoices i LEFT JOIN customers c ON c.id=i.customer_id WHERE i.user_id=? ORDER BY i.id DESC""",(session["user_id"],)).fetchall()
    return render_template("invoices.html",items=rows)

@app.route("/invoice/new",methods=["GET","POST"])
@login_required
def new_invoice():
    uid=session["user_id"]
    products=db().execute("SELECT * FROM products WHERE user_id=? ORDER BY name",(uid,)).fetchall()
    customers=db().execute("SELECT * FROM customers WHERE user_id=? ORDER BY name",(uid,)).fetchall()
    if request.method=="POST":
        try:
            import json
            lines=json.loads(request.form.get("items_json","[]"))
            if not lines: raise ValueError("Add at least one item.")
            subtotal=0; valid=[]
            for line in lines:
                p=db().execute("SELECT * FROM products WHERE id=? AND user_id=?",(int(line["id"]),uid)).fetchone()
                qty=float(line["qty"])
                if not p or qty<=0: raise ValueError("Invalid product or quantity.")
                if p["stock"] < qty: raise ValueError("Insufficient stock for "+p["name"])
                amount=qty*float(p["price"]); subtotal+=amount; valid.append((p,qty,amount))
            discount=max(0,float(request.form.get("discount") or 0)); tax_rate=max(0,float(request.form.get("tax") or 0))
            taxable=max(0,subtotal-discount); tax=taxable*tax_rate/100; total=taxable+tax
            initial_paid=max(0,float(request.form.get("amount_paid") or 0))
            if initial_paid > total: raise ValueError("Amount received cannot exceed the invoice total.")
            due_date=(request.form.get("due_date") or "").strip() or None
            if due_date:
                parsed_due_date=date.fromisoformat(due_date)
                if parsed_due_date < date.today():
                    raise ValueError("Due date cannot be in the past.")
            if initial_paid < total and not due_date:
                raise ValueError("Choose a due date for the unpaid balance.")
            if initial_paid >= total:
                due_date=None
            status="Paid" if initial_paid >= total else ("Partial" if initial_paid > 0 else "Unpaid")
            cur=db().execute("INSERT INTO invoices(user_id,customer_id,invoice_no,subtotal,discount,tax,total,paid,status,due_date,notes) VALUES(?,?,?,?,?,?,?,?,?,?,?)",(uid,request.form.get("customer_id") or None,"",subtotal,discount,tax,total,initial_paid,status,due_date,request.form.get("notes")))
            if initial_paid > 0:
                db().execute("INSERT INTO payments(invoice_id,amount,method,reference) VALUES(?,?,?,?)",(cur.lastrowid,initial_paid,request.form.get("payment_method","Cash"),request.form.get("payment_reference")))
            iid=cur.lastrowid; invno=f"BC-{datetime.now():%Y%m}-{iid:04d}"
            db().execute("UPDATE invoices SET invoice_no=? WHERE id=?",(invno,iid))
            for p,qty,amount in valid:
                db().execute("INSERT INTO invoice_items(invoice_id,product_id,name,qty,price,amount) VALUES(?,?,?,?,?,?)",(iid,p["id"],p["name"],qty,p["price"],amount))
                db().execute("UPDATE products SET stock=stock-? WHERE id=?",(qty,p["id"]))
            db().commit(); return redirect(url_for("invoice_detail",iid=iid))
        except (ValueError,KeyError,TypeError) as e:
            db().rollback(); flash(str(e),"error")
    return render_template("new_invoice.html",products=products,customers=customers)

@app.route("/invoice/<int:iid>")
@login_required
def invoice_detail(iid):
    inv=db().execute("SELECT i.*,c.name customer,c.phone,c.email,c.address FROM invoices i LEFT JOIN customers c ON c.id=i.customer_id WHERE i.id=? AND i.user_id=?",(iid,session["user_id"])).fetchone()
    if not inv: return "Invoice not found",404
    lines=db().execute("SELECT * FROM invoice_items WHERE invoice_id=?",(iid,)).fetchall()
    payments=db().execute("SELECT * FROM payments WHERE invoice_id=? ORDER BY id DESC",(iid,)).fetchall()
    return render_template("invoice_detail.html",inv=inv,lines=lines,payments=payments)

@app.route("/invoice/<int:iid>/payment",methods=["POST"])
@login_required
def add_payment(iid):
    inv=db().execute("SELECT * FROM invoices WHERE id=? AND user_id=?",(iid,session["user_id"])).fetchone()
    if not inv: return "Invoice not found",404
    try:
        amount=float(request.form["amount"])
        if amount<=0 or amount>inv["total"]-inv["paid"]: raise ValueError()
        db().execute("INSERT INTO payments(invoice_id,amount,method,reference) VALUES(?,?,?,?)",(iid,amount,request.form.get("method","Cash"),request.form.get("reference")))
        paid=inv["paid"]+amount; status="Paid" if paid>=inv["total"] else ("Partial" if paid>0 else "Unpaid")
        db().execute("UPDATE invoices SET paid=?,status=?,due_date=CASE WHEN ?='Paid' THEN NULL ELSE due_date END WHERE id=?",(paid,status,status,iid)); db().commit()
        flash("Payment recorded.", "success")
    except (ValueError,KeyError): db().rollback(); flash("Enter a valid payment amount not exceeding the balance.", "error")
    return redirect(url_for("invoice_detail",iid=iid))

@app.route("/reports")
@login_required
def reports():
    uid=session["user_id"]
    rows=db().execute("""SELECT strftime('%Y-%m',created_at) month,COUNT(*) count,SUM(total) sales,SUM(paid) collected,SUM(total-paid) due FROM invoices WHERE user_id=? GROUP BY month ORDER BY month DESC LIMIT 12""",(uid,)).fetchall()
    return render_template("reports.html",rows=rows)

@app.route("/health")
def health(): return {"status":"ok","app":"Billing Counter"}

from mobile_api import register_mobile_api
register_mobile_api(app)

with app.app_context(): init_db()

if __name__=="__main__": app.run(host="0.0.0.0",port=int(os.environ.get("PORT",5000)),debug=False)
