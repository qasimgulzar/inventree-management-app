# InventreeManager — Specification

Status: As-built, including Add Part (FR-17–FR-24) and multi-server support (FR-25–FR-28).
Version: 1.4.5

## Revision history

| Version | Date | Change |
|---------|------|--------|
| 1.0.0 | 2026-12-08 | As-built: settings, username/password login, parts grid, stock badges, image upload. |
| 1.1.0 | 2026-12-08 | Added Add Part specification: optional photo, optional category, parameter values, KiCad R/C symbol and footprint autofill. |
| 1.2.0 | 2026-12-08 | KiCad selection now uses the backend's `Symbol`/`Footprint` parameters as type-filtered dropdowns with manual entry; no extra templates are created. |
| 1.3.0 | 2026-12-08 | Bundled dataset expanded to every KiCad symbol/footprint library (gzipped); the "Other" type lists all non-R/C symbols and footprints via a searchable picker. |
| 1.4.0 | 2026-12-08 | Multi-server: a registry of saved servers (address + API token only), remembered addresses on Login, add/switch/remove servers while signed in, and one-time migration from the legacy single-server keys. |
| 1.4.1 | 2026-12-08 | Renamed the app to InventreeManager (Android label, in-app titles, release naming, token label). Package name and `applicationId` are unchanged, so existing installs and data persist. |
| 1.4.2 | 2026-12-08 | Added iOS platform support: host project with camera/photo-library usage strings and display name; CI now publishes an unsigned IPA alongside the APK. |
| 1.4.3 | 2026-12-08 | Missing `Symbol`/`Footprint`/`Value` parameter templates are now created on the backend when the Add part form loads, instead of their rows being omitted. |
| 1.4.4 | 2026-12-09 | CI releases are signed with a stable release key from repository secrets (no more per-run debug keys), and the Android `versionCode`/iOS build number now come from the Actions run number so releases update in place. |
| 1.4.5 | 2026-12-09 | The official InvenTree logo is now the Android/iOS launcher icon (adaptive on Android 8+) and the native splash screen, generated with `flutter_launcher_icons` and `flutter_native_splash`. |

---

## 1. Purpose

InventreeManager is a mobile utility that helps an operator complete a product-photo catalogue.
Given a parts/inventory backend that already knows every product, InventreeManager identifies the
products that still lack an image and provides a fast capture → compress → upload workflow
for each one.

This document specifies the system's behavior as implemented, the external API contract it
depends on, the image-processing rules, and the acceptance criteria for each feature.

---

## 2. Scope

### In scope
- Storing multiple server profiles (base URL + auth token) on the device, with one active.
- Remembering previously used server addresses as login suggestions.
- Authenticating to a token-protected parts REST API, by username/password or API token.
- Adding, switching, editing, and removing servers at any time.
- Retrieving and displaying the parts list.
- Detecting and filtering products that have no image.
- Searching the list by product name.
- Capturing a photo via camera or gallery.
- Compressing/encoding the photo to WebP.
- Previewing and uploading the image to the correct part.
- Creating parts with an optional photo, category, parameter values, and KiCad-assisted
  symbol/footprint selection for resistors and capacitors (FR-17–FR-24).

### Out of scope
- Editing or deleting parts (after creation, only the image can be changed).
- Stock quantity, supplier, pricing, or BOM data entry during creation.
- KiCad symbol graphics rendering or footprint preview.
- Multi-page pagination beyond the first page.
- Offline mode / upload queueing.
- Saving usernames or passwords; only server addresses and API tokens are persisted.
- User accounts, roles, or backend-side permissions (handled by the API token).
- Web or desktop targets.
- iOS code signing and App Store distribution (CI publishes unsigned IPAs).
- Batch upload of multiple images in one action.

---

## 3. Glossary

| Term | Meaning |
|------|---------|
| **Part** | A product record in the backend, identified by an integer `pk`. |
| **Blank image** | A part whose `thumbnail` is null, empty, or equals `/static/img/blank_image.thumbnail.png`. |
| **Server profile** | A saved base URL + API token pair (`SavedServer`). |
| **Active server** | The profile currently in use; its parts are shown on the Parts screen. |
| **Known host** | A remembered address offered as a login suggestion; kept after its profile is removed. |
| **Registry** | The persisted `ServerRegistry`: all profiles, the active address, and known hosts. |
| **Token** | The API credential sent as `Authorization: Token <token>`. |
| **Category** | Part category in the backend (`/api/part/category/`); a part may have zero or one. |
| **Parameter template** | Backend definition of a named field (`/api/parameter/template/`), e.g. "Voltage". |
| **Part parameter** | A template instantiated with a value on a part (`/api/parameter/`). |
| **KiCad dataset** | Bundled metadata for every public KiCad symbol and footprint library. |
| **Component type** | UI classification: Resistor, Capacitor, or Other; filters the Symbol/Footprint parameter dropdowns. |

---

## 4. System overview

### 4.1 Architecture (component graph)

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

### 4.2 Components

| Component | File | Responsibility |
|-----------|------|----------------|
| App root | `lib/main.dart` | Material app, theme, first-run routing (`_StartGate` over `ServerRegistry`). |
| Theme | `lib/theme.dart` | InvenTree palette (blue/tan/cream) and Material 3 theme. |
| Login UI | `lib/login_screen.dart` | InvenTree-branded username/password sign-in; remembered-address picker; token fallback link. |
| Settings model | `lib/settings.dart` | `AppSettings` value object (base URL, token) with normalization helpers. |
| Server registry | `lib/server_registry.dart` | `SavedServer` + `ServerRegistry`: persistence, active server, known hosts, legacy migration. |
| Servers UI | `lib/servers_screen.dart` | `ServersScreen` (switch/edit/remove/add) and `ServerFormScreen` (address + token form with Test). |
| API client | `lib/api.dart` | `AuthApi` (credential → token), `Part`/`PartCategory`/`ParameterTemplate`/`PartParameter` models, `PartsApi` (list, upload, create), `CategoriesApi`, `ParametersApi`. |
| Parts UI | `lib/parts_screen.dart` | Grid with stock badges, filter/search, capture pipeline, upload, FAB to Add Part, server switcher. |
| Add Part UI | `lib/add_part_screen.dart` | Create-part form: photo, name/description/IPN, category picker, component type, parameter rows (Symbol/Footprint dropdowns). |
| KiCad data | `lib/kicad.dart` | Loads the bundled dataset; type-aware symbol/footprint picker lists. |
| Photo helper | `lib/photo_utils.dart` | Shared WebP compression used by both upload and create flows. |

### 4.3 Technology

- Flutter with Material 3; InvenTree theme (seed `#7E97D0`, primary `#4A69A8`, cream surface).
- Official InvenTree logo at `assets/inventree_logo.png`; it is also the launcher icon
  (adaptive on Android 8+, `#F6F4E7` background) and the native splash image on both
  platforms, generated by `flutter_launcher_icons` / `flutter_native_splash`.
