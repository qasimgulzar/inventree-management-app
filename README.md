# PhotoSync

A small Android-focused Flutter utility for cataloguing product photos. It connects to a
parts (inventory) REST API, shows you exactly which products are missing an image, and lets
you capture or pick a photo for each one — compressed to WebP and uploaded in a couple of
taps.

> **One job:** find parts with no photo → take a photo → upload it.

---

## Features

- **Device-persisted connection settings** — base URL + auth token, stored with
  `shared_preferences`.
- **First-run onboarding** — Settings opens automatically until a URL and token are saved.
- **Parts grid** — `GET /api/part/`, sorted by name, rendered as a responsive photo grid.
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
        SettingsUI["SettingsScreen<br/>settings_screen.dart"]
        PartsUI["PartsScreen + _PartTile<br/>parts_screen.dart"]
    end

    subgraph Data["Model & data access"]
        direction TB
        SettingsModel["AppSettings<br/>settings.dart"]
        Api["PartsApi<br/>api.dart"]
        PartModel["Part<br/>api.dart"]
    end

    subgraph Device["Device / plugins"]
        direction TB
        Prefs[("SharedPreferences")]
        Picker["image_picker"]
        Compress["flutter_image_compress"]
    end

    Backend[("Parts REST API<br/>Token auth")]

    Start -->|load| SettingsModel
    SettingsModel <-->|read / write| Prefs
    Start -->|configured| PartsUI
    Start -->|not configured| SettingsUI
    SettingsUI -->|save| SettingsModel
    SettingsUI -->|"Test = GET /api/part/"| Api
    PartsUI -->|"list + upload"| Api
    PartsUI -->|camera / gallery| Picker
    PartsUI -->|WebP encode| Compress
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
    Check -->|No — first run| Settings["SettingsScreen<br/>firstRun = true"]
    Settings --> Validate{URL + token valid?}
    Validate -->|No| Settings
    Validate -->|Yes| Save[Save to SharedPreferences]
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

1. **Start gate** (`main.dart`) loads saved settings. Not configured → Settings screen
   (first-run mode). Configured → Parts screen.
2. **Parts screen** lists parts, applies the missing-image filter and search, and renders
   tiles. Thumbnails are fetched from the backend with the auth header attached.
3. **Capture flow** — tapping a tile opens a camera/gallery sheet, compresses the image to
   WebP, shows a preview dialog, then uploads it via multipart `PATCH`.
4. **Result** — the returned part replaces the old one in the list, so the tile updates and
   the missing-image count drops.

---

## Backend API contract

The app expects a Django-REST-style parts API authenticated with token auth
(`Authorization: Token <token>`).

| Operation | Method & path | Notes |
|-----------|---------------|-------|
| List parts | `GET {BASE_URL}/api/part/` | Accepts a plain JSON array **or** a paginated `{"results": [...]}` envelope. 60 s timeout. |
| Upload image | `PATCH {BASE_URL}/api/part/{pk}/` | `multipart/form-data` with a single field named `image` (`image/webp`, filename `part_{pk}_{timestamp}.webp`). 120 s timeout. |

**Expected part object** (extra fields are ignored):

```json
{
  "pk": 42,
  "name": "Hex bolt M8",
  "thumbnail": "/media/parts/42.thumbnail.webp",
  "image": "/media/parts/42.webp"
}
```

- `name` falls back to `full_name` if absent.
- `thumbnail` may be an absolute URL or a path relative to `BASE_URL`.
- Only the **first page** is read from paginated responses (no cursor following).

---

## Tech stack

| Area | Choice |
|------|--------|
| Framework | Flutter (Material 3, seed color `indigo`) |
| Language | Dart, SDK `>=3.4.0 <4.0.0` |
| HTTP | [`http`](https://pub.dev/packages/http) `^1.2.0`, `http_parser` `^4.0.2` |
| Storage | [`shared_preferences`](https://pub.dev/packages/shared_preferences) `^2.3.0` |
| Image acquisition | [`image_picker`](https://pub.dev/packages/image_picker) `^1.1.2` |
| Image compression | [`flutter_image_compress`](https://pub.dev/packages/flutter_image_compress) `^2.3.0` |
| Lints | `flutter_lints` `^4.0.0` |
| Platform | Android only (`applicationId com.photosync.photosync`) |

---

## Requirements

- Flutter SDK with Dart ≥ 3.4.
- An Android device or emulator.
- A running parts backend with a valid API token.

---

## Getting started

```bash
flutter pub get
flutter devices       # confirm a device/emulator is attached
flutter run
```

On first launch you'll land on **Settings**:

1. **Base URL** — e.g. `https://inventory.example.com` (must be `http://` or `https://`).
2. **Auth Token** — paste the token; a leading `Token ` prefix is stripped automatically.
3. Tap **Test** to verify connectivity, then **Save**.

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
├── settings.dart         # AppSettings model + SharedPreferences persistence
├── settings_screen.dart  # URL/token form, Test + Save
├── api.dart              # Part model, PartsApi (list + multipart upload)
└── parts_screen.dart     # Grid, filter/search, capture → compress → confirm → upload
test/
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

---

## Testing

```bash
flutter test
flutter analyze
```

The existing test boots the app with empty preferences and asserts a `MaterialApp` and
`Scaffold` render. Real coverage of the API/upload flow would need a mock server.

---

## Security notes

- The auth token is stored **in plaintext** in `SharedPreferences`. On a rooted/compromised
  device it is recoverable. Consider `flutter_secure_storage` for higher-assurance deployments.
- `android:usesCleartextTraffic="true"` is enabled, so **plain `http://` URLs are allowed**.
  Prefer HTTPS in production and tighten this if the backend is always TLS.
- No token expiry/refresh logic — a stale token surfaces as a `401` in the error UI.

---

## Troubleshooting

| Symptom | Likely cause |
|---------|--------------|
| "Connection failed" | Wrong URL, backend down, or `http` blocked on a hardened network. |
| `401` / "List failed (401…)" | Invalid or expired token. Re-paste in Settings. |
| Blank thumbnails everywhere | Backend not serving `/media/...` or paths not resolving against the base URL. |
| "Could not open camera/gallery" | Camera/gallery permission denied at OS level. |
| Upload slow / times out | Large originals over a weak connection; the request allows up to 120 s. |

---

## See also

- [`SPECIFICATION.md`](SPECIFICATION.md) — functional and technical specification with
  requirement IDs and acceptance criteria.
