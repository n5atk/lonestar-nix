#!/usr/bin/env python3
"""LoneStar Log - a light logbook for ham radio.

 * keeps the log in one SQLite file (~/.local/share/lonestar-log/log.db)
 * reads frequency and mode from the radio (rigctld, port 4532) while you log
 * logs FT8/FT4 contacts by itself when WSJT-X sends them (UDP 2237)
 * uploads to QRZ.com (Logbook API key) and LoTW (through TQSL)
 * draws your contact on a globe: great-circle path, day/night shadow (see index.html)
Standard library only. Listens on 127.0.0.1 only.
"""
import argparse, json, math, os, re, shutil, socket, sqlite3, struct, subprocess, sys, tempfile
import threading, time, urllib.parse, urllib.request
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

VERSION = "1.0"
HERE = os.path.dirname(os.path.abspath(__file__))
PORT = 8090


def home():
    return os.path.expanduser("~")


def data_dir():
    return os.environ.get("LSL_DATA") or os.path.join(home(), ".local/share/lonestar-log")


def conf_dir():
    return os.environ.get("LSL_CONF") or os.path.join(home(), ".config/lonestar-log")


# ------------------------------------------------------------------ settings
DEFAULTS = {"my_call": "", "my_grid": "", "qrz_key": "", "tqsl_location": "",
            "rig_host": "127.0.0.1", "rig_port": 4532, "rig_enabled": True,
            "wsjtx_udp": True, "wsjtx_port": 2237, "data_mode": "FT8", "tx_pwr": "", "theme": "auto"}
SECRET = ("qrz_key",)


def station_conf():
    out = {}
    try:
        for line in open(os.path.join(home(), ".config/lonestar/station.conf"), errors="replace"):
            m = re.match(r'^([A-Z_]+)=(.*)$', line.strip())
            if m:
                out[m.group(1)] = m.group(2).strip().strip('"\'')
    except OSError:
        pass
    return out


def load_settings():
    s = dict(DEFAULTS)
    try:
        s.update(json.load(open(os.path.join(conf_dir(), "settings.json"))))
    except (OSError, ValueError):
        pass
    sc = station_conf()
    if not s["my_call"]:
        s["my_call"] = sc.get("CALLSIGN", "")
    if not s["my_grid"]:
        s["my_grid"] = sc.get("GRID", "")
    return s


def save_settings(new):
    cur = {}
    try:
        cur = json.load(open(os.path.join(conf_dir(), "settings.json")))
    except (OSError, ValueError):
        pass
    for k, v in new.items():
        if k not in DEFAULTS:
            continue
        if k in SECRET and v == "":      # empty = keep the saved key
            continue
        if k == "my_call":
            v = str(v).strip().upper()
        if k == "theme" and v not in ("auto", "dark", "light"):
            v = "auto"
        if k == "my_grid":
            v = str(v).strip()
        if k in ("rig_port", "wsjtx_port"):
            v = int(v)
        cur[k] = v
    os.makedirs(conf_dir(), exist_ok=True)
    p = os.path.join(conf_dir(), "settings.json")
    with open(p, "w") as f:
        json.dump(cur, f, indent=2)
    os.chmod(p, 0o600)
    return load_settings()


# ------------------------------------------------------------------ geography
_PREFIX = None


def prefixes():
    global _PREFIX
    if _PREFIX is None:
        try:
            _PREFIX = json.load(open(os.path.join(HERE, "prefixes.json")))
        except (OSError, ValueError):
            _PREFIX = {}
    return _PREFIX


US_AREAS = {"1": (42.5, -71.5), "2": (41.0, -74.0), "3": (40.0, -77.0), "4": (34.0, -84.0),
            "5": (33.0, -97.0), "6": (36.0, -119.0), "7": (45.0, -115.0), "8": (41.0, -83.0),
            "9": (41.0, -89.0), "0": (41.0, -97.0)}


