# Security and credential handling

## Credential separation

The MCP Web Service Key and the browser JS API configuration have different scopes and must not be conflated.

- MCP: Web Service Key, held by the official MCP connection; never written by this Skill.
- Browser: Web端（JS API）Key plus `securityJsCode`, held in target `config.js` and potentially embedded in a private single file.

Never copy a key from a reference project into Skill assets, references, fixtures, logs, JSON caches, or source control.

## Target-project defaults

The template `.gitignore` includes:

```text
config.js
dist/
*.log
*.tmp
*.bak
.codex-deploy/
.roadbook-backup/
```

`config.example.js` contains only:

```text
YOUR_AMAP_JS_API_KEY
YOUR_AMAP_SECURITY_JS_CODE
```

Initialization and capture read real values without printing them. POI, route, itinerary, geometry, README-like prose, and task reports never contain credentials.

## Private single-file mode

A file that works through `file://` cannot hide its browser credentials. The build embeds `jsApiKey` and `securityJsCode` alongside the app and data. This is appropriate for personal/local use and controlled private sharing/testing, subject to the Key's AMap restrictions.

`-Profile Share` is the default and removes audit-only itinerary/POI/route metadata while retaining the same embedded browser configuration and exact route geometry. `-Profile Audit` retains complete caches for local development and review. Profile selection changes data minimization, not the credential model: both outputs are private artifacts and use the same runtime `app.js`.

Do not commit, publish, upload, or broadly distribute this private artifact. The build validator states that credentials are embedded but does not reveal them.

## Public production deployment

For a public site, use AMap's supported `serviceHost` / server-side proxy pattern and appropriately restricted browser configuration. That is a separate deployment decision requiring the user's authorization and infrastructure. Do not silently convert the private single-file workflow or add a backend during ordinary Roadbook generation.

## Secret scanning

Before handing off the Skill itself:

1. Search `SKILL.md`, `agents/`, `references/`, `assets/`, and `scripts/` for known real config values without printing matches.
2. Confirm only placeholder JS values exist in `config.example.js`.
3. Search for likely AMap credential assignments and high-entropy values; inspect locally without echoing secrets.
4. Confirm no `config.js` or built `dist/*.html` is packaged.

Before handing off a generated project:

- confirm `config.js` and `dist/` are ignored;
- do not add them to Git;
- report the single file as private/local unless a public deployment mode was explicitly implemented.
