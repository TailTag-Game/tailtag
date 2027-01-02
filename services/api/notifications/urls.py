"""Notification routes (#688)."""

from __future__ import annotations

from django.urls import path

from .views import NotificationSettingsView, PhoneRegisterView, PhoneRemoveView

urlpatterns = [
    path("phones/", PhoneRegisterView.as_view(), name="notification-phones"),
    path(
        "phones/remove/",
        PhoneRemoveView.as_view(),
        name="notification-phones-remove",
    ),
    path("settings/", NotificationSettingsView.as_view(), name="notification-settings"),
]