def grid_to_latlon(grid):
    g = (grid or "").strip()
    if not re.fullmatch(r'[A-Ra-r]{2}\d\d([A-Xa-x]{2}(\d\d)?)?', g):
        return None
    g = g.upper()
    lon = (ord(g[0]) - 65) * 20 - 180 + int(g[2]) * 2
    lat = (ord(g[1]) - 65) * 10 - 90 + int(g[3])
    if len(g) >= 6:
        lon += (ord(g[4]) - 65) * (2 / 24)
        lat += (ord(g[5]) - 65) * (1 / 24)
        return lat + 1 / 48, lon + 1 / 24
    return lat + 0.5, lon + 1.0


def lookup_call(call):
    """Country and rough position from the callsign's prefix. None if unknown."""
    call = (call or "").strip().upper()
    if not call:
        return None
    parts = [p for p in call.split("/") if p]
    pre = prefixes()
    cand = [p for p in parts if p in pre and len(p) <= 4 and len(parts) > 1]   # e.g. EA8/DL1ABC -> EA8
    base = cand[0] if cand else max(parts, key=len) if parts else call
    for n in range(len(base), 0, -1):
        rec = pre.get(base[:n])
        if rec:
            lat, lon, name, adif, cqz, cont = rec
            if adif == 291:   # contiguous US: use the call area (the digit) instead of the country centre
                m = re.search(r'\d', base)
                if m and m.group(0) in US_AREAS and base[:n] in ("K", "W", "N", "AA", "AB", "AC", "AD", "AE", "AF", "AG", "AH", "AI", "AJ", "AK", "AL"):
                    lat, lon = US_AREAS[m.group(0)]
            return {"prefix": base[:n], "lat": lat, "lon": lon, "country": name, "dxcc": adif, "cqz": cqz, "cont": cont}
    return None


def km_between(a, b):
    la1, lo1, la2, lo2 = map(math.radians, (a[0], a[1], b[0], b[1]))
    h = math.sin((la2 - la1) / 2) ** 2 + math.cos(la1) * math.cos(la2) * math.sin((lo2 - lo1) / 2) ** 2
    return 6371.0 * 2 * math.asin(min(1, math.sqrt(h)))


# ------------------------------------------------------------------ bands and modes
BANDS = [("2190m", .1357, .1378), ("630m", .472, .479), ("160m", 1.8, 2.0), ("80m", 3.5, 4.0), ("60m", 5.06, 5.45),
         ("40m", 7.0, 7.3), ("30m", 10.1, 10.15), ("20m", 14.0, 14.35), ("17m", 18.068, 18.168),
         ("15m", 21.0, 21.45), ("12m", 24.89, 24.99), ("10m", 28.0, 29.7), ("6m", 50.0, 54.0),
         ("4m", 70.0, 71.0), ("2m", 144.0, 148.0), ("1.25m", 222.0, 225.0), ("70cm", 420.0, 450.0),
         ("33cm", 902.0, 928.0), ("23cm", 1240.0, 1300.0)]


def band_of(mhz):
    try:
        f = float(mhz)
    except (TypeError, ValueError):
        return ""
    for b, lo, hi in BANDS:
        if lo <= f <= hi:
            return b
    return ""


def rig_mode_to_adif(rigmode, data_mode="FT8"):
    m = (rigmode or "").upper()
    if m in ("USB", "LSB"):
        return "SSB", m
    if m in ("CW", "CWR"):
        return "CW", ""
    if m in ("FM", "WFM", "FMN"):
        return "FM", ""
    if m in ("AM", "AMN", "SAM"):
        return "AM", ""
    if m in ("RTTY", "RTTYR"):
        return "RTTY", ""
    if m.startswith("PKT") or m in ("USB-D", "LSB-D", "DIG", "DATA"):
        return data_mode or "FT8", ""
    return m, ""


def default_rst(mode):
    return "599" if mode in ("CW", "RTTY") else "59" if mode in ("SSB", "FM", "AM") else "-10" if mode in ("FT8", "FT4") else "59"


