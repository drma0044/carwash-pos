# Carwash POS

[العربية](README.ar.md)

An open-source point of sale and loyalty system for car washes. It is Arabic-first, right-to-left, and also available in English.

[![CI](https://github.com/drma0044/carwash-pos/actions/workflows/ci.yml/badge.svg)](https://github.com/drma0044/carwash-pos/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-green.svg)](LICENSE)

| Active orders | Services | Cart |
|---|---|---|
| <img src="docs/screenshots/orders.png" width="240" alt="Active orders screen"> | <img src="docs/screenshots/services.png" width="240" alt="Services screen"> | <img src="docs/screenshots/cart.png" width="240" alt="Cart screen"> |

The screenshots use demo data.

## What it does

**Cashier app (Android, Flutter)**
- Orders with several cars, two vehicle sizes, discounts and tax
- PDF invoices in Arabic, shared through the WhatsApp app already installed on the phone
- Separate prices and invoice numbers for each branch
- Reports with CSV export, customer list, customer ratings, and a trash with restore
- Staff sign in with a PIN. Each employee is tied to one phone, and an admin can release or block it

**Loyalty cards (Cloudflare Worker)**
- Customers join from a QR code at the door and add the card to Apple Wallet or Google Wallet
- Each visit adds one star when the customer scans the cashier's code, which changes every 30 seconds
- Five stars earn a free wash

**Rating page** (Firebase Hosting): a short form customers open from a link.

## How it fits together

```
Customer phone ──► Cloudflare Worker ──► WalletWallet API (wallet passes)
                        │
Cashier app ────────────┤
                        ├──► Firestore
                        └──► FCM (staff notifications)
```

| Path | Contents |
|---|---|
| `lib/`, `test/`, `android/` | Cashier and admin app |
| `loyalty_worker/` | Staff sign-in, loyalty API and customer pages |
| `rating_web/` | Rating page |
| `firestore.rules` | Database access rules |
| `business.json`, `tools/` | Business details and the script that applies them |

## Setup

You need Flutter 3.35.2, Node.js 22.19 or later, the Firebase CLI, and accounts on Firebase, Cloudflare and [WalletWallet](https://walletwallet.dev).

1. **Create a Firebase project** with a Firestore database, then connect the app:
   ```bash
   dart pub global activate flutterfire_cli
   flutterfire configure --platforms=android
   ```
2. **Enter your business details once** in `business.json`: name, phone, branches, map locations, links, Firebase web settings and Turnstile site key. Then run:
   ```bash
   node tools/configure.mjs
   ```
   The script checks the values and copies them to the app, the loyalty server and the web pages. Run it again after every change. Replace `assets/images/logo.png` and the images in `loyalty_worker/public/img/` and `rating_web/` with your own.

   Add from 1 to 20 branches. The demo has two, `north` and `south`: remove one, or copy one and give it a new ID and invoice prefix. Choose the IDs before you start working, because orders, invoices and loyalty cards are stored under them. The tests use the two demo branches, so run them before you change `business.json`.
3. **Deploy the rules and the rating page:**
   ```bash
   firebase deploy --only firestore:rules,hosting
   ```
   Deploy the rules again if you add a branch.
4. **Create the first admin.** Download a service account key from Firebase and keep it outside this folder:
   ```bash
   cd loyalty_worker
   npm install
   npm run create-admin -- /path/to/service-account.json
   ```
5. **Deploy the Worker:**
   ```bash
   npx wrangler secret put FIREBASE_SERVICE_ACCOUNT
   npx wrangler secret put WALLETWALLET_API_KEY
   npx wrangler secret put TURNSTILE_SECRET
   npx wrangler deploy
   ```
6. **Run the app:**
   ```bash
   flutter pub get
   flutter run
   ```

Before you distribute an APK, add your own signing key in `android/app/build.gradle.kts`. The project uses the debug key.

## Tests

```bash
flutter analyze && flutter test
cd loyalty_worker && npm run test:unit   # no emulator needed
cd loyalty_worker && npm test            # needs the Firebase CLI and Java 25 or later
```

## Known limits

- PINs have four digits and are stored as plain text. Only admins can read them through the rules, and the server limits wrong attempts.
- Phone numbers are not verified by SMS.
- A star is not linked to an invoice. Each one is recorded with the employee and branch.
- The app uses Omani rials. Loyalty sign-up accepts mobile numbers from the six GCC countries.

## Contributing and license

See [CONTRIBUTING.md](CONTRIBUTING.md) and [SECURITY.md](SECURITY.md).

The code is under the [MIT License](LICENSE). The IBM Plex Sans Arabic and Tajawal fonts are under the SIL Open Font License, included in `assets/fonts/`.
