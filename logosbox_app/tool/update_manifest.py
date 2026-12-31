#!/usr/bin/env python3
"""Generate and validate docs/update.json and public GitHub Release notes.

Reads version metadata from church-tv-mod/logosbox_version.properties and public
release notes from logosbox_app/lib/widgets/whats_new_dialog.dart, merges them
with existing docs/update.json changelog history, enforces a fail-closed public
safety guard, and writes docs/update.json with a public GitHub Releases APK URL.
"""

from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import re
import sys
from typing import Iterable, Sequence

DEFAULT_REPO_SLUG = "skypsj032-code/LogosON"

VERSION_RE = re.compile(r"^[vV]?\d+(?:\.\d+)+$")
SHA256_RE = re.compile(r"^[0-9a-f]{64}$")

FORBIDDEN_PATTERNS: tuple[tuple[str, re.Pattern[str]], ...] = (
    ("hidden-live-ko", re.compile(r"숨은\s*(?:라이브|방송)", re.IGNORECASE)),
    ("ten-tap-ko", re.compile(r"10\s*(?:탭|번\s*탭|회\s*탭)", re.IGNORECASE)),
    ("admin-secret-ko", re.compile(r"관리자\s*(?:비밀번호|모드|전용|권한)", re.IGNORECASE)),
    ("password-unlock-ko", re.compile(r"비밀번호\s*해제", re.IGNORECASE)),
    ("server-capture-ko", re.compile(r"서버\s*(?:녹음|녹화)", re.IGNORECASE)),
    ("workers-dev-host", re.compile(r"workers\.dev", re.IGNORECASE)),
    ("admin-pass-env", re.compile(r"admin_pass", re.IGNORECASE)),
    ("live-relay-id", re.compile(r"live_relay", re.IGNORECASE)),
    ("r2-secret-key", re.compile(r"r2_(?:access|secret)", re.IGNORECASE)),
    ("hls-stream-url", re.compile(r"\.m3u8\b", re.IGNORECASE)),
)


class ManifestError(RuntimeError):
    """Raised when version, notes, or manifest inputs are invalid."""


class SecurityGuardError(ManifestError):
    """Raised when forbidden private/admin terms appear in public output."""


def version_key(version: str) -> tuple[int, ...]:
    cleaned = version.strip().lstrip("vV")
    if not cleaned or not VERSION_RE.match(cleaned):
        raise ManifestError(f"Invalid version string: {version!r}")
    return tuple(int(part) for part in cleaned.split("."))


def parse_version_properties(path: Path) -> tuple[str, int]:
    if not path.is_file():
        raise ManifestError(f"Version properties file not found: {path}")
    version_name = ""
    version_code_raw = ""
    for line in path.read_text(encoding="utf-8").splitlines():
        stripped = line.strip()
        if not stripped or stripped.startswith("#") or "=" not in stripped:
            continue
        key, value = stripped.split("=", 1)
        key = key.strip()
        value = value.strip()
        if key == "versionName":
            version_name = value
        elif key == "versionCode":
            version_code_raw = value
    if not version_name or not VERSION_RE.match(version_name):
        raise ManifestError(f"Missing or invalid versionName in {path}: {version_name!r}")
    try:
        version_code = int(version_code_raw)
    except ValueError as exc:
        raise ManifestError(
            f"Missing or invalid versionCode in {path}: {version_code_raw!r}"
        ) from exc
    if version_code <= 0:
        raise ManifestError(f"versionCode must be positive: {version_code}")
    return version_name, version_code


def _skip_ws_and_comments(text: str, pos: int) -> int:
    n = len(text)
    while pos < n:
        ch = text[pos]
        if ch.isspace():
            pos += 1
            continue
        if text.startswith("//", pos):
            nl = text.find("\n", pos)
            pos = n if nl == -1 else nl + 1
            continue
        if text.startswith("/*", pos):
            end = text.find("*/", pos + 2)
            if end == -1:
                raise ManifestError("Unterminated block comment in whats_new_dialog.dart")
            pos = end + 2
            continue
        break
    return pos