# ------------------------------------------------------------------ ADIF
TAG = re.compile(r'<(\w+)(?::(\d+))?(?::\w+)?>')


def adif_parse(text):
    recs, cur, pos = [], {}, 0
    while True:
        m = TAG.search(text, pos)
        if not m:
            break
        name = m.group(1).lower()
        if name == "eor":
            if cur:
                recs.append(cur)
            cur, pos = {}, m.end()
            continue
        if name == "eoh":
            cur, pos = {}, m.end()
            continue
        n = int(m.group(2) or 0)
        cur[name] = text[m.end():m.end() + n]
        pos = m.end() + n
    if cur:
        recs.append(cur)
    return recs


def adif_field(name, val):
    val = "" if val is None else str(val)
    return "<%s:%d>%s" % (name.upper(), len(val.encode("utf-8")), val) if val != "" else ""


ADIF_MAP = [("call", "call"), ("qso_date", "qso_date"), ("time_on", "time_on"), ("freq", "freq"), ("band", "band"),
            ("mode", "mode"), ("submode", "submode"), ("rst_sent", "rst_sent"), ("rst_rcvd", "rst_rcvd"),
            ("name", "name"), ("qth", "qth"), ("gridsquare", "gridsquare"), ("country", "country"),
            ("dxcc", "dxcc"), ("cqz", "cqz"), ("tx_pwr", "tx_pwr"), ("comment", "comment"),
            ("my_gridsquare", "my_gridsquare"), ("station_callsign", "station_callsign")]


def adif_record(q, settings):
    d = dict(q)
    d["station_callsign"] = settings.get("my_call") or ""
    d["my_gridsquare"] = d.get("my_gridsquare") or settings.get("my_grid") or ""
    d["freq"] = ("%.6f" % d["freq"]).rstrip("0").rstrip(".") if d.get("freq") else ""
    return "".join(adif_field(k, d.get(src)) for k, src in ADIF_MAP) + "<EOR>\n"


def adif_file(rows, settings):
    head = "LoneStar Log %s ADIF export\n%s<EOH>\n" % (VERSION, adif_field("ADIF_VER", "3.1.4") + adif_field("PROGRAMID", "LoneStarLog") + adif_field("PROGRAMVERSION", VERSION))
    return head + "".join(adif_record(r, settings) for r in rows)


# ------------------------------------------------------------------ database
COLS = ["call", "qso_date", "time_on", "freq", "band", "mode", "submode", "rst_sent", "rst_rcvd", "name", "qth",
        "gridsquare", "country", "dxcc", "cqz", "tx_pwr", "comment", "my_gridsquare", "source"]


def db():
    os.makedirs(data_dir(), exist_ok=True)
    c = sqlite3.connect(os.path.join(data_dir(), "log.db"), timeout=10)
    c.row_factory = sqlite3.Row
    c.execute("""CREATE TABLE IF NOT EXISTS qsos(
        id INTEGER PRIMARY KEY AUTOINCREMENT, call TEXT NOT NULL, qso_date TEXT, time_on TEXT, freq REAL, band TEXT,
        mode TEXT, submode TEXT, rst_sent TEXT, rst_rcvd TEXT, name TEXT, qth TEXT, gridsquare TEXT, country TEXT,
        dxcc INTEGER, cqz INTEGER, tx_pwr TEXT, comment TEXT, my_gridsquare TEXT, source TEXT,
        qrz_status TEXT DEFAULT '', lotw_status TEXT DEFAULT '', created TEXT)""")
    c.execute("CREATE INDEX IF NOT EXISTS q_call ON qsos(call)")
    return c


def now_utc():
    return datetime.now(timezone.utc)


