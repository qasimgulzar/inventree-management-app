# PhotoSync — Specification

Status: As-built (documents the current implementation)
Version: 1.0.0

---

## 1. Purpose

PhotoSync is a mobile utility that helps an operator complete a product-photo catalogue.
Given a parts/inventory backend that already knows every product, PhotoSync identifies the
products that still lack an image and provides a fast capture → compress → upload workflow
for each one.

This document specifies the system's behavior as implemented, the external API contract it
depends on, the image-processing rules, and the acceptance criteria for each feature.

---

## 2. Scope

### In scope
- Storing connection settings (base URL + auth token) on the device.
- Authenticating to a token-protected parts REST API.
- Retrieving and displaying the parts list.
- Detecting and filtering products that have no image.
- Searching the list by product name.
- Capturing a photo via camera or gallery.
- Compressing/encoding the photo to WebP.
- Previewing and uploading the image to the correct part.

### Out of scope
- Creating, editing, or deleting parts (only image upload).
- Multi-page pagination beyond the first page.
- Offline mode / upload queueing.
- User accounts, roles, or backend-side permissions (handled by the API token).
- iOS, web, or desktop targets (Android only).
- Batch upload of multiple images in one action.

---

## 3. Glossary

| Term | Meaning |
|------|---------|
| **Part** | A product record in the backend, identified by an integer `pk`. |
| **Blank image** | A part whose `thumbnail` is null, empty, or equals `/static/img/blank_image.thumbnail.png`. |
| **Configured** | Both base URL and auth token are non-empty. |
| **Token** | The API credential sent as `Authorization: Token <token>`. |

---

## 4. System overview

### 4.1 Architecture (component graph)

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

### 4.2 Components

| Component | File | Responsibility |
|-----------|------|----------------|
| App root | `lib/main.dart` | Material app, theme, first-run routing (`_StartGate`). |
| Theme | `lib/theme.dart` | InvenTree palette (blue/tan/cream) and Material 3 theme. |
| Login UI | `lib/login_screen.dart` | InvenTree-branded username/password sign-in; token fallback link. |
| Settings model | `lib/settings.dart` | `AppSettings` value object (URL, token, username), persistence, normalization. |
| Settings UI | `lib/settings_screen.dart` | URL/token form, validation, connectivity test, save, sign-in shortcut. |
| API client | `lib/api.dart` | `AuthApi` (credential → token), `Part` model, `PartsApi` (list + upload). |
| Parts UI | `lib/parts_screen.dart` | Grid with stock badges, filter/search, capture pipeline, upload. |

### 4.3 Technology

- Flutter with Material 3; InvenTree theme (seed `#7E97D0`, primary `#4A69A8`, cream surface).
- Official InvenTree logo at `assets/inventree_logo.png`.
- Dart SDK `>=3.4.0 <4.0.0`.
- Dependencies: `http`, `http_parser`, `shared_preferences`, `image_picker`,
  `flutter_image_compress`.
- Android host only; `applicationId = com.photosync.photosync`.

### 4.4 Startup and first-run flow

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
    participant SP as SharedPreferences

    Op->>LS: Enter Base URL, Username, Password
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
    LS->>SP: save base_url, auth_token, username
    LS-->>Op: pushReplacement → PartsScreen (first run) / pop(settings)
```

### 4.6 Settings test & save sequence

```mermaid
sequenceDiagram
    autonumber
    actor Op as Operator
    participant SS as SettingsScreen
    participant API as PartsApi
    participant B as InvenTree API
    participant SP as SharedPreferences

    Op->>SS: Enter Base URL + Auth Token
    Op->>SS: Tap Test
    SS->>API: listParts()
    API->>B: GET /api/part/
    B-->>API: parts (or error)
    API-->>SS: List<Part> / ApiException
    SS->>Op: "Connected: N products, M without image" (or failure)
    Op->>SS: Tap Save
    SS->>SP: setString base_url, auth_token, username
    SS-->>Op: Route to Parts (first run) or pop(settings)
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

---

## 5. Actors and primary use cases

| Actor | Use case |
|-------|----------|
| Operator (single user) | Configure connection; browse missing-photo products; photograph/upload images. |
| Parts backend | Source of truth for parts; stores uploaded images; enforces token auth. |

**Primary flow (UC-1):** Launch → (first run) configure → see missing products → tap a
product → capture/pick → preview → confirm → see the tile update.

**Secondary flows:**
- UC-2: Reconfigure connection mid-session via Settings.
- UC-3: Search/filter the grid; toggle "Only without image".
- UC-4: Refresh the list (pull-to-refresh or reload button).
- UC-5: Test the connection before saving.

---

## 6. Functional requirements

Each requirement lists behavior and acceptance criteria (AC).

### FR-1 — Persist connection settings
The app stores base URL, auth token, and the last username on the device and reuses them on
subsequent launches.
- `AppSettings.load()` reads keys `base_url`, `auth_token`, and `username` from
  `SharedPreferences`.
- Base URL is normalized by trimming whitespace and removing trailing `/`.
- Token is normalized by trimming whitespace and stripping a leading `Token `
  (case-insensitive).
- Username is trimmed and used to prefill the login form.
- AC: After a successful sign-in or Save, killing and relaunching the app opens the Parts
  screen directly (no re-entry required).

### FR-2 — First-run gating
- On launch, settings are loaded asynchronously; a spinner is shown meanwhile.
- If not **configured** (URL or token empty) → **Login** screen in first-run mode.
- Otherwise → Parts screen.
- In first-run mode, a successful login **replaces** the current route with the Parts screen
  so Back does not return to Login.
