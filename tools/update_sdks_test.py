#!/usr/bin/env python3
"""Unit tests for tools/update_sdks."""

import base64
import importlib.machinery
import importlib.util
import pathlib
import tempfile
import unittest

TOOL_PATH = pathlib.Path(__file__).resolve().parent / "update_sdks"
_loader = importlib.machinery.SourceFileLoader("update_sdks", str(TOOL_PATH))
_spec = importlib.util.spec_from_loader("update_sdks", _loader)
update_sdks = importlib.util.module_from_spec(_spec)
_loader.exec_module(update_sdks)


def _fake_hex(seed: int) -> str:
    return bytes([(seed + i) % 256 for i in range(64)]).hex()


def _fake_sri(seed: int) -> str:
    return "sha512-" + base64.b64encode(bytes.fromhex(_fake_hex(seed))).decode("ascii")


class UpdateSdksTest(unittest.TestCase):
    def test_hex_to_sri_and_validation(self):
        self.assertEqual(update_sdks.hex_to_sri(_fake_hex(1)), _fake_sri(1))
        with self.assertRaises(ValueError):
            update_sdks.hex_to_sri("abcd")

    def test_resolve_sdk_entry_and_format_roundtrip(self):
        sdk_files = []
        asp_files = []
        for idx, rid in enumerate(update_sdks.RIDS):
            ext = "zip" if rid.startswith("win-") else "tar.gz"
            sdk_files.append({"rid": rid, "name": f"dotnet-sdk-10.0.116-{rid}.{ext}", "hash": _fake_hex(idx)})
            asp_files.append({"rid": rid, "name": f"aspnetcore-runtime-10.0.16-{rid}.{ext}", "hash": _fake_hex(20 + idx)})

        channel_data = {
            "releases": [
                {
                    "release-version": "10.0.16",
                    "runtime": {"version": "10.0.16"},
                    "aspnetcore-runtime": {"version": "10.0.16", "files": asp_files},
                    "sdks": [{"version": "10.0.116", "files": sdk_files}],
                }
            ]
        }

        art, ref, rt = update_sdks.resolve_sdk_entry(
            "10.0.116",
            channel_data,
            nupkg_hasher=lambda pkg, ver: _fake_sri(abs(hash((pkg, ver))) % 100),
        )
        self.assertEqual(sorted(art.keys()), list(update_sdks.RIDS))
        self.assertEqual(art["linux-x64"], _fake_sri(1))
        self.assertEqual(ref["version"], "10.0.16")
        self.assertEqual(rt["version"], "10.0.16")
        self.assertEqual(rt["aspnetcore-runtime"]["win-x64"], _fake_sri(25))

        rendered = update_sdks.format_bzl({"10.0.116": art}, {"10.0.116": ref}, {"10.0.116": rt})
        with tempfile.TemporaryDirectory() as tmp:
            out = pathlib.Path(tmp) / "sdk_versions.bzl"
            out.write_text(rendered, encoding="utf-8")
            parsed_art, parsed_ref, parsed_rt = update_sdks.parse_existing(out)
            self.assertEqual(parsed_art, {"10.0.116": art})
            self.assertEqual(parsed_ref, {"10.0.116": ref})
            self.assertEqual(parsed_rt, {"10.0.116": rt})

    def test_resolve_latest_sdks_channel_and_band(self):
        index = {
            "releases-index": [
                {"channel-version": "11.0", "latest-sdk": "11.0.101", "releases.json": "https://example/11.0.json"},
                {"channel-version": "10.0", "latest-sdk": "10.0.405", "releases.json": "https://example/10.0.json"},
            ]
        }
        ch10 = {
            "releases": [
                {"sdks": [{"version": "10.0.116"}, {"version": "10.0.405"}]},
                {"sdks": [{"version": "10.0.115"}]},
            ]
        }
        got = update_sdks.resolve_latest_sdks(
            ["11.0", "10.0.1xx"],
            index_fetcher=lambda _url: index,
            channel_fetcher=lambda _url: ch10,
        )
        self.assertEqual(got, ["11.0.101", "10.0.116"])


if __name__ == "__main__":
    unittest.main()
