# Recorded frames

Bytes recorded from other implementations, kept as hex files. A test reads them; no test builds them
from a layout. Each file below says where its bytes came from, and each claim is marked with one of
the evidence labels of the OpenTransport spec: captured, from-third-party-text, from-IETF-text or
unknown.

## mw-frame-v3-unary-request.hex

One whole frame of the previous multiplexing format, MW frame v3 (magic `0x574D`, first wire bytes
`4D 57`), as that format's own writer produces it. The file is one line of lower-case hex, 38 bytes.

| Part | Label | Evidence |
| --- | --- | --- |
| The 38 frame bytes | captured | The output of the real writer, `FrameIO.WriteAsync`, run once on 2026-12-07 into a memory stream. Not a recording of a live session. |
| The field values that were fed to the writer | chosen here | Content type 1, accept 1, kind 1 (unary request), correlation 1, stream id 0, pattern `items/get`, body `A4 64 65 73 6B` (MessagePack `"desk"`). The writer takes any values. |
| That a peer sends this frame as one WebSocket binary message | from-third-party-text | The previous format's WebSocket server source, `KestrelWebSocketPipelineServer.cs` (blob `4577f58c4bdafa61d3bcfe4f579ab4ab22ec71ce` at the same commit), sends each `FrameIO.WriteAsync` as one binary message, as its own comment says. Read from source; no session of it was recorded. |
| Any other kind, a body above one byte of length, a pattern with multi-byte characters | unknown | Not run. |

Producing the bytes: the owner's private repository holds the writer (name withheld). At its commit
`7b4fdaa29e160344228f4c5e1397c263f7ee6dd8` (last change to the writer files:
`e8b9775fc8dc2b35a7ffa6db96d23f8839b6dfe3`, 2026-10-12), the files
`Frame.cs` (blob `5bc750c21754439954d713e9f1434b268723103e`),
`FrameIO.cs` (blob `de1f336586177f92f539e766fa8d54c15fb269b7`) and `FrameKind.cs`
(blob `5508787208bf8b79a47f6ae96b0b72a6de60382c`) were compiled unchanged, by path, into a throwaway
console project outside every repository (.NET SDK 11.0.100, net11.0). Its whole job was to build the
`Frame` above, call `FrameIO.WriteAsync` on a memory stream and print the bytes as hex. No code of that
repository is copied here, and the project was deleted afterwards.

The bytes by field, for reading (the file is the evidence, not this table):

| Offset | Bytes | Field |
| --- | --- | --- |
| 0 | `4d 57` | magic `0x574D`, little-endian |
| 2 | `03` | version 3 |
| 3 | `01 01 01` | content type, accept, kind |
| 6 | `01 00 00 00 00 00 00 00` | correlation, u64 little-endian |
| 14 | `00 00 00 00` | stream id, u32 little-endian |
| 18 | `09 00` | pattern length, u16 little-endian |
| 20 | `69 74 65 6d 73 2f 67 65 74` | pattern `items/get` |
| 29 | `05 00 00 00` | body length, i32 little-endian |
| 33 | `a4 64 65 73 6b` | body |
