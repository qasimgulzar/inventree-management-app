# PhotoSync

A small Android-focused Flutter utility for cataloguing product photos. It connects to a
parts (inventory) REST API, shows you exactly which products are missing an image, and lets
you capture or pick a photo for each one — compressed to WebP and uploaded in a couple of
taps.

> **One job:** find parts with no photo → take a photo → upload it.

---

## Features

- **Sign in with username & password** — exchanges credentials for an InvenTree API token
  (`GET /api/user/me/token/`), with a legacy `POST /api/user/token/` fallback. Pasting an
  API token is still available as an alternative.
- **InvenTree branding** — official logo plus a blue/tan/cream palette sampled from it.
- **Device-persisted connection settings** — base URL, username, and auth token, stored with
  `shared_preferences`.
- **First-run onboarding** — the login screen opens automatically until a URL and token are saved.
- **Parts grid** — `GET /api/part/`, sorted by name, rendered as a responsive photo grid.
- **Stock badges** — every tile shows `in_stock` (with units) or "Out of stock", plus the
  stock-item count in a tooltip.
- **"Only without image" filter** — on by default; a product counts as missing a photo when
  its thumbnail is null, empty, or the backend's blank-image sentinel
  (`/static/img/blank_image.thumbnail.png`).
- **Search** — case-insensitive substring match on the product name.
- **Camera or gallery** — `image_picker` bottom sheet per tile.
- **Automatic compression** — resize toward ~1280 px, WebP at quality 80, EXIF stripped,
  auto-rotated. Typical result is well under 100 KB.
- **Preview before upload** — confirmation dialog shows the compressed image and its size.
- **In-place update** — a successful upload replaces that tile immediately (green check mark).
- **Connection test** — Settings can ping the API and report "N products, M without image".
- **Pull-to-refresh / manual reload** and inline error states with retry.

---

## How it works

### Components

```mermaid
flowchart LR
    subgraph UI["UI layer (Material 3)"]
        direction TB
        Start["StartGate<br/>main.dart"]
        LoginUI["LoginScreen<br/>login_screen.dart"]
        SettingsUI["SettingsScreen<br/>settings_screen.dart"]
        PartsUI["PartsScreen + _PartTile<br/>parts_screen.dart"]
    end

    subgraph Data["Model & data access"]
        direction TB
        SettingsModel["AppSettings<br/>settings.dart"]
        Api["PartsApi<br/>api.dart"]
        Auth["AuthApi<br/>api.dart"]
        PartModel["Part<br/>api.dart"]
    end

    subgraph Device["Device / plugins"]
        direction TB
        Prefs[("SharedPreferences")]
        Picker["image_picker"]
        Compress["flutter_image_compress"]
    end

    Backend[("InvenTree REST API<br/>Token auth")]

    Start -->|load| SettingsModel
    SettingsModel <-->|read / write| Prefs
    Start -->|configured| PartsUI
    Start -->|not configured| LoginUI
    LoginUI -->|"username + password"| Auth
    LoginUI -->|save token| SettingsModel
    LoginUI -.->|"Use API token"| SettingsUI
    SettingsUI -->|save| SettingsModel
    SettingsUI -->|"Test = GET /api/part/"| Api
    PartsUI -->|"list + upload"| Api
    PartsUI -->|camera / gallery| Picker
    PartsUI -->|WebP encode| Compress
    Auth -->|"Basic auth → token"| Backend
    Api -->|"HTTP(S) + Authorization header"| Backend
    Api -.->|parse| PartModel
    PartsUI -.->|render| PartModel
```

### Startup flow

```mermaid
flowchart TD
    Launch([App launch]) --> Init[WidgetsFlutterBinding.ensureInitialized]
    Init --> Load["StartGate: AppSettings.load()"]
    Load --> Check{isConfigured?}
    Check -->|No — first run| Login["LoginScreen<br/>firstRun = true"]
    Login --> Creds{Username, password & URL valid?}
    Creds -->|No| Login
    Creds -->|Yes| Mint["AuthApi.login → token"]
    Mint --> Save[Save to SharedPreferences]
    Save --> Replace[pushReplacement]
    Replace --> Parts
    Check -->|Yes| Parts["PartsScreen"]
    Parts --> Fetch["GET /api/part/"]
    Fetch --> Filter["Filter: only-without-image + search"]
    Filter --> Grid[Responsive grid of part tiles]
```

