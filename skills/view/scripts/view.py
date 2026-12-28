#!/usr/bin/env python3
"""Builds the read-only file viewer of the /view skill.

  view.py list [DIR]                         git projects in DIR (default: here, or ~/work)
  view.py build TARGET [--exclude PATH]...   one HTML page for a project, folder or file
  view.py link ROOT URL                      remember the artifact of a project

The page leaves this machine, so files that usually hold secrets are left out, and
nothing is written when the rest still contains something that looks like one.
"""
import argparse
import fnmatch
import hashlib
import json
import os
import re
import subprocess
import sys
from datetime import datetime
from pathlib import Path

HOME = Path.home().resolve()
STATE = HOME / ".local/share/skylite/view"
ASSETS = Path(__file__).resolve().parent.parent / "assets"
MAX_FILE, MAX_TOTAL, MAX_FILES, COMMITS = 300_000, 6_000_000, 4000, 5

SKIP_DIRS = {".git", "node_modules", ".next", ".vercel", ".venv", "venv", "__pycache__", "dist",
             "build", "target", ".cache", ".turbo", "coverage"}
SECRET_DIRS = {".ssh", ".gnupg", ".aws", ".azure", ".kube", ".docker", ".claude", "gcloud", ".password-store",
               "keyrings", "secrets"}
SECRET_FILES = [".env", ".env.*", "*.env", ".envrc", "*.pem", "*.key", "*.p12", "*.pfx", "*.jks", "*.keystore",
                "*.kdbx", "*.ovpn", "id_rsa*", "id_ed25519*", "id_ecdsa*", "id_dsa*", ".netrc", ".npmrc", ".pypirc",
                ".git-credentials", ".pgpass", ".my.cnf", ".htpasswd", ".claude.json", "credentials",
                "credentials.json", ".credentials.json", "service-account*.json", "secrets.*", "*-secret", "password",
                "passwords*", "*.tfstate", "*.tfstate.*", "*.tfvars", ".*_history"]
SAFE_FILES = [".env.example", ".env.sample", ".env.template", "*.env.example"]
GENERATED = {"package-lock.json", "yarn.lock", "pnpm-lock.yaml", "bun.lock", "Cargo.lock", "poetry.lock", "uv.lock",
             "composer.lock", "Gemfile.lock", "go.sum"}
SECRET_TEXT = [
    ("private key", re.compile(r"-----BEGIN [A-Z ]*PRIVATE KEY")),
    ("GitHub token", re.compile(r"\b(gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{30,})")),
    ("API key", re.compile(r"\b(sk|rk|pk)[-_](ant|proj|live|test|or)[-_][A-Za-z0-9_-]{16,}|\bsk-[A-Za-z0-9]{32,}")),
    ("AWS key", re.compile(r"\b(AKIA|ASIA)[A-Z0-9]{16}\b")),
    ("Google key", re.compile(r"\bAIza[A-Za-z0-9_-]{35}")),
    ("Slack token", re.compile(r"\bxox[abeoprs]-[A-Za-z0-9-]{10,}")),
    ("GitLab token", re.compile(r"\bglpat-[A-Za-z0-9_-]{20,}")),
    ("JWT", re.compile(r"\beyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}")),
    ("password in a URL", re.compile(r"\b[a-z][a-z0-9+.-]*://[^\s/:@'\"$<{]+:[^\s/@'\"$<{]{4,}@")),
    ("secret value", re.compile(
        r"(?i)(password|passwd|secret|token|api_?key|access_?key|private_?key)[\"']?\s*[:=]\s*"
        r"[\"']?(?=[A-Za-z0-9+/_-]*[0-9])(?=[A-Za-z0-9+/_-]*[A-Za-z])[A-Za-z0-9+/_-]{20,}={0,2}[\"']?\s*[,;]?\s*$")),
]


def fail(text, code=1):
    print(text, file=sys.stderr)
    sys.exit(code)


def git(cwd, *args, check=True):
    # No external diff or text conversion: a repository's settings must not run programs here.
    run = subprocess.run(["git", "-c", "core.quotepath=off", "-c", "core.fsmonitor=false", "-C", str(cwd), *args],
                         capture_output=True)
    if run.returncode and check:
        fail(run.stderr.decode("utf8", "replace").strip() or "git failed")
    return run.stdout.decode("utf8", "replace") if not run.returncode else ""


def diff(cwd, command, *args):
    return git(cwd, command, "--no-color", "--no-ext-diff", "--no-textconv", "--relative", "--src-prefix=a/",
               "--dst-prefix=b/", *args)


def is_secret(path):
    parts = Path(path).parts
    name = parts[-1] if parts else ""
    if any(p in SECRET_DIRS for p in parts):
        return True
    if any(fnmatch.fnmatchcase(name.lower(), p) for p in SAFE_FILES):
        return False
    return any(fnmatch.fnmatchcase(name.lower(), p) for p in SECRET_FILES)


