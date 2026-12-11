# Click to Dial

Click to Dial is a macOS menu bar app that places calls through a FreePBX (Asterisk) phone system. You click a phone link or select a number, and the app uses the Asterisk Manager Interface (AMI) `Originate` action to ring your desk phone. When you pick up, the PBX dials the number.

## Features

- Opens `tel:` and `callto:` links from Safari, Mail, Contacts, and other apps.
- Adds a **Dial with Click to Dial** Services menu item that you can bind to a hotkey.
- Shows the contact's name on your desk phone while it rings.
- Converts US, `+` international, and extension numbers into dial strings for your outbound routes.
- Refuses emergency numbers. Dial those from the handset.
- Stores the AMI secret in the macOS Keychain.

## Requirements

- macOS 13 or later
- Xcode command-line tools (`xcode-select --install`)
- FreePBX 16 (other Asterisk versions with AMI probably work)
- An AMI user with only the **originate** write right

## Get started

1. Clone this repository.
2. Follow [SETUP.md](SETUP.md) to configure FreePBX, build the app with `./build.sh`, and test it.
