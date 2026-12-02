#!/usr/bin/env python3
"""Propose a new .github/release/approved-beta-notice.json for owner review.

This tool CANNOT prove approval. --approval-record-id is only a label the caller supplies; the
approval itself is the owner's review and merge of the resulting change into protected main.
The tool never writes the in-repo descriptor, never pushes, and never touches pointer.json,
downloads.json or the prototype pointer/catalog. It reads ONLY an installer-v1 pointer plus
read-only release data, repeats the checks the app makes before offering a release (so a
descriptor cannot pass here and fail in the app), re-downloads the installer and compares its
sha256 and size, and writes the proposal atomically only after every check passed.

Usage:
  build_beta_descriptor.py --pointer installer-pointer.json --approval-record-id ID --out PROPOSED.json
      [--current approved-beta-notice.json] (--repo OWNER/REPO | --fixture data.json)
Exit 0: proposal written. Exit 1: refused, nothing written.
"""
import argparse, base64, datetime, hashlib, json, os, re, subprocess, sys, tempfile

REPO_FIXED = "my-sochen/Start-app"
APPROVAL_RE = re.compile(r"[A-Za-z0-9._-]{1,128}")
VERSION_RE = re.compile(r"(0|[1-9][0-9]{0,8})\.(0|[1-9][0-9]{0,8})\.(0|[1-9][0-9]{0,8})-beta\.(0|[1-9][0-9]{0,8})")
HEX40 = re.compile(r"[0-9a-f]{40}")
HEX64 = re.compile(r"[0-9a-f]{64}")
PROTECTED = os.path.join(".github", "release", "approved-beta-notice.json")
POINTER_KEYS = {"schema", "channel", "layout", "version", "tag", "commit", "asset", "url", "sha256", "size"}


class Refuse(Exception):
    pass


def need(cond, why):
    if not cond:
        raise Refuse(why)


def vkey(v):
    m = VERSION_RE.fullmatch(v)
    need(m is not None, "version is not X.Y.Z-beta.N")
    return tuple(int(x) for x in m.groups())


def is_int(v):
    return type(v) is int


# ---- data sources (read-only) -------------------------------------------------
class Fixture:
    def __init__(self, data):
        self.d = data

    def release_by_tag(self, tag): return self.d["release_by_tag"][tag]
    def release(self, rid): return self.d["releases"][str(rid)]
    def asset(self, aid): return self.d["assets"][str(aid)]
    def asset_page(self, rid, page): return self.d["asset_pages"][str(rid)][page - 1] if page <= len(self.d["asset_pages"][str(rid)]) else []
    def tag_ref(self, tag): return self.d["tag_refs"][tag]
    def tag_obj(self, sha): return self.d["tag_objs"][sha]
    def download(self, aid): return base64.b64decode(self.d["downloads"][str(aid)])


class Live:
    def __init__(self, repo):
        need(repo == REPO_FIXED, "live mode is restricted to " + REPO_FIXED)
        self.r = "repos/" + repo

    def _gh(self, path, raw=False):
        args = ["gh", "api", path] + (["-H", "Accept: application/octet-stream"] if raw else [])
        out = subprocess.run(args, capture_output=True)
        need(out.returncode == 0, "gh api failed: " + path)
        return out.stdout if raw else json.loads(out.stdout)

    def release_by_tag(self, tag): return self._gh(f"{self.r}/releases/tags/{tag}")
    def release(self, rid): return self._gh(f"{self.r}/releases/{rid}")
    def asset(self, aid): return self._gh(f"{self.r}/releases/assets/{aid}")
    def asset_page(self, rid, page): return self._gh(f"{self.r}/releases/{rid}/assets?per_page=100&page={page}")
    def tag_ref(self, tag): return self._gh(f"{self.r}/git/ref/tags/{tag}")
    def tag_obj(self, sha): return self._gh(f"{self.r}/git/tags/{sha}")
    def download(self, aid): return self._gh(f"{self.r}/releases/assets/{aid}", raw=True)


# ---- checks ------------------------------------------------------------------
def check_pointer(p):
    need(isinstance(p, dict) and set(p) >= POINTER_KEYS, "pointer is not a complete installer-v1 pointer")
    need(p["layout"] == "installer-v1", "pointer layout is not installer-v1")
    need(p["channel"] == "beta", "pointer channel is not beta")
    need(is_int(p["schema"]) and p["schema"] == 1, "pointer schema is not 1")
    vkey(p["version"])
    need(p["tag"] == "v" + p["version"], "pointer tag != v + version")
    need(p["asset"] == f"CTW-Launcher-Setup-{p['version']}.exe", "pointer asset name is not CTW-Launcher-Setup-<version>.exe")
    need(isinstance(p["commit"], str) and HEX40.fullmatch(p["commit"]) is not None, "pointer commit is not 40 lowercase hex")
    need(isinstance(p["sha256"], str) and HEX64.fullmatch(p["sha256"]) is not None, "pointer sha256 is not 64 lowercase hex")
    need(is_int(p["size"]) and 0 < p["size"] <= 9007199254740991, "pointer size invalid")
    need(p["url"] == f"https://github.com/{REPO_FIXED}/releases/download/{p['tag']}/{p['asset']}", "pointer url is not the release asset url")