- Dart SDK `>=3.4.0 <4.0.0`.
- Dependencies: `http`, `http_parser`, `shared_preferences`, `image_picker`,
  `flutter_image_compress`.
- Bundled KiCad metadata at `assets/kicad/kicad_libraries.json.gz` (gzipped JSON, generated by
  `tool/generate_kicad_dataset.py`; dev-time Python 3; not needed at build or runtime).
- KiCad data © KiCad contributors, licensed CC-BY-SA 4.0 with exception.
- Android and iOS host projects; `applicationId`/bundle id `com.photosync.photosync`;
  iOS CI builds are unsigned (see §13).

### 4.4 Startup and first-run flow

```mermaid
flowchart TD
    Launch([App launch]) --> Init[WidgetsFlutterBinding.ensureInitialized]
    Init --> Load["StartGate: ServerRegistry.load()"]
    Load --> Stored{server_registry_v2 present?}
    Stored -->|No| Migrate["Migrate legacy base_url/auth_token<br/>(remember host, delete legacy keys)"]
    Stored -->|Yes| Parse[Parse JSON blob]
    Migrate --> Parse
    Parse --> Active{Active server exists?}
    Active -->|No — first run / empty| Login["LoginScreen<br/>firstRun = true"]
    Login --> Creds{Username, password & URL valid?}
    Creds -->|No| Login
    Creds -->|Yes| Mint["AuthApi.login → token"]
    Mint --> Upsert["registry.upsert + activate<br/>(address + token only)"]
    Upsert --> Replace[pushReplacement]
    Replace --> Parts
    Active -->|Yes| Parts["PartsScreen (active server)"]
    Parts --> Fetch["GET /api/part/"]
    Fetch --> Filter["Filter: only-without-image + search"]
    Filter --> Grid[Responsive grid of part tiles + stock badges]
```

### 4.5 Username/password login sequence

```mermaid
sequenceDiagram
    autonumber
    actor Op as Operator
    participant LS as LoginScreen
    participant A as AuthApi
    participant B as InvenTree API
    participant R as ServerRegistry
    participant SP as SharedPreferences

    Op->>LS: Enter Base URL, Username, Password
    opt Remembered address picked
        LS-->>Op: DNS button lists known hosts; tap fills URL only
    end
    Op->>LS: Tap Sign in
    LS->>A: login(baseUrl, username, password)
    A->>B: GET /api/user/me/token/ (Basic auth)
    alt newer InvenTree
        B-->>A: 200 {"token": "..."}
    else legacy server (404/405)
        A->>B: POST /api/user/token/ (form credentials)
        B-->>A: 200 {"token": "..."}
    end
    A-->>LS: token (or ApiException)
    LS->>R: upsert(SavedServer(url, token)) + activate(url)
    R->>SP: save JSON blob
    LS-->>Op: pushReplacement → PartsScreen (first run) / pop(settings)
```

### 4.6 Server form test & save sequence

```mermaid
sequenceDiagram
    autonumber
    actor Op as Operator
    participant SF as ServerFormScreen
    participant API as PartsApi
    participant B as InvenTree API
    participant R as ServerRegistry
    participant SP as SharedPreferences

    Op->>SF: Enter Base URL + Auth Token
    Op->>SF: Tap Test
    SF->>API: listParts()
    API->>B: GET /api/part/
    B-->>API: parts (or error)
    API-->>SF: List<Part> / ApiException
    SF->>Op: "Connected: N products, M without image" (or failure)
    Op->>SF: Tap Connect (add) / Save (edit)
    opt Adding a new server
        SF->>API: listParts() — connection must succeed
        API-->>SF: ok before saving
    end
    SF->>R: upsert(SavedServer(url, token))
    SF->>R: activate(url) when adding or already active
    R->>SP: save JSON blob
    SF-->>Op: pop(settings)
```

### 4.6.1 Server switching and add-while-signed-in sequence

```mermaid
sequenceDiagram
    autonumber
    actor Op as Operator
    participant PS as PartsScreen
    participant R as ServerRegistry
    participant SP as SharedPreferences
    participant API as PartsApi

    Op->>PS: AppBar DNS menu → tap a saved server
    alt Already active
        PS-->>Op: no-op
    else Other server
        PS->>R: activate(baseUrl)
        R->>SP: save JSON blob
        PS->>PS: rebuild PartsApi, clear grid
        PS->>API: listParts()
        API-->>PS: parts for the new server
        PS-->>Op: grid reloaded
    end

    Op->>PS: DNS menu → Add server…
    PS-->>Op: Sign in / API token chooser
    Op->>PS: Complete login or token form (connection tested)
    PS->>R: new server upserted + activated
    PS->>API: listParts() for the new server
    PS-->>Op: grid reloaded
```

### 4.7 Capture → compress → upload sequence

```mermaid
sequenceDiagram
    autonumber
    actor Op as Operator
    participant PS as PartsScreen
    participant P as image_picker
    participant C as flutter_image_compress
    participant API as PartsApi
    participant B as InvenTree API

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

### 4.8 Tile upload state machine

```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> Picking: tap tile
    Picking --> Idle: cancel
    Picking --> Compressing: image chosen
    Compressing --> Idle: compress failed
    Compressing --> Preview: WebP ready
    Preview --> Idle: Cancel
    Preview --> Uploading: Upload confirmed
    Uploading --> Done: 2xx response
    Uploading --> Idle: non-2xx / timeout
    Done --> Idle: tile updated
```

### 4.9 Add Part sequence

```mermaid
sequenceDiagram
    autonumber
    actor Op as Operator
    participant PS as PartsScreen
    participant AP as AddPartScreen
    participant KD as KicadDataset
    participant C as flutter_image_compress
    participant API as Categories/ParametersApi
    participant B as InvenTree API
    participant PA as PartsApi

    Op->>PS: Tap FAB "+"
    PS->>AP: push AddPartScreen
    AP->>KD: load metadata (bundled asset)
    AP->>API: listCategories(), templates()
    API->>B: GET /api/part/category/, /api/parameter/template/
    B-->>API: categories, templates
    Op->>AP: Fill name/description/IPN, pick category & component type
    Op->>AP: Pick Symbol → footprint options follow ki_fp_filters
    Op->>AP: Add parameter values (Symbol, Footprint, Value + category/ad-hoc)
    Op->>AP: Optionally pick photo (camera/gallery)
    AP->>C: compressToWebp(path)
    C-->>AP: WebP bytes
    Op->>AP: Tap Save
    AP->>PA: createPart(fields + optional image, multipart POST)
    PA->>B: POST /api/part/
    alt 2xx
        B-->>PA: created Part (pk)
        PA-->>AP: Part
        AP->>API: listForPart(pk), PATCH/POST values
        API->>B: /api/parameter/...
        AP-->>PS: pop(new Part)
        PS->>Op: Insert tile + snackbar "Added"
    else 4xx/5xx or timeout
        B-->>PA: error
        PA-->>AP: ApiException
        AP->>Op: Inline/snackbar error, form retained, no part created
    end
