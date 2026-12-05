---
title: JSON API
layout: page
permalink: /docs/api/
---
# JSON API Documentation

Every item in the catalog is published as JSON alongside the HTML pages. The
JSON is generated from the same records that render the pages, so the two can
never disagree.

## List all catalog items

```console
curl {{ site.url }}{{ site.baseurl }}/api/catalog.json
```

Returns an array of every item record.

## Get a single catalog item

```console
curl {{ site.url }}{{ site.baseurl }}/api/catalog/${ITEM}.json
```

**Variables:**

- `${ITEM}`: the item slug, e.g. `brand-system`

## Record shape

| Key | Type | Notes |
| --- | --- | --- |
| `slug` | string | URL-safe identifier, derived from `name` |
| `name` | string | Source name as authored |
| `title` | string | Display title |
| `summary` | string | One-paragraph description |
| `fields` | object | Free-form; rendered per `catalog.fields` in `_config.yml` |
| `tags` | array | Free-form labels |
| `links` | array | `{ title, url }` pairs |
| `metrics` | object | One key per interval in `catalog.metrics.intervals` |
| `generated_date` | string | UTC date the record was generated |

## Signed responses

When a signing key is configured, each aggregate JSON file is published with a
detached-payload JWS signature alongside it:

```console
curl {{ site.url }}{{ site.baseurl }}/api/catalog.jws.json
```

The payload is carried raw rather than base64-encoded (RFC 7797, `"b64": false`),
so it compresses well over the wire. The `kid` header identifies which key signed
the response, which is what makes key rotation possible without breaking clients.
