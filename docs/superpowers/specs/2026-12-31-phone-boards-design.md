# Boards on the phone

**Why:** ideas come away from the desk. The boards of the web should open, and be drawn on, in the Android
app: with fingers, without a connection, and on the same boards that Bip and other agents draw on.

**Goals**
- The same boards, looking the same: one seed gives the same hand-drawn line on both.
- Everything drawn is on the phone first and sent later. Nothing is lost when others draw meanwhile.
- What needs a mouse or keys on the web gets its own way with fingers, not a small copy of the toolbar.

**Not included:** links from one shape, the trash, days as cards (web only); pictures without a connection.

## Where it is

The Notes tab has two sides, Notes and Boards; a fifth tab would not fit a small phone. `+` offers a
Board, which opens with the pen in hand. One opened by mistake leaves nothing behind.

## Approaches considered

1. *The web page in a WebView.* Quick, but not offline, and made for a mouse. Rejected.
2. *Native, everything in Dart.* Works, but the drawing maths would be a third version to keep equal by eye.
3. *Native Flutter, with the drawing engine in Rust (chosen).* Lines, pen strokes, simplifying and shape
   guessing are pure maths that runs while a finger moves: a stroke of 3000 points takes about 2 ms. The
   crate has no dependencies, and its tests compare it with the web's own libraries number by number.
   Screens, storage and sync stay in Dart.

## How it works

**Storage.** One row per element (`elements`), so a stroke writes only itself. Changes wait in the same
outbox as notes and tasks, as the patches of `PATCH /api/boards/:id/scene`; drawing on adds to the patch
that still waits, unless something else was queued after it (a card must not reach Muse before its task).

**Sync.** The list comes without drawings (`GET /api/boards?fields=meta`), then only boards with a new
revision are fetched. An older server ignores `fields` and sends everything, which works too. While a
board is open it alone is asked for changes: every 1.5 seconds, every 5 when it rests, never in the background.
Muse's version replaces the phone's, then waiting patches are drawn over it.

**Painting.** Only what is in view is painted, strokes are kept until their shape changes, and the stroke
under the finger has its own layer.

**Cards** read the phone's own notes, tasks and events, so they are right offline and can be ticked.
