"""Contract test: calls every endpoint the iOS app uses against a local hitchat stand and checks the JSON the Swift code reads.
Usage: python tools/api_contract.py http://127.0.0.1:3999   (the stand must allow /api/dev-login)"""
import json, sys, urllib.request, http.cookiejar

BASE = sys.argv[1] if len(sys.argv) > 1 else "http://127.0.0.1:3999"
jar = http.cookiejar.CookieJar()
op = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(jar))
results = []


def call(method, path, body=None):
    data = json.dumps(body).encode() if body is not None else (b"{}" if method != "GET" else None)
    req = urllib.request.Request(BASE + path, data=data, method=method, headers={"Content-Type": "application/json", "Accept": "application/json"})
    try:
        r = op.open(req, timeout=20)
        txt = r.read().decode()
        return r.status, (json.loads(txt) if txt.strip().startswith(("{", "[")) else {})
    except urllib.error.HTTPError as e:
        txt = e.read().decode()
        try:
            return e.code, json.loads(txt)
        except Exception:
            return e.code, {}


def check(name, cond, extra=""):
    results.append((name, bool(cond)))
    print(("PASS " if cond else "FAIL ") + name + ((" - " + str(extra)) if (extra and not cond) else ""))


def has(d, *keys):
    return all(k in d for k in keys)


op.open(BASE + "/api/dev-login")
code, st = call("GET", "/api/state")
check("state: currentUser/chats/messages/contacts", code == 200 and has(st, "currentUser", "chats", "messages", "contacts"))
me = st["currentUser"]["id"]
saved = next(c for c in st["chats"] if c["type"] == "saved")
cid = saved["id"]
check("chat row fields (id,title,type,initials,color,unread,pinned,muted,archived,lastMessage)", has(saved, "id", "title", "type", "initials", "color", "unread", "pinned", "muted", "archived"))

code, m1 = call("POST", f"/api/chats/{cid}/messages", {"text": "contract test"})
check("send text", code in (200, 201) and has(m1.get("message", m1), "id", "createdAt"), m1)
m1 = m1.get("message", m1)
code, m2 = call("POST", f"/api/chats/{cid}/messages", {"text": "reply", "replyTo": m1["id"]})
check("send reply (replyTo = message id)", code in (200, 201) and (m2.get("message", m2).get("replyTo") == m1["id"]), m2)
code, r = call("POST", f"/api/chats/{cid}/messages/{m1['id']}/reactions", {"reaction": "❤️"})
check("reaction toggle", code == 200, r)
code, r = call("PATCH", f"/api/chats/{cid}/messages/{m1['id']}", {"text": "edited"})
check("edit message (edited flag)", code == 200 and r.get("edited") is True, r)
code, r = call("POST", f"/api/chats/{cid}/messages/{m1['id']}/save")
check("save message to favourites", code in (200, 201), r)
code, p = call("POST", f"/api/chats/{cid}/messages", {"text": "", "poll": {"q": "Q?", "options": ["a", "b"], "multi": False, "anonymous": False}})
pm = p.get("message", p)
check("send poll", code in (200, 201) and "poll" in pm, p)
code, r = call("POST", f"/api/chats/{cid}/messages/{pm['id']}/vote", {"option": 1})
check("vote in poll", code == 200 and "poll" in r, r)
code, l = call("POST", f"/api/chats/{cid}/messages", {"text": "", "list": {"title": "L", "items": ["x", "y"]}})
lm = l.get("message", l)
check("send checklist", code in (200, 201) and "list" in lm, l)
code, r = call("POST", f"/api/chats/{cid}/messages/{lm['id']}/check", {"item": 0})
check("tick checklist item", code == 200, r)
code, g = call("POST", f"/api/chats/{cid}/messages", {"text": "", "geo": {"lat": 55.75, "lon": 37.61, "label": "Moscow"}})
check("send geolocation", code in (200, 201) and "geo" in g.get("message", g), g)
code, f = call("POST", f"/api/chats/{cid}/messages", {"text": "fwd", "forward": {"userId": me}})
check("forward (fwd header)", code in (200, 201) and "fwd" in f.get("message", f), f)
code, up = call("POST", "/api/uploads", {"name": "t.txt", "data": "aGVsbG8="})
check("upload file -> attachment{url}", code in (200, 201) and up.get("attachment", {}).get("url", "").startswith("/uploads/"), up)
code, a = call("POST", f"/api/chats/{cid}/messages", {"text": "", "attachment": up.get("attachment")})
check("send attachment", code in (200, 201), a)
code, r = call("DELETE", f"/api/chats/{cid}/messages/{m2.get('message', m2)['id']}")
check("delete message", code == 200, r)
code, r = call("POST", f"/api/chats/{cid}/read")
check("mark read", code == 200, r)
code, r = call("POST", f"/api/chats/{cid}/typing")
check("typing ping", code == 200, r)
code, r = call("GET", "/api/typing")
check("typing state", code == 200 and "chats" in r, r)
code, r = call("POST", "/api/presence", {"on": True})
check("presence", code == 200, r)

