# Contributing

## Development

1. Edit sources under `Include/` or `CRTBias_TradeManager.mq5`
2. Compile in MetaEditor (**F7**) — require **0 errors**
3. Re-attach the EA on a chart after input/group changes

## Pull requests

- Do not change CRT confirmation rules without a clear reason in the PR
- Keep trade manager from opening trades (manage-only)
- Prefer small, focused PRs

## Versioning

Bump `#property version` in `CRTBias_TradeManager.mq5` when shipping behavior changes.