def clean_qso(d, settings):
    q = {k: ("" if d.get(k) is None else str(d.get(k)).strip()) for k in COLS}
    q["call"] = q["call"].upper()
    if not q["call"]:
        raise ValueError("callsign is empty")
    n = now_utc()
    q["qso_date"] = re.sub(r'\D', '', q["qso_date"])[:8] or n.strftime("%Y%m%d")
    t = re.sub(r'\D', '', q["time_on"])
    q["time_on"] = (t + "000000")[:6] if t else n.strftime("%H%M%S")
    try:
        q["freq"] = float(d.get("freq")) if d.get("freq") not in (None, "") else None
    except (TypeError, ValueError):
        raise ValueError("frequency must be a number in MHz")
    if q["freq"] is not None and q["freq"] > 100000:      # given in Hz or kHz by mistake
        q["freq"] = q["freq"] / 1e6
    elif q["freq"] is not None and q["freq"] > 3000:
        q["freq"] = q["freq"] / 1000
    q["band"] = (q["band"] or band_of(q["freq"])).lower()
    q["mode"] = q["mode"].upper() or ""
    q["gridsquare"] = q["gridsquare"].upper()[:8]
    if q["gridsquare"] and not grid_to_latlon(q["gridsquare"]):
        q["gridsquare"] = ""
    info = lookup_call(q["call"])
    if info:
        q["country"] = q["country"] or info["country"]
        q["dxcc"] = q["dxcc"] or info["dxcc"]
        q["cqz"] = q["cqz"] or info["cqz"]
    q["dxcc"] = int(q["dxcc"]) if str(q["dxcc"]).isdigit() else None
    q["cqz"] = int(q["cqz"]) if str(q["cqz"]).isdigit() else None
    q["my_gridsquare"] = q["my_gridsquare"] or settings.get("my_grid", "")
    q["tx_pwr"] = q["tx_pwr"] or str(settings.get("tx_pwr", ""))
    q["source"] = q["source"] or "manual"
    return q


def insert_qso(c, q):
    cur = c.execute("INSERT INTO qsos(%s,created) VALUES(%s,?)" % (",".join(COLS), ",".join("?" * len(COLS))),
                    [q[k] for k in COLS] + [now_utc().isoformat(timespec="seconds")])
    c.commit()
    return cur.lastrowid


def is_dup(c, q):
    r = c.execute("SELECT 1 FROM qsos WHERE call=? AND qso_date=? AND substr(time_on,1,4)=? AND band=? AND mode=?",
                  (q["call"], q["qso_date"], q["time_on"][:4], q["band"], q["mode"])).fetchone()
    return r is not None


def import_adif(text, settings, source="import"):
    added = dup = bad = 0
    c = db()
    for r in adif_parse(text):
        try:
            d = {k: r.get(k, "") for k in COLS}
            d["my_gridsquare"] = r.get("my_gridsquare", "")
            d["source"] = source
            if r.get("freq"):
                d["freq"] = r["freq"]
            q = clean_qso(d, settings)
        except ValueError:
            bad += 1
            continue
        if is_dup(c, q):
            dup += 1
            continue
        insert_qso(c, q)
        added += 1
    c.close()
    return {"added": added, "duplicates": dup, "skipped": bad}


def qso_json(row, my):
    d = dict(row)
    loc = None
    ll = grid_to_latlon(d.get("gridsquare"))
    if ll:
        loc = {"lat": ll[0], "lon": ll[1], "src": "grid"}
    else:
        info = lookup_call(d["call"])
        if info:
            loc = {"lat": info["lat"], "lon": info["lon"], "src": "prefix"}
    d["loc"] = loc
    d["km"] = round(km_between(my, (loc["lat"], loc["lon"]))) if (loc and my) else None
    return d


def my_location(settings):
    return grid_to_latlon(settings.get("my_grid")) or (lookup_call(settings.get("my_call")) and
                                                         (lookup_call(settings["my_call"])["lat"], lookup_call(settings["my_call"])["lon"])) or None


# ------------------------------------------------------------------ radio (rigctld)
RIG = {"ok": False, "err": "not started"}
RIG_LOCK = threading.Lock()


