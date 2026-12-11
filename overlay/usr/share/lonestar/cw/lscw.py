#!/usr/bin/env python3
"""LoneStar CW - a small CW (Morse) decoder and keyboard sender. Python standard library only.

  Receive : listens to the radio's audio (parec), finds the tone with a Goertzel filter, turns dots and dashes
            into text.  Works well on clean, strong signals; weak or badly spaced hand-sending decodes poorly.
  Send    : you type, it sends Morse.  Four ways, set in Settings:
              practice - a sidetone through your speakers only (nothing is transmitted)
              rig      - the radio's own keyer, started through Hamlib (rigctld "send_morse")   <- recommended
              serial   - keys the radio with the DTR or RTS line of a USB serial port
              audio    - a tone from the sound card, keyed on with rigctld PTT (for SSB mode)
  Transmitting is off until you press "Arm transmit" and switches off again after 10 minutes of no use.
"""
import argparse, json, math, os, re, socket, struct, subprocess, threading, time, urllib.parse, urllib.request
from collections import deque
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

VERSION = "1.0"
PORT = 8091
HERE = os.path.dirname(os.path.abspath(__file__))
RATE = 8000
HOP = RATE // 100          # 10 ms
WIN = 5 * HOP // 2         # 25 ms Hann-weighted Goertzel window (about +-80 Hz wide)
ARM_SECONDS = 600

MORSE = {
    "A": ".-", "B": "-...", "C": "-.-.", "D": "-..", "E": ".", "F": "..-.", "G": "--.", "H": "....", "I": "..",
    "J": ".---", "K": "-.-", "L": ".-..", "M": "--", "N": "-.", "O": "---", "P": ".--.", "Q": "--.-", "R": ".-.",
    "S": "...", "T": "-", "U": "..-", "V": "...-", "W": ".--", "X": "-..-", "Y": "-.--", "Z": "--..",
    "0": "-----", "1": ".----", "2": "..---", "3": "...--", "4": "....-", "5": ".....", "6": "-....", "7": "--...",
    "8": "---..", "9": "----.", ".": ".-.-.-", ",": "--..--", "?": "..--..", "/": "-..-.", "=": "-...-",
    "+": ".-.-.", "-": "-....-", ":": "---...", "'": ".----.", "\"": ".-..-.", "(": "-.--.", ")": "-.--.-",
    "@": ".--.-.", ";": "-.-.-.", "!": "-.-.--",
    "<AR>": ".-.-.", "<SK>": "...-.-", "<BT>": "-...-", "<KN>": "-.--.", "<AS>": ".-...", "<BK>": "-...-.-",
}
# "+" and "=" are the same pattern as <AR> and <BT>; for decoding prefer the prosign names
DECODE = {v: k for k, v in MORSE.items()}
DECODE[".-.-."] = "<AR>"
DECODE["-...-"] = "="
DECODE["-.--."] = "("


def conf_dir():
    return os.environ.get("LSCW_CONF") or os.path.join(os.path.expanduser("~"), ".config/lonestar-cw")


# ------------------------------------------------------------------ settings
DEFAULTS = {
    "method": "practice", "wpm": 18, "tone": 700,
    "rig_host": "127.0.0.1", "rig_port": 4532,
    "serial_port": "", "serial_line": "DTR",
    "audio_in": "", "audio_out": "", "ptt_lead_ms": 150,
    "decode_wpm": "auto", "autolisten": True,
    "my_call": "", "name": "", "qth": "", "rst": "599",
    "log_port": 8090, "theme": "auto", "filter": "normal", "follow_tone": True, "word_help": True,
}


def settings_path():
    return os.path.join(conf_dir(), "settings.json")


def load_settings():
    s = dict(DEFAULTS)
    try:
        s.update({k: v for k, v in json.load(open(settings_path())).items() if k in DEFAULTS})
    except (OSError, ValueError):
        pass
    if not s["my_call"]:                       # borrow the callsign from LoneStar Log
        try:
            lp = os.environ.get("LSL_CONF") or os.path.join(os.path.expanduser("~"), ".config/lonestar-log")
            s["my_call"] = json.load(open(os.path.join(lp, "settings.json"))).get("my_call", "").strip().upper()
        except (OSError, ValueError):
            pass
    return s


def save_settings(new):
    cur = {}
    try:
        cur = json.load(open(settings_path()))
    except (OSError, ValueError):
        pass
    for k, v in new.items():
        if k not in DEFAULTS:
            continue
        if k == "method" and v not in ("practice", "rig", "serial", "audio"):
            raise ValueError("unknown sending method")
        if k in ("wpm", "rig_port", "log_port", "ptt_lead_ms", "tone"):
            v = int(v)
        if k == "wpm" and not 5 <= v <= 45:
            raise ValueError("speed must be 5 to 45 wpm")
        if k == "tone" and not 300 <= v <= 1200:
            raise ValueError("tone must be 300 to 1200 Hz")
        if k == "ptt_lead_ms":
            v = max(0, min(1000, v))
        if k == "serial_line" and v not in ("DTR", "RTS"):
            raise ValueError("line must be DTR or RTS")
        if k == "serial_port" and v and not re.fullmatch(r"/dev/[A-Za-z0-9_./-]+", v):
            raise ValueError("serial port must look like /dev/ttyUSB0")
        if k == "decode_wpm":
            v = "auto" if str(v).lower() in ("", "auto", "0") else int(v)
            if v != "auto" and not 5 <= v <= 45:
                raise ValueError("decoder speed must be auto or 5 to 45")
        if k in ("my_call",):
            v = str(v).strip().upper()
        if k in ("audio_in", "audio_out") and v and not re.fullmatch(r"[A-Za-z0-9_.:\-+@]+", v):
            raise ValueError("audio device name has odd characters")
        if k == "filter" and v not in ("narrow", "normal", "wide"):
            raise ValueError("filter must be narrow, normal or wide")
        if k in ("autolisten", "follow_tone", "word_help"):
            v = bool(v)
        cur[k] = v
    os.makedirs(conf_dir(), exist_ok=True)
    with open(settings_path(), "w") as f:
        json.dump(cur, f, indent=2)
    os.chmod(settings_path(), 0o600)
    return load_settings()


