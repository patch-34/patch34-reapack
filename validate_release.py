#!/usr/bin/env python3
"""Read-only Patch34 ReaPack release audit. Python 3.10+, standard library."""
from __future__ import annotations

import argparse
import hashlib
import io
import json
import posixpath
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import wave
import zipfile
import xml.etree.ElementTree as ET
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass
from pathlib import Path, PurePosixPath

SHA = re.compile(r"[0-9a-f]{40}", re.I)
SHA256 = re.compile(r"[0-9a-f]{64}", re.I)
VERSION = re.compile(r"[0-9][0-9A-Za-z._+~-]*")
HOSTS = {"github.com", "raw.githubusercontent.com"}
TYPES = {"effect": "Effects", "script": "Scripts", "data": "Data",
         "tracktpl": "TrackTemplates", "projectpl": "ProjectTemplates",
         "extension": "UserPlugins", "theme": "ColorThemes",
         "langpack": "LangPack", "webinterface": "reaper_www_root",
         "midinotenames": "MIDINoteNames", "autoitem": "AutomationItems",
         "keymap": "KeyMaps"}
PLATFORMS = {"all", "darwin", "darwin32", "darwin64", "darwin-arm64",
             "linux", "linux32", "linux64", "linux-armv7l", "linux-aarch64",
             "windows", "win32", "win64", "windows-arm64ec"}
MAX_BYTES = 128 * 1024 * 1024


def safe_path(value: str) -> str:
    """Strict portable relative path; reject traversal, absolute paths and ADS."""
    value = value.replace("\\", "/")
    parts = value.split("/")
    if not value or any(p in {"", ".", ".."} or re.search(r'[<>:"|?*\x00-\x1f]', p)
                        or p.endswith((" ", ".")) for p in parts):
        raise ValueError(f"unsafe/nonportable path: {value!r}")
    return "/".join(parts)


def parse_url(url: str, owners: set[str]) -> tuple[str, str, str]:
    p = urllib.parse.urlsplit(url)
    if p.scheme != "https" or p.netloc not in HOSTS or p.query or p.fragment:
        raise ValueError(f"must be a plain HTTPS GitHub source URL: {url}")
    parts = urllib.parse.unquote(p.path).strip("/").split("/")
    if p.netloc == "github.com":
        if len(parts) < 5 or parts[2] != "raw":
            raise ValueError(f"expected github.com/OWNER/REPO/raw/COMMIT/PATH: {url}")
        owner, repo, _, ref, *path = parts
    else:
        if len(parts) < 4:
            raise ValueError(f"incomplete raw GitHub URL: {url}")
        owner, repo, ref, *path = parts
    if owner.lower() not in owners:
        raise ValueError(f"repository owner {owner!r} is not allowlisted")
    if not SHA.fullmatch(ref):
        raise ValueError(f"mutable or non-full commit ref {ref!r}: {url}")
    return safe_path(owner + "/" + repo), ref.lower(), safe_path("/".join(path))


def raw_url(repo: str, ref: str, path: str) -> str:
    return "https://raw.githubusercontent.com/" + repo + "/" + ref + "/" + urllib.parse.quote(path, safe="/")


def unique_version(v: str) -> tuple[str, ...]:
    # ReaPack equates trailing zero numeric segments (1 = 1.0); normalize.
    tokens = re.findall(r"[0-9]+|[A-Za-z]+", v)
    items = [str(int(x)) if x.isdigit() else x.lower() for x in tokens]
    while len(items) > 1 and items[-1] == "0":
        items.pop()
    return tuple(items)


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def blob_sha(data: bytes) -> str:
    return hashlib.sha1(f"blob {len(data)}\0".encode() + data).hexdigest()


def read_text(data: bytes) -> str:
    return data.decode("utf-8-sig", errors="strict")


def json_write(path: Path, data: object) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False, sort_keys=True) + "\n", encoding="utf-8")


class Report:
    def __init__(self):
        self.rows = []
        self.entries = []
        self.scope = "catalog"

    def add(self, status, check, detail):
        self.rows.append(dict(status=status, scope=self.scope, check=check, detail=str(detail)))
        print(f"[{status:4}] {self.scope} | {check}: {detail}")

    def ok(self, check, detail): self.add("PASS", check, detail)
    def err(self, check, detail): self.add("FAIL", check, detail)
    def warn(self, check, detail): self.add("WARN", check, detail)
    def skip(self, check, detail): self.add("SKIP", check, detail)


class RestrictedRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        p = urllib.parse.urlsplit(newurl)
        if p.scheme != "https" or p.netloc not in HOSTS:
            raise ValueError(f"redirect outside allowed HTTPS GitHub hosts: {newurl}")
        return super().redirect_request(req, fp, code, msg, headers, newurl)


class Fetcher:
    def __init__(self, owners, mirror, timeout, max_bytes, lock, require_lock, report):
        self.owners, self.mirror = owners, mirror
        self.timeout, self.max_bytes = timeout, max_bytes
        self.lock, self.require_lock, self.report = lock, require_lock, report
        self.cache, self.observed, self.errors = {}, {}, {}
        self.opener = urllib.request.build_opener(RestrictedRedirect())

    def read_payload(self, url):
        repo, commit, path = parse_url(url, self.owners)
        if self.mirror:
            f = self.mirror / repo / commit / path
            if not f.resolve().is_relative_to(self.mirror.resolve()):
                raise ValueError("mirror path escapes mirror directory")
            if f.stat().st_size > self.max_bytes:
                raise ValueError("file exceeds size limit")
            data = f.read_bytes()
        else:
            request = urllib.request.Request(url, headers={"User-Agent": "Patch34-Release-Validator/1.0", "Accept": "application/octet-stream", "Accept-Encoding": "identity"})
            for attempt in range(3):
                try:
                    with self.opener.open(request, timeout=self.timeout) as response:
                        if response.status != 200:
                            raise ValueError(f"HTTP {response.status}")
                        data = response.read(self.max_bytes + 1)
                    break
                except (urllib.error.URLError, TimeoutError) as exc:
                    if isinstance(exc, urllib.error.HTTPError) and exc.code not in (429, 500, 502, 503, 504):
                        raise
                    if attempt == 2:
                        raise
                    time.sleep(1 + attempt)
        if not data or len(data) > self.max_bytes:
            raise ValueError("empty or oversized response")
        if data.startswith(b"version https://git-lfs.github.com/spec/v1"):
            raise ValueError("Git LFS pointer, not actual payload")
        if data.lstrip()[:64].lower().startswith((b"<!doctype html", b"<html")) and not path.lower().endswith((".html", ".htm")):
            raise ValueError("HTML instead of expected file")
        return data

    def prefetch(self, urls, jobs):
        if self.mirror or jobs <= 1:
            return
        def load(url):
            try:
                return url, self.read_payload(url), None
            except (OSError, ValueError, urllib.error.URLError) as exc:
                return url, None, exc
        with ThreadPoolExecutor(max_workers=jobs) as pool:
            for url, data, error in pool.map(load, sorted(set(urls))):
                if error is not None:
                    self.errors[url] = error
                else:
                    self.cache[url] = data

    def fetch(self, url, *, expected_hash=None):
        r = self.report
        try:
            repo, commit, path = parse_url(url, self.owners)
            if url in self.errors:
                raise self.errors[url]
            if url not in self.cache:
                self.cache[url] = self.read_payload(url)
            data = self.cache[url]
            observed = {"sha256": sha256(data), "size": len(data), "git_blob_sha1": blob_sha(data)}
            self.observed[url] = observed
            r.ok("PAYLOAD", f"{path} — {len(data)} bytes; {'mirror bytes (not HTTP)' if self.mirror else 'HTTP 200'}")
            if expected_hash is not None:
                if not re.fullmatch(r"1220[0-9a-f]{64}", expected_hash, re.I):
                    r.err("XML_HASH", f"{path}: unsupported/invalid multihash {expected_hash!r}")
                elif expected_hash[4:].lower() != observed["sha256"]:
                    r.err("XML_HASH", f"{path}: SHA-256 differs from index.xml")
                else:
                    r.ok("XML_HASH", f"{path}: SHA-256 matches")
            locked = self.lock.get(url)
            if locked is None:
                (r.err if self.require_lock else r.warn)("LOCK", f"{url}: no reviewed SHA-256 baseline")
            elif (locked.get("sha256", "").lower() != observed["sha256"]
                  or ("size" in locked and locked["size"] != observed["size"])
                  or ("git_blob_sha1" in locked and locked["git_blob_sha1"].lower() != observed["git_blob_sha1"])):
                r.err("LOCK", f"{url}: bytes differ from reviewed lock")
            else:
                r.ok("LOCK", f"{path}: {observed['sha256']}")
            return data
        except (OSError, ValueError, urllib.error.URLError) as exc:
            r.err("FETCH", f"{url}: {exc}")
            return None


