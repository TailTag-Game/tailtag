"""Application configuration for player events."""

from django.apps import AppConfig


class PlayerEventsConfig(AppConfig):
    default_auto_field = "django.db.models.BigAutoField"
    name = "player_events"
    verbose_name = "Player events"