# ------------------------------------------------------------------ encoding (text -> timed elements)
def tokens(text):
    """Split text into characters and <PROSIGN> tokens; unknown characters are dropped."""
    text = text.upper()
    out, i = [], 0
    while i < len(text):
        if text[i] == "<":
            j = text.find(">", i)
            if j > 0 and text[i:j + 1] in MORSE:
                out.append(text[i:j + 1]); i = j + 1; continue
        c = text[i]; i += 1
        if c in MORSE or c == " ":
            out.append(c)
        elif c in "\n\t":
            out.append(" ")
    return out


def plan(text, wpm):
    """List of (key_down, seconds).  PARIS timing: dit = 1.2/wpm s, dah = 3 dits, gaps 1/3/7."""
    u = 1.2 / wpm
    seq, first_in_word = [], True
    toks = tokens(text)
    for n, t in enumerate(toks):
        if t == " ":
            if seq and not seq[-1][0]:
                seq[-1] = (False, 7 * u)       # replaces the 3-dit letter gap
            elif seq:
                seq.append((False, 7 * u))
            continue
        for k, el in enumerate(MORSE[t]):
            seq.append((True, u if el == "." else 3 * u))
            if k < len(MORSE[t]) - 1:
                seq.append((False, u))
        seq.append((False, 3 * u))
    while seq and not seq[-1][0]:
        seq.pop()
    return seq


def duration(text, wpm):
    return sum(d for _, d in plan(text, wpm))


def pretty_morse(text):
    return "   ".join(MORSE[t] if t != " " else "/" for t in tokens(text))


def sidetone_pcm(seq, tone, rate=RATE, vol=0.5):
    """16-bit mono samples for a plan, with 5 ms raised-cosine edges so it does not click."""
    out = bytearray()
    ramp = max(1, int(rate * 0.005))
    phase = 0.0
    w = 2 * math.pi * tone / rate
    for on, secs in seq:
        n = int(round(secs * rate))
        if not on:
            out += b"\x00\x00" * n
            continue
        buf = []
        for i in range(n):
            g = 1.0
            if i < ramp:
                g = 0.5 - 0.5 * math.cos(math.pi * i / ramp)
            elif i > n - ramp:
                g = 0.5 - 0.5 * math.cos(math.pi * (n - i) / ramp)
            buf.append(int(32767 * vol * g * math.sin(phase)))
            phase += w
        out += struct.pack("<%dh" % len(buf), *buf)
    return bytes(out)


# ------------------------------------------------------------------ decoding (audio -> text)
_HANN = {}


def goertzel(samples, freq, rate=RATE):
    """Strength of one tone in the samples (Hann window, so a strong neighbour 300 Hz away leaks very little)."""
    n = len(samples)
    w = _HANN.get(n)
    if w is None:
        w = _HANN[n] = [0.5 - 0.5 * math.cos(2 * math.pi * i / (n - 1)) for i in range(n)]
    coeff = 2 * math.cos(2 * math.pi * freq / rate)
    s1 = s2 = 0.0
    for x, k in zip(samples, w):
        s0 = x * k + coeff * s1 - s2
        s2, s1 = s1, s0
    p = s1 * s1 + s2 * s2 - coeff * s1 * s2
    return math.sqrt(max(p, 0.0)) / n * 4


def find_tone(samples, lo=350, hi=1100, step=20):
    """Strongest tone in the samples, as (Hz, how many times stronger than the average).  (None, 0) if nothing stands out."""
    if len(samples) < RATE // 4:
        return None, 0.0
    seg = samples[-RATE:]
    res = [(goertzel(seg, f), f) for f in range(lo, hi + 1, step)]
    best = max(res)
    avg = sum(m for m, _ in res) / len(res)
    if avg <= 1e-6 or best[0] < 4 * avg or best[0] < 0.004:
        return None, 0.0
    # refine around the best bin
    fine = [(goertzel(seg, f), f) for f in range(best[1] - step, best[1] + step + 1, 5)]
    return max(fine)[1], best[0] / avg