def projects(base):
    found = []
    for depth in ("*", "*/*"):
        for d in sorted(base.glob(depth)):
            if (d / ".git").exists() and not any(d.is_relative_to(f) for f in found):
                found.append(d)
    return found


def work_dir():
    here = Path.cwd()
    return here if here != HOME and projects(here) else HOME / "work"


def cmd_list(args):
    base = Path(args.dir).expanduser().resolve() if args.dir else work_dir()
    rows = []
    for d in projects(base):
        rows.append({
            "name": str(d.relative_to(base)),
            "branch": git(d, "branch", "--show-current", check=False).strip() or "(detached)",
            "uncommitted": len([x for x in git(d, "status", "--porcelain", check=False).split("\n") if x]),
            "last_commit": git(d, "log", "-1", "--format=%s (%cs)", check=False).strip(),
        })
    print(json.dumps({"dir": str(base), "projects": rows}, ensure_ascii=False, indent=1))


def sections(patch):
    """Splits a patch into (old path, new path, text). A file whose name git had to quote is dropped."""
    out = []
    for part in re.split(r"(?m)^(?=diff --git )", patch):
        if not part.startswith("diff --git "):
            continue
        head = part.split("\n@@", 1)[0]
        old = re.search(r"(?m)^(?:--- a/|rename from |copy from )(.+?)\t?$", head)
        new = re.search(r"(?m)^(?:\+\+\+ b/|rename to |copy to )(.+?)\t?$", head)
        same = re.match(r"diff --git a/(.+) b/\1$", head.split("\n", 1)[0])
        a = old.group(1) if old else new.group(1) if new else same.group(1) if same else None
        b = new.group(1) if new else a
        if a:
            out.append((a, b, part))
    return out


class Page:
    def __init__(self, root, exclude):
        self.root, self.exclude = root, exclude
        self.hidden, self.found, self.total, self.ids = set(), [], 0, set()

    def allowed(self, path):
        if any(path == e or path.startswith(e.rstrip("/") + "/") for e in self.exclude):
            return False
        if is_secret(path):
            self.hidden.add(path)
            return False
        return True

    def scan(self, where, text, path):
        for n, line in enumerate(text.split("\n"), 1):
            for kind, pattern in SECRET_TEXT:
                if pattern.search(line):
                    self.found.append({"in": where, "path": path, "line": n, "kind": kind})
                    break

    def ident(self, prefix, path):
        name = prefix + re.sub(r"[^A-Za-z0-9]+", "-", path).strip("-")
        if name in self.ids:
            name += "-" + hashlib.sha256(path.encode()).hexdigest()[:8]
        self.ids.add(name)
        return name

    def read(self, path):
        """The file's text, or None and why it is not shown."""
        full = self.root / path
        size = full.stat().st_size
        if full.name in GENERATED:
            return size, None, "generated"
        if size > MAX_FILE or self.total + size > MAX_TOTAL:
            return size, None, "large"
        data = full.read_bytes()
        if b"\0" in data:
            return size, None, "binary"
        self.total += size
        return size, data.decode("utf8", "replace"), None

    def files(self, paths):
        out = []
        for path in sorted(paths):
            full = self.root / path
            # A link could lead to a file outside the project.
            if full.is_symlink() or not full.is_file() or not full.resolve().is_relative_to(self.root):
                continue
            if not self.allowed(path):
                continue
            try:
                size, text, why = self.read(path)
            except OSError:
                continue
            if text:
                self.scan("file", text, path)
            out.append({"id": self.ident("f-", path), "path": path, "size": size, "text": text, "why": why})
        return out

    def patch(self, where, text, prefix):
        out = []
        for old, new, part in sections(text):
            if not (self.allowed(old) and self.allowed(new)):
                continue
            why = None
            if Path(new).name in GENERATED:
                part, why = "", "generated"
            elif len(part) > MAX_FILE or self.total + len(part) > MAX_TOTAL:
                part, why = "", "large"
            self.total += len(part)
            self.scan(where, part, new)
            out.append({"id": self.ident(prefix, new), "path": new, "patch": part, "why": why})
        return out


def find_target(name):
    path = Path(name).expanduser()
    if not path.is_absolute() and not path.exists():
        base = work_dir()
        path = base / name
        if not path.exists():
            near = [p for p in projects(base) if p.name.lower() == name.lower()]
            path = near[0] if len(near) == 1 else path
    root = path.resolve()
    if root.is_file():
        if is_secret(str(root)):
            fail(f"This file usually holds secrets, so it is not put on a page: {root}")
        return root
    if not root.is_dir():
        fail(f"No such project, folder or file: {name}")
    if HOME.is_relative_to(root):
        fail("Pick a project or a folder inside the home folder, not all of it: it holds keys and logins. A single file works too, such as ~/.bashrc.")
    if any(p in SECRET_DIRS for p in root.parts):
        fail(f"This folder usually holds secrets, so it is not put on a page: {root}")
    return root


