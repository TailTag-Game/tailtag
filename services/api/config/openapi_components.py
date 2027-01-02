"""Named OpenAPI components for the catch request operations (#505).

Inline schemas make the Dart generator emit one class per response position,
so the same shape appeared many times in the client. These components appear
once. The operations point at them with ``$ref``, and the
``add_catch_request_components`` hook in ``config.openapi`` adds them.

This module imports no Django models, so settings and hooks can import it.
"""

from __future__ import annotations

from typing import Final

_TIME: Final[dict[str, object]] = {"type": "string", "format": "date-time"}


def component_ref(name: str) -> dict[str, object]:
    """Return a ``$ref`` to the component *name*."""
    if name not in CATCH_REQUEST_COMPONENTS:
        message = f"Unknown OpenAPI component {name!r}."
        raise KeyError(message)
    return {"$ref": f"#/components/schemas/{name}"}


CATCH_APPROVAL_MODES: Final = ("manual", "automatic")
# Mirrors of reports.models values, because this module imports no models.
# tests/test_reports_api.py keeps them equal.
REPORT_TARGETS: Final = ("suit", "player")
REPORT_REASONS: Final = (
    "inappropriate_photo",
    "inappropriate_name",
    "inappropriate_bio",
    "harassment",
    "impersonation",
    "under_18",
    "other",
)
REPORT_NOTE_MAX_LENGTH: Final = 500
# A mirror of player_events.models.PlayerEventKind.
# tests/test_player_events.py keeps them equal.
PLAYER_EVENT_KINDS: Final = (
    "catch_requested",
    "catch_automatic",
    "catch_approved",
    "catch_declined",
    "session_ending",
)
# Mirrors of notifications.models and notifications.serializers.
# tests/test_notifications.py keeps them equal.
INSTALLATION_ID_LENGTH: Final = 64
CATCH_REQUEST_ALERTS: Final = ("balanced", "quiet", "off")
APPLE_CODE_MAX_LENGTH: Final = 1024
PLAYER_REQUEST_STATES: Final = (
    "pending",
    "approved",
    "declined",
    "withdrawn",
    "unavailable",
)
SUBMISSION_OUTCOMES: Final = (
    "pending",
    "approved",
    "already_pending",
    "already_caught",
)

_NOTIFICATION_SETTINGS: Final[dict[str, object]] = {
    "catch_requests": {"$ref": "#/components/schemas/CatchRequestAlerts"},
    "catch_results": {
        "type": "boolean",
        "description": "Alerts about approved catches of the caller.",
    },
    "session_reminders": {
        "type": "boolean",
        "description": "The alert before a catch session of the caller ends.",
    },
}

