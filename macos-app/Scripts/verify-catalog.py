#!/usr/bin/env python3
"""Deterministic verifier and inspector for FreeHarbor's Explore catalog.json.

Zero external dependencies (Python 3 stdlib only). Downloads authoritative .torrent
files, parses bencode to compute exact SHA-1 infoHash and byte sizes, checks
sourceUrl reachability, and probes HTTP/UDP trackers + HTTP webseeds for liveness.

Usage:
  ./Scripts/verify-catalog.py --verify Resources/catalog.json
  ./Scripts/verify-catalog.py --inspect <torrent-url> [<torrent-url> ...]
  ./Scripts/verify-catalog.py --sync Resources/catalog.json
"""

from __future__ import annotations

import argparse
import concurrent.futures
import hashlib
import json
import os
import random
import socket
import struct
import sys
import urllib.error
import urllib.parse
import urllib.request
from dataclasses import dataclass
from typing import Any

USER_AGENT = "FreeHarbor-CatalogVerifier/1.0 (+https://freeharbor.org)"

# Official, authoritative domains for verified legal open-knowledge & FOSS torrents.
ALLOWED_DOMAINS = {
    "academictorrents.com",
    "almalinux.org",
    "archlinux.org",
    "archive.org",
    "blender.org",
    "debian.org",
    "documentfoundation.org",
    "fedoraproject.org",
    "freebsd.org",
    "gentoo.org",
    "gutenberg.org",
    "kali.org",
    "kiwix.org",
    "libreoffice.org",
    "librivox.org",
    "linuxmint.com",
    "musopen.org",
    "nasa.gov",
    "nixos.org",
    "openstreetmap.org",
    "opensuse.org",
    "raspberrypi.com",
    "rockylinux.org",
    "tails.net",
    "ubuntu.com",
    "wikimedia.org",
    "wikipedia.org",
}


class BencodeError(ValueError):
    pass


def _decode_bencode(data: bytes, idx: int = 0) -> tuple[Any, int, tuple[int, int] | None]:
    """Decode bencoded data and capture exact byte slice (start, end) of top-level 'info' dict."""
    info_slice: tuple[int, int] | None = None

    def parse(pos: int, is_root: bool = False) -> tuple[Any, int]:
        nonlocal info_slice
        if pos >= len(data):
            raise BencodeError("Unexpected EOF in bencode")
        ch = data[pos : pos + 1]
        if ch == b"i":
            end = data.index(b"e", pos + 1)
            return int(data[pos + 1 : end]), end + 1
        if ch == b"l":
            pos += 1
            items = []
            while data[pos : pos + 1] != b"e":
                val, pos = parse(pos)
                items.append(val)
            return items, pos + 1
        if ch == b"d":
            pos += 1
            mapping: dict[bytes, Any] = {}
            while data[pos : pos + 1] != b"e":
                key, pos = parse(pos)
                if not isinstance(key, bytes):
                    raise BencodeError("Dictionary key must be bytes")
                val_start = pos
                val, pos = parse(pos)
                if is_root and key == b"info":
                    info_slice = (val_start, pos)
                mapping[key] = val
            return mapping, pos + 1
        if ch.isdigit():
            colon = data.index(b":", pos)
            length = int(data[pos:colon])
            start = colon + 1
            end = start + length
            if end > len(data):
                raise BencodeError("String extends past EOF")
            return data[start:end], end
        raise BencodeError(f"Invalid bencode prefix {ch!r} at offset {pos}")

    parsed, next_pos = parse(idx, is_root=True)
    return parsed, next_pos, info_slice


def _sum_v2_file_tree(node: Any) -> int:
    total = 0
    if not isinstance(node, dict):
        return 0
    for key, val in node.items():
        if key == b"" and isinstance(val, dict) and b"length" in val:
            total += int(val[b"length"])
        elif isinstance(val, dict):
            total += _sum_v2_file_tree(val)
    return total


@dataclass
class TorrentMeta:
    info_hash: str
    size_bytes: int
    name: str
    trackers: list[str]
    webseeds: list[str]


