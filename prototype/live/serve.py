# PROTOTYPE, throwaway. Three variants of Moonlight's 现场 page on ?variant=A|B|C.
# Run: uv run python prototype/live/serve.py   (then http://localhost:47200)
# `serve.py warm` first: Mac frames live into frames/, iPhone and iPad ones from Moonlight's store.
# Drives the registered providers directly, in sessions of its own. Notes are never sent.
import base64, glob, json, os, sys, threading, time, urllib.request, urllib.error
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from urllib.parse import unquote, urlparse
HERE = os.path.dirname(os.path.abspath(__file__)); FR = HERE + "/frames"; CAT = FR + "/catalog.json"
FAMILY = {"ios": "iphone", "ipados": "ipad", "macos": "mac"}
lock = threading.RLock(); live = {}   # one held session: {"key","url","wire","at","gen"}

def call(url, method="GET", body=None, t=150):
    d = None if body is None else json.dumps(body).encode()
    r = urllib.request.Request(url, d, {"Content-Type": "application/json"}, method=method)
    try:
        with urllib.request.urlopen(r, timeout=t) as a: return json.loads(a.read())["value"]
    except urllib.error.HTTPError as e: raise RuntimeError(e.read().decode()[:400])

def registry():
    out = {}
    for f in glob.glob(os.path.expanduser("~/.local/state/moonlight-protocol/providers/*.json")):
        try: d = json.load(open(f)); os.kill(d["pid"], 0)
        except Exception: continue
        if d.get("pool") != "live" and "app" not in d: continue
        name = (d.get("app") or {}).get("project") or os.path.basename(d["package"])
        for r in d["runtimes"]: out.setdefault(name, {})[r["platform"]] = d["url"]
    return out

def close():
    if live:
        try: call(f"{live['url']}/session/{live['wire']}", "DELETE")
        except Exception: pass
        live.clear()

def session(app, plat):
    if live.get("key") == (app, plat): return
    close(); url = registry()[app][plat]
    v = call(url + "/session", "POST", {"capabilities": {"alwaysMatch": {"moonlight:profile": "1.5",
        "moonlight:target": {"platform": plat, "deviceFamily": FAMILY[plat], "accept": ["device", "compatibility"]}}}})
    live.update(key=(app, plat), url=url, wire=v["sessionId"], at=None)

def s(path, method="GET", body=None): return call(f"{live['url']}/session/{live['wire']}{path}", method, body)

def select(app, plat, sc, var, force=False):
    session(app, plat)
    if force or live["at"] != (sc, var["id"]):
        s("/moonlight/select", "POST", {"scenario": sc, "variant": {k: x for k, x in var.items() if k != "id" or not x.startswith("x-")}}); live["at"] = (sc, var["id"])

def shot(): return base64.b64decode(s("/screenshot"))

def variant(app, plat, sc, vid):
    for x in json.load(open(CAT))[app][plat]:
        if x["id"] == sc:
            for v in x["variants"]:
                if v["id"] == vid: return v
    raise KeyError(vid)

def path_of(app, plat, sc, vid): return f"{FR}/{app}/{plat}/{sc}/{vid}.png"

def frame(app, plat, sc, vid):
    p = path_of(app, plat, sc, vid)
    if not os.path.exists(p):
        with lock:
            select(app, plat, sc, variant(app, plat, sc, vid), True); b = shot()
            os.makedirs(os.path.dirname(p), exist_ok=True); open(p, "wb").write(b)
    return open(p, "rb").read()

def named(scs):  # a few variants name no id: give one, taken off again before select
    for sc in scs:
        for v in sc["variants"]:
            if "id" not in v: v["id"] = f"x-{v['appearance']}-{v['locale']}-{v['width']}"
    return scs

def stored():  # iPhone and iPad from the pictures Moonlight keeps: their host needs the Mac unlocked
    import re, subprocess
    cat = json.load(open(CAT)); vs = json.loads(subprocess.check_output(["moonlight", "feedback"]))["versions"]
    flat = lambda n: re.sub(r"[^a-z]", "", n.lower())
    imgs = os.path.expanduser("~/.local/share/moonlight/images/")
    for app in registry():
        for plat, pre in (("ios", "iphone"), ("ipados", "ipad")):
            if plat not in registry()[app]: continue
            best = {}
            for v in vs:
                m = re.search(rf"{pre}-([\d.]+)-(light|dark)-(.+)-(\w+)$", v["variant"])
                f = next(iter(glob.glob(f"{imgs}{v['digest'][:2]}/*{v['digest'][2:]}*")), "")
                if flat(app) not in flat(v["project"]) or not m or m[4] != "large" or not os.path.exists(f): continue
                best[(v["screen"], v["variant"])] = (v["id"], f, m[2], m[3], m[0])
            titles = {sc["id"]: sc["title"] for sc in cat.get(app, {}).get("macos", [])}; scs = {}
            for (sc, _), (_, f, ap, loc, vid) in sorted(best.items(), key=lambda k: (k[1][0])):
                w = scs.setdefault(sc, {"id": sc, "title": titles.get(sc, sc.replace("-", " ").capitalize()), "variants": [], "stored": True})
                w["variants"].append({"id": vid, "appearance": ap, "locale": loc})
                q = path_of(app, plat, sc, vid); os.makedirs(os.path.dirname(q), exist_ok=True)
                if not os.path.lexists(q): os.symlink(f, q)
            for w in scs.values(): w["variants"].sort(key=lambda v: (v["appearance"] != "light", v["locale"] != "en"))
            if scs: cat.setdefault(app, {})[plat] = list(scs.values())
            print(app, plat, len(scs), "scenes", sum(len(w["variants"]) for w in scs.values()), "pictures")
    json.dump(cat, open(CAT, "w"), ensure_ascii=False)

