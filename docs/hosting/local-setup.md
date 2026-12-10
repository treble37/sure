# Interactive local Docker setup

Run the setup assistant from this checkout:

```sh
ruby bin/self-host-setup
```

This is a standalone Ruby script; it does not load Rails or require Bundler,
PostgreSQL, Redis, or the application's Ruby version on the host. Ruby 3.2 or
newer is sufficient. On Ubuntu, `sudo apt install ruby` installs the host runtime.
If a version manager refuses to run Ruby because the checkout requests a different
version, use `/usr/bin/ruby bin/self-host-setup` after installing Ubuntu's Ruby.

To start the installation, Docker Engine must be running and accessible to your
user, with the Docker Compose v2 plugin installed. Check with `docker info` and
`docker compose version`. Follow [Docker's Ubuntu instructions](https://docs.docker.com/engine/install/ubuntu/)
if needed. The assistant does not install Docker or change system permissions.

## What the assistant asks

- Installation directory (default: `~/docker-apps/sure`). Choose a new or empty
  directory, preferably outside the source checkout. Existing installations are
  refused; the assistant is not an upgrade or restore tool.
- Local port (default: `3000`; unprivileged ports `1024` through `65535`). If the
  port is busy, rerun and choose another.
- Sure image tag (default: `latest`). This runs the published image, not changes
  in your local source checkout. `latest` is a moving channel; choose a published
  release tag to pin a version. The documented `stable` channel may not exist in
  the registry yet.
- Daily backups (default: enabled): 02:00 UTC, keeping seven days of scheduled
  backups. Manual backups are retained until you remove them.
- Whether to create the reviewed configuration, then whether to pull images and
  start Docker (startup defaults to **no**).

The assistant generates a unique Compose project name, database password,
`SECRET_KEY_BASE`, and all three Active Record encryption keys. It writes a
private `.env`, a localhost-only `compose.yml`, and `bin/db-version-check.sh`.
Secrets are not printed. Keep the generated `.env` with your backups and do not
regenerate its keys once you have data. API providers can be configured in Sure
after onboarding. Additional environment settings only reach containers if the
Compose file passes them through; see the [Docker guide](docker.md).

When you choose startup, the assistant checks the chosen image manifest,
validates Compose, pulls images, starts
services, and displays their status. The web container prepares the database
automatically. Open `http://localhost:<your-port>` once the web service is healthy
and create your account. On failure, configuration is kept for troubleshooting;
startup can leave some services running. Inspect `docker compose ps` and logs
from the installation directory before retrying.

If an earlier setup fails with `ghcr.io/we-promise/sure:stable` and `manifest unknown`,
keep the generated installation directory. Edit its `.env` and change only
`SURE_IMAGE_TAG=stable` to `SURE_IMAGE_TAG=latest` (or a verified published release
tag). Then run `docker compose pull` and `docker compose up -d` from that directory.
The other images marked `Interrupted` were cancelled when the Sure pull failed;
they do not need a separate fix. Do not rerun setup into a new directory or
regenerate the existing encryption keys to recover from a failed pull.

## Where your data lives

The installation directory contains configuration and, after backups run, a
`backups/` directory. PostgreSQL data, uploaded files, and Redis state live in
Docker-managed named volumes, **not inside the chosen installation directory**.
The unique project name keeps those volumes separate from other installations.
Copying only this directory does not transfer a live installation's latest data.

From the installation directory:

```sh
docker compose up -d                       # Start or resume
docker compose ps                         # Inspect status
docker compose logs --tail=100 web worker db
docker compose run --rm backup create      # Take a full backup now
docker compose run --rm backup list        # List full backups
docker compose stop                       # Stop without deleting data
```

Run these commands from a shell without exported Sure configuration variables:
shell variables take precedence over `.env`. The assistant clears matching
variables for its own Compose commands so it uses the generated configuration.

Do not use `docker compose down -v` unless you intend to delete the database and
uploaded files. Backups contain credentials; store an encrypted copy on another
device. See [backups, upgrades and restores](docker.md#backups-upgrades-and-rollbacks)
before upgrading, transferring, or restoring an installation. Run only one copy
with your real provider connections active at a time.

The app is initially accessible only from this desktop. To access the same
instance from a Mac, configure private HTTPS access separately, for example
[Tailscale Serve](https://tailscale.com/docs/solutions/host-private-server-docker),
and follow the Docker guide's HTTPS and host/origin configuration instructions.
Keep the desktop awake for remote access and scheduled jobs.

## Testing the assistant

```sh
ruby test/bin/self_host_setup_test.rb
```

These standalone Minitest tests use temporary directories and do not start Sure,
load Rails, or access a database.
