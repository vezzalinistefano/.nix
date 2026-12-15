# Paperless on jupiter (scan → OCR → filed by itself, all local)

paperless-ngx at `https://paperless.jupiter.vezzalini.org` keeps the documents.
paperless-gpt files every new one (title, tags, correspondent, type, date) with
jupiter's own LLM. OCR (tesseract, Italian + English) and the LLM both run on
jupiter: medical receipts and the like never leave it.

| Piece | Where |
| --- | --- |
| `services.paperless-stack`: paperless-ngx, Tika/Gotenberg, nightly export, paperless-gpt | `modules/paperless/default.nix` |
| Filing model `local/qwen3-vl-4b` | [jupiter-local-llm.md](jupiter-local-llm.md), through [jupiter-gateway.md](jupiter-gateway.md) |
| paperless-ngx and paperless-gpt images, tag + digest | `pins/oci-images.json` (`paperless-ngx`, `paperless-gpt`) |
| Login: Authelia (OIDC) for paperless; Authelia forward-auth for paperless-gpt | [jupiter-auth.md](jupiter-auth.md) |

Both are tier 2: the official images, with podman. paperless-ngx used to come from
nixpkgs, until a nixpkgs update left it uncached: jupiter then compiled it and ran
its test suite, which used all the RAM. Tika, Gotenberg and Redis still come from
nixpkgs (cached). Data stays in `/var/lib/paperless`, owned by uid 315, with the
same paths as before.

Management commands run inside the container:
`sudo podman exec -it paperless <command>`, for example `document_exporter`,
`document_importer` or `createsuperuser`.
paperless-gpt's UI is `https://paperless-gpt.jupiter.vezzalini.org`: the queue,
manual review, and the prompts (kept in `/var/lib/paperless-gpt/prompts`).

## 1. Move the documents from solaris

solaris (`192.168.8.154`) runs the old instance at `paperless.vezzalini.org`. The
exporter/importer pair moves everything: documents, tags, correspondents, types,
custom fields, notes, users, saved views, history.

1. **Same version on both sides.** The importer refuses a different version.
   Old version: the footer of the old UI. New version: the tag of `paperless-ngx` in
   `pins/oci-images.json` (3.5.1). If solaris is older, upgrade it first.
2. On solaris (docker compose, in the directory with its `docker-compose.yml`):
   ```bash
   docker compose exec -T webserver document_exporter ../export --zip --no-progress-bar
   ls export/   # export-YYYY-MM-DD.zip
   ```
3. Copy it to jupiter and import into the **empty** new instance:
   ```bash
   scp solaris:<path>/export/export-*.zip jupiter.local:/tmp/
   ssh jupiter.local
   sudo install -d -o paperless /var/lib/paperless/import
   sudo unzip /tmp/export-*.zip -d /var/lib/paperless/import && sudo chown -R paperless /var/lib/paperless/import
   sudo podman exec -it paperless document_importer /var/lib/paperless/import
   ```
4. Log in with your old paperless user and password, then Profile → **Connect**
   Authelia. From then on use "Authelia" on the login page.
5. Point `paperless.vezzalini.org` at jupiter (or retire it), and switch solaris'
   paperless off once you have checked a few documents.

The imported documents keep their old tags: paperless-gpt only files new ones,
and only with tags you already have (`CREATE_NEW_TAGS=false`, no tag sprawl).

## 2. Turn on the auto-filing (once, after the import)

1. paperless → Profile → API token → create; then
   `scripts/set-secret.sh jupiter paperless-gpt-api-token`, commit, deploy.
2. paperless → Workflows → new: trigger **Document added**, action **assign tag**
   `paperless-gpt-auto` (create the tag). Every new document now goes to
   paperless-gpt, which files it and swaps the tag for `paperless-gpt-auto-done`
   (`paperless-gpt-failed` if it could not).
3. To file an old document again, give it the `paperless-gpt-auto` tag.

## 3. Getting documents in

- Web: drag files onto the dashboard.
- Phone: the Paperless mobile app (server `https://paperless.jupiter.vezzalini.org`,
  your paperless password or an API token), on the LAN or through Tailscale.
- Folder: anything put in `/var/lib/paperless/consume` (subfolders become tags).

## 4. Day to day

- Nightly full export to `/var/lib/paperless/export` (the importer's format).
- Logs: `journalctl -u podman-paperless -u podman-paperless-gpt`.
- A document filed badly: fix it by hand; tune the prompts in paperless-gpt's UI.
