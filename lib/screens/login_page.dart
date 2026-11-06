import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../bloc/auth_bloc.dart';
import '../theme/app_theme.dart';
import 'signup_page.dart';
import '../widgets/loopin_snackbar.dart';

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
      duration: const Duration(milliseconds: 750),
    );
    _fade = CurvedAnimation(parent: _intro, curve: Curves.easeOut);
    _slide = Tween<Offset>(
      begin: const Offset(0, .06),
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

  Future<void> _openSignup() async {
    final email = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const SignupPage()),
    );
    if (email != null && mounted) id.text = email;
  }

  void _submit() {
    final email = id.text.trim();
    final password = pass.text;
    if (email.isEmpty || password.isEmpty) {
      LoopinSnackBar.show(
        context,
        'Enter your email and password.',
        type: LoopinSnackBarType.error,
      );
      return;
    }
    context.read<AuthBloc>().add(LoginSubmitted(email, password));
  }

  Widget _brandPanel({required bool compact}) {
    return Container(
      padding: EdgeInsets.all(compact ? 26 : 48),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xff24121e), Color(0xff120f15), Color(0xff0d0d0d)],
        ),
        border: compact
            ? null
            : Border.all(color: Colors.white.withOpacity(.07)),
        borderRadius: BorderRadius.circular(compact ? 28 : 32),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -18,
            top: -28,
            child: Icon(
              Icons.graphic_eq_rounded,
              size: compact ? 100 : 180,
              color: AppColors.accent.withOpacity(.10),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Image.asset(
                'assets/images/Lloopin.png',
                height: compact ? 52 : 66,
                fit: BoxFit.contain,
              ),
              const SizedBox(height: 36),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'One play is.\nnever enough.',
                    style: AppFonts.mono(
                      fontSize: compact ? 30 : 48,
                      height: 1.08,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -1.5,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'Find your rhythm. Keep your favourites close. Let every track take you somewhere.',
                    style: TextStyle(
                      color: Colors.white.withOpacity(.62),
                      fontSize: compact ? 13 : 15,
                      height: 1.7,
                    ),
                  ),
                  const SizedBox(height: 28),
                  Wrap(
                    spacing: 9,
                    runSpacing: 9,
                    children: const [
                      _FeatureChip(
                        icon: Icons.headphones_rounded,
                        label: 'Made for listening',
                      ),
                      _FeatureChip(
                        icon: Icons.favorite_rounded,
                        label: 'Your personal library',
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 34),
              Text(
                '♫  Because one play is never enough.',
                style: TextStyle(
                  color: Colors.white.withOpacity(.42),
                  fontSize: 12,
                  letterSpacing: .3,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _loginForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Welcome back',
          style: AppFonts.mono(
            fontSize: 34,
            fontWeight: FontWeight.w700,
            letterSpacing: -1,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Sign in to pick up right where you left off.',
          style: TextStyle(color: AppColors.muted, fontSize: 14),
        ),
        const SizedBox(height: 34),
        TextField(
          controller: id,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(
            labelText: 'Email address',
            prefixIcon: Icon(Icons.mail_outline_rounded),
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: pass,
          obscureText: obscure,
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(
            labelText: 'Password',
            prefixIcon: const Icon(Icons.lock_outline_rounded),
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
        const SizedBox(height: 26),
        BlocConsumer<AuthBloc, AuthState>(
          listener: (context, state) {
            if (state is AuthUnauthenticated && state.message != null) {
              LoopinSnackBar.show(context, state.message!);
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
                    onPressed: loading ? null : _submit,
                    child: loading
                        ? const SizedBox(
                            width: 21,
                            height: 21,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Sign in'),
                  ),
                ),
                const SizedBox(height: 13),
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: OutlinedButton.icon(
                    onPressed: loading
                        ? null
                        : () => context.read<AuthBloc>().add(
                            const GuestRequested(),
                          ),
                    icon: const Icon(Icons.person_outline_rounded, size: 19),
                    label: const Text('Continue as guest'),
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 24),
        Center(
          child: Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text(
                'New to Loopin? ',
                style: TextStyle(color: AppColors.muted),
              ),
              TextButton(
                onPressed: _openSignup,
                child: const Text('Create an account'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 900;
            final compact = constraints.maxWidth < 560;
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1440),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: wide ? 36 : (compact ? 20 : 48),
                    vertical: wide ? 28 : 20,
                  ),
                  child: FadeTransition(
                    opacity: _fade,
                    child: SlideTransition(
                      position: _slide,
                      child: wide
                          ? Row(
                              children: [
                                Expanded(
                                  flex: 11,
                                  child: SizedBox(
                                    height: constraints.maxHeight,
                                    child: _brandPanel(compact: false),
                                  ),
                                ),
                                const SizedBox(width: 64),
                                Expanded(
                                  flex: 8,
                                  child: Center(
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 430,
                                      ),
                                      child: SingleChildScrollView(
                                        child: _loginForm(),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            )
                          : SingleChildScrollView(
                              child: Center(
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 460,
                                  ),
                                  child: Column(
                                    children: [
                                      if (compact) ...[
                                        _brandPanel(compact: true),
                                        const SizedBox(height: 34),
                                      ] else ...[
                                        Align(
                                          alignment: Alignment.centerLeft,
                                          child: Image.asset(
                                            'assets/images/Lloopin.png',
                                            height: 54,
                                          ),
                                        ),
                                        const SizedBox(height: 46),
                                      ],
                                      _loginForm(),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _FeatureChip extends StatelessWidget {
  final IconData icon;
  final String label;
  const _FeatureChip({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(.06),
        border: Border.all(color: Colors.white.withOpacity(.08)),
        borderRadius: BorderRadius.circular(30),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: AppColors.accent),
          const SizedBox(width: 7),
          Text(
            label,
            style: const TextStyle(fontSize: 11, color: Colors.white70),
          ),
        ],
      ),
    );
  }
}
