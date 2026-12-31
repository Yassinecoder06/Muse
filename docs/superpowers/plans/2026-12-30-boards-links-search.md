# Plan: boards, links and search by meaning

1. `database/002_boards_links_search.sql`: `boards`, `links`, `search_vectors`, cleanup triggers. Check: applies on a fresh and on a filled database.
2. Built-in embeddings: `services/providers/local-embedding.ts`, `builtin:local` as the default, server image on Debian (ONNX has no Alpine build), model baked into the image. Check: related sentences score above unrelated ones, also across languages.
3. `services/search-index.service.ts`: background indexing and `searchEverything`. Check: test with a real database.
4. `services/boards/`: element schema, patches, agent shapes and layout. Check: unit tests.
5. `services/link.service.ts`. Check: unit and database tests.
6. REST routes, Bip and MCP tools, permissions, undo snapshot. Check: MCP session over HTTP.
7. Web: ported geometry, canvas, board page and list, links panel in notes, tasks, calendar, alarms, boards; Ctrl/⌘ K; graph. Check: unit tests and a real browser.
8. Docs, notices, full run in Docker.
