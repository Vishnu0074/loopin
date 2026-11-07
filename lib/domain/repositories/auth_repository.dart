import '../../models/auth_user.dart';

abstract class AuthRepository {
  Future<AuthUser?> restore();
  Future<AuthUser> login(String email, String password);
  Future<Map<String, dynamic>> register({
    required String email,
    required String phone,
    required String password,
    required String passwordConfirm,
  });
  Future<void> logout();
  Future<bool> isAuthenticated();
}