def rig_read(host, port, data_mode="FT8", timeout=0.8):
    """Ask rigctld for frequency and mode. Returns the same dict /api/rig gives."""
    try:
        s = socket.create_connection((host, int(port)), timeout=timeout)
    except OSError as e:
        return {"ok": False, "err": "no radio control (rigctld) on %s:%s" % (host, port)}
    try:
        s.settimeout(timeout)
        s.sendall(b"f\nm\n")
        buf = b""
        while buf.count(b"\n") < 3:
            ch = s.recv(256)
            if not ch:
                break
            buf += ch
            if buf.startswith(b"RPRT") and buf.count(b"\n") >= 1:
                break
    except OSError:
        pass
    finally:
        s.close()
    lines = buf.decode("ascii", "replace").split("\n")
    try:
        hz = float(lines[0])
    except (ValueError, IndexError):
        return {"ok": False, "err": "radio did not answer"}
    mode = lines[1].strip() if len(lines) > 1 and not lines[1].startswith("RPRT") else ""
    mhz = hz / 1e6
    am, sub = rig_mode_to_adif(mode, data_mode)
    return {"ok": True, "freq_mhz": round(mhz, 6), "freq_hz": int(hz), "rig_mode": mode, "band": band_of(mhz), "mode": am,
            "submode": sub, "rst": default_rst(am)}


def rig_loop():
    global RIG
    while True:
        s = load_settings()
        r = rig_read(s["rig_host"], s["rig_port"], s["data_mode"]) if s.get("rig_enabled") else {"ok": False, "err": "radio reading is off"}
        with RIG_LOCK:
            RIG = r
        time.sleep(1.0)


# ------------------------------------------------------------------ WSJT-X UDP (auto-log FT8/FT4)
WSJTX_MAGIC = 0xadbccbda


def wsjtx_adif(packet):
    """ADIF text from a WSJT-X 'Logged ADIF' (type 12) datagram, else None."""
    try:
        magic, schema, mtype = struct.unpack(">III", packet[:12])
        if magic != WSJTX_MAGIC or mtype != 12:
            return None
        pos = 12
        (n,) = struct.unpack(">I", packet[pos:pos + 4]); pos += 4
        if n != 0xffffffff:
            pos += n                      # client id
        (n,) = struct.unpack(">I", packet[pos:pos + 4]); pos += 4
        return packet[pos:pos + n].decode("utf-8", "replace") if n != 0xffffffff else None
    except (struct.error, IndexError):
        return None


def udp_loop():
    sock, port = None, None
    while True:
        s = load_settings()
        want = int(s["wsjtx_port"]) if s.get("wsjtx_udp") else None
        if want != port:
            if sock:
                sock.close(); sock = None
            port = want
            if port:
                try:
                    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
                    sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
                    try:
                        sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEPORT, 1)
                    except (AttributeError, OSError):
                        pass
                    sock.bind(("127.0.0.1", port))
                    sock.settimeout(1.0)
                except OSError:
                    sock = None
        if not sock:
            time.sleep(3)
            continue
        try:
            pkt, _ = sock.recvfrom(65535)
        except socket.timeout:
            continue
        except OSError:
            sock = None; port = None
            continue
        text = wsjtx_adif(pkt)
        if text:
            import_adif(text, s, source="wsjtx")


# ------------------------------------------------------------------ uploads
def qrz_url():
    return os.environ.get("LSL_QRZ_URL", "https://logbook.qrz.com/api")


