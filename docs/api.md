---
title: JSON API
layout: page
permalink: /docs/api/
---
# JSON API Documentation

Every offering is published as JSON alongside the HTML pages, generated from the
same records, so the two cannot disagree.

The API is the point of this catalog as much as the pages are: it is the
structured input a proposal or scoping tool reads instead of re-deriving BCN's
service definitions each time.

## List all offerings

```console
curl {{ site.url }}{{ site.baseurl }}/api/catalog.json
```

## Get a single offering

```console
curl {{ site.url }}{{ site.baseurl }}/api/catalog/${OFFERING}.json
```

**Variables:**

- `${OFFERING}`: the offering slug, e.g. `brand-system`

## Record shape

| Key | Type | Notes |
| --- | --- | --- |
| `slug` | string | URL-safe identifier, derived from `name` |
| `name` | string | Source name as authored |
| `title` | string | Display title |
| `summary` | string | One line a client would recognise |
| `problem` | string | What the client is stuck on before they buy. Optional |
| `fields` | object | Rendered per `catalog.fields` in `_config.yml` |
| `deliverables` | array | Required, non-empty. What is included |
| `exclusions` | array | Required, non-empty. What is explicitly not included |
| `prerequisites` | array | Slugs of offerings that must come first |
| `related` | array | Slugs of related offerings |
| `tags` | array | Free-form labels |
| `links` | array | `{ title, url }` pairs |
| `generated_date` | string | UTC date the record was generated |

## Public and internal builds

`fields.visibility` controls whether an offering appears in a public build, and
fields marked `internal: true` in `_config.yml` — currently `price_basis`,
`owner` and `visibility` itself — are **stripped from the data** in a public
build rather than merely hidden.

That distinction matters: the JSON API ships from the same `_site` as the HTML,
so a field left in the record is public whether or not a template prints it.

```console
./script/generate-catalog-api.rb                # internal: everything
./script/generate-catalog-api.rb --public-only  # public: filtered and stripped
```

This is defence in depth, not a security control. It does nothing about
`catalog-source/` itself, which lives in the repository — so the repository's
visibility, not this flag, is what actually protects commercial detail.