@dataclass
class Source:
    url: str
    file: str
    type: str
    target: str
    platform: str
    main: str
    hash: str | None
    data: bytes | None = None


def install_target(repo_name, category, type_, file):
    if type_ not in TYPES:
        raise ValueError(f"unsupported package/source type {type_!r}")
    # Script and effect packages are installed beneath repository/category.
    # Other types install under their resource-type directory.
    return safe_path("/".join([TYPES[type_], repo_name, category, file]
                              if type_ in {"effect", "script"} else [TYPES[type_], file]))


def validate_format(src, report):
    if src.data is None:
        return
    suffix = PurePosixPath(src.file).suffix.lower()
    data = src.data
    try:
        if suffix == ".wav":
            with wave.open(io.BytesIO(data), "rb") as f:
                count, channels, rate, width = f.getnframes(), f.getnchannels(), f.getframerate(), f.getsampwidth()
                body = f.readframes(count)
                if not count or len(body) != count * channels * width:
                    raise ValueError("truncated/empty PCM")
                report.ok("WAV", f"{src.file}: {channels}ch, {rate}Hz, {width*8}bit, {count} frames")
        elif suffix == ".png":
            # Verify PNG chunk lengths, CRCs and IEND without external libraries.
            import struct
            import zlib
            if data[:8] != b"\x89PNG\r\n\x1a\n":
                raise ValueError("bad PNG signature")
            pos, kinds = 8, []
            while pos + 12 <= len(data):
                n = struct.unpack(">I", data[pos:pos+4])[0]
                if pos + 12 + n > len(data):
                    raise ValueError("truncated PNG chunk")
                chunk = data[pos+4:pos+8+n]
                actual = struct.unpack(">I", data[pos+8+n:pos+12+n])[0]
                if zlib.crc32(chunk) & 0xffffffff != actual:
                    raise ValueError("PNG CRC mismatch")
                kinds.append(chunk[:4])
                pos += 12+n
                if kinds[-1] == b"IEND":
                    break
            if not kinds or kinds[0] != b"IHDR" or b"IDAT" not in kinds or kinds[-1] != b"IEND" or pos != len(data):
                raise ValueError("invalid PNG chunk sequence")
            report.ok("PNG", f"{src.file}: chunk CRCs and IEND")
        elif suffix in {".jsfx", ".jsfx-inc", ".lua", ".rpl", ".rpp"}:
            read_text(data)
            if b"\0" in data:
                raise ValueError("NUL in text file")
    except (ValueError, wave.Error, EOFError, UnicodeError) as exc:
        report.err("FORMAT", f"{src.file}: {exc}")


def version_check(src, expected, rule, report):
    if src.data is None:
        return
    key = src.file
    if key in rule.get("version_exceptions", {}):
        expected = rule["version_exceptions"][key]
    elif src.type != "effect" and src.type != "script":
        return
    elif not key.lower().endswith((".jsfx", ".lua")):
        return
    patterns = rule.get("version_patterns", {})
    if not key.lower().endswith((".jsfx", ".lua")):
        return
    try:
        header = "\n".join(read_text(src.data).splitlines()[:80])
    except UnicodeError:
        return
    pattern = patterns.get(key, r"(?im)^\s*(?:(?://|--)\s*@version\s+|version:\s*)([0-9][0-9A-Za-z._+~-]*)")
    m = re.search(pattern, header)
    if not m:
        (report.err if key in patterns or key in rule.get("version_exceptions", {}) or key in rule.get("required_files", []) else report.warn)(
            "VERSION", f"{key}: no recognizable version header; configure version_patterns")
    elif not VERSION.fullmatch(m.group(1)) or unique_version(m.group(1)) != unique_version(expected):
        report.err("VERSION", f"{key}: header {m.group(1)!r}, expected {expected}")
    else:
        report.ok("VERSION", f"{key}: {m.group(1)} (expected {expected})")


def strip_comments(text):
    # Preserve quoted strings and line breaks while removing EEL2 comments.
    return re.sub(r'"(?:\\.|[^"\\])*"|//[^\n]*|/\*[\s\S]*?\*/',
                  lambda m: m.group() if m.group().startswith('"') else "\n" * m.group().count("\n"), text)