def upload_qrz(settings):
    key = settings.get("qrz_key", "")
    if not key:
        return {"ok": False, "error": "Enter your QRZ Logbook API key in Settings first."}
    c = db()
    rows = c.execute("SELECT * FROM qsos WHERE qrz_status!='sent' ORDER BY id").fetchall()
    sent = dup = 0
    errors = []
    for r in rows:
        body = urllib.parse.urlencode({"KEY": key, "ACTION": "INSERT", "ADIF": adif_record(dict(r), settings)}).encode()
        req = urllib.request.Request(qrz_url(), data=body, headers={"User-Agent": "LoneStarLog/%s (%s)" % (VERSION, settings.get("my_call", ""))})
        try:
            with urllib.request.urlopen(req, timeout=20) as resp:
                txt = resp.read().decode("utf-8", "replace")
        except Exception as e:
            errors.append("%s: %s" % (r["call"], e))
            break                                          # no connection - stop, try later
        kv = {k.upper(): v[0] for k, v in urllib.parse.parse_qs(txt.strip()).items()}
        res = kv.get("RESULT", "")
        reason = kv.get("REASON", "")
        if res in ("OK", "REPLACE"):
            sent += 1
        elif res == "FAIL" and "duplicate" in reason.lower():
            dup += 1
        else:
            errors.append("%s: %s" % (r["call"], reason or txt[:80]))
            if re.search(r'api key|station callsign|subscri|auth', reason, re.I):
                break                                      # same answer for every QSO - stop
            continue
        c.execute("UPDATE qsos SET qrz_status='sent' WHERE id=?", (r["id"],))
    c.commit(); c.close()
    return {"ok": not errors, "sent": sent, "duplicates": dup, "errors": errors[:5], "pending": len(rows) - sent - dup}


def tqsl_path():
    return os.environ.get("LSL_TQSL") or shutil.which("tqsl") or ""


def tqsl_locations():
    out = []
    try:
        xml = open(os.path.join(home(), ".tqsl/station_data"), errors="replace").read()
        out = re.findall(r'<StationData\s+name="([^"]+)"', xml)
    except OSError:
        pass
    return out


def upload_lotw(settings):
    tq = tqsl_path()
    if not tq:
        return {"ok": False, "error": "TQSL is not installed (sudo apt install tqsl)."}
    loc = settings.get("tqsl_location", "")
    if not loc:
        names = tqsl_locations()
        if len(names) == 1:
            loc = names[0]
        else:
            return {"ok": False, "error": "Pick your TQSL Station Location in Settings first (set one up with 'Open TQSL')."}
    c = db()
    rows = c.execute("SELECT * FROM qsos WHERE lotw_status!='sent' AND freq IS NOT NULL AND mode!='' ORDER BY id").fetchall()
    if not rows:
        c.close()
        return {"ok": True, "sent": 0, "message": "Nothing new to upload."}
    with tempfile.TemporaryDirectory() as d:
        path = os.path.join(d, "lonestar-log.adi")
        open(path, "w").write(adif_file([dict(r) for r in rows], settings))
        try:
            p = subprocess.run([tq, "-x", "-d", "-q", "-u", "-a", "compliant", "-l", loc, path], capture_output=True, text=True, timeout=240)
        except Exception as e:
            c.close()
            return {"ok": False, "error": "TQSL failed to run: %s" % e}
    # TQSL exit codes: 0 ok, 8 = all were duplicates / out of range, 9 = some were
    if p.returncode in (0, 8, 9):
        ids = [r["id"] for r in rows]
        c.executemany("UPDATE qsos SET lotw_status='sent' WHERE id=?", [(i,) for i in ids])
        c.commit(); c.close()
        return {"ok": True, "sent": len(ids), "code": p.returncode}
    c.close()
    why = {1: "cancelled", 2: "LoTW rejected the upload", 3: "unexpected answer from LoTW", 4: "TQSL stopped (certificate or station location problem)",
           5: "TQSL library error", 6: "TQSL could not open the log file", 7: "TQSL could not write its file"}.get(p.returncode, "TQSL returned %s" % p.returncode)
    return {"ok": False, "error": why, "code": p.returncode, "detail": (p.stderr or p.stdout)[-300:]}


