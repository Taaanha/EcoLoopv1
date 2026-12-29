# EcoLoop mobile

Flutter Material 3 client with Supabase Auth, Postgres/RLS persistence, private Storage uploads, FastAPI climate tools, and a local SQLite demo fallback.

From this directory run `flutter pub get`, then:

```powershell
flutter run `
  --dart-define=SUPABASE_URL=https://your-project.supabase.co `
  --dart-define=SUPABASE_PUBLISHABLE_KEY=sb_publishable_your_key
```

The API base URL defaults by platform: Flutter Web uses `http://127.0.0.1:8000` and Android emulators use `http://10.0.2.2:8000`. Set `ECOLOOP_API_BASE_URL` with `--dart-define` only when you need to override the default. FastAPI currently allows all development origins through CORS, including Flutter Web's local development origin.

Apply both SQL files in `../supabase/migrations/` first and configure the FastAPI process with the same Supabase URL and publishable key. See the repository [README](../README.md) for local backend commands, privacy boundaries, and tests. No service-role key belongs in the app.
