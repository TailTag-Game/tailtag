"""The public privacy policy page (#562)."""

from __future__ import annotations

import re
from html.parser import HTMLParser

import pytest
from django.test import Client

PRIVACY_PATH = "/privacy/"
DELETION_PATH = "/account-deletion/"

pytestmark = pytest.mark.django_db


def test_the_policy_is_public_static_html_with_no_cookie() -> None:
    response = Client().get(PRIVACY_PATH)

    assert response.status_code == 200
    assert response["Content-Type"].startswith("text/html")
    assert not response.cookies
    page = response.content.decode()
    for active_content in ("<script", "<form", "<iframe"):
        assert active_content not in page


@pytest.mark.parametrize(
    "statement",
    [
        # Who runs TailTag, and how to reach them (AC2).
        "a community project run by Finn the Panther",
        'href="mailto:finn@finnthepanther.com"',
        # The deletion page link (AC11).
        f'href="{DELETION_PATH}"',
        # What goes at once, and what can take longer (#559 AC35).
        (
            "TailTag deletes your game data at once. Your sign-in account and "
            "photos can take about a day longer."
        ),
        # What a suit owner sees about catches (#647 AC14).
        "A suit owner sees how often players caught the suit, with no names.",
        # The phones and the settings, and how long they stay (#688 AC20).
        "If you turn on notifications: an installation ID for each of your phones",
        "until about 60 days after you last open the app",
        "If you turn on notifications: which notifications you want",
        # What the notification worker stores (#689 AC33b).
        "whether and when we tried to send you a notification about it",
    ],
)
def test_the_policy_holds_each_required_statement(statement: str) -> None:
    page = Client().get(PRIVACY_PATH).content.decode()

    assert statement in page


def test_the_policy_shows_a_last_updated_date() -> None:
    page = Client().get(PRIVACY_PATH).content.decode()

    assert re.search(r"Last updated: \d{2}-\d{2}-\d{4}", page)


class _TableLabels(HTMLParser):
    """Collect the column headers and the data-label of each body cell."""

    def __init__(self) -> None:
        super().__init__()
        self.headers: list[str] = []
        self.rows: list[list[str | None]] = []
        self._in_header = False
        self._in_body = False

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        if tag == "th":
            self._in_header = True
            self.headers.append("")
        elif tag == "tbody":
            self._in_body = True
        elif tag == "tr" and self._in_body:
            self.rows.append([])
        elif tag == "td" and self._in_body:
            self.rows[-1].append(dict(attrs).get("data-label"))

    def handle_endtag(self, tag: str) -> None:
        if tag == "th":
            self._in_header = False
        elif tag == "tbody":
            self._in_body = False

    def handle_data(self, data: str) -> None:
        if self._in_header:
            self.headers[-1] += data


def test_each_table_cell_carries_its_column_label_for_narrow_screens() -> None:
    """On a phone each row stacks and shows its labels (#584)."""
    parser = _TableLabels()
    parser.feed(Client().get(PRIVACY_PATH).content.decode())

    assert len(parser.headers) == 4
    assert parser.rows
    for row in parser.rows:
        assert row == parser.headers


def test_the_deletion_page_links_to_the_policy() -> None:
    page = Client().get(DELETION_PATH).content.decode()

    assert f'href="{PRIVACY_PATH}"' in page


def test_the_deletion_page_names_the_phones_and_the_settings() -> None:
    """#688 AC20."""
    page = Client().get(DELETION_PATH).content.decode()

    assert "The phones that you registered for notifications" in page
    assert "your notification settings" in page
