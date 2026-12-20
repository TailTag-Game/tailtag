"""Fursuit-specific boundary for established human-name and bio normalization."""

from __future__ import annotations

import re
import unicodedata
from typing import Final

from profiles.normalization import ProfileValueError, normalize_display_name

FURSUIT_BIO_MAX_LENGTH: Final = 300
_EXCESS_NEWLINES = re.compile(r"\n{3,}")


class FursuitNameError(ValueError):
    """A safe fursuit-name validation failure."""

    def __init__(self, code: str, safe_message: str) -> None:
        super().__init__(safe_message)
        self.code = code
        self.safe_message = safe_message


class FursuitBioError(ValueError):
    """A safe fursuit-bio validation failure."""

    def __init__(self, code: str, safe_message: str) -> None:
        super().__init__(safe_message)
        self.code = code
        self.safe_message = safe_message


def normalize_fursuit_name(value: str) -> str:
    """Return a normalized fursuit name or a fursuit-named safe failure."""
    try:
        return normalize_display_name(value)
    except ProfileValueError as error:
        safe_messages = {
            "invalid": "Enter a single-line name.",
            "invalid_length": "Enter a name of 1–50 characters.",
        }
        raise FursuitNameError(error.code, safe_messages[error.code]) from None


def normalize_fursuit_bio(value: str) -> str:
    """Return a normalized plain-text fursuit bio or a safe failure."""
    normalized = unicodedata.normalize("NFC", value)
    normalized = normalized.replace("\r\n", "\n").replace("\r", "\n")
    for char in normalized:
        category = unicodedata.category(char)
        if category in {"Zl", "Zp"} or (category == "Cc" and char != "\n"):
            raise FursuitBioError("invalid", "Enter plain text for the bio.")
    collapsed = _EXCESS_NEWLINES.sub("\n\n", normalized.strip())
    if len(collapsed) > FURSUIT_BIO_MAX_LENGTH:
        raise FursuitBioError(
            "invalid_length",
            f"Enter a bio of at most {FURSUIT_BIO_MAX_LENGTH} characters.",
        )
    return collapsed
