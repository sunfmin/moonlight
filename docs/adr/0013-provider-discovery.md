# Find running providers in the protocol's registry

Accepted 2026-12-15. A provider could be reached only through a `--provider` given when `moonlight serve` started, so Moonlight was restarted each time one was started or upgraded. Felix decided: “Moonlight discovers registered providers and never starts them”, because Moonlight must not know each provider's build and signing.

## Decision

`moonlight serve` reads the [protocol's registry](https://github.com/sunfmin/moonlight-protocol/blob/main/docs/adr/0010-provider-registry.md) at its start and every two seconds while it runs. A registered provider is used only when its url is on 127.0.0.1 by the letter, its process runs and its status answers as its file says. Moonlight connects to nothing a file names before the first two hold.

A provider whose file or process is gone leaves at the next look. One that only fails to answer leaves after three looks in a row, as a busy host answers late and leaving ends sessions. Its open sessions end with it, and the browser says the scene's state is lost. A provider that comes back is a new one.

A provider given with `--provider` is never removed by the registry, and its sessions reconnect as [0006](0006-live-control.md) says. `--no-discover` ignores the registry, so a test never meets the providers of the host it runs on.

## Consequences

The live routes are always there, and `/live/targets` says with `connected` whether there is any provider. 现场 reads it every two seconds while no session is open, so it goes from how to start a provider to the sign-in by itself.

Moonlight deletes no file, though the protocol lets a reader remove a dead provider's: a file left behind costs one look at its pid. Claude, for Felix, chose this and the three looks. Undo: drop discovery, and `--provider` keeps working.
