"""
Disaster Relief Management - Flask + SQLite backend
Run:  pip install flask   ->   python app.py   (server on http://0.0.0.0:8000)
"""
import os
import re
import json
import sqlite3
import secrets
import datetime
from functools import wraps

from flask import Flask, request, jsonify, g
from werkzeug.security import generate_password_hash, check_password_hash

app = Flask(__name__)
app.config["DB_PATH"] = os.environ.get(
    "RELIEF_DB", os.path.join(os.path.dirname(os.path.abspath(__file__)), "relief.db")
)

ROLES = ["Admin", "Victim", "Volunteer", "Manager"]
SELF_REGISTER_ROLES = ["Victim", "Volunteer"]

DISTRICTS = [
    "Dhaka", "Faridpur", "Gazipur", "Gopalganj", "Kishoreganj", "Madaripur", "Manikganj", "Munshiganj",
    "Narayanganj", "Narsingdi", "Rajbari", "Shariatpur", "Tangail",
    "Bandarban", "Brahmanbaria", "Chandpur", "Chattogram", "Cumilla", "Cox's Bazar", "Feni",
    "Khagrachhari", "Lakshmipur", "Noakhali", "Rangamati",
    "Bogura", "Joypurhat", "Naogaon", "Natore", "Chapainawabganj", "Pabna", "Rajshahi", "Sirajganj",
    "Bagerhat", "Chuadanga", "Jashore", "Jhenaidah", "Khulna", "Kushtia", "Magura", "Meherpur", "Narail", "Satkhira",
    "Barguna", "Barishal", "Bhola", "Jhalokati", "Patuakhali", "Pirojpur",
    "Habiganj", "Moulvibazar", "Sunamganj", "Sylhet",
    "Dinajpur", "Gaibandha", "Kurigram", "Lalmonirhat", "Nilphamari", "Panchagarh", "Rangpur", "Thakurgaon",
    "Jamalpur", "Mymensingh", "Netrokona", "Sherpur",
]

SCHEMA = """
CREATE TABLE IF NOT EXISTS users(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL, email TEXT NOT NULL UNIQUE, phone TEXT NOT NULL,
  password_hash TEXT NOT NULL, role TEXT NOT NULL,
  blocked INTEGER NOT NULL DEFAULT 0, deleted INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS tokens(
  token TEXT PRIMARY KEY, user_id INTEGER NOT NULL, created_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS events(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  title TEXT NOT NULL, description TEXT NOT NULL, location TEXT NOT NULL,
  event_date TEXT NOT NULL, required_resources TEXT NOT NULL DEFAULT '',
  urgency TEXT NOT NULL DEFAULT 'Medium',
  district TEXT NOT NULL DEFAULT '', area TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'Pending', reject_reason TEXT,
  creator_id INTEGER NOT NULL, reviewed_by INTEGER,
  created_at TEXT NOT NULL, updated_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS participations(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  event_id INTEGER NOT NULL, user_id INTEGER NOT NULL,
  status TEXT NOT NULL DEFAULT 'Joined', joined_at TEXT NOT NULL,
  UNIQUE(event_id, user_id));
CREATE TABLE IF NOT EXISTS resources(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL UNIQUE, unit TEXT NOT NULL DEFAULT 'pcs',
  stock INTEGER NOT NULL DEFAULT 0);
CREATE TABLE IF NOT EXISTS stock_in(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  resource_id INTEGER NOT NULL, quantity INTEGER NOT NULL, note TEXT,
  recorded_by INTEGER NOT NULL, created_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS relief_requests(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  victim_id INTEGER NOT NULL, location TEXT NOT NULL,
  district TEXT NOT NULL DEFAULT '', area TEXT NOT NULL DEFAULT '',
  resource_id INTEGER NOT NULL, quantity INTEGER NOT NULL, note TEXT,
  status TEXT NOT NULL DEFAULT 'Pending',
  created_at TEXT NOT NULL, updated_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS allocations(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  request_id INTEGER NOT NULL UNIQUE, resource_id INTEGER NOT NULL,
  quantity INTEGER NOT NULL, delivered INTEGER NOT NULL DEFAULT 0,
  allocated_by INTEGER NOT NULL, created_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS distributions(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  allocation_id INTEGER NOT NULL, request_id INTEGER NOT NULL,
  resource_id INTEGER NOT NULL, delivered_quantity INTEGER NOT NULL,
  delivered_date TEXT NOT NULL, recorded_by INTEGER NOT NULL, created_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS activity_log(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  actor_id INTEGER, actor_name TEXT, action TEXT NOT NULL, details TEXT,
  created_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS notifications(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id INTEGER NOT NULL, message TEXT NOT NULL, kind TEXT,
  is_read INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS release_requests(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  event_id INTEGER NOT NULL, user_id INTEGER NOT NULL, reason TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'Pending', review_note TEXT, reviewed_by INTEGER,
  created_at TEXT NOT NULL, updated_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS sync_log(
  client_id TEXT PRIMARY KEY, user_id INTEGER NOT NULL,
  result TEXT NOT NULL, created_at TEXT NOT NULL);
"""


# ----------------------------------------------------------------- helpers
class ApiError(Exception):
    def __init__(self, message, code=400):
        super().__init__(message)
        self.message = message
        self.code = code


class ConflictError(ApiError):
    def __init__(self, message, server=None):
        super().__init__(message, 409)
        self.server = server


def now():
    return datetime.datetime.utcnow().strftime("%Y-%m-%d %H:%M:%S")


def today():
    return datetime.date.today().isoformat()


def db():
    if "db" not in g:
        g.db = sqlite3.connect(app.config["DB_PATH"])
        g.db.row_factory = sqlite3.Row
    return g.db


@app.teardown_appcontext
def close_db(_exc):
    d = g.pop("db", None)
    if d is not None:
        d.close()


def qall(sql, args=()):
    return [dict(r) for r in db().execute(sql, args).fetchall()]


def qone(sql, args=()):
    r = db().execute(sql, args).fetchone()
    return dict(r) if r else None


def ex(sql, args=()):
    cur = db().execute(sql, args)
    db().commit()
    return cur.lastrowid


def log(actor, action, details=""):
    ex(
        "INSERT INTO activity_log(actor_id,actor_name,action,details,created_at) VALUES(?,?,?,?,?)",
        (actor["id"] if actor else None, actor["name"] if actor else "system", action, details, now()),
    )


def notify(user_id, message, kind="info"):
    ex(
        "INSERT INTO notifications(user_id,message,kind,created_at) VALUES(?,?,?,?)",
        (user_id, message, kind, now()),
    )


