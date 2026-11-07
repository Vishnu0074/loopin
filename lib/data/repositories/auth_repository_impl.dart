import '../../domain/repositories/auth_repository.dart';
import '../../models/auth_user.dart';
import '../../services/auth_service.dart';

class AuthRepositoryImpl implements AuthRepository {
  final AuthService _authService;

  AuthRepositoryImpl([AuthService? authService])
      : _authService = authService ?? AuthService();

  @override
  Future<AuthUser?> restore() => _authService.restore();

  @override
  Future<AuthUser> login(String email, String password) =>
      _authService.login(email, password);

  @override
  Future<Map<String, dynamic>> register({
    required String email,
    required String phone,
    required String password,
    required String passwordConfirm,
  }) async {
    await _authService.register(
      email: email,
      phone: phone,
      password: password,
      passwordConfirm: passwordConfirm,
    );
    return {'success': true};
  }

  @override
  Future<void> logout() => _authService.logout();

  @override
  Future<bool> isAuthenticated() async {
    final token = await _authService.accessToken();
    return token != null && token.isNotEmpty;
  }
}