WINS = {"narrow": 40 * RATE // 1000, "normal": 25 * RATE // 1000, "wide": 15 * RATE // 1000}   # window in samples
MARK = "\x01"       # in the decoded text, MARK + character means "not sure about this one"

LEX = set("""CQ DE K KN AR SK BK R TU 73 88 5NN 599 UR RST NAME QTH HW AGN PSE FB OM RIG ANT WX HI ES GM GA GE GN CUL SIG PWR DX
QRL QRZ QRS QRQ QSB QRM QRN QSY QSL TEST OP RPT BTU CFM CPY FER FINE GL GUD HR HPE INFO LID MSG NR NW RX TX TNX TKS VY WID
WKD XYL YL CALL FREQ BAND AGE TEMP RAIN SUN COLD HOT WARM EE TEE CLEAR COPY SRI SORRY OK YES NO THE AND FOR ARE ANY ALL""".split())
CALL_RE = re.compile(r"^[A-Z0-9]{1,2}[0-9][A-Z]{1,4}(/[A-Z0-9]{1,4})?$")
ALPHA = [c for c in MORSE if len(c) == 1 and (c.isalnum() or c in "?/")]


def mdist(a, b):
    """Edit distance between two Morse patterns (one dot or dash added, dropped or swapped = 1)."""
    prev = list(range(len(b) + 1))
    for i, x in enumerate(a, 1):
        cur = [i]
        for j, y in enumerate(b, 1):
            cur.append(min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (x != y)))
        prev = cur
    return prev[-1]


def word_ok(w):
    return w in LEX or w.isdigit() or bool(CALL_RE.match(w))


def suggestions(prev, letters):
    """letters = [(morse_pattern, char, unsure)].  Words that fit the dots and dashes within one or two small slips."""
    word = "".join(c for _, c, _ in letters)
    if not letters or len(letters) > 8 or any(len(c) > 1 for _, c, _ in letters) or word_ok(word):
        return []
    alts = []
    for sym, ch, unsure in letters:
        alts.append([l for l in ALPHA if mdist(sym, MORSE[l]) <= 1 and l != ch])
    out = {}
    n = len(letters)

    def judge(cand, changed):
        if cand in LEX:
            kind = 0
        elif prev in ("DE", "CQ", "TEST") and len(cand) >= 4 and CALL_RE.match(cand):
            kind = 3
        else:
            return
        score = 10 * len(changed) + kind - 4 * sum(1 for i in changed if letters[i][2])
        out[cand] = min(score, out.get(cand, 99))

    for i in range(n):
        for x in alts[i]:
            c1 = word[:i] + x + word[i + 1:]
            judge(c1, [i])
            for j in range(i + 1, n):
                for y in alts[j]:
                    judge(c1[:j] + y + c1[j + 1:], [i, j])
    return [w for w, _ in sorted(out.items(), key=lambda kv: (kv[1], kv[0]))[:3]]


