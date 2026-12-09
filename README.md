# InventreeManager

A small Flutter utility for Android and iOS that catalogues product photos. It connects to a
parts (inventory) REST API, shows you exactly which products are missing an image, and lets
you capture or pick a photo for each one — compressed to WebP and uploaded in a couple of
taps.

> **Core loop:** find parts with no photo → take a photo → upload it. Also: create new
> parts with an optional photo, category, parameter values, and KiCad-assisted symbols and
> footprints.

---

## Features

- **Sign in with username & password** — exchanges credentials for an InvenTree API token
  (`GET /api/user/me/token/`), with a legacy `POST /api/user/token/` fallback. Pasting an
  API token is still available as an alternative.
- **InvenTree branding** — official logo plus a blue/tan/cream palette sampled from it.
- **Multiple servers** — each server is saved as an address + API token (usernames and
  passwords are never stored). Switch servers from the parts screen without signing in
  again, and add more servers while already signed in.
- **Remembered server addresses** — addresses used before appear as suggestions on the
  login screen, even after their server entry is removed. Stored with
  `shared_preferences`.
- **First-run onboarding** — the login screen opens automatically until one server is saved.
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
- **Add parts** — FAB opens a create form: name (required), description, IPN, optional
  category (searchable tree), and optional parameter values.
- **KiCad-backed Symbol/Footprint parameters** — the backend's `Symbol` and `Footprint`
  parameters render as dropdowns populated from bundled metadata for **every** KiCad symbol
  and footprint library. Resistor and Capacitor filter to their own parts (e.g. `Device:R` +
  `R_*` footprints such as `Resistor_SMD:R_0805_2012Metric`); **Other** lists every
  non-resistor/capacitor symbol and footprint (about 22.8k symbols and 14.3k footprints)
  through a searchable picker. **Enter manually…** accepts any text when nothing matches.
  Works offline.
- **Parameter values** — `Symbol`/`Footprint`/`Value` rows are always shown: at form load
  the app creates any of those templates that are missing on the server
  (`POST /api/parameter/template/`). Category templates and ad-hoc templates render as
  text, switch, or choice rows. Values are written to the existing (or just-created)
  templates.
- **Photo at creation** — camera/gallery with the same WebP pipeline; the image travels in
  the same multipart create request, so a failed create leaves no partial part.
- **Connection test** — the server form (Settings → Servers, or Add server) can ping the API
  and report "N products, M without image"; adding a server must pass this check first.
- **Pull-to-refresh / manual reload** and inline error states with retry.

---

## Screenshots

Captured on Android (Pixel emulator) against a live InvenTree server.

| Parts grid | Photo source | Upload preview | Server switcher |
|---|---|---|---|
| <img src="docs/screenshots/01-parts.png" width="220"> | <img src="docs/screenshots/02-photo-source.png" width="220"> | <img src="docs/screenshots/03-upload.png" width="220"> | <img src="docs/screenshots/04-server-switcher.png" width="220"> |
| "Only without image" filter, search, and the Add part FAB | Pick a tile to take a photo or choose from the gallery | Compressed WebP (45 KB) previewed before uploading | Switch, add, or manage servers from the app bar |

| Manage servers | Add server | API token form | Add part |
|---|---|---|---|
| <img src="docs/screenshots/05-servers.png" width="220"> | <img src="docs/screenshots/06-add-server.png" width="220"> | <img src="docs/screenshots/07-server-token.png" width="220"> | <img src="docs/screenshots/08-add-part.png" width="220"> |
| Saved servers with the active one marked; only addresses and tokens are stored | Choose username & password sign-in or a pasted API token | Test the connection before connecting; the token field is masked | Create a part with category, KiCad Symbol/Footprint/Value, and an optional photo |

---

## How it works

### Components

