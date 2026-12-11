#!/usr/bin/env python3
"""Answer HTTP requests as Zotero's Better BibTeX does, from a library on disk.

check-live.sh runs this in Zotero's place, so a live-citation build and
`make bib` reach a real HTTP server through the real curl, and nothing on the
machine has to be running. It serves the three endpoints the engine uses,
with the status, content type and body Better BibTeX 9.0.77 under Zotero
10.0.9 gives:

    GET /better-bibtex/cayw?probe=probe
        200, text/plain, "ready"
    GET /better-bibtex/json-rpc?<the request, as percent-encoded JSON>
        200, application/json, a JSON-RPC 2.0 answer. item.pandoc_filter
        returns {"items": {key: CSL item}, "errors": {key: count}}, where an
        error's count is 0 for a key no item has and the number of items for
        a key several have. The style is a style's id, or a name with no
        slash, read as http://www.zotero.org/styles/<name>; the library's
        "styles" are the ids Zotero has installed. A body that is not JSON, a
        method it does not have, and a style Zotero has not installed are
        JSON-RPC errors.
    GET /better-bibtex/collection?/1/<collection path>.biblatex
        200, text/plain, the collection's BibLaTeX, which is empty for an empty
        collection; 404 for a path no collection has. Ending in .bibtex in
        place of .biblatex, the collection's BibTeX, whose title and report
        type wrap each word holding capitals in double braces

Better BibTeX sets each item's custom.author to the author part of the
citation the style prints, "Curie & Curie" under APA, and leaves it empty
under a numeric style, which prints no names.

Usage:
    bbt-standin.py --library <library.json> --state <dir>

It listens on 127.0.0.1 on a port the system chooses, writes that port to
<dir>/port, and appends each request it receives, as "<method> <path>", to
<dir>/requests. A file in <dir> changes one answer, so a test can play a
Better BibTeX that misbehaves:

    probe            the body the probe is answered with, in place of "ready"
    json-rpc-status  an HTTP status the JSON-RPC endpoint answers with, and
                     an empty body
    json-rpc-body    a body the JSON-RPC endpoint answers with, status 200
    custom-author    "empty" leaves custom.author empty under every style

It runs until it is stopped. A port that cannot be bound ends it with exit 2
and the reason.
"""

from __future__ import annotations

import argparse
import json
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import ClassVar
from urllib.parse import unquote, urlsplit


def surname(author: dict) -> str:
    particle = author.get("non-dropping-particle")
    family = author.get("family") or author.get("literal") or ""
    return f"{particle} {family}" if particle and family else family


def cited_author(item: dict, kind: str) -> str:
    """The author part of an author-date citation, as Better BibTeX gives it."""
    if kind != "author-date":
        return ""
    names = [surname(a) for a in item.get("author") or []]
    if not names:
        return ""
    if len(names) == 1:
        return names[0]
    if len(names) == 2:
        return f"{names[0]} & {names[1]}"
    return f"{names[0]} et al."


def protected(text: str) -> str:
    """Each word holding two capitals in double braces, as BibTeX export does."""
    return " ".join(
        f"{{{{{word}}}}}" if sum(c.isupper() for c in word) > 1 else word
        for word in text.split(" ")
    )


def export(item: dict, flavour: str) -> str:
    """One item as Better BibTeX's BibTeX or BibLaTeX export writes it.

    The BibTeX export brace-protects the words of the title and the report
    type that hold capitals and gives the year; the BibLaTeX export leaves
    both fields as Zotero holds them and gives the date.
    """
    bibtex = flavour == "bibtex"
    year = item["issued"]["date-parts"][0][0]
    if item["type"] == "report":
        kind = "techreport" if bibtex else "report"
    else:
        kind = "article"
    fields = [("title", protected(item["title"]) if bibtex else item["title"])]
    if "genre" in item:
        fields.append(("type", protected(item["genre"]) if bibtex else item["genre"]))
    if "publisher" in item:
        fields.append(("institution", item["publisher"]))
    fields.append(("year" if bibtex else "date", str(year)))
    body = ",\n".join(f"  {name} = {{{value}}}" for name, value in fields)
    return f"@{kind}{{{item['id']},\n{body}\n}}\n"