for act in ("pin", "mute", "archive"):
    code, r = call("PATCH", f"/api/chats/{cid}", {"action": act})
    check(f"chat action {act}", code == 200, r)
    call("PATCH", f"/api/chats/{cid}", {"action": act})
code, g = call("POST", "/api/chats", {"type": "group", "title": "Contract group", "memberIds": []})
gid = (g.get("chat") or g).get("id")
check("create group", code in (200, 201) and gid, g)
code, r = call("PATCH", f"/api/chats/{gid}", {"action": "update", "title": "Renamed", "about": "about text"})
check("group update title/about", code == 200, r)
code, ch = call("POST", "/api/chats", {"type": "channel", "title": "Contract channel", "memberIds": []})
check("create channel", code in (200, 201), ch)
code, r = call("PATCH", f"/api/chats/{gid}", {"action": "clear"})
check("clear history", code == 200, r)
code, r = call("PATCH", f"/api/chats/{gid}", {"action": "leave"})
check("leave group", code == 200, r)

code, r = call("GET", "/api/search?q=contract")
check("search (users/chats/messages)", code == 200 and has(r, "users", "messages"), r)
code, r = call("GET", "/api/users?search=te")
check("users search", code == 200 and "users" in r, r)
code, r = call("GET", "/api/contacts")
check("contacts", code == 200 and "users" in r, r)
code, r = call("GET", f"/api/users/{me}/music")
check("user music", code == 200 and "tracks" in r, r)

code, s = call("GET", "/api/settings")
sec = s.get("settings", s)
check("settings sections chats/privacy/notifications/data", has(sec, "chats", "privacy", "notifications", "data"), s)
code, r = call("PATCH", "/api/settings", {"chats": {"compact": True}})
check("settings patch", code == 200, r)
code, r = call("GET", "/api/devices")
check("devices", code == 200 and "devices" in r, r)
code, r = call("GET", "/api/accounts")
check("accounts list", code == 200, r)
code, r = call("PATCH", "/api/profile", {"about": "contract about"})
check("profile about", code == 200, r)
code, r = call("PATCH", "/api/profile", {"color": "#C2185B"})
check("profile colour", code == 200, r)
code, r = call("GET", "/api/calls/mine")
check("calls history", code == 200 and "calls" in r, r)
code, r = call("GET", "/api/config")
check("config (googleClientId, yandex)", code == 200 and "googleClientId" in r, r)

code, mv = call("GET", "/api/mining")
check("mining view fields", code == 200 and has(mv, "coins", "tap", "energy", "maxEnergy", "regen", "pending", "miners", "minerPrice", "maxMiners"), mv)
if mv.get("coins"):
    code, r = call("POST", "/api/mining/coin", {"coinId": mv["coins"][0]["id"]})
    check("mining choose coin", code == 200, r)
    code, r = call("POST", "/api/mining/tap", {"n": 5})
    check("mining tap", code == 200 and r.get("pending", 0) > 0, r)
    code, r = call("POST", "/api/mining/claim")
    check("mining claim", code == 200, r)