def dependencies(text):
    text = strip_comments(text)
    result = []
    for m in re.finditer(r"(?im)^\s*filename\s*:\s*(\d+)\s*,\s*(.+?)\s*$", text):
        result.append(("filename", m.group(2).strip('"'), int(m.group(1))))
    for m in re.finditer(r"(?im)^\s*import\s+(.+?)\s*$", text):
        result.append(("import", m.group(1).strip('"'), None))
    for m in re.finditer(r'(?i)\bfile_open\s*\(\s*("(?:\\.|[^"\\])*"|#[\w.]+|[\w.]+)\s*\)', text):
        arg = m.group(1)
        if arg.startswith('"'):
            result.append(("file_open", arg[1:-1], None))
        elif arg.startswith("#"):
            result.append(("dynamic", arg, None))
        else:
            result.append(("index", arg, None))
    for m in re.finditer(r'(?i)\bgfx_loadimg\s*\(\s*[^,\n]+,\s*("(?:\\.|[^"\\])*"|#[\w.]+)\s*\)', text):
        arg = m.group(1)
        result.append(("image" if arg.startswith('"') else "dynamic", arg.strip('"'), None))
    for m in re.finditer(r"(?im)^\s*slider\d+\s*:\s*/([^:\n]*):([^:\n]+):", text):
        result.append(("data_slider", m.group(1).strip("/") + "/" + m.group(2), None))
    return result


def resolve_dep(kind, path, fx_target, targets):
    path = safe_path(path)
    sibling = posixpath.join(posixpath.dirname(fx_target), path)
    if kind == "import":
        candidates = [sibling, "Effects/" + path]
    elif kind == "data_slider":
        candidates = ["Data/" + path]
    elif kind == "image" or (kind == "filename" and path.lower().endswith(".png")):
        candidates = [sibling]
    else:
        candidates = [sibling, "Data/" + path]
    return next((p for p in candidates if p in targets), None), candidates


def check_dependencies(src, targets, rule, report, label):
    if src.data is None:
        return
    try:
        deps = dependencies(read_text(src.data))
    except UnicodeError:
        return
    indices = [n for kind, _, n in deps if kind == "filename"]
    if indices and indices != list(range(len(indices))):
        report.err("DEP", f"{label}: {src.file}: filename indices must be consecutive 0..N-1")
    declared = rule.get("runtime_dependencies", {}).get(src.file, {})
    for kind, path, _ in dict.fromkeys(deps):
        if kind == "index":
            if path.isdecimal() and int(path) not in indices:
                report.err("DEP", f"{label}: {src.file}: filename index {path} not declared")
            elif not path.isdecimal() and not indices:
                report.warn("DEP_DYNAMIC", f"{label}: {src.file}: {path} needs runtime/file-slider review")
            continue
        if kind == "dynamic":
            if path in declared:
                report.ok("DEP_RUNTIME", f"{label}: {src.file}: {path}: {declared[path]}")
            else:
                report.warn("DEP_DYNAMIC", f"{label}: {src.file}: {path} requires explicit dependency declaration")
            continue
        if path in declared:
            report.ok("DEP_RUNTIME", f"{label}: {src.file}: {path}: {declared[path]}")
            continue
        try:
            found, candidates = resolve_dep(kind, path, src.target, targets)
            if found is None:
                folded = {p.casefold(): p for p in targets}
                similar = [folded[p.casefold()] for p in candidates if p.casefold() in folded]
                report.err("DEP", f"{label}: {src.file}: {kind} {path!r} not packaged"
                           + (f"; case differs: {similar}" if similar else ""))
            elif targets[found] is None:
                report.err("DEP", f"{label}: {src.file}: {found} exists in index but payload unavailable")
            else:
                report.ok("DEP", f"{label}: {src.file}: {kind} {path} -> {found}")
        except ValueError as exc:
            report.err("DEP", f"{label}: {src.file}: {exc}")


def rpp_paths(data):
    txt = read_text(data)
    if not txt.lstrip().startswith("<REAPER_PROJECT"):
        raise ValueError("not a REAPER project")
    paths = []
    for line in txt.splitlines():
        if re.match(r"^\s*<JS(?:\s|$)", line):
            match = re.match(r'^\s*<JS\s+(?:"([^"]+)"|`([^`]+)`|([^\s]+))', line)
            if not match:
                raise ValueError(f"unparseable JS FX line: {line[:80]}")
            paths.append(safe_path(next(x for x in match.groups() if x is not None)))
    return paths


