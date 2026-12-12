"""Check pinned documents and simulated edits. See docs/validation.md."""

import argparse
import hashlib
import json
import re
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.request
from pathlib import Path

from markdown_it import MarkdownIt

MARKDOWN = MarkdownIt("commonmark").enable("table")
MANIFEST = Path(__file__).with_name("samples.json")


def download(item):
    url = "https://raw.githubusercontent.com/{repo}/{ref}/{path}".format(**item)
    endpoint = "repos/{repo}/contents/{path}?ref={ref}".format(**item)
    for attempt in range(3):
        try:
            if attempt == 1 and shutil.which("gh"):
                return subprocess.check_output(
                    ["gh", "api", endpoint, "-H", "Accept: application/vnd.github.raw+json"],
                    timeout=30, stderr=subprocess.PIPE,
                )
            with urllib.request.urlopen(url, timeout=15) as response:
                return response.read()
        except (OSError, subprocess.SubprocessError):
            if attempt == 2:
                raise
            time.sleep(1)


def load_sample(item, directory):
    if directory:
        data = (directory / (item["id"] + ".md")).read_bytes()
    else:
        data = download(item)
    if hashlib.sha256(data).hexdigest() != item["sha256"]:
        raise ValueError("sample SHA-256 mismatch")
    return data


def structure(text):
    """Ignore ordinary text, but compare token shapes, attributes and code."""
    for token in MARKDOWN.parse(text):
        yield token.type, token.tag, token.markup, token.map, token.attrs
        if token.type != "inline":
            yield token.content
        in_link = False
        for child in token.children or []:
            yield child.type, child.tag, child.markup, child.attrs
            if child.type != "text" or in_link:
                yield child.content
            if child.type in ("link_open", "link_close"):
                in_link = child.type == "link_open"


def replay(text, issues):
    """Independently reconstruct output from ordered UTF-16 ranges."""
    source = text.encode("utf-16-le")
    output = bytearray()
    previous = 0
    for issue in issues:
        start, end = 2 * issue["start"], 2 * issue["end"]
        assert previous <= start <= end <= len(source), issue
        old = source[start:end].decode("utf-16-le")
        new = issue["replacement"]
        if issue["rule"] == "cjk-spacing":
            assert old == "" and new == " ", issue
        else:
            assert issue["rule"] == "terminology" and old.isascii() and old.lower() == new.lower(), issue
        output.extend(source[previous:start])
        output.extend(new.encode("utf-16-le"))
        previous = end
    output.extend(source[previous:])
    return output.decode("utf-16-le").encode()


def validate(exe, root, item, data):
    def git(*args, stdin=None):
        return subprocess.check_output(
            ["git", "-c", "core.autocrlf=false", *args], cwd=root, input=stdin, timeout=30
        )

    def cli(*args, status=0):
        p = subprocess.run([exe, *args], cwd=root, capture_output=True, timeout=45)
        if p.returncode != status or p.stderr:
            raise RuntimeError((args, p.returncode, p.stderr[:300]))
        return p.stdout

    doc = root / "input.md"
    fixed = root / "fixed.md"
    doc.write_bytes(data)
    git("init", "-q")
    git("add", "--", doc.name)
    text = data.decode()
    report = json.loads(cli("check", doc.name, "--json", status=int(item["issues"] > 0)))
    issues = report["issues"]
    assert report["prose_blocks"] == item["blocks"] > 0, "coverage changed"
    assert report["issue_count"] == len(issues) == item["issues"], "issue count changed"
    cli("fix", doc.name, fixed.name)
    edited = fixed.read_bytes()
    assert edited == replay(text, issues), "diagnostics disagree with fix"
    assert re.findall(rb"\r\n?|\n", data) == re.findall(rb"\r\n?|\n", edited), "line endings"
    assert list(structure(text)) == list(structure(edited.decode())), "Markdown changed"
    cli("fix", fixed.name, "again.md")
    assert (root / "again.md").read_bytes() == edited == fixed.read_bytes(), "second fix"
    clean = json.loads(cli("check", fixed.name, "--json", "--require-prose"))
    assert clean["issue_count"] == 0 and clean["prose_blocks"] == item["blocks"], "rescan"
    patch = cli("diff", doc.name)
    assert doc.read_bytes() == data, "source modified"
    if patch:
        git("apply", "--unidiff-zero", "-", stdin=patch)
    assert doc.read_bytes() == edited, "patch disagrees with fix"

    # The index still holds the unmodified sample. Only the appended prose is editable.
    prefix = data + b"\n\n"
    protected = (
        "\n\n- 列表用github发布3份文档。\n\n> 引用用github发布3份文档。"
        "\n\n~~~sh\necho 用github发布3份文档。\n~~~"
        "\n\n`用github发布3份文档。`\n\n[用github发布3份文档。](https://example.org/test)"
        "\n\n| 名称 |\n| --- |\n| 用github发布3份文档。 |\n"
    ).encode()
    before = prefix + "本次用github发布3份文档。".encode() + protected
    expected = prefix + "本次用 GitHub 发布 3 份文档。".encode() + protected
    doc.write_bytes(before)
    (root / "pr.diff").write_bytes(git("diff", "-U0", "--", doc.name))
    options = ["--changed-from", "pr.diff", "--require-target"]
    pr = json.loads(cli("check", doc.name, "--json", "--require-prose", *options, status=1))
    assert pr["issue_count"] == len(pr["issues"]) == 5, "expected five PR diagnostics"
    assert {i["line"] for i in pr["issues"]} == {prefix.count(b"\n") + 1}, "wrong PR line"
    assert replay(before.decode(), pr["issues"]) == expected, "unexpected PR diagnostics"
    cli("fix", doc.name, "pr.md", *options)
    assert doc.read_bytes() == before and (root / "pr.md").read_bytes() == expected, "PR export"
    return len(text.splitlines()), report["prose_blocks"], len(issues), pr["issue_count"]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    binary = "main.exe" if sys.platform == "win32" else "main"
    parser.add_argument(
        "exe", nargs="?", type=Path, help="defaults to the native release build",
        default=Path("_build/native/release/build/cmd/main") / binary,
    )
    parser.add_argument("--samples", type=Path, help="offline directory containing <id>.md files")
    args = parser.parse_args()
    exe = args.exe.resolve(strict=True)
    samples = json.loads(MANIFEST.read_text(encoding="utf-8"))
    assert len(samples) == len({s["id"] for s in samples}) == 16, "incomplete sample set"
    rows = []
    print("sample lines blocks suggestions simulated_PR")
    for item in samples:
        print(item["id"], end=" ", flush=True)
        data = load_sample(item, args.samples)
        with tempfile.TemporaryDirectory() as tmp:
            rows.append(validate(exe, Path(tmp), item, data))
        print(*rows[-1])
    print("total", *map(sum, zip(*rows)))


if __name__ == "__main__":
    if not __debug__:
        raise SystemExit("Run without Python -O so validation checks remain enabled")
    main()
