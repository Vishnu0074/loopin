import 'dart:convert';
import 'usage_monitoring_service.dart';
import 'app_storage.dart';
import 'package:http/http.dart' as http;
import '../models/auth_user.dart';
import 'debug_log_service.dart';

class AuthException implements Exception { final String message; final int? statusCode; const AuthException(this.message, {this.statusCode}); @override String toString()=>message; }

class AuthService {
  static const baseUrl=String.fromEnvironment('LOOPIN_API_URL',defaultValue:'https://loopin-api-xuaf.onrender.com/api');
  static final _storage=AppStorage();
  static final http.Client _defaultClient = http.Client();
  final http.Client _client;
  AuthService({http.Client? client}) : _client = client ?? _defaultClient;
  static Future<void> Function()? onSessionExpired;
  static bool _expirationHandled = false;
  static final Map<String, Future<Map<String, dynamic>>> _inFlightGets = {};
  static const _access='loopin_access_token', _refresh='loopin_refresh_token', _user='loopin_auth_user', _notificationName='loopin_notification_name';

  String? _firstError(Map<String,dynamic> data){for(final v in data.values){if(v is List&&v.isNotEmpty)return v.first.toString();if(v is Map&&v.isNotEmpty)return _firstError(v.cast<String,dynamic>());if(v is String)return v;}return null;}
  Map<String,dynamic> _decode(http.Response r){
    if(r.body.trim().isEmpty) return {};
    final contentType = r.headers['content-type']?.toLowerCase() ?? '';
    if (!contentType.contains('json')) {
      throw AuthException(
        'The server returned an unexpected response (HTTP ${r.statusCode}). Check the app API configuration and try again.',
        statusCode: r.statusCode,
      );
    }
    try {
      final decoded = jsonDecode(r.body);
      if (decoded is Map<String,dynamic>) return decoded;
      if (decoded is Map) return Map<String,dynamic>.from(decoded);
      throw const FormatException('Expected a JSON object.');
    } on FormatException {
      throw AuthException(
        'The server returned an unreadable response (HTTP ${r.statusCode}). Please try again later.',
        statusCode: r.statusCode,
      );
    }
  }

  Future<Map<String,dynamic>> _request(String method,String path,{Map<String,dynamic>? body,bool authenticated=true,bool retry=true}) async {
    // Public authentication endpoints must never depend on Android secure
    // storage. A failing keystore read used to prevent login and registration
    // from reaching the API at all.
    final headers=<String,String>{
      'Content-Type':'application/json',
      'X-Loopin-Platform': UsageMonitoringService.instance.platform,
      if (UsageMonitoringService.instance.appVersion != null)
        'X-Loopin-App-Version': UsageMonitoringService.instance.appVersion!,
    };
    var hadToken = false;
    if (authenticated) {
      final token = await accessToken();
      if (token != null && token.isNotEmpty) {
        hadToken = true;
        headers['Authorization'] = 'Bearer $token';
      }
    }
    final uri=Uri.parse('$baseUrl$path');
    final diagnostics = LoopinDebugLogService.instance;
    final startedAt = DateTime.now();
    final requestBytes = body == null ? 0 : utf8.encode(jsonEncode(body)).length;
    diagnostics.apiRequest(method: method, uri: uri, headers: headers, body: body, source: 'AuthService');
    final inFlightDuplicate = UsageMonitoringService.instance.beginApiCall(method, uri);
    http.Response r;
    try {
      if(method=='GET') {
        r=await _client.get(uri,headers:headers).timeout(const Duration(seconds:20));
      } else if(method=='DELETE') {
        r=await _client.delete(uri,headers:headers).timeout(const Duration(seconds:20));
      } else if(method=='PATCH') {
        r=await _client.patch(uri,headers:headers,body:jsonEncode(body??{})).timeout(const Duration(seconds:20));
      } else {
        r=await _client.post(uri,headers:headers,body:jsonEncode(body??{})).timeout(const Duration(seconds:20));
      }
    } on Exception catch (error) {
      final duration = DateTime.now().difference(startedAt).inMilliseconds;
      diagnostics.apiFailure(method: method, uri: uri, error: error, durationMs: duration, source: 'AuthService');
      UsageMonitoringService.instance.recordApiCall(
        method: method, uri: uri, statusCode: 0, durationMs: duration,
        requestBytes: requestBytes, responseBytes: 0, responseHeaders: const {},
        failed: true, retryCount: retry ? 0 : 1,
        wasInFlightDuplicate: inFlightDuplicate,
      );
      throw AuthException('Unable to reach Loopin right now. Please check your connection and try again.');
    }
    final duration = DateTime.now().difference(startedAt).inMilliseconds;
    diagnostics.apiResponse(method: method, uri: uri, statusCode: r.statusCode, headers: r.headers, body: r.body, durationMs: duration, source: 'AuthService');
    UsageMonitoringService.instance.recordApiCall(
      method: method, uri: uri, statusCode: r.statusCode, durationMs: duration,
      requestBytes: requestBytes, responseBytes: utf8.encode(r.body).length,
      responseHeaders: r.headers, failed: r.statusCode >= 400,
      retryCount: retry ? 0 : 1,
      wasInFlightDuplicate: inFlightDuplicate,
    );
    if (r.statusCode == 401 && authenticated) {
      if (retry) {
        final refreshed = await refreshAccessToken();
        if (refreshed) {
          return _request(method, path, body: body, authenticated: true, retry: false);
        }
      }
      if (hadToken || await _refreshToken() != null) {
        await _expireSession();
      }
    }
    final data=_decode(r);
    if(r.statusCode<200||r.statusCode>=300)throw AuthException(data['detail']?.toString()??_firstError(data)??'Request failed (undefined).', statusCode: r.statusCode);
    return data;
  }

