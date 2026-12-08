# MobileForge Go (iOS)

Your own **iOS-only Expo Go** companion app for **MobileForge Studio**.
Install it on your iPhone **once**, scan the QR code from MobileForge Studio on Windows, and every Forge app you build renders **natively in SwiftUI** with 1-second Wi-Fi hot reload.

## Option A: Install for FREE on Windows (Sideloadly / AltStore — no Mac, no $99 account)

1. Push the `ios-go/` folder to a GitHub repository.
2. Open the **Actions** tab → **Build MobileForge Go (.ipa for Sideloadly / AltStore)** → **Run workflow**.
3. Download the **`MobileForgeGo-iOS`** artifact (`MobileForgeGo.ipa`) on your Windows PC.
4. Install **[Sideloadly](https://sideloadly.io/)** (or AltStore) on Windows, plug in your iPhone via USB, drag `MobileForgeGo.ipa` into Sideloadly, and click **Start**.
5. On your iPhone: **Settings → General → VPN & Device Management** → Trust your Apple ID, and enable **Developer Mode** if prompted.

## Option B: Install via TestFlight (Apple Developer Account — no USB cable needed)

1. In [App Store Connect](https://appstoreconnect.apple.com), create an iOS app with a unique Bundle ID (e.g. `com.yourname.mobileforgego`) and create an App Store Connect API Key (`.p8`).
2. Add 4 GitHub repository secrets:
   - `APPLE_TEAM_ID`
   - `APP_STORE_CONNECT_ISSUER_ID`
   - `APP_STORE_CONNECT_API_KEY_ID`
   - `APP_STORE_CONNECT_API_KEY_BASE64`
3. Open **Actions → Deploy MobileForge Go to TestFlight → Run workflow** and enter your Bundle ID.
4. Open the **TestFlight** app on your iPhone and tap **Install**.

## Using MobileForge Go

1. Start MobileForge Studio on Windows (`npm start`).
2. Click **Run on iPhone** in the top bar.
3. Open **MobileForge Go** on your iPhone and tap **Scan Studio QR Code** (or enter the `http://192.168.x.x:4188/` URL).
4. Tap the floating **ϟ** button in the top-right corner at any time to **Reload**, **Reset App State**, or **Disconnect**.