def notify_roles(roles, message, kind="info", exclude=None):
    ph = ",".join("?" * len(roles))
    for u in qall(f"SELECT id FROM users WHERE role IN ({ph}) AND deleted=0 AND blocked=0", roles):
        if u["id"] != exclude:
            notify(u["id"], message, kind)


def public_user(u):
    return {
        "id": u["id"], "name": u["name"], "email": u["email"], "phone": u["phone"],
        "role": u["role"], "blocked": bool(u["blocked"]), "created_at": u["created_at"],
    }


def body():
    return request.get_json(silent=True) or {}


def need(data, *fields):
    for f in fields:
        v = data.get(f)
        if v is None or (isinstance(v, str) and not v.strip()):
            raise ApiError(f"Field '{f}' is required")


def to_int(v, name, minimum=1):
    try:
        n = int(v)
    except (TypeError, ValueError):
        raise ApiError(f"'{name}' must be a number")
    if n < minimum:
        raise ApiError(f"'{name}' must be at least {minimum}")
    return n


def auth(*roles):
    def deco(fn):
        @wraps(fn)
        def wrapper(*a, **kw):
            h = request.headers.get("Authorization", "")
            token = h[7:] if h.startswith("Bearer ") else ""
            row = qone(
                "SELECT u.* FROM tokens t JOIN users u ON u.id=t.user_id WHERE t.token=?", (token,)
            )
            if not row or row["deleted"]:
                raise ApiError("Please log in again", 401)
            if row["blocked"]:
                raise ApiError("Your account is blocked", 403)
            if roles and row["role"] not in roles:
                raise ApiError("You do not have permission for this page", 403)
            g.user = row
            return fn(*a, **kw)

        return wrapper

    return deco


@app.errorhandler(ApiError)
def handle_api_error(e):
    out = {"error": e.message}
    if isinstance(e, ConflictError) and e.server is not None:
        out["server"] = e.server
    return jsonify(out), e.code


@app.errorhandler(404)
def not_found(_e):
    return jsonify({"error": "Not found"}), 404


@app.errorhandler(405)
def bad_method(_e):
    return jsonify({"error": "Method not allowed"}), 405


@app.errorhandler(Exception)
def unhandled(e):
    app.logger.exception(e)
    return jsonify({"error": "Server error: " + str(e)}), 500


# ------------------------------------------------------------ 1. users/auth
@app.route("/")
def index():
    return jsonify({"app": "Relief Management API", "status": "ok"})


@app.route("/api/health")
def health():
    return jsonify({"ok": True, "time": now()})


EMAIL_RE = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")


@app.route("/api/register", methods=["POST"])
def register():
    d = body()
    need(d, "name", "email", "phone", "password")
    email = d["email"].strip().lower()
    if not EMAIL_RE.match(email):
        raise ApiError("Invalid email address")
    if len(d["password"]) < 6:
        raise ApiError("Password must be at least 6 characters")
    role = d.get("role") or "Volunteer"
    if role not in SELF_REGISTER_ROLES:
        raise ApiError("You can register only as Victim or Volunteer")
    if qone("SELECT id FROM users WHERE email=?", (email,)):
        raise ApiError("This email is already registered", 409)
    uid = ex(
        "INSERT INTO users(name,email,phone,password_hash,role,created_at) VALUES(?,?,?,?,?,?)",
        (d["name"].strip(), email, d["phone"].strip(), generate_password_hash(d["password"]), role, now()),
    )
    u = qone("SELECT * FROM users WHERE id=?", (uid,))
    log(u, "User registered", f"{u['name']} ({role})")
    return jsonify({"message": "Registration successful", "user": public_user(u)}), 201


@app.route("/api/login", methods=["POST"])
def login():
    d = body()
    need(d, "email", "password")
    u = qone("SELECT * FROM users WHERE email=?", (d["email"].strip().lower(),))
    if not u or not check_password_hash(u["password_hash"], d["password"]):
        raise ApiError("Invalid email or password", 401)
    if u["deleted"]:
        raise ApiError("This account has been removed", 403)
    if u["blocked"]:
        raise ApiError("Your account is blocked. Contact the admin.", 403)
    token = secrets.token_hex(24)
    ex("INSERT INTO tokens(token,user_id,created_at) VALUES(?,?,?)", (token, u["id"], now()))
    return jsonify({"token": token, "user": public_user(u)})


@app.route("/api/logout", methods=["POST"])
@auth()
def logout():
    h = request.headers.get("Authorization", "")[7:]
    ex("DELETE FROM tokens WHERE token=?", (h,))
    return jsonify({"message": "Logged out"})


@app.route("/api/profile", methods=["GET", "PUT"])
@auth()
def profile():
    if request.method == "GET":
        return jsonify({"user": public_user(g.user)})
    d = body()
    name = (d.get("name") or g.user["name"]).strip()
    phone = (d.get("phone") or g.user["phone"]).strip()
    email = (d.get("email") or g.user["email"]).strip().lower()
    if not name:
        raise ApiError("Name cannot be empty")
    if not EMAIL_RE.match(email):
        raise ApiError("Invalid email address")
    other = qone("SELECT id FROM users WHERE email=? AND id<>?", (email, g.user["id"]))
    if other:
        raise ApiError("This email is already used by another account", 409)
    ex("UPDATE users SET name=?,phone=?,email=? WHERE id=?", (name, phone, email, g.user["id"]))
    return jsonify({"user": public_user(qone("SELECT * FROM users WHERE id=?", (g.user["id"],)))})


@app.route("/api/change-password", methods=["POST"])
@auth()
def change_password():
    d = body()
    need(d, "old_password", "new_password")
    if not check_password_hash(g.user["password_hash"], d["old_password"]):
        raise ApiError("Old password is incorrect", 400)
    if len(d["new_password"]) < 6:
        raise ApiError("New password must be at least 6 characters")
    ex("UPDATE users SET password_hash=? WHERE id=?", (generate_password_hash(d["new_password"]), g.user["id"]))
    return jsonify({"message": "Password changed"})


@app.route("/api/users")
@auth("Admin")
def list_users():
    q = "%" + (request.args.get("q") or "") + "%"
    rows = qall(
        "SELECT * FROM users WHERE deleted=0 AND (name LIKE ? OR email LIKE ?) ORDER BY id", (q, q)
    )
    return jsonify({"users": [public_user(u) for u in rows]})


def _target_user(uid):
    u = qone("SELECT * FROM users WHERE id=? AND deleted=0", (uid,))
    if not u:
        raise ApiError("User not found", 404)
    return u