def check_demo(data, path, expected, allowed, report, label):
    try:
        actual = rpp_paths(data)
        if not actual:
            raise ValueError("no JS effect entries")
        if any(p not in allowed for p in actual):
            for p in sorted(set(actual) - set(allowed)):
                report.err("RPP_PATH", f"{label} {path}: missing exact installed JSFX {p!r}")
        if expected is not None and Counter(actual) != Counter(expected):
            report.err("RPP_COUNT", f"{label} {path}: expected {dict(Counter(expected))}, got {dict(Counter(actual))}")
        if all(p in allowed for p in actual) and (expected is None or Counter(actual) == Counter(expected)):
            report.ok("RPP_PATH", f"{label} {path}: {len(actual)} instances; {dict(Counter(actual))}")
        return actual
    except (ValueError, UnicodeError) as exc:
        report.err("RPP", f"{label} {path}: {exc}")
        return []


def release_rules(rule, version):
    # Common properties persist automatically; overrides apply to exact versions.
    return {**{k: v for k, v in rule.items() if k != "versions"}, **rule.get("versions", {}).get(version, {})}


def audit_release(repo_name, category, pkg, ver, rule, fetcher, report):
    pkg_name, pkg_type = pkg.attrib["name"], pkg.attrib["type"]
    version = ver.attrib["name"]
    report.scope = f"{category}/{pkg_name}@{version}"
    sources, targets, manual_targets = [], {}, {}
    install_keys, refs, main_files = set(), set(), set()
    has_platform_variants = False
    for node in ver.findall("source"):
        try:
            url = (node.text or "").strip()
            repo, ref, _ = parse_url(url, fetcher.owners)
            refs.add((repo, ref))
            file = safe_path(node.get("file", pkg_name))
            type_ = node.get("type", pkg_type)
            target = install_target(repo_name, category, type_, file)
            platform = node.get("platform", "all")
            if platform not in PLATFORMS:
                raise ValueError(f"invalid platform {platform!r}")
            has_platform_variants |= platform != "all"
            key = (target.casefold(), platform)
            if key in install_keys or (target.casefold(), "all") in install_keys or (platform == "all" and any(t == target.casefold() for t, _ in install_keys)):
                report.err("DESTINATION", f"duplicate/overlapping target: {target} ({platform})")
            install_keys.add(key)
            s = Source(url, file, type_, target, platform, node.get("main", ""), node.get("hash"))
            if s.main:
                if type_ != "script":
                    report.err("ACTION", f"{file}: main= on non-script source")
                main_files.add(file)
            s.data = fetcher.fetch(url, expected_hash=s.hash)
            sources.append(s)
            targets[target] = s.data
            report.entries.append({"package": report.scope, "source": url, "target": target,
                                   "platform": platform, "available": s.data is not None})
            validate_format(s, report)
            version_check(s, version, rule, report)
        except (ValueError, KeyError) as exc:
            report.err("SOURCE", str(exc))
    if not sources:
        report.err("SOURCE", "version has no valid source entries")
        return
    if has_platform_variants:
        report.warn("PLATFORM", "platform-specific sources: availability checked; install/dep checks use union, review per-platform behavior")
    if len(refs) != 1:
        (report.err if rule.get("single_commit", False) else report.warn)("PIN", f"release uses {len(refs)} repository/commit pairs: {sorted(refs)}")
    else:
        report.ok("PIN", f"one commit: {next(iter(refs))}")
    present = {s.file for s in sources if s.data is not None}
    for name in rule.get("required_files", []):
        (report.ok if name in present else report.err)("REQUIRED", name)
    for name in rule.get("required_actions", []):
        (report.ok if name in main_files and name in present else report.err)("ACTION", f"{name}: installed main action")
    by_file = {s.file: s for s in sources}
    for name, count in rule.get("preset_banks", {}).items():
        s = by_file.get(name)
        if not s or s.data is None:
            report.err("PRESETS", f"{name}: missing bank")
            continue
        try:
            txt = read_text(s.data)
            n = len(re.findall(r"(?m)^\s*<PRESET\s+", txt))
            if not txt.startswith("<REAPER_PRESET_LIBRARY") or n != count:
                report.err("PRESETS", f"{name}: expected {count}, found {n}")
            else:
                report.ok("PRESETS", f"{name}: {n} factory presets")
        except UnicodeError as exc:
            report.err("PRESETS", str(exc))
    for s in sources:
        if s.type == "effect" and s.file.lower().endswith((".jsfx", ".jsfx-inc")):
            check_dependencies(s, targets, rule, report, "ReaPack")
    rp_fx = {s.target.removeprefix("Effects/"): s.file for s in sources
             if s.type == "effect" and s.file.lower().endswith(".jsfx") and s.data is not None}
    # Manual install is a declared clean-install layout, not a guessed basename.
    manual_map = rule.get("manual_effect_paths")
    manual_fx = {}
    if manual_map is not None:
        for s in sources:
            if s.type != "effect":
                continue
            try:
                name = safe_path(manual_map.get(s.file, s.file))
                target = "Effects/" + name
                if target in manual_targets:
                    report.err("MANUAL_LAYOUT", f"duplicate target {target}")
                manual_targets[target] = s.data
                if s.file.lower().endswith(".jsfx") and s.data is not None:
                    manual_fx[name] = s.file
            except ValueError as exc:
                report.err("MANUAL_LAYOUT", str(exc))
        for s in sources:
            if s.type == "effect" and s.file.lower().endswith((".jsfx", ".jsfx-inc")):
                copy = Source(s.url, s.file, s.type, "Effects/" + manual_map.get(s.file, s.file), s.platform, s.main, s.hash, s.data)
                check_dependencies(copy, manual_targets, rule, report, "manual")
    demos = rule.get("demos", [])
    extra = rule.get("extra_files", [])
    if not demos and pkg_type == "effect":
        report.skip("DEMOS", "no demo configuration for this release")
    if demos or extra or rule.get("manual_zip"):
        if len(refs) != 1:
            report.err("DEMOS", "can't infer a single pinned demo repository/commit")
            return
        repo, commit = next(iter(refs))
        for path in extra:
            fetcher.fetch(raw_url(repo, commit, safe_path(path)))
        for demo in demos:
            paired = {}
            for mode, paths in (("reapack", rp_fx), ("manual", manual_fx)):
                if mode not in demo:
                    continue
                if mode == "manual" and manual_map is None:
                    report.err("RPP", "manual demo requires manual_effect_paths")
                    continue
                path = safe_path(demo[mode])
                data = fetcher.fetch(raw_url(repo, commit, path))
                if data is None:
                    continue
                expected_files = demo.get("expected_effects")
                reverse = {v:k for k,v in paths.items()}
                expected = None
                if expected_files is not None:
                    if any(f not in reverse for f in expected_files):
                        report.err("RPP_COUNT", f"{path}: configured expected effect not installed")
                    expected = [reverse.get(f, f"<missing:{f}>") for f in expected_files]
                actual = check_demo(data, path, expected, paths, report, mode)
                paired[mode] = Counter(paths.get(p, p) for p in actual)
            if len(paired) == 2:
                (report.ok if paired["manual"] == paired["reapack"] else report.err)("RPP_PAIR", f"{demo['manual']} vs {demo['reapack']}: effects/instance counts")
        archive = rule.get("manual_zip")
        if archive:
            check_archive(archive, repo, commit, fetcher, by_file, manual_fx, report)