```

### 4.10 Add Part form flow

```mermaid
flowchart TD
    Open([Tap FAB +]) --> Load["Load categories, templates, KiCad dataset"]
    Load --> Form["Form: photo, name, description, IPN"]
    Form --> Type{Component type}
    Type -->|Resistor| RSym[Symbol options = resistor symbols]
    Type -->|Capacitor| CSym[Symbol options = capacitor symbols]
    Type -->|Other| NoKicad[Symbol options = non-R/C only]
    RSym --> PickSym[Symbol defaults to Device:R]
    CSym --> PickSym2[Symbol defaults to Device:C]
    PickSym --> FpFilter[Footprint options follow ki_fp_filters]
    PickSym2 --> FpFilter
    FpFilter --> Params["Parameter rows: Symbol, Footprint, Value + category/ad-hoc"]
    NoKicad --> Params
    Params --> Save{Name non-empty?}
    Save -->|No| Form
    Save -->|Yes| Post["POST /api/part/ (multipart, optional image)"]
    Post -->|2xx| WriteParams[Write parameter values]
    WriteParams --> Done[pop with Part → grid refresh]
    Post -->|error| Keep[Keep form + photo, show error]
```

---

## 5. Actors and primary use cases

| Actor | Use case |
|-------|----------|
| Operator (single user) | Configure connection; browse missing-photo products; photograph/upload images. |
| Parts backend | Source of truth for parts; stores uploaded images; enforces token auth. |

**Primary flow (UC-1):** Launch → (first run) configure → see missing products → tap a
product → capture/pick → preview → confirm → see the tile update.

**Secondary flows:**
- UC-2: Manage connection mid-session: switch servers from the AppBar menu, or add/edit/
  remove servers in the Servers screen.
- UC-3: Search/filter the grid; toggle "Only without image".
- UC-4: Refresh the list (pull-to-refresh or reload button).
- UC-5: Test the connection before saving.
- UC-6: Add a part with optional photo, category, parameter values, and KiCad-assisted
  symbol/footprint selection.

**Secondary-flow detail (UC-6):** Parts → FAB "+" → fill the form (photo optional, name
required) → optionally pick a category and component type → Symbol/Footprint parameters
offer type-filtered KiCad options (or manual text) → fill remaining parameter values → Save
→ the part is created and appears in the grid.

---

## 6. Functional requirements

Each requirement lists behavior and acceptance criteria (AC). All requirements are as-built.

### FR-1 — Persist the server registry
The app stores a registry of server profiles and the active address on the device and reuses
them on subsequent launches. Usernames and passwords are never stored.
- One `SharedPreferences` key, `server_registry_v2`, holds a JSON blob:
  `{"servers":[{"url","token"}],"activeUrl","knownHosts":[...]}`.
- Base URL is normalized by trimming whitespace and removing trailing `/`; token by trimming
  and stripping a leading `Token ` (case-insensitive).
- Duplicate addresses are merged (last write wins); entries with an empty URL or token are
  dropped on load; a stale `activeUrl` falls back to the first server.
- On first run after upgrading, legacy keys `base_url`/`auth_token` are migrated into a
  profile (the URL also becomes a known host) and `base_url`, `auth_token`, and `username`
  are deleted.
- AC: After a successful sign-in/Save, killing and relaunching opens the active server's
  Parts screen directly. A pre-upgrade install reopens signed in with its existing token.

### FR-2 — First-run gating
- On launch, the registry is loaded asynchronously; a spinner is shown meanwhile.
- If no active server is saved → **Login** screen in first-run mode, with remembered
  addresses offered as suggestions.
- Otherwise → Parts screen for the active server.
- In first-run mode, a successful login **replaces** the current route with the Parts screen
  so Back does not return to Login.
- An "Use an API token instead" link opens the server form in add mode; a successful
  **Connect** replaces the route the same way.
- Removing the last server while on the Servers screen returns to Parts, which replaces
  itself with the first-run Login screen.

### FR-3 — Server form validation
- Base URL is required and must parse as `http`/`https` with a non-empty host; otherwise an
  inline error is shown.
- Auth token is required after normalization.
- AC: Saving with an invalid URL (e.g. `ftp://x` or empty) is blocked and the field shows an
  error message; no registry write occurs.

### FR-4 — Connection test
- "Test" validates the form, then calls `GET /api/part/` with the entered URL and token.
- On success: snackbar `Connected: {N} products, {M} without image.`
- On failure: snackbar `Connection failed: {error}` (red).
- Test, Save/Connect, and the sign-in shortcut are disabled while a request is in flight.
- When **adding** a server, Connect first runs this test and only saves/activates the server
  if it succeeds. Editing an existing server does not require a test before Save.

### FR-5 — Parts listing
- `GET {BASE_URL}/api/part/` with headers `Authorization: Token <token>` and
  `Accept: application/json`, 60 s timeout.
- Response may be a JSON array or `{"results": [...]}`; anything else is an error.
- Parts are sorted by name (case-insensitive) for display.
- AC: A valid token yields a populated grid; a `401` shows the error state with Retry.

### FR-6 — Missing-image detection
- A part is "missing an image" when `thumbnail` is null, empty, or equals
  `/static/img/blank_image.thumbnail.png`.
- The "Only without image" switch defaults to **on** and gates the visible set.
- AC: With the filter on, only missing-image parts are listed; turning it off shows all
  parts (subject to search).

### FR-7 — Search
- Case-insensitive substring match on the part name.
- Empty query = no filtering. A clear button resets the field.
- Search and the missing-image filter compose (both must pass).

### FR-8 — Image capture
- Tapping a tile opens a bottom sheet listing the part (name + `PK {pk}`) and two actions:
  **Take photo** (camera) and **Choose from gallery**.
- Relies on `image_picker`; if the picker throws, a red snackbar is shown and no upload
  occurs.
- Cancelling the picker aborts the flow.
- AC: Selecting an image proceeds to compression; canceling does nothing.

### FR-9 — Image compression (WebP)
- Uses `FlutterImageCompress.compressWithFile` with:
  - target size ~1280 px (`minWidth`/`minHeight` = 1280),
  - `quality: 80`,
  - `format: CompressFormat.webp`,
  - `autoCorrectionAngle: true` (rotate per EXIF),
  - `keepExif: false` (metadata stripped).
- If compression yields null/empty bytes, the flow aborts with an error.
- AC: A typical phone photo produces a WebP well under 100 KB.

### FR-10 — Preview and confirm
- Before upload, a dialog shows the compressed image (height 260) and its size in KB.
- **Cancel** aborts; **Upload** proceeds.
- AC: No HTTP request is sent unless the user confirms.

