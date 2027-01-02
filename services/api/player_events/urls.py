"""Player event routes (#687)."""

from __future__ import annotations

from django.urls import path

from .views import EventReadView

urlpatterns = [
    path("read/", EventReadView.as_view(), name="events-read"),
]