@app.route("/api/users/<int:uid>/role", methods=["PUT"])
@auth("Admin")
def set_role(uid):
    d = body()
    need(d, "role")
    if d["role"] not in ROLES:
        raise ApiError("Invalid role")
    u = _target_user(uid)
    if u["id"] == g.user["id"]:
        raise ApiError("You cannot change your own role")
    ex("UPDATE users SET role=? WHERE id=?", (d["role"], uid))
    log(g.user, "Role changed", f"{u['name']}: {u['role']} -> {d['role']}")
    notify(uid, f"Your role was changed to {d['role']}", "role")
    return jsonify({"message": "Role updated"})


@app.route("/api/users/<int:uid>/block", methods=["POST"])
@auth("Admin")
def block_user(uid):
    d = body()
    blocked = 1 if d.get("blocked", True) else 0
    u = _target_user(uid)
    if u["id"] == g.user["id"]:
        raise ApiError("You cannot block yourself")
    ex("UPDATE users SET blocked=? WHERE id=?", (blocked, uid))
    if blocked:
        ex("DELETE FROM tokens WHERE user_id=?", (uid,))
    log(g.user, "User blocked" if blocked else "User unblocked", u["name"])
    return jsonify({"message": "User blocked" if blocked else "User unblocked"})


@app.route("/api/users/<int:uid>", methods=["DELETE"])
@auth("Admin")
def remove_user(uid):
    u = _target_user(uid)
    if u["id"] == g.user["id"]:
        raise ApiError("You cannot remove yourself")
    ex("UPDATE users SET deleted=1 WHERE id=?", (uid,))
    ex("DELETE FROM tokens WHERE user_id=?", (uid,))
    log(g.user, "User removed", u["name"])
    return jsonify({"message": "User removed"})


# ------------------------------------------------------------- 2. events
EVENT_SQL = """
SELECT e.*, u.name AS creator_name,
 (SELECT COUNT(*) FROM participations p WHERE p.event_id=e.id AND p.status='Joined') AS participant_count,
 (SELECT COUNT(*) FROM participations p WHERE p.event_id=e.id AND p.user_id=? AND p.status='Joined') AS joined_by_me
FROM events e JOIN users u ON u.id=e.creator_id
"""
URGENCIES = ["Low", "Medium", "High"]


def event_fields(d):
    need(d, "title", "description", "location", "event_date")
    if not re.match(r"^\d{4}-\d{2}-\d{2}$", d["event_date"].strip()):
        raise ApiError("Event date must look like YYYY-MM-DD")
    urgency = d.get("urgency") or "Medium"
    if urgency not in URGENCIES:
        raise ApiError("Urgency must be Low, Medium or High")
    return (
        d["title"].strip(), d["description"].strip(), d["location"].strip(),
        d["event_date"].strip(), (d.get("required_resources") or "").strip(), urgency,
        (d.get("district") or "").strip(), (d.get("area") or "").strip(),
    )


def decorate_events(rows, uid):
    """Adds version, joined_by_me (bool) and my_release_status to event rows."""
    latest = {}
    for r in qall("SELECT event_id, status FROM release_requests WHERE user_id=? ORDER BY id", (uid,)):
        latest[r["event_id"]] = r["status"]
    for r in rows:
        r["version"] = r["updated_at"]
        r["joined_by_me"] = bool(r["joined_by_me"])
        r["my_release_status"] = latest.get(r["id"])
    return rows


def get_event(eid, uid):
    e = qone(EVENT_SQL + " WHERE e.id=?", (uid, eid))
    if not e:
        raise ApiError("Event not found", 404)
    return decorate_events([e], uid)[0]


def create_event_core(user, d):
    t = event_fields(d)
    eid = ex(
        "INSERT INTO events(title,description,location,event_date,required_resources,urgency,"
        "district,area,status,creator_id,created_at,updated_at) VALUES(?,?,?,?,?,?,?,?,'Pending',?,?,?)",
        t + (user["id"], now(), now()),
    )
    log(user, "Event created", f"#{eid} {t[0]}")
    notify_roles(["Admin"], f"New event pending approval: {t[0]}", "event", exclude=user["id"])
    return eid


def update_event_core(user, eid, d, base_version=None):
    e = qone("SELECT * FROM events WHERE id=?", (eid,))
    if not e:
        raise ApiError("Event not found", 404)
    if e["creator_id"] != user["id"]:
        raise ApiError("Only the creator can edit this event", 403)
    if e["status"] not in ("Pending", "Rejected") or (base_version and e["updated_at"] != base_version):
        if base_version:
            raise ConflictError(
                f"Event changed on the server (now {e['status']}). Server version kept.",
                get_event(eid, user["id"]),
            )
        raise ApiError("Only Pending or Rejected events can be edited")
    t = event_fields(d)
    ex(
        "UPDATE events SET title=?,description=?,location=?,event_date=?,required_resources=?,"
        "urgency=?,district=?,area=?,status='Pending',reject_reason=NULL,updated_at=? WHERE id=?",
        t + (now(), eid),
    )
    log(user, "Event edited & resubmitted", f"#{eid} {t[0]}")
    notify_roles(["Admin"], f"Event resubmitted for approval: {t[0]}", "event", exclude=user["id"])
    return eid


@app.route("/api/events", methods=["GET", "POST"])
@auth()
def events():
    u = g.user
    if request.method == "POST":
        eid = create_event_core(u, body())
        return jsonify({"message": "Event submitted for approval", "event": get_event(eid, u["id"])}), 201

    where, args = [], [u["id"]]
    if request.args.get("mine"):
        where.append("e.creator_id=?")
        args.append(u["id"])
    else:
        st = request.args.get("status")
        if u["role"] == "Admin" and st:
            if st != "All":
                where.append("e.status=?")
                args.append(st)
        else:
            where.append("e.status='Approved'")
    q = (request.args.get("q") or "").strip()
    if q:
        where.append(
            "(e.title LIKE ? OR e.description LIKE ? OR e.location LIKE ? OR e.district LIKE ? "
            "OR e.area LIKE ? OR e.required_resources LIKE ?)"
        )
        args += ["%" + q + "%"] * 6
    # location search: any event whose place / district / area contains the text
    loc = (request.args.get("location") or "").strip()
    if loc:
        where.append("(e.location LIKE ? OR e.district LIKE ? OR e.area LIKE ?)")
        args += ["%" + loc + "%"] * 3
    # location-based filter (exact district, then area)
    dist = (request.args.get("district") or "").strip()
    if dist:
        where.append("(e.district=? COLLATE NOCASE OR (e.district='' AND e.location LIKE ?))")
        args += [dist, "%" + dist + "%"]
    area = (request.args.get("area") or "").strip()
    if area:
        where.append("(e.area=? COLLATE NOCASE OR (e.area='' AND e.location LIKE ?))")
        args += [area, "%" + area + "%"]
    # event-based filters (urgency, required resource, date)
    res = (request.args.get("resource") or "").strip()
    if res:
        where.append("e.required_resources LIKE ?")
        args.append("%" + res + "%")
    when = (request.args.get("when") or "").strip().lower()
    if when == "upcoming":
        where.append("e.event_date>=?")
        args.append(today())
    elif when == "past":
        where.append("e.event_date<?")
        args.append(today())
    urg = (request.args.get("urgency") or "").strip()
    if urg:
        where.append("e.urgency=?")
        args.append(urg)
    sql = EVENT_SQL + (" WHERE " + " AND ".join(where) if where else "") + " ORDER BY e.event_date, e.id DESC"
    rows = decorate_events(qall(sql, args), u["id"])
    return jsonify({"events": rows})