```mermaid
flowchart LR
    subgraph UI["UI layer (Material 3)"]
        direction TB
        Start["StartGate<br/>main.dart"]
        LoginUI["LoginScreen<br/>login_screen.dart"]
        ServersUI["ServersScreen<br/>servers_screen.dart"]
        ServerForm["ServerFormScreen<br/>servers_screen.dart"]
        PartsUI["PartsScreen + _PartTile<br/>parts_screen.dart"]
        AddUI["AddPartScreen<br/>add_part_screen.dart"]
    end

    subgraph Data["Model & data access"]
        direction TB
        Registry["ServerRegistry + SavedServer<br/>server_registry.dart"]
        SettingsModel["AppSettings<br/>settings.dart"]
        Api["PartsApi / CategoriesApi / ParametersApi<br/>api.dart"]
        Auth["AuthApi<br/>api.dart"]
        PartModel["Part + PartCategory + ParameterTemplate<br/>api.dart"]
        Kicad["KicadDataset<br/>kicad.dart"]
    end

    subgraph Device["Device / plugins"]
        direction TB
        Prefs[("SharedPreferences")]
        Picker["image_picker"]
        Compress["flutter_image_compress"]
        Asset[("assets/kicad/<br/>kicad_libraries.json.gz")]
    end

    Backend[("InvenTree REST API<br/>Token auth")]

    Start -->|load| Registry
    Registry <-->|"one JSON blob"| Prefs
    Registry -.->|active server| SettingsModel
    Start -->|"active server"| PartsUI
    Start -->|"no server"| LoginUI
    LoginUI -->|"username + password"| Auth
    LoginUI -->|"upsert + activate"| Registry
    LoginUI -.->|"Use API token"| ServerForm
    ServersUI -->|"switch / edit / remove"| Registry
    ServersUI -->|push| ServerForm
    ServersUI -->|"sign in again"| LoginUI
    ServerForm -->|"Test = GET /api/part/"| Api
    ServerForm -->|"upsert + activate"| Registry
    PartsUI -->|"list + upload"| Api
    PartsUI -->|"DNS menu: switch / add"| Registry
    PartsUI -->|gear| ServersUI
    PartsUI -->|"FAB +"| AddUI
    AddUI -->|"create part + parameters"| Api
    AddUI -->|"load metadata"| Kicad
    Kicad -.->|read| Asset
    PartsUI -->|camera / gallery| Picker
    PartsUI -->|WebP encode| Compress
    AddUI -->|camera / gallery| Picker
    AddUI -->|WebP encode| Compress
    Auth -->|"Basic auth → token"| Backend
    Api -->|"HTTP(S) + Authorization header"| Backend
    Api -.->|parse| PartModel
    PartsUI -.->|render| PartModel
    AddUI -.->|render| PartModel
```

### Startup flow

```mermaid
flowchart TD
    Launch([App launch]) --> Init[WidgetsFlutterBinding.ensureInitialized]
    Init --> Load["StartGate: ServerRegistry.load()<br/>(migrates legacy keys)"]
    Load --> Check{Active server?}
    Check -->|No — first run / none saved| Login["LoginScreen<br/>firstRun = true"]
    Login --> Creds{Username, password & URL valid?}
    Creds -->|No| Login
    Creds -->|Yes| Mint["AuthApi.login → token"]
    Mint --> Save["registry.upsert + activate<br/>address + token only"]
    Save --> Replace[pushReplacement]
    Replace --> Parts
    Check -->|Yes| Parts["PartsScreen (active server)"]
    Parts --> Fetch["GET /api/part/"]
    Fetch --> Filter["Filter: only-without-image + search"]
    Filter --> Grid[Responsive grid of part tiles]
```

### Server switching flow

```mermaid
sequenceDiagram
    autonumber
    actor Op as Operator
    participant PS as PartsScreen
    participant R as ServerRegistry
    participant SP as SharedPreferences
    participant API as PartsApi

    Op->>PS: Tap DNS icon → pick a saved server
    PS->>R: activate(baseUrl)
    R->>SP: save JSON blob (activeUrl)
    PS->>PS: rebuild PartsApi + clear grid
    PS->>API: listParts()
    API-->>PS: parts for the new server
    PS->>Op: Grid reloaded (AppBar stays put)

    Op->>PS: Tap DNS icon → Add server…
    PS->>Op: Sign in or API token chooser
    Op->>PS: Complete login / token form (connection tested)
    PS->>R: new server upserted + activated on success
    PS->>API: listParts() for the new server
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

### Add part flow

```mermaid
sequenceDiagram
    autonumber
    actor Op as Operator
    participant PS as PartsScreen
    participant AP as AddPartScreen
    participant KD as KicadDataset
    participant B as InvenTree API
    participant PA as PartsApi

    Op->>PS: Tap FAB "+"
    PS->>AP: push AddPartScreen
    AP->>KD: load bundled metadata
    AP->>B: GET categories + parameter templates
    Op->>AP: Name, description, IPN, category, component type
    Op->>AP: Resistor/Capacitor → Symbol/Footprint dropdown options (ki_fp_filters)
    Op->>AP: Parameter values, optional photo (WebP)
    Op->>AP: Save
    AP->>PA: createPart (multipart, optional image)
    PA->>B: POST /api/part/
    B-->>PA: created Part (pk)
    AP->>B: PATCH/POST parameter values (incl. Symbol/Footprint)
    AP-->>PS: pop(AddPartResult)
    PS->>Op: Insert tile + "Added ..." snackbar
