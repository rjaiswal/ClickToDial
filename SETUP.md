# Set up Click to Dial

Click to Dial is a macOS menu bar app. When you click a phone link or select a number, it asks your FreePBX server to ring your desk phone. When you pick up, the PBX dials the number.

These procedures assume FreePBX 16 and macOS 13 or later. Do them in order:

1. [Gather your values](#1-gather-your-values)
2. [Configure FreePBX](#2-configure-freepbx)
3. [Check the PBX from its shell](#3-check-the-pbx-from-its-shell)
4. [Check the network from the Mac](#4-check-the-network-from-the-mac)
5. [Build and set up the app](#5-build-and-set-up-the-app)
6. [Test](#6-test)

[Troubleshooting](#troubleshooting) is at the end.

## How the app builds a dial string

With the default outside prefix `9` and international prefix `011`:

| You click | The app dials |
|---|---|
| A US number, such as `(212) 555-1234` | `912125551234` |
| A `+` number outside North America, such as `+44 20 7946 0958`, or a number that starts with `011` | `9011442079460958` |
| A 3- or 4-digit extension, such as `201` | `201` |
| `911`, `933`, `112`, `9911`, or a 7-digit number | Nothing. The app refuses it. |

Your FreePBX outbound routes must match these dial strings. If your routes use a different prefix, change **Outside prefix** in the app's Settings. Dial emergency calls from the handset.

## 1. Gather your values

Write these down. The rest of this guide refers to them by the names in the first column.

| Name | What it is | Example |
|---|---|---|
| PBX address | Your FreePBX server's IP address or hostname | `192.0.2.10` |
| Your extension | The desk phone extension the app rings | `100` |
| Ring channel | The Asterisk channel for your extension | `PJSIP/100` |
| Mac subnet | The network your Mac is on, as address and netmask | `198.51.100.0/255.255.255.0` |
| Test extension | Another extension you can call for a test | `101` |

If NAT sits between your Mac and the PBX, use the address the PBX sees (the NAT address) in the Mac subnet.

## 2. Configure FreePBX

Sign in to the FreePBX web interface as an administrator. You apply all changes together at the end.

### 2a. Add an AMI user for the app

Use a new user that can only originate calls. Don't reuse an AMI user that has full rights.

1. On the Mac, generate a secret:

   ```sh
   openssl rand -hex 20
   ```

   Hex output avoids characters, such as `;` and `=`, that Asterisk config files treat specially. Keep the secret in your password manager until you enter it in the app in step 5.

2. In FreePBX, go to **Settings > Asterisk Manager Users**, and then click **Add Manager**.
3. Fill in the form:

   | Field | Value |
   |---|---|
   | Manager name | `clicktodial` |
   | Manager secret | The secret from step 1 |
   | Deny | `0.0.0.0/0.0.0.0` |
   | Permit | Your Mac subnet, or your Mac's single address with netmask `255.255.255.255` |

4. Find the **Rights** section, with **Read** and **Write** settings for each permission class. A new user might start with some or all rights turned on, so check every one:
   - Turn off every **Read** right.
   - Turn off every **Write** right except **originate**.
5. Click **Submit**.

### 2b. (Optional) Require a PIN for international calls

If you want international calls to ask for a PIN after you pick up, do this. The app never stores or sends the PIN.

1. If **Settings > PIN Sets** doesn't appear, install the **PIN Sets** module: go to **Admin > Module Admin**, click **Check Online**, find **PIN Sets**, choose **Download and Install**, and then click **Process**.
2. Go to **Settings > PIN Sets**, and then click **Add PIN Set**.
3. Enter a **PIN Set Description**, such as `International`, and one or more PINs in **PIN List**, one per line.
4. Click **Submit**.
5. Go to **Connectivity > Outbound Routes**, and open the route that handles international calls.
6. Set **PIN Set** to the set you created. In FreePBX 16 this field is usually on the **Additional Settings** tab. If it isn't there, look on the **Route Settings** tab.
7. Click **Submit**.

### 2c. Check your outbound routes

1. Go to **Connectivity > Outbound Routes**.
2. Make sure a route matches each kind of dial string in [How the app builds a dial string](#how-the-app-builds-a-dial-string). For example, with outside prefix `9`, you need:
   - A US route with prefix `9` and match pattern `1NXXNXXXXXX`.
   - An international route with prefix `9` and match pattern `011.`.

   FreePBX strips the prefix before it sends the call to the trunk.

### 2d. Apply the configuration

1. Click **Apply Config** (the red button at the top of the page).
2. Wait for the reload to finish.

## 3. Check the PBX from its shell

1. Sign in to the PBX over SSH as root, or as an admin user (then put `sudo` before each `asterisk` command).
2. Check the AMI user:

   ```sh
   asterisk -rx "manager show user clicktodial"
   ```

   Confirm that `read perm:` shows no permission classes, `write perm:` shows only `originate`, and `deny:` and `permit:` match what you entered. If the command reports that there's no such user, click **Apply Config** again.

3. Check where AMI listens:

   ```sh
   asterisk -rx "manager show settings"
   ```

   Confirm that `Manager (AMI)` is `Yes` and that the bind address isn't `127.0.0.1`. If it's `127.0.0.1`, the Mac can't reach AMI. Fix that before you continue (FreePBX generates `/etc/asterisk/manager.conf`, so don't edit that file directly).

4. Check that your routes match the app's dial strings, for example:

   ```sh
   asterisk -rx "dialplan show 912125551234@from-internal"
   ```

   The output should include an outbound-route match. If it shows "no such extension", no route matches.

AMI sends the secret in plain text. Expose port 5038 only to trusted networks, and use the Deny/Permit list and a firewall to restrict it.

## 4. Check the network from the Mac

1. In Terminal, run this command, with your PBX address in place of `PBX_ADDRESS`:

   ```sh
   nc -vz -G 5 PBX_ADDRESS 5038
   ```

   `-G 5` gives up after 5 seconds, so the command doesn't hang.

2. Read the result:
   - `succeeded!`: the port is reachable. Continue with step 5.
   - `Operation timed out` or `Connection refused`: check firewalls between the Mac and the PBX, and the bind address from step 3.

## 5. Build and set up the app

### 5a. Install the app

You can download a signed, notarized build or build the app yourself.

To install the download, do the following:

1. Download `ClickToDial-<version>.zip` from the repository's [Releases](../../releases/latest) page.
2. Double-click the zip to unzip it, and then drag **Click to Dial** to your **Applications** folder.
3. Open **Click to Dial** from **Applications**. Look for the phone icon in the menu bar. On first launch, the Settings window opens.

To build the app yourself, you need the Xcode command-line tools. To check, run `swiftc --version`. If it isn't installed, run `xcode-select --install`.

1. In Terminal, go to the project folder and run the build:

   ```sh
   ./build.sh
   ```

   The script runs the number-cleanup tests, builds the app in `~/Library/Caches/net.rjtechnologies.clicktodial/build`, signs it ad hoc, installs it as `/Applications/Click to Dial.app`, and opens it.

2. Look for the phone icon in the menu bar. On first launch, the Settings window opens.

### 5b. Enter your settings and test the connection

1. In the Settings window, enter your PBX address in **PBX host** and your ring channel in **Ring channel**. Keep port `5038`, user `clicktodial`, and dial context `from-internal` unless your PBX differs.
2. Paste the AMI secret into **AMI secret**.
3. Click **Save and Test**.
4. Confirm that the status line says `Connected to … as clicktodial.`

The app stores the secret in your login Keychain and the other settings in UserDefaults. If macOS asks whether Click to Dial can find devices on your local network, click **Allow**.

### 5c. Make Click to Dial the default for phone links

1. Click the phone icon in the menu bar, and then choose **Make Default for Phone Links**.
2. Open **FaceTime**, choose **FaceTime > Settings**, and click **General**.
3. Make sure **Default for calls** shows **Click to Dial**.

### 5d. Bind a hotkey to the Services item

1. Open **System Settings > Keyboard**, and then click **Keyboard Shortcuts**.
2. Click **Services** in the sidebar, and then expand **Text**.
3. Turn on **Dial with Click to Dial**.
4. Double-click **none** next to it, and then press a shortcut that no app uses, for example Control-Option-Command-D.
5. Click **Done**.

If **Dial with Click to Dial** isn't in the list, run `/System/Library/CoreServices/pbs -update`, and then reopen System Settings.

### 5e. Open the app at login

1. Open **System Settings > General > Login Items & Extensions** (on macOS 13 and 14, it's called **Login Items**).
2. Under **Open at Login**, click **Add** (+), choose **Click to Dial** in `/Applications`, and then click **Open**.

## 6. Test

Each test adds one more part of the path, so if one fails, the problem is in the newest part.

1. **Internal call:** choose **Dial a Number…**, enter your test extension, and click **Dial**. Your desk phone rings. Pick up, and confirm that the test extension rings.
2. **US call:** dial your mobile number. Pick up the desk phone, and confirm that your mobile shows the caller ID you expect.
3. **International call:** dial a `+` number you know. Pick up, enter the PIN if you set one up, and confirm that the call connects. Check first that your SIP provider allows international calls.
4. **Phone link:** in Terminal, run `open "tel:101"`, with your test extension in place of `101`. Then click a `tel:` link in Safari.
5. **Services selection:** select text that contains a phone number in any app, and press your hotkey.
6. **Contacts:** click a phone number's label in Contacts and choose the call option. On the first lookup, macOS asks for access to your contacts so the desk phone can show the name.

## Troubleshooting

| Symptom | Likely cause and fix |
|---|---|
| `The PBX didn't answer in time.` | The Mac can't reach port 5038. Run the `nc` check in step 4. |
| `The PBX refused the request: Authentication failed` | The secret is wrong, or the Mac's address isn't in the Permit list. Check the Mac's address with `ipconfig getifaddr en0` (or `en1`). |
| `The PBX refused the request: Permission denied` | The AMI user lacks the **originate** write right. See step 2a. |
| The desk phone rings, but nothing happens after you pick up | No outbound route matches the dial string. On the PBX, run `asterisk -rvvv`, place the call again, and read the log. Press Control-C to leave the console. |
| macOS asks for your Keychain password after you rebuild | Each `build.sh` build gets a new ad-hoc signature. The downloaded release doesn't have this problem. Enter your login password, and then click **Always Allow**. |
| Clicking a `tel:` link opens FaceTime | Repeat step 5c. |
| `Can't dial "…"` | The text isn't a 10-digit US number, a `+` number, or an extension. |
| `Click to Dial doesn't place emergency calls.` | This is intentional. Dial emergency numbers from the handset. |

## Publish a release

This section is for maintainers. `release.sh` builds a universal app (Apple silicon and Intel), signs it with your Developer ID, notarizes it with Apple, staples the ticket, and creates a draft GitHub release with the zip attached.

### Set up signing (once)

You need a paid Apple Developer Program membership. Only the Account Holder can create a Developer ID certificate.

1. In Xcode, choose **Xcode > Settings**, and then click **Accounts**. Add your Apple Account if it isn't listed.
2. Select your team, click **Manage Certificates**, click **Add** (+), and then choose **Developer ID Application**.
3. In Terminal, confirm that the certificate is in your keychain:

   ```sh
   security find-identity -v -p codesigning
   ```

   The list includes `Developer ID Application: <your name or company> (<team ID>)`.

4. At [account.apple.com](https://account.apple.com), choose **Sign-In and Security > App-Specific Passwords**, and create a password called `notarytool`.
5. Save the notarization credentials in your keychain. Replace the placeholders with your Apple Account email and your 10-character team ID, and paste the app-specific password when prompted:

   ```sh
   xcrun notarytool store-credentials clicktodial-notary \
       --apple-id "you@example.com" --team-id "ABCDE12345"
   ```

If you don't have Xcode, create the certificate at [developer.apple.com/account/resources/certificates](https://developer.apple.com/account/resources/certificates) instead. You upload a certificate signing request that you make with **Keychain Access > Certificate Assistant > Request a Certificate From a Certificate Authority**, and then double-click the downloaded certificate to install it.

### Publish

1. In `Info.plist`, raise `CFBundleShortVersionString` (for example, from `1.0` to `1.1`), and commit the change.
2. Run the release script:

   ```sh
   ./release.sh
   ```

   The script stops if you have uncommitted changes or if the version's tag already exists. When it finishes, it pushes the tag `v<version>` and creates a draft release.

3. On GitHub, open the draft under **Releases**, edit the notes, and then click **Publish release**.

To build and notarize without creating a release, run `SKIP_GITHUB=1 ./release.sh`. The zip is in `~/Library/Caches/net.rjtechnologies.clicktodial/release`.
