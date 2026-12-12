#!/usr/bin/env python3
"""File bookkeeping for lonestar-convert.sh (standard library only).

  manifest --out FILE          write what is in the tracked folders right now
  backup   --manifest BEFORE --out TAR    keep a copy of the files that could be edited in place
  restore  --undo DIR [--dry-run]         put back what the conversion changed

A manifest is a JSON file {path: [kind, size, mtime_ns, link]} for files ("f"), symlinks ("l")
and folders ("d"). "restore" compares three states of every path:
    before   (taken before the conversion)
    after    (taken when the conversion finished)
    now      (taken at rollback time)
and only acts on paths the conversion itself changed (before != after):
    now == before   already original, nothing to do
    now == after    untouched since the conversion -> delete it (it was added) or restore it from the backup
    otherwise       you or an update changed it since: left alone and reported
Files owned by a package that was upgraded during the conversion are left alone too (apt keeps
the new version), and a few system files are never touched (see NEVER).
LSC_ROOT=<dir> works on a copy of the tree (used by the tests).
"""
import argparse
import json
import os
import subprocess
import sys
import tarfile

ROOT = os.environ.get("LSC_ROOT", "")

# Folders whose contents are listed in the manifest (to find what the conversion added or changed)
TRACK = [
    "/etc", "/usr/local", "/opt", "/var/lib/lonestar",
    "/usr/share/lonestar", "/usr/share/doc/lonestar-nix",
    "/usr/share/applications", "/usr/share/glib-2.0/schemas", "/usr/share/desktop-directories",
    "/usr/share/plymouth", "/usr/share/ubiquity-slideshow",
    "/usr/lib/os-release", "/usr/lib/linuxmint", "/usr/lib/firefox",
]
# Of those, the ones where files are edited in place and so a copy is kept
BACKUP = [
    "/etc", "/usr/local", "/usr/share/applications", "/usr/share/glib-2.0/schemas",
    "/usr/share/desktop-directories", "/usr/share/plymouth", "/usr/lib/os-release",
    "/usr/lib/linuxmint", "/usr/lib/firefox",
]
# Never listed, copied or restored: accounts, network identity, certificates, caches, dpkg's own data
NEVER = [
    "/etc/passwd", "/etc/shadow", "/etc/group", "/etc/gshadow", "/etc/subuid", "/etc/subgid",
    "/etc/machine-id", "/etc/resolv.conf", "/etc/hostname", "/etc/hosts", "/etc/fstab",
    "/etc/crypttab", "/etc/mtab", "/etc/ld.so.cache", "/etc/alternatives", "/etc/ssl",
    "/etc/ca-certificates", "/etc/ca-certificates.conf", "/etc/dpkg", "/etc/NetworkManager/system-connections",
    "/etc/cups", "/etc/ssh", "/etc/sudoers", "/etc/shells", "/etc/mailcap", "/etc/udev/hwdb.bin",
]
MAX_BACKUP = 50 * 1024 * 1024   # bigger files are listed but not copied


def real(p):
    return ROOT + p


def never(p):
    return any(p == n or p.startswith(n + "/") for n in NEVER) or p.endswith(".dpkg-new") or p.endswith(".dpkg-old")


def entry(p):
    """The comparable state of one path, or None if it does not exist."""
    try:
        st = os.lstat(real(p))
    except OSError:
        return None
    if os.path.islink(real(p)):
        return ["l", 0, 0, os.readlink(real(p))]
    if os.path.isdir(real(p)):
        return ["d", 0, 0, ""]
    return ["f", st.st_size, st.st_mtime_ns, ""]


def scan(roots):
    out = {}
    for r in roots:
        top = real(r)
        if not os.path.lexists(top):
            continue
        if not os.path.isdir(top) or os.path.islink(top):
            if not never(r):
                e = entry(r)
                if e:
                    out[r] = e
            continue
        for d, dirs, files in os.walk(top, followlinks=False):
            rel = d[len(ROOT):] if ROOT else d
            if never(rel):
                dirs[:] = []
                continue
            dirs[:] = [x for x in dirs if not never(rel.rstrip("/") + "/" + x)]
            e = entry(rel)
            if e:
                out[rel] = e
            for f in files:
                p = rel.rstrip("/") + "/" + f
                if never(p):
                    continue
                e = entry(p)
                if e:
                    out[p] = e
    return out


def load(p):
    with open(p) as f:
        return json.load(f)


def cmd_manifest(a):
    data = {"roots": TRACK, "entries": scan(TRACK)}
    with open(a.out, "w") as f:
        json.dump(data, f)
    print("%d paths listed" % len(data["entries"]))


def cmd_backup(a):
    entries = load(a.manifest)["entries"]
    n = 0
    with tarfile.open(a.out, "w:gz") as tar:
        for p in sorted(entries):
            if not any(p == b or p.startswith(b + "/") for b in BACKUP):
                continue
            kind, size = entries[p][0], entries[p][1]
            if kind == "d" or (kind == "f" and size > MAX_BACKUP):
                continue
            try:
                tar.add(real(p), arcname=p.lstrip("/"), recursive=False)
                n += 1
            except OSError as e:
                print("  not copied: %s (%s)" % (p, e))
    print("%d files kept in %s" % (n, a.out))


