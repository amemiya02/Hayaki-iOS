# Building the Anki core

Hayaki embeds Anki's Rust core (ADR 0001), from a fork that adds opt-in RWKV scheduling to upstream's tag (ADR 0007). The core is built from source by one command and is never committed.

## Prerequisites

- A Mac with Apple silicon and Xcode 27 or newer (with its command line tools).
- [rustup](https://rustup.rs). The Rust version is pinned in `core/rust-toolchain.toml` (1.97.1, the version upstream Anki 26.09.4 pins). rustup installs it, and the targets `aarch64-apple-ios`, `aarch64-apple-ios-sim` and `aarch64-apple-darwin`, automatically on the first build. To install them by hand:

  ```sh
  rustup toolchain install 1.97.1 --profile minimal \
      --target aarch64-apple-ios --target aarch64-apple-ios-sim --target aarch64-apple-darwin
  ```

- The protobuf compiler, `protoc`, version 3.15 or newer: `brew install protobuf`. Set `PROTOC` to use a different binary.
- Network access on the first build, to fetch the Anki submodule, Rust crates and Apple's swift-protobuf package.

Nothing else is needed: the build does not use Python, Node or Anki's own build system. The Swift protobuf code generator is built from the swift-protobuf version that `Packages/AnkiCore` pins, so it always matches the runtime library.

## Build

From the repository root:

```sh
scripts/build-core.sh
```

The first run takes a long time (the core is compiled once per target); later runs are incremental. The script:

1. checks out `vendor/anki` at the pinned commit of the fork's branch `hayaki/26.09.4` (upstream's tag `26.09.4` plus Hayaki's changes) and its two translation submodules (`ftl/core-repo`, `ftl/qt-repo`);
2. builds the bridge crate `core/bridge`, which links that core, for iOS devices, the iOS simulator on Apple silicon and macOS on Apple silicon;
3. packages the three slices as `Packages/AnkiCore/Frameworks/HayakiBridge.xcframework`;
4. generates the typed Swift calls from the core's own descriptor set (`Packages/AnkiCore/Sources/AnkiCore/Generated/`: `CoreMethods.swift` with the service and method numbers, `CoreCalls.swift` with a typed `CoreCall` and a typed async `CoreClient` method for every method of the core), and the Swift message types (`Packages/AnkiCore/Sources/AnkiProto/Generated/`) from the core's `.proto` files.
5. records the embedded Anki version from `vendor/anki/.version` in `Generated/EmbeddedAnkiVersion.swift`, which About reads through `CoreClient.embeddedVersion`.

To regenerate only the Swift calls, for example after changing `core/codegen`, without rebuilding the core:

```sh
cargo run --manifest-path core/Cargo.toml --locked --release --package hayaki_codegen -- \
    build/core/descriptors.bin Packages/AnkiCore/Sources/AnkiCore/Generated
```

All outputs are ignored by git. Intermediate files go to `build/core/`.

## Test

```sh
swift test --package-path Packages/AnkiCore
```

The tests run on the Mac against the macOS slice of the real core, using a throwaway collection in a temporary folder. The same tests run against the simulator slice with:

```sh
cd Packages/AnkiCore
xcodebuild test -scheme AnkiCore-Package -destination 'platform=iOS Simulator,name=iPhone 17'
```

## How the bridge works

`core/bridge` is a small Rust crate with four C functions, declared in `core/bridge/include/HayakiBridge.h`: open a backend, run a method by service and method number, free a returned buffer, close a backend. Every entry point catches panics, so a panic in the core comes back as an `anki.backend.BackendError` of kind `ANKIDROID_PANIC_ERROR` instead of aborting the app. The release profile keeps `panic = "unwind"` for this reason.

The fork's crates are used as path dependencies; Hayaki's changes to Anki live in the fork, never in this repository. `core/Cargo.lock` was seeded from upstream's lock file, so the core builds with the exact dependency versions upstream tested. All of the core's translations, and the desktop translations the core includes by default, are compiled in.

## The Core Client

`CoreClient` (in `Packages/AnkiCore`) is the only public way into the core. It is started with exactly one language, and every method of the core is a typed async method on it, generated from the descriptor set. All calls run in order on one dedicated worker thread the client owns, never on the main thread or Swift's shared concurrency pool. Long operations are started with `start(_:)`, which returns a `LongOperation` with an async sequence of progress reports and a `cancel()`; both use a second thread of the client that only calls the core's `LatestProgress` and an abort call (`SetWantsAbort` by default; `AbortSync` for signing in to a sync server and syncing, which ignore the abort flag), none of which take the collection lock, so they never wait behind the operation. Errors are a `CoreError` with the core's error kind and its localised message. After a panic inside the core the client replaces its backend, since the panic can leave the core's collection lock poisoned; an open collection must then be opened again.

### How Hayaki names itself to a sync server

The core sends `<version>,<build hash>,<os>` with every sync request, and `anki,<version> (<build hash>),<platform>` when a sync begins. `scripts/build-core.sh` sets the build hash to `hayaki-<pinned Anki commit>` by writing `vendor/anki/out/buildhash`, which the core reads at compile time. `<platform>` is the `PLATFORM` environment variable, read once at the first sync; `SyncClientIdentity` in `Packages/SyncFeature` sets it to `hayaki:<app version>:ios:<iOS version>` before any sync. A server therefore sees, for example, `26.09.4,hayaki-c06370ff,ios` and `anki,26.09.4 (hayaki-c06370ff),hayaki:0.1.0:ios:27.0`. `anki` names the core library and its sync protocol version, not the app.

## Decisions and known pitfalls

- **Dynamic framework, not a static library.** The bridge is a `cdylib` packaged as `HayakiBridge.framework`. A static library interfered with SwiftUI previews in an earlier iOS client (Amgi), and would also require every Swift target that links it to repeat the core's system library and framework dependencies; the dynamic library resolves those itself when it is linked. The cost is one embedded framework in the app, which Xcode embeds and signs automatically from the binary target.
- **Install name set at link time.** Each slice is linked with `-install_name @rpath/HayakiBridge.framework/...` (the versioned path on macOS), so the binary is never rewritten afterwards and the linker's code signature stays valid.
- **No stripping.** Stripping the dylib has corrupted its LINKEDIT segment in Amgi's build; the release profile sets `strip = false`, and the script never runs `strip`.
- **Descriptor path passed explicitly.** The core's build scripts look for the descriptor set at `OUT_DIR/../../anki_descriptors.bin` unless `DESCRIPTORS_BIN` is set, and newer cargo build-directory layouts break that fallback. The script sets `DESCRIPTORS_BIN=build/core/descriptors.bin`; the code generator reads the same file, so the generated numbers always match the built library.
- **No builder paths in the library.** The script passes `--remap-path-prefix` (and `-ffile-prefix-map` for C code) so the checkout appears as `hayaki/`, Cargo's home as `cargo/` and the standard library as `/rustc/<commit>/` in panic locations and other embedded paths. rustc names the standard library by its folder in the toolchain when rustup's `rust-src` component is installed, which put the builder's user name into the core up to 0.6.4. `-Wl,-S` leaves the linker's debug map out, which lists every object file by its full path; the function names stay. The script stops if a slice still names a folder under the home folder or the checkout.
- **Numbers are generated, never written by hand.** Service and method numbers come from upstream's `anki_proto_gen::get_services`, the same helper the core's dispatcher is generated from. They change between Anki versions, so upgrading the core means moving the submodule and re-running the script.

## Upgrading the core

1. Rebase the fork's changes onto the new upstream tag (ADR 0007), check out the result in `vendor/anki`, set `branch` in `.gitmodules`, and commit the submodule change.
2. Update `channel` in `core/rust-toolchain.toml` to match `vendor/anki/rust-toolchain.toml`.
3. Refresh `core/Cargo.lock` from upstream: copy `vendor/anki/Cargo.lock` over it and run `cargo metadata --manifest-path core/Cargo.toml > /dev/null`.
4. Run `scripts/build-core.sh` and the tests. The generated Swift calls need no hand edits; if the core gains a method whose name clashes with another service's method or with a hand-written name of the Core Client, the generator stops and says so.

Credit: the overall recipe (a small bridge crate around `run_service_method`, packaged as an XCFramework) follows AnkiDroid's backend and the Amgi project.
