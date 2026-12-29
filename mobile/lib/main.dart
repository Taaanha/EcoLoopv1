import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_config.dart';
import 'screens/app_shell.dart';
import 'screens/sign_in_screen.dart';
import 'services/api_client.dart';
import 'services/ecoloop_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (AppConfig.supabaseConfigured) {
    await Supabase.initialize(
      url: AppConfig.supabaseUrl,
      publishableKey: AppConfig.supabasePublishableKey,
    );
  }
  runApp(const EcoLoopApp());
}

class EcoLoopApp extends StatelessWidget {
  const EcoLoopApp({super.key});

  @override
  Widget build(BuildContext context) {
    final SupabaseClient? client = AppConfig.supabaseConfigured
        ? Supabase.instance.client
        : null;
    final repository = EcoLoopRepository(
      api: ApiClient(AppConfig.apiBaseUrl),
      supabase: client,
    );
    return MaterialApp(
      title: 'EcoLoop',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xff225642),
          surface: const Color(0xfffaf9f5),
        ),
        scaffoldBackgroundColor: const Color(0xfffaf9f5),
        cardTheme: CardThemeData(
          color: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: Color(0xffe8ebe6)),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(13),
            borderSide: const BorderSide(color: Color(0xffdfe6df)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(13),
            borderSide: const BorderSide(color: Color(0xffdfe6df)),
          ),
        ),
      ),
      home: AppConfig.supabaseConfigured
          ? AuthGate(repository: repository)
          : AppShell(repository: repository, demoMode: true),
    );
  }
}

class AuthGate extends StatelessWidget {
  const AuthGate({super.key, required this.repository});
  final EcoLoopRepository repository;

  @override
  Widget build(BuildContext context) {
    final client = Supabase.instance.client;
    return StreamBuilder<AuthState>(
      stream: client.auth.onAuthStateChange,
      initialData: AuthState(
        AuthChangeEvent.initialSession,
        client.auth.currentSession,
      ),
      builder: (context, snapshot) => client.auth.currentSession == null
          ? SignInScreen(client: client)
          : AppShell(repository: repository, demoMode: false),
    );
  }
}