@app.route("/api/events/<int:eid>", methods=["GET", "PUT"])
@auth()
def event_one(eid):
    u = g.user
    if request.method == "PUT":
        update_event_core(u, eid, body())
        return jsonify({"message": "Event updated and resubmitted", "event": get_event(eid, u["id"])})
    e = get_event(eid, u["id"])
    if e["status"] != "Approved" and e["creator_id"] != u["id"] and u["role"] != "Admin":
        raise ApiError("You cannot view this event", 403)
    return jsonify({"event": e})


@app.route("/api/events/<int:eid>/review", methods=["POST"])
@auth("Admin")
def review_event(eid):
    d = body()
    dec = d.get("decision")
    if dec not in ("approve", "reject"):
        raise ApiError("Decision must be approve or reject")
    e = qone("SELECT * FROM events WHERE id=?", (eid,))
    if not e:
        raise ApiError("Event not found", 404)
    if e["status"] != "Pending":
        raise ApiError(f"Event is already {e['status']}")
    status = "Approved" if dec == "approve" else "Rejected"
    reason = (d.get("reason") or "").strip() or None
    ex(
        "UPDATE events SET status=?,reject_reason=?,reviewed_by=?,updated_at=? WHERE id=?",
        (status, reason if status == "Rejected" else None, g.user["id"], now(), eid),
    )
    log(g.user, f"Event {status.lower()}", f"#{eid} {e['title']}")
    msg = f"Your event '{e['title']}' was {status.lower()}"
    if reason and status == "Rejected":
        msg += f": {reason}"
    notify(e["creator_id"], msg, "event")
    return jsonify({"message": f"Event {status.lower()}", "event": get_event(eid, g.user["id"])})


# ----------------------------------------------------- 3. volunteer joining
def join_event_core(u, eid):
    if u["role"] != "Volunteer":
        raise ApiError("Only volunteers can join events", 403)
    e = qone("SELECT * FROM events WHERE id=?", (eid,))
    if not e or e["status"] != "Approved":
        raise ApiError("Only approved events can be joined", 400)
    p = qone("SELECT * FROM participations WHERE event_id=? AND user_id=?", (eid, u["id"]))
    if p and p["status"] == "Joined":
        raise ApiError("You have already joined this event", 409)
    if p:
        ex("UPDATE participations SET status='Joined', joined_at=? WHERE id=?", (now(), p["id"]))
    else:
        ex("INSERT INTO participations(event_id,user_id,status,joined_at) VALUES(?,?,'Joined',?)", (eid, u["id"], now()))
    log(u, "Volunteer joined event", f"#{eid} {e['title']}")
    if e["creator_id"] != u["id"]:
        notify(e["creator_id"], f"{u['name']} joined your event '{e['title']}'", "event")
    return eid


@app.route("/api/events/<int:eid>/join", methods=["POST"])
@auth("Volunteer")
def join_event(eid):
    join_event_core(g.user, eid)
    return jsonify({"message": "You joined the event", "event": get_event(eid, g.user["id"])})


@app.route("/api/events/<int:eid>/cancel-join", methods=["POST"])
@auth("Volunteer")
def cancel_join(eid):
    u = g.user
    p = qone("SELECT * FROM participations WHERE event_id=? AND user_id=? AND status='Joined'", (eid, u["id"]))
    if not p:
        raise ApiError("You have not joined this event", 400)
    ex("UPDATE participations SET status='Cancelled' WHERE id=?", (p["id"],))
    log(u, "Volunteer cancelled participation", f"event #{eid}")
    return jsonify({"message": "Participation cancelled", "event": get_event(eid, u["id"])})


@app.route("/api/my-joined-events")
@auth()
def my_joined():
    rows = qall(
        EVENT_SQL + " JOIN participations pp ON pp.event_id=e.id AND pp.user_id=? AND pp.status='Joined'"
        " ORDER BY e.event_date",
        (g.user["id"], g.user["id"]),
    )
    decorate_events(rows, g.user["id"])
    return jsonify({"events": rows})


@app.route("/api/events/<int:eid>/participants")
@auth()
def participants(eid):
    e = qone("SELECT * FROM events WHERE id=?", (eid,))
    if not e:
        raise ApiError("Event not found", 404)
    if g.user["role"] != "Admin" and e["creator_id"] != g.user["id"]:
        raise ApiError("Only the event creator or admin can see participants", 403)
    rows = qall(
        "SELECT u.id,u.name,u.email,u.phone,p.joined_at FROM participations p JOIN users u ON u.id=p.user_id "
        "WHERE p.event_id=? AND p.status='Joined' ORDER BY p.joined_at",
        (eid,),
    )
    return jsonify({"participants": rows})


# ------------------------------------------ 3b. volunteer release requests
RR_SQL = """
SELECT rr.*, e.title AS event_title, e.location AS event_location, e.event_date AS event_date,
 e.creator_id AS event_creator_id, u.name AS volunteer_name, u.phone AS volunteer_phone
FROM release_requests rr JOIN events e ON e.id=rr.event_id JOIN users u ON u.id=rr.user_id
"""


def get_release(rid, user):
    r = qone(RR_SQL + " WHERE rr.id=?", (rid,))
    if not r:
        raise ApiError("Release request not found", 404)
    return decorate_release([r], user)[0]


def decorate_release(rows, user):
    for r in rows:
        r["version"] = r["updated_at"]
        r["can_review"] = (
            r["status"] == "Pending" and r["user_id"] != user["id"]
            and (user["role"] == "Admin" or r["event_creator_id"] == user["id"])
        )
    return rows


