# Boards, links and search by meaning

**Why:** ideas are often drawings before they are notes. Muse should have a hand-drawn whiteboard that
people and AI agents both write on, and everything in Muse should connect to everything else.

**Goals**
- A whiteboard inside Muse, in the style of Excalidraw / Drafft.ink.
- Agents (Bip and every MCP client) draw on it like a person: you see it appear while they work.
- Links between any two of: note, board, one element on a board, task or alarm, event, calendar day.
- Search by meaning works out of the box, over notes, boards, tasks and events.

**Not included:** several people drawing at once with cursors, boards in the phone app (added later, see `2026-12-31-phone-boards-design.md`), boards or links
for Secure Vault notes (the server cannot read those), laser pointer, libraries of shapes.

## Approaches considered

**The whiteboard**
1. *Embed Drafft.ink's WebAssembly app.* Its renderer is AGPL-3.0, so Muse (MIT) would have to become
   AGPL. It needs WebGPU, adds megabytes, and its UI cannot show Muse cards. Rejected.
2. *Embed the Excalidraw package.* MIT, but large, with its own look, and agents would write its
   internal format. Rejected.
3. *Port what we need into Muse (chosen).* `drafftink-core` 0.1.0 is MIT/Apache-2.0: its shape model,
   snapping, camera, handles, hit tests and line simplification are ported to TypeScript, with credit
   in `THIRD_PARTY_NOTICES.md`. Drawing uses `roughjs` and `perfect-freehand` (both MIT).
   Nothing is taken from the AGPL `drafftink-render`.

**Search by meaning**
1. *Bring Qdrant back.* One more service to run and back up; faster only past some 10,000 notes.
2. *Keep vectors in Postgres (chosen).* Already there since Qdrant was removed. What was really missing
   is a model: with none chosen in Settings, search silently fell back to keywords. Muse now ships one
   (`paraphrase-multilingual-MiniLM-L12-v2`, Apache-2.0, about 130 MB; it told related from unrelated texts far better than `multilingual-e5-small` when measured, runs on the CPU inside the server, offline).

## How it works

**Boards.** Table `boards`: title and scene encrypted like notes, a `revision`, soft delete. A scene is a
list of elements: rectangle, ellipse, diamond, text, line, arrow, freehand, image, card. A *card* is a
live view of a note, task, event or board. Browsers and agents both send **patches** (elements to add
or replace, ids to remove), never the whole board, so they cannot overwrite each other. An open board
asks for changes every 1.5 seconds.

**Agent tools.** `create_board`, `draw_on_board`, `read_board`, `list_boards`, `delete_board`. Agents may give
positions, or leave them out and get a tidy layout; arrows may name the shapes they join.
Deleting asks for confirmation like every other deletion, with undo.

**Links.** Table `links` joins two items in no particular direction. The older `note_id` on tasks and
events shows up as a link too. Deleting an item deletes its links; a card on a board is a link.
Tools: `link_items`, `unlink_items`, `get_links`. MCP connections only see the kinds they have permission for.

**Search.** Table `search_vectors` replaces `note_vectors` (existing vectors are copied). A background loop
indexes whatever is new or changed, whoever changed it. `search_everything` (tool), `GET /api/search`
and Ctrl/⌘ K search all four kinds, words first, then meaning.