```

1. **Start gate** (`main.dart`) loads the server registry. No active server → **Login**
   screen (username/password, with remembered-address suggestions); an active server → the
   Parts screen for it. Token entry remains reachable from Login ("Use an API token instead").
2. **Servers** — the AppBar DNS menu switches servers or adds one (sign-in or token); the
   gear opens the Servers screen to edit, re-authenticate, or remove servers. Adding a server
   activates it immediately, and switching reloads the grid in place.
3. **Parts screen** lists parts, applies the missing-image filter and search, and renders
   tiles. Thumbnails are fetched from the backend with the auth header attached.
4. **Capture flow** — tapping a tile opens a camera/gallery sheet, compresses the image to
   WebP, shows a preview dialog, then uploads it via multipart `PATCH`.
5. **Result** — the returned part replaces the old one in the list, so the tile updates and
   the missing-image count drops.
6. **Add part** — the FAB opens the create form; saving posts one multipart request with the
   optional photo, then writes the parameter values (including Symbol/Footprint), and
   returns the new part to the grid.

---

## Backend API contract

The app talks to InvenTree's REST API. Login uses HTTP Basic auth once to mint an API
token; every subsequent request uses token auth (`Authorization: Token <token>`).

| Operation | Method & path | Notes |
|-----------|---------------|-------|
| Obtain token | `GET {BASE_URL}/api/user/me/token/?name=InventreeManager` | Basic `username:password`. Returns `{"token": "..."}`. Falls back to legacy `POST /api/user/token/` (form fields) on `404`/`405`. 30 s timeout. |
| List parts | `GET {BASE_URL}/api/part/` | Accepts a plain JSON array **or** a paginated `{"results": [...]}` envelope. 60 s timeout. |
| Upload image | `PATCH {BASE_URL}/api/part/{pk}/` | `multipart/form-data` with a single field named `image` (`image/webp`, filename `part_{pk}_{timestamp}.webp`). 120 s timeout. |
| Create part | `POST {BASE_URL}/api/part/` | `multipart/form-data`: `name` (required), optional `description`, `IPN`, `category`, `copy_category_parameters=true`, and an optional `image` (WebP). 120 s timeout. |
| List categories | `GET {BASE_URL}/api/part/category/` | Follows pagination (`next`). Fields: `pk`, `name`, `parent`, `parameters` (template pks). |
| Parameter templates | `GET {BASE_URL}/api/parameter/template/` | All pages; rows use `name`, `units`, `checkbox`, `choices`, `enabled`. |
| Part parameter values | `GET/POST {BASE_URL}/api/parameter/`, `PATCH {BASE_URL}/api/parameter/{pk}/` | Payload `{template, model_type:"part", model_id, data}`; unique per part + template. |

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
| KiCad data | Full metadata for the public KiCad symbol and footprint libraries (`assets/kicad/kicad_libraries.json.gz`, ~0.7 MB gzipped) generated by `tool/generate_kicad_dataset.py`; © KiCad contributors, CC-BY-SA 4.0 with exception |
| Lints | `flutter_lints` `^4.0.0` |
| Branding | Official InvenTree logo (`assets/inventree_logo.png`) used for the launcher icon (adaptive on Android 8+) and the native splash screen; palette `#7E97D0` / `#D9B383` / `#F6F4E7` |
| Platform | Android + iOS host projects (`applicationId`/bundle id `com.photosync.photosync`); CI publishes an APK and an unsigned IPA |

---

## Requirements

- Flutter SDK with Dart ≥ 3.4.
- An Android device or emulator; macOS + Xcode for local iOS builds.
- Installing the release IPA requires re-signing it with an Apple ID or developer certificate.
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
   stripped), then **Test** → **Connect**. The same form is available later from the AppBar
   DNS menu (**Add server…**) and **Manage servers…**.