class Handler(BaseHTTPRequestHandler):
    library: ClassVar[dict] = {}
    state: ClassVar[Path] = Path()

    def log_message(self, format: str, *args: object) -> None:
        with (self.state / "requests").open("a") as log:
            log.write(f"{self.command} {self.path}\n")

    def override(self, name: str) -> str | None:
        path = self.state / name
        return path.read_text() if path.exists() else None

    def answer(self, status: int, body: str, kind: str = "text/plain") -> None:
        data = body.encode()
        self.send_response(status)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def rpc_error(self, code: int, message: str) -> None:
        error = {
            "jsonrpc": "2.0",
            "error": {"code": code, "message": message},
            "id": None,
        }
        self.answer(200, json.dumps(error), "application/json")

    def do_GET(self) -> None:
        parts = urlsplit(self.path)
        if parts.path == "/better-bibtex/cayw" and parts.query == "probe=probe":
            probe = self.override("probe")
            self.answer(200, "ready" if probe is None else probe)
        elif parts.path == "/better-bibtex/json-rpc":
            self.json_rpc(unquote(parts.query))
        elif parts.path == "/better-bibtex/collection":
            self.collection(unquote(parts.query))
        else:
            self.answer(404, "No endpoint found")

    def json_rpc(self, text: str) -> None:
        status = self.override("json-rpc-status")
        if status is not None:
            self.answer(int(status), "")
            return
        body = self.override("json-rpc-body")
        if body is not None:
            self.answer(200, body, "application/json")
            return
        try:
            request = json.loads(text)
        except json.JSONDecodeError as err:
            self.rpc_error(-32700, f"Parse error: {err}")
            return
        if request.get("method") != "item.pandoc_filter":
            self.rpc_error(-32601, f"Method not found: {request.get('method')}")
            return
        params = request.get("params") or {}
        style = params.get("style") or "apa"
        if "/" not in style:
            style = f"http://www.zotero.org/styles/{style}"
        kind = self.library["styles"].get(style)
        if kind is None:
            self.rpc_error(-32603, f"Error: CSL style {json.dumps(style)} not found")
            return
        if self.override("custom-author") == "empty":
            kind = ""
        items, errors = {}, {}
        for key in params.get("citekeys") or []:
            found = [i for i in self.library["items"] if i["id"] == key]
            if len(found) == 1:
                item = json.loads(json.dumps(found[0]))
                item["citation-key"] = key
                item["custom"]["author"] = cited_author(item, kind)
                items[key] = item
            else:
                errors[key] = len(found)
        result = {
            "jsonrpc": "2.0",
            "result": {"errors": errors, "items": items},
            "id": None,
        }
        self.answer(200, json.dumps(result), "application/json")

    def collection(self, query: str) -> None:
        path, _, flavour = query.removeprefix("/1/").rpartition(".")
        keys = self.library["collections"].get(path)
        if keys is None or flavour not in ("bibtex", "biblatex"):
            self.answer(404, f"Could not export bibliography: path '{path}' not found")
            return
        items = [i for i in self.library["items"] if i["id"] in keys]
        self.answer(200, "".join(export(i, flavour) for i in items))


def main() -> None:
    parser = argparse.ArgumentParser(description="Answer as Better BibTeX does.")
    parser.add_argument("--library", type=Path, required=True)
    parser.add_argument("--state", type=Path, required=True)
    args = parser.parse_args()

    Handler.library = json.loads(args.library.read_text())
    Handler.state = args.state
    try:
        server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    except OSError as err:
        sys.stderr.write(f"cannot listen on 127.0.0.1: {err}\n")
        sys.exit(2)
    # Written aside and renamed, so a reader never sees half a number.
    (args.state / "port.part").write_text(str(server.server_address[1]))
    (args.state / "port.part").rename(args.state / "port")
    server.serve_forever()


if __name__ == "__main__":
    main()
