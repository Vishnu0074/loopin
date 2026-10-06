import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import '../models/auth_user.dart';

class AuthException implements Exception { final String message; const AuthException(this.message); @override String toString()=>message; }

class AuthService {
  static const baseUrl=String.fromEnvironment('LOOPIN_API_URL',defaultValue:'https://loopin-api-xuaf.onrender.com/api');
  static const _storage=FlutterSecureStorage();
  static const _access='loopin_access_token', _refresh='loopin_refresh_token';

  String? _firstError(Map<String,dynamic> data){for(final v in data.values){if(v is List&&v.isNotEmpty)return v.first.toString();if(v is Map&&v.isNotEmpty)return _firstError(v.cast<String,dynamic>());if(v is String)return v;}return null;}
  Map<String,dynamic> _decode(http.Response r){if(r.body.isEmpty)return {}; final d=jsonDecode(r.body);return d is Map<String,dynamic>?d:Map<String,dynamic>.from(d as Map);}

  Future<Map<String,dynamic>> _request(String method,String path,{Map<String,dynamic>? body,bool authenticated=true,bool retry=true}) async {
    var token=await accessToken();
    final headers=<String,String>{'Content-Type':'application/json'};
    if(authenticated&&token!=null)headers['Authorization']='Bearer $token';
    final uri=Uri.parse('$baseUrl$path');
    http.Response r;
    try {
      if(method=='GET') {
        r=await http.get(uri,headers:headers).timeout(const Duration(seconds:20));
      } else if(method=='DELETE') {
        r=await http.delete(uri,headers:headers).timeout(const Duration(seconds:20));
      } else if(method=='PATCH') {
        r=await http.patch(uri,headers:headers,body:jsonEncode(body??{})).timeout(const Duration(seconds:20));
      } else {
        r=await http.post(uri,headers:headers,body:jsonEncode(body??{})).timeout(const Duration(seconds:20));
      }
    } on Exception catch (_) {
      throw AuthException('Unable to reach Loopin right now. Please check your connection and try again.');
    }
    if(r.statusCode==401&&authenticated&&retry){final refreshed=await refreshAccessToken();if(refreshed)return _request(method,path,body:body,authenticated:true,retry:false);}
    final data=_decode(r);
    if(r.statusCode<200||r.statusCode>=300)throw AuthException(data['detail']?.toString()??_firstError(data)??'Request failed (undefined).');
    return data;
  }

  Future<AuthUser> login(String email,String password) async {final d=await _request('POST','/auth/login/',body:{'email':email,'password':password},authenticated:false);await _save(d);return AuthUser.fromJson(d['user']);}
  Future<void> register({required String email,required String phone,required String password,required String passwordConfirm}) async {await _request('POST','/auth/register/',body:{'email':email,'phone_number':phone,'password':password,'password_confirm':passwordConfirm},authenticated:false);}
  Future<void> _save(Map<String,dynamic> d) async {await _storage.write(key:_access,value:d['access']?.toString());await _storage.write(key:_refresh,value:d['refresh']?.toString());}
  Future<String?> accessToken()=>_storage.read(key:_access);
  Future<String?> _refreshToken()=>_storage.read(key:_refresh);
  Future<bool> refreshAccessToken() async {final refresh=await _refreshToken();if(refresh==null)return false;try{final r=await http.post(Uri.parse('$baseUrl/auth/token/refresh/'),headers:{'Content-Type':'application/json'},body:jsonEncode({'refresh':refresh}));if(r.statusCode!=200){await logout();return false;}final d=_decode(r);await _storage.write(key:_access,value:d['access']?.toString());return true;}catch(_){return false;}}
  Future<AuthUser?> restore() async {final token=await accessToken();if(token==null)return null;try{final d=await _request('GET','/auth/me/');return AuthUser.fromJson(d);}catch(_){await logout();return null;}}
  Future<Map<String,dynamic>> get(String path,{bool authenticated=true})=>_request('GET',path,authenticated:authenticated);
  Future<Map<String,dynamic>> patch(String path,Map<String,dynamic> body)=>_request('PATCH',path,body:body);
  Future<Map<String,dynamic>> post(String path,Map<String,dynamic> body,{bool authenticated=true})=>_request('POST',path,body:body,authenticated:authenticated);
  Future<void> delete(String path) async { await _request('DELETE',path); }
  Future<void> logout() async {await _storage.delete(key:_access);await _storage.delete(key:_refresh);}
}
