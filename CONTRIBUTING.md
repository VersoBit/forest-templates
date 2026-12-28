# Adding or fixing a template

1. Create `<slug>/template.yaml`, `<slug>/compose.yaml`, and `<slug>/icon.svg`. The format is documented in
   [Forest's COMPOSE_TEMPLATES.md §2](https://github.com/VersoBit/forest/blob/main/docs/COMPOSE_TEMPLATES.md#2-template-format-lane-b);
   the existing templates are good references (`umami` is small, `dify` is large).
2. Run `./test <slug> --static` for quick feedback, then `./test <slug> --install` to simulate a deployment.
3. Open a pull request. CI discovers changed templates automatically and tests each on amd64 and arm64.

## How CI checks a new app

No CI-specific fields are needed. Forest supplies generated secrets, defaults and sample values for required inputs.
Each service in `compose.yaml` needs a healthcheck that only passes once the service is ready. After every container
is healthy, the install test requests each service listed under `public` in `template.yaml`.

For an app with a readiness endpoint, use the existing `health_check_path` field.

```yaml
public:
  - service: web
    port: 8080
    health_check_path: /ready
```

An explicit path must return HTTP 2xx or 3xx without credentials. If you omit the path, CI requests `/` and also
accepts 401 or 403 for protected home pages. Use a dedicated path when `/` can return a generic page before the app
is ready. Check response content in the Compose healthcheck if status alone is insufficient.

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