CATCH_REQUEST_COMPONENTS: Final[dict[str, dict[str, object]]] = {
    "CatchApprovalMode": {
        "type": "string",
        "enum": list(CATCH_APPROVAL_MODES),
        "description": "manual by default. A change applies only to new requests.",
    },
    "CatchRequestState": {
        "type": "string",
        "enum": list(PLAYER_REQUEST_STATES),
    },
    "CatchRequestOutcome": {
        "type": "string",
        "enum": list(SUBMISSION_OUTCOMES),
    },
    "FursuitSummary": {
        "type": "object",
        "additionalProperties": False,
        "description": (
            "available is false when the suit or its owner's profile is disabled. "
            "Then name and photo_url are null (#567). The owner always sees "
            "their own suit."
        ),
        "properties": {
            "id": {"type": "integer"},
            "tailtag_id": {"type": "string", "format": "uuid"},
            "available": {"type": "boolean"},
            "name": {"type": "string", "nullable": True},
            "photo_url": {"type": "string", "format": "uri", "nullable": True},
        },
        "required": ["id", "tailtag_id", "available", "name", "photo_url"],
    },
    "PlayerRequest": {
        "type": "object",
        "additionalProperties": False,
        "properties": {
            "id": {"type": "integer"},
            "fursuit": {"$ref": "#/components/schemas/FursuitSummary"},
            "convention_id": {"type": "integer"},
            "state": {"$ref": "#/components/schemas/CatchRequestState"},
            "requested_at": _TIME,
            "review_deadline_at": _TIME,
        },
        "required": [
            "id",
            "fursuit",
            "convention_id",
            "state",
            "requested_at",
            "review_deadline_at",
        ],
    },
    "PlayerRequestList": {
        "type": "object",
        "additionalProperties": False,
        "properties": {
            "results": {
                "type": "array",
                "items": {"$ref": "#/components/schemas/PlayerRequest"},
            }
        },
        "required": ["results"],
    },
    "RequestCatch": {
        "type": "object",
        "additionalProperties": False,
        "properties": {
            "id": {"type": "integer"},
            "caught_at": _TIME,
            "approved_at": _TIME,
            "convention_id": {"type": "integer"},
            "fursuit": {
                "type": "object",
                "additionalProperties": False,
                "properties": {
                    "tailtag_id": {"type": "string", "format": "uuid"},
                    "name": {"type": "string"},
                    "photo_url": {"type": "string", "format": "uri"},
                },
                "required": ["tailtag_id", "name", "photo_url"],
            },
        },
        "required": ["id", "caught_at", "approved_at", "convention_id", "fursuit"],
    },
    # ``nullable`` beside ``$ref`` makes the Dart generator emit a plain nullable
    # field. The ``allOf`` form made it wrap each value in an extra class.
    "CatchRequestSubmission": {
        "type": "object",
        "additionalProperties": False,
        "properties": {
            "outcome": {"$ref": "#/components/schemas/CatchRequestOutcome"},
            "request": {"$ref": "#/components/schemas/PlayerRequest", "nullable": True},
            "catch": {"$ref": "#/components/schemas/RequestCatch", "nullable": True},
        },
        "required": ["outcome", "request", "catch"],
    },
    "CatchRequestPayload": {
        "type": "object",
        "additionalProperties": False,
        "properties": {
            "payload": {
                "type": "string",
                "description": (
                    "The full scanned tag payload, https://tailtag.app/t#<token>."
                ),
            }
        },
        "required": ["payload"],
    },
    "CatchRequestError": {
        "type": "object",
        "additionalProperties": False,
        "properties": {"code": {"type": "string"}, "detail": {"type": "string"}},
        "required": ["code", "detail"],
    },
    "CatchRequestNotFound": {
        "type": "object",
        "additionalProperties": False,
        "description": (
            "catch_target_unavailable carries code and detail. While the gate is "
            "off, the generic not-found body carries detail only."
        ),
        "properties": {"code": {"type": "string"}, "detail": {"type": "string"}},
        "required": ["detail"],
    },
    "DetailError": {
        "type": "object",
        "additionalProperties": False,
        "properties": {"detail": {"type": "string"}},
        "required": ["detail"],
    },
    # #506: refusals, owner reads, and owner decisions.
    "CatchRequestRefusal": {
        "type": "object",
        "additionalProperties": False,
        "description": (
            "cooldown_active or rate_limited. The Retry-After header carries "
            "the same number of seconds."
        ),
        "properties": {
            "code": {"type": "string", "enum": ["cooldown_active", "rate_limited"]},
            "detail": {"type": "string"},
            "retry_after_seconds": {"type": "integer", "minimum": 1},
        },
        "required": ["code", "detail", "retry_after_seconds"],
    },
    "CatchRequestActionError": {
        "type": "object",
        "additionalProperties": False,
        "description": (
            "request_state_changed carries the current state. Other codes carry "
            "code and detail only."
        ),
        "properties": {
            "code": {"type": "string"},
            "detail": {"type": "string"},
            "state": {"$ref": "#/components/schemas/CatchRequestState"},
        },
        "required": ["code", "detail"],
    },
    "CatchRequestActionNotFound": {
        "type": "object",
        "additionalProperties": False,
        "description": (
            "request_not_found carries code and detail. While the gate is off, "
            "the generic not-found body carries detail only."
        ),
        "properties": {"code": {"type": "string"}, "detail": {"type": "string"}},
        "required": ["detail"],
    },
    "CatchRequestDecline": {
        "type": "object",
        "additionalProperties": False,
        "properties": {
            "block": {
                "type": "boolean",
                "description": "True also blocks the player for this suit here.",
            }
        },
        "required": ["block"],
    },
    "OwnerRequest": {
        "type": "object",
        "additionalProperties": False,
        "properties": {
            "id": {"type": "integer"},
            "fursuit": {"$ref": "#/components/schemas/FursuitSummary"},
            "convention_id": {"type": "integer"},
            "player": {
                "type": "object",
                "additionalProperties": False,
                "description": (
                    "available is false when the player's profile is disabled. "
                    "Then display_name and handle are null (#567)."
                ),
                "properties": {
                    "available": {"type": "boolean"},
                    "display_name": {"type": "string", "nullable": True},
                    "handle": {"type": "string", "nullable": True},
                },
                "required": ["available", "display_name", "handle"],
            },
            "state": {"$ref": "#/components/schemas/CatchRequestState"},
            "requested_at": _TIME,
            "undo_available_until": {**_TIME, "nullable": True},
            "prior_decline_count": {"type": "integer"},
            "player_blocked": {"type": "boolean"},
            "approval_paused": {"type": "boolean"},
            "review_deadline_at": _TIME,
        },
        "required": [
            "id",
            "fursuit",
            "convention_id",
            "player",
            "state",
            "requested_at",
            "undo_available_until",
            "prior_decline_count",
            "player_blocked",
            "approval_paused",
            "review_deadline_at",
        ],
    },
    "OwnerRequestList": {
        "type": "object",
        "additionalProperties": False,
        "properties": {
            "results": {
                "type": "array",
                "items": {"$ref": "#/components/schemas/OwnerRequest"},
            }
        },
        "required": ["results"],
    },
    "OwnerRequestSummary": {
        "type": "object",
        "additionalProperties": False,
        "properties": {
            "pending_count": {"type": "integer"},
            "fursuits": {
                "type": "array",
                "items": {
                    "type": "object",
                    "additionalProperties": False,
                    "properties": {
                        "fursuit_id": {"type": "integer"},
                        "pending_count": {"type": "integer"},
                    },
                    "required": ["fursuit_id", "pending_count"],
                },
            },
        },
        "required": ["pending_count", "fursuits"],
    },
    "OwnerApproval": {
        "type": "object",
        "additionalProperties": False,
        "properties": {
            "request": {"$ref": "#/components/schemas/OwnerRequest"},
            "catch": {"$ref": "#/components/schemas/RequestCatch"},
        },
        "required": ["request", "catch"],
    },
    # #647: how often players caught each suit of the owner.
    "FursuitStats": {
        "type": "object",
        "additionalProperties": False,
        "description": (
            "Numbers over all conventions. last_session_started_at is null when "
            "the suit never had a catch session."
        ),
        "properties": {
            "fursuit_id": {"type": "integer"},
            "catch_count": {"type": "integer", "minimum": 0},
            "session_count": {"type": "integer", "minimum": 0},
            "last_session_started_at": {**_TIME, "nullable": True},
        },
        "required": [
            "fursuit_id",
            "catch_count",
            "session_count",
            "last_session_started_at",
        ],
    },
    # #567: player reports.
    "ReportPayload": {
        "type": "object",
        "additionalProperties": False,
        "description": (
            "Exactly one source. A suit takes tag_payload, catch_request_id, or "
            "catch_id. A player takes catch_request_id."
        ),
        "properties": {
            "target": {"type": "string", "enum": list(REPORT_TARGETS)},
            "tag_payload": {"type": "string"},
            "catch_request_id": {"type": "integer", "minimum": 1},
            "catch_id": {"type": "integer", "minimum": 1},
            "reason": {"type": "string", "enum": list(REPORT_REASONS)},
            "note": {"type": "string", "maxLength": REPORT_NOTE_MAX_LENGTH},
        },
        "required": ["target", "reason"],
    },
    "ReportReceived": {
        "type": "object",
        "additionalProperties": False,
        "properties": {"status": {"type": "string", "enum": ["received"]}},
        "required": ["status"],
    },
    "ReportError": {
        "type": "object",
        "additionalProperties": False,
        "description": (
            "invalid_report, report_target_unavailable, or self_report_not_allowed."
        ),
        "properties": {
            "code": {
                "type": "string",
                "enum": [
                    "invalid_report",
                    "report_target_unavailable",
                    "self_report_not_allowed",
                ],
            },
            "detail": {"type": "string"},
        },
        "required": ["code", "detail"],
    },
    "ReportRefusal": {
        "type": "object",
        "additionalProperties": False,
        "description": (
            "rate_limited. The Retry-After header carries the same number of seconds."
        ),
        "properties": {
            "code": {"type": "string", "enum": ["rate_limited"]},
            "detail": {"type": "string"},
            "retry_after_seconds": {"type": "integer", "minimum": 1},
        },
        "required": ["code", "detail", "retry_after_seconds"],
    },
    # #687: read marks of player events.
    "EventReadPayload": {
        "type": "object",
        "additionalProperties": False,
        "properties": {"kind": {"type": "string", "enum": list(PLAYER_EVENT_KINDS)}},
        "required": ["kind"],
    },
    "EventReadError": {
        "type": "object",
        "additionalProperties": False,
        "properties": {
            "code": {"type": "string", "enum": ["invalid_request"]},
            "detail": {"type": "string"},
        },
        "required": ["code", "detail"],
    },
    # #688: phones and notification settings. No response has an installation ID.
    "PhonePayload": {
        "type": "object",
        "additionalProperties": False,
        "properties": {
            "installation_id": {
                "type": "string",
                "description": (
                    "The Firebase installation ID of this copy of the app. It is "
                    "private data. Never send a push token."
                ),
                "minLength": 1,
                "maxLength": INSTALLATION_ID_LENGTH,
                "pattern": "^[A-Za-z0-9_-]+$",
            }
        },
        "required": ["installation_id"],
    },
    "CatchRequestAlerts": {
        "type": "string",
        "enum": list(CATCH_REQUEST_ALERTS),
        "description": (
            "Every alert about the caller's suits: new requests and automatic "
            "catches. quiet sends them with no sound, and off sends none."
        ),
    },
    "NotificationSettings": {
        "type": "object",
        "additionalProperties": False,
        "properties": _NOTIFICATION_SETTINGS,
        "required": list(_NOTIFICATION_SETTINGS),
    },
    "NotificationSettingsChange": {
        "type": "object",
        "additionalProperties": False,
        "minProperties": 1,
        "properties": _NOTIFICATION_SETTINGS,
    },
    "NotificationError": {
        "type": "object",
        "additionalProperties": False,
        "properties": {
            "code": {"type": "string", "enum": ["invalid_request"]},
            "detail": {"type": "string"},
        },
        "required": ["code", "detail"],
    },
    # #561: Sign in with Apple revocation.
    "AppleRevocationPayload": {
        "type": "object",
        "properties": {
            "authorization_code": {
                "type": "string",
                "minLength": 1,
                "maxLength": APPLE_CODE_MAX_LENGTH,
            }
        },
        "required": ["authorization_code"],
    },
    "AppleRevocationError": {
        "type": "object",
        "additionalProperties": False,
        "description": (
            "apple_code_invalid, account_deletion_blocked, or "
            "apple_revocation_unavailable."
        ),
        "properties": {
            "code": {
                "type": "string",
                "enum": [
                    "apple_code_invalid",
                    "account_deletion_blocked",
                    "apple_revocation_unavailable",
                ],
            },
            "detail": {"type": "string"},
        },
        "required": ["code", "detail"],
    },
}
