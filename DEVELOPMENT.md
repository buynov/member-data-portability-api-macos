# Building and testing

LinkedIn Member Data is a Swift package for macOS 14. It builds with the Swift command-line tools. A full Xcode install is not required, and `xcodebuild` is not used.

How to use the app is in [README.md](README.md).

## Requirements

- macOS 14 or later
- Swift 6 command-line tools (`swift` on your `PATH`)

The package tools version is 6.0. Pass `--build-system native` on every `swift build` and `swift run`. With these command-line tools, the default build system stops while parsing a property list (`Unknown error parsing property list`). Swift also warns that `--build-system native` is deprecated. Keep the flag until a default build of this package succeeds without it.

## Layout

| Path | Role |
| --- | --- |
| `Sources/MemberDataCore` | Snapshot client, domain list, JSON parser, section text, and export formatting |
| `Sources/MemberData` | AppKit interface, Keychain storage, and the export panel. Swift module `MemberDataApp` |
| `Sources/MemberDataMain` | Executable entry point. Product name `MemberData` |
| `Sources/MemberDataChecks` | Checks executable. No XCTest target |
| `Packaging/Info.plist` | Bundle metadata for the double-clickable app. Bundle id `local.memberdata` |
| `Packaging/MemberData.entitlements` | App Sandbox, outbound network, and user-selected read-write files |
| `scripts/package-app.sh` | Release build, app bundle, and ad-hoc signature |

`Package.swift` declares one product, the `MemberData` executable. The checks target is not a product. Run it by name.

The command-line tools do not include XCTest or Swift Testing, and they do not include the SwiftUI macro plugin. Tests are a second executable, and the interface is AppKit.

## Run from source

```sh
swift run --build-system native MemberData
```

That is a debug build. It is not the sandboxed app bundle. Use it while changing the interface or the client.

## Package the app

```sh
./scripts/package-app.sh
```

The script builds a release binary with `--build-system native`, copies it and `Packaging/Info.plist` into `build/LinkedIn Member Data.app`, and ad-hoc signs the binary and the bundle. The bundle signature includes `Packaging/MemberData.entitlements`.

Open the result with:

```sh
open "build/LinkedIn Member Data.app"
```

`build/` and `.build/` are generated. Both are listed in `.gitignore`, along with `.swiftpm/`, `.vscode/`, `.DS_Store`, and `*.xcuserstate`.

The packaged app is sandboxed. It may call the network and may write a file the user chooses in the save panel. It cannot read arbitrary files. The debug `swift run` process is not sandboxed.

A copy of the app that macOS quarantines, for example one downloaded from the internet, can be blocked because the signature is ad-hoc. Allow it from Privacy & Security, or remove the quarantine attribute from that copy. An app you just built locally is not quarantined.

## Test

```sh
swift run --build-system native MemberDataChecks
```

Success prints `All checks passed` and exits 0. A failed check prints the file, line, and message to standard error and exits 1.

The checks cover:

- JSON parsing and encoding, including order, escapes, duplicate keys, and rejected input
- Token cleanup
- The 66 snapshot domain names, the five display presets, groups, and search text
- Snapshot pagination, retries, rejected tokens, and page URLs that must not be followed, using a scripted transport rather than LinkedIn
- Section text and Markdown, JSON, and YAML export
- Include checkboxes, filters, export counts, and a scripted fetch through the app model

YAML checks shell out to `/usr/bin/ruby` with its standard library YAML. No Swift package dependencies are required.

The checks do not call LinkedIn, do not read the Keychain, and do not open the save panel. Do not point them at a real access token.

## Signing and the Keychain

The debug executable and the packaged app are different programs to the Keychain. A token saved from `swift run` is not the one saved from `build/LinkedIn Member Data.app`, and the reverse is also true. The Keychain item service is `local.memberdata` and the account is `linkedin-access-token`.
