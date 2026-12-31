#!/usr/bin/env python3
"""Unit tests for logosbox_app/tool/update_manifest.py."""

from __future__ import annotations

import hashlib
import json
from pathlib import Path
import sys
import tempfile
import unittest

TOOL_DIR = Path(__file__).resolve().parent
if str(TOOL_DIR) not in sys.path:
    sys.path.insert(0, str(TOOL_DIR))

import update_manifest as um  # noqa: E402


class UpdateManifestTest(unittest.TestCase):
    def test_parses_real_repo_version_and_public_notes_safely(self) -> None:
        repo_root = TOOL_DIR.parents[1]
        version_name, version_code = um.parse_version_properties(
            repo_root / "church-tv-mod" / "logosbox_version.properties"
        )
        self.assertRegex(version_name, r"^\d+\.\d+\.\d+$")
        self.assertGreaterEqual(version_code, 11082)

        whats_new = um.parse_whats_new_notes(
            repo_root / "logosbox_app" / "lib" / "widgets" / "whats_new_dialog.dart"
        )
        self.assertIn(version_name, whats_new)
        self.assertIn("5.26.217", whats_new)
        self.assertIn("5.26.199", whats_new)

        existing = um.load_existing_changelog(repo_root / "docs" / "update.json")
        manifest = um.build_manifest(
            version_name=version_name,
            version_code=version_code,
            sha256="a" * 64,
            whats_new=whats_new,
            existing_changelog=existing,
        )
        self.assertEqual(
            list(manifest.keys()),
            [
                "versionName",
                "versionCode",
                "driveFileId",
                "downloadUrl",
                "sha256",
                "notes",
                "changelog",
            ],
        )
        self.assertEqual(manifest["driveFileId"], "")
        self.assertEqual(
            manifest["downloadUrl"],
            f"https://github.com/skypsj032-code/LogosON/releases/download/"
            f"v{version_name}/LogosON-{version_name}.apk",
        )
        changelog = manifest["changelog"]
        assert isinstance(changelog, list)
        self.assertEqual(changelog[0]["version"], version_name)
        versions = [item["version"] for item in changelog]
        self.assertEqual(versions, sorted(versions, key=um.version_key, reverse=True))

    def test_parses_mixed_quotes_escapes_comments_and_merges_history(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            props = root / "logosbox_version.properties"
            props.write_text(
                "# header\nversionCode=11082\nversionName=5.26.225\nwearVersionName=5.26.27\n",
                encoding="utf-8",
            )
            whats_new_dart = root / "whats_new_dialog.dart"
            whats_new_dart.write_text(
                """
                const Map<String, List<String>> kWhatsNewNotes = {
                  // current release
                  '5.26.225': [
                    '전체화면 상태바를 개선했어요.',
                    "설교의 '시리즈' 정렬을 다듬었어요.",
                    '전체화면 상태바를 개선했어요.',
                  ],
                  '5.26.224': [
                    '세부 오류를 고쳤어요.',
                  ],
                };
                """,
                encoding="utf-8",
            )
            existing_manifest = root / "update.json"
            existing_manifest.write_text(
                json.dumps(
                    {
                        "versionName": "5.26.219",
                        "versionCode": 11076,
                        "driveFileId": "old-drive-id",
                        "downloadUrl": "https://drive.google.com/uc?export=download&id=old",
                        "sha256": "0" * 64,
                        "notes": ["old"],
                        "changelog": [
                            {"version": "5.26.217", "changes": ["브라우저로 받기", "다시 시도"]},
                            {"version": "5.26.198", "changes": ["오래된 보존 기록"]},
                        ],
                    },
                    ensure_ascii=False,
                ),
                encoding="utf-8",
            )
            apk = root / "LogosON-5.26.225.apk"
            apk_bytes = b"PK\x03\x04dummy-signed-apk-content"
            apk.write_bytes(apk_bytes)
            expected_sha = hashlib.sha256(apk_bytes).hexdigest()
            notes_out = root / "release-notes.md"

            rc = um.main(
                [
                    "--version-props",
                    str(props),
                    "--whats-new",
                    str(whats_new_dart),
                    "--manifest",
                    str(existing_manifest),
                    "--apk",
                    str(apk),
                    "--release-notes-out",
                    str(notes_out),
                ]
            )
            self.assertEqual(rc, 0)

            written = json.loads(existing_manifest.read_text(encoding="utf-8"))
            self.assertEqual(written["versionName"], "5.26.225")
            self.assertEqual(written["versionCode"], 11082)
            self.assertEqual(written["driveFileId"], "")
            self.assertEqual(
                written["downloadUrl"],
                "https://github.com/skypsj032-code/LogosON/releases/download/"
                "v5.26.225/LogosON-5.26.225.apk",
            )
            self.assertEqual(written["sha256"], expected_sha)
            self.assertEqual(
                written["notes"],
                ["전체화면 상태바를 개선했어요.", "설교의 '시리즈' 정렬을 다듬었어요."],
            )
            versions = [entry["version"] for entry in written["changelog"]]
            self.assertEqual(versions, ["5.26.225", "5.26.224", "5.26.217", "5.26.198"])

            release_md = notes_out.read_text(encoding="utf-8")
            self.assertIn("LogosON v5.26.225 (11082)", release_md)
            self.assertIn(expected_sha, release_md)
            self.assertIn("전체화면 상태바를 개선했어요.", release_md)

    def test_security_guard_blocks_forbidden_terms_and_leaves_manifest_untouched(self) -> None:
        forbidden_samples = [
            "숨은 라이브 10탭 진입 개선",
            "관리자 비밀번호 잠금 해제",
            "서버 녹음 자동 다운로드 추가",
            "서버 녹화 상태 카드 개선",
            "https://logoson-live.search-trends.workers.dev 연결",
            "ADMIN_PASS 검증 보강",
        ]
        for sample in forbidden_samples:
            with self.subTest(sample=sample):
                with tempfile.TemporaryDirectory() as tmp:
                    root = Path(tmp)
                    props = root / "logosbox_version.properties"
                    props.write_text("versionCode=11082\nversionName=5.26.225\n", encoding="utf-8")
                    whats_new_dart = root / "whats_new_dialog.dart"
                    whats_new_dart.write_text(
                        "const Map<String, List<String>> kWhatsNewNotes = {\n"
                        f"  '5.26.225': ['{sample}'],\n"
                        "};\n",
                        encoding="utf-8",
                    )
                    manifest = root / "update.json"
                    manifest.write_text('{"sentinel": true}\n', encoding="utf-8")

                    with self.assertRaises(um.SecurityGuardError):
                        um.main(
                            [
                                "--version-props",
                                str(props),
                                "--whats-new",
                                str(whats_new_dart),
                                "--manifest",
                                str(manifest),
                                "--sha256",
                                "b" * 64,
                            ]
                        )
                    self.assertEqual(manifest.read_text(encoding="utf-8"), '{"sentinel": true}\n')

    def test_sha256_mismatch_between_apk_and_arg_fails(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            props = root / "logosbox_version.properties"
            props.write_text("versionCode=11082\nversionName=5.26.225\n", encoding="utf-8")
            whats_new_dart = root / "whats_new_dialog.dart"
            whats_new_dart.write_text(
                "const Map<String, List<String>> kWhatsNewNotes = {'5.26.225': ['안전한 문구']};\n",
                encoding="utf-8",
            )
            apk = root / "app.apk"
            apk.write_bytes(b"apk-bytes")
            with self.assertRaises(um.ManifestError):
                um.main(
                    [
                        "--version-props",
                        str(props),
                        "--whats-new",
                        str(whats_new_dart),
                        "--manifest",
                        str(root / "update.json"),
                        "--apk",
                        str(apk),
                        "--sha256",
                        "0" * 64,
                    ]
                )


if __name__ == "__main__":
    unittest.main()
