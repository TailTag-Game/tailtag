"""Optional Sign in with Apple key material for token revocation (#561)."""

from __future__ import annotations

import re
from collections.abc import Mapping
from typing import Final, NoReturn

from cryptography.exceptions import UnsupportedAlgorithm
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric.ec import (
    SECP256R1,
    EllipticCurvePrivateKey,
)
from django.core.exceptions import ImproperlyConfigured

from accounts.apple_tokens import AppleSignInConfiguration

_PRIVATE_KEY_VARIABLE: Final = "APPLE_SIGN_IN_PRIVATE_KEY"
_KEY_ID_VARIABLE: Final = "APPLE_SIGN_IN_KEY_ID"
_TEAM_ID_VARIABLE: Final = "APPLE_SIGN_IN_TEAM_ID"
_VARIABLES: Final = (_PRIVATE_KEY_VARIABLE, _KEY_ID_VARIABLE, _TEAM_ID_VARIABLE)
_IDENTIFIER: Final = re.compile(r"[A-Z0-9]{10}")


def load_apple_sign_in_configuration(
    environment: Mapping[str, str],
) -> AppleSignInConfiguration | None:
    """Load the complete Apple key material, or None when none of it is set.

    Without it, only the revocation is unavailable. Account deletion still works.
    An empty value counts as not set, because a host can store a blank one. A
    partial or malformed set stops startup, so a typing error cannot hide.
    """
    if not any(environment.get(name) for name in _VARIABLES):
        return None
    for name in _VARIABLES:
        if not environment.get(name):
            _invalid_variable(name)
    for name in (_KEY_ID_VARIABLE, _TEAM_ID_VARIABLE):
        if _IDENTIFIER.fullmatch(environment[name]) is None:
            _invalid_variable(name)
    private_key = environment[_PRIVATE_KEY_VARIABLE]
    _validate_private_key(private_key)
    return AppleSignInConfiguration(
        private_key=private_key,
        key_id=environment[_KEY_ID_VARIABLE],
        team_id=environment[_TEAM_ID_VARIABLE],
    )


def _validate_private_key(value: str) -> None:
    try:
        key = serialization.load_pem_private_key(value.encode("utf-8"), password=None)
    except (TypeError, UnsupportedAlgorithm, ValueError):
        _invalid_variable(_PRIVATE_KEY_VARIABLE)
    if not isinstance(key, EllipticCurvePrivateKey) or not isinstance(
        key.curve, SECP256R1
    ):
        _invalid_variable(_PRIVATE_KEY_VARIABLE)


def _invalid_variable(name: str) -> NoReturn:
    # ``from None``: a parser error must not follow the variable name.
    raise ImproperlyConfigured(f"Invalid environment variable: {name}") from None