def warm():
    os.makedirs(FR, exist_ok=True); cat = {}
    for app, plats in sorted(registry().items()):
        for plat in ("macos",):
            if plat not in plats: continue
            t = time.time(); n = 0
            try:
                session(app, plat); cat.setdefault(app, {})[plat] = named(s("/moonlight/scenarios")["scenarios"])
                json.dump(cat, open(CAT, "w"), ensure_ascii=False)
                for sc in cat[app][plat]:
                    vs = sc["variants"]; pick = [vs[0]] + [v for v in vs if v["appearance"] == "dark" and v["locale"] == vs[0]["locale"]][:1]
                    for v in pick: 
                        try: frame(app, plat, sc["id"], v["id"]); n += 1
                        except Exception as e: print("  skip", sc["id"], v["id"], str(e)[:160], flush=True)
            except Exception as e: print("FAIL", app, plat, str(e)[:300], flush=True); live.clear()
            print(f"{app} {plat} {n} frames {time.time()-t:.1f}s", flush=True)
    close(); print("WARM DONE", flush=True)

class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def send(self, b, ty="application/json", code=200):
        b = b if isinstance(b, bytes) else json.dumps(b, ensure_ascii=False).encode()
        self.send_response(code); self.send_header("Content-Type", ty); self.send_header("Content-Length", str(len(b)))
        self.send_header("Cache-Control", "max-age=3600" if ty == "image/png" else "no-store"); self.end_headers(); self.wfile.write(b)
    def do_GET(self):
        p = unquote(urlparse(self.path).path)
        try:
            if p == "/": self.send(open(HERE + "/index.html", "rb").read(), "text/html; charset=utf-8")
            elif p == "/moonlight.css": self.send(open(HERE + "/../../public/moonlight.css", "rb").read(), "text/css")
            elif p == "/catalog": self.send(open(CAT, "rb").read())
            elif p.startswith("/frame/"): self.send(frame(*p[7:].removesuffix(".png").split("/")), "image/png")
            else: self.send({"error": "?"}, code=404)
        except BrokenPipeError: pass
        except Exception as e: self.send({"error": str(e)[:300]}, code=500)
    def do_POST(self):  # /act {app,platform,scenario,variant,x,y}: press what is at the point, answer the new frame
        if self.headers.get("X-Prototype") != "live": return self.send({"error": "no"}, code=403)
        b = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        try:
            with lock:
                v = variant(b["app"], b["platform"], b["scenario"], b["variant"])
                select(b["app"], b["platform"], b["scenario"], v, b.get("reset", False)); hit = ""; before = shot()
                if "x" in b:
                    i = s("/moonlight/inspect"); bd = i["state"]["observation"]["bounds"]
                    x, y = b["x"] * bd["width"], b["y"] * bd["height"]
                    c = [c for c in i["controls"] if c["rect"]["x"] <= x <= c["rect"]["x"] + c["rect"]["width"] and c["rect"]["y"] <= y <= c["rect"]["y"] + c["rect"]["height"]]
                    c.sort(key=lambda c: ("button" not in c["traits"], c["rect"]["width"] * c["rect"]["height"]))
                    if c: hit = c[0]["label"] or c[0]["semanticId"]; s(f"/element/{c[0]['element']}/click", "POST", {})
                after = shot(); self.send({"hit": hit, "changed": after != before, "png": "data:image/png;base64," + base64.b64encode(after).decode()})
        except Exception as e:
            self.send({"error": str(e)[:300]}, code=500)

if __name__ == "__main__":
    if sys.argv[1:] == ["warm"]: warm(); stored()
    elif sys.argv[1:] == ["stored"]: stored()
    else: print("http://localhost:47200/?variant=A", flush=True); ThreadingHTTPServer(("127.0.0.1", 47200), H).serve_forever()