Remembered addresses appear behind the DNS button inside the Base URL field; picking one
fills the URL only — credentials are never prefilled.

---

## Building release apps

```bash
flutter build apk --release
# → build/app/outputs/flutter-apk/app-release.apk

flutter build ios --release --no-codesign
# → build/ios/iphoneos/Runner.app (zip into Payload/ for an .ipa)
```

The Android release build uses a stable release key when these environment variables point at
a keystore (CI sets them from repository secrets — see below); otherwise it falls back to debug
signing for local use:

| Variable | Meaning |
|---|---|
| `ANDROID_KEYSTORE_PATH` | Path to the `.jks` keystore |
| `ANDROID_KEYSTORE_PASSWORD` | Keystore password |
| `ANDROID_KEY_ALIAS` | Key alias |
| `ANDROID_KEY_PASSWORD` | Key password |

> Keep the keystore safe: losing it means future releases cannot update installed apps.
> The iOS build is unsigned and must be re-signed (Xcode, Sideloadly, AltStore) to install.

### Automated releases (GitHub Actions)

Every push to `main` runs `.github/workflows/release.yml`:

- **android** (Ubuntu): analyze, test, build the release APK (signed with the release key
  from repository secrets when `ANDROID_KEYSTORE_BASE64` is set), upload it.
- **ios** (macOS): build the unsigned iOS app with `--no-codesign` and package it as an `.ipa`.
- **publish**: download both artifacts and create a GitHub Release tagged
  `v{version}-build.{run_number}` containing
  `inventreemanager-v{version}-build.{run_number}.apk` and
  `inventreemanager-v{version}-build.{run_number}-unsigned.ipa`.

The version name comes from `pubspec.yaml`; the Android `versionCode` and iOS build number are
the Actions run number, so each release updates cleanly over the previous one. The APK signing
key is constant across runs, so installs update in place instead of requiring an uninstall.

Signing secrets (set once per repository):

| Secret | Contents |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | `base64 < release.jks` |
| `ANDROID_KEYSTORE_PASSWORD` | Keystore password |
| `ANDROID_KEY_ALIAS` | Key alias |
| `ANDROID_KEY_PASSWORD` | Key password |

Without those secrets the workflow still succeeds, producing debug-signed APKs (and every run
gets a new debug key, so such builds cannot update each other).

If you're recreating platform scaffolding from scratch:

```bash
flutter create . --platforms=android,ios --org com.photosync --project-name photosync
```

**Regenerating the icon and splash screen** (after changing `assets/inventree_logo.png` or the
`flutter_launcher_icons` / `flutter_native_splash` config in `pubspec.yaml`):

```bash
dart run flutter_launcher_icons        # Android mipmaps + adaptive icon, iOS AppIcon set
dart run flutter_native_splash:create  # Android launch theme (+ Android 12 splash), iOS LaunchScreen
```

The generated files under `android/app/src/main/res/` and `ios/Runner/` are committed, so a
plain `flutter build` needs neither tool.

---

## Project structure

```
lib/
├── main.dart             # App root, theme, first-run StartGate
├── theme.dart            # InvenTree palette + Material theme
├── login_screen.dart        # InvenTree-branded username/password sign-in + saved hosts
├── settings.dart            # AppSettings value object (base URL + token) + normalization
├── server_registry.dart     # Saved servers, active server, known hosts, legacy migration
├── servers_screen.dart      # Servers list (switch/edit/remove) + ServerFormScreen (add/edit)
├── api.dart                 # Part/category/parameter models + Parts/Categories/Parameters/Auth APIs
├── kicad.dart               # KiCad dataset loader, wildcard filtering, component types
├── photo_utils.dart         # Shared WebP compression helper
├── add_part_screen.dart     # Add part form (photo, category, parameter dropdowns)
└── parts_screen.dart        # Grid, capture → upload, Add Part FAB, server switcher
assets/
├── inventree_logo.png    # Official InvenTree logo
└── kicad/
    └── kicad_libraries.json.gz  # Generated KiCad symbol/footprint metadata (offline autofill)
tool/
└── generate_kicad_dataset.py  # Regenerates assets/kicad/kicad_libraries.json.gz
test/
├── part_model_test.dart       # Stock parsing/formatting
├── kicad_dataset_test.dart    # Dataset load, wildcard matching, variant filtering
├── add_part_screen_test.dart  # Form validation, KiCad field visibility
├── server_registry_test.dart  # Migration, upsert/activate/remove, persistence, corrupt JSON
├── login_screen_test.dart     # Saved-host picker fills URL only (no credentials)
└── widget_test.dart           # Smoke test: app boots to a Scaffold
.github/
└── workflows/release.yml   # CI: test + APK/IPA builds + GitHub Release on main
docs/
└── screenshots/          # App screenshots embedded in this README
android/                  # Android host project
ios/                      # iOS host project (info.plist permissions, unsigned CI builds)
```

