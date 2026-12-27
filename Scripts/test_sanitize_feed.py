#!/usr/bin/env python3
"""Tests for sanitize_feed.py. Standard library only.

Run: python3 -I -m unittest discover -s Scripts -p 'test_*.py'
"""
from __future__ import annotations

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import sanitize_feed  # noqa: E402


def feed_with(block_overrides: dict) -> dict:
    block = {
        "row": 1, "start": "2026-11-20T09:00:00-05:00", "end": "2026-11-20T10:00:00-05:00",
        "task": "Secret call", "priority": "P1 secret project", "done_test": "secret test",
        "tips": ["secret tip"], "actual_end": "secret", "status": "planned", "status_raw": "planned",
        "kind": "work", "time_uncertain": False,
    }
    block.update(block_overrides)
    return {
        "version": 1, "generated_at": "x", "today": "2026-11-20", "source_commit": "abcdef1",
        "plans": [{"date": "2026-11-20", "p1": "Secret", "p2": None, "window": "9am-5pm secret",
                  "note_path": "Plans/secret.md", "parking_lot_count": 0, "non_negotiables": [],
                  "blocks": [block]}],
        "warnings": [],
    }


class PrivateField(unittest.TestCase):
    def test_private_true_is_kept_and_text_still_replaced(self):
        block = sanitize_feed.sanitize(feed_with({"private": True}))["plans"][0]["blocks"][0]
        self.assertIs(block["private"], True)
        self.assertEqual(block["task"], "Task 1")
        self.assertEqual(block["done_test"], "Done test 1")
        self.assertEqual(block["tips"], ["Tip 1.1"])
        self.assertNotIn("secret", repr(block).lower())

    def test_private_false_is_kept(self):
        block = sanitize_feed.sanitize(feed_with({"private": False}))["plans"][0]["blocks"][0]
        self.assertIs(block["private"], False)

    def test_a_feed_without_private_still_sanitizes(self):
        block = sanitize_feed.sanitize(feed_with({}))["plans"][0]["blocks"][0]
        self.assertNotIn("private", block)

    def test_a_non_bool_private_stops_the_script(self):
        with self.assertRaises(SystemExit):
            sanitize_feed.sanitize(feed_with({"private": "secret text"}))

    def test_an_unknown_field_still_stops_the_script(self):
        with self.assertRaises(SystemExit):
            sanitize_feed.sanitize(feed_with({"notes": "secret"}))


class Deadlines(unittest.TestCase):
    def test_deadline_text_replaced_dates_and_priorities_kept(self):
        feed = feed_with({})
        feed["deadlines"] = [
            {"due": "2026-11-19", "text": "secret form", "priority": "high"},
            {"due": "2026-12-09", "text": "secret payment", "priority": "low"},
        ]
        self.assertEqual(sanitize_feed.sanitize(feed)["deadlines"], [
            {"due": "2026-11-19", "text": "Deadline 1", "priority": "high"},
            {"due": "2026-12-09", "text": "Deadline 2", "priority": "low"},
        ])

    def test_feed_without_deadlines_unchanged_behaviour(self):
        out = sanitize_feed.sanitize(feed_with({}))
        self.assertEqual(set(out), {"version", "generated_at", "today", "source_commit", "plans", "warnings"})
        self.assertEqual(out["generated_at"], "2026-11-20T06:00:00-05:00")
        self.assertEqual(out["plans"][0]["blocks"][0]["task"], "Task 1")

    def test_an_unknown_deadline_field_stops_the_script(self):
        feed = feed_with({})
        feed["deadlines"] = [{"due": "2026-11-20", "text": "secret", "priority": "med", "note": "secret"}]
        with self.assertRaises(SystemExit):
            sanitize_feed.sanitize(feed)

    def test_free_text_in_a_deadline_date_or_priority_stops_the_script(self):
        for field in ("due", "priority"):
            feed = feed_with({})
            deadline = {"due": "2026-11-20", "text": "secret", "priority": "med"}
            deadline[field] = "secret"
            feed["deadlines"] = [deadline]
            with self.subTest(field=field), self.assertRaises(SystemExit):
                sanitize_feed.sanitize(feed)


if __name__ == "__main__":
    unittest.main()
