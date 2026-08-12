# gHypurr Documentation

This orphan branch is the public Mintlify documentation source for
`docs.ghypurr.com`.

It intentionally contains no application source, runtime configuration,
private API schema, credentials, or proprietary trading implementation.

## Local validation

```bash
npx mint validate
npx mint dev
powershell -ExecutionPolicy Bypass -File scripts/smoke-preview.ps1
powershell -ExecutionPolicy Bypass -File scripts/smoke-api-boundary.ps1
```

The API reference is generated from `openapi/ghypurr-v1.json`. The API display
is configured as `simple`: examples can be copied, but the documentation site
does not collect or proxy API keys.

## Publishing

Mintlify should be connected to the public documentation-only repository
`lp2442/dochyper`, branch `doc`, with `/` as the project root. Documentation
changes stay on `doc`; this repository contains no application branch or
production source.

For the custom domain, configure the Mintlify project first, add and verify the
TXT records shown by Mintlify, wait for TLS provisioning, and only then point
`docs.ghypurr.com` to the CNAME shown in the dashboard.
