# Synq 🌌

A high-performance, peer-to-peer local network sharing & remote control application engineered with a **Flutter** frontend and a custom **Rust** core.

Synq operates completely offline over local Wi-Fi, LAN, or Mobile Hotspot—delivering encrypted messaging, file & folder transfers, code snippet sharing, and an Android-to-PC wireless trackpad without external servers or cloud routing.

---

## ✨ Key Features (v2.0.0)

* **Instant Session Joining (OTP, QR & Deep Links):** Host a room with a 6-digit OTP and scannable `synq://join` QR code. Join via manual OTP, in-app QR scanner, or Android camera deep-link.
* **Mobile Hotspot Support:** Works over Wi-Fi, Ethernet LAN, and Mobile Hotspot—including allowing the hotspot-sharing device itself to host or join sessions.
* **Android Wireless Trackpad:** Control connected Windows/desktop cursors from Android with relative motion, tap-to-click, double-click, long-press right-click, drag lock, two-finger scroll, speed control, and multi-PC target switching.
* **End-to-End Encrypted Local Transport:** AES-256-GCM encrypted payloads over raw TCP sockets handled by the Rust core engine (`flutter_rust_bridge`).
* **Zero-Latency Code & Text Sync:** Paste 50,000+ character code blocks in `CODE` mode, target specific recipients for private messages, delete messages for everyone, and toggle clipboard auto-save.
* **File & Folder Sharing:** Send multiple files or entire folders with drag-and-drop on desktop and in-app viewing/opening on mobile and desktop.
* **Static Dark Neon Connectivity Wallpapers:** Clean, distraction-free static Dark and Light Mode wallpapers for Home and Chat screens paired with liquid-glass UI elements and adaptive desktop window sizing.

---

## 🛠️ Architecture

* **Frontend:** Flutter / Dart (`frontend/`)
* **Backend / Networking / Input:** Rust (`core_engine/` via `flutter_rust_bridge`)
* **Target Platforms:** Android, Windows (macOS / Linux / iOS compatible)

---

## 🚀 Getting Started

### Prerequisites
* [Flutter SDK](https://docs.flutter.dev/get-started/install) (3.x+)
* [Rust Toolchain](https://www.rust-lang.org/tools/install) (`cargo`, `rustc`)
* Android NDK + `cargo-ndk` (for building Android native libraries)

### Build & Run
1. Clone the repository:
   ```bash
   git clone https://github.com/nageswarkallakuri2007-hub/Synq-workspace.git
   cd Synq-workspace
   ```
2. Build the Rust core engine:
   ```bash
   cd core_engine
   cargo build --release
   # For Android (.so libraries):
   cargo ndk -t armeabi-v7a -t arm64-v8a -t x86_64 -o ../frontend/android/app/src/main/jniLibs build --release
   ```
3. Run or build the Flutter app:
   ```bash
   cd ../frontend
   flutter pub get
   flutter run
   # Release builds:
   flutter build apk --release
   flutter build windows --release
   ```

---

## 🤝 Contributing

Contributions are welcome! To contribute to Synq:
1. Fork the repository and create a feature branch (`git checkout -b feat/your-feature`).
2. Keep Rust core changes in `core_engine/src/` and Flutter UI changes in `frontend/lib/`.
3. Run checks before opening a Pull Request:
   ```bash
   cd core_engine && cargo check
   cd ../frontend && flutter analyze lib/main.dart && flutter test
   ```
4. Open a Pull Request describing your changes and tested platforms.

---

## 👥 Contributors

* **Nageswar Kallakuri** ([@nageswarkallakuri2007-hub](https://github.com/nageswarkallakuri2007-hub)) — Creator & Maintainer (`nageswarkallakuri2007@gmail.com`)