def check_archive(rule, repo, commit, fetcher, sources, manual_fx, report):
    path = safe_path(rule["path"])
    data = fetcher.fetch(raw_url(repo, commit, path))
    if data is None:
        return
    try:
        with zipfile.ZipFile(io.BytesIO(data)) as z:
            entries = [safe_path(i.filename.rstrip("/")) for i in z.infolist() if not i.is_dir()]
            if len({p.casefold() for p in entries}) != len(entries):
                raise ValueError("duplicate/case-colliding ZIP entries")
            if sum(i.file_size for i in z.infolist()) > fetcher.max_bytes * 4:
                raise ValueError("ZIP uncompressed size exceeds safety limit")
            bad = z.testzip()
            if bad:
                raise ValueError(f"invalid ZIP CRC in {bad}")
            report.ok("ZIP", f"{path}: CRCs and safe file paths ({len(entries)} entries)")
            if "checksum_manifest" in rule:
                manifest = safe_path(rule["checksum_manifest"])
                if manifest not in entries:
                    raise ValueError(f"missing SHA-256 manifest {manifest}")
                verified = set()
                for line in read_text(z.read(manifest)).splitlines():
                    if not line.strip():
                        continue
                    m = re.fullmatch(r"([0-9a-fA-F]{64})\s+\*?(.+)", line)
                    if not m:
                        raise ValueError(f"invalid SHA256SUMS line: {line[:90]}")
                    member = safe_path(posixpath.join(posixpath.dirname(manifest), safe_path(m.group(2))))
                    if member in verified or member not in entries or sha256(z.read(member)) != m.group(1).lower():
                        report.err("ZIP_HASH", f"{member}: duplicate/missing/hash mismatch")
                    else:
                        verified.add(member)
                manifest_dir = posixpath.dirname(manifest)
                expected = {p for p in entries if p != manifest and (not manifest_dir or p.startswith(manifest_dir + "/"))}
                if expected != verified:
                    report.err("ZIP_HASH", f"manifest coverage mismatch: missing {sorted(expected-verified)}; unexpected {sorted(verified-expected)}")
                else:
                    report.ok("ZIP_HASH", f"{manifest}: {len(verified)} member SHA-256 hashes verified")
            for prefix in rule.get("manual_demo_prefixes", []):
                prefix = safe_path(prefix).rstrip("/") + "/"
                demos = [n for n in entries if n.startswith(prefix) and n.lower().endswith(".rpp")]
                if not demos:
                    report.err("ZIP_RPP", f"no RPP members under {prefix}")
                for member in demos:
                    check_demo(z.read(member), member, None, manual_fx, report, "manual ZIP")
            for name, member in rule.get("source_members", {}).items():
                member = safe_path(member)
                source = sources.get(name)
                if not source or source.data is None or member not in entries:
                    report.err("ZIP_PARITY", f"{name}: missing source/archive member {member}")
                elif z.read(member) != source.data:
                    report.err("ZIP_PARITY", f"{member}: differs from ReaPack payload {name}")
                else:
                    report.ok("ZIP_PARITY", f"{member}: same bytes as ReaPack")
            for member, remote in rule.get("extra_members", {}).items():
                member = safe_path(member)
                expected = fetcher.fetch(raw_url(repo, commit, safe_path(remote)))
                if expected is None or member not in entries or z.read(member) != expected:
                    report.err("ZIP_PARITY", f"{member}: missing or differs from {remote}")
                else:
                    report.ok("ZIP_PARITY", f"{member}: matches {remote}")
    except (ValueError, zipfile.BadZipFile, OSError, RuntimeError, NotImplementedError) as exc:
        report.err("ZIP", f"{path}: {exc}")