### FR-11 — Upload
- `PATCH {BASE_URL}/api/part/{pk}/` as `multipart/form-data`, field `image`,
  filename `part_{pk}_{epochMillis}.webp`, content type `image/webp`, 120 s timeout.
- Success = any `2xx`; the response body is parsed into a `Part`.
- AC: On success, the tile shows the returned image (or its thumbnail) and a green check;
  snackbar reports the uploaded size.

### FR-12 — Post-upload state update
- The updated part replaces the matching item in the in-memory list (no full reload).
- The missing-image count derived from the list updates accordingly.
- If the filter is on, a part that now has an image disappears from the visible grid.

### FR-13 — Refresh and errors
- Manual reload button (disabled while loading) and pull-to-refresh both re-fetch the list.
- Initial load: spinner. Load error with empty list: error icon + message + Retry.
- Empty visible set: "Nothing to show 🎉".
- Network/API errors are surfaced via snackbar (red) or the inline error state.

### FR-14 — Thumbnail display
- Thumbnails resolve via `resolveUrl`: absolute URLs pass through; otherwise `BASE_URL` +
  leading-slash path.
- Images load with the auth header (thumbnails may be protected).
- Missing thumbnail → placeholder icon; load failure → broken-image icon.
- Loaded parts show a green check badge.

### FR-15 — Username/password login
- The Login screen collects Base URL, Username, and Password; all are required, and the URL
  must parse as `http`/`https` with a host.
- `AuthApi.login` requests a token with HTTP Basic auth:
  `GET {BASE_URL}/api/user/me/token/?name=InventreeManager`.
- If the server responds `404`/`405`, fall back to the legacy
  `POST {BASE_URL}/api/user/token/` with form fields `username`, `password`, `name`.
- `401`/`403` → user-facing error explaining bad credentials, disabled basic auth, or MFA
  (use an API token). Non-200 → `Login failed ({status}): {body[:300]}`.
- On success, the profile (URL + token) is upserted into the registry and activated; the app
  navigates to Parts (first run) or pops with the settings (add/re-authenticate flows).
- From the server form, "Sign in with username & password" opens Login and returns the new
  settings.
- AC: Valid credentials reach the Parts screen; invalid credentials show an inline error and
  nothing is written to the registry.

### FR-16 — Stock information on part cards
- `Part` parses `in_stock` (double, default 0), `stock_item_count` (int, default 0), and
  `units` (string, optional).
- Each tile overlays a badge on the image (bottom-left):
  - quantity > 0 → green `"{qty} {units} in stock"` (units omitted if blank);
  - quantity ≤ 0 → red "Out of stock".
- Quantities render as integers when whole, otherwise up to two decimals with trailing zeros
  trimmed.
- Hovering/long-pressing the badge shows `"{n} stock item(s)"`.
- AC: A part with `in_stock: 12, units: "pcs"` shows "12 pcs in stock"; a part with no stock
  fields shows "Out of stock".

### FR-17 — Add Part entry and form
- A floating action button ("+", tooltip "Add part") on the Parts screen pushes the
  Add Part screen.
- Form fields: Photo (optional), Name (required, trimmed), Description, IPN, Category,
  Component type, Parameters (always includes Symbol, Footprint, and Value when those
  templates exist).
- Save is disabled while a request is in flight; an empty/whitespace name blocks Save with an
  inline error.
- On success the screen pops with the created `Part`; the Parts screen inserts it into the
  in-memory list (sorted), updates counts, and shows `Added "{name}"`.
- Back/Cancel creates nothing and leaves the grid unchanged.
- AC: saving with only a name succeeds and the new part is visible after the screen closes.

### FR-18 — Category selection (optional)
- The picker fetches `GET /api/part/category/` (following all pages), rebuilds an indented
  tree from `parent` pks, and offers "No category" plus a search box.
- Default is **No category**. On save, the selected pk is sent as `category`;
  `copy_category_parameters: true` is always sent.
- Picker load errors show an inline message with Retry; creation without a category remains
  possible.
- AC: creating without touching the picker yields a part with an empty category; choosing a
  nested category sends its pk.

