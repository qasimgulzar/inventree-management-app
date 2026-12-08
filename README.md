# PhotoSync

Small Flutter utility to find products with no image and upload a photo for each.

- Settings: Base URL + Auth Token (stored on the device)
- Lists `GET {BASE_URL}/api/part/`, filter "Only without image" (thumbnail = `/static/img/blank_image.thumbnail.png`)
- Tap a tile → take photo (or pick from gallery) → resized to max 1280px, encoded as WebP (q80) → preview → `PATCH {BASE_URL}/api/part/{pk}/` with multipart field `image`

## First-time setup (in this folder)

```
flutter create . --platforms=android --org com.photosync --project-name photosync
flutter pub get
```

## Run on a connected phone

```
flutter devices
flutter run
```

## Build APK

```
flutter build apk --release
```
Output: `build/app/outputs/flutter-apk/app-release.apk`
