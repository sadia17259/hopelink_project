"""Smoke test of the whole workflow. Run: python test_api.py"""
import os, tempfile

os.environ["RELIEF_DB"] = os.path.join(tempfile.mkdtemp(), "t.db")
import app as A

A.init_db()
c = A.app.test_client()


def call(method, path, token=None, data=None, expect=None):
    h = {"Authorization": "Bearer " + token} if token else {}
    r = getattr(c, method)(path, json=data, headers=h)
    j = r.get_json()
    if expect is not None and r.status_code != expect:
        raise AssertionError(f"{method} {path} -> {r.status_code} (want {expect}) {j}")
    return j


def login(email, pw):
    return call("post", "/api/login", data={"email": email, "password": pw}, expect=200)["token"]


adm, mgr = login("admin@relief.com", "admin123"), login("manager@relief.com", "manager123")
vol, vic = login("volunteer@relief.com", "vol123"), login("victim@relief.com", "victim123")

# 1 users
call("post", "/api/register", data={"name": "T", "email": "t@x.com", "phone": "1", "password": "secret1", "role": "Volunteer"}, expect=201)
call("post", "/api/register", data={"name": "T", "email": "t@x.com", "phone": "1", "password": "secret1"}, expect=409)
call("post", "/api/register", data={"name": "T", "email": "a@x.com", "phone": "1", "password": "secret1", "role": "Admin"}, expect=400)
t = login("t@x.com", "secret1")
call("put", "/api/profile", t, {"name": "T2", "phone": "9"}, expect=200)
assert call("get", "/api/profile", t)["user"]["name"] == "T2"
call("post", "/api/change-password", t, {"old_password": "secret1", "new_password": "newpass1"}, expect=200)
login("t@x.com", "newpass1")
call("get", "/api/users", vol, expect=403)
users = call("get", "/api/users", adm, expect=200)["users"]
tid = [u for u in users if u["email"] == "t@x.com"][0]["id"]
call("put", f"/api/users/{tid}/role", adm, {"role": "Manager"}, expect=200)
call("post", f"/api/users/{tid}/block", adm, {"blocked": True}, expect=200)
call("post", "/api/login", data={"email": "t@x.com", "password": "newpass1"}, expect=403)
call("post", f"/api/users/{tid}/block", adm, {"blocked": False}, expect=200)
login("t@x.com", "newpass1")
call("delete", f"/api/users/{tid}", adm, expect=200)
call("post", "/api/login", data={"email": "t@x.com", "password": "newpass1"}, expect=403)

# 2 events
e = call("post", "/api/events", vic, {"title": "My event", "description": "d", "location": "Dhaka", "event_date": "2026-12-30", "required_resources": "Rice"}, expect=201)["event"]
assert e["status"] == "Pending"
assert all(x["id"] != e["id"] for x in call("get", "/api/events", vol)["events"])
call("get", f"/api/events/{e['id']}", vol, expect=403)
call("put", f"/api/events/{e['id']}", vic, {"title": "My event v2", "description": "d", "location": "Dhaka", "event_date": "2026-12-30"}, expect=200)
call("post", f"/api/events/{e['id']}/review", vol, {"decision": "approve"}, expect=403)
call("post", f"/api/events/{e['id']}/review", adm, {"decision": "reject", "reason": "need more info"}, expect=200)
assert call("get", f"/api/events/{e['id']}", vic)["event"]["status"] == "Rejected"
call("put", f"/api/events/{e['id']}", vic, {"title": "My event v3", "description": "d", "location": "Dhaka", "event_date": "2026-12-30"}, expect=200)
call("post", f"/api/events/{e['id']}/review", adm, {"decision": "approve"}, expect=200)
call("put", f"/api/events/{e['id']}", vic, {"title": "x", "description": "d", "location": "Dhaka", "event_date": "2026-12-30"}, expect=400)
feed = call("get", "/api/events?q=v3", vol)["events"]
assert len(feed) == 1 and call("get", "/api/events?location=sylhet", vol)["events"]
assert len(call("get", "/api/events?urgency=High", vol)["events"]) == 1
assert len(call("get", "/api/events?status=Pending", adm)["events"]) == 1

# 3 join
call("post", f"/api/events/{e['id']}/join", vic, expect=403)
call("post", f"/api/events/{e['id']}/join", vol, expect=200)
call("post", f"/api/events/{e['id']}/join", vol, expect=409)
assert len(call("get", "/api/my-joined-events", vol)["events"]) == 1
assert len(call("get", f"/api/events/{e['id']}/participants", vic, expect=200)["participants"]) == 1
call("get", f"/api/events/{e['id']}/participants", vol, expect=403)
call("post", f"/api/events/{e['id']}/cancel-join", vol, expect=200)
assert len(call("get", "/api/my-joined-events", vol)["events"]) == 0
call("post", f"/api/events/{e['id']}/join", vol, expect=200)

