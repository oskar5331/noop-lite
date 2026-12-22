#!/usr/bin/env python3
"""Fails a pull request that does not link its retro (run by .github/workflows/retro.yml).

The PR description needs one line per retro:
    Retro: https://github.com/<owner>/<repo>/issues/<N>#issuecomment-<id>
or, when no retro makes sense (docs, CI or tooling only):
    Retro: none - reason: <why>
A linked comment must start with `## Retro` and have a filled-in Headline and Next action.
"""
import json
import os
import re
import sys
import urllib.error
import urllib.request

# Shorter than this is "n/a" or "docs", which doesn't tell the reader why the retro was skipped.
MIN_REASON_CHARS = 10
API_TIMEOUT_SECONDS = 30

HTML_COMMENT = re.compile(r"<!--.*?-->", re.S)
RETRO_LINE = re.compile(r"^[ \t]*(?:[-*][ \t]+)?\**Retro:?\**:?[ \t]+(.*)$", re.I | re.M)
NO_RETRO = re.compile(r"^none\b\W*reason:\s*(.*)$", re.I)
COMMENT_LINK = re.compile(r"https://github\.com/([\w.-]+/[\w.-]+)/(?:issues|pull)/(\d+)#issuecomment-(\d+)")
RETRO_HEADING = re.compile(r"\s*## Retro\b")
REQUIRED_FIELDS = ("Headline", "Next action")


def field_text(comment, name):
    """Text after `Headline:` (plain, bold, a list item, or with the text on the next line)."""
    match = re.search(rf"^[ \t]*(?:[-*#]+[ \t]+)?\**{name}\**[:.]\**\s*(.*)$", comment, re.I | re.M)
    text = match.group(1).strip() if match else ""
    is_placeholder = text.startswith("<") and text.endswith(">")
    is_next_field = any(re.match(rf"\W*{other}\b", text, re.I) for other in REQUIRED_FIELDS)
    return "" if is_placeholder or is_next_field else text


def comment_problems(comment):
    """What is missing from a linked retro comment; empty when it is complete."""
    if not RETRO_HEADING.match(comment):
        return ["does not start with `## Retro`"]
    return [f"has no filled-in `{name}`" for name in REQUIRED_FIELDS if not field_text(comment, name)]


def pr_problems(body, repo, fetch_comment):
    """`fetch_comment(comment_id)` returns (issue number, comment text), or None if it doesn't exist."""
    values = [v.strip() for v in RETRO_LINE.findall(HTML_COMMENT.sub("", body or ""))]
    if not values:
        return ["the description has no `Retro:` line"]
    problems = []
    for value in values:
        no_retro = NO_RETRO.match(value)
        if no_retro:
            reason = no_retro.group(1).strip()
            if len(reason) < MIN_REASON_CHARS or reason.startswith("<"):
                problems.append("`Retro: none` needs a real reason")
            continue
        links = COMMENT_LINK.findall(value)
        if not links:
            problems.append(f"`Retro: {value}` is neither a link to a retro comment nor `none - reason: ...`")
        for link_repo, issue, comment_id in links:
            name = f"comment {comment_id} on #{issue}"
            if link_repo.lower() != repo.lower():
                problems.append(f"{name} is in another repository")
                continue
            found = fetch_comment(comment_id)
            if found is None or found[0] != int(issue):
                problems.append(f"{name} does not exist")
                continue
            problems += [f"{name} {problem}" for problem in comment_problems(found[1])]
    return problems


def github_fetcher(repo, token):
    def fetch(comment_id):
        request = urllib.request.Request(
            f"https://api.github.com/repos/{repo}/issues/comments/{comment_id}",
            headers={"Authorization": f"Bearer {token}", "Accept": "application/vnd.github+json"},
        )
        try:
            with urllib.request.urlopen(request, timeout=API_TIMEOUT_SECONDS) as response:
                comment = json.load(response)
        except urllib.error.HTTPError as error:
            if error.code == 404:
                return None
            raise  # anything else is an outage or a permission problem, not a missing retro
        return int(comment["issue_url"].rsplit("/", 1)[1]), comment["body"] or ""

    return fetch


def main():
    with open(os.environ["GITHUB_EVENT_PATH"], encoding="utf-8") as event_file:
        pull_request = json.load(event_file)["pull_request"]
    repo = os.environ["GITHUB_REPOSITORY"]
    problems = pr_problems(pull_request["body"], repo, github_fetcher(repo, os.environ["GITHUB_TOKEN"]))
    for problem in problems:
        print(f"::error title=Retro::{problem}")
    if problems:
        print("Post the retro on the feature's issue, then add its link to the PR description as\n"
              "  Retro: https://github.com/<owner>/<repo>/issues/<N>#issuecomment-<id>\n"
              "or `Retro: none - reason: <why>` for docs, CI or tooling only. After fixing only the\n"
              "comment, re-run this check: editing a comment does not start it.")
        return 1
    print("Retro linked.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
