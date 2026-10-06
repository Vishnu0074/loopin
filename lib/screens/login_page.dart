import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../bloc/auth_bloc.dart';
import 'signup_page.dart';

class LoginPage extends StatefulWidget {
  final String initialEmail;
  const LoginPage({super.key, this.initialEmail = ''});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage>
    with SingleTickerProviderStateMixin {
  late final TextEditingController id;
  final pass = TextEditingController();
  late final AnimationController _intro;
  late final Animation<double> _fade;
  late final Animation<Offset> _slide;
  bool obscure = true;

  @override
  void initState() {
    super.initState();
    id = TextEditingController(text: widget.initialEmail);
    _intro = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _fade = CurvedAnimation(parent: _intro, curve: Curves.easeOut);
    _slide = Tween<Offset>(
      begin: const Offset(0, .12),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _intro, curve: Curves.easeOutCubic));
    _intro.forward();
  }

  @override
  void dispose() {
    id.dispose();
    pass.dispose();
    _intro.dispose();
    super.dispose();
  }

  Widget _musicMark(String text, double top, double right, {double size = 18}) {
    return Positioned(
      top: top,
      right: right,
      child: Text(
        text,
        style: TextStyle(
          color: Colors.white.withOpacity(.16),
          fontSize: size,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          _musicMark('♫', 74, 38, size: 22),
          _musicMark('⋆｡♪', 170, 18, size: 16),
          _musicMark('♬', 285, 30, size: 20),
          _musicMark('ﾟ.', 470, 48, size: 15),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 30),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 430),
                  child: FadeTransition(
                    opacity: _fade,
                    child: SlideTransition(
                      position: _slide,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 18),
                          Center(
                            child: Image.asset(
                              'assets/images/Lloopin.png',
                              height: 74,
                              fit: BoxFit.contain,
                            ),
                          ),
                          const SizedBox(height: 16),
                          const Center(
                            child: Text(
                              'LOOPIN',
                              style: TextStyle(
                                fontSize: 46,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 8,
                                height: .95,
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          const Center(
                            child: Text(
                              '♫  Because one play is never enough.  ♬',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.white54,
                                fontSize: 13,
                                letterSpacing: .4,
                              ),
                            ),
                          ),
                          const SizedBox(height: 52),
                          const Text(
                            'Welcome back.',
                            style: TextStyle(
                              fontSize: 34,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 7),
                          const Text(
                            'Sign in and keep the music going.',
                            style: TextStyle(color: Colors.white60),
                          ),
                          const SizedBox(height: 28),
                          TextField(
                            controller: id,
                            keyboardType: TextInputType.emailAddress,
                            decoration: const InputDecoration(
                              labelText: 'Email address',
                              prefixIcon: Icon(Icons.person_outline),
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: pass,
                            obscureText: obscure,
                            decoration: InputDecoration(
                              labelText: 'Password',
                              prefixIcon: const Icon(Icons.lock_outline),
                              suffixIcon: IconButton(
                                onPressed: () => setState(() => obscure = !obscure),
                                icon: Icon(
                                  obscure
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 24),
                          BlocConsumer<AuthBloc, AuthState>(
                            listener: (context, state) {
                              if (state is AuthUnauthenticated &&
                                  state.message != null) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(state.message!)),
                                );
                              }
                            },
                            builder: (context, state) {
                              final loading = state is AuthLoading;
                              return Column(
                                children: [
                                  SizedBox(
                                    width: double.infinity,
                                    height: 54,
                                    child: FilledButton(
                                      onPressed: loading
                                          ? null
                                          : () {
                                              final email = id.text.trim();
                                              final password = pass.text;
                                              if (email.isEmpty || password.isEmpty) {
                                                ScaffoldMessenger.of(context).showSnackBar(
                                                  const SnackBar(
                                                    content: Text(
                                                      'Enter your email and password.',
                                                    ),
                                                  ),
                                                );
                                                return;
                                              }
                                              context.read<AuthBloc>().add(
                                                LoginSubmitted(email, password),
                                              );
                                            },
                                      child: loading
                                          ? const SizedBox(
                                              width: 22,
                                              height: 22,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                              ),
                                            )
                                          : const Text('Sign in'),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  SizedBox(
                                    width: double.infinity,
                                    height: 50,
                                    child: OutlinedButton.icon(
                                      onPressed: loading
                                          ? null
                                          : () => context
                                              .read<AuthBloc>()
                                              .add(const GuestRequested()),
                                      icon: const Icon(Icons.person_outline_rounded),
                                      label: const Text('Use the app as guest'),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                          const SizedBox(height: 18),
                          Center(
                            child: TextButton(
                              onPressed: () async {
                                final email = await Navigator.push<String>(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => const SignupPage(),
                                  ),
                                );
                                if (email != null && mounted) id.text = email;
                              },
                              child: const Text(
                                'New to Loopin? Create an account',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