def check_asset(a, p):
    need(a.get("id") is not None and a.get("name") == p["asset"] and a.get("size") == p["size"] and a.get("state") == "uploaded"
         and a.get("browser_download_url") == p["url"], "asset id/name/size/state/url do not match the pointer")


def build(pointer, approval_id, src, current, now):
    need(isinstance(approval_id, str) and APPROVAL_RE.fullmatch(approval_id) is not None, "approval record id has an invalid shape")
    check_pointer(pointer)
    # strictly newer than the current candidate (null current accepts any valid version)
    if current is not None:
        need(isinstance(current, dict) and set(current) == {"schema", "channel", "candidate"}, "current descriptor has unexpected fields")
        cand = current["candidate"]
        if cand is not None:
            need(vkey(pointer["version"]) > vkey(cand["version"]), "version is not strictly newer than the current candidate")
    rel = src.release_by_tag(pointer["tag"])
    rid = rel.get("id")
    need(is_int(rid) and rid > 0, "release id missing")
    rel = src.release(rid)
    need(rel.get("id") == rid and rel.get("draft") is False and rel.get("prerelease") is True and rel.get("tag_name") == pointer["tag"],
         "release is not a published prerelease with the pointer tag")
    pub = rel.get("published_at")
    need(isinstance(pub, str), "release has no published_at")
    try:
        pdate = datetime.datetime.strptime(pub, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=datetime.timezone.utc)
    except ValueError:
        raise Refuse("release published_at is not strict UTC seconds")
    need(pdate <= now, "release published_at is in the future")
    aid = None
    # asset id from membership (complete pagination, bounded like the app: 8 pages)
    member = []
    for page in range(1, 9):
        items = src.asset_page(rid, page)
        need(isinstance(items, list) and len(items) <= 100, "asset page invalid")
        member += [i for i in items if i.get("name") == pointer["asset"]]
        if len(items) < 100:
            break
    else:
        raise Refuse("asset pagination bound reached")
    need(len(member) == 1, "the installer asset is absent or duplicated in the release")
    aid = member[0].get("id")
    need(is_int(aid) and aid > 0, "asset id missing")
    check_asset(member[0], pointer)
    check_asset(src.asset(aid), pointer)
    # tag resolves (through annotated tags) to the pointer commit
    ref = src.tag_ref(pointer["tag"])
    need(ref.get("ref") == "refs/tags/" + pointer["tag"], "tag reference mismatch")
    obj, seen = ref["object"], set()
    for _ in range(5):
        sha, kind = obj.get("sha"), obj.get("type")
        if kind == "commit":
            need(sha == pointer["commit"], "tag does not point at the pointer commit")
            break
        need(kind == "tag" and sha not in seen, "tag chain invalid")
        seen.add(sha)
        t = src.tag_obj(sha)
        need(t.get("sha") == sha, "tag object identity mismatch")
        obj = t["object"]
    else:
        raise Refuse("tag chain too deep")
    # the real bytes
    data = src.download(aid)
    need(len(data) == pointer["size"], "downloaded installer size != pointer size")
    need(hashlib.sha256(data).hexdigest() == pointer["sha256"], "downloaded installer sha256 != pointer sha256")
    need(data[:2] == b"MZ", "downloaded installer is not a Windows executable")
    record = {"version": pointer["version"], "tag": pointer["tag"], "commit": pointer["commit"], "release_id": rid,
              "asset_id": aid, "asset": pointer["asset"], "size": pointer["size"], "sha256": pointer["sha256"],
              "layout": "installer-v1", "approval_record_id": approval_id}
    doc = {"schema": 1, "channel": "beta-notice", "candidate": record}
    return json.dumps(doc, indent=2, ensure_ascii=False) + "\n"


def write_atomic(path, text):
    d = os.path.dirname(os.path.abspath(path)) or "."
    fd, tmp = tempfile.mkstemp(prefix=".proposal-", dir=d)
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as f:
            f.write(text)
        os.replace(tmp, path)
    except BaseException:
        try: os.unlink(tmp)
        except OSError: pass
        raise


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--pointer", required=True)
    ap.add_argument("--approval-record-id", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--current")
    g = ap.add_mutually_exclusive_group(required=True)
    g.add_argument("--repo"); g.add_argument("--fixture")
    ap.add_argument("--now", help="test clock, UTC YYYY-MM-DDTHH:MM:SSZ")
    a = ap.parse_args(argv)
    try:
        need(not os.path.abspath(a.out).replace("\\", "/").endswith("/" + PROTECTED.replace("\\", "/")),
             "refusing to write the in-repo descriptor; write a proposal elsewhere and open a pull request")
        pointer = json.load(open(a.pointer, encoding="utf-8"))
        current = json.load(open(a.current, encoding="utf-8")) if a.current else None
        src = Fixture(json.load(open(a.fixture, encoding="utf-8"))) if a.fixture else Live(a.repo)
        now = datetime.datetime.strptime(a.now, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=datetime.timezone.utc) if a.now else datetime.datetime.now(datetime.timezone.utc)
        text = build(pointer, a.approval_record_id, src, current, now)
        write_atomic(a.out, text)
    except (Refuse, KeyError, ValueError, OSError) as e:
        print("REFUSED:", e if isinstance(e, Refuse) else type(e).__name__ + ": " + str(e), file=sys.stderr)
        return 1
    print("proposal written (approval is NOT proven by this tool):", a.out)
    return 0


if __name__ == "__main__":
    sys.exit(main())