# 5/6 resources + inventory
call("post", "/api/resources", vol, {"name": "Tent"}, expect=403)
tent = call("post", "/api/resources", mgr, {"name": "Tent", "unit": "pcs"}, expect=201)["resource"]
call("put", f"/api/resources/{tent['id']}", mgr, {"name": "Tent Large", "unit": "pcs"}, expect=200)
call("post", "/api/inventory/in", mgr, {"resource_id": tent["id"], "quantity": 10}, expect=200)
inv = {r["name"]: r for r in call("get", "/api/inventory", adm, expect=200)["inventory"]}
assert inv["Tent Large"]["stock"] == 10
call("get", "/api/inventory", vic, expect=403)
call("get", "/api/inventory/report", adm, expect=200)

# 4/7/8 request -> allocate -> deliver
rice = [r for r in call("get", "/api/resources", vic)["resources"] if r["name"] == "Rice"][0]
assert "stock" not in rice
req = call("post", "/api/requests", vic, {"location": "Sylhet", "resource_id": rice["id"], "quantity": 50}, expect=201)["request"]
call("post", "/api/requests", mgr, {"location": "x", "resource_id": rice["id"], "quantity": 5}, expect=403)
call("post", f"/api/requests/{req['id']}/allocate", mgr, expect=400)  # not approved
call("post", f"/api/requests/{req['id']}/review", mgr, {"decision": "approve"}, expect=200)
call("post", f"/api/requests/{req['id']}/allocate", mgr, expect=200)
call("post", f"/api/requests/{req['id']}/allocate", mgr, expect=409)  # duplicate
call("post", f"/api/requests/{req['id']}/cancel", vic, expect=400)
big = call("post", "/api/requests", vic, {"location": "Sylhet", "resource_id": rice["id"], "quantity": 9999}, expect=201)["request"]
call("post", f"/api/requests/{big['id']}/review", adm, {"decision": "approve"}, expect=200)
r = call("post", f"/api/requests/{big['id']}/allocate", mgr, expect=400)
assert "Insufficient" in r["error"], r
call("post", f"/api/requests/{big['id']}/deliver", mgr, expect=400)
cr = call("post", "/api/requests", vic, {"location": "x", "resource_id": rice["id"], "quantity": 1}, expect=201)["request"]
call("post", f"/api/requests/{cr['id']}/cancel", vic, expect=200)
d = call("post", f"/api/requests/{req['id']}/deliver", mgr, {"delivered_quantity": 50, "delivered_date": "2026-11-20"}, expect=200)["request"]
assert d["status"] == "Delivered"
inv = {r["name"]: r for r in call("get", "/api/inventory", mgr)["inventory"]}
assert inv["Rice"]["stock"] == 450, inv["Rice"]
call("post", f"/api/requests/{req['id']}/deliver", mgr, expect=409)
assert len(call("get", "/api/requests", vic)["requests"]) == 3
assert len(call("get", "/api/requests?status=Pending", mgr)["requests"]) == 0

# 9/10 logs + notifications
acts = [a["action"] for a in call("get", "/api/activity", adm, expect=200)["activity"]]
for need_ in ["Event approved", "Event rejected", "Role changed", "User blocked", "Delivery recorded", "Resources allocated"]:
    assert need_ in acts, need_
call("get", "/api/activity", vol, expect=403)
n = call("get", "/api/notifications", vic)
assert n["unread"] > 0 and any("delivered" in x["message"] for x in n["notifications"])
call("post", f"/api/notifications/{n['notifications'][0]['id']}/read", vic, expect=200)
assert call("get", "/api/notifications", vic)["unread"] == n["unread"] - 1
call("post", "/api/notifications/read-all", vic, expect=200)
assert call("get", "/api/notifications", vic)["unread"] == 0
assert call("get", "/api/notifications", adm)["unread"] >= 1

# 12 dashboard / reports
dsh = call("get", "/api/dashboard", adm, expect=200)
assert "pending_events" in dsh and dsh["total_users"] >= 4
rep = call("get", "/api/reports", adm, expect=200)
assert rep["distributions"] and rep["participation"]
call("get", "/api/dashboard", vol, expect=403)