# ------------------------------------------------------------------ web
class Handler(BaseHTTPRequestHandler):
    server_version = "LoneStarLog/" + VERSION
    protocol_version = "HTTP/1.1"

    def log_message(self, *a):
        pass

    # --- helpers
    def _host_ok(self):
        host = (self.headers.get("Host") or "").split(":")[0]
        return host in ("127.0.0.1", "localhost", "[::1]")

    def _send(self, code, body, ctype="application/json", extra=None):
        if isinstance(body, (dict, list)):
            body = json.dumps(body).encode()
        elif isinstance(body, str):
            body = body.encode()
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        for k, v in (extra or {}).items():
            self.send_header(k, v)
        self.end_headers()
        self.wfile.write(body)

    def _body(self):
        n = int(self.headers.get("Content-Length") or 0)
        return self.rfile.read(n) if n else b""

    def _json(self):
        try:
            return json.loads(self._body() or b"{}")
        except ValueError:
            return {}

    # --- routes
    def do_GET(self):
        if not self._host_ok():
            return self._send(403, {"error": "bad host"})
        u = urllib.parse.urlparse(self.path)
        q = urllib.parse.parse_qs(u.query)
        s = load_settings()
        p = u.path
        if p in ("/", "/index.html"):
            return self._send(200, open(os.path.join(HERE, "index.html"), "rb").read(), "text/html; charset=utf-8")
        if p == "/world.json":
            return self._send(200, open(os.path.join(HERE, "world.json"), "rb").read(), "application/json")
        if p == "/api/ping":
            return self._send(200, {"ok": True, "version": VERSION})
        if p == "/api/state":
            pub = {k: v for k, v in s.items() if k not in SECRET}
            pub["qrz_key_set"] = bool(s.get("qrz_key"))
            my = my_location(s)
            c = db()
            n = c.execute("SELECT COUNT(*) FROM qsos").fetchone()[0]
            pq = c.execute("SELECT COUNT(*) FROM qsos WHERE qrz_status!='sent'").fetchone()[0]
            pl = c.execute("SELECT COUNT(*) FROM qsos WHERE lotw_status!='sent'").fetchone()[0]
            c.close()
            return self._send(200, {"settings": pub, "me": {"lat": my[0], "lon": my[1]} if my else None, "total": n,
                                    "pending_qrz": pq, "pending_lotw": pl, "tqsl": bool(tqsl_path()),
                                    "tqsl_locations": tqsl_locations(), "version": VERSION})
        if p == "/api/rig":
            with RIG_LOCK:
                return self._send(200, RIG)
        if p == "/api/qsos":
            my = my_location(s)
            c = db()
            term = (q.get("q", [""])[0]).strip().upper()
            lim = min(int(q.get("limit", ["300"])[0]), 5000)
            if term:
                rows = c.execute("SELECT * FROM qsos WHERE call LIKE ? OR country LIKE ? ORDER BY qso_date DESC, time_on DESC, id DESC LIMIT ?",
                                 ("%" + term + "%", "%" + term + "%", lim)).fetchall()
            else:
                rows = c.execute("SELECT * FROM qsos ORDER BY qso_date DESC, time_on DESC, id DESC LIMIT ?", (lim,)).fetchall()
            c.close()
            return self._send(200, [qso_json(r, my) for r in rows])
        if p == "/api/lookup":
            call = q.get("call", [""])[0].upper()
            info = lookup_call(call)
            c = db()
            prev = c.execute("SELECT band, mode, COUNT(*) n FROM qsos WHERE call=? GROUP BY band, mode", (call,)).fetchall()
            c.close()
            my = my_location(s)
            out = {"call": call, "info": info, "previous": [dict(r) for r in prev]}
            if info and my:
                out["km"] = round(km_between(my, (info["lat"], info["lon"])))
            return self._send(200, out)
        if p == "/api/adif":
            c = db()
            rows = [dict(r) for r in c.execute("SELECT * FROM qsos ORDER BY qso_date, time_on, id")]
            c.close()
            fn = "lonestar-log-%s.adi" % now_utc().strftime("%Y%m%d")
            return self._send(200, adif_file(rows, s), "text/plain; charset=utf-8", {"Content-Disposition": 'attachment; filename="%s"' % fn})
        self._send(404, {"error": "not found"})

    def _guard(self):
        if not self._host_ok() or self.headers.get("X-LSL") != "1":
            self._send(403, {"error": "forbidden"})
            return False
        return True

    def do_POST(self):
        if not self._guard():
            return
        p = urllib.parse.urlparse(self.path).path
        s = load_settings()
        if p == "/api/qso":
            try:
                q = clean_qso(self._json(), s)
            except ValueError as e:
                return self._send(400, {"error": str(e)})
            c = db()
            qid = insert_qso(c, q)
            c.close()
            return self._send(200, {"ok": True, "id": qid})
        if p == "/api/settings":
            try:
                ns = save_settings(self._json())
            except (ValueError, TypeError) as e:
                return self._send(400, {"error": str(e)})
            return self._send(200, {"ok": True})
        if p == "/api/import":
            return self._send(200, import_adif(self._body().decode("utf-8", "replace"), s))
        if p == "/api/upload/qrz":
            return self._send(200, upload_qrz(s))
        if p == "/api/upload/lotw":
            return self._send(200, upload_lotw(s))
        if p == "/api/open-tqsl":
            tq = tqsl_path()
            if not tq:
                return self._send(200, {"ok": False, "error": "TQSL is not installed."})
            subprocess.Popen([tq], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
            return self._send(200, {"ok": True})
        if p == "/api/resend":      # mark everything as not uploaded yet (for a fresh QRZ book or a new LoTW location)
            what = self._json().get("what")
            col = {"qrz": "qrz_status", "lotw": "lotw_status"}.get(what)
            if not col:
                return self._send(400, {"error": "what must be qrz or lotw"})
            c = db(); c.execute("UPDATE qsos SET %s=''" % col); c.commit(); c.close()
            return self._send(200, {"ok": True})
        self._send(404, {"error": "not found"})

    def do_DELETE(self):
        if not self._guard():
            return
        m = re.fullmatch(r'/api/qso/(\d+)', urllib.parse.urlparse(self.path).path)
        if not m:
            return self._send(404, {"error": "not found"})
        c = db(); c.execute("DELETE FROM qsos WHERE id=?", (int(m.group(1)),)); c.commit(); c.close()
        self._send(200, {"ok": True})

    def do_PUT(self):
        if not self._guard():
            return
        m = re.fullmatch(r'/api/qso/(\d+)', urllib.parse.urlparse(self.path).path)
        if not m:
            return self._send(404, {"error": "not found"})
        try:
            q = clean_qso(self._json(), load_settings())
        except ValueError as e:
            return self._send(400, {"error": str(e)})
        c = db()
        c.execute("UPDATE qsos SET %s, qrz_status='', lotw_status='' WHERE id=?" % ",".join(k + "=?" for k in COLS),
                  [q[k] for k in COLS] + [int(m.group(1))])
        c.commit(); c.close()
        self._send(200, {"ok": True})


def serve(port, rig=True, udp=True):
    if rig:
        threading.Thread(target=rig_loop, daemon=True).start()
    if udp:
        threading.Thread(target=udp_loop, daemon=True).start()
    ThreadingHTTPServer.allow_reuse_address = True
    srv = ThreadingHTTPServer(("127.0.0.1", port), Handler)
    srv.daemon_threads = True
    srv.serve_forever()


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description="LoneStar Log server")
    ap.add_argument("--port", type=int, default=int(os.environ.get("LSL_PORT", PORT)))
    ap.add_argument("--no-rig", action="store_true")
    ap.add_argument("--no-udp", action="store_true")
    a = ap.parse_args()
    try:
        serve(a.port, not a.no_rig, not a.no_udp)
    except KeyboardInterrupt:
        pass