### FR-19 — Parameter values
- The Parameters section has three sources: the backend templates named **Symbol**,
  **Footprint**, and **Value** (always shown when present); templates assigned to the
  selected category (from the category's `parameters` pk list); and templates the user adds
  via **Add parameter** (searchable list of enabled templates, excluding rows already shown).
- Row rendering by template: Symbol/Footprint with a KiCad dropdown (FR-20/FR-22);
  `checkbox` → switch; non-empty `choices`/selection list → dropdown; otherwise a text field;
  `units` shown as a suffix.
- Empty values are not written. After the part is created, values are applied per template:
  - an existing part parameter (instantiated from the category) → `PATCH /api/parameter/{pk}/`;
  - otherwise → `POST /api/parameter/` with `{template, model_type:"part", model_id, data}`;
  - a 400 unique-constraint response falls back to a PATCH of the existing parameter.
- AC: a category with a "Voltage" template shows its row; a typed value is stored on the part.

### FR-20 — Component type and type-filtered Symbol/Footprint dropdowns
- A segmented control offers Resistor | Capacitor | Other (default Other).
- Choosing a category whose name contains "resistor" or "capacitor" (case-insensitive)
  preselects the matching type until the user overrides it.
- The Symbol and Footprint parameter rows are populated from the bundled dataset:
  - Symbol: Resistor → `Device:R*` symbols; Capacitor → capacitor symbols; Other → every
    symbol that is neither a resistor nor a capacitor (about 22.8k).
  - Footprint: options follow the chosen symbol's `ki_fp_filters` (e.g. `Device:R` → `R_*`);
    without a matching symbol, the R/C name filters for the selected type are used; Other →
    every footprint that is neither `R_*`/`Potentiometer*` nor `C_*`/`CP_*` (about 14.3k).
- Resistor and Capacitor render as dropdown menus. Because the Other lists contain tens of
  thousands of entries, Other renders as a field that opens a full-height searchable picker
  (search matches the `Library:Name` text).
- Every picker ends with **Enter manually…**, which opens a text dialog for any value (FR-22);
  a **—** entry clears the value. If the dataset is loading/failed, the helper explains the
  state and manual entry still works.
- Changing type keeps manually typed values but replaces dataset-backed values that no longer
  fit: the Symbol resets to `Device:R` / `Device:C` (or empty for Other) and an incompatible
  dataset footprint is cleared.
- `_HandSolder` and `_Pad` footprint variants are excluded from the pickers; they can still
  be entered manually.
- AC: Resistor lists only `R_*`/potentiometer footprints; Capacitor lists `C_*`/`CP_*`
  footprints; switching Resistor → Capacitor swaps `Device:R` for `Device:C` and clears a
  resistor footprint; Other offers all non-R/C symbols/footprints through the searchable
  picker (e.g. `Device:Crystal`).

### FR-21 — KiCad autofill dataset
- `assets/kicad/kicad_libraries.json.gz` bundles metadata only: all symbols (library, name,
  description, keywords, `ki_fp_filters`, component type) and all footprints (library, name,
  description, tags). No graphics are bundled; the committed JSON is gzipped (~10 MB raw,
  ~0.7 MB on disk).
- Device symbols named `R`/`R_*` are tagged resistor and `C`/`C_*` capacitor; every other
  symbol is tagged `other`.
- It is generated offline by `tool/generate_kicad_dataset.py` from shallow clones of the
  official `kicad-symbols` and `kicad-footprints` repositories; the generated file is
  committed so builds need neither Python nor network access.
- The dataset loads once via `rootBundle` and is gunzipped/parsed on first use. If
  loading/parsing fails, both pickers still allow manual entry and the helper explains that
  the libraries are unavailable.
- Dataset metadata cites the KiCad libraries and their CC-BY-SA 4.0 (with exception) license.
- AC: with the device offline, symbol and footprint pickers still populate; the app makes
  no runtime calls to KiCad.

### FR-22 — Persisting Symbol and Footprint parameters
- Values are written to the backend's **Symbol** and **Footprint** parameter
  templates (`model_type: part`, matched case-insensitively).
- When the Add part form loads, missing `Symbol`, `Footprint`, or `Value` templates are
  created on the backend (`POST /api/parameter/template/`, `model_type: "part"`) so their
  rows are always available. Creation requires template-add permission; if it fails (for
  example, a read-only token), the template stays missing and its row is omitted for this
  session.
- Dataset picks store `Device:{symbol}` and `{footprintLibrary}:{footprintName}`; manually
  entered text is stored verbatim. The **Value** template renders as a normal text row.
- AC: after saving a resistor with footprint `R_0805_2012Metric`, the part has
  `Footprint` = `Resistor_SMD:R_0805_2012Metric` and `Symbol` = `Device:R`.

### FR-23 — Optional component photo at creation
- The Photo section starts as an outlined placeholder ("Add photo") that opens the
  camera/gallery sheet (same options as FR-8). The chosen photo is compressed with the same
  rules as FR-9 (WebP, 1280 px, q80, EXIF stripped) and shown as a preview with **Replace**
  and **Remove**.
- The image travels in the same multipart `POST /api/part/` request (field `image`,
  `image/webp`). Creation is atomic: a failed request creates nothing.
- Saving without a photo is allowed.
- AC: a part created with a photo shows the image and green check in the grid immediately;
  a failed create leaves no part and keeps the form (including the photo) for retry.

### FR-24 — Add Part error handling
- Create success = any 2xx; the body is parsed into `Part`.
- 400: DRF field errors are surfaced inline where recognizable (name/category/IPN); otherwise
  a snackbar shows `body[:300]`. Form state is preserved.
- 403: "Missing permission to create parts (the API token may be read-only)."
- 401: "Session expired — sign in again." with a shortcut to the Servers screen / Login.
- Timeout 120 s → error snackbar; retry allowed.
- Once the part exists, re-saving edits it via `PATCH /api/part/{pk}/` and re-applies
  parameters; it never creates a duplicate.
- Parameter write failures leave the part created; a banner lists failed templates and offers
  Retry.
- AC: retrying after a simulated failure updates the same part rather than duplicating it.

### FR-25 — Remembered server addresses on Login
- `knownHosts` (normalized addresses) persists independently of server profiles.
- When at least one host is remembered, the Login Base URL field shows a DNS suffix button
  that opens a bottom sheet of addresses; tapping one fills the URL field only.
- Addresses are remembered on every successful sign-in or token add, and are kept when a
  server profile is removed.
- AC: after using a server once, signing out / removing it still leaves its address in the
  Login suggestions; selecting it never prefills a username, password, or token.

### FR-26 — Add a server while signed in
- Two entry points: the Parts AppBar DNS menu → **Add server…**, and Servers screen →
  **Add server**. Both show a chooser: **Sign in with username & password** or **Enter an
  API token**.
- Sign-in pushes the Login screen (token fallback available); the token path pushes the
  server form in add mode, where **Connect** requires a successful connection test.
- On success the profile is upserted, its address remembered, and **activated**; the UI
  returns to Parts and reloads the grid for the new server. Cancelling changes nothing.
- AC: a second, valid server can be added without leaving the Parts screen first, and the
  grid then shows that server's parts.

### FR-27 — Switch between servers
- The Parts AppBar DNS menu lists every saved server with a check on the active one, plus
  **Add server…** and **Manage servers…**.
- Selecting another server activates it, rebuilds the API client for its token, clears the
  grid, and reloads. Selecting the active server is a no-op.
- Switch controls are disabled while any tile upload is in progress.
- If the active profile disappears (e.g. removed elsewhere), Parts syncs to the new active
  server; if none remain it replaces itself with the first-run Login screen.
- AC: switching servers never asks for credentials and never shows the previous server's
  parts after the new list loads.

### FR-28 — Manage servers
- The Parts gear opens **Servers**: each row shows the address, a subtitle (`Active · API
  token stored` or `API token stored`), a check icon for the active server, and an overflow
  menu with **Edit**, **Sign in again**, and **Remove**.
- Tapping a row activates that server and returns to Parts.
- **Edit** opens the server form prefilled (token masked, reveal toggle); Save updates the
  profile. Duplicate addresses merge; if the active server's address changes, the edited
  address becomes active.
- **Sign in again** opens Login prefilled with that address; success replaces the stored
  token and activates the server.
- **Remove** confirms, deletes the profile and its token, and keeps the address in
  `knownHosts`. Removing the active server falls back to the first remaining server;
  removing the last server returns to Parts, which routes to the first-run Login screen.
- AC: all four actions update the persisted registry immediately; no username or password
  is ever written.

---

## 7. Data model

### 7.1 Part
| Field | Type | Source | Notes |
|-------|------|--------|-------|
| `pk` | int | `pk` | Required; identifier used in upload URL. |
| `name` | string | `name` ?? `full_name` ?? `''` | Display + search. |
| `thumbnail` | string? | `thumbnail` | Relative or absolute; used in grid. |
| `image` | string? | `image` | Full-size image URL; parsed but not shown in UI. |
| `inStock` | double | `in_stock` (default 0) | Total quantity on hand; shown on the tile. |
| `stockItemCount` | int | `stock_item_count` (default 0) | Number of stock items; badge tooltip. |
| `units` | string? | `units` | Appended to the quantity (e.g. "pcs"). |

Derived: `hasBlankImage` — true when thumbnail null/empty/sentinel; `stockLabel` — formatted
stock text; `formatQuantity` — integer/decimal formatting.

### 7.2 AppSettings
In-memory value object passed to the API clients; not persisted directly.

| Field | Type | Notes |
|-------|------|-------|
| `baseUrl` | string | Normalized: trimmed, trailing `/` removed. |
| `token` | string | Normalized: trimmed, leading `Token ` stripped. |

Derived: `isConfigured` — URL and token both non-empty.

### 7.2.1 SavedServer
| Field | Type | JSON key |
|-------|------|----------|
| `baseUrl` | string | `url` |
| `token` | string | `token` |

`toSettings()` yields the `AppSettings` used by the API clients.

### 7.2.2 ServerRegistry
| Field | Type | JSON key | Notes |
|-------|------|----------|-------|
| `servers` | `SavedServer[]` | `servers` | Unique by normalized address; entries with an empty URL or token are dropped on load. |
| `activeUrl` | string | `activeUrl` | Active server address; must match a profile or falls back to the first. |
| `knownHosts` | `string[]` | `knownHosts` | Login suggestions; deduplicated, kept after a profile is removed. |

Derived: `active` — the `SavedServer` matching `activeUrl` (or null); `isEmpty` — no profiles.

### 7.3 Persistence
All connection state lives in one `SharedPreferences` string key, `server_registry_v2`,
holding JSON as above. Values are plaintext; no encryption is applied. Every mutation rewrites
the whole blob in a single `setString` call.

Legacy keys `base_url`, `auth_token`, and `username` are read once for migration and then
removed. Usernames and passwords are never written.

### 7.4 PartCategory
| Field | Type | Source | Notes |
|-------|------|--------|-------|
| `pk` | int | `pk` | Sent as `category` on create. |
| `name` | string | `name` | Picker label; drives the component-type default. |
| `parent` | int? | `parent` | Used to rebuild the tree. |
| `parameters` | int[] | `parameters` | Template pks assigned to the category. |

### 7.5 ParameterTemplate
| Field | Type | Source | Notes |
|-------|------|--------|-------|
| `pk` | int | `pk` | Referenced by part parameters. |
| `name` | string | `name` | Row label; templates named "Symbol"/"Footprint" render as KiCad dropdowns, "Value" as text. |
| `units` | string? | `units` | Suffix on text fields. |
| `checkbox` | bool | `checkbox` | Renders a switch. |
| `choices` | string[] | `choices` | Renders a dropdown when non-empty. Accepts a JSON array, a JSON-encoded string, or a plain string (older InvenTree versions). |
| `enabled` | bool | `enabled` | Ad-hoc picker lists enabled templates only. |
| `modelType` | string? | `model_type` | Ad-hoc picker shows only `part` templates (missing = assume part). |

### 7.6 PartParameter
| Field | Type | Source | Notes |
|-------|------|--------|-------|
| `pk` | int | `pk` | Update target. |
| `template` | int | `template` | Template pk. |
| `modelType` | string | `model_type` | `part` for this feature. |
| `modelId` | int | `model_id` | Part pk. |
| `data` | string | `data` | Value. |

Unique per (`modelType`, `modelId`, `template`).

### 7.7 Component type
UI-only enum `resistor | capacitor | other`; not persisted as a field of its own.

### 7.8 KiCad dataset (`assets/kicad/kicad_libraries.json.gz`)
Gzipped JSON; the example below shows the shape (the file contains ~22.9k symbols and
~15.5k footprints).
```json
{
  "source": "https://gitlab.com/kicad/libraries",
  "license": "CC-BY-SA 4.0 with exception",
  "generatedAt": "2026-12-08",
  "symbols": [
    {"library": "Device", "name": "R", "type": "resistor",
     "description": "Resistor", "keywords": "R res resistor",
     "fpFilters": ["R_*"]}
  ],
  "footprints": [
    {"library": "Resistor_SMD", "name": "R_0805_2012Metric",
     "description": "Resistor SMD 0805 (2012 Metric), ...", "tags": "resistor"}
  ]
}
```

---

## 8. External interface (backend API)

All requests include `Accept: application/json`. Token-authenticated requests include
`Authorization: Token <token>`; login uses Basic auth.

### 8.1 Obtain token (login)
```
GET {BASE_URL}/api/user/me/token/?name=InventreeManager
Authorization: Basic base64(username:password)
```
- **200** → `{"token": "...", ...}` (name reissued on each login).
- **404/405** → retry legacy: `POST {BASE_URL}/api/user/token/` with form `username`,
  `password`, `name`.
- **401/403** → invalid credentials, basic auth disabled, or MFA required.
- Timeout 30 s.

### 8.2 List parts
```
GET {BASE_URL}/api/part/
```
- **200** → array of parts, or `{"results": [...]}`.
- Non-200 → `ApiException("List failed ({status}): {body[:300]}")`.
- Timeout 60 s.
- Only the first page of a paginated response is consumed.

### 8.3 Upload image
```
PATCH {BASE_URL}/api/part/{pk}/
Content-Type: multipart/form-data
field "image" = <webp bytes>, filename part_{pk}_{ms}.webp, type image/webp
```
- **2xx** → updated part JSON (parsed into `Part`).
- Non-2xx → `ApiException("Upload failed ({status}): {body[:300]}")`.
- Timeout 120 s.

### 8.4 Image serving
Thumbnails and images are served under the backend's media/static paths (e.g. `/media/...`,
`/static/...`). InventreeManager resolves relative paths against `BASE_URL` and attaches the auth
header.