class Decoder:
    def __init__(self, tone=700, fixed_wpm=None, width="normal", follow=True):
        self.set_tone(tone)
        self.fixed = fixed_wpm
        self.unit = 1.2 / (fixed_wpm or 18)
        self.set_width(width)
        self.follow = follow
        self.reset()

    def reset(self):
        self.tail = []
        self.recent = deque(maxlen=RATE * 2)
        self.state = False; self.run = 0; self.pending = 0
        self.floor = 0.0; self.peak = 0.0; self.mag = 0.0; self.warm = []
        self.sym = ""; self.flushed = False; self.spaced = True; self.nel = 0
        self.text = []
        self.ons = deque(maxlen=48)       # recent key-down lengths: dots and dashes sort themselves out of these
        self.unsure = False               # the letter being built has an element that was close to the dot/dash line
        self.cur = []                     # letters of the word being built: (pattern, char, unsure)
        self.words = deque(maxlen=16)     # finished words: (index, previous word text, letters)
        self.nwords = 0

    def set_tone(self, tone):
        self.base = self.tone = int(tone)

    def set_width(self, width):
        self.width = width if width in WINS else "normal"
        self.win = WINS[self.width]

    def set_follow(self, on):
        self.follow = bool(on)
        self.tone = self.base

    def set_fixed(self, wpm):
        self.fixed = wpm
        if wpm:
            self.unit = 1.2 / wpm

    @property
    def wpm(self):
        return round(1.2 / self.unit)

    @property
    def locked(self):
        return self.peak > 0.004 and self.peak > 10.0 * max(self.floor, 1e-6)

    def status(self):
        return {"tone": self.tone, "base": self.base, "wpm": self.wpm, "fixed": bool(self.fixed), "key": self.state,
                "locked": self.locked, "mag": round(self.mag, 5), "floor": round(self.floor, 5), "peak": round(self.peak, 5)}

    # --- feeding
    def feed_pcm(self, data):
        n = len(data) // 2
        self.feed([x / 32768.0 for x in struct.unpack("<%dh" % n, data[:n * 2])])

    def feed(self, samples):
        self.recent.extend(samples)
        self.tail.extend(samples)
        while len(self.tail) >= self.win:
            self._hop(self.tail[:self.win])
            del self.tail[:HOP]

    def _emit(self, s):
        if s == " ":
            if self.spaced:
                return
            self.spaced = True
            self._word_done()
        else:
            self.spaced = False
        self.text.append(s)

    def _word_done(self):
        if self.cur:
            prev = self.words[-1][2] if self.words else ""
            self.nwords += 1
            self.words.append((self.nwords, prev, self.cur))
            self.cur = []

    def _flush_letter(self):
        if self.sym:
            ch = DECODE.get(self.sym, "*")
            unsure = self.unsure or ch == "*"
            self.cur.append((self.sym, ch, unsure))
            self._emit(MARK + ch if unsure else ch)
            self.sym = ""
            self.unsure = False
        self.flushed = True

    def hints(self, count=4):
        out = []
        for idx, prev, letters in list(self.words)[-count:]:
            word = "".join(c for _, c, _ in letters)
            maybe = suggestions(prev, letters)
            if maybe:
                out.append({"idx": idx, "seen": word, "maybe": maybe})
        return out

    def _follow(self, win):
        m = goertzel(win, self.tone)
        lo = goertzel(win, self.tone - 15)
        hi = goertzel(win, self.tone + 15)
        if hi > m * 1.04 and hi > lo and self.tone < self.base + 150 and self.tone < 1200:
            self.tone += 2
        elif lo > m * 1.04 and lo > hi and self.tone > self.base - 150 and self.tone > 300:
            self.tone -= 2

    def _hop(self, win):
        m = goertzel(win, self.tone)
        self.mag = m
        if self.state and self.follow:
            self._follow(win)
        if len(self.warm) < 30:                 # first 0.3 s: learn what the noise looks like before judging anything
            self.warm.append(m)
            self.floor = sorted(self.warm)[len(self.warm) // 2]
            self.peak = max(m, self.peak)
            return
        self.peak = max(m, self.peak * 0.9995)
        if not self.state and m < self.floor + 0.25 * max(self.peak - self.floor, 0.0) + 1e-9:
            self.floor += (m - self.floor) * 0.05          # follow the noise, not the tone's own tail
        span = max(self.peak - self.floor, 0.0)
        hi = self.floor + 0.5 * span
        lo = self.floor + 0.35 * span
        want = self.locked and (m > (lo if self.state else hi))
        self.run += 1
        if want != self.state:
            self.pending += 1
            if self.pending >= 2:
                dur = (self.run - self.pending) * 0.01
                self._run_done(self.state, dur)
                self.state = want
                self.run = self.pending
                self.pending = 0
        else:
            self.pending = 0
        if not self.state and (self.sym or not self.flushed):
            t = self.run * 0.01
            if self.sym and t >= 2.0 * self.unit:
                self._flush_letter()
        if not self.state and self.flushed and t_ok(self.run * 0.01, self.unit):
            self._emit(" ")

    def _centers(self):
        """Sort the recent key-down lengths into a short group (dots) and a long group (dashes)."""
        xs = list(self.ons)
        c1, c2 = self.unit, 3 * self.unit
        a = b = []
        for _ in range(6):
            a = [x for x in xs if abs(x - c1) <= abs(x - c2)]
            b = [x for x in xs if abs(x - c1) > abs(x - c2)]
            if a:
                c1 = sum(a) / len(a)
            if b:
                c2 = sum(b) / len(b)
        return c1, c2, bool(a), bool(b)

    def _threshold(self):
        if self.fixed or len(self.ons) < 6:
            return 2.0 * self.unit
        c1, c2, ha, hb = self._centers()
        if ha and hb and 2.0 <= c2 / c1 <= 4.5:
            return (c1 + c2) / 2
        return 2.0 * self.unit

    def _run_done(self, was_on, dur):
        if not was_on:
            return                      # gaps are judged while they are still running (letter and word gaps)
        if dur < 0.015:
            return
        thr = self._threshold()
        dit = dur < thr
        if abs(dur - thr) < 0.2 * thr:
            self.unsure = True
        self.sym += "." if dit else "-"
        self.flushed = False
        if len(self.sym) > 8:
            self._flush_letter()
        self.ons.append(dur)
        if self.fixed:
            return
        if len(self.ons) < 6:
            new = dur if dit else dur / 3.0
            a = 0.5 if self.nel < 8 else 0.25          # learn the speed quickly at the start of a signal
            self.nel += 1
            self.unit = min(0.24, max(0.024, (1 - a) * self.unit + a * new))
        else:
            c1, c2, ha, hb = self._centers()
            if ha and hb and 2.0 <= c2 / c1 <= 4.5:
                est = (c1 + c2 / 3.0) / 2
            elif hb and not ha:
                est = c2 / 3.0
            else:
                est = c1
            self.unit = min(0.24, max(0.024, 0.5 * self.unit + 0.5 * est))

    def take(self):
        s = "".join(self.text)
        self.text = []
        return s


def t_ok(t, unit):
    return t >= 4.5 * unit


# ------------------------------------------------------------------ radio control (rigctld)
def rc(host, port, cmd, timeout=1.5, lines=1):
    """One rigctld command; returns the reply lines."""
    try:
        s = socket.create_connection((host, int(port)), timeout=timeout)
    except OSError:
        raise RuntimeError("no radio control (rigctld) on %s:%s - start the radio from the Shack first" % (host, port))
    try:
        s.settimeout(timeout)
        s.sendall(cmd.encode("ascii", "replace") + b"\n")
        buf = b""
        while True:
            ch = s.recv(512)
            if not ch:
                break
            buf += ch
            if buf.startswith(b"RPRT") or buf.count(b"\n") >= lines:
                break
    except OSError:
        pass
    finally:
        s.close()
    return buf.decode("ascii", "replace").split("\n")


def rig_info(s):
    try:
        f = rc(s["rig_host"], s["rig_port"], "f\nm", lines=3)
        hz = float(f[0])
        mode = f[1].strip() if len(f) > 1 and not f[1].startswith("RPRT") else ""
        return {"ok": True, "freq_hz": int(hz), "freq_mhz": round(hz / 1e6, 6), "rig_mode": mode}
    except (RuntimeError, ValueError) as e:
        return {"ok": False, "err": str(e) if isinstance(e, RuntimeError) else "radio did not answer"}


def rig_morse_text(text):
    """Radio keyers know letters, digits and a few signs; map our prosigns to what they accept."""
    t = text.upper()
    for a, b in (("<AR>", "+"), ("<BT>", "="), ("<KN>", "("), ("<SK>", "SK"), ("<AS>", "AS"), ("<BK>", "BK")):
        t = t.replace(a, b)
    return "".join(c for c in t if c.isalnum() or c in " .,?/=+-:'()@")


def chunks(text, n=24):
    out, cur = [], ""
    for w in text.split(" "):
        if len(cur) + len(w) + (1 if cur else 0) > n:
            if cur:
                out.append(cur)
            cur = w[:n]
        else:
            cur = (cur + " " + w) if cur else w
    if cur:
        out.append(cur)
    return out


# ------------------------------------------------------------------ audio in/out helpers
def audio_env():
    """An empty PULSE_SERVER (it happens when a launcher passes an unset variable on) makes parec/pacat say "Invalid server"."""
    e = dict(os.environ)
    if not e.get("PULSE_SERVER"):
        e.pop("PULSE_SERVER", None)
    return e


def rec_cmd(dev):
    if os.environ.get("LSCW_REC_CMD"):
        return os.environ["LSCW_REC_CMD"].split()
    c = ["parec", "--format=s16le", "--rate=%d" % RATE, "--channels=1", "--latency-msec=20"]
    if dev:
        c.append("--device=" + dev)
    return c


def play_cmd(dev):
    if os.environ.get("LSCW_PLAY_CMD"):
        return os.environ["LSCW_PLAY_CMD"].split()
    c = ["pacat", "--playback", "--format=s16le", "--rate=%d" % RATE, "--channels=1", "--latency-msec=40"]
    if dev:
        c.append("--device=" + dev)
    return c


def list_devices():
    out = {"sources": [], "sinks": []}
    for kind in ("sources", "sinks"):
        try:
            r = subprocess.run(["pactl", "list", "short", kind], capture_output=True, text=True, timeout=3, env=audio_env())
            for ln in r.stdout.splitlines():
                p = ln.split("\t")
                if len(p) > 1 and not p[1].endswith(".monitor"):
                    out[kind].append(p[1])
        except (OSError, subprocess.SubprocessError):
            pass
    return out


# ------------------------------------------------------------------ the engine: listener + sender
class Engine:
    def __init__(self):
        self.lock = threading.Lock()
        self.dec = Decoder()
        self.rx_buf = ""; self.rx_total = 0
        self.rx_err = ""; self.listening = False
        self._rec = None; self._rec_gen = 0
        self.armed_until = 0.0
        self.tx = {"busy": False, "text": "", "err": "", "method": "", "queue": 0}
        self._q = deque(); self._cancel = threading.Event(); self._wake = threading.Event()
        self._serial_fd = None
        threading.Thread(target=self._tx_loop, daemon=True).start()

    # --- listening
    def listen(self, on):
        s = load_settings()
        with self.lock:
            self._rec_gen += 1
            gen = self._rec_gen
            old, self._rec = self._rec, None
        if old:
            try:
                old.kill()
            except OSError:
                pass
        self.listening = False
        if not on:
            return
        self.apply(s)
        self.dec.reset()
        try:
            p = subprocess.Popen(rec_cmd(s["audio_in"]), stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=audio_env())
        except OSError:
            self.rx_err = "Cannot read audio (parec is missing). Install pulseaudio-utils."
            return
        time.sleep(0.4)
        if p.poll() is not None:       # it died at once: say why
            why = ""
            try:
                why = p.stderr.read(400).decode("utf-8", "replace").strip().splitlines()[-1]
            except (OSError, IndexError):
                pass
            self.rx_err = "The audio input would not start (%s): %s" % (" ".join(rec_cmd(s["audio_in"])), why or "no message, exit code %s" % p.returncode)
            return
        self.rx_err = ""
        self._rec = p
        self.listening = True
        threading.Thread(target=self._rx_loop, args=(p, gen), daemon=True).start()

    def apply(self, s):
        self.dec.set_tone(s["tone"])
        self.dec.set_width(s["filter"])
        self.dec.set_follow(s["follow_tone"])
        self.dec.set_fixed(None if s["decode_wpm"] == "auto" else int(s["decode_wpm"]))

    def _rx_loop(self, p, gen):
        while True:
            data = p.stdout.read(1600)
            if not data:
                break
            with self.lock:
                if gen != self._rec_gen:
                    return
                self.dec.feed_pcm(data)
                t = self.dec.take()
                if t:
                    self.rx_buf = (self.rx_buf + t)[-20000:]
                    self.rx_total += len(t)
        if gen == self._rec_gen:
            self.listening = False
            why = ""
            try:
                why = p.stderr.read(400).decode("utf-8", "replace").strip().splitlines()[-1]
            except (OSError, IndexError):
                pass
            self.rx_err = "The audio input stopped" + (": " + why if why else ".")

    def rx(self, since):
        with self.lock:
            base = self.rx_total - len(self.rx_buf)
            start = max(0, since - base)
            hints = self.dec.hints() if load_settings()["word_help"] else []
            return {"text": self.rx_buf[start:], "seq": self.rx_total, "status": self.dec.status(), "hints": hints,
                    "listening": self.listening, "err": self.rx_err}

    def clear_rx(self):
        with self.lock:
            self.rx_buf = ""; self.rx_total = 0

    def find_tone(self):
        with self.lock:
            data = list(self.dec.recent)
        f, ratio = find_tone(data)
        if f:
            self.dec.set_tone(f)
            save_settings({"tone": f})
        return {"tone": f, "strength": round(ratio, 1)}

    # --- arming (transmit safety)
    def arm(self, on):
        self.armed_until = time.time() + ARM_SECONDS if on else 0.0

    def armed(self):
        return time.time() < self.armed_until

    # --- sending
    def send(self, text):
        s = load_settings()
        text = text.upper()[:400]
        if not tokens(text):
            raise ValueError("nothing to send")
        if s["method"] != "practice":
            if not self.armed():
                raise PermissionError("Transmit is not armed. Press Arm transmit first.")
            self.armed_until = time.time() + ARM_SECONDS      # using it keeps it armed
        self._q.append(text)
        self.tx["queue"] = len(self._q)
        self._wake.set()

    def stop(self):
        self._q.clear()
        self._cancel.set()
        self._wake.set()
        s = load_settings()
        if s["method"] == "rig":
            try:
                rc(s["rig_host"], s["rig_port"], "\\stop_morse", timeout=0.8)
            except RuntimeError:
                pass

    def _tx_loop(self):
        while True:
            self._wake.wait()
            self._wake.clear()
            while self._q:
                text = self._q.popleft()
                self._cancel.clear()
                s = load_settings()
                self.tx.update(busy=True, text=text, err="", method=s["method"], queue=len(self._q))
                try:
                    getattr(self, "_tx_" + s["method"])(text, s)
                except Exception as e:       # report, never crash the loop
                    self.tx["err"] = str(e)
                    self._q.clear()
                finally:
                    self._key_off(s)
                self.tx.update(busy=False, text="", queue=len(self._q))

    def _sleep(self, secs):
        """Sleep but wake up at once on Stop.  Returns False if stopped."""
        return not self._cancel.wait(secs)

    def _key_off(self, s):
        if s["method"] == "serial" and self._serial_fd is not None:
            try:
                self._serial_set(False, s)
            except Exception:
                pass

    # practice and audio: a tone through the sound card
    def _play(self, text, s):
        pcm = sidetone_pcm(plan(text, s["wpm"]), s["tone"])
        p = subprocess.Popen(play_cmd(s["audio_out"]), stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env=audio_env())
        try:
            for i in range(0, len(pcm), 3200):
                if self._cancel.is_set():
                    p.kill()
                    return
                p.stdin.write(pcm[i:i + 3200])
            p.stdin.close()
            while p.poll() is None:
                if self._cancel.is_set():
                    p.kill()
                    return
                time.sleep(0.02)
        except (BrokenPipeError, OSError):
            raise RuntimeError("Cannot play audio (pacat missing or the output device is wrong). This is the %s method; to key the radio over the serial port, open Settings and set How to send to the DTR/RTS line." % load_settings()["method"])

    def _tx_practice(self, text, s):
        self._play(text, s)

    def _tx_audio(self, text, s):
        host, port = s["rig_host"], s["rig_port"]
        rc(host, port, "T 1")
        try:
            if not self._sleep(s["ptt_lead_ms"] / 1000.0):
                return
            self._play(text, s)
        finally:
            try:
                rc(host, port, "T 0")
            except RuntimeError:
                pass

    def _tx_rig(self, text, s):
        host, port = s["rig_host"], s["rig_port"]
        rc(host, port, "L KEYSPD %d" % s["wpm"])
        for c in chunks(rig_morse_text(text)):
            if self._cancel.is_set():
                return
            r = rc(host, port, "b " + c)
            if r and r[0].startswith("RPRT") and not r[0].startswith("RPRT 0"):
                raise RuntimeError("The radio refused the CW text (%s). Put it in CW mode, or use the DTR/RTS or sound-card method." % r[0])
            if not self._sleep(duration(c, s["wpm"]) + 0.15):
                return

    def _tx_serial(self, text, s):
        if not s["serial_port"]:
            raise RuntimeError("Pick the serial port for keying in Settings.")
        seq = plan(text, s["wpm"])
        t = time.perf_counter()
        for on, secs in seq:
            if self._cancel.is_set():
                return
            self._serial_set(on, s)
            t += secs
            while True:
                left = t - time.perf_counter()
                if left <= 0 or self._cancel.is_set():
                    break
                time.sleep(min(left, 0.004) if left > 0.004 else 0)
        self._serial_set(False, s)

    def _serial_set(self, on, s):
        import fcntl, termios
        if self._serial_fd is None:
            if not s["serial_port"]:
                return
            try:
                fd = os.open(s["serial_port"], os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
            except OSError as e:
                raise RuntimeError("Cannot open %s: %s" % (s["serial_port"], e.strerror))
            self._serial_fd = fd
            for bit in (termios.TIOCM_DTR, termios.TIOCM_RTS):      # opening a port raises both lines; drop them
                fcntl.ioctl(fd, termios.TIOCMBIC, struct.pack("I", bit))
        bit = termios.TIOCM_DTR if s["serial_line"] == "DTR" else termios.TIOCM_RTS
        fcntl.ioctl(self._serial_fd, termios.TIOCMBIS if on else termios.TIOCMBIC, struct.pack("I", bit))

    def test_key(self):
        """Key the radio for about one second and say what happened, step by step (for finding why a radio does not key)."""
        s = load_settings()
        m = s["method"]
        out = ["Method: %s" % {"practice": "practice (nothing is transmitted)", "rig": "radio keyer (Hamlib)", "serial": "DTR/RTS line", "audio": "sound card tone"}[m]]
        if m == "practice":
            out.append("Practice never keys the radio. Pick another method in Settings.")
            return out
        if not self.armed():
            raise PermissionError("Transmit is not armed. Press Arm transmit first.")
        self.armed_until = time.time() + ARM_SECONDS
        if m == "rig":
            ri = rig_info(s)
            if not ri["ok"]:
                out.append("Radio control: NOT CONNECTED (%s)" % ri["err"])
                return out
            out.append("Radio control: connected, %s Hz, mode %s" % (ri["freq_hz"], ri["rig_mode"] or "?"))
            if ri["rig_mode"] not in ("CW", "CWR", "CW-R", "CWN"):
                out.append("NOTE: the radio is in %s mode. The keyer only sends in CW mode. Use \"Set the radio to CW mode\" in Settings." % (ri["rig_mode"] or "an unknown"))
            r = rc(s["rig_host"], s["rig_port"], "L KEYSPD %d" % s["wpm"])
            out.append("Set speed %d wpm: %s" % (s["wpm"], (r[0] if r and r[0] else "no reply")))
            r = rc(s["rig_host"], s["rig_port"], "b TEST", timeout=3)
            reply = r[0] if r and r[0] else "no reply"
            out.append("Send 'TEST' with the radio's keyer: %s" % reply)
            if reply.startswith("RPRT 0"):
                out.append("Hamlib accepted it. If the radio did not transmit: check it is in CW mode, break-in (BK-IN) is on, and the power is set.")
            else:
                out.append("Hamlib or the radio refused it, so this radio or Hamlib version cannot send CW text this way. Use the DTR/RTS method.")
            return out
        if m == "audio":
            out.append("The sound card tone method keys PTT, then plays a tone. Use Send to try it; it needs USB mode, not CW.")
            return out
        if not s["serial_port"]:
            out.append("No serial port is chosen. Pick one in Settings.")
            return out
        import fcntl, termios
        bit = termios.TIOCM_DTR if s["serial_line"] == "DTR" else termios.TIOCM_RTS
        name = s["serial_line"]

        def lines(fd):
            v = struct.unpack("I", fcntl.ioctl(fd, termios.TIOCMGET, struct.pack("I", 0)))[0]
            return ("DTR " + ("high" if v & termios.TIOCM_DTR else "low") + ", RTS " + ("high" if v & termios.TIOCM_RTS else "low"))
        try:
            self.close_serial()
            self._serial_set(False, s)
            fd = self._serial_fd
            out.append("Opened %s. Lines now: %s" % (s["serial_port"], lines(fd)))
            self._serial_set(True, s)
            time.sleep(0.15)
            now = lines(fd)
            out.append("%s raised for 1 second. Lines now: %s" % (name, now))
            time.sleep(1.0)
            self._serial_set(False, s)
            out.append("%s lowered. Lines now: %s" % (name, lines(fd)))
            if (name + " high") not in now:
                out.append("The %s line did NOT go high. The serial driver refused to set it (another program, hardware flow control, or the wrong port)." % name)
            else:
                out.append("The %s line went high on %s. If the radio did not transmit, the radio is not listening to that line: its PC KEYING menu must be set to %s on THIS port, and the radio must be in CW mode with break-in on." % (name, s["serial_port"], name))
        except OSError as e:
            out.append("Serial error: %s" % e.strerror)
        except RuntimeError as e:
            out.append(str(e))
        finally:
            self._key_off(s)
        return out

    def close_serial(self):
        if self._serial_fd is not None:
            try:
                os.close(self._serial_fd)
            except OSError:
                pass
            self._serial_fd = None


ENGINE = None


# ------------------------------------------------------------------ logging to LoneStar Log
def log_to_lsl(d, s):
    call = re.sub(r"[^A-Za-z0-9/]", "", str(d.get("call", ""))).upper()
    if not call:
        raise ValueError("enter their callsign first")
    q = {"call": call, "mode": "CW", "rst_sent": d.get("rst_sent") or s["rst"], "rst_rcvd": d.get("rst_rcvd") or s["rst"],
         "name": d.get("name", ""), "qth": d.get("qth", ""), "source": "lonestar-cw", "comment": d.get("comment", "")}
    ri = rig_info(s)
    if ri["ok"]:
        q["freq"] = ri["freq_mhz"]
    elif d.get("freq"):
        q["freq"] = d["freq"]
    req = urllib.request.Request("http://127.0.0.1:%d/api/qso" % int(s["log_port"]), data=json.dumps(q).encode(),
                                 headers={"Content-Type": "application/json", "X-LSL": "1"}, method="POST")
    try:
        r = json.load(urllib.request.urlopen(req, timeout=3))
    except OSError:
        raise RuntimeError("LoneStar Log is not running. Open it from the menu, then try again.")
    return {"ok": True, "id": r.get("id"), "freq": q.get("freq")}


# ------------------------------------------------------------------ HTTP
class Handler(BaseHTTPRequestHandler):
    server_version = "LoneStarCW/" + VERSION
    protocol_version = "HTTP/1.1"

    def log_message(self, *a):
        pass

    def _host_ok(self):
        return (self.headers.get("Host") or "").split(":")[0] in ("127.0.0.1", "localhost", "[::1]")

    def _send(self, code, body, ctype="application/json"):
        if isinstance(body, (dict, list)):
            body = json.dumps(body).encode()
        elif isinstance(body, str):
            body = body.encode()
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def _json(self):
        try:
            n = int(self.headers.get("Content-Length") or 0)
            return json.loads(self.rfile.read(n) or b"{}") if n else {}
        except ValueError:
            return {}

    def do_GET(self):
        if not self._host_ok():
            return self._send(403, {"error": "bad host"})
        u = urllib.parse.urlparse(self.path)
        q = urllib.parse.parse_qs(u.query)
        p, s = u.path, load_settings()
        E = ENGINE
        if p in ("/", "/index.html"):
            return self._send(200, open(os.path.join(HERE, "index.html"), "rb").read(), "text/html; charset=utf-8")
        if p == "/api/ping":
            return self._send(200, {"ok": True, "app": "lonestar-cw", "version": VERSION})
        if p == "/api/state":
            safe = dict(s)
            return self._send(200, {"settings": safe, "armed": E.armed(), "arm_left": max(0, int(E.armed_until - time.time())),
                                    "tx": dict(E.tx), "listening": E.listening, "rx_err": E.rx_err})
        if p == "/api/rx":
            try:
                since = int(q.get("since", ["0"])[0])
            except ValueError:
                since = 0
            r = E.rx(since)
            r["armed"] = E.armed(); r["tx"] = dict(E.tx)
            return self._send(200, r)
        if p == "/api/rig":
            return self._send(200, rig_info(s))
        if p == "/api/devices":
            return self._send(200, list_devices())
        if p == "/api/morse":
            t = q.get("text", [""])[0][:200]
            return self._send(200, {"morse": pretty_morse(t), "seconds": round(duration(t, s["wpm"]), 1)})
        self._send(404, {"error": "not found"})

    def do_POST(self):
        if not self._host_ok() or self.headers.get("X-LSL") != "1":
            return self._send(403, {"error": "forbidden"})
        p = urllib.parse.urlparse(self.path).path
        d = self._json()
        s = load_settings()
        E = ENGINE
        try:
            if p == "/api/send":
                E.send(str(d.get("text", "")))
                return self._send(200, {"ok": True})
            if p == "/api/stop":
                E.stop()
                return self._send(200, {"ok": True})
            if p == "/api/arm":
                E.arm(bool(d.get("on")))
                return self._send(200, {"ok": True, "armed": E.armed()})
            if p == "/api/listen":
                E.listen(bool(d.get("on")))
                return self._send(200, {"ok": True, "listening": E.listening, "err": E.rx_err})
            if p == "/api/clear":
                E.clear_rx()
                return self._send(200, {"ok": True})
            if p == "/api/find-tone":
                return self._send(200, E.find_tone())
            if p == "/api/settings":
                ns = save_settings(d)
                E.apply(ns)
                E.close_serial()
                return self._send(200, {"ok": True})
            if p == "/api/test-key":
                return self._send(200, {"lines": E.test_key()})
            if p == "/api/set-cw":
                r = rc(s["rig_host"], s["rig_port"], "M CW 0")
                return self._send(200, {"ok": bool(r) and r[0].startswith("RPRT 0"), "reply": r[0] if r else ""})
            if p == "/api/log":
                return self._send(200, log_to_lsl(d, s))
        except PermissionError as e:
            return self._send(403, {"error": str(e)})
        except (ValueError, TypeError, RuntimeError) as e:
            return self._send(400, {"error": str(e)})
        self._send(404, {"error": "not found"})


def serve(port, listen=True):
    global ENGINE
    ENGINE = Engine()
    if listen and load_settings()["autolisten"]:
        ENGINE.listen(True)
    ThreadingHTTPServer.allow_reuse_address = True
    srv = ThreadingHTTPServer(("127.0.0.1", port), Handler)
    srv.daemon_threads = True
    try:
        srv.serve_forever()
    finally:
        ENGINE.stop()
        ENGINE.close_serial()


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description="LoneStar CW server")
    ap.add_argument("--port", type=int, default=int(os.environ.get("LSCW_PORT", PORT)))
    ap.add_argument("--no-listen", action="store_true")
    a = ap.parse_args()
    try:
        serve(a.port, not a.no_listen)
    except KeyboardInterrupt:
        pass