def _read_dart_string(text: str, pos: int) -> tuple[str, int]:
    """Reads one Dart string literal (joining adjacent string literals)."""
    parts: list[str] = []
    n = len(text)
    while True:
        pos = _skip_ws_and_comments(text, pos)
        if pos >= n or text[pos] not in ("'", '"'):
            break
        quote = text[pos]
        pos += 1
        buf: list[str] = []
        while pos < n:
            ch = text[pos]
            if ch == "\\":
                pos += 1
                if pos >= n:
                    raise ManifestError("Unterminated escape in Dart string literal")
                esc = text[pos]
                pos += 1
                buf.append(
                    {
                        "n": "\n",
                        "r": "\r",
                        "t": "\t",
                        "\\": "\\",
                        "'": "'",
                        '"': '"',
                        "$": "$",
                    }.get(esc, esc)
                )
                continue
            if ch == quote:
                pos += 1
                break
            buf.append(ch)
            pos += 1
        else:
            raise ManifestError("Unterminated Dart string literal")
        parts.append("".join(buf))
    if not parts:
        raise ManifestError(f"Expected Dart string literal at offset {pos}")
    return "".join(parts), pos


def parse_whats_new_notes(path: Path) -> dict[str, list[str]]:
    if not path.is_file():
        raise ManifestError(f"whats_new_dialog.dart not found: {path}")
    text = path.read_text(encoding="utf-8")
    match = re.search(
        r"const\s+Map<String,\s*List<String>>\s+kWhatsNewNotes\s*=\s*\{",
        text,
    )
    if not match:
        raise ManifestError(f"Could not locate kWhatsNewNotes map in {path}")
    pos = match.end()
    n = len(text)
    notes_by_version: dict[str, list[str]] = {}

    while pos < n:
        pos = _skip_ws_and_comments(text, pos)
        if pos >= n:
            raise ManifestError("Unexpected EOF while parsing kWhatsNewNotes")
        if text[pos] == "}":
            break
        ver, pos = _read_dart_string(text, pos)
        ver = ver.strip()
        pos = _skip_ws_and_comments(text, pos)
        if pos >= n or text[pos] != ":":
            raise ManifestError(f"Expected ':' after version {ver!r} at offset {pos}")
        pos += 1
        pos = _skip_ws_and_comments(text, pos)
        if pos >= n or text[pos] != "[":
            raise ManifestError(f"Expected '[' for version {ver!r} at offset {pos}")
        pos += 1
        items: list[str] = []
        while pos < n:
            pos = _skip_ws_and_comments(text, pos)
            if pos >= n:
                raise ManifestError(f"Unterminated list for version {ver!r}")
            if text[pos] == "]":
                pos += 1
                break
            item, pos = _read_dart_string(text, pos)
            cleaned = item.strip()
            if cleaned:
                items.append(cleaned)
            pos = _skip_ws_and_comments(text, pos)
            if pos < n and text[pos] == ",":
                pos += 1
        notes_by_version[ver] = _dedupe_preserve_order(items)
        pos = _skip_ws_and_comments(text, pos)
        if pos < n and text[pos] == ",":
            pos += 1

    if not notes_by_version:
        raise ManifestError(f"No entries parsed from kWhatsNewNotes in {path}")
    return notes_by_version


def _dedupe_preserve_order(items: Iterable[str]) -> list[str]:
    seen: set[str] = set()
    out: list[str] = []
    for raw in items:
        s = raw.strip()
        if not s or s in seen:
            continue
        seen.add(s)
        out.append(s)
    return out


def compute_sha256(apk_path: Path) -> str:
    if not apk_path.is_file():
        raise ManifestError(f"APK file not found: {apk_path}")
    hasher = hashlib.sha256()
    with apk_path.open("rb") as fh:
        while True:
            chunk = fh.read(1024 * 1024)
            if not chunk:
                break
            hasher.update(chunk)
    return hasher.hexdigest().lower()