- An "Use an API token instead" link opens Settings for manual token entry; its saved
  settings are then routed through the same first-run replacement.

### FR-3 — Settings validation
- Base URL is required and must parse as `http`/`https` with a non-empty host; otherwise an
  inline error is shown.
- Auth token is required after normalization.
- AC: Saving with an invalid URL (e.g. `ftp://x` or empty) is blocked and the field shows an
  error message.

### FR-4 — Connection test
- "Test" validates the form, then calls `GET /api/part/`.
- On success: snackbar `Connected: {N} products, {M} without image.`
- On failure: snackbar `Connection failed: {error}` (red).
- Test and Save are disabled while a request is in flight.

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
  `GET {BASE_URL}/api/user/me/token/?name=PhotoSync`.
- If the server responds `404`/`405`, fall back to the legacy
  `POST {BASE_URL}/api/user/token/` with form fields `username`, `password`, `name`.
- `401`/`403` → user-facing error explaining bad credentials, disabled basic auth, or MFA
  (use an API token). Non-200 → `Login failed ({status}): {body[:300]}`.
- On success, the token is saved with the URL/username and the app navigates to Parts.
- From Settings, "Sign in with username & password" opens Login and returns the new settings.
- AC: Valid credentials reach the Parts screen; invalid credentials show an inline error and
  no partial settings are saved.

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
| Field | Type | Persisted key |
|-------|------|---------------|
| `baseUrl` | string | `base_url` |
| `token` | string | `auth_token` |
| `username` | string | `username` |

Derived: `isConfigured` — URL and token both non-empty.

### 7.3 Persistence
Keys live in `SharedPreferences` (platform-managed store). Values are stored as plain
strings. No encryption is applied.

---

## 8. External interface (backend API)

All requests include `Accept: application/json`. Token-authenticated requests include
`Authorization: Token <token>`; login uses Basic auth.

### 8.1 Obtain token (login)
```
GET {BASE_URL}/api/user/me/token/?name=PhotoSync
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
`/static/...`). PhotoSync resolves relative paths against `BASE_URL` and attaches the auth
header.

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

---

## 10. UI specification

### 10.1 Start gate
- Centered `CircularProgressIndicator` while settings load.

### 10.2 Login screen
- Branded with the official InvenTree logo (132 px), title "PhotoSync", subtitle
  "Sign in to InvenTree", on the cream background.
- Fields: Base URL (URL keyboard, link icon), Username, Password (obscured, visibility
  toggle). All required; URL must be http(s) with a host.
- Primary **Sign in** button (full width, spinner while busy).
- Inline error panel (`errorContainer`) for failed logins.
- Secondary text button **Use an API token instead** → Settings.
- Layout: scrollable, centered, max width 420.

### 10.3 Settings screen
- App bar title "Settings".
- Base URL field: URL keyboard, no autocorrect, link icon, outline border, validator.
- Token field: obscured by default, visibility toggle, key icon, helper text explaining the
  optional `Token ` prefix.
- Actions row: **Test** (outlined) and **Save** (filled); both disabled during requests;
  Test shows an inline spinner while busy.
- Below the row: **Sign in with username & password** (outlined) opens Login and returns the
  new settings.
- Snackbars: success (default background) / error (red 700).

### 10.4 Parts screen
- App bar: InvenTree logo (white rounded badge) + title "PhotoSync"; actions **Reload** and
  **Settings**.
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

---

## 11. State management

Per-screen `StatefulWidget` with `setState`; no external state library.

**PartsScreen state:** `settings`, `api`, `_parts` (all parts), `_loading`, `_error`,
`_onlyMissing` (default true), `_uploading` (set of pks), `_search` controller.

**Derived:** `_visible` = parts filtered by missing-image (if enabled) then by search.

**Navigation:** Settings and Login are pushed and return the updated `AppSettings` via
`pop`; Parts rebuilds its `PartsApi` and reloads on return. First-run login/save uses
`pushReplacement` so Back does not return to the credential screens.

---

## 12. Non-functional requirements

| Category | Requirement |
|----------|-------------|
| Performance — list | List call must finish within 60 s or error. |
| Performance — upload | Upload must finish within 120 s or error. |
| Performance — payload | Compressed images targeted ~1280 px, q80 WebP (small uploads). |
| Reliability | Compression failure or picker failure aborts safely with user feedback; no partial uploads. |
| Responsiveness | Busy states disable conflicting controls; uploads show per-tile overlay. |
| Usability | Two-tap capture path (tile → source); explicit preview + confirm before upload. |
| Branding | Official InvenTree logo and blue/tan/cream theme throughout. |
| Compatibility | Android; `INTERNET` permission; `IMAGE_CAPTURE` query declared; cleartext HTTP allowed. |
| Security | Login uses Basic auth once to mint a token; token + username persisted in plaintext; EXIF stripped from uploads. |
| Accessibility | Material components; tooltips on icon buttons; text scaling via Material defaults. |

---

## 13. Constraints and limitations

- **Android only** — no iOS/web/desktop host projects present.
- **Single page of results** — paginated lists are not followed beyond `results`.
- **No image caching layer** — thumbnails reload from the network per view (Flutter's
  default image cache applies in-memory only).
- **Plaintext credentials** — token and username in `SharedPreferences`; cleartext traffic
  permitted.
- **Basic-auth dependency for login** — username/password sign-in requires basic auth enabled
  server-side and is refused for MFA users; an API token remains available as a fallback.
- **Debug signing** for release builds; no production signing configured.
- **No offline queue** — uploads require connectivity at the time of action.
- **Minimal automated tests** — widget smoke test plus `Part` stock parsing; no API/login
  integration tests.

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
