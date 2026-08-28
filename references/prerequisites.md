# Prerequisites and zero-write preflight

Read this reference before the first Roadbook write and whenever configuration is missing or ambiguous.

## Required environment

Every production run requires all of the following:

1. Codex with this Skill available.
2. The official AMap/Gaode MCP server connected through its current **Streamable HTTP MCP** option.
3. MCP capabilities equivalent to POI text search, POI detail, POI around search, and Driving route planning.
4. An AMap **Web Service Key** configured for the MCP server.
5. A separate AMap **Web端（JS API）Key** for the Roadbook page.
6. The JS API Key's `securityJsCode`.
7. Windows PowerShell 5.1+ and .NET.
8. Microsoft Edge or Google Chrome.
9. Network access to the MCP server and `webapi.amap.com`.
10. One finished or nearly finished multi-day travel-plan Markdown.

If any required item is unavailable, the Skill stops during Phase 0 and does not create or modify Roadbook files.

## The two AMap credential paths are different

Do not describe or configure them as one interchangeable key:

```text
A. AMap official MCP
   └─ Web Service Key
      └─ Used by Codex / the MCP server for POI and Driving calls

B. Roadbook web map
   └─ Web端（JS API）Key
      ├─ jsApiKey
      └─ securityJsCode
         └─ Used by AMap JS API 2.0 in the browser
```

The Skill never stores the MCP Web Service Key. The target Roadbook stores only the JS API configuration in its ignored `config.js`, and a private single-file build embeds that JS configuration by design.

## Agent-layer MCP preflight (Phase 0A)

PowerShell cannot inspect the active Codex tool registry, so this check belongs to the Agent:

1. Inspect the available tools by descriptions and input/output capabilities; do not require a literal server name such as `amap-maps`.
2. Confirm equivalents of:
   - `maps_text_search`
   - `maps_search_detail`
   - `maps_around_search`
   - `maps_direction_driving` or `maps_direction_driving_by_coordinates`
3. Run one minimal text search using an unambiguous place already present in the input Markdown. This is only a connectivity/authentication probe; do not start batch resolution and do not write a cache.
4. Record the four-line capability matrix in the task update.

Missing one capability is a hard stop. Do not substitute web search, another map provider, remembered coordinates, city centers, or straight lines.

## JS API configuration (Phase 0B)

The local preflight accepts either source.

### Existing `config.js`

```js
window.ROADBOOK_CONFIG = Object.freeze({
  amap: Object.freeze({
    jsApiKey: "...",
    securityJsCode: "...",
    version: "2.0",
  }),
});
```

Pass its path with `-ConfigPath` when it is not in the current working directory. Values are checked but never printed.

### Environment variables

```text
AMAP_JS_API_KEY
AMAP_JS_SECURITY_CODE
```

After both preflight phases pass, `initialize-project.ps1` may generate the target project's ignored `config.js` from these variables. It JSON-escapes the values and does not log them.

Empty strings, `YOUR_*`, `PLACEHOLDER`, `EXAMPLE`, `xxx`, or similar sample values fail preflight.

## Run the local preflight without writing

```powershell
& <skill>/scripts/preflight.ps1 `
  -InputMarkdown <finished-plan.md> `
  -OutputDirectory <new-roadbook-directory> `
  -ProjectMode New `
  -ConfigPath <config.js>
```

The script only reads and reports. It checks:

- the specified file exists, is strict UTF-8, non-empty, and exposes at least two distinct day markers;
- PowerShell and .NET;
- Edge or Chrome;
- complete JS API configuration without exposing it;
- a minimal HTTP connection to `webapi.amap.com`;
- whether the target is safe for `New` or is a recognized generated project for `Update`.

`Update` requires `.roadbook-project.json`. `New` refuses a non-empty directory. The script never creates a probe file to test writability because Phase 0 must remain zero-write.

## Initialize only after 0A + 0B

```powershell
& <skill>/scripts/initialize-project.ps1 `
  -InputMarkdown <finished-plan.md> `
  -OutputDirectory <roadbook-directory> `
  -ProjectMode New `
  -ConfigPath <config.js> `
  -McpCapabilitiesPassed `
  -LocalPreflightPassed
```

The switches are explicit evidence that both layers were completed. Initialization copies only the generic template, exact source Markdown, and JS configuration. It creates no trip facts by itself. Update mode backs up only known template files and refuses a conflicting same-name Markdown.

## Required failure response

When Phase 0 fails, list every discovered missing item in one response, state that no Roadbook files changed, and stop. Do not install software, edit Codex MCP settings, create keys, or ask for secrets unless the user explicitly requests configuration help in a later turn.