> `.widget_preview/` is an IDE-generated preview scaffold and is git-ignored — it is not
> part of the app.

**Regenerating the KiCad dataset:** `python3 tool/generate_kicad_dataset.py` (needs `git` and
network; it shallow-clones the public kicad-symbols/kicad-footprints repos). The generated
JSON is gzipped and committed, so builds and the app run offline. Only names, descriptions,
keywords, and footprint metadata are bundled — no symbol graphics. KiCad libraries are
© KiCad contributors, licensed CC-BY-SA 4.0 with exception.

---

## Configuration reference

All connection data lives in one `SharedPreferences` key, `server_registry_v2`, as JSON:

```json
{
  "servers": [
    {"url": "https://inventory.example.com", "token": "abc123"},
    {"url": "https://lab.example.com", "token": "def456"}
  ],
  "activeUrl": "https://inventory.example.com",
  "knownHosts": [
    "https://inventory.example.com",
    "https://lab.example.com",
    "https://retired.example.com"
  ]
}
```

| Field | Meaning | Normalization |
|-------|---------|---------------|
| `servers[].url` | Server base URL | Trim whitespace and trailing `/` |
| `servers[].token` | Long-lived API token for that server | Trim; strip leading `Token ` (case-insensitive) |
| `activeUrl` | Server currently in use | Must match a saved server, otherwise the first server is used |
| `knownHosts` | Addresses offered as login suggestions (kept after a server is removed) | Normalized, deduplicated |

- Usernames and passwords are never written to disk.
- Legacy single-server keys (`base_url`, `auth_token`, `username`) are migrated on first launch
  and then deleted.
- Removing a server deletes its token but keeps its address in `knownHosts`.
- The last saved server's token is plaintext, like every other `SharedPreferences` value.

---

## Testing

```bash
flutter test
flutter analyze
```

The tests cover the app boot path (empty preferences → Login), `Part` stock
parsing/formatting, parameter-template parsing (including string-encoded `choices`),
KiCad dataset picker filtering (type-aware symbols/footprints), Add Part form validation,
the Symbol/Footprint dropdowns with type switching and manual entry, server-registry
migration/upsert/activate/remove persistence, and the login screen's saved-host picker.
Real coverage of the login, create, and upload flows would need a mock backend.

---

## Security notes

- Each server's API token is stored **in plaintext** in `SharedPreferences`. On a
  rooted/compromised device they are recoverable. Consider `flutter_secure_storage` for
  higher-assurance deployments.
- Usernames and passwords are **never persisted** — only exchanged once for a token.
- Username/password login uses HTTP Basic once to mint a token. It requires basic auth to be
  enabled on the server; users with MFA must use an API token instead.
- `android:usesCleartextTraffic="true"` (Android) and `NSAllowsArbitraryLoads` (iOS) are
  enabled, so **plain `http://` URLs are allowed** on both platforms. Prefer HTTPS in
  production and tighten this if the backend is always TLS.
- No token expiry/refresh logic — a stale token surfaces as a `401` in the error UI.

---

## Troubleshooting

| Symptom | Likely cause |
|---------|--------------|
| "Connection failed" | Wrong URL, backend down, or `http` blocked on a hardened network. |
| "Invalid username or password…" | Bad credentials; basic auth disabled (`INVENTREE_BASIC_AUTH_ENABLED=False`); or MFA enforced — use an API token instead. |
| `401` / "List failed (401…)" | Invalid or expired token. Update it in the Servers screen (Edit, or Sign in again). |
| Blank thumbnails everywhere | Backend not serving `/media/...` or paths not resolving against the base URL. |
| "Could not open camera/gallery" | Camera/gallery permission denied at OS level. |
| Upload slow / times out | Large originals over a weak connection; the request allows up to 120 s. |

---

## See also

- [`SPECIFICATION.md`](SPECIFICATION.md) — functional and technical specification with
  requirement IDs and acceptance criteria.
