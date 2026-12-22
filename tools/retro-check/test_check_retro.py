import unittest

from check_retro import comment_problems, pr_problems

REPO = "owner/app"
LINK = f"https://github.com/{REPO}/issues/7#issuecomment-42"
GOOD = "## Retro — alarms\n\nHeadline: It worked.\nNext action: Compare screenshots.\n"


def check(body, comment=GOOD, issue=7):
    return pr_problems(body, REPO, lambda _id: None if comment is None else (issue, comment))


class PullRequestTests(unittest.TestCase):
    def test_linked_complete_retro_passes(self):
        for line in (f"Retro: {LINK}", f"- Retro: {LINK}", f"**Retro:** {LINK}", f"Retro: [retro]({LINK})\r"):
            self.assertEqual(check(f"What changed\n\n{line}\n\nmore"), [], line)

    def test_missing_line_fails(self):
        for body in (None, "", "Nothing here", f"see {LINK}", "Retro:\n\nmore text", f"<!-- Retro: {LINK} -->"):
            self.assertEqual(len(check(body)), 1, body)

    def test_none_needs_a_reason(self):
        self.assertEqual(check("Retro: none - reason: docs only, no app change"), [])
        self.assertEqual(check("Retro: none — reason: docs only, no app change"), [])
        for line in ("Retro: none", "Retro: none - reason:", "Retro: none - reason: n/a", "Retro: none - reason: <why it is skipped>"):
            self.assertEqual(len(check(line)), 1, line)

    def test_link_must_exist_on_that_issue_in_this_repo(self):
        self.assertIn("does not exist", check(f"Retro: {LINK}", comment=None)[0])
        self.assertIn("does not exist", check(f"Retro: {LINK}", issue=8)[0])
        self.assertIn("another repository", check("Retro: https://github.com/x/y/issues/7#issuecomment-42")[0])

    def test_every_linked_retro_is_checked(self):
        comments = {"42": (7, GOOD), "43": (8, "## Retro\nHeadline: x")}
        body = f"Retro: {LINK}\nRetro: https://github.com/{REPO}/issues/8#issuecomment-43"
        self.assertEqual(len(pr_problems(body, REPO, comments.get)), 1)


class CommentTests(unittest.TestCase):
    def test_formats_used_so_far_pass(self):
        self.assertEqual(comment_problems("## Retro\n\n**Headline.** Clean run.\n\n**Next action.** Check in."), [])
        self.assertEqual(comment_problems("## Retro\nHeadline:\nClean run.\n\nNext action:\nCheck in."), [])

    def test_incomplete_comment_fails(self):
        self.assertEqual(len(comment_problems("Plan\nHeadline: a\nNext action: b")), 1)
        self.assertEqual(len(comment_problems("## Retro\nHeadline: a")), 1)
        self.assertEqual(len(comment_problems("## Retro\nHeadline:\nNext action: b")), 1)
        self.assertEqual(len(comment_problems("## Retro\nHeadline: <one-line takeaway>\nNext action: <one>")), 2)


if __name__ == "__main__":
    unittest.main()
