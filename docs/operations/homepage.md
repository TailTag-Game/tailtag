# Public homepage

This runbook covers the static TailTag homepage at `https://tailtag.app`
([#579](https://github.com/TailTag-Game/tailtag/issues/579)). The site gives
stores, sign-in screens, and visitors a public TailTag page with no cookies, no
scripts, and no player data.

## Source files

All homepage files live in `apps/site/` with no build step and no external
assets.

| File | Purpose |
| --- | --- |
| `apps/site/index.html` | Public homepage with the TailTag name, short description, placeholder logo, privacy link, account deletion link, and contact email |
| `apps/site/logo.svg` | Placeholder purple paw-tag glyph from `#568` using `docs/design/tokens.json` colors until `#432` replaces it |
| `apps/site/t/index.html` | Static page for regular phone camera scans of `https://tailtag.app/t#<token>`. It directs visitors to scan inside the TailTag app and never reads the URL fragment. |

The pages do not use `<script>`, `<form>`, `<iframe>`, cookies, or remote fonts.

## Hosting and deployment

A standalone Render Static Site in the `tailtag` Render workspace serves
`apps/site/` over HTTPS. A static site is a Render service that serves files
directly from its content delivery network with no backend process.

| Setting | Value |
| --- | --- |
| Repository and branch | `TailTag-Game/tailtag`, branch `main` |
| Build command | Empty (no build step) |
| Publish directory | `apps/site` |
| Build filter (include) | `apps/site/**` |
| Primary custom domain | `tailtag.app` |
| Redirect custom domain | `www.tailtag.app` (301 redirect to `https://tailtag.app`) |

When a pull request changes `apps/site/**` and merges to `main`, Render deploys
the static site. Push triggers for the API, mobile, and Windows workflows
exclude `apps/site/**`, so homepage-only merges do not run backend deploys or
mobile builds. Pull requests touching only `apps/site/**` still report the
required `API foundation checks` and `Mobile validation` status checks while
skipping the backend test suite and mobile build jobs.

The static site stays outside `render.yaml` until `#547` runs its controlled
Staging promotion cycle. Keeping it standalone prevents a Blueprint sync from
deploying `main` to Staging early.

## DNS configuration

Porkbun hosts the DNS records for `tailtag.app`:

- Apex `ALIAS` record: `tailtag.app` points to `<static-site>.onrender.com`. An
  `ALIAS` record maps the root domain name to another hostname.
- Subdomain `CNAME` record: `www.tailtag.app` points to
  `<static-site>.onrender.com`.
- No `AAAA` record on `@` or `www`, and no `*.tailtag.app` wildcard parking
  record.

Render manages TLS certificates for `tailtag.app` and `www.tailtag.app` and
handles the 301 redirect from `www.tailtag.app` to `tailtag.app`.

## Privacy and account deletion link handoff

The homepage does not host its own copy of the privacy policy or account
deletion instructions. Those pages stay on the Django API hosts
(`services/api/accounts/templates/accounts/`).

While Staging still runs commit `150fbe5`, `apps/site/index.html` and
`apps/site/t/index.html` link to `https://dev.tailtag.app/privacy/` and
`https://dev.tailtag.app/account-deletion/`. After `#547` promotes Staging past
`150fbe5` and makes sure that both Staging pages return HTTP 200, `#547` updates
those links in `apps/site/` to `https://staging.tailtag.app/privacy/` and
`https://staging.tailtag.app/account-deletion/`.

## Change authority

| Surface | Who can change it | How changes apply |
| --- | --- | --- |
| Source files in `apps/site/` | Repository maintainers | Pull request to `main` following `CONTRIBUTING.md` |
| Render Static Site settings and custom domains | TailTag Render workspace owner | Render dashboard |
| `tailtag.app` DNS records | `tailtag.app` Porkbun account owner | Porkbun DNS management |

After a deploy or DNS change, make sure that `https://tailtag.app` returns HTTP
200 with no `Set-Cookie` header, `https://www.tailtag.app` returns HTTP 301 to
`https://tailtag.app`, `https://tailtag.app/t` returns HTTP 200, and every link
on the page returns HTTP 200.
