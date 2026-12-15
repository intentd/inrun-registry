# Contributing

A pattern is a Blueprint, or a Module that Blueprints import.

## Layout

```
patterns/
├── blueprints/<name>/
│   ├── blueprint.yaml       kind: Blueprint, the operator
│   ├── stack.yaml           an example of using the Blueprint
│   ├── manifests/
│   │   ├── crd.yaml         the CRD it reconciles
│   │   └── cr.yaml          an example CR
│   └── test/
│       ├── simulate.yaml    in-memory test, run before every push
│       └── e2e.yaml         test on kind, run before every push
└── modules/<name>/
    ├── module.yaml      kind: Module, resources a Blueprint imports
    └── README.md        its inputs and what it creates
deprecated/<version>/<name>/   an old version, republished with a deprecation
```

This is the layout `inrun init` writes, so `inrun validate`, `inrun simulate`
and `inrun e2e` find every file from inside the Blueprint's directory without
`-f`. The name and version come from each file's `metadata`. Versions live in git
and in the published artifacts, not in folders: bump `metadata.version` to
publish a change.

## Test locally

Point a Blueprint at its Module by path while you work on both, then switch
back to the OCI reference before you push:

```yaml
- module: ../../modules/postgres/module.yaml
```

```bash
cd patterns/blueprints/postgres
inrun validate
inrun simulate
inrun e2e
```

## Push

CI publishes: a merge to `main` pushes each Module, then each Blueprint, whose
`name:version` is not on the registry yet, so bumping `metadata.version` is how
a pattern is released. `inrun push` runs `test/simulate.yaml` and
`test/e2e.yaml` first and records the results in the artifact. Pull requests run
`make check`: Blueprints validated and simulated against the Modules in the
checkout. The `make push*` targets do the same by hand.

## Deprecate a version

A published version that no longer loads, or that a newer one replaces, is
republished from `deprecated/<version>/<name>/` with a `lifecycle.deprecation`
naming its successor, so `inrun inspect` and every run point there.
CI republishes, with `--overwrite`, each one a merge changes; `make
push-deprecated` does it by hand. `inrun inspect` records the digest each push
replaced.
