#!/usr/bin/env python3
"""Correct the "What's new" text of a file that is already on CurseForge (no new release, only the text changes).

Usage: python3 tools/cf_changelog.py <curseforge file id> docs/changes/<ver>.md
Env:   CF_API_KEY (secret), CF_PROJECT_ID (repo variable). Run by .github/workflows/cf-changelog.yml.
API:   POST /api/projects/{id}/update-file, field "metadata" (CurseForge Upload API).
"""
import json
import os
import sys
import uuid

from cf_upload import request


def main():
    if len(sys.argv) != 3 or not sys.argv[1].isdigit():
        sys.exit(__doc__)
    with open(sys.argv[2], encoding="utf-8") as f:
        text = f.read().strip()
    if not text:
        sys.exit("empty changes file")
    meta = json.dumps({"fileID": int(sys.argv[1]), "changelog": text, "changelogType": "markdown"})
    b = uuid.uuid4().hex
    body = ('--%s\r\nContent-Disposition: form-data; name="metadata"\r\n\r\n%s\r\n--%s--\r\n' % (b, meta, b)).encode("utf-8")
    res = request("/projects/%s/update-file" % os.environ["CF_PROJECT_ID"], os.environ["CF_API_KEY"], body,
                  {"Content-Type": "multipart/form-data; boundary=" + b})
    print("changed the text of CurseForge file %s" % res.get("id"))


if __name__ == "__main__":
    main()