def parse_torrent_bytes(raw: bytes) -> TorrentMeta:
    meta, _, info_slice = _decode_bencode(raw)
    if not isinstance(meta, dict) or b"info" not in meta or info_slice is None:
        raise BencodeError("Missing top-level 'info' dictionary")

    info = meta[b"info"]
    raw_info = raw[info_slice[0] : info_slice[1]]

    if b"pieces" in info:
        info_hash = hashlib.sha1(raw_info).hexdigest()
    else:
        # Pure BitTorrent v2 fallback (first 20 bytes / truncated hex or full sha256)
        info_hash = hashlib.sha256(raw_info).hexdigest()

    if b"length" in info:
        size_bytes = int(info[b"length"])
    elif b"files" in info and isinstance(info[b"files"], list):
        size_bytes = sum(int(f[b"length"]) for f in info[b"files"] if isinstance(f, dict) and b"length" in f)
    elif b"file tree" in info:
        size_bytes = _sum_v2_file_tree(info[b"file tree"])
    else:
        raise BencodeError("Could not determine total torrent size")

    raw_name = info.get(b"name", b"")
    name = raw_name.decode("utf-8", errors="replace") if isinstance(raw_name, bytes) else str(raw_name)

    trackers: list[str] = []
    if isinstance(meta.get(b"announce"), bytes):
        trackers.append(meta[b"announce"].decode("utf-8", errors="replace"))
    if isinstance(meta.get(b"announce-list"), list):
        for tier in meta[b"announce-list"]:
            if isinstance(tier, list):
                for tr in tier:
                    if isinstance(tr, bytes):
                        u = tr.decode("utf-8", errors="replace")
                        if u not in trackers:
                            trackers.append(u)

    webseeds: list[str] = []
    url_list = meta.get(b"url-list")
    if isinstance(url_list, bytes):
        webseeds.append(url_list.decode("utf-8", errors="replace"))
    elif isinstance(url_list, list):
        for item in url_list:
            if isinstance(item, bytes):
                webseeds.append(item.decode("utf-8", errors="replace"))

    return TorrentMeta(
        info_hash=info_hash.lower(),
        size_bytes=size_bytes,
        name=name,
        trackers=trackers,
        webseeds=webseeds,
    )


def host_is_allowed(url: str) -> bool:
    parsed = urllib.parse.urlparse(url)
    if parsed.scheme == "magnet":
        return True
    if parsed.scheme not in ("http", "https") or not parsed.hostname:
        return False
    host = parsed.hostname.lower()
    return any(host == dom or host.endswith("." + dom) for dom in ALLOWED_DOMAINS)


def http_get(url: str, timeout: float = 20.0, headers: dict[str, str] | None = None) -> tuple[int, bytes]:
    req_headers = {"User-Agent": USER_AGENT}
    if headers:
        req_headers.update(headers)
    req = urllib.request.Request(url, headers=req_headers, method="GET")
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return resp.status, resp.read()


def http_check_reachable(url: str, timeout: float = 15.0) -> tuple[bool, int | str]:
    req_headers = {"User-Agent": USER_AGENT, "Accept": "*/*"}
    for method, extra in (("HEAD", {}), ("GET", {"Range": "bytes=0-1023"})):
        try:
            req = urllib.request.Request(url, headers={**req_headers, **extra}, method=method)
            with urllib.request.urlopen(req, timeout=timeout) as resp:
                if 200 <= resp.status < 400:
                    return True, resp.status
        except urllib.error.HTTPError as exc:
            if method == "HEAD" and exc.code in (403, 405, 501):
                continue
            return False, exc.code
        except Exception as exc:
            if method == "HEAD":
                continue
            return False, str(exc)
    return False, "unreachable"


def scrape_http_tracker(tracker_url: str, info_hash_hex: str, timeout: float = 6.0) -> tuple[int, int] | None:
    if len(info_hash_hex) != 40:
        return None
    idx = tracker_url.rfind("/announce")
    if idx == -1:
        return None
    scrape_base = tracker_url[:idx] + "/scrape" + tracker_url[idx + len("/announce") :]
    raw_hash = bytes.fromhex(info_hash_hex)
    encoded_hash = urllib.parse.quote_from_bytes(raw_hash, safe="")
    sep = "&" if "?" in scrape_base else "?"
    scrape_url = f"{scrape_base}{sep}info_hash={encoded_hash}"
    try:
        _, body = http_get(scrape_url, timeout=timeout)
        decoded, _, _ = _decode_bencode(body)
        if not isinstance(decoded, dict):
            return None
        files = decoded.get(b"files")
        if not isinstance(files, dict):
            return None
        stats = files.get(raw_hash)
        if not isinstance(stats, dict) and files:
            stats = next(iter(files.values()))
        if isinstance(stats, dict):
            return int(stats.get(b"complete", 0)), int(stats.get(b"incomplete", 0))
    except Exception:
        return None
    return None


