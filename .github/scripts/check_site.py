"""Checks the static website in web/ before it is published.

- Every HTML file parses, and its tags are balanced.
- Every link, image, stylesheet and icon inside the site points to a file that exists.
- Nothing is loaded from another host (no external scripts, styles, fonts or images).
- Owner placeholders ([[OWNER: ...]]) are reported. With --strict they fail the check, so a page with a gap never goes live.

Usage: python3 .github/scripts/check_site.py [--strict] [site folder, default web]
"""
import html.parser
import pathlib
import sys
import urllib.parse

VOID = {"area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source", "track", "wbr"}
MARKER = "[[OWNER:"


class Page(html.parser.HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.stack, self.refs, self.loads, self.errors = [], [], [], []

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag not in VOID:
            self.stack.append((tag, self.getpos()[0]))
        if tag == "a" and attrs.get("href"):
            self.refs.append(attrs["href"])
        if tag in ("img", "script", "source", "iframe") and attrs.get("src"):
            self.loads.append(attrs["src"])
        if tag == "link" and attrs.get("href") and attrs.get("rel") in ("stylesheet", "icon", "apple-touch-icon", "preload", "manifest"):
            self.loads.append(attrs["href"])

    def handle_endtag(self, tag):
        if tag in VOID:
            return
        if not self.stack or self.stack[-1][0] != tag:
            open_tag = self.stack[-1] if self.stack else None
            self.errors.append(f"line {self.getpos()[0]}: </{tag}> does not close {open_tag}")
            return
        self.stack.pop()


def target(site, page, ref):
    """The file a site-internal link points to, or None for links that leave the site."""
    parts = urllib.parse.urlsplit(ref)
    if parts.scheme or parts.netloc:
        return None
    path = parts.path
    if not path:
        return page  # an anchor on the same page
    base = site if path.startswith("/") else page.parent
    file = (base / path.lstrip("/")).resolve()
    if path.endswith("/"):
        return file / "index.html"
    if file.suffix == "":
        return file.with_suffix(".html")  # GitHub Pages serves /privacy from privacy.html
    return file


def main():
    args = [a for a in sys.argv[1:] if a != "--strict"]
    strict = "--strict" in sys.argv[1:]
    site = pathlib.Path(args[0] if args else "web").resolve()
    problems, placeholders = [], 0
    for page in sorted(site.rglob("*.html")):
        text = page.read_text(encoding="utf-8")
        name = page.relative_to(site)
        parser = Page()
        parser.feed(text)
        parser.close()
        problems += [f"{name}: {e}" for e in parser.errors]
        if parser.stack:
            problems.append(f"{name}: unclosed {parser.stack}")
        for ref in parser.loads:
            if urllib.parse.urlsplit(ref).netloc:
                problems.append(f"{name}: loads from another host: {ref}")
        for ref in parser.refs + parser.loads:
            file = target(site, page, ref)
            if file is not None and not file.exists():
                problems.append(f"{name}: broken link {ref}")
        count = text.count(MARKER)
        if count:
            placeholders += count
            print(f"::warning file=web/{name}::{count} owner placeholder(s) still to fill in")
    for problem in problems:
        print(f"::error::{problem}")
    print(f"{len(problems)} problem(s), {placeholders} owner placeholder(s)")
    if problems or (strict and placeholders):
        sys.exit(1)


main()
