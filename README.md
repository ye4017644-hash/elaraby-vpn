# ELARABY VPN

**Languages:** English | [العربية](README.ar.md) | [Русский](README.ru.md)

An open-source, **client-only** VPN application powered by [`sing-box`](https://github.com/SagerNet/sing-box).

> **Important Notice:** ELARABY VPN is strictly a client application. It does not provide, host, or manage any servers or infrastructure; users supply their own configurations or subscription links.

## Platform Roadmap
1. **Android:** Primary focus for Phase 1 (V1).
2. **Windows:** Planned for a subsequent phase, with the core (`engine/`) isolated from day one to work across both platforms without rewriting business logic.

## V1 Scope
- Import configurations via:
  - Direct URI link
  - QR code scan
  - Manual entry
  - Subscription links
- Profile management (add, edit, delete, switch active profile, update subscriptions).
- Real, stable VPN connection powered by `sing-box`.
- Encrypted local storage for profiles and settings.
- Zero traffic or user activity logging.
- Dark UI with **ELARABY** identity reflecting real connection state only (no fake speeds, locations, or statistics).
- Built-in multi-language support from V1: **Arabic (full RTL)**, **English**, and **Russian**.

## Project Structure
- `app/lib/` — Application UI, feature modules, and design system.
- `app/lib/l10n/` — Separate localization (i18n) files for Arabic, English, and Russian.
- `app/android/` — Native Android integration (`VpnService` and `libbox`).
- `engine/` — Application core (models, URI/subscription parser, `sing-box` config generator, encrypted storage, runtime abstraction, and standalone unit tests).
- `docs/` — Internal project documentation (currently maintained in Arabic): phase plan, architecture, security/privacy policy, and third-party notices.

## Documentation
- [Phase 1 Plan (Arabic)](docs/phase1-plan.md)
- [Technical Architecture (Arabic)](docs/architecture.md)
- [Security & Privacy Policy (Arabic)](docs/security-privacy.md)
- [Third-Party Notices](docs/THIRD_PARTY_NOTICES.md)

## License
This project is open source and licensed under the **GNU General Public License v3.0 (GPL-3.0)**. See [`LICENSE`](LICENSE) and [`docs/THIRD_PARTY_NOTICES.md`](docs/THIRD_PARTY_NOTICES.md) for details.