def release_request_core(user, eid, reason):
    if user["role"] != "Volunteer":
        raise ApiError("Only volunteers can send release requests", 403)
    e = qone("SELECT * FROM events WHERE id=?", (eid,))
    if not e:
        raise ApiError("Event not found", 404)
    if not qone("SELECT id FROM participations WHERE event_id=? AND user_id=? AND status='Joined'", (eid, user["id"])):
        raise ApiError("You have not joined this event")
    if qone("SELECT id FROM release_requests WHERE event_id=? AND user_id=? AND status='Pending'", (eid, user["id"])):
        raise ApiError("A release request is already pending for this event", 409)
    reason = (reason or "").strip()
    if not reason:
        raise ApiError("Please write a reason for the release request")
    rid = ex(
        "INSERT INTO release_requests(event_id,user_id,reason,status,created_at,updated_at) VALUES(?,?,?,'Pending',?,?)",
        (eid, user["id"], reason, now(), now()),
    )
    log(user, "Release request sent", f"event #{eid} {e['title']}")
    msg = f"{user['name']} asked to be released from event '{e['title']}'"
    if e["creator_id"] != user["id"]:
        notify(e["creator_id"], msg, "release")
    notify_roles(["Admin"], msg, "release", exclude=e["creator_id"])
    return rid


@app.route("/api/events/<int:eid>/release-request", methods=["POST"])
@auth("Volunteer")
def release_request(eid):
    rid = release_request_core(g.user, eid, body().get("reason"))
    return jsonify({"message": "Release request sent", "release_request": get_release(rid, g.user)}), 201


@app.route("/api/release-requests")
@auth()
def release_requests():
    u = g.user
    scope = (request.args.get("scope") or "mine").strip()
    where, args = [], []
    if scope == "review":
        if u["role"] != "Admin":
            where.append("e.creator_id=? AND rr.user_id<>?")
            args += [u["id"], u["id"]]
    else:
        where.append("rr.user_id=?")
        args.append(u["id"])
    st = request.args.get("status")
    if st and st != "All":
        where.append("rr.status=?")
        args.append(st)
    sql = RR_SQL + (" WHERE " + " AND ".join(where) if where else "") + " ORDER BY (rr.status='Pending') DESC, rr.id DESC"
    return jsonify({"release_requests": decorate_release(qall(sql, args), u)})


@app.route("/api/release-requests/<int:rid>/review", methods=["POST"])
@auth()
def review_release(rid):
    u = g.user
    d = body()
    dec = d.get("decision")
    if dec not in ("approve", "reject"):
        raise ApiError("Decision must be approve or reject")
    r = get_release(rid, u)
    if r["user_id"] == u["id"]:
        raise ApiError("You cannot review your own request", 403)
    if u["role"] != "Admin" and r["event_creator_id"] != u["id"]:
        raise ApiError("Only the event creator or admin can review this request", 403)
    if r["status"] != "Pending":
        raise ApiError(f"Request is already {r['status']}", 409)
    status = "Approved" if dec == "approve" else "Rejected"
    note = (d.get("note") or "").strip() or None
    ex(
        "UPDATE release_requests SET status=?,review_note=?,reviewed_by=?,updated_at=? WHERE id=?",
        (status, note, u["id"], now(), rid),
    )
    if status == "Approved":
        ex(
            "UPDATE participations SET status='Released' WHERE event_id=? AND user_id=? AND status='Joined'",
            (r["event_id"], r["user_id"]),
        )
    log(u, f"Release request {status.lower()}", f"#{rid} {r['volunteer_name']} - {r['event_title']}")
    msg = f"Your release request for '{r['event_title']}' was {status.lower()}"
    if note:
        msg += f": {note}"
    notify(r["user_id"], msg, "release")
    return jsonify({"message": f"Release request {status.lower()}", "release_request": get_release(rid, u)})


@app.route("/api/release-requests/<int:rid>/cancel", methods=["POST"])
@auth("Volunteer")
def cancel_release(rid):
    r = qone("SELECT * FROM release_requests WHERE id=? AND user_id=?", (rid, g.user["id"]))
    if not r:
        raise ApiError("Release request not found", 404)
    if r["status"] != "Pending":
        raise ApiError(f"Only Pending requests can be cancelled (now {r['status']})")
    ex("UPDATE release_requests SET status='Cancelled', updated_at=? WHERE id=?", (now(), rid))
    log(g.user, "Release request cancelled", f"#{rid}")
    return jsonify({"message": "Release request cancelled", "release_request": get_release(rid, g.user)})


# ----------------------------------------------- 5/6. resources & inventory
def reserved_for(rid):
    r = qone("SELECT COALESCE(SUM(quantity),0) AS s FROM allocations WHERE resource_id=? AND delivered=0", (rid,))
    return r["s"]


def resource_row(r, staff):
    out = {"id": r["id"], "name": r["name"], "unit": r["unit"]}
    if staff:
        res = reserved_for(r["id"])
        out.update({"stock": r["stock"], "reserved": res, "available": r["stock"] - res})
    return out


@app.route("/api/resources", methods=["GET", "POST"])
@auth()
def resources():
    staff = g.user["role"] in ("Manager", "Admin")
    if request.method == "POST":
        if g.user["role"] != "Manager":
            raise ApiError("Only the warehouse manager can add resources", 403)
        d = body()
        need(d, "name")
        name = d["name"].strip()
        if qone("SELECT id FROM resources WHERE name=? COLLATE NOCASE", (name,)):
            raise ApiError("This resource already exists", 409)
        rid = ex("INSERT INTO resources(name,unit) VALUES(?,?)", (name, (d.get("unit") or "pcs").strip()))
        log(g.user, "Resource added", name)
        return jsonify({"resource": resource_row(qone("SELECT * FROM resources WHERE id=?", (rid,)), True)}), 201
    rows = qall("SELECT * FROM resources ORDER BY name")
    return jsonify({"resources": [resource_row(r, staff) for r in rows]})


@app.route("/api/resources/<int:rid>", methods=["PUT"])
@auth("Manager")
def update_resource(rid):
    r = qone("SELECT * FROM resources WHERE id=?", (rid,))
    if not r:
        raise ApiError("Resource not found", 404)
    d = body()
    name = (d.get("name") or r["name"]).strip()
    unit = (d.get("unit") or r["unit"]).strip()
    dup = qone("SELECT id FROM resources WHERE name=? COLLATE NOCASE AND id<>?", (name, rid))
    if dup:
        raise ApiError("Another resource already uses this name", 409)
    ex("UPDATE resources SET name=?,unit=? WHERE id=?", (name, unit, rid))
    log(g.user, "Resource updated", f"{r['name']} -> {name} ({unit})")
    return jsonify({"resource": resource_row(qone("SELECT * FROM resources WHERE id=?", (rid,)), True)})


