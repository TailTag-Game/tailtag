"""The public privacy policy page (#562)."""

from __future__ import annotations

import re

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
    ],
)
def test_the_policy_holds_each_required_statement(statement: str) -> None:
    page = Client().get(PRIVACY_PATH).content.decode()

    assert statement in page


def test_the_policy_shows_a_last_updated_date() -> None:
    page = Client().get(PRIVACY_PATH).content.decode()

    assert re.search(r"Last updated: \d{2}-\d{2}-\d{4}", page)


def test_the_deletion_page_links_to_the_policy() -> None:
    page = Client().get(DELETION_PATH).content.decode()

    assert f'href="{PRIVACY_PATH}"' in page
