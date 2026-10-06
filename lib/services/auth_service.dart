import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import '../models/auth_user.dart';

class AuthException implements Exception { final String message; const AuthException(this.message); @override String toString()=>message; }

class AuthService {
  static const baseUrl=String.fromEnvironment('LOOPIN_API_URL',defaultValue:'https://loopin-api.onrender.com/api');
  static const _storage=FlutterSecureStorage();
  static const _access='loopin_access_token', _refresh='loopin_refresh_token';
  Future<Map<String,dynamic>> _request(String path,Map<String,dynamic> body) async {
    final r=await http.post(Uri.parse('$baseUrl$path'),headers:{'Content-Type':'application/json'},body:jsonEncode(body));
    final data=r.body.isEmpty?<String,dynamic>{}:jsonDecode(r.body) as Map<String,dynamic>;
    if(r.statusCode<200||r.statusCode>=300) throw AuthException(data['detail']?.toString()??_firstError(data)??'Authentication failed.');
    return data;
  }
  String? _firstError(Map<String,dynamic> data){for(final v in data.values){if(v is List&&v.isNotEmpty)return v.first.toString();if(v is String)return v;}return null;}
  Future<AuthUser> login(String identifier,String password) async {final d=await _request('/auth/login/',{'username':identifier,'password':password});await _save(d);return AuthUser.fromJson(d['user']);}
  Future<AuthUser> register({required String username,required String email,required String password,required String passwordConfirm}) async {final d=await _request('/auth/register/',{'username':username,'email':email,'password':password,'password_confirm':passwordConfirm});await _save(d);return AuthUser.fromJson(d['user']);}
  Future<void> _save(Map<String,dynamic> d) async {await _storage.write(key:_access,value:d['access']);await _storage.write(key:_refresh,value:d['refresh']);}
  Future<String?> accessToken()=>_storage.read(key:_access);
  Future<void> logout() async {await _storage.delete(key:_access);await _storage.delete(key:_refresh);}
  Future<AuthUser?> restore() async {final token=await accessToken();if(token==null)return null;try{final r=await http.get(Uri.parse('$baseUrl/auth/me/'),headers:{'Authorization':'Bearer $token'});if(r.statusCode==200)return AuthUser.fromJson(jsonDecode(r.body));}catch(_){ }await logout();return null;}
}
