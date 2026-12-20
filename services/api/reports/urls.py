"""Player report routes (#567)."""

from __future__ import annotations

from django.urls import path

from .views import ReportView

urlpatterns = [
    path("", ReportView.as_view(), name="reports"),
]
