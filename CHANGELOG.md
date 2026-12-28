# Changelog

Notable changes to this site. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and releases use [Semantic Versioning](https://semver.org/). Each release is a tagged merge to `main`, which is a production deploy. Changes from before the first tagged release are grouped by deploy date.

## [Unreleased]

## [1.7.1] - 2026-12-28

Umami visits are recorded again, and the login plugin is updated.

### Fixed
- The Umami tracker sent visits to `stats.ronyn.cx/lib/api/r`, which returns 404, so no visits were recorded. Umami assumes its server is in the script's folder (`/lib`). The tag now sets `data-host-url` to `https://stats.ronyn.cx`, so visits go to `/api/r`.

### Changed
- OpenID Connect Generic 3.11.7 → 3.12.1 (SSO login). It uses refresh tokens again and logs a user out if Authentik rejects a refresh; if that happens, turn off **Enable Refresh Token** in its settings.
- composer/installers 2.3.0 → 2.4.0.
- Pint 1.32.3 → 1.33.0 and Pest 5.4.0 → 5.5.0 (development only; not installed on production).

## [1.7.0] - 2026-12-16

Media uploads in the nightly backup.

### Added
- The nightly backup now also archives the media uploads (`web/app/uploads`) as `apex-uploads-YYYYMMDD-HHMMSS.tar.gz`, next to the database dump, with the same 14-day retention.

### Changed
- Backups go to `Backups/Apex` in Nextcloud instead of `Backups/apex`. **After deploying**, on the server: rename the existing `Backups/apex` folder to `Backups/Apex` in the Nextcloud web interface (so the existing backup moves with it), set `NC_DIR=Backups/Apex` in `/etc/apex-backup.env`, then reinstall the script and units and run it once:
  ```sh
  cd /var/www/apex
  sudo install -m 755 -o root -g root bin/backup-db.sh /usr/local/sbin/apex-backup-db
  sudo install -m 644 server/systemd/apex-backup.service server/systemd/apex-backup.timer /etc/systemd/system/
  sudo systemctl daemon-reload
  sudo systemctl start apex-backup.service
  sudo journalctl -t apex-backup -n 20      # ends with "Backup complete: …"
  ```

## [1.6.0] - 2026-12-16

Nightly database backups to Nextcloud.

### Added
- Nightly database backups to Nextcloud (`bin/backup-db.sh`, `server/systemd/`), keeping 14 days. **Not active until installed on the server**: see README → Database backups.

### Changed
- Pest 5.3.7 → 5.4.0 (development only; not installed on production).

## [1.5.0] - 2026-12-10

WordPress 7.2.

### Changed
- WordPress 7.1.5 → 7.2. This changes the database (db version 61833 → 64486). **After deploying**, back up and run the database update on the server:
  ```sh
  sudo -u www-data wp db export - > ~/apex-pre-7.2.sql   # before the deploy
  sudo -u www-data wp core update-db                      # straight after it
  ```
  Until you do, wp-admin shows a "Database update required" screen.

## [1.4.0] - 2026-12-10

Visitor analytics with a self-hosted Umami instance.

### Added
- Umami tracking (`mu-plugins/umami.php`). In production it adds the tracker from `stats.ronyn.cx` to every page, for visitors who aren't logged in. It's skipped in previews and the Customizer. It needs `UMAMI_SCRIPT_URL` and `UMAMI_WEBSITE_ID` in the server's `.env`; if either is empty, nothing is added.

### Fixed
- The Umami settings never took effect, because they were defined after the config was applied. The plugin was deployed ahead of this release, on 2026-12-10, but the tracker didn't appear on the site until this fix.

## [1.3.0] - 2026-12-05

Comments are turned off, after spam comments reached the live site.

### Removed
- Comments and trackbacks, everywhere (`mu-plugins/apex-no-comments.php`). This overrides each post's discussion settings: the comment form, comment posting (form, REST API and trackbacks), comment feeds, and the Comments screens in wp-admin are all gone. Existing comments stay in the database but aren't shown.

## [1.2.2] - 2026-12-05

Another security fix for the SSO plugin, and the theme version now shows the release.

### Changed
- The Apex theme's version now matches the site release, so **Appearance → Themes** shows which release is deployed. It jumps from 1.0.0 to 1.2.2.

### Security
- OpenID Connect Generic 3.11.6 → 3.11.7. A returning user is now only matched on an exact match of their stored Authentik identity. A first SSO login only links to an existing WordPress account when that account's email matches the one Authentik sends (ignoring case); otherwise the login is refused.
- Refused account links now show the 403 error page, like users in no mapped group, instead of silently going to the home page.

## [1.2.1] - 2026-12-05

Dependency updates, including a security fix for the SSO plugin.

### Changed
- vlucas/phpdotenv 5.8.0 → 5.8.1.
- Pest 4 → 5 (PHPUnit 12 → 13), for tests only. Running the tests now needs PHP 8.4 or later; production installs without dev packages, so it's unaffected.

### Security
- OpenID Connect Generic 3.11.5 → 3.11.6. A WordPress user already linked to one Authentik identity can no longer be linked to a different one. If someone's account is recreated in lldap, clear the old link first (`wp user meta delete <user> openid-connect-generic-subject-identity`). Also fixes logins failing with "Cannot handle token with iat prior to" when Authentik's clock runs slightly ahead.

## [1.2.0] - 2026-12-05

SSO-only logins with a new `/login/` address, and a fix for a theme-update mix-up.

### Added
- `/login/` starts a sign-in and goes straight to Authentik.
- Apex theme screenshot and author details, shown on **Appearance → Themes**.

### Changed
- `wp-login.php` no longer shows a form. Visits to it (expired sessions, logged-out visits to `wp-admin`, lost-password links) go to the home page, and SSO users in no mapped group get the 403 error page. `wp-login.php?force_redirect=1` still starts a sign-in, the same as `/login/`.
- The "session expired" pop-up in wp-admin is off, since it loaded the old form. If a session expires mid-edit, reload and sign in again.
- `composer.json` describes this site instead of Bedrock, and the project is now unlicensed (all rights reserved). `LICENSE.md` is gone; Bedrock's MIT notice moved to the README's "License" section.

### Fixed
- WordPress no longer offers wordpress.org's unrelated "Apex" theme as an update to this one (`Update URI: false` in the theme header). Both share the `apex` folder name, and applying that update replaced the whole theme. Only environments that allow dashboard updates (development) were exposed.
- `composer lint` no longer fails on WordPress's generated `web/app/upgrade/` folder.

### Security
- Local WordPress passwords no longer log anyone in, on any route, and password resets are off (`mu-plugins/apex-hardening.php`). SSO is the only way in; if Authentik is down, use WP-CLI on the server.

## [1.1.0] - 2026-11-23

WordPress 7.1, a simpler home page, Astra removed, and the non-SSO logins closed.

### Changed
- WordPress core upgraded from 6.9.12 to **7.1.5**. It needs a database upgrade (`wp core update-db`, schema 60717 → 61833).
- The home page now lists the latest posts, with the site tagline as a short intro line, instead of the Astra starter-template demo page.

### Removed
- The Astra theme (`wpackagist-theme/astra`) and the Apex child theme. The deploy uninstalls Astra. Twenty Twenty-Five stays installed as a fallback theme.

### Security
- XML-RPC and application passwords are switched off (`mu-plugins/apex-hardening.php`). SSO is the only way to log in, and both of those accepted local WordPress passwords.
- Production cleanup, done on the server rather than in code: 47 unexplained posts titled "x" were trashed. They were created as the admin between 2026-07-28 and 2026-10-31, on the previous host. The salts, the admin's local password and the database password were all changed.

## [1.0.0] - 2026-11-23

The first tagged release: a custom theme, themed error pages for the other apps behind Nginx Proxy Manager, working SSO configuration, and clean permalinks.

### Added
- **Apex theme** (`web/app/themes/apex`): a minimal dark classic theme for blog posts that replaces the Astra child theme. It has no parent theme and no upsell notices.
- **Themed error pages** at `/error/<code>/`. Nginx Proxy Manager serves them for other apps' 502/503/504 errors (set up per proxy host in the Advanced tab; see the theme README). Each page returns the real HTTP status and has a **Try again** button that reloads the app.
- `bin/setup-local.sh`: sets up a local Apache, PHP-FPM, MariaDB and HTTPS environment on Ubuntu.
- Project README covering local setup, SSO, the production server and deployment, plus this changelog.

### Changed
- Permalinks are now `/%postname%/` instead of `/index.php/%year%/%monthnum%/%day%/%postname%/`. Apache on the production server now rewrites URLs (`apex-rewrite.conf`; see README, "Production server"). Old `/index.php/` page links redirect, but old dated post links return 404.
- SSO: users must be in a mapped lldap group (`wordpress_admins`, `wordpress_editors`, `wordpress_authors`) to log in. Their role is re-synced from groups on every login, so demotions take effect. Previously, users with no groups kept their old role.
- SSO: the plugin's debug log is now on only in development.
- The admin-bar "Howdy" removal moved into the Apex theme. It now edits the admin bar directly instead of filtering every translated string.

### Fixed
- SSO settings in `oidc-config.php` were never applied: they used a filter name the plugin doesn't have, and wrong setting keys. They now use `openid-connect-generic-settings` with the plugin's real keys. The code also called an undefined `env()` function, which would have crashed if it had run.

## 2026-11-22 (PR #4)

### Added
- Dependabot: daily Composer update PRs against `dev`, grouped into WordPress core and plugins/themes.

### Security
- WordPress core updated to 6.9.12 (wp2shell fix).

### Changed
- Astra is no longer committed; Composer installs it.
- Deploys now come from a GitHub webhook on pushes to `main`.

## 2026-05-17 (PR #3)

### Changed
- Updated the Astra theme.

## 2026-04-19 (PR #2)

### Changed
- Reconfigured SSO, and added support for a local development environment.

## 2026-04-19 (PR #1)

### Added
- Authentik single sign-on with the OpenID Connect Generic plugin, mapping lldap groups to WordPress roles.

## 2026-03-24 – 2026-03-26 (initial setup, committed directly to `main`)

### Added
- Bedrock project setup.
- Apex child theme for Astra, with dark styling.

### Changed
- Removed "Howdy" from the admin bar.
- The deploy webhook script (`web/deploy.php`) is gitignored, so it stays on the server only.

[Unreleased]: https://github.com/ronyn0/apex/compare/v1.7.1...HEAD
[1.7.1]: https://github.com/ronyn0/apex/compare/v1.7.0...v1.7.1
[1.7.0]: https://github.com/ronyn0/apex/compare/v1.6.0...v1.7.0
[1.6.0]: https://github.com/ronyn0/apex/compare/v1.5.0...v1.6.0
[1.5.0]: https://github.com/ronyn0/apex/compare/v1.4.0...v1.5.0
[1.4.0]: https://github.com/ronyn0/apex/compare/v1.3.0...v1.4.0
[1.3.0]: https://github.com/ronyn0/apex/compare/v1.2.2...v1.3.0
[1.2.2]: https://github.com/ronyn0/apex/compare/v1.2.1...v1.2.2
[1.2.1]: https://github.com/ronyn0/apex/compare/v1.2.0...v1.2.1
[1.2.0]: https://github.com/ronyn0/apex/compare/v1.1.0...v1.2.0
[1.1.0]: https://github.com/ronyn0/apex/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/ronyn0/apex/releases/tag/v1.0.0
