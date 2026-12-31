# Third-party notices

Muse is MIT licensed. It contains or ships these works of others.

## drafftink-core 0.1.0 (Drafft.ink)

MIT OR Apache-2.0; used here under MIT. Source: https://crates.io/crates/drafftink-core

The camera, grid and angle snapping, hit tests, corner resizing and stroke
simplifying in `client/src/services/board/geometry.ts` are ported from this Rust
crate to TypeScript (and to Dart, in `mobile/lib/data/board/geometry.dart`), and the shape model of the boards follows it. Nothing was
taken from `drafftink-render` or the `drafftink` app, which are AGPL-3.0. The crate
names no copyright holder; the rights stay with the authors of DrafftInk.

> Permission is hereby granted, free of charge, to any person obtaining a copy of
> this software and associated documentation files (the "Software"), to deal in the
> Software without restriction, including without limitation the rights to use, copy,
> modify, merge, publish, distribute, sublicense, and/or sell copies of the Software,
> and to permit persons to whom the Software is furnished to do so, subject to the
> following conditions:
>
> The above copyright notice and this permission notice shall be included in all
> copies or substantial portions of the Software.
>
> THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED,
> INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A
> PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT
> HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF
> CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE
> OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

## Libraries used by the boards and the search

| Work | Licence | Use |
| --- | --- | --- |
| [Rough.js](https://roughjs.com), © 2019 Preet Shihn | MIT | hand-drawn lines; ported to Rust for the phone in `mobile/rust/src/rough.rs` |
| [perfect-freehand](https://github.com/steveruizok/perfect-freehand), © 2021 Stephen Ruiz Ltd | MIT | pen strokes; ported to Rust for the phone in `mobile/rust/src/pen.rs` |
| Patrick Hand, © 2010-2012 Patrick Wagesreiter | SIL OFL 1.1 | hand-written font |
| [Transformers.js](https://github.com/huggingface/transformers.js) and ONNX Runtime | Apache-2.0, MIT | runs the search model |
| [paraphrase-multilingual-MiniLM-L12-v2](https://huggingface.co/sentence-transformers/paraphrase-multilingual-MiniLM-L12-v2), converted by Xenova | Apache-2.0 | search by meaning |

The two ports carry the MIT licence quoted above, with the copyright lines of this table.

Their full licence texts are in their npm packages and on the pages linked above.