def scrape_udp_tracker(tracker_url: str, info_hash_hex: str, timeout: float = 4.0) -> tuple[int, int] | None:
    if len(info_hash_hex) != 40:
        return None
    parsed = urllib.parse.urlparse(tracker_url)
    if parsed.scheme != "udp" or not parsed.hostname or not parsed.port:
        return None
    raw_hash = bytes.fromhex(info_hash_hex)
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.settimeout(timeout)
    try:
        addr = (parsed.hostname, parsed.port)
        tx_id = random.randint(0, 0x7FFFFFFF)
        # Connect request (BEP 15)
        sock.sendto(struct.pack("!QII", 0x41727101980, 0, tx_id), addr)
        resp, _ = sock.recvfrom(1024)
        if len(resp) < 16:
            return None
        action, r_tx, conn_id = struct.unpack("!IIQ", resp[:16])
        if action != 0 or r_tx != tx_id:
            return None

        # Scrape request (action=2)
        tx_id2 = random.randint(0, 0x7FFFFFFF)
        sock.sendto(struct.pack("!QII", conn_id, 2, tx_id2) + raw_hash, addr)
        resp2, _ = sock.recvfrom(1024)
        if len(resp2) < 20:
            return None
        action2, r_tx2, seeders, _completed, leechers = struct.unpack("!IIIII", resp2[:20])
        if action2 != 2 or r_tx2 != tx_id2:
            return None
        return seeders, leechers
    except Exception:
        return None
    finally:
        sock.close()


def probe_swarm(meta: TorrentMeta) -> dict[str, Any]:
    max_seeders: int | None = None
    max_leechers: int | None = None
    scraped_ok = 0

    for tr in meta.trackers[:6]:
        res = None
        if tr.startswith(("http://", "https://")):
            res = scrape_http_tracker(tr, meta.info_hash)
        elif tr.startswith("udp://"):
            res = scrape_udp_tracker(tr, meta.info_hash)
        if res is not None:
            scraped_ok += 1
            seeders, leechers = res
            max_seeders = seeders if max_seeders is None else max(max_seeders, seeders)
            max_leechers = leechers if max_leechers is None else max(max_leechers, leechers)

    webseed_ok = False
    for ws in meta.webseeds[:2]:
        ok, _ = http_check_reachable(ws, timeout=10.0)
        if ok:
            webseed_ok = True
            break

    return {
        "seeders": max_seeders,
        "leechers": max_leechers,
        "trackersScraped": scraped_ok,
        "webseedLive": webseed_ok,
    }


def inspect_torrent_url(url: str) -> dict[str, Any]:
    status, raw = http_get(url, timeout=25.0)
    if status < 200 or status >= 300:
        raise RuntimeError(f"HTTP {status} fetching {url}")
    meta = parse_torrent_bytes(raw)
    swarm = probe_swarm(meta)
    return {
        "url": url,
        "name": meta.name,
        "infoHash": meta.info_hash,
        "sizeBytes": meta.size_bytes,
        "trackerCount": len(meta.trackers),
        "webseedCount": len(meta.webseeds),
        **swarm,
    }


def verify_entry(entry: dict[str, Any], sync_fields: bool = False) -> tuple[bool, list[str], dict[str, Any]]:
    errors: list[str] = []
    info: dict[str, Any] = {"id": entry.get("id", "<missing>")}

    required = [
        "id",
        "title",
        "category",
        "sizeBytes",
        "description",
        "license",
        "sourceUrl",
        "magnetOrTorrentUrl",
        "tags",
        "needsSeeds",
    ]
    for field in required:
        if field not in entry:
            errors.append(f"missing field '{field}'")

    if errors:
        return False, errors, info

    source_url = entry["sourceUrl"]
    dl_url = entry["magnetOrTorrentUrl"]

    if not host_is_allowed(source_url):
        errors.append(f"sourceUrl host not in allowlist: {source_url}")
    if not host_is_allowed(dl_url):
        errors.append(f"magnetOrTorrentUrl host not in allowlist: {dl_url}")

    src_ok, src_status = http_check_reachable(source_url)
    info["sourceStatus"] = src_status
    if not src_ok:
        errors.append(f"sourceUrl unreachable ({src_status}): {source_url}")

    if dl_url.startswith(("http://", "https://")):
        try:
            _, raw = http_get(dl_url, timeout=25.0)
            meta = parse_torrent_bytes(raw)
            swarm = probe_swarm(meta)
            info.update(
                {
                    "actualHash": meta.info_hash,
                    "actualSize": meta.size_bytes,
                    **swarm,
                }
            )
            if sync_fields:
                entry["infoHash"] = meta.info_hash
                entry["sizeBytes"] = meta.size_bytes
            else:
                expected_hash = (entry.get("infoHash") or "").lower()
                if expected_hash != meta.info_hash:
                    errors.append(f"infoHash mismatch: catalog={expected_hash} actual={meta.info_hash}")
                if int(entry["sizeBytes"]) != meta.size_bytes:
                    errors.append(f"sizeBytes mismatch: catalog={entry['sizeBytes']} actual={meta.size_bytes}")

            # Liveness check: must have either live seeders (>0), live webseed, or unscrapable-but-valid torrent
            if swarm["seeders"] == 0 and not swarm["webseedLive"] and swarm["trackersScraped"] > 0:
                errors.append("swarm has 0 seeders and no live webseed")
        except Exception as exc:
            errors.append(f"torrent fetch/parse failed: {exc}")
    elif dl_url.startswith("magnet:"):
        parsed = urllib.parse.urlparse(dl_url)
        qs = urllib.parse.parse_qs(parsed.query)
        xts = qs.get("xt", [])
        magnet_hash = None
        for xt in xts:
            if xt.lower().startswith("urn:btih:"):
                magnet_hash = xt[9:].lower()
                break
        if not magnet_hash:
            errors.append("magnet URI missing urn:btih infoHash")
        else:
            expected_hash = (entry.get("infoHash") or "").lower()
            if expected_hash and expected_hash != magnet_hash:
                errors.append(f"magnet infoHash mismatch: catalog={expected_hash} magnet={magnet_hash}")
            info["actualHash"] = magnet_hash
            info["actualSize"] = entry["sizeBytes"]
    else:
        errors.append(f"unsupported download URL scheme: {dl_url}")

    return len(errors) == 0, errors, info


