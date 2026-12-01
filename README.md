# TV Console

Phone remote, keyboard, trackpad and gamepad for TVs, PCs, laptops and MacBooks, over the same Wi-Fi or over Bluetooth.

## Set up (about 10 minutes)

1. Install Flutter (https://docs.flutter.dev/get-started/install) and run `flutter doctor`.
2. Create the Android shell:
   ```
   flutter create tv_console --platforms=android
   ```
3. Copy these from this zip into the new `tv_console` folder, replacing what is there:
   - `pubspec.yaml`
   - the whole `lib/` folder
   - `android/app/src/main/kotlin/com/example/tv_console/MainActivity.kt`
4. Open `android/app/build.gradle` (or `build.gradle.kts`) and set `minSdk` to **28**.
5. Open `android/app/src/main/AndroidManifest.xml`.
   Add above `<application ...>`:
   ```xml
   <uses-permission android:name="android.permission.INTERNET"/>
   <uses-permission android:name="android.permission.ACCESS_WIFI_STATE"/>
   <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE"/>
   <uses-permission android:name="android.permission.CHANGE_WIFI_MULTICAST_STATE"/>
   <uses-permission android:name="android.permission.BLUETOOTH" android:maxSdkVersion="30"/>
   <uses-permission android:name="android.permission.BLUETOOTH_ADMIN" android:maxSdkVersion="30"/>
   <uses-permission android:name="android.permission.BLUETOOTH_CONNECT"/>
   <uses-permission android:name="android.permission.BLUETOOTH_SCAN"/>
   ```
   Add to the `<application>` tag: `android:usesCleartextTraffic="true"`
   (Roku and LG use plain http/ws on your local network).
6. Run on a real phone (Bluetooth does not work in an emulator):
   ```
   flutter pub get
   flutter run
   ```
   Build an installable APK with `flutter build apk --release`.

## Using it

**Wi-Fi:** phone and TV on the same network, tap *Scan Wi-Fi for TVs*, tap your TV.
Samsung and LG show a prompt on the TV the first time; choose Allow.

**Bluetooth:**
1. Tap *Make discoverable* in the app.
2. On the TV open Bluetooth settings, add a device, pick this phone, confirm.
3. Back in the app tap *Bluetooth*, pick the TV from the list.

The phone now acts as a Bluetooth keyboard, media remote and gamepad.

## Computers (Windows, MacBook, Linux, Chromebook)

**Bluetooth (nothing to install on the computer).** The phone shows up as a normal Bluetooth keyboard, mouse and gamepad.
1. Tap *Make discoverable* in the app.
2. On the computer open Bluetooth settings, add a device, pick this phone, confirm.
   - Windows: Settings > Bluetooth & devices > Add device.
   - macOS: System Settings > Bluetooth, then Connect next to the phone.
3. In the app tap *Bluetooth*, pick the computer. Use the Remote, Keyboard and Trackpad tabs, or the gamepad button for games.

**Wi-Fi (needs the receiver on the computer).** Computers have no built-in Wi-Fi remote protocol, so run a small receiver:
```
cd pc_receiver
pip install -r requirements.txt
python receiver.py
```
It prints a 4-digit PIN. In the app tap *Scan Wi-Fi*, pick the computer, enter the PIN once. Anyone on your Wi-Fi could otherwise type on your computer, so only enter your own PIN and stop the receiver when you are done.
- macOS: allow Terminal (or your Python) under System Settings > Privacy & Security > Accessibility, or keys and mouse will do nothing.
- Windows: allow Python through the firewall when asked.
- Linux: works on X11 sessions. Wayland blocks synthetic input.

## What works, honestly

| Feature | Roku | Samsung | LG | Android TV | Computer (Wi-Fi) | Bluetooth (TV or computer) |
|---|---|---|---|---|---|---|
| Discovery | yes | yes | yes | yes (mDNS) | yes (receiver) | paired list |
| Remote keys | yes | yes | yes | not yet | yes | yes |
| Keyboard text | yes | yes | yes | not yet | yes | yes |
| Mouse / trackpad | no | no | no | no | yes | **yes** |
| Gamepad | no | no | no | no | no | **yes** |

- On computers the Bluetooth gamepad appears as a generic HID controller. Many Windows games expect an Xbox (XInput) controller and may need Steam Input to map it. macOS recognises generic HID gamepads in most games.
- The gamepad only works over Bluetooth, because that is the only way to appear as a real controller. Wi-Fi TV protocols and the receiver have no gamepad.
- Android TV's Wi-Fi remote needs a certificate pairing protocol that is not written yet. Use Bluetooth for those TVs for now.
- Bluetooth remote mode is Android only (iOS does not allow it). The Wi-Fi part could run on iOS later.
- Some phone makers disable the Bluetooth HID device profile. If *Bluetooth* says it is not supported, that phone cannot do it.
- Many TVs only show the phone as a keyboard/remote. Gamepad input depends on the TV or game accepting a Bluetooth controller.

## Not tested

This was written without a Flutter SDK, TV, computer or phone to run it on, so nothing has been compiled or tried on real hardware (only the receiver script's syntax was checked). Expect to fix small compile errors, and the LG pairing is the part most likely to need adjusting.

## No app? Use the web console (browser, no install on the phone)

The receiver now serves a web version of the console itself, so the phone
needs no app and no APK — just a browser.

1. On the computer: `cd pc_receiver`, `pip install -r requirements.txt`,
   `python receiver.py`
2. It prints a **QR code**. Scan it with the phone camera — the console
   opens in the phone browser and connects by itself. Nothing to type:
   the PIN travels inside the link. (The address and PIN are printed too,
   for typing by hand.)
3. Opened without the QR code, the page shows an **"Available on your
   network"** list: the receiver scans the Wi-Fi (SSDP + mDNS) and lists
   this computer plus any TVs and devices it finds. Tap the computer,
   type the PIN once, and you're in. The list refreshes on its own.
4. You get the Remote, Keyboard and Trackpad, plus a gamepad that turns
   horizontal. Gamepad buttons hold keyboard keys down on the computer:
   D-pad = arrow keys, WASD pad = movement, A = Space, B = Ctrl, X = E,
   Y = F, LB/RB = Q/R, LT/RT = 1/2 — made for games that play with a keyboard.

Honest limits of the web version:

- It controls **computers** (Windows, Mac, Linux) through the receiver.
- A website **cannot** control a TV directly: browsers block the TVs' local
  protocols (mixed-content and certificate rules) and cannot act as a
  Bluetooth keyboard/gamepad (no HID peripheral mode in any browser).
  For TVs, use the phone app over Wi-Fi, or Bluetooth pairing.
- The gamepad is keyboard keys over Wi-Fi, not a true Bluetooth HID
  gamepad, so games that only accept controllers will not see it.
