# Synq 🌌

A high-performance, peer-to-peer local network sharing application engineered with a **Flutter** frontend and a custom **Rust** core. 

Synq breaks away from flat, traditional UI design by introducing a VisionOS-style spatial environment. It features custom-built GPU-driven liquid glass shaders, 3D z-axis parallax interactions, and zero-latency data synchronization across desktop and mobile.

## ✨ Core Features

*   **Physical Spatial UI:** Native Flutter implementation of WebGL-style optical refraction. The UI uses stacked backdrop filters and calculated gradients to simulate actual physical glass thickness and dynamic rim lighting.
*   **3D Parallax & Radar Physics:** UI elements physically tilt and track pointer interactions in 3D space using `Matrix4` transformations. The environment features a custom 3D starfield particle engine that reacts to scroll physics.
*   **Rust Networking Engine:** The heavy lifting is handled by a hyper-optimized Rust backend. It uses raw TCP sockets for 254-IP network sweeps, establishing P2P connections without relying on external servers or cloud routing.
*   **Zero-Latency Code Sync:** Designed specifically for developers. The text engine bypasses native OS spellcheck and autocorrect algorithms when in `CODE` mode, allowing 50,000+ character blocks to paste instantly without dropping frames.
*   **Smart Clipboard Drafting:** Synq detects clipboard changes upon window focus and silently drafts them into your input field for review, rather than aggressively broadcasting your clipboard to the room.
*   **Dynamic Theme Engine:** Seamless interpolation between Deep Space (Dark) and Frosted (Light) themes via a floating, unified scrub bar.

## 🛠️ Architecture

*   **Frontend:** Flutter / Dart
*   **Graphics:** Impeller (Custom `FragmentProgram` / GLSL Shaders)
*   **Backend / Sockets:** Rust (`flutter_rust_bridge`)
*   **Target Platforms:** Windows, Android, iOS, macOS

## 🚀 Getting Started

### Prerequisites
*   [Flutter SDK](https://docs.flutter.dev/get-started/install) (latest stable)
*   [Rust Toolchain](https://www.rust-lang.org/tools/install) (`cargo`, `rustc`)
*   `flutter_rust_bridge_codegen`

### Installation
1. Clone the repository:
   ```bash
   git clone [https://github.com/nageswarkallakuri2007-hub/Synq-workspace.git](https://github.com/nageswarkallakuri2007-hub/Synq-workspace.git)
   cd Synq-workspace