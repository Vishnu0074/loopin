import 'package:flutter_bloc/flutter_bloc.dart';
import '../models/auth_user.dart';
import '../services/auth_service.dart';

sealed class AuthEvent { const AuthEvent(); }
class AuthStarted extends AuthEvent { const AuthStarted(); }
class LoginSubmitted extends AuthEvent { final String identifier,password; const LoginSubmitted(this.identifier,this.password); }
class SignupSubmitted extends AuthEvent { final String username,email,password,confirm; const SignupSubmitted(this.username,this.email,this.password,this.confirm); }
class LogoutRequested extends AuthEvent { const LogoutRequested(); }

sealed class AuthState { const AuthState(); }
class AuthLoading extends AuthState { const AuthLoading(); }
class AuthUnauthenticated extends AuthState { final String? message; const AuthUnauthenticated([this.message]); }
class AuthAuthenticated extends AuthState { final AuthUser user; const AuthAuthenticated(this.user); }

class AuthBloc extends Bloc<AuthEvent,AuthState> {
 final AuthService service;
 AuthBloc(this.service):super(const AuthLoading()){
  on<AuthStarted>((e,emit)async{final u=await service.restore();emit(u==null?const AuthUnauthenticated():AuthAuthenticated(u));});
  on<LoginSubmitted>((e,emit)async{emit(const AuthLoading());try{emit(AuthAuthenticated(await service.login(e.identifier,e.password)));}catch(x){emit(AuthUnauthenticated(x.toString()));}});
  on<SignupSubmitted>((e,emit)async{emit(const AuthLoading());try{emit(AuthAuthenticated(await service.register(username:e.username,email:e.email,password:e.password,passwordConfirm:e.confirm)));}catch(x){emit(AuthUnauthenticated(x.toString()));}});
  on<LogoutRequested>((e,emit)async{await service.logout();emit(const AuthUnauthenticated());});
 }
}
