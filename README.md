# Catalog

A browsable catalog site and signed JSON API, generated from a single source of
truth on every build.

Re-based from [Homebrew/formulae.brew.sh][upstream], which publishes Homebrew's
package index the same way. The Homebrew-specific data sources are gone; the
publishing engine and its operational patterns are what remain.

## The idea

One source of truth in `catalog-source/` fans out into many rendered outputs:

```
catalog-source/items/*.yml ──┐
                             ├─► script/generate-catalog-api.rb ──► _data/catalog/*.json
catalog-source/metrics/*.json┘                                      catalog/*.html   (page stubs)
                                                                    api/catalog/*.json (API stubs)
                                                                          │
                                                                          ▼
                                                                  bundle exec jekyll build
                                                                          │
                                                       ┌──────────────────┴──────────────────┐
                                                       ▼                                     ▼
                                              HTML pages                       /api/catalog.json
                                              /catalog/<slug>/                 /api/catalog/<slug>.json
                                                                               /api/catalog.jws.json (signed)
```

**Nothing derived is committed.** `_data/`, `catalog/` and `api/catalog/` are all
in `.gitignore` and regenerated on every build. That is the central discipline:
a catalog and its API cannot drift from the source if neither is stored.

## Usage

```bash
bundle install
./script/generate-catalog-api.rb     # catalog-source/ -> data, pages, API stubs
bundle exec jekyll serve             # http://localhost:4000
```

Build exactly as CI does:

```bash
./script/generate-catalog-api.rb
bundle exec jekyll build
./script/validate-build.rb
```

No catalog source to hand? Build with stubs instead:

```bash
./script/generate-catalog-api.rb --template
```

## Adding a catalog item

Drop a YAML file in `catalog-source/items/`. Only `name`, `title` and `summary`
are required:

```yaml
name: my-item
title: My Item
summary: One paragraph describing it.
fields:
  category: Foundation
  status: active          # must appear in `catalog.statuses` in _config.yml
  owner: Design
tags: [example]
links:
  - title: Spec
    url: https://example.com/spec
```

## Changing the schema

Everything schema-shaped is data in `_config.yml`, not template code:

| To do this | Edit this | Templates to change |
| --- | --- | --- |
| Render a new field | `catalog.fields` | none |
| Add a metrics window | `catalog.metrics.intervals` | none |
| Allow a new status | `catalog.statuses` | none |

The `fields:` map on an item is free-form. A key only renders once it is listed
in `catalog.fields`, which means adding data and exposing it are separate steps.

## Guardrails

The generator refuses to produce output rather than publish something wrong:

- a missing `name`, `title` or `summary`
- a `status` outside `catalog.statuses`
- two items whose names collapse to the same slug
- unparseable YAML or JSON

`script/validate-build.rb` then runs against the built site and fails the deploy
if any generated JSON is empty, `null`, `{}` or `[]` — the failure mode where
templates render fine but the data was never there.

## Signing

When a `JWS_SIGNING_KEY` secret is configured, `/api/catalog.json` is published
with a detached-payload JWS signature at `/api/catalog.jws.json`
(RSA-PSS/SHA-512, `"b64": false` per RFC 7797, with a `kid` header so keys can be
rotated). Without the secret the step no-ops, so forks and pull requests still
build green.

```bash
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:4096 -out private.pem
openssl rsa -in private.pem -pubout -out public.pem
# store private.pem as the JWS_SIGNING_KEY repository secret
```

## CI

`.github/workflows/catalog.yml` runs on push, PR, a daily schedule and manual
dispatch. It keeps upstream's structure — parallel generation, artifact handoff,
one assembling build job, validate before deploy — and applies two different
staleness policies on purpose:

- **the catalog fails closed.** A malformed catalog never publishes.
- **metrics degrade gracefully.** A failed refresh falls back to cached data with
  a `::notice`, because stale view counts are harmless. Only freshly fetched data
  is written back to the cache, so a fallback is never pinned as the new truth.

A single `deploy-failure` issue opens on failure, gets a comment on each repeat,
and closes itself on recovery — rather than one notification per run.

## What was removed from upstream

| Removed | Why |
| --- | --- |
| `startsWith(github.repository, 'Homebrew/')` gates | Made every CI job skip in a fork, so `build` (which needed them all) skipped too |
| `brew generate-*-api` calls | Required both Homebrew taps cloned locally |
| `HOMEBREW_INFLUXDB_READ_TOKEN` | Unobtainable analytics credential |
| `.ruby-version` pin + `Brewfile` | Pinned a portable-ruby only Homebrew CI provides |
| `CNAME` (`formulae.brew.sh`) | Would collide with upstream's Pages domain |
| Algolia search | Admin-only external crawler |
| Vale / mdl / org-synced workflows | Homebrew house style, synced from their `.github` repo |

## Licence

BSD 2-clause, inherited from upstream. See [LICENSE.txt](LICENSE.txt).

[upstream]: https://github.com/Homebrew/formulae.brew.sh
