# iii Mojo SDK (Phase 1)

Pure-Mojo SDK for the [iii engine](https://iii.dev), targeting Mojo 1.3+ with zero Rust or Python runtime dependencies for `ws://` connections.

## Phase 1 Scope

- `iii.internal.json` — Strict RFC 8259 JSON parser, canonical writer, and `null`-vs-absent AST (`JsonValue` / `RawJson`).
- `iii.internal.crypto` — Pure-Mojo SHA-1 (RFC 6455 handshake) and OS CSPRNG (`getrandom` / `arc4random_buf` / `/dev/urandom`).
- `iii.internal.uuid` — UUID v4 generation and format validation.
- `iii.internal.sync` — Threading primitives built on `std.sys.libc._pthread`, `std.experimental.sync.Mutex`, and `std.collections.Deque` (no unstable `async def`).
- `iii.internal.ws` — Pure-Mojo RFC 6455 WebSocket client (`ws://`) over `std.experimental.net.blocking.TCPStream` (`NoDelay` + `KeepAlive`, HTTP Upgrade handshake, masking, fragmentation up to 16 MiB frame / 64 MiB message, `Ping`/`Pong`/`Close`).
- `iii.constants` — Wire feature flags (`observe.v1`, `observe.v2`, `observe.capture`, `local-dispatch.v1`, `large-messages.v1`), frame/message limits, and observe error/drop codes.
- `iii.errors` — Typed `IIIError` and `ObserveRejection` helpers (including exact observer-call metadata error parity).
- `iii.protocol` — Observe v2 wire message structs, enums, tagged `Message` union, and strict JSON encode/decode verified against `sdk/fixtures/protocol/observe/`.

Phase 2 will add the filter engine (`sdk/fixtures/filters/`), `Client`, `observe`/`observable`, `reporter`, `local_dispatch`, channels/streams, optional `wss://` TLS via `OwnedDLHandle`, and sibling `helpers/`.

## Development

```bash
cd sdk/packages/mojo/iii
pixi install
pixi run test
```

## License

Apache License 2.0 — see [LICENSE](LICENSE).
