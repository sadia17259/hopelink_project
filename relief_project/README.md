# Relief Connect - Disaster Relief Management (Group 6 backlog)

Flutter (Dart) app  +  Flask (Python) API  +  SQLite database.
All 13 modules / 40 backlog items are implemented.

## 1. Run the backend (2 minutes)

```
cd backend
pip install flask
python app.py
```
Server runs on http://0.0.0.0:8000 and creates `relief.db` with demo data automatically.
Optional self-check: `python test_api.py`  ->  "ALL BACKEND TESTS PASSED"

## 2. Run the mobile app

```
flutter create relief_app
cd relief_app
flutter pub add http shared_preferences connectivity_plus
```
1. Delete the `lib` folder inside `relief_app`, copy this project's `flutter_app/lib` there.
2. Delete `test/widget_test.dart` (it references the default counter app).
3. Open `android/app/src/main/AndroidManifest.xml` and
   - add `<uses-permission android:name="android.permission.INTERNET"/>` and `<uses-permission android:name="android.permission.ACCESS_NETWORK_STATE"/>` above `<application`
   - add `android:usesCleartextTraffic="true"` inside the `<application` tag
4. `flutter run`

Server URL (Login screen > "Server settings"):
- Android emulator: `http://10.0.2.2:8000`
- Real phone (same Wi-Fi): `http://<your-PC-IP>:8000`  (allow Python in the firewall)
- iOS simulator / Chrome / desktop: `http://127.0.0.1:8000`

## Demo accounts
| Role | Email | Password |
|---|---|---|
| Admin | admin@relief.com | admin123 |
| Manager (warehouse) | manager@relief.com | manager123 |
| Volunteer | volunteer@relief.com | vol123 |
| Victim | victim@relief.com | victim123 |

## 3. Demo script (follows the sprint order)
1. Register a new Volunteer, log out, log in (1.1, 1.2). Profile edit + change password (1.4, 1.5).
2. Victim: create an event -> status Pending (2.1). Admin: Event Approvals -> approve one, reject another with reason (2.2). Dashboard counts (12.1).
3. Volunteer: Relief Events -> search/filter (2.4) -> open event -> Join; join again is blocked (3.1). Menu > My Events > Joined (3.3). Send a release request instead of leaving directly (3.2, see New features). Creator/Admin: View participants (3.4).
4. Admin > Users: change role, block (blocked user cannot log in), unblock, remove (1.3, 1.6, 1.7).
5. Victim: My Relief Requests > Request relief (4.1), track progress bar, cancel a Pending one (4.2).
6. Manager: Resources & Stock: add/edit resource (5.1), record incoming stock (6.1), Stock Report (6.2/6.3).
7. Manager/Admin: Relief Requests -> Approve (4.3). Manager: Allocate stock (7.1). Try allocating again / more than stock -> blocked (7.2). Record delivery (8.1): stock decreases, request = Delivered (8.2), victim gets notification (10.2).
8. Notifications: view, tap to mark read (10.1, 10.3). Admin > Activity Log (9.1, 9.2). Admin > Reports (12.2).
9. Offline & Sync (11.1-11.3): no switch to press any more. Turn the phone's Wi-Fi / mobile data OFF -> lists still show cached data -> create an event / relief request, join an event or send a release request (shows "Pending Sync") -> turn the internet ON -> the app syncs by itself and shows "Internet is back. Sync finished ...".
   Conflict test: as a Victim/Volunteer, open your own Pending event once (so it is cached), go offline, edit it; log in as Admin on another device and approve it; go online -> "Conflict, server version kept".

## New features
1. **Volunteer release request** - a joined volunteer opens the event > "Request release" (reason required). The event creator or an Admin sees it in menu > Release Requests > "To review" and approves or rejects it (optional reply). On approval the volunteer is released from the event; on rejection he/she stays in it. The volunteer can cancel a pending request. Works offline too (saved, synced later). API: `POST /api/events/<id>/release-request`, `GET /api/release-requests?scope=mine|review`, `POST /api/release-requests/<id>/review|cancel`.
2. **Address select** - no typing: pick the District (all 64) first, then the Area / upazila of that district (Khilgaon, Mirpur ... for Dhaka). Used when creating / editing an event and when requesting relief. District and area are stored in their own columns. The list is bundled in the app (`lib/data/bd_locations.dart`) so it works offline.
3. **Search** - type a place (Khilgaon, Dhaka, Sylhet ...) and every event of that place appears while you type. Common spellings work too (Comilla = Cumilla, Barisal = Barishal ...).
4. **Offline auto sync** - the app detects the phone's real internet on/off (connectivity_plus + a 5 s check). Offline: cached data is readable, new actions are queued. Online again: queued actions are sent automatically, no manual "Simulate offline" switch.
5. **Filters** - "Event based" (urgency, upcoming/past, required resource) and "Location based" (district, then area).

Existing `relief.db` files are upgraded automatically when the server starts (new district / area columns, release_requests table). Old events get their district filled from the old location text.

## Structure
- backend/app.py - all API endpoints, SQLite schema, seed data, role checks
- backend/test_api.py - end-to-end test of every module
- flutter_app/lib - Flutter source (api.dart = networking + cache + sync queue)