  Future<AuthUser> login(String email,String password) async {
    final d = await _request(
      'POST',
      '/auth/login/',
      body: {'email': email.trim().toLowerCase(), 'password': password},
      authenticated: false,
    );
    final rawUser = d['user'];
    if (rawUser is! Map) {
      throw const AuthException('Login response did not contain a valid user profile.');
    }
    if ((d['access']?.toString().isNotEmpty ?? false) == false ||
        (d['refresh']?.toString().isNotEmpty ?? false) == false) {
      throw const AuthException('Login response did not contain a valid session. Please try again.');
    }
    await _save(d);
    return AuthUser.fromJson(Map<String,dynamic>.from(rawUser));
  }
  Future<void> register({required String email,required String phone,required String password,required String passwordConfirm}) async {await _request('POST','/auth/register/',body:{'email':email,'phone_number':phone,'password':password,'password_confirm':passwordConfirm},authenticated:false);}
  Future<void> _save(Map<String,dynamic> d) async {
    _expirationHandled=false;
    await _storage.write(key:_access,value:d['access']?.toString());
    await _storage.write(key:_refresh,value:d['refresh']?.toString());
    if(d['user'] is Map) {
      final userData=Map<String,dynamic>.from(d['user'] as Map);
      await _storage.write(key:_user,value:jsonEncode(userData));
      await _storeNotificationName(AuthUser.fromJson(userData));
    }
  }
  Future<void> _storeNotificationName(AuthUser user) async {
    final firstName=user.firstName.trim();
    final emailPrefix=user.email.split('@').first.trim();
    final rawName=firstName.isNotEmpty?firstName:emailPrefix;
    final name=rawName
        .replaceAll(RegExp(r'[._-]+'),' ')
        .split(RegExp(r'\s+'))
        .where((part)=>part.isNotEmpty)
        .map((part)=>'${part[0].toUpperCase()}${part.substring(1).toLowerCase()}')
        .join(' ');
    if(name.isEmpty) {
      await _storage.delete(key:_notificationName);
    } else {
      await _storage.write(key:_notificationName,value:name);
    }
  }
  Future<String?> notificationName() async {
    final name=(await _storage.read(key:_notificationName))?.trim();
    if(name != null && name.isNotEmpty) return name;

    final cachedUser=await _storage.read(key:_user);
    if(cachedUser == null || cachedUser.isEmpty) return null;
    try {
      await _storeNotificationName(
        AuthUser.fromJson(jsonDecode(cachedUser) as Map<String,dynamic>),
      );
      final restoredName=(await _storage.read(key:_notificationName))?.trim();
      return restoredName == null || restoredName.isEmpty ? null : restoredName;
    } catch (_) {
      return null;
    }
  }
  Future<String?> accessToken()=>_storage.read(key:_access);
  Future<String?> _refreshToken()=>_storage.read(key:_refresh);
  Future<bool> refreshAccessToken() async {
    final refresh = await _refreshToken();
    if (refresh == null) return false;
    final uri = Uri.parse('$baseUrl/auth/token/refresh/');
    final startedAt = DateTime.now();
    final body = jsonEncode({'refresh': refresh});
    try {
      final response = await _client.post(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'X-Loopin-Platform': UsageMonitoringService.instance.platform,
          if (UsageMonitoringService.instance.appVersion != null)
            'X-Loopin-App-Version': UsageMonitoringService.instance.appVersion!,
        },
        body: body,
      ).timeout(const Duration(seconds: 15));
      final duration = DateTime.now().difference(startedAt).inMilliseconds;
      UsageMonitoringService.instance.recordApiCall(
        method: 'POST',
        uri: uri,
        statusCode: response.statusCode,
        durationMs: duration,
        requestBytes: utf8.encode(body).length,
        responseBytes: utf8.encode(response.body).length,
        responseHeaders: response.headers,
        failed: response.statusCode >= 400,
      );
      if (response.statusCode == 200) {
        final data = _decode(response);
        await _storage.write(key: _access, value: data['access']?.toString());
        if (data['refresh'] != null) {
          await _storage.write(key: _refresh, value: data['refresh']?.toString());
        }
        return true;
      }
      if (response.statusCode == 400 || response.statusCode == 401) {
        await _expireSession();
      }
      return false;
    } catch (_) {
      UsageMonitoringService.instance.recordApiCall(
        method: 'POST',
        uri: uri,
        statusCode: 0,
        durationMs: DateTime.now().difference(startedAt).inMilliseconds,
        requestBytes: utf8.encode(body).length,
        responseBytes: 0,
        responseHeaders: const {},
        failed: true,
      );
      return false;
    }
  }
  Future<AuthUser?> restore() async {
    final token = await accessToken();
    final refresh = await _refreshToken();
    if (token == null && refresh == null) return null;

    // Restore the cached identity first. A cold API instance or slow mobile
    // connection must not hold the user on the splash screen for the 20s
    // request timeout. Authenticated API calls refresh expired tokens on 401.
    final cached = await _storage.read(key: _user);
    if (cached != null && cached.isNotEmpty) {
      try {
        final user=AuthUser.fromJson(jsonDecode(cached) as Map<String, dynamic>);
        await _storeNotificationName(user);
        return user;
      } catch (_) {
        // Invalid cache: fall through to the authoritative profile request.
      }
    }

    try {
      final data = await _request('GET', '/auth/me/').timeout(
        const Duration(seconds: 5),
      );
      final user = AuthUser.fromJson(data);
      await _storage.write(key: _user, value: jsonEncode(data));
      await _storeNotificationName(user);
      return user;
    } catch (_) {
      return null;
    }
  }
  Future<Map<String,dynamic>> get(String path,{bool authenticated=true}) async {
    final token = authenticated ? await accessToken() : null;
    final key = '${authenticated ? 'auth' : 'public'}|${token ?? ''}|$baseUrl$path';
    final existing = _inFlightGets[key];
    if (existing != null) {
      UsageMonitoringService.instance.recordDeduplicatedRequest('GET', Uri.parse('$baseUrl$path'));
      return existing;
    }
    final request = _request('GET',path,authenticated:authenticated);
    _inFlightGets[key] = request;
    try {
      return await request;
    } finally {
      if (identical(_inFlightGets[key], request)) _inFlightGets.remove(key);
    }
  }
  Future<Map<String,dynamic>> patch(String path,Map<String,dynamic> body)=>_request('PATCH',path,body:body);
  Future<Map<String,dynamic>> post(String path,Map<String,dynamic> body,{bool authenticated=true})=>_request('POST',path,body:body,authenticated:authenticated);
  Future<void> delete(String path) async { await _request('DELETE',path); }

  Future<Map<String, dynamic>> submitDataAction({required String action, required String password}) =>
      _request('POST', '/auth/data/', body: {'action': action, 'password': password});
  Future<void> _expireSession() async {
    if (_expirationHandled) return;
    _expirationHandled = true;
    await logout();
    await onSessionExpired?.call();
  }

  Future<void> logout() async {
    await _storage.delete(key: _access);
    await _storage.delete(key: _refresh);
    await _storage.delete(key: _user);
    await _storage.delete(key: _notificationName);
  }
}