### 8.5 Create part (with optional image)
```
POST {BASE_URL}/api/part/
Content-Type: multipart/form-data
fields: name (required), description?, IPN?, category?, copy_category_parameters=true
optional file: image = <webp bytes>, content type image/webp
```
- **201** → created part JSON (parsed into `Part`).
- **400** → field errors (body surfaced); **403** → permission denied.
- Timeout 120 s. Used only by Add Part; existing-part image updates keep using 8.3.

### 8.6 List categories
```
GET {BASE_URL}/api/part/category/
```
- **200** → array or `{"results": [...]}`; paginated responses are followed across pages.
- Objects include `pk`, `name`, `parent`, `parameters`.

### 8.7 Parameter templates
```
GET  {BASE_URL}/api/parameter/template/
POST {BASE_URL}/api/parameter/template/  {name, model_type:"part"}
```
- **200** → array/paginated templates with `pk`, `name`, `units`, `checkbox`, `choices`,
  `enabled`, `model_type`. `choices` may be a JSON array, a JSON-encoded string, or a plain
  string.
- Used for the always-shown Symbol/Footprint/Value rows, category rows, and ad-hoc rows.
- The POST creates missing `Symbol`/`Footprint`/`Value` templates when the Add part form
  loads; requires template-add permission.

### 8.8 Part parameter values
```
GET   {BASE_URL}/api/parameter/?model_type=part&model_id={pk}
POST  {BASE_URL}/api/parameter/            {template, model_type:"part", model_id, data}
PATCH {BASE_URL}/api/parameter/{pk}/       {data}
```
- Symbol and Footprint values target the templates of those names; missing templates are
  created first (see 8.7). Values are unique per (`model_type`, `model_id`, `template`); a
  duplicate POST returns 400 and the client falls back to PATCH.