def owner(p):
    """Name of the package that owns the path, or None."""
    try:
        r = subprocess.run(["dpkg-query", "-S", p], capture_output=True, text=True)
    except OSError:
        return None
    if r.returncode != 0 or ": " not in r.stdout:
        return None
    return r.stdout.split(": ", 1)[0].split(":")[0].split(",")[0].strip()


def read_versions(path):
    v = {}
    try:
        with open(path) as f:
            for line in f:
                parts = line.rstrip("\n").split("\t")
                if len(parts) == 2:
                    v[parts[0].split(":")[0]] = parts[1]
    except OSError:
        pass
    return v


def remove(p):
    t = real(p)
    try:
        if os.path.isdir(t) and not os.path.islink(t):
            os.rmdir(t)
        else:
            os.unlink(t)
        return True
    except OSError:
        return False


def restore_member(tar, p, ns=None):
    m = tar.getmember(p.lstrip("/"))
    t = real(p)
    os.makedirs(os.path.dirname(t), exist_ok=True)
    if m.issym():
        if os.path.lexists(t):
            os.unlink(t)
        os.symlink(m.linkname, t)
        return
    src = tar.extractfile(m)
    tmp = t + ".lonestar-restore"
    with open(tmp, "wb") as out:
        out.write(src.read())
    os.chmod(tmp, m.mode)
    try:
        os.chown(tmp, m.uid, m.gid)
    except (PermissionError, OSError):
        pass
    # the exact original time comes from the manifest (tar keeps it less precisely)
    mt = int(ns) if ns else int(round(m.mtime * 10**9))
    os.utime(tmp, ns=(mt, mt))
    os.replace(tmp, t)


def cmd_restore(a):
    before = load(os.path.join(a.undo, "before.manifest.json"))
    after = load(os.path.join(a.undo, "after.manifest.json"))
    now = scan(before["roots"])
    be, ae = before["entries"], after["entries"]
    vb = read_versions(os.path.join(a.undo, "packages.before"))
    va = read_versions(os.path.join(a.undo, "packages.after"))
    upgraded = {p for p in vb if p in va and vb[p] != va[p]}
    tarpath = os.path.join(a.undo, "files.tar.gz")
    tar = tarfile.open(tarpath) if os.path.exists(tarpath) else None
    names = set(tar.getnames()) if tar else set()

    def cmp(x, y):
        # kind, size, link must match; mtime is compared for files only
        if x is None or y is None:
            return x is y
        return x[0] == y[0] and x[1] == y[1] and x[3] == y[3] and (x[0] != "f" or x[2] == y[2])

    deleted = restored = kept = skipped = 0
    msgs = []
    paths = sorted(set(be) | set(ae))
    dirs_added = []
    for p in paths:
        if never(p):
            continue
        b, af, c = be.get(p), ae.get(p), now.get(p)
        if cmp(b, af):
            continue          # the conversion did not change it
        if cmp(c, b):
            continue          # already original
        if not cmp(c, af):
            kept += 1
            msgs.append("  left alone (changed since the conversion): %s" % p)
            continue
        if (b and b[0] == "d") or (af and af[0] == "d"):
            if b is None:
                dirs_added.append(p)
            continue
        own = owner(p) if (c is not None and not p.startswith(("/opt", "/usr/local"))) else None
        if own and own in upgraded:
            skipped += 1
            msgs.append("  left alone (package %s was updated during the conversion): %s" % (own, p))
            continue
        if b is None:                       # added by the conversion
            if a.dry_run:
                print("  would delete  %s" % p)
            elif remove(p):
                deleted += 1
            continue
        key = p.lstrip("/")                 # changed or removed: put the old file back
        if key not in names:
            skipped += 1
            msgs.append("  no backup copy (too large or not kept): %s" % p)
            continue
        if a.dry_run:
            print("  would restore %s" % p)
        else:
            restore_member(tar, p, b[2] if b and b[0] == "f" else None)
            restored += 1
    for p in sorted(dirs_added, key=len, reverse=True):
        if not a.dry_run:
            remove(p)        # only succeeds if it is empty
    for m in msgs:
        print(m)
    print("files: %d put back, %d removed, %d left alone, %d skipped" % (restored, deleted, kept, skipped))


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    s = sub.add_parser("manifest"); s.add_argument("--out", required=True); s.set_defaults(f=cmd_manifest)
    s = sub.add_parser("backup"); s.add_argument("--manifest", required=True); s.add_argument("--out", required=True); s.set_defaults(f=cmd_backup)
    s = sub.add_parser("restore"); s.add_argument("--undo", required=True); s.add_argument("--dry-run", action="store_true"); s.set_defaults(f=cmd_restore)
    a = ap.parse_args()
    a.f(a)


if __name__ == "__main__":
    main()