def load_links():
    try:
        return json.loads((STATE / "links.json").read_text())
    except (OSError, ValueError):
        return {}


def cmd_build(args):
    target = find_target(args.target)
    single = target.is_file()
    root = target.parent if single else target
    page = Page(root, [e.removeprefix("./") for e in args.exclude])
    is_git = not single and bool(git(root, "rev-parse", "--is-inside-work-tree", check=False).strip())
    commits, changes, branch = [], [], ""
    if is_git:
        new = [p for p in git(root, "ls-files", "-z", "--others", "--exclude-standard").split("\0") if p]
        paths = {p for p in git(root, "ls-files", "-z").split("\0") if p} | set(new)
        branch = git(root, "branch", "--show-current").strip()
    elif single:
        new, paths = [], {target.name}
    else:
        new, paths = [], set()
        for folder, dirs, names in os.walk(root):
            dirs[:] = [d for d in dirs if d not in SKIP_DIRS | SECRET_DIRS]
            paths |= {str((Path(folder) / n).relative_to(root)) for n in names}
            if len(paths) > MAX_FILES:
                break
    if len(paths) > MAX_FILES:
        fail(f"More than {MAX_FILES} files. Pick a folder inside it.")
    files = page.files(paths)
    if is_git:
        has_commit = bool(git(root, "rev-parse", "--verify", "-q", "HEAD", check=False))
        if has_commit:
            changes = page.patch("uncommitted", diff(root, "diff", "HEAD", "--", "."), "u-")
        shown = {f["path"]: f for f in files}
        for path in sorted(new if has_commit else paths):
            f = shown.get(path)
            if f:
                rows = (f["text"] or "").removesuffix("\n").split("\n") if f["text"] else []
                body = f"@@ -0,0 +1,{len(rows)} @@\n" + "\n".join("+" + r for r in rows) if rows else ""
                changes.append({"id": page.ident("u-", path), "path": path, "patch": body, "why": f["why"]})
        for line in (git(root, "log", f"-{COMMITS}", "--format=%h%x09%cI%x09%s", "--", ".") if has_commit else "").splitlines():
            h, date, subject = line.split("\t", 2)
            page.scan(f"commit {h}", subject, "(message)")
            text = diff(root, "show", "--format=", "-m", "--first-parent", h, "--", ".")
            commits.append({"id": "c-" + h, "hash": h, "date": date, "subject": subject,
                            "files": page.patch(f"commit {h}", text, f"c-{h}-")})
    if page.found:
        print(json.dumps({"error": "possible secrets, no page written", "found": page.found[:50]}, indent=1))
        sys.exit(3)

    data = {"name": target.name, "branch": branch, "git": is_git, "built": datetime.now().astimezone().isoformat("T", "minutes"),
            "files": files, "changes": changes, "commits": commits}
    html = (ASSETS / "page.html").read_text()
    title = target.name if single else f"{target.name} files"
    safe = re.sub(r"[&<>\"]", "-", title)
    # "<" is escaped so that no file can end the script element it is stored in.
    blob = json.dumps(data, ensure_ascii=False).replace("<", "\\u003c")
    parts = {"%TITLE%": safe, "%HLJS%": (ASSETS / "highlight.min.js").read_text(), "%DATA%": blob}
    html = re.sub("%(TITLE|HLJS|DATA)%", lambda m: parts[m.group(0)], html)
    STATE.mkdir(parents=True, exist_ok=True, mode=0o700)
    key = hashlib.sha256(str(target).encode()).hexdigest()[:8]
    out = STATE / f"{re.sub(r'[^A-Za-z0-9._-]+', '-', target.name)}-{key}.html"
    out.touch(mode=0o600)
    out.write_text(html)
    print(json.dumps({"page": str(out), "title": safe, "root": str(target), "url": load_links().get(str(target)),
                      "files": len(files), "uncommitted": len(changes), "commits": len(commits),
                      "hidden": sorted(page.hidden)}, ensure_ascii=False, indent=1))


def cmd_link(args):
    if not re.match(r"https://claude\.ai/\S+$", args.url):
        fail("Not a claude.ai link.")
    links = load_links()
    links[str(Path(args.root).resolve())] = args.url
    STATE.mkdir(parents=True, exist_ok=True, mode=0o700)
    (STATE / "links.json").write_text(json.dumps(links, indent=1))


parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
sub = parser.add_subparsers(required=True)
p = sub.add_parser("list"); p.add_argument("dir", nargs="?"); p.set_defaults(run=cmd_list)
p = sub.add_parser("build"); p.add_argument("target"); p.add_argument("--exclude", action="append", default=[]); p.set_defaults(run=cmd_build)
p = sub.add_parser("link"); p.add_argument("root"); p.add_argument("url"); p.set_defaults(run=cmd_link)
args = parser.parse_args()
args.run(args)