# 11 sync
ev2 = call("post", "/api/events", vic, {"title": "Offline base", "description": "d", "location": "L", "event_date": "2026-12-31"}, expect=201)["event"]
acts = [
    {"client_id": "c1", "type": "create_event", "payload": {"title": "Offline ev", "description": "d", "location": "L", "event_date": "2026-12-31"}},
    {"client_id": "c2", "type": "create_request", "payload": {"location": "L", "resource_id": rice["id"], "quantity": 3}},
    {"client_id": "c3", "type": "update_event", "payload": dict(id=ev2["id"], title="Offline edit", description="d", location="L", event_date="2026-12-31"), "base_version": ev2["version"]},
]
res = call("post", "/api/sync", vic, {"actions": acts}, expect=200)["results"]
assert [x["status"] for x in res] == ["Synced"] * 3, res
res = call("post", "/api/sync", vic, {"actions": acts[:2]}, expect=200)["results"]
assert all("duplicate" in x["message"] for x in res)
# conflict: admin approves, then stale edit syncs
call("post", f"/api/events/{ev2['id']}/review", adm, {"decision": "approve"}, expect=200)
res = call("post", "/api/sync", vic, {"actions": [{"client_id": "c4", "type": "update_event", "payload": dict(id=ev2["id"], title="Stale", description="d", location="L", event_date="2026-12-31"), "base_version": ev2["version"]}]})["results"]
assert res[0]["status"] == "Conflict" and res[0]["server"]["status"] == "Approved", res
res = call("post", "/api/sync", vic, {"actions": [{"client_id": "c5", "type": "create_request", "payload": {"location": "L", "resource_id": 9999, "quantity": 3}}]})["results"]
assert res[0]["status"] == "Failed"

# 13 location (district -> area), search and filters
ek = call("post", "/api/events", vol, {"title": "Khilgaon drive", "description": "d", "location": "Road 5, Khilgaon, Dhaka", "district": "Dhaka", "area": "Khilgaon", "event_date": "2026-12-25", "required_resources": "Blanket, Rice", "urgency": "High"}, expect=201)["event"]
assert ek["district"] == "Dhaka" and ek["area"] == "Khilgaon"
call("post", f"/api/events/{ek['id']}/review", adm, {"decision": "approve"}, expect=200)
ec = call("post", "/api/events", vol, {"title": "Cumilla aid", "description": "d", "location": "Cumilla Sadar, Cumilla", "district": "Cumilla", "area": "Cumilla Sadar", "event_date": "2026-12-26", "required_resources": "Water", "urgency": "Low"}, expect=201)["event"]
call("post", f"/api/events/{ec['id']}/review", adm, {"decision": "approve"}, expect=200)
ids = lambda q: sorted(x["id"] for x in call("get", "/api/events?" + q, vic, expect=200)["events"])
assert ek["id"] in ids("location=khilgaon") and ec["id"] not in ids("location=khilgaon")   # search by place
assert ek["id"] in ids("location=dhaka") and ec["id"] not in ids("location=dhaka")
assert ec["id"] in ids("district=Cumilla") and ek["id"] not in ids("district=Cumilla")     # location-based filter
assert ek["id"] in ids("district=Dhaka&area=Khilgaon") and ec["id"] not in ids("district=Dhaka&area=Khilgaon")
assert ids("district=Dhaka&area=Mirpur") == []
assert ek["id"] in ids("urgency=High") and ec["id"] not in ids("urgency=High")             # event-based filter
assert ec["id"] in ids("resource=Water") and ek["id"] not in ids("resource=Water")
assert ek["id"] in ids("when=upcoming")
rq = call("post", "/api/requests", vic, {"location": "Khilgaon, Dhaka", "district": "Dhaka", "area": "Khilgaon", "resource_id": rice["id"], "quantity": 2}, expect=201)["request"]
assert rq["district"] == "Dhaka" and rq["area"] == "Khilgaon"

