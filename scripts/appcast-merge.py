#!/usr/bin/env python3
"""Merges Brim's update feeds (2026-11-18), for scripts/release.sh.

Brim reads one feed: the appcast.xml on the public repo's latest (normal) release. A beta has to be added to that
same feed, tagged `beta`, or nobody would see it; a normal release replaces the feed but keeps any beta that is
newer than it. Items are copied byte for byte, so every EdDSA signature stays exactly as Sparkle made it.

  appcast-merge.py beta   LIVE NEW OUT   NEW's items + every LIVE item that isn't the same version and tag
  appcast-merge.py normal LIVE NEW OUT   NEW's items + LIVE beta items newer than NEW's version
  appcast-merge.py --self-test
"""
import re
import sys
import xml.etree.ElementTree as ET

ITEM = re.compile(r"[ \t]*<item>.*?</item>\n?", re.S)
NS = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"


def items(text):
    return ITEM.findall(text)


def field(item, name):
    match = re.search(rf"<sparkle:{name}>(.*?)</sparkle:{name}>", item, re.S)
    return match.group(1).strip() if match else ""


def key(item):
    return field(item, "shortVersionString"), field(item, "channel")


def version(item):
    return tuple(int(part) for part in re.findall(r"\d+", field(item, "version")))


def merge(mode, live, new):
    new_items = items(new)
    if len(new_items) != 1:
        raise SystemExit(f"✘ The new feed should have one version, it has {len(new_items)}.")
    added = new_items[0]
    if mode == "beta" and field(added, "channel") != "beta":
        raise SystemExit("✘ The new version isn't tagged beta: run release.sh --beta.")
    if mode == "normal" and field(added, "channel"):
        raise SystemExit("✘ A normal release must not carry a tag.")
    if mode == "beta":
        kept = [item for item in items(live) if key(item) != key(added)]
        if not any(not field(item, "channel") for item in kept):
            raise SystemExit("✘ The live feed has no normal version: refusing to make a feed without one.")
    else:
        kept = [item for item in items(live) if field(item, "channel") == "beta" and version(item) > version(added)]
    first = new.index(added)
    out = new[:first] + added + "".join(kept) + new[first + len(added):]
    check(out, [added] + kept)
    return out, kept


def check(text, expected):
    root = ET.fromstring(text.encode())
    found = root.findall("./channel/item")
    if len(found) != len(expected):
        raise SystemExit("✘ The merged feed lost or gained an item.")
    for item in found:
        if item.find("enclosure") is None or not item.find("enclosure").get(f"{NS}edSignature"):
            raise SystemExit("✘ An item in the merged feed has no signed download.")


def self_test():
    def feed(*bodies):
        return ('<?xml version="1.0" standalone="yes"?>\n<rss xmlns:sparkle="http://www.andymatuschak.org/'
                'xml-namespaces/sparkle" version="2.0">\n    <channel>\n        <title>Brim</title>\n'
                + "".join(bodies) + "    </channel>\n</rss>\n")

    def item(v, channel=""):
        tag = f"            <sparkle:channel>{channel}</sparkle:channel>\n" if channel else ""
        return (f"        <item>\n            <title>{v}</title>\n            <sparkle:version>{v}</sparkle:version>\n"
                f"            <sparkle:shortVersionString>{v}</sparkle:shortVersionString>\n{tag}"
                f'            <enclosure url="https://example.com/Brim-{v}.dmg" length="1" '
                f'type="application/octet-stream" sparkle:edSignature="sig{v}"/>\n        </item>\n')

    live = feed(item("0.39.8"))
    out, _ = merge("beta", live, feed(item("0.40.0", "beta")))
    assert item("0.39.8") in out and item("0.40.0", "beta") in out, "beta keeps the normal version"
    out2, _ = merge("beta", out, feed(item("0.40.1", "beta")))
    assert out2.count("<item>") == 3, "a second beta keeps the first"
    again, _ = merge("beta", out, feed(item("0.40.0", "beta")))
    assert again.count("<item>") == 2, "re-running a beta replaces it"
    normal, _ = merge("normal", out2, feed(item("0.40.0")))
    assert item("0.40.1", "beta") in normal and item("0.40.0", "beta") not in normal, "normal keeps newer betas only"
    assert item("0.39.8") not in normal, "normal replaces older normal versions"
    for bad in [lambda: merge("beta", feed(item("0.40.0", "beta")), feed(item("0.40.1", "beta"))),
                lambda: merge("beta", live, feed(item("0.40.0"))),
                lambda: merge("normal", live, feed(item("0.40.0", "beta")))]:
        try:
            bad()
        except SystemExit:
            continue
        raise AssertionError("a bad merge went through")
    print("✓ appcast-merge self-test passed")


if __name__ == "__main__":
    if sys.argv[1:] == ["--self-test"]:
        self_test()
        sys.exit(0)
    if len(sys.argv) != 5 or sys.argv[1] not in ("beta", "normal"):
        raise SystemExit(__doc__)
    mode, live_path, new_path, out_path = sys.argv[1:]
    with open(live_path) as f:
        live = f.read()
    with open(new_path) as f:
        new = f.read()
    merged, kept = merge(mode, live, new)
    with open(out_path, "w") as f:
        f.write(merged)
    print(f"✓ Feed: the new version + {len(kept)} kept from the live feed")