- Writes require parameter permissions.

---

## 9. Image processing specification

| Parameter | Value | Rationale |
|-----------|-------|-----------|
| Format | WebP | Small files, good quality. |
| Target size | ~1280 px (`minWidth` = `minHeight` = 1280) | Bounded resolution for catalogue use. |
| Quality | 80 | Balance of size vs. clarity. |
| Orientation | Auto-corrected from EXIF | Correct upright photos. |
| EXIF | Stripped (`keepExif: false`) | Privacy + size. |
| Failure handling | Abort with error if output null/empty | Prevent empty uploads. |

Display distinguishes "Add photo" (blank) vs. "Replace" (has image) on the tile action.

Part creation reuses the same pipeline through `lib/photo_utils.dart` (`compressToWebp`); the
compressed bytes are sent in the create request (FR-23).

---

## 10. UI specification

### 10.1 Start gate
- Centered `CircularProgressIndicator` while the server registry loads.

### 10.2 Login screen
- Branded with the official InvenTree logo (132 px), title "InventreeManager", subtitle
  "Sign in to InvenTree", on the cream background.
- Fields: Base URL (URL keyboard, link icon), Username, Password (obscured, visibility
  toggle). All required; URL must be http(s) with a host.
- When remembered addresses exist, the URL field shows a DNS suffix button that opens a
  bottom sheet of `knownHosts`; picking one fills the URL only.
- Primary **Sign in** button (full width, spinner while busy).
- Inline error panel (`errorContainer`) for failed logins.
- Secondary text button **Use an API token instead** → server form (add mode).
- Layout: scrollable, centered, max width 420.

### 10.3 Servers screen
- App bar title "Servers".
- One card per saved server: active-check icon (primary) or DNS icon; address (ellipsized);
  subtitle `Active · API token stored` or `API token stored`.
- Tapping a row activates it and returns to Parts.
- Overflow menu per row: **Edit**, **Sign in again**, **Remove** (Remove asks for
  confirmation and explains the address stays as a suggestion).
- Full-width **Add server** button opens the sign-in / API-token chooser (shared with the
  Parts DNS menu).
- Footer note: only addresses and API tokens are stored; usernames/passwords never.

### 10.3.1 Server form screen
- App bar title "Add server" or "Edit server".
- Base URL field: URL keyboard, no autocorrect, link icon, outline border, validator.
- Token field: obscured by default, visibility toggle, key icon, helper text explaining the
  optional `Token ` prefix.
- Actions row: **Test** (outlined) and **Connect** (add) / **Save** (edit), both disabled
  during requests; Test shows an inline spinner while busy.
- Connecting while adding requires a successful connection test.
- Below the row: **Sign in with username & password** (outlined) opens Login prefilled with
  the entered address and returns the new settings.
- Snackbars: success (default background) / error (red 700).

### 10.4 Parts screen
- App bar: InvenTree logo (white rounded badge) + title "InventreeManager"; actions **Servers**
  (DNS popup menu), **Reload**, and **Settings** (opens the Servers screen).
- The Servers popup lists saved servers with a check on the active one, plus **Add server…**
  and **Manage servers…**; it is disabled while an upload is in progress.
- Search field with search icon, dense outline, clear button when non-empty.
- `SwitchListTile`: `Only without image ({missing} of {total})`, default on.
- Body grid: `SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 220,
  spacing 12, childAspectRatio: 0.72)`, padding 12.
- States: loading spinner (empty list), error + Retry (empty list), empty message
  "Nothing to show 🎉", populated grid.
- Pull-to-refresh enabled on grid and empty states.

### 10.5 Part tile
- Card with clipped InkWell.
- Image area: thumbnail (contain fit) or placeholder icon; uploading overlay
  (black45 + white spinner); green check when the part has an image.
- Stock badge overlay (bottom-left): rounded white chip with inventory icon and
  `{qty} {units} in stock` (green) or "Out of stock" (red); tooltip shows stock-item count.
- Name: up to 2 lines, ellipsized.
- Action button: icon + "Add photo" (blank) or "Replace" (has image); disabled while
  uploading; tapping the tile or button opens the source sheet.

### 10.6 Capture source sheet
- Shows part name (≤2 lines) and `PK {pk}`.
- Two list tiles: Take photo (camera icon), Choose from gallery (library icon).

### 10.7 Preview dialog
- Title = part name.
- Body: rounded preview of the compressed image (height 260) and `WebP · {KB} KB`.
- Actions: Cancel, Upload (filled with upload icon).

### 10.8 Add Part screen
- Full-screen scrollable route, AppBar "Add part", content max width 560.
- **Photo card:** outlined placeholder with camera icon and "Add photo"; after selection a
  16:9 preview with **Replace** / **Remove** and `WebP · {KB} KB`.
- **Fields:** Name (required), Description (multiline, 2–4 lines), IPN (optional).
- **Category:** outlined field showing the selected path (default "No category"); tapping
  opens a searchable bottom sheet with the indented tree and a "No category" tile.
- **Component type:** `SegmentedButton` Resistor | Capacitor | Other.
- **Parameters:** Symbol and Footprint (when those templates exist) render as type-filtered
  KiCad pickers plus **—** and **Enter manually…**: simple dropdown menus for Resistor and
  Capacitor, a full-height searchable picker for the large Other lists. Value and other
  templates render as text/switch/choice rows with optional units; **Add parameter** opens a
  searchable enabled-template picker. Helper text shows the template description or an
  options count ("No matching options — enter manually" only when the list is empty).
- **Footer:** full-width filled **Save** with spinner while busy; disabled when the name is
  empty or a request is in flight.
- **Errors:** inline field errors; red snackbar for API errors; failed parameter writes shown
  in a retry banner.
- On success the screen pops with the created part.

---

## 11. State management

Per-screen `StatefulWidget` with `setState`; no external state library.

**PartsScreen state:** `settings`, `api`, `_parts` (all parts), `_loading`, `_error`,
`_onlyMissing` (default true), `_uploading` (set of pks), `_search` controller, plus the
shared `ServerRegistry`. `_syncActiveServer()` re-reads the active profile, swaps the
settings/API, clears the grid, and reloads; with an empty registry it replaces the route with
the first-run Login screen.

**ServersScreen / ServerFormScreen state:** a `ServerRegistry` reference; the form holds
URL/token controllers, `_busy`, `_showToken`, and `isAdding`.

**AddPartScreen state:** parts/categories/parameters APIs, `_categories`, `_templates`,
`_dataset` (nullable), name/description/IPN controllers, `_category`, `_type` (enum),
`_paramText` (template pk → controller, also holds Symbol/Footprint dropdown values),
`_paramBool`, `_paramChoice`, `_extraTemplates`, `_photo` (compressed bytes), `_saving`, and
`_createdPk` (set after the first successful create; drives PATCH-on-retry so a retry never
duplicates the part).