if mv.get("miners"):
    code, r = call("POST", "/api/mining/upgrade", {"minerId": mv["miners"][0]["id"]})
    check("mining upgrade booster", code in (200, 400), r)
code, r = call("POST", "/api/mining/buy")
check("mining buy booster", code in (200, 400), r)

code, c = call("GET", "/api/coins")
check("coins list (balance, coins[price,spark,change24])", code == 200 and "balance" in c and c.get("coins") and has(c["coins"][0], "id", "symbol", "price", "spark", "change24"), c)
if c.get("coins"):
    code, ch = call("GET", f"/api/coins/{c['coins'][0]['id']}/chart?range=24h")
    check("coin chart points [[ts, price]]", code == 200 and isinstance(ch.get("points"), list) and len(ch["points"][0]) == 2, ch)
    code, r = call("POST", "/api/market/trade", {"coinId": c["coins"][0]["id"], "amount": 1, "side": "buy"})
    check("coin buy", code == 200, r)
    code, r = call("POST", "/api/market/trade", {"coinId": c["coins"][0]["id"], "amount": 1, "side": "sell"})
    check("coin sell", code == 200, r)

code, w = call("POST", "/api/wall/posts", {"text": "contract post", "media": []})
wid = w.get("item", {}).get("id")
check("wall: create post", code == 201 and wid, w)
code, r = call("GET", "/api/wall/posts?limit=10")
check("wall: list posts", code == 200 and has(r, "items", "more"), r)
code, r = call("POST", f"/api/wall/posts/{wid}/like")
check("wall: like", code == 200 and r.get("liked") is True, r)
code, r = call("POST", f"/api/wall/posts/{wid}/comments", {"text": "nice"})
check("wall: comment", code == 201 and r.get("comments"), r)
code, r = call("GET", f"/api/wall/posts/{wid}/comments")
check("wall: comments list", code == 200 and len(r.get("comments", [])) == 1, r)
code, r = call("DELETE", f"/api/wall/posts/{wid}")
check("wall: delete post", code == 200, r)
code, r = call("POST", "/api/wall/tracks", {"url": up["attachment"]["url"], "title": "t"})
check("wall: track with non-audio file is refused", code == 400, r)


code, sp = call("GET", "/api/stickers")
packs = sp.get("packs", [])
check("stickers: packs list (id, title, kind, items)", code == 200 and packs and has(packs[0], "id", "title", "kind", "items"), sp)
if packs:
    pk = next((p for p in packs if p.get("kind") == "sticker" and p.get("items")), packs[0])
    code, sm = call("POST", f"/api/chats/{cid}/messages", {"text": "", "sticker": {"pack": pk["id"], "id": pk["items"][0]["id"]}})
    check("send sticker {pack, id}", code in (200, 201) and "sticker" in sm.get("message", sm), sm)
code, r = call("GET", "/api/stickers/search?q=class")
check("sticker pack search", code == 200 and "packs" in r, r)
code, r = call("GET", "/api/calls/config")
check("calls: ICE servers", code == 200 and isinstance(r.get("iceServers"), list) and r["iceServers"], r)
code, r = call("GET", "/api/calls/events")
check("calls: events poll", code == 200 and "events" in r, r)
code, r = call("POST", "/api/calls", {"chatId": cid, "mode": "audio"})
check("calls: cannot call yourself / saved chat (refused cleanly)", code in (400, 403, 404), r)
code, r = call("GET", "/api/calls/mine")
check("calls: history", code == 200 and "calls" in r, r)

failed = [n for n, ok in results if not ok]
print(f"\n{len(results) - len(failed)}/{len(results)} checks passed")
sys.exit(1 if failed else 0)