@app.route("/api/inventory/in", methods=["POST"])
@auth("Manager")
def stock_in():
    d = body()
    need(d, "resource_id", "quantity")
    qty = to_int(d["quantity"], "quantity")
    r = qone("SELECT * FROM resources WHERE id=?", (d["resource_id"],))
    if not r:
        raise ApiError("Resource not found", 404)
    ex("UPDATE resources SET stock=stock+? WHERE id=?", (qty, r["id"]))
    ex(
        "INSERT INTO stock_in(resource_id,quantity,note,recorded_by,created_at) VALUES(?,?,?,?,?)",
        (r["id"], qty, d.get("note") or "", g.user["id"], now()),
    )
    log(g.user, "Stock received", f"{r['name']} +{qty}")
    return jsonify({"message": "Stock recorded", "resource": resource_row(qone("SELECT * FROM resources WHERE id=?", (r["id"],)), True)})


@app.route("/api/inventory")
@auth("Manager", "Admin")
def inventory():
    rows = qall("SELECT * FROM resources ORDER BY name")
    return jsonify({"inventory": [resource_row(r, True) for r in rows]})


@app.route("/api/inventory/report")
@auth("Manager", "Admin")
def stock_report():
    rows = [resource_row(r, True) for r in qall("SELECT * FROM resources ORDER BY name")]
    for r in rows:
        r["total_received"] = qone("SELECT COALESCE(SUM(quantity),0) AS s FROM stock_in WHERE resource_id=?", (r["id"],))["s"]
        r["total_delivered"] = qone("SELECT COALESCE(SUM(delivered_quantity),0) AS s FROM distributions WHERE resource_id=?", (r["id"],))["s"]
    recent = qall(
        "SELECT s.*, r.name AS resource_name, u.name AS recorded_by_name FROM stock_in s "
        "JOIN resources r ON r.id=s.resource_id JOIN users u ON u.id=s.recorded_by ORDER BY s.id DESC LIMIT 20"
    )
    return jsonify({"report": rows, "recent_incoming": recent, "generated_at": now()})


# --------------------------------------------- 4/7/8. requests, allocation
REQ_SQL = """
SELECT r.*, u.name AS victim_name, u.phone AS victim_phone, rs.name AS resource_name, rs.unit AS unit,
 a.id AS allocation_id, a.quantity AS allocated_quantity, a.delivered AS delivered_flag,
 (SELECT d.delivered_quantity FROM distributions d WHERE d.request_id=r.id ORDER BY d.id DESC LIMIT 1) AS delivered_quantity,
 (SELECT d.delivered_date FROM distributions d WHERE d.request_id=r.id ORDER BY d.id DESC LIMIT 1) AS delivered_date
FROM relief_requests r JOIN users u ON u.id=r.victim_id JOIN resources rs ON rs.id=r.resource_id
LEFT JOIN allocations a ON a.request_id=r.id
"""


def get_request(rid):
    r = qone(REQ_SQL + " WHERE r.id=?", (rid,))
    if not r:
        raise ApiError("Request not found", 404)
    r["version"] = r["updated_at"]
    return r


def create_request_core(user, d):
    if user["role"] not in ("Victim", "Volunteer"):
        raise ApiError("Only victims and volunteers can submit relief requests", 403)
    need(d, "location", "resource_id", "quantity")
    qty = to_int(d["quantity"], "quantity")
    res = qone("SELECT * FROM resources WHERE id=?", (d["resource_id"],))
    if not res:
        raise ApiError("Selected resource no longer exists", 400)
    rid = ex(
        "INSERT INTO relief_requests(victim_id,location,district,area,resource_id,quantity,note,status,created_at,updated_at) "
        "VALUES(?,?,?,?,?,?,?,'Pending',?,?)",
        (user["id"], d["location"].strip(), (d.get("district") or "").strip(), (d.get("area") or "").strip(),
         res["id"], qty, (d.get("note") or "").strip(), now(), now()),
    )
    log(user, "Relief request submitted", f"#{rid} {res['name']} x{qty}")
    notify_roles(["Admin", "Manager"], f"New relief request #{rid}: {qty} {res['name']} from {user['name']}", "request")
    return rid


def cancel_request_core(user, rid):
    r = qone("SELECT * FROM relief_requests WHERE id=?", (rid,))
    if not r or r["victim_id"] != user["id"]:
        raise ApiError("Request not found", 404)
    if r["status"] != "Pending":
        raise ApiError(f"Only Pending requests can be cancelled (now {r['status']})")
    ex("UPDATE relief_requests SET status='Cancelled', updated_at=? WHERE id=?", (now(), rid))
    log(user, "Relief request cancelled", f"#{rid}")
    return rid


@app.route("/api/requests", methods=["GET", "POST"])
@auth("Victim", "Volunteer", "Manager", "Admin")
def requests_ep():
    u = g.user
    if request.method == "POST":
        rid = create_request_core(u, body())
        return jsonify({"message": "Request submitted", "request": get_request(rid)}), 201
    where, args = [], []
    if u["role"] in ("Victim", "Volunteer"):
        where.append("r.victim_id=?")
        args.append(u["id"])
    st = request.args.get("status")
    if st and st != "All":
        where.append("r.status=?")
        args.append(st)
    sql = REQ_SQL + (" WHERE " + " AND ".join(where) if where else "") + " ORDER BY r.id DESC"
    rows = qall(sql, args)
    for r in rows:
        r["version"] = r["updated_at"]
    return jsonify({"requests": rows})


@app.route("/api/requests/<int:rid>/cancel", methods=["POST"])
@auth("Victim", "Volunteer")
def cancel_request(rid):
    cancel_request_core(g.user, rid)
    return jsonify({"message": "Request cancelled", "request": get_request(rid)})


@app.route("/api/requests/<int:rid>/review", methods=["POST"])
@auth("Admin", "Manager")
def review_request(rid):
    d = body()
    dec = d.get("decision")
    if dec not in ("approve", "reject"):
        raise ApiError("Decision must be approve or reject")
    r = get_request(rid)
    if r["status"] != "Pending":
        raise ApiError(f"Request is already {r['status']}")
    status = "Approved" if dec == "approve" else "Rejected"
    ex("UPDATE relief_requests SET status=?, updated_at=? WHERE id=?", (status, now(), rid))
    log(g.user, f"Request {status.lower()}", f"#{rid} {r['resource_name']} x{r['quantity']}")
    notify(r["victim_id"], f"Your relief request #{rid} ({r['resource_name']}) was {status.lower()}", "request")
    return jsonify({"message": f"Request {status.lower()}", "request": get_request(rid)})