def check_public_safety(texts: Iterable[str]) -> None:
    for text in texts:
        for rule_name, pattern in FORBIDDEN_PATTERNS:
            if pattern.search(text):
                raise SecurityGuardError(
                    f"Public safety guard blocked forbidden content (rule: {rule_name})."
                )


def load_existing_changelog(manifest_path: Path) -> dict[str, list[str]]:
    if not manifest_path.is_file():
        return {}
    try:
        decoded = json.loads(manifest_path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        raise ManifestError(f"Existing manifest is invalid JSON: {manifest_path}") from exc
    if not isinstance(decoded, dict):
        return {}
    raw_changelog = decoded.get("changelog")
    if not isinstance(raw_changelog, list):
        return {}
    result: dict[str, list[str]] = {}
    for entry in raw_changelog:
        if not isinstance(entry, dict):
            continue
        ver = str(entry.get("version") or entry.get("versionName") or "").strip()
        if not ver or not VERSION_RE.match(ver):
            continue
        raw_changes = entry.get("changes") or entry.get("notes") or []
        if isinstance(raw_changes, str):
            raw_changes = [raw_changes]
        if not isinstance(raw_changes, list):
            continue
        cleaned = _dedupe_preserve_order(str(x) for x in raw_changes if x is not None)
        if cleaned:
            result[ver] = cleaned
    return result


def merge_changelog(
    existing: dict[str, list[str]],
    whats_new: dict[str, list[str]],
    max_version: str,
) -> list[dict[str, object]]:
    max_key = version_key(max_version)
    merged: dict[str, list[str]] = {}

    for ver, changes in existing.items():
        if version_key(ver) <= max_key:
            merged[ver] = _dedupe_preserve_order(changes)

    for ver, changes in whats_new.items():
        if not VERSION_RE.match(ver):
            continue
        if version_key(ver) <= max_key and changes:
            merged[ver] = _dedupe_preserve_order(changes)

    ordered_versions = sorted(merged.keys(), key=version_key, reverse=True)
    return [{"version": ver, "changes": merged[ver]} for ver in ordered_versions]


def build_download_url(repo_slug: str, version_name: str, asset_name: str | None = None) -> str:
    slug = repo_slug.strip().strip("/")
    if not slug or "/" not in slug:
        raise ManifestError(f"Invalid repo slug: {repo_slug!r}")
    file_name = (asset_name or f"LogosON-{version_name}.apk").strip()
    if not file_name or "/" in file_name or "\\" in file_name:
        raise ManifestError(f"Invalid asset name: {file_name!r}")
    return f"https://github.com/{slug}/releases/download/v{version_name}/{file_name}"


def build_release_notes(
    *,
    version_name: str,
    version_code: int,
    notes: Sequence[str],
    asset_name: str,
    sha256: str,
) -> str:
    lines = [
        f"## LogosON v{version_name} ({version_code})",
        "",
        "### 달라진 점",
        *[f"- {note}" for note in notes],
        "",
        "### 설치 파일 정보",
        f"- 파일: `{asset_name}`",
        f"- SHA-256: `{sha256}`",
        "",
    ]
    markdown = "\n".join(lines)
    check_public_safety([markdown])
    return markdown


def build_manifest(
    *,
    version_name: str,
    version_code: int,
    sha256: str,
    whats_new: dict[str, list[str]],
    existing_changelog: dict[str, list[str]],
    repo_slug: str = DEFAULT_REPO_SLUG,
    asset_name: str | None = None,
) -> dict[str, object]:
    normalized_sha = sha256.strip().lower()
    if not SHA256_RE.match(normalized_sha):
        raise ManifestError(f"Invalid SHA-256 hex digest: {sha256!r}")

    current_notes = _dedupe_preserve_order(whats_new.get(version_name, []))
    if not current_notes:
        raise ManifestError(
            f"Public release notes missing in kWhatsNewNotes for version {version_name!r}"
        )

    changelog = merge_changelog(existing_changelog, whats_new, max_version=version_name)
    all_public_texts: list[str] = list(current_notes)
    for item in changelog:
        changes = item["changes"]
        if isinstance(changes, list):
            all_public_texts.extend(str(c) for c in changes)
    check_public_safety(all_public_texts)

    download_url = build_download_url(repo_slug, version_name, asset_name=asset_name)
    # Exact 7-key order preserved for client & test compatibility.
    return {
        "versionName": version_name,
        "versionCode": version_code,
        "driveFileId": "",
        "downloadUrl": download_url,
        "sha256": normalized_sha,
        "notes": current_notes,
        "changelog": changelog,
    }


def main(argv: Sequence[str] | None = None) -> int:
    default_repo_root = Path(__file__).resolve().parents[2]
    parser = argparse.ArgumentParser(
        description="Update docs/update.json with a public GitHub Releases APK URL."
    )
    parser.add_argument("--repo-root", type=Path, default=default_repo_root)
    parser.add_argument("--version-props", type=Path, default=None)
    parser.add_argument("--whats-new", type=Path, default=None)
    parser.add_argument("--manifest", type=Path, default=None)
    parser.add_argument("--apk", type=Path, default=None)
    parser.add_argument("--sha256", type=str, default=None)
    parser.add_argument("--repo-slug", type=str, default=DEFAULT_REPO_SLUG)
    parser.add_argument("--asset-name", type=str, default=None)
    parser.add_argument("--release-notes-out", type=Path, default=None)
    parser.add_argument("--check-only", action="store_true")
    args = parser.parse_args(argv)

    repo_root: Path = args.repo_root
    version_props = args.version_props or (repo_root / "church-tv-mod" / "logosbox_version.properties")
    whats_new_path = args.whats_new or (
        repo_root / "logosbox_app" / "lib" / "widgets" / "whats_new_dialog.dart"
    )
    manifest_path = args.manifest or (repo_root / "docs" / "update.json")

    if args.apk is None and not args.sha256:
        raise ManifestError("Either --apk or --sha256 must be provided.")

    computed_sha = compute_sha256(args.apk) if args.apk is not None else None
    provided_sha = args.sha256.strip().lower() if args.sha256 else None
    if computed_sha and provided_sha and computed_sha != provided_sha:
        raise ManifestError(
            f"SHA-256 mismatch between --apk ({computed_sha}) and --sha256 ({provided_sha})."
        )
    final_sha = computed_sha or provided_sha or ""

    version_name, version_code = parse_version_properties(version_props)
    whats_new = parse_whats_new_notes(whats_new_path)
    existing_changelog = load_existing_changelog(manifest_path)
    asset_name = args.asset_name or f"LogosON-{version_name}.apk"

    manifest = build_manifest(
        version_name=version_name,
        version_code=version_code,
        sha256=final_sha,
        whats_new=whats_new,
        existing_changelog=existing_changelog,
        repo_slug=args.repo_slug,
        asset_name=asset_name,
    )
    release_notes = build_release_notes(
        version_name=version_name,
        version_code=version_code,
        notes=manifest["notes"],  # type: ignore[arg-type]
        asset_name=asset_name,
        sha256=final_sha,
    )

    if not args.check_only:
        manifest_path.parent.mkdir(parents=True, exist_ok=True)
        manifest_path.write_text(
            json.dumps(manifest, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
            newline="\n",
        )
        if args.release_notes_out is not None:
            args.release_notes_out.parent.mkdir(parents=True, exist_ok=True)
            args.release_notes_out.write_text(release_notes, encoding="utf-8", newline="\n")

    print(
        f"Prepared manifest v{version_name} ({version_code}): "
        f"{manifest['downloadUrl']} sha256={final_sha}"
    )
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except ManifestError as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        raise SystemExit(1)
