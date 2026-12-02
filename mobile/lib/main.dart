import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app/app.dart';
import 'core/auth/session.dart';
import 'core/auth/supabase_auth_repository.dart';
import 'core/config/app_config.dart';
import 'features/attendance/attendance.dart';
import 'features/attendance/supabase_attendance_repository.dart';
import 'features/operations/operations.dart';
import 'features/operations/supabase_operations_repository.dart';
import 'features/study/study.dart';
import 'features/tahfidz/tahfidz_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final config = AppConfig.fromBuild();
    final storage = SecureSessionStorage(config);
    await Supabase.initialize(
      url: config.url.toString(),
      publishableKey: config.publicKey,
      debug: false,
      authOptions: FlutterAuthClientOptions(
        localStorage: storage,
        pkceAsyncStorage: storage,
        detectSessionInUriPredicate: (uri) =>
            uri.scheme == config.environment.scheme &&
            uri.host == 'auth-callback' &&
            (uri.queryParameters.containsKey('code') ||
                uri.queryParameters.containsKey('error') ||
                uri.queryParameters.containsKey('error_code')),
      ),
    );
    final repository = SupabaseAuthRepository(Supabase.instance.client, config);
    runApp(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(repository),
          tahfidzRepositoryProvider.overrideWithValue(
            SupabaseTahfidzRepository(Supabase.instance.client),
          ),
          studyProvider.overrideWithValue(
            StudyBackend(
              Supabase.instance.client,
              monitoring: const bool.fromEnvironment(
                'ALLOW_WORSHIP_MONITORING',
              ),
              asa: const bool.fromEnvironment('ALLOW_ASA_ACCESS'),
              reports: const bool.fromEnvironment('ALLOW_REPORTS'),
            ),
          ),
          operationsRepositoryProvider.overrideWithValue(
            SupabaseOperationsRepository(
              Supabase.instance.client,
              writesEnabled: const bool.fromEnvironment(
                'ALLOW_OPERATIONS_WRITES',
              ),
            ),
          ),
          attendanceRepositoryProvider.overrideWithValue(
            SupabaseAttendanceRepository(
              Supabase.instance.client,
              writesEnabled: const bool.fromEnvironment(
                'ALLOW_ATTENDANCE_WRITES',
              ),
            ),
          ),
        ],
        child: HalaqahApp(
          allowSignup: config.allowSignup,
          allowEmailChange: config.allowEmailChange,
        ),
      ),
    );
  } catch (_) {
    runApp(
      const MaterialApp(
        home: Scaffold(
          body: SafeArea(
            child: Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Aplikasi belum dapat dimulai. Periksa konfigurasi dan buka kembali.',
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
