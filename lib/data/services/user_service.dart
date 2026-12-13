import 'package:shoply/data/models/user_model.dart';
import 'package:shoply/data/services/supabase_service.dart';

class UserService {
  static final UserService instance = UserService();
  final _supabase = SupabaseService.instance.client;

  /// False while the app shows the profile from the device cache because
  /// the server could not be reached (`currentUserProvider`). A write then
  /// would put that copy over newer data from other devices, so it is
  /// refused until the profile loads again.
  static bool profileIsFresh = true;

  /// Update user profile
  Future<void> updateUserProfile(UserModel user) async {
    if (!profileIsFresh) {
      throw StateError('Profile not loaded from the server');
    }
    final updatedData = user.copyWith(
      updatedAt: DateTime.now(),
    ).toJson();
    
    await _supabase
        .from('users')
        .update(updatedData)
        .eq('id', user.id);
  }
}
