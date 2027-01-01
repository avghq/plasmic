# Self-hosting Plasmic Studio (avghq fork)

Upstream documents only a dev-mode stack (`docker-compose.yml`, `pnpm dev`, 8 GB or more).
This directory builds a production-style image instead. Studio is AGPL-3.0: this fork is public.

- `Dockerfile` builds setup + canvas packages like upstream's dev image, then `rsbuild build`
  for the Studio frontend with the two public addresses baked in (Studio and canvas host).
- `serve-static.patch`: in production the backend does not serve files (upstream uses a CDN);
  `SERVE_STATIC=1` makes it serve `platform/wab/build` and fall back to `index.html`.
- `mail.patch`: `MAIL_TRANSPORT=log` (mail goes to the app log, links included) or `smtp`
  (`SMTP_HOST`, `SMTP_PORT`, `SMTP_SECURE`, `EMAIL_SMTP_USER`, `EMAIL_SMTP_PASSWORD`).
  Without either, production tries Plasmic's own SES host and sign-up fails.
- `entrypoint.sh`: all secrets from environment variables; creates the database role and
  database, runs migrations, starts the backend on :3004. No demo users are seeded.
- `docker-compose.panel.yml`: the compose for the Lumendei Deploy panel (Postgres 18 + app).
- `smoke.sh` and `smoke_api.py`: run by the workflow after every build (sign-up, email
  confirmation from the log, project creation). Not covered: opening a project in the editor.

Secrets: `PLASMIC_ENCRYPTION_KEY` and `PLASMIC_ENCRYPTION_KEY_V2` protect stored credentials;
losing them makes those unreadable, so keep a copy off the server.
Sign-up is open to anyone who can reach the site: put a login (Cloudflare Access) in front.
`DISABLE_BWRAP=1` is the default (no code-evaluation sandbox); use only with trusted users.
