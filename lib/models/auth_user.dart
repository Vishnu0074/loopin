class AuthUser {
  final int id;
  final String username;
  final String email;
  final String firstName;
  final String lastName;
  const AuthUser({required this.id,required this.username,required this.email,this.firstName='',this.lastName=''});
  factory AuthUser.fromJson(Map<String,dynamic> j)=>AuthUser(id:j['id'] as int,username:j['username']??'',email:j['email']??'',firstName:j['first_name']??'',lastName:j['last_name']??'');
}
