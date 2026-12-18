import '../data/repositories.dart';
import '../sync/supabase_transport.dart';

/// Native platforms schedule notifications locally; nothing to register.
class WebPush {
  WebPush(SupabaseAuth auth, String vapidPublicKey);
  static bool get available => false;
  Future<void> sync(AppSettings settings) async {}
  Future<void> unregister() async {}
}
