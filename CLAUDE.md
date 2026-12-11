# Click to Dial — project context

A native macOS menu bar app. You click or select a phone number, and the app tells a FreePBX (Asterisk) server, through AMI `Originate`, to ring your desk phone. When you pick up, the PBX dials the number.

Site-specific values (PBX address, extension, routes, caller IDs, network) live in `CLAUDE.local.md`, which is gitignored. Never copy them into tracked files: this repository is public.

@CLAUDE.local.md

## Writing style

Write all docs, comments, and replies in the Google developer documentation style: second person, active voice, present tense, sentence case, conditions before instructions, and numbered steps for procedures. Before you present any command, check that it's correct for macOS (or for the PBX's Linux), including platform quirks.

## Design

- **AMI user:** a dedicated user with **write = originate only** and no read rights, restricted by a Deny/Permit list.
- **Number rules (`Sources/Normalizer.swift`):**
  - US numbers become outside prefix + `1` + 10 digits (default prefix `9`).
  - `+` numbers outside NANP, and `011…`, become outside prefix + `011` + digits.
  - 3–4 digit extensions dial as-is.
  - `911`, `933`, `112`, and prefix + `911` are refused. Users dial emergency calls from the handset.
  - 7-digit numbers are refused (no area code).
- **International PIN:** the PBX's outbound route asks for a PIN after the user picks up. The app never stores or sends a PIN.
- **Caller ID on the desk phone while it rings:** the contact name (from macOS Contacts, with a 1.5 s timeout) and the dial string. The Originate also sets `REALCALLERIDNUM` and `AMPUSER` to the ringing extension so FreePBX treats the call as coming from it.
- **Triggers:** `tel:` and `callto:` links (the app registers as the default handler from its menu), a Services menu item ("Dial with Click to Dial"), and a "Dial a Number…" menu item.
- **Settings:** no PBX host or ring channel is built in; the app asks for them on first launch. The AMI secret goes in the login Keychain (service `net.rjtechnologies.clicktodial.ami`). Other settings go in UserDefaults (`net.rjtechnologies.clicktodial`).

## Layout

- `Sources/main.swift`: app entry point (accessory/menu bar app)
- `Sources/AppDelegate.swift`: menu, `tel:` handling, Services handler, dial flow, feedback
- `Sources/AMIClient.swift`: one-shot AMI session over `NWConnection` (Login → Originate or nothing → Logoff, 10 s timeout)
- `Sources/Normalizer.swift`: number cleanup, `NSDataDetector` extraction, AMI header sanitizing
- `Sources/Settings.swift`: UserDefaults settings and the Keychain wrapper
- `Sources/SettingsWindow.swift`: settings form (Save and Test)
- `Sources/ContactLookup.swift`: contact name lookup
- `Tests/NormalizerTests.swift`: number-cleanup tests. `build.sh` copies this file to `<build dir>/tests/main.swift`, compiles it, and runs it before it builds the app.
- `Info.plist`: URL schemes, NSServices, LSUIElement, Contacts and Local Network usage strings
- `build.sh`: tests, builds, ad-hoc signs, installs to `/Applications`, registers with LaunchServices, refreshes Services. It builds in `~/Library/Caches/net.rjtechnologies.clicktodial/build`, not in the project folder, because cloud-synced folders (OneDrive) caused intermittent swiftc ("modified during the build") and codesign ("detritus not allowed") failures.
- `release.sh`: builds a universal app, signs it with the Developer ID certificate and the hardened runtime, notarizes and staples it, tags `v<CFBundleShortVersionString>`, and creates a draft GitHub release with the zip. Signing setup is in `SETUP.md` under "Publish a release".
- `ClickToDial.entitlements`: the Contacts entitlement that the hardened runtime requires.
- `AppIcon.icns`: the app icon. `scripts/make-icon.swift` draws it; to redraw it, run `swift scripts/make-icon.swift`.
- `SETUP.md`: generic FreePBX, Mac, and test procedures

## Don't

- Don't commit site-specific values: IP addresses, hostnames, extensions, phone numbers, caller IDs, or account names. Put them in `CLAUDE.local.md` or `SETUP.local.md`.
- Don't commit the AMI secret, PINs, or anything from a FreePBX backup archive (it contains TLS private keys and SIP secrets).
