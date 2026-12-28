# Forest Templates

The one-click app catalog of [Forest](https://github.com/VersoBit/forest): apps such as n8n, Plausible, Ghost,
Dify and Odoo, each a Docker Compose stack plus a small `template.yaml` describing its inputs and public services.

Every merge to `main` publishes a catalog release. Running Forest panels fetch it within the hour, so a new or fixed
template reaches every install without a Forest release. Panels keep the last good catalog, and the one baked into
their image, whenever a download fails.

```
<slug>/template.yaml   name, version, inputs, public services, min_forest, …
<slug>/compose.yaml    the stack (Compose, with ${INPUT} and ${{ forest.url(service) }} placeholders)
<slug>/icon.svg        required local app icon (referenced as icon: ./icon.svg in template.yaml; no remote references)
test                   check + boot a template locally, the same way CI does
```

The catalog is published from [VersoBit/forest-templates](https://github.com/VersoBit/forest-templates).

## Test a template

Needs Docker (Compose v2) and `jq`.

```sh
./test n8n                    # Forest's own checks (latest release), image tags/architectures, then boot it
./test n8n --forest v1.2.0    # against a specific Forest release
./test n8n --forest min       # against the template's min_forest
./test n8n --static           # Forest's checks only, no boot
./test n8n --keep             # leave the stack running to poke at it
```

The checks run inside `ghcr.io/versobit/forest-control-plane` (`php artisan templates:render`), so a template that
passes here is one a panel of that version accepts and renders the same way. The boot brings the rendered stack up
with `docker compose up --wait` (every service's healthcheck must pass) and requests each public service on its port.

Working on Forest itself? `FOREST_CHECKER="php /path/to/forest/control-plane/artisan" ./test n8n` uses your checkout.

## Use your own catalog

Fork [VersoBit/forest-templates](https://github.com/VersoBit/forest-templates), keep the release workflow, and point
your panels at your fork in `/opt/forest/custom.env`:

```sh
FOREST_TEMPLATES_URL=https://github.com/<you>/forest-templates/releases/latest/download
```

The default catalog URL is
`https://github.com/VersoBit/forest-templates/releases/latest/download`.

See [CONTRIBUTING.md](CONTRIBUTING.md) to add a template here.

## License

Apache 2.0. The apps themselves are under their own licenses. See [NOTICE](NOTICE) for attribution.

## Credits & Attribution

The Forest template catalog is maintained by **Rylea Stark** and **VersoBit**.

The Forest template catalog is a fork of [Falak Templates](https://github.com/falak-sh/templates), originally created by **Othman Haba** and the Falak contributors, including **Abdurahman Ibrahem**, under the Apache License, Version 2.0. We thank them for their past work.