@app.route("/api/requests/<int:rid>/allocate", methods=["POST"])
@auth("Manager")
def allocate(rid):
    d = body()
    r = get_request(rid)
    if r["allocation_id"]:
        raise ApiError("This request has already been allocated (duplicate allocation blocked)", 409)
    if r["status"] != "Approved":
        raise ApiError(f"Only Approved requests can be allocated (now {r['status']})")
    qty = to_int(d.get("quantity") or r["quantity"], "quantity")
    if qty > r["quantity"]:
        raise ApiError(f"Cannot allocate more than requested ({r['quantity']})")
    res = qone("SELECT * FROM resources WHERE id=?", (r["resource_id"],))
    available = res["stock"] - reserved_for(res["id"])
    if qty > available:
        raise ApiError(f"Insufficient stock: only {available} {res['unit']} of {res['name']} available")
    try:
        ex(
            "INSERT INTO allocations(request_id,resource_id,quantity,allocated_by,created_at) VALUES(?,?,?,?,?)",
            (rid, res["id"], qty, g.user["id"], now()),
        )
    except sqlite3.IntegrityError:
        raise ApiError("This request has already been allocated (duplicate allocation blocked)", 409)
    ex("UPDATE relief_requests SET status='Allocated', updated_at=? WHERE id=?", (now(), rid))
    log(g.user, "Resources allocated", f"request #{rid}: {qty} {res['name']}")
    notify(r["victim_id"], f"Relief request #{rid}: {qty} {res['name']} allocated, delivery coming soon", "request")
    return jsonify({"message": "Resources allocated", "request": get_request(rid)})


@app.route("/api/requests/<int:rid>/deliver", methods=["POST"])
@auth("Manager")
def deliver(rid):
    d = body()
    r = get_request(rid)
    if r["status"] == "Delivered":
        raise ApiError("This request is already delivered", 409)
    if r["status"] != "Allocated" or not r["allocation_id"]:
        raise ApiError("Request must be allocated before delivery")
    qty = to_int(d.get("delivered_quantity") or r["allocated_quantity"], "delivered_quantity")
    if qty > r["allocated_quantity"]:
        raise ApiError(f"Delivered quantity cannot exceed allocated quantity ({r['allocated_quantity']})")
    date = (d.get("delivered_date") or today()).strip()
    if not re.match(r"^\d{4}-\d{2}-\d{2}$", date):
        raise ApiError("Delivery date must look like YYYY-MM-DD")
    res = qone("SELECT * FROM resources WHERE id=?", (r["resource_id"],))
    if res["stock"] < qty:
        raise ApiError("Stock is lower than delivered quantity")
    ex(
        "INSERT INTO distributions(allocation_id,request_id,resource_id,delivered_quantity,delivered_date,recorded_by,created_at) "
        "VALUES(?,?,?,?,?,?,?)",
        (r["allocation_id"], rid, res["id"], qty, date, g.user["id"], now()),
    )
    ex("UPDATE resources SET stock=stock-? WHERE id=?", (qty, res["id"]))
    ex("UPDATE allocations SET delivered=1 WHERE id=?", (r["allocation_id"],))
    ex("UPDATE relief_requests SET status='Delivered', updated_at=? WHERE id=?", (now(), rid))
    log(g.user, "Delivery recorded", f"request #{rid}: {qty} {res['name']} on {date}")
    notify(r["victim_id"], f"Your requested relief (#{rid}: {qty} {res['name']}) has been delivered", "delivery")
    return jsonify({"message": "Delivery recorded, stock deducted", "request": get_request(rid)})


# ----------------------------------------------- 9/10. activity, notifications
@app.route("/api/activity")
@auth("Admin")
def activity():
    rows = qall("SELECT * FROM activity_log ORDER BY id DESC LIMIT 200")
    return jsonify({"activity": rows})


@app.route("/api/notifications")
@auth()
def notifications():
    rows = qall("SELECT * FROM notifications WHERE user_id=? ORDER BY id DESC LIMIT 100", (g.user["id"],))
    for r in rows:
        r["is_read"] = bool(r["is_read"])
    unread = sum(1 for r in rows if not r["is_read"])
    return jsonify({"notifications": rows, "unread": unread})


@app.route("/api/notifications/<int:nid>/read", methods=["POST"])
@auth()
def read_notification(nid):
    ex("UPDATE notifications SET is_read=1 WHERE id=? AND user_id=?", (nid, g.user["id"]))
    return jsonify({"message": "Marked as read"})


@app.route("/api/notifications/read-all", methods=["POST"])
@auth()
def read_all():
    ex("UPDATE notifications SET is_read=1 WHERE user_id=?", (g.user["id"],))
    return jsonify({"message": "All marked as read"})


# ------------------------------------------------------ 12. dashboard/reports
@app.route("/api/dashboard")
@auth("Admin")
def dashboard():
    def c(sql, a=()):
        return qone(sql, a)["n"]

    return jsonify({
        "pending_events": c("SELECT COUNT(*) AS n FROM events WHERE status='Pending'"),
        "pending_requests": c("SELECT COUNT(*) AS n FROM relief_requests WHERE status='Pending'"),
        "pending_release_requests": c("SELECT COUNT(*) AS n FROM release_requests WHERE status='Pending'"),
        "total_users": c("SELECT COUNT(*) AS n FROM users WHERE deleted=0"),
        "blocked_users": c("SELECT COUNT(*) AS n FROM users WHERE deleted=0 AND blocked=1"),
        "approved_events": c("SELECT COUNT(*) AS n FROM events WHERE status='Approved'"),
        "delivered_requests": c("SELECT COUNT(*) AS n FROM relief_requests WHERE status='Delivered'"),
        "users_by_role": qall("SELECT role, COUNT(*) AS n FROM users WHERE deleted=0 GROUP BY role"),
    })


@app.route("/api/reports")
@auth("Admin")
def reports():
    return jsonify({
        "generated_at": now(),
        "events_by_status": qall("SELECT status, COUNT(*) AS n FROM events GROUP BY status"),
        "requests_by_status": qall("SELECT status, COUNT(*) AS n FROM relief_requests GROUP BY status"),
        "resources": [resource_row(r, True) for r in qall("SELECT * FROM resources ORDER BY name")],
        "distributions": qall(
            "SELECT d.id, d.request_id, rs.name AS resource_name, rs.unit, d.delivered_quantity, d.delivered_date "
            "FROM distributions d JOIN resources rs ON rs.id=d.resource_id ORDER BY d.id DESC LIMIT 50"),
        "participation": qall(
            "SELECT e.id, e.title, COUNT(p.id) AS volunteers FROM events e "
            "LEFT JOIN participations p ON p.event_id=e.id AND p.status='Joined' "
            "WHERE e.status='Approved' GROUP BY e.id ORDER BY volunteers DESC"),
    })