# 14 volunteer release requests
v2 = [u for u in call("get", "/api/users", adm)["users"] if u["email"] == "volunteer@relief.com"][0]
call("post", f"/api/events/{ek['id']}/release-request", vol, {"reason": "x"}, expect=400)       # not joined yet
call("post", f"/api/events/{ek['id']}/join", vol, expect=200)
call("post", f"/api/events/{ek['id']}/release-request", vic, {"reason": "x"}, expect=403)       # only volunteers
call("post", f"/api/events/{ek['id']}/release-request", vol, {"reason": " "}, expect=400)       # reason needed
rr = call("post", f"/api/events/{ek['id']}/release-request", vol, {"reason": "Family emergency"}, expect=201)["release_request"]
assert rr["status"] == "Pending"
call("post", f"/api/events/{ek['id']}/release-request", vol, {"reason": "again"}, expect=409)   # duplicate pending
assert call("get", f"/api/events/{ek['id']}", vol)["event"]["my_release_status"] == "Pending"
assert [x["id"] for x in call("get", "/api/release-requests?scope=mine", vol)["release_requests"]] == [rr["id"]]
assert call("get", "/api/release-requests?scope=review", adm)["release_requests"][0]["can_review"]
call("post", f"/api/release-requests/{rr['id']}/review", vol, {"decision": "approve"}, expect=403)   # cannot self review
call("post", f"/api/release-requests/{rr['id']}/review", mgr, {"decision": "approve"}, expect=403)   # not creator/admin
call("post", f"/api/release-requests/{rr['id']}/review", adm, {"decision": "reject", "note": "Need you"}, expect=200)
assert call("get", f"/api/events/{ek['id']}", vol)["event"]["joined_by_me"] is True                  # rejected: still joined
call("post", f"/api/release-requests/{rr['id']}/review", adm, {"decision": "approve"}, expect=409)  # already reviewed
rr2 = call("post", f"/api/events/{ek['id']}/release-request", vol, {"reason": "Still cannot come"}, expect=201)["release_request"]
call("post", f"/api/release-requests/{rr2['id']}/cancel", vol, expect=200)
rr3 = call("post", f"/api/events/{ek['id']}/release-request", vol, {"reason": "Cannot come"}, expect=201)["release_request"]
call("post", f"/api/release-requests/{rr3['id']}/review", adm, {"decision": "approve"}, expect=200)
evk = call("get", f"/api/events/{ek['id']}", vol)["event"]
assert evk["joined_by_me"] is False and evk["participant_count"] == 0
assert any("released" in n["message"] or "approved" in n["message"] for n in call("get", "/api/notifications", vol)["notifications"])
# creator (not admin) can review requests for own event: ek was created by volunteer, so the victim joins? -> use event e (creator = victim)
call("post", f"/api/release-requests/{rr3['id']}/cancel", vol, expect=400)
rr4 = call("post", f"/api/events/{e['id']}/release-request", vol, {"reason": "Busy"}, expect=201)["release_request"]
assert call("get", "/api/release-requests?scope=review", vic)["release_requests"][0]["id"] == rr4["id"]
call("post", f"/api/release-requests/{rr4['id']}/review", vic, {"decision": "approve"}, expect=200)
assert call("get", "/api/dashboard", adm)["pending_release_requests"] == 0

# 15 offline sync of join + release request
res = call("post", "/api/sync", vol, {"actions": [
    {"client_id": "j1", "type": "join_event", "payload": {"id": ek["id"]}},
    {"client_id": "j2", "type": "release_request", "payload": {"id": ek["id"], "reason": "Offline reason"}},
    {"client_id": "j3", "type": "join_event", "payload": {"id": ek["id"]}},
]}, expect=200)["results"]
assert [x["status"] for x in res] == ["Synced", "Synced", "Failed"], res
assert call("get", "/api/dashboard", adm)["pending_release_requests"] == 1

# 16 old database upgrade (district/area columns + backfill)
import sqlite3
old = os.path.join(tempfile.mkdtemp(), "old.db")
con = sqlite3.connect(old)
con.executescript("""CREATE TABLE events(id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT, description TEXT, location TEXT, event_date TEXT,
 required_resources TEXT DEFAULT '', urgency TEXT DEFAULT 'Medium', status TEXT DEFAULT 'Pending', reject_reason TEXT, creator_id INTEGER,
 reviewed_by INTEGER, created_at TEXT, updated_at TEXT);
CREATE TABLE relief_requests(id INTEGER PRIMARY KEY AUTOINCREMENT, victim_id INTEGER, location TEXT, resource_id INTEGER, quantity INTEGER,
 note TEXT, status TEXT DEFAULT 'Pending', created_at TEXT, updated_at TEXT);
INSERT INTO events(title,description,location,event_date,creator_id,created_at,updated_at) VALUES('o','d','Sylhet Sadar','2026-01-01',1,'x','x');
INSERT INTO relief_requests(victim_id,location,resource_id,quantity,created_at,updated_at) VALUES(1,'Rangpur',1,1,'x','x');""")
A.migrate(con)
assert con.execute("SELECT district FROM events").fetchone()[0] == "Sylhet"
assert con.execute("SELECT district FROM relief_requests").fetchone()[0] == "Rangpur"
con.close()

# access control
call("get", "/api/events", None, expect=401)
print("ALL BACKEND TESTS PASSED")