def load_json(path, default=None):
    if not path.exists() and default is not None:
        return default
    return json.loads(path.read_text(encoding="utf-8"))


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--index", type=Path, default=Path("index.xml"), help="local index.xml (checkout or downloaded snapshot)")
    ap.add_argument("--config", type=Path, default=Path("patch34-validator.json"))
    ap.add_argument("--lock", type=Path, default=Path("patch34-checksums.json"))
    ap.add_argument("--mirror", type=Path, help="offline mirror: OWNER/REPO/COMMIT/PATH (no HTTP claim)")
    ap.add_argument("--package", action="append", help="exact category/package or unique package name, repeatable")
    ap.add_argument("--require-lock", action="store_true", help="fail whenever a fetched URL has no baseline")
    ap.add_argument("--fail-on-warning", action="store_true", help="treat unresolved warning checks as failures")
    ap.add_argument("--write-lock", type=Path, help="write merged candidate checksum lock to NEW path only, after zero failures")
    ap.add_argument("--report", type=Path, default=Path("release-audit.json"))
    ap.add_argument("--timeout", type=float, default=25)
    ap.add_argument("--jobs", type=int, default=8, help="concurrent HTTPS downloads (1–16)")
    ap.add_argument("--max-mib", type=int, default=128)
    args = ap.parse_args(argv)
    report = Report()
    fetcher = None
    selected = set()
    try:
        if args.write_lock and (args.write_lock.exists() or args.write_lock.resolve() == args.lock.resolve()):
            raise ValueError("--write-lock must be a new path; existing baseline never overwritten")
        if args.timeout <= 0 or args.max_mib <= 0 or not 1 <= args.jobs <= 16:
            raise ValueError("timeout/max-mib must be positive and jobs between 1 and 16")
        config = load_json(args.config)
        owners = set(x.lower() for x in config["allowed_owners"])
        lock = load_json(args.lock, {"schema": 1, "files": {}})
        if config.get("schema") != 1 or lock.get("schema") != 1:
            raise ValueError("unsupported config/lock schema")
        if args.require_lock and not args.lock.exists():
            raise ValueError("required lock file does not exist")
        fetcher = Fetcher(owners, args.mirror, args.timeout, args.max_mib*1024*1024, lock["files"], args.require_lock, report)
        payload = args.index.read_bytes()
        if len(payload) > 20 * 1024 * 1024 or b"<!DOCTYPE" in payload.upper() or b"<!ENTITY" in payload.upper():
            raise ValueError("index too large or contains forbidden DTD/entity")
        root = ET.fromstring(payload)
        if root.tag != "index" or root.get("version") != "1":
            raise ValueError("expected ReaPack <index version=1>")
        repo_name = safe_path(root.attrib["name"])
        if "/" in repo_name:
            raise ValueError("repository name must be a single directory")
        report.ok("INDEX", f"{repo_name}: sha256={sha256(payload)}")
        seen = set()
        package_names = Counter(p.get("name") for c in root.findall("category") for p in c.findall("reapack"))
        policies = config.get("packages", {})
        download_urls = set()
        for cat in root.findall("category"):
            for pkg in cat.findall("reapack"):
                name = pkg.get("name", "")
                full = f"{cat.get('name', '')}/{name}"
                if args.package and not (full in args.package or name in args.package and package_names[name] == 1):
                    continue
                for ver in pkg.findall("version"):
                    urls = [(n.text or "").strip() for n in ver.findall("source")]
                    download_urls.update(urls)
                    try:
                        refs = {parse_url(u, owners)[:2] for u in urls}
                        if len(refs) == 1:
                            repo, commit = next(iter(refs))
                            rule = release_rules(policies.get(full, {}), ver.get("name", ""))
                            paths = list(rule.get("extra_files", []))
                            paths += [d[m] for d in rule.get("demos", []) for m in ("manual", "reapack") if m in d]
                            if rule.get("manual_zip"):
                                archive = rule["manual_zip"]
                                paths += [archive["path"], *archive.get("extra_members", {}).values()]
                            download_urls.update(raw_url(repo, commit, safe_path(p)) for p in paths)
                    except (KeyError, ValueError, TypeError):
                        pass  # Detailed validation reports malformed references below.
        fetcher.prefetch(download_urls, args.jobs)
        for cat in root.findall("category"):
            category = safe_path(cat.attrib["name"])
            for pkg in cat.findall("reapack"):
                name = safe_path(pkg.attrib["name"])
                full = f"{category}/{name}"
                if full in seen:
                    report.err("INDEX", f"duplicate package {full}")
                seen.add(full)
                if args.package and not (full in args.package or name in args.package and package_names[name] == 1):
                    continue
                selected.update({full, name} if package_names[name] == 1 else {full})
                report.scope = full
                if pkg.get("type") not in TYPES:
                    report.err("INDEX", f"invalid package type {pkg.get('type')!r}")
                    continue
                versions = pkg.findall("version")
                if not versions:
                    report.err("INDEX", "package has no versions")
                seen_versions = set()
                for ver in versions:
                    v = ver.get("name", "")
                    if not VERSION.fullmatch(v) or any(int(n) > 65535 for n in re.findall(r"\d+", v)):
                        report.err("VERSION", f"invalid ReaPack version {v!r}")
                        continue
                    key = unique_version(v)
                    if key in seen_versions:
                        report.err("VERSION", f"duplicate/equivalent version {v}")
                    seen_versions.add(key)
                    audit_release(repo_name, category, pkg, ver, release_rules(policies.get(full, {}), v), fetcher, report)
        report.scope = "catalog"
        for missing in set(args.package or []) - selected:
            report.err("SELECTION", f"unknown/ambiguous package {missing}")
        if not args.package:
            for missing in set(policies) - seen:
                report.err("CONFIG", f"configured package not in index: {missing}")
        if not selected:
            report.err("INDEX", "no selected packages")
    except (OSError, ValueError, KeyError, TypeError, ET.ParseError, re.error) as exc:
        report.err("CONFIG/INDEX", str(exc))
    totals = dict(Counter(row["status"] for row in report.rows))
    failed = bool(totals.get("FAIL") or (args.fail_on_warning and totals.get("WARN")))
    if args.write_lock and fetcher and not failed:
        json_write(args.write_lock, {"schema": 1, "files": {**fetcher.lock, **fetcher.observed}})
        print(f"Wrote candidate lock: {args.write_lock}. Review before committing.")
    json_write(args.report, {"schema": 1, "mode": "offline-mirror" if args.mirror else "live-http",
                             "totals": totals, "entries": report.entries, "checks": report.rows,
                             "observed": fetcher.observed if fetcher else {}})
    print(f"\n{totals} | report: {args.report}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