### Capture → upload flow

```mermaid
sequenceDiagram
    autonumber
    actor Op as Operator
    participant PS as PartsScreen
    participant P as image_picker
    participant C as flutter_image_compress
    participant API as PartsApi
    participant B as Parts API

    Op->>PS: Tap part tile
    PS->>Op: Bottom sheet (Take photo / Gallery)
    Op->>PS: Choose source
    PS->>P: pickImage(source)
    P-->>PS: XFile (or cancel)
    PS->>C: compressWithFile (1280px, q80, WebP)
    C-->>PS: Uint8List webp
    PS->>Op: Preview dialog (image + size)
    Op->>PS: Upload
    PS->>API: uploadImage(pk, webp)
    API->>B: PATCH /api/part/{pk}/ (multipart "image")
    B-->>API: 2xx + updated Part
    API-->>PS: Part
    PS->>PS: Replace tile, update missing count
    PS->>Op: Snackbar "Uploaded ..."
```

1. **Start gate** (`main.dart`) loads saved settings. Not configured → **Login** screen
   (username/password); configured → Parts screen. Token entry remains reachable from Login
   ("Use an API token instead") and Settings.
2. **Parts screen** lists parts, applies the missing-image filter and search, and renders
   tiles. Thumbnails are fetched from the backend with the auth header attached.
3. **Capture flow** — tapping a tile opens a camera/gallery sheet, compresses the image to
   WebP, shows a preview dialog, then uploads it via multipart `PATCH`.
4. **Result** — the returned part replaces the old one in the list, so the tile updates and
   the missing-image count drops.

---

## Backend API contract

The app talks to InvenTree's REST API. Login uses HTTP Basic auth once to mint an API
token; every subsequent request uses token auth (`Authorization: Token <token>`).

| Operation | Method & path | Notes |
|-----------|---------------|-------|
| Obtain token | `GET {BASE_URL}/api/user/me/token/?name=PhotoSync` | Basic `username:password`. Returns `{"token": "..."}`. Falls back to legacy `POST /api/user/token/` (form fields) on `404`/`405`. 30 s timeout. |
| List parts | `GET {BASE_URL}/api/part/` | Accepts a plain JSON array **or** a paginated `{"results": [...]}` envelope. 60 s timeout. |
| Upload image | `PATCH {BASE_URL}/api/part/{pk}/` | `multipart/form-data` with a single field named `image` (`image/webp`, filename `part_{pk}_{timestamp}.webp`). 120 s timeout. |

**Expected part object** (extra fields are ignored):

```json
{
  "pk": 42,
  "name": "Hex bolt M8",
  "thumbnail": "/media/parts/42.thumbnail.webp",
  "image": "/media/parts/42.webp",
  "in_stock": 12,
  "stock_item_count": 3,
  "units": "pcs"
}
```

- `name` falls back to `full_name` if absent.
- `thumbnail` may be an absolute URL or a path relative to `BASE_URL`.
- `in_stock` is the total quantity on hand; `stock_item_count` is the number of stock items
  (shown in the badge tooltip); `units` is appended to the quantity when present.
- Only the **first page** is read from paginated responses (no cursor following).

---

## Tech stack

