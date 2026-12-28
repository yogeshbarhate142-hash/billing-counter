# MobiCounter

Android billing companion app by Barhate Labs.

## MVP
- Sign in with an existing Billing Counter account.
- Dashboard: today's sales, collected amount, outstanding balance, invoice count and monthly sales.
- View products, customers and invoices.
- Authenticated API connection to the existing Flask backend.

## Build
The GitHub Actions workflow builds a release APK. Locally:

```bash
cd mobicounter
flutter create . --project-name mobicounter --org com.barhatelabs --platforms android
flutter pub get
flutter build apk --release
```

APK: `build/app/outputs/flutter-apk/app-release.apk`.
