import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app/environment/app_environment.dart';
import 'features/cloud_platform/services/web_diary_configuration.dart';
import 'features/cloud_platform/services/web_diary_crypto.dart';
import 'features/community/services/community_owner_http_client.dart';
import 'features/web_diary/web_diary_app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kIsWeb ||
      !WebDiaryConfiguration.enabled ||
      !AppEnvironment.cloudConfigured ||
      !AppEnvironment.emailOtpEnabled ||
      webDiaryCrypto() == null) {
    runApp(const WebDiaryApp());
    return;
  }
  try {
    final instance = await Supabase.initialize(
      url: AppEnvironment.supabaseUrl,
      publishableKey: AppEnvironment.supabaseAnonKey,
      httpClient: CommunityOwnerHttpClient(http.Client()),
      authOptions: const FlutterAuthClientOptions(
        detectSessionInUri: false,
        localStorage: EmptyLocalStorage(),
      ),
    );
    runApp(WebDiaryApp(client: instance.client));
  } on Object {
    runApp(const WebDiaryApp());
  }
}
