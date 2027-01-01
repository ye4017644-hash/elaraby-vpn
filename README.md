# ELARABY VPN

**Languages:** English | [العربية](README.ar.md) | [Русский](README.ru.md)

An open-source, **client-only** VPN application for Android and Windows, built with Flutter and powered by **Xray-core** (`libXray` on Android, official `xray.exe` and `wintun.dll` on Windows).

> **Important:** ELARABY VPN is a client application only. It does not provide, host, or manage any servers. You import your own configurations or subscription links from a provider of your choice.

## Status

Public release **v0.1.0** is available for **Android (arm64-v8a)** and **Windows (x64)**:
- [Download v0.1.0 on GitHub Releases](https://github.com/ye4017644-hash/elaraby-vpn/releases/tag/v0.1.0)
- [Product Page](https://ye4017644-hash.github.io/elaraby-vpn/)

## Features

- Import profiles from subscription links, single profile URIs, and Xray JSON configurations.
- Supported protocols: **VLESS, VMess, Trojan, Shadowsocks, and Hysteria2**.
- **Android:** Native Kotlin `VpnService` with TUN routing, ongoing notification timer, and auto-reconnect when switching servers.
- **Windows:** Switch between **System Proxy** and full-device **TUN** mode (`Wintun`), with Xray configs passed through memory (`stdin`) so plaintext configs are not written to disk.
- Profile and subscription management: add, edit, delete, switch the active profile, and refresh subscriptions.
- Subscription details shown as received from your provider (remaining days and data usage, including unlimited plans).
- Real TCP latency checks per server, a "test all" action, and one-tap server switching from the home screen. UDP-based protocols show as not applicable instead of a fake number.
- Encrypted local storage for profiles and settings using **AES-256-GCM**, with key protection via **Android Keystore** on Android and **Windows DPAPI** on Windows.
- Zero traffic or user-activity logging. The interface displays only real connection states and live session duration.
- Optional device ID for subscription providers that limit the number of devices. It is off by default, generated locally by the app, and stored encrypted. **Note:** Some subscriptions return an empty server list until you enable sending the device ID in Settings and import again.
- Arabic (full RTL), English, and Russian interface, with light and dark themes.

## Project Structure

- `app/lib/`: Flutter application, UI screens, feature modules, and design system.
- `app/lib/l10n/`: Localization files for Arabic, English, and Russian.
- `app/android/`: Native Android integration (Kotlin `VpnService`, TUN interface, and `libXray` bridge).
- `app/windows/`: Native Windows integration (C++ DPAPI storage, System Proxy, Job Object lifecycle, admin elevation for TUN, `xray.exe`, and `wintun.dll`).
- `engine/`: Platform-independent core in Dart (models, URI/subscription/JSON parsers, Xray config builder and validator, encrypted storage, and unit tests).
- `docs/`: Product page, architecture notes, privacy policies, and third-party notices.

## Documentation

- [Security and Privacy Policy (Arabic)](docs/security-privacy.md)
- [Privacy Policy (Russian)](docs/privacy-policy.ru.md)
- [Technical Architecture (Arabic)](docs/architecture.md)
- [Phase 1 Plan (Arabic, historical)](docs/phase1-plan.md)
- [Third-Party Notices](docs/THIRD_PARTY_NOTICES.md)

## License

This project is open source and licensed under the **GNU General Public License v3.0 (GPL-3.0)**. See [`LICENSE`](LICENSE) and [`docs/THIRD_PARTY_NOTICES.md`](docs/THIRD_PARTY_NOTICES.md) for details.
