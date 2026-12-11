# vlproject on a MacBook

A stopgap: host VivaLogic's OpenProject fork (`vlproject`) on a MacBook until
there is a reason to pay for cloud hosting. Everything runs in Docker: one
container from our fork's `all-in-one` image (web, background worker,
PostgreSQL, memcached and Caddy), plus an optional Cloudflare tunnel for
sharing.

| File | What it does |
|---|---|
| `docker-compose.yml` | Builds our fork and runs it; the tunnel starts only with `--profile share` |
| `.env.example` | Settings template; copy it to `.env` |
| `backup.sh` | Dumps the database and attachments into a OneDrive/SharePoint-synced folder |
| `install-backup.sh`, `com.vivalogic.vlproject-backup.plist` | Runs `backup.sh` every night at 02:30 |

## 1. Run it locally

You need Docker Desktop for Mac. In Settings → Resources, give it at least
**8 GB of memory**: the frontend build needs it. After the build, about
4 GB is enough to run it.

```bash
git clone https://github.com/VivaLogic-Inc/vlproject.git
cd vlproject
git switch vl/macbook-hosting        # or vl/main once this kit is merged
cd vl-hosting/macbook

cp .env.example .env
# Put a fresh secret in .env, once, and keep it:
sed -i '' "s/^OPENPROJECT_SECRET_KEY_BASE=.*/OPENPROJECT_SECRET_KEY_BASE=$(openssl rand -hex 64)/" .env

docker compose build                 # first build takes 30–60 minutes
docker compose up -d
docker compose logs -f openproject   # first start runs migrations and seeding for a few minutes
```

Open <http://localhost:8080> and sign in as `admin` / `admin`. OpenProject makes
you change that password immediately. Then, under Administration:

- **Authentication → Settings:** turn self-registration off. People are invited
  by an admin.
- **Emails and notifications:** set up SMTP later. Until then, invitations
  won't send email, so set an initial password for each user instead.

If the build fails on Apple Silicon, run `image: openproject/openproject:18` with
the `build:` block removed. That checks the rest of the setup on the
stock image, so you can tell a fork build problem from a setup problem.

## 2. Keep the Mac available

The site is down whenever the Mac sleeps, loses network or has Docker quit.

- Docker Desktop → Settings → General: **Start Docker Desktop when you sign in**.
  `restart: unless-stopped` then brings OpenProject back after a reboot.
- On power, don't sleep: `sudo pmset -c sleep 0 disksleep 0`. The display
  may still turn off. With the lid closed, the Mac stays awake only on power
  with an external display, or with a tool like Amphetamine.

## 3. Share with the team (Cloudflare Access + VivaLogic sign-in)

Not set up yet. When you're ready:

1. Create a Cloudflare account and add a domain to it. The cheapest option is a
   new one through Cloudflare Registrar, about $10 a year. vivalogic.com's
   DNS is at register.com and carries the M365 mail records, so leave it there.
2. In Microsoft Entra (VivaLogic tenant), create an app registration for
   Cloudflare Access:
   - Single tenant.
   - Redirect URI `https://<your-team-name>.cloudflareaccess.com/cdn-cgi/access/callback`.
   - A client secret.
3. Cloudflare Zero Trust (free up to 50 users) → Settings → Authentication →
   add **Azure AD / Microsoft Entra ID**. Use the app's client ID, the secret and
   the VivaLogic tenant ID.
4. Zero Trust → Networks → Tunnels → **Create a tunnel** (cloudflared):
   - Copy its token into `CLOUDFLARE_TUNNEL_TOKEN` in `.env`.
   - Add a public hostname, e.g. `projects.<domain>`, with service
     `http://openproject:80`.
5. Zero Trust → Access → Applications → **Self-hosted**, for that hostname:
   - Identity provider: Entra only.
   - Policy: *Allow*, where *Emails ending in* is `@vivalogic.com`. You can also
     use an Entra group.
6. In `.env`, set `OPENPROJECT_HOST__NAME=projects.<domain>` and
   `OPENPROJECT_HTTPS=true`. Then run:

   ```bash
   docker compose --profile share up -d
   ```

Teammates open `https://projects.<domain>`, sign in with their VivaLogic
Microsoft account at Cloudflare, then log in to OpenProject with the account an
admin created for them. That second login stays because OpenProject's own
Microsoft sign-in is an Enterprise feature. Nothing on the Mac is exposed: port
8080 is bound to localhost, and the tunnel only makes outbound connections.

## 4. Backups

Backups go to a folder that OneDrive/SharePoint syncs, so copies don't live
only on the Mac.

1. In `.env`, check `BACKUP_DIR`. The OneDrive folder under
   `~/Library/CloudStorage/` is named after the organization, e.g.
   `OneDrive-VivaLogic` or `OneDrive-VivaDel`.
2. `./install-backup.sh`
3. Test it now: `launchctl kickstart gui/$(id -u)/com.vivalogic.vlproject-backup`,
   then check `backup.log` and the folder.

Each night writes `vlproject-db_<date>.dump` (`pg_dump` custom format) and
`vlproject-assets_<date>.tar.gz` (attachments). Copies older than
`BACKUP_KEEP_DAYS` (14) are deleted.

### Restore

```bash
docker compose exec openproject supervisorctl -s unix:///var/run/supervisor.sock stop web worker
docker compose exec -T openproject bash -c \
  'PGPASSWORD=openproject "$PGBIN/pg_restore" -h 127.0.0.1 -U openproject -d openproject --clean --if-exists' \
  < /path/to/vlproject-db_<date>.dump
docker compose exec -T openproject tar xzf - -C /var/openproject/assets < /path/to/vlproject-assets_<date>.tar.gz
docker compose restart openproject
```

## 5. Updating

`vl/main` tracks upstream `stable/18`. To pick up OpenProject patch releases
(they ship often, usually with security fixes):

```bash
git fetch upstream
git switch vl/main && git merge upstream/stable/18 && git push
# then on the Mac:
git pull && cd vl-hosting/macbook && docker compose build && docker compose up -d
```

Migrations run automatically when the container starts. Take a backup first.

## 6. Moving off the Mac later

The two backup files are everything a new host needs. Restore them into any
OpenProject 18 instance built from this fork, then retire the Mac copy.