# ---------------------------------------------------------------- 11. sync
@app.route("/api/sync", methods=["POST"])
@auth()
def sync():
    """Receive offline actions. Each: {client_id, type, payload, base_version}
    Returns per-action status: Synced | Conflict | Failed. Idempotent on client_id."""
    actions = body().get("actions") or []
    results = []
    for a in actions:
        cid = str(a.get("client_id") or "")
        if not cid:
            results.append({"client_id": cid, "status": "Failed", "message": "Missing client_id"})
            continue
        prev = qone("SELECT result FROM sync_log WHERE client_id=? AND user_id=?", (cid, g.user["id"]))
        if prev:
            res = json.loads(prev["result"])
            res["message"] = "Already synced earlier (duplicate ignored)"
            results.append(res)
            continue
        payload = a.get("payload") or {}
        typ = a.get("type")
        res = {"client_id": cid, "type": typ}
        try:
            if typ == "create_event":
                res.update(status="Synced", server_id=create_event_core(g.user, payload), message="Event created on server")
            elif typ == "update_event":
                eid = update_event_core(g.user, int(payload.get("id", 0)), payload, a.get("base_version"))
                res.update(status="Synced", server_id=eid, message="Event update applied")
            elif typ == "join_event":
                eid = join_event_core(g.user, int(payload.get("id", 0)))
                res.update(status="Synced", server_id=eid, message="Event joined on server")
            elif typ == "release_request":
                rid = release_request_core(g.user, int(payload.get("id", 0)), payload.get("reason"))
                res.update(status="Synced", server_id=rid, message="Release request sent to server")
            elif typ == "create_request":
                res.update(status="Synced", server_id=create_request_core(g.user, payload), message="Request created on server")
            elif typ == "cancel_request":
                rid = int(payload.get("id", 0))
                cur = qone("SELECT status FROM relief_requests WHERE id=?", (rid,))
                if cur and cur["status"] != "Pending":
                    raise ConflictError(f"Request is already {cur['status']} on the server. Server version kept.", get_request(rid))
                cancel_request_core(g.user, rid)
                res.update(status="Synced", server_id=rid, message="Request cancelled")
            else:
                raise ApiError("Unknown action type")
        except ConflictError as e:
            res.update(status="Conflict", message=e.message, server=e.server)
        except ApiError as e:
            res.update(status="Failed", message=e.message)
        except (ValueError, TypeError) as e:
            res.update(status="Failed", message="Invalid data: " + str(e))
        ex("INSERT INTO sync_log(client_id,user_id,result,created_at) VALUES(?,?,?,?)",
           (cid, g.user["id"], json.dumps(res), now()))
        if res["status"] in ("Synced", "Conflict"):
            log(g.user, f"Offline action {res['status'].lower()}", f"{typ} ({cid[:8]})")
        results.append(res)
    return jsonify({"results": results, "synced_at": now()})


# ---------------------------------------------------------------- startup
def seed():
    if qone("SELECT COUNT(*) AS n FROM users")["n"] > 0:
        return
    def mk(name, email, phone, pw, role):
        return ex(
            "INSERT INTO users(name,email,phone,password_hash,role,created_at) VALUES(?,?,?,?,?,?)",
            (name, email, phone, generate_password_hash(pw), role, now()),
        )
    admin = mk("Admin User", "admin@relief.com", "01700000001", "admin123", "Admin")
    mk("Warehouse Manager", "manager@relief.com", "01700000002", "manager123", "Manager")
    vol = mk("Volunteer Rafi", "volunteer@relief.com", "01700000003", "vol123", "Volunteer")
    mk("Victim Karim", "victim@relief.com", "01700000004", "victim123", "Victim")
    for n, u, s in [("Rice", "kg", 500), ("Drinking Water", "bottle", 300), ("Medicine Kit", "kit", 80), ("Blanket", "pcs", 120)]:
        ex("INSERT INTO resources(name,unit,stock) VALUES(?,?,?)", (n, u, s))
    for t, dsc, loc, dt, rr, urg, dist, area in [
        ("Flood relief distribution - Sylhet", "Distribute food packs to flood affected families.", "Sylhet Sadar, Sylhet", "2026-12-05", "Rice, Water", "High", "Sylhet", "Sylhet Sadar"),
        ("Medical camp - Cox's Bazar", "Free medical camp for cyclone victims.", "Cox's Bazar Sadar, Cox's Bazar", "2026-12-12", "Medicine Kit", "Medium", "Cox's Bazar", "Cox's Bazar Sadar"),
        ("Winter clothes drive - Khilgaon", "Collect and hand out warm clothes.", "Khilgaon, Dhaka", "2026-12-15", "Blanket", "Medium", "Dhaka", "Khilgaon"),
        ("Flood shelter support - Cumilla", "Help families staying in flood shelters.", "Cumilla Sadar, Cumilla", "2026-12-18", "Rice, Drinking Water", "Medium", "Cumilla", "Cumilla Sadar"),
    ]:
        ex(
            "INSERT INTO events(title,description,location,event_date,required_resources,urgency,district,area,status,creator_id,reviewed_by,created_at,updated_at) "
            "VALUES(?,?,?,?,?,?,?,?,'Approved',?,?,?,?)",
            (t, dsc, loc, dt, rr, urg, dist, area, vol, admin, now(), now()),
        )
    ex(
        "INSERT INTO events(title,description,location,event_date,required_resources,urgency,district,area,status,creator_id,created_at,updated_at) "
        "VALUES(?,?,?,?,?,?,?,?,'Pending',?,?,?)",
        ("Blanket drive - Rangpur", "Winter blanket collection and distribution.", "Rangpur Sadar, Rangpur", "2026-12-20", "Blanket", "Low", "Rangpur", "Rangpur Sadar", vol, now(), now()),
    )


def migrate(con):
    """Upgrade an existing relief.db created before district/area existed."""
    for table in ("events", "relief_requests"):
        cols = [r[1] for r in con.execute(f"PRAGMA table_info({table})")]
        for col in ("district", "area"):
            if col not in cols:
                con.execute(f"ALTER TABLE {table} ADD COLUMN {col} TEXT NOT NULL DEFAULT ''")
        # old rows only have free-text location: fill district when a district name appears in it
        for row in con.execute(f"SELECT id, location FROM {table} WHERE district=''").fetchall():
            low = (row[1] or "").lower()
            for dn in DISTRICTS:
                if dn.lower() in low:
                    con.execute(f"UPDATE {table} SET district=? WHERE id=?", (dn, row[0]))
                    break
    con.commit()


def init_db():
    con = sqlite3.connect(app.config["DB_PATH"])
    con.executescript(SCHEMA)
    migrate(con)
    con.close()
    with app.app_context():
        seed()


if __name__ == "__main__":
    init_db()
    print("Demo logins: admin@relief.com/admin123  manager@relief.com/manager123  "
          "volunteer@relief.com/vol123  victim@relief.com/victim123")
    app.run(host="0.0.0.0", port=8000, debug=False)
