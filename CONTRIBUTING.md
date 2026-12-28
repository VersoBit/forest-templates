# Adding or fixing a template

1. Create `<slug>/template.yaml`, `<slug>/compose.yaml`, and `<slug>/icon.svg`. The format is documented in
   [Forest's COMPOSE_TEMPLATES.md §2](https://github.com/VersoBit/forest/blob/main/docs/COMPOSE_TEMPLATES.md#2-template-format-lane-b);
   the existing templates are good references (`umami` is small, `dify` is large).
2. Run `./test <slug>` until it passes.
3. Open a pull request. CI runs the same `./test`.

## What a catalog template needs

`./test` enforces all of these; they are listed so nothing surprises you.

- **`slug`** equals the directory name.
- **Pinned images**: a version tag or digest, never `latest`, and published for **linux/amd64 and linux/arm64**.
- **Every service** has a `healthcheck` and `restart: unless-stopped`.
- **Data in named volumes** only (no host paths). A `stateful: true` template keeps its data in at least one.
- **`docs`** links the app's self-hosting docs, **`min_memory_mb`** is set, and the **description** is one line
  (≤ 120 characters).
- **Public services** `expose` their port; `health_check_path` when `/` is not a good health answer.
- **Secrets** are inputs with `generate:` (never hard-coded), and every `${VAR}` in compose.yaml is an input.
- **Icon**: `<slug>/icon.svg` referenced as `icon: ./icon.svg` in `template.yaml` (square `viewBox`, self-contained SVG
  with no scripts, event handlers, links, embedded images, or remote references). Remote icon keys are not allowed in
  catalog templates.
- **`min_forest`** when the template needs a Forest feature newer than the oldest release that fetches this catalog;
  older panels skip it. Omit it unless the template truly needs a newer Forest feature.

## Changing a template

Bump `version` whenever compose.yaml changes. Apps already deployed from a template are never changed by a catalog
update; only new deploys use the new version. Every merge to `main` publishes a new catalog release from
[VersoBit/forest-templates](https://github.com/VersoBit/forest-templates); panels fetch it from `FOREST_TEMPLATES_URL`
(default `https://github.com/VersoBit/forest-templates/releases/latest/download`, configurable in
`/opt/forest/custom.env`).

## Keeping image pins current

The `check-template-updates` workflow runs weekly and on manual dispatch. It reads every pinned image in
`*/compose.yaml`, queries the registries read-only, and prints a summary of newer tags in the same variant family
(plus any newer major). It never commits, opens pull requests, or uses secrets. Run it locally with
`scripts/check-template-updates.sh`; the parsing and variant logic has focused tests in
`scripts/check-template-updates.test.sh`.
