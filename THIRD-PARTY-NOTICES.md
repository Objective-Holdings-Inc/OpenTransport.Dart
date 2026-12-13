# Third-party notices

Third-party text or code that is copied or transcribed into this repository. Dependencies that are only named in a
pubspec or a `Cargo.toml` are not listed here; they keep their own licences and are not copied. This file is in
the repository and in no pub.dev archive: none of the entries below is in a published package.

The Rust crates that `packages/open_transport_native/native/Cargo.lock` locks are not copied into the repository either, and
their licences are listed with the texts the crates carry in
`packages/open_transport_native/native/THIRD-PARTY-NOTICES.txt`, which `packages/open_transport_native/tool/rust_notices.dart`
generates from the lock. Nothing of the native package is published while it has `publish_to: none`; a published archive or
a binary of it needs that file with it.

## The Huffman code table of RFC 7541

- Where: `packages/open_transport_native/native/src/huffman.rs`, the arrays `CODES` and the bit lengths, the
  symbol codes of the HPACK static Huffman code (which QPACK also uses).
- Source: RFC 7541, "HPACK: Header Compression for HTTP/2", R. Peon and H. Ruellan, May 2015, Appendix B,
  <https://www.rfc-editor.org/rfc/rfc7541.txt>. The code of the file around the table (the decoding tree, the
  reader) is written here.
- Licence: the RFC's Copyright Notice says that Code Components extracted from the document must include the
  Simplified BSD License text of Section 4.e of the IETF Trust's Legal Provisions Relating to IETF Documents
  (<https://trustee.ietf.org/license-info>, in effect on the date of publication) and are provided without warranty.
  The text follows: the BSD License of Section 4 of the current Legal Provisions (TLP 5,
  <https://trustee.ietf.org/license-info/IETF-TLP-5.htm>), with the copyright line of the RFC. The Legal Provisions
  ask that a Code Component be attributed to the IETF and name the RFC it comes from, as this entry does.

```text
Copyright (c) 2015 IETF Trust and the persons identified as the document authors. All rights reserved.

Redistribution and use in source and binary forms, with or without modification, are permitted provided that the
following conditions are met:

- Redistributions of source code must retain the above copyright notice, this list of conditions and the
  following disclaimer.
- Redistributions in binary form must reproduce the above copyright notice, this list of conditions and the
  following disclaimer in the documentation and/or other materials provided with the distribution.
- Neither the name of Internet Society, IETF or IETF Trust, nor the names of specific contributors, may be used
  to endorse or promote products derived from this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND ANY EXPRESS OR IMPLIED
WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR
PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT,
INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE
GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF
LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY
OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

## A recorded frame from a previous format's writer

- Where: `packages/open_transport_websocket/test/captures/mw-frame-v3-unary-request.hex`, 38 bytes, with its
  provenance in `test/captures/README.md` beside it.
- What: the bytes that a previous multiplexing format's writer produces for one chosen frame. They are data
  produced by running that writer, not a copy of its source (the README says which files were compiled, and that no
  code of that repository is copied here). They are a test file and are in no pub.dev archive. No notice is
  required for the bytes; this entry records where they come from.

## Agent process skills (vendored)

- Paths: `.agents/skills/<name>/` for each of the following, and the symlink `.claude/skills` that points to the same
  folder: `ask-matt`, `code-review`, `codebase-design`, `diagnosing-bugs`, `domain-modeling`, `grill-me`,
  `grill-with-docs`, `grilling`, `handoff`, `implement`, `improve-codebase-architecture`, `prototype`, `research`,
  `setup-matt-pocock-skills`, `tdd`, `teach`, `to-questionnaire`, `to-spec`, `to-tickets`, `triage`, `wait-what`,
  `wayfinder`, `wizard`, `writing-for-agents`
- Source: <https://github.com/mattpocock/skills> at commit `abeeaf95660ba9e8b7c753eb38f441ca707a8823`
  (`skills-lock.json` records the source and commit of each)
- The files are byte-identical to the upstream files at that commit.
- Copyright: Copyright (c) 2026 Matt Pocock
- License: MIT. These files are not licensed under `LICENSE.md`, carry no file header of the Objective Holdings license,
  and are not part of any package. The upstream license text follows.

```text
MIT License

Copyright (c) 2026 Matt Pocock

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
