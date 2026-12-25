# Asana Org Home Manager module

This directory defines the reusable `services.asana-org` Home Manager module.
It mirrors incomplete Asana My Tasks into a dedicated Org file.

## Files

- `default.nix` defines the options, package, agenix secret, and systemd user
  service and timer.
- `asana-org.py` contains the stdlib-only API client and Org renderer.

Jon's concrete settings on bot live in
`hosts/bot/users/jon/asana-org.nix`. Keep host-specific workspace, Org path, and
secret values out of this shared module.

## Behavior to preserve

- Sync only incomplete tasks assigned to the authenticated user in the
  configured Asana workspace.
- Initial sync must not backfill completed task history.
- A task first seen while incomplete stays in Org as `DONE` after Asana marks it
  complete.
- After `:ASANA_COMPLETED:` state is initialized, changing a managed heading
  from `TODO` to `DONE` completes the task in Asana. No other Org edits write
  back to Asana.
- Treat Asana as authoritative for task details and reopened tasks. A task
  reopened in Asana must return to `TODO` instead of being completed again.
- Missing completion state is legacy data and must be initialized without an
  Asana write.
- Give each rendered task `:ID: asana-<gid>` so other Org files can link to it
  with `[[id:asana-<gid>]]`. Retained `DONE` blocks keep their existing drawer.
- Manage the complete configured Org file. Do not add block markers or require
  a parent heading. Task headings are top-level headings.
- Create the configured file when it does not exist. Keep writes atomic,
  preserve its mode after creation, and skip byte-identical updates. Jon's
  `~/org` is Syncthing managed, so his timer must remain enabled on kit only.
- Fetch and validate all required API data before writing. API, token, or
  parsing errors must leave the Org file unchanged.
- Completion PUT requests must be safe to retry when an earlier request
  succeeds but a later request fails.
- Download Asana-hosted attachments up to 25 MiB into the configured
  `org-attach-id-dir`, at the folder Org derives from the task's `:ID:`
  (`.attach/as/ana-<gid>/`), and tag the heading `:ATTACH:`. Link larger and
  externally hosted files instead. Never replace or delete an existing local
  copy, since it may hold edits.
- A failed attachment download is rendered as a link with a warning so one
  file cannot block the sync; the next run retries it.
- Do not add an Asana SDK or other Python dependency. The standard library is
  enough for this script.

## Secret handling

Never decrypt, print, log, or request a PAT through agent tools or chat. For the
kit/Jon instance, the user must enter it directly with:

```sh
nix develop -c agenix edit hosts/bot/users/jon/asana-org-token.age
```

The decrypted secret contains only the raw PAT on one line. It must not contain
`ASANA_TOKEN=`, quotes, or comments. After editing it, run:

```sh
nix develop -c agenix rekey -a
```

Do not manually edit the generated ciphertext under
`secrets/home/kit-jon/`. Never create or commit a plaintext token file.

## Verification

Run the narrow checks first:

```sh
python3 modules/home/default/options/asana-org/asana-org.py --self-test
PYTHONPYCACHEPREFIX=/tmp/asana-org-pycache python3 -m py_compile \
  modules/home/default/options/asana-org/asana-org.py
nix fmt -- modules/home/default/options/asana-org/default.nix \
  modules/home/default/options/asana-org/asana-org.py \
  hosts/bot/users/jon/asana-org.nix
nix eval '.#nixosConfigurations.bot.config.system.build.toplevel.outPath'
```

Git flakes omit untracked files, so mark new files with `git add -N` first. Do
not use raw `path:.` in this checkout: it includes ignored Sim disks and private
keys. After activation, the user can run `asana-org` twice; the second run
should report no changes.
Do not run a live sync until the user has populated and rekeyed the secret.
