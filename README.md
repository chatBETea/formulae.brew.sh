# BCN Service Offerings

A browsable catalog of what BCN sells, plus a machine-readable JSON API,
generated from a single source of truth on every build.

Re-based from [Homebrew/formulae.brew.sh][upstream], which publishes Homebrew's
package index the same way. The Homebrew data sources are gone, and so is the
machinery that only earns its keep at Homebrew's scale.

## The idea

```
catalog-source/items/*.yml ──► script/generate-catalog-api.rb ──► _data/catalog/*.json
                                                                  catalog/*.html    (page stubs)
                                                                  api/catalog/*.json (API stubs)
                                                                        │
                                                                        ▼
                                                                bundle exec jekyll build
                                                                        │
                                                     ┌──────────────────┴──────────────────┐
                                                     ▼                                     ▼
                                            HTML pages                       /api/catalog.json
                                            /catalog/<slug>/                 /api/catalog/<slug>.json
```

**Nothing derived is committed.** `_data/`, `catalog/` and `api/catalog/` are
gitignored and rebuilt every time. A catalog and its API cannot drift from each
other if neither is stored.

The JSON API is as much the point as the pages. It is the structured input a
proposal or scoping tool reads, instead of re-deriving BCN's service definitions
by hand each time.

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

## Public and internal builds

| Command | Produces |
| --- | --- |
| `./script/generate-catalog-api.rb` | Everything. The default, and what CI builds |
| `./script/generate-catalog-api.rb --public-only` | Only `visibility: public` offerings, with internal fields **stripped from the data** |
| `./script/generate-catalog-api.rb --template` | Stubs, for building with no source present |

Fields marked `internal: true` in `_config.yml` — currently `price_basis`,
`owner` and `visibility` — are removed from the records in a public build, not
merely hidden. The JSON API ships from the same `_site` as the HTML, so a field
left in a record is public whether or not a template prints it.

> **This is defence in depth, not a security control.** It does nothing about
> `catalog-source/` itself, which lives in this repository. The repository's
> visibility is what actually protects pricing, margins and internal ownership.
> Do not publish commercial detail from a public repository.

## Adding an offering

Drop a YAML file in `catalog-source/items/`:

```yaml
name: my-offering
title: My Offering
summary: One line a client would recognise.
problem: What the client is stuck on before they buy this.
fields:
  practice: Design
  engagement_model: fixed-fee        # fixed-fee | retainer | time-and-materials
  duration: 4-6 weeks
  status: active                     # active | draft | retired
  visibility: public                 # public | internal
  price_basis: Fixed fee by scope tier
  owner: Design
deliverables:
  - What the client actually receives
exclusions:
  - What is explicitly out of scope
prerequisites: []                    # slugs of offerings that come first
related: []                          # slugs of related offerings
tags: []
links: []
```

`deliverables` and `exclusions` are both **required and non-empty**. Most scope
disputes are about what someone assumed was included, so an offering that has
not stated its limits will not build.

Store `price_basis` as how something is priced rather than a number, unless this
catalog is genuinely the source of truth for pricing. A stale price in a
machine-readable API is worse than no price.

## Changing the schema

Everything schema-shaped is data in `_config.yml`, not template code:

| To do this | Edit this | Templates to change |
| --- | --- | --- |
| Render a new field | `catalog.fields` | none |
| Mark a field internal-only | `internal: true` on that field | none |
| Allow a new status | `catalog.statuses` | none |
| Allow a new engagement model | `catalog.engagement_models` | none |

The `fields:` map on an offering is free-form; a key only renders once it is
listed in `catalog.fields`, so adding data and exposing it stay separate steps.

## Guardrails

The generator refuses to produce output rather than publish something wrong:

- a missing `name`, `title` or `summary`
- an empty or missing `deliverables` or `exclusions`
- a `status`, `visibility` or `engagement_model` outside its allowed list
- two offerings whose names collapse to the same slug
- unparseable YAML

`script/validate-build.rb` then runs against the built site and fails the deploy
if any generated JSON is empty, `null`, `{}` or `[]` — the failure mode where
templates render fine but the data was never there.

## CI

`.github/workflows/catalog.yml` has two jobs: build on push, PR and manual
dispatch, then deploy from `main`. CI runs an **internal** build; switch the
generate step to `--public-only` before publishing anywhere public.

## What was dropped from upstream, and why

Upstream fans out across five parallel generators on a 15-minute cron because it
publishes ~10,000 items it does not control. This catalog holds a few dozen
offerings that change when a person decides they change.

| Dropped | Why |
| --- | --- |
| 15-minute cron | The catalog changes on push, so it builds on push |
| Fan-out across five generators | One source, one generator |
| Cache-with-fallback | Nothing here is volatile |
| JWS signing | No client is verifying signatures |
| Deploy-failure issue bot | Earns its keep on an unattended cron, not on a push someone just made |
| `startsWith(github.repository, 'Homebrew/')` gates | Made every CI job skip in a fork |
| `brew generate-*-api` | Required both Homebrew taps cloned locally |
| `.ruby-version` pin, `Brewfile` | Pinned a portable-ruby only Homebrew CI provides |
| `CNAME` (`formulae.brew.sh`) | Would collide with upstream's Pages domain |

Kept because they earn their keep at any size: generate-don't-commit,
fail-closed validation of the source, schema-as-config, and validating the built
site before it deploys.

## Licence

BSD 2-clause, inherited from upstream. See [LICENSE.txt](LICENSE.txt).

[upstream]: https://github.com/Homebrew/formulae.brew.sh