| Area | Choice |
|------|--------|
| Framework | Flutter (Material 3, InvenTree blue/tan/cream theme) |
| Language | Dart, SDK `>=3.4.0 <4.0.0` |
| HTTP | [`http`](https://pub.dev/packages/http) `^1.2.0`, `http_parser` `^4.0.2` |
| Storage | [`shared_preferences`](https://pub.dev/packages/shared_preferences) `^2.3.0` |
| Image acquisition | [`image_picker`](https://pub.dev/packages/image_picker) `^1.1.2` |
| Image compression | [`flutter_image_compress`](https://pub.dev/packages/flutter_image_compress) `^2.3.0` |
| Lints | `flutter_lints` `^4.0.0` |
| Branding | Official InvenTree logo (`assets/inventree_logo.png`), palette `#7E97D0` / `#D9B383` / `#F6F4E7` |
| Platform | Android only (`applicationId com.photosync.photosync`) |

---

## Requirements

- Flutter SDK with Dart ≥ 3.4.
- An Android device or emulator.
- A running InvenTree (or compatible) backend. Sign in with username/password, or paste an
  API token.

---

## Getting started

```bash
flutter pub get
flutter devices       # confirm a device/emulator is attached
flutter run
```

On first launch you'll land on the branded **Login** screen:

1. **Base URL** — e.g. `https://inventory.example.com` (must be `http://` or `https://`).
2. **Username** and **Password** → tap **Sign in**. The app mints an InvenTree API token and
   stores it.
3. Prefer a token? Tap **Use an API token instead**, paste it (a leading `Token ` prefix is
   stripped), then **Test** → **Save**. The same option lives in Settings later.

---

## Building a release APK

```bash
flutter build apk --release
# → build/app/outputs/flutter-apk/app-release.apk
```

> The release build is currently signed with the **debug** signing config
> (`android/app/build.gradle.kts`). Add a real signing config before distributing.

If you're recreating platform scaffolding from scratch:

```bash
flutter create . --platforms=android --org com.photosync --project-name photosync
```

---

## Project structure

```
lib/
├── main.dart             # App root, theme, first-run StartGate
├── theme.dart            # InvenTree palette + Material theme
├── login_screen.dart     # InvenTree-branded username/password sign-in
├── settings.dart         # AppSettings model + SharedPreferences persistence
├── settings_screen.dart  # URL/token form, Test + Save, sign-in shortcut
├── api.dart              # Part model, PartsApi (list + upload), AuthApi (login)
└── parts_screen.dart     # Grid with stock badges, capture → compress → upload
assets/
└── inventree_logo.png    # Official InvenTree logo
test/
├── part_model_test.dart  # Stock parsing/formatting
└── widget_test.dart      # Smoke test: app boots to a Scaffold
android/                  # Android host project
```

> `.widget_preview/` is an IDE-generated preview scaffold and is git-ignored — it is not
> part of the app.

---

## Configuration reference

| Setting | Stored key | Normalization |
|---------|-----------|----------------|
| Base URL | `base_url` | Trims whitespace and trailing `/` |
| Auth token | `auth_token` | Trims whitespace, strips leading `Token ` (case-insensitive) |
| Username | `username` | Trimmed; used to prefill the login form |

---

## Testing

```bash
flutter test
flutter analyze
```

The tests cover the app boot path (empty preferences → Login) and the `Part` stock
parsing/formatting. Real coverage of the login and upload flows would need a mock server.

---

## Security notes

- The auth token and username are stored **in plaintext** in `SharedPreferences`. On a
  rooted/compromised device they are recoverable. Consider `flutter_secure_storage` for
  higher-assurance deployments.
- Username/password login uses HTTP Basic once to mint a token. It requires basic auth to be
  enabled on the server; users with MFA must use an API token instead.
- `android:usesCleartextTraffic="true"` is enabled, so **plain `http://` URLs are allowed**.
  Prefer HTTPS in production and tighten this if the backend is always TLS.
- No token expiry/refresh logic — a stale token surfaces as a `401` in the error UI.

---

## Troubleshooting

| Symptom | Likely cause |
|---------|--------------|
| "Connection failed" | Wrong URL, backend down, or `http` blocked on a hardened network. |
| "Invalid username or password…" | Bad credentials; basic auth disabled (`INVENTREE_BASIC_AUTH_ENABLED=False`); or MFA enforced — use an API token instead. |
| `401` / "List failed (401…)" | Invalid or expired token. Re-paste in Settings. |
| Blank thumbnails everywhere | Backend not serving `/media/...` or paths not resolving against the base URL. |
| "Could not open camera/gallery" | Camera/gallery permission denied at OS level. |
| Upload slow / times out | Large originals over a weak connection; the request allows up to 120 s. |

---

## See also

- [`SPECIFICATION.md`](SPECIFICATION.md) — functional and technical specification with
  requirement IDs and acceptance criteria.