**Derived:** `_visible` = parts filtered by missing-image (if enabled) then by search.

**Navigation:** Servers and Login are pushed; they mutate the registry, and Parts syncs to
the active server when they return. First-run login/save uses `pushReplacement` so Back does
not return to the credential screens.

---

## 12. Non-functional requirements

| Category | Requirement |
|----------|-------------|
| Performance — list | List call must finish within 60 s or error. |
| Performance — upload | Upload must finish within 120 s or error. |
| Performance — payload | Compressed images targeted ~1280 px, q80 WebP (small uploads). |
| Performance — create | Part creation must finish within 120 s or error. |
| Offline metadata | KiCad symbol/footprint dropdowns work without network (bundled dataset). |
| Payload budget | Bundled KiCad dataset ≤ 1 MB gzipped (~10 MB raw; metadata only, no graphics). |
| Licensing | KiCad-derived data is attributed (CC-BY-SA 4.0 with exception) in README and dataset metadata. |
| Atomicity | The part and its optional photo are created in a single request; failures leave no part. |
| Atomicity — registry | Every server-registry change rewrites the single JSON key; a corrupt blob loads as an empty registry instead of crashing. |
| Reliability | Compression failure or picker failure aborts safely with user feedback; no partial uploads. |
| Responsiveness | Busy states disable conflicting controls; uploads show per-tile overlay and block server switching; switching clears and reloads the grid. |
| Usability | Two-tap capture path (tile → source); explicit preview + confirm before upload; server switching never asks for credentials. |
| Branding | Official InvenTree logo and blue/tan/cream theme throughout; logo is the launcher icon and native splash screen. |
| Compatibility | Android + iOS; Android `INTERNET` permission and `IMAGE_CAPTURE` query; iOS camera/photo-library usage strings; cleartext HTTP allowed on both (`usesCleartextTraffic`, `NSAllowsArbitraryLoads`). |
| Security | Login uses Basic auth once to mint a token; each server's token is persisted in plaintext; usernames and passwords are never stored; EXIF stripped from uploads. |
| Accessibility | Material components; tooltips on icon buttons; text scaling via Material defaults. |

---

## 13. Constraints and limitations

- **iOS distribution requires signing** — CI publishes an unsigned `.ipa`; installing
  requires re-signing (Xcode, Sideloadly, AltStore). No App Store signing is configured.
  Web/desktop hosts are not present.
- **Single page of results** — paginated lists are not followed beyond `results`.
- **No image caching layer** — thumbnails reload from the network per view (Flutter's
  default image cache applies in-memory only).
- **Plaintext API tokens** — one JSON blob (`server_registry_v2`) in `SharedPreferences`;
  cleartext traffic permitted. Usernames and passwords are never stored.
- **Basic-auth dependency for login** — username/password sign-in requires basic auth enabled
  server-side and is refused for MFA users; an API token remains available as a fallback.
- **Registry resilience** — a corrupt registry blob is discarded, so every server must be
  added again; removing the last server returns to Login. Switching relies on stored tokens,
  so an expired token must be updated on that server (Edit or Sign in again).
- **Debug signing** as the local default; CI signs release APKs with a stable release key
  supplied via repository secrets (`ANDROID_KEYSTORE_*`). The Android `versionCode` and iOS
  build number are the Actions run number, so each release updates the previous install.
- **No offline queue** — uploads require connectivity at the time of action.
- **KiCad dataset is broad but not exhaustive per format** — every symbol and footprint from
  the official libraries is bundled as name/description/keyword metadata (no graphics, no pin
  data). Filters are name-based (`R_*`, `C_*`, `CP_*`, `Potentiometer*`) and the KiCad
  `ki_fp_filters` wildcards; unusual parts can always be entered manually.
- **Backend template names are assumed** — the KiCad dropdowns bind to `Symbol` and
  `Footprint` part templates (case-insensitive); if a backend names them differently, those
  rows become ordinary text parameters.
- **Only the core templates are created** — missing `Symbol`/`Footprint`/`Value` part
  templates are created on the backend when the Add part form loads (requires template-add
  permission); no other templates are ever created.
- **No KiCad graphics** — symbol and footprint metadata only; no schematic/PCB preview.
- **Minimal automated tests** — widget smoke test, `Part` stock parsing, Add Part dataset
  picker/template/form tests, server-registry migration/upsert/activate/remove persistence,
  and the Login saved-host picker. No API/login integration tests.

---

## 14. Acceptance summary

The build is considered conformant when, with a reachable backend and valid credentials or
token:

1. First launch opens the Login screen; signing in with valid credentials opens the Parts
   screen; relaunch skips Login. *(FR-1, FR-2, FR-15)*
2. Invalid credentials show an inline error and save nothing; invalid URL/token blocks Save
   with inline errors; Test reports counts or a clear failure. *(FR-3, FR-4, FR-15)*
3. The grid lists parts sorted by name; each tile shows a stock badge ("N in stock" or
   "Out of stock"); the missing-image filter defaults on; search narrows the list.
   *(FR-5, FR-6, FR-7, FR-16)*
4. Tapping a tile offers camera/gallery; a chosen image is compressed to WebP and previewed;
   Cancel sends nothing. *(FR-8, FR-9, FR-10)*
5. Confirming uploads via multipart `PATCH`, updates the tile in place, and adjusts the
   missing count. *(FR-11, FR-12)*
6. Reload/pull-to-refresh and error/empty states behave as specified. *(FR-13, FR-14)*
7. The FAB opens Add Part; saving with only a name creates the part and it appears in the
   grid. *(FR-17, FR-24)*
8. Category is optional; selecting one sends its pk and exposes its parameter templates;
   ad-hoc parameter values can be added. *(FR-18, FR-19)*
9. Symbol and Footprint parameters render as dropdowns; Resistor/Capacitor filter the options
   and footprints follow `ki_fp_filters`; **Enter manually…** accepts any text; values
   persist on the Symbol/Footprint templates (created server-side if missing). *(FR-20, FR-21, FR-22)*
10. A photo can be attached at creation; it is compressed to WebP, sent in the same request,
    and shown in the grid; a failed create leaves no part. *(FR-23)*
11. 400/401/403/timeout keep the form, and retry edits the same part instead of duplicating
    it. *(FR-24)*
12. Previously used server addresses appear as Login suggestions and fill only the URL.
    *(FR-25)*
13. While signed in, another server can be added with credentials or a token (connection
    tested) and becomes active immediately, reloading the grid. *(FR-26)*
14. The AppBar server menu switches servers without re-authentication; the grid reloads for
    the selected server, and switching is blocked while an upload is in progress. *(FR-27)*
15. The Servers screen edits tokens, re-authenticates, and removes servers; removal keeps the
    address suggestion, and removing the last server returns to Login. *(FR-28)*
16. An install upgrading from the single-server layout opens signed in to its existing
    server; legacy keys are gone. *(FR-1)*