def main() -> int:
    parser = argparse.ArgumentParser(description="Verify or inspect FreeHarbor Explore catalog torrents.")
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--verify", metavar="CATALOG_JSON", help="Verify all entries in a catalog.json file")
    group.add_argument("--sync", metavar="CATALOG_JSON", help="Update exact infoHash/sizeBytes from live .torrent files and verify")
    group.add_argument("--inspect", nargs="+", metavar="TORRENT_URL", help="Inspect one or more .torrent URLs")
    args = parser.parse_args()

    if args.inspect:
        results = []
        with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
            futs = {pool.submit(inspect_torrent_url, u): u for u in args.inspect}
            for fut in concurrent.futures.as_completed(futs):
                url = futs[fut]
                try:
                    results.append(fut.result())
                except Exception as exc:
                    results.append({"url": url, "error": str(exc)})
        results.sort(key=lambda r: args.inspect.index(r["url"]))
        print(json.dumps(results, indent=2))
        return 1 if any("error" in r for r in results) else 0

    catalog_path = args.verify or args.sync
    sync_mode = bool(args.sync)
    with open(catalog_path, "r", encoding="utf-8") as fh:
        doc = json.load(fh)

    if doc.get("version") != 1 or not isinstance(doc.get("entries"), list) or not doc["entries"]:
        print("Error: catalog.json must have version=1 and a non-empty 'entries' array", file=sys.stderr)
        return 1

    entries: list[dict[str, Any]] = doc["entries"]
    ids = [e.get("id") for e in entries]
    if len(set(ids)) != len(ids):
        print("Error: duplicate entry IDs detected", file=sys.stderr)
        return 1

    failures = 0
    ordered_results: list[tuple[dict[str, Any], bool, list[str], dict[str, Any]]] = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
        fut_map = {pool.submit(verify_entry, entry, sync_mode): idx for idx, entry in enumerate(entries)}
        indexed: dict[int, tuple[bool, list[str], dict[str, Any]]] = {}
        for fut in concurrent.futures.as_completed(fut_map):
            idx = fut_map[fut]
            indexed[idx] = fut.result()
        for idx, entry in enumerate(entries):
            ok, errs, info = indexed[idx]
            ordered_results.append((entry, ok, errs, info))

    for entry, ok, errs, info in ordered_results:
        status = "OK  " if ok else "FAIL"
        size_gb = entry.get("sizeBytes", 0) / 1_000_000_000
        seeds = info.get("seeders")
        ws = "webseed" if info.get("webseedLive") else "-"
        seed_str = f"{seeds} seeds" if seeds is not None else "n/a"
        print(f"[{status}] {entry['id']:<42} {size_gb:7.2f} GB | {seed_str:<11} | {ws}")
        if not ok:
            failures += 1
            for err in errs:
                print(f"       -> {err}", file=sys.stderr)

    if sync_mode and failures == 0:
        with open(catalog_path, "w", encoding="utf-8") as fh:
            json.dump(doc, fh, indent=2, ensure_ascii=False)
            fh.write("\n")
        print(f"\nSynced and verified {len(entries)} entries -> {catalog_path}")
    else:
        print(f"\nSummary: {len(entries) - failures}/{len(entries)} passed, {failures} failed.")

    return 0 if failures == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
