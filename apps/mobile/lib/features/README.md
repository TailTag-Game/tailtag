# Features

Product features own their Views and ViewModels. ADR 0006 also gives them their
Repositories and Services. For the #475 milestone, shared data repositories stay
in `lib/core/`. Profile data lives in `lib/core/session/`, and convention data
lives in `lib/core/conventions/`. The import guard keeps that folder free of
Flutter, except its `*_providers.dart` files.

A feature may depend on approved shared/core boundaries but must not import a
sibling feature. The app layer (`lib/app/`) composes features and wires their
navigation through callbacks, so a feature never imports `lib/app/`.

| Feature | Owns |
| --- | --- |
| `account_access` | Email, Google, and Apple account access screens, the Google and Apple buttons, and the in-memory access flow (#477, #478, #479) |
| `onboarding` | The handle and display name form, its save, and read-first recovery (#481) |
| `conventions` | The home, with or without a convention, the convention picker, participation writes, and read-first recovery (#482) |
| `avatar` | The onboarding avatar control, the avatar screen, and their uploads and removal (#560). The app layer places the control in the onboarding form. |
| `profile` | The post-onboarding Edit profile screen for changing handle and display name (#570). |
| `terms` | The blocking terms of use acceptance screen for onboarded players, and its accept request (#567). |
