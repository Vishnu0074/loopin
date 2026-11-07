import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../bloc/auth_bloc.dart';
import '../theme/app_theme.dart';
import 'signup_page.dart';
import '../widgets/loopin_snackbar.dart';

// ─────────────────────────────────────────────────────────────────────────────
// LoginPage
// ─────────────────────────────────────────────────────────────────────────────
class LoginPage extends StatefulWidget {
  final String initialEmail;
  const LoginPage({super.key, this.initialEmail = ''});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage>
    with SingleTickerProviderStateMixin {
  late final TextEditingController _emailCtrl;
  final _passCtrl = TextEditingController();
  late final AnimationController _anim;
  late final Animation<double> _fade;
  late final Animation<Offset> _slide;
  bool _obscure = true;

  @override
  void initState() {
    super.initState();
    _emailCtrl = TextEditingController(text: widget.initialEmail);
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 820),
    );
    _fade = CurvedAnimation(parent: _anim, curve: Curves.easeOut);
    _slide = Tween<Offset>(
      begin: const Offset(0, .07),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _anim, curve: Curves.easeOutCubic));
    _anim.forward();
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    _anim.dispose();
    super.dispose();
  }

  Future<void> _openSignup() async {
    final email = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const SignupPage()),
    );
    if (email != null && mounted) _emailCtrl.text = email;
  }

  void _submit() {
    final email = _emailCtrl.text.trim();
    final password = _passCtrl.text;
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth;
          final isWide = w >= 860;

          return FadeTransition(
            opacity: _fade,
            child: SlideTransition(
              position: _slide,
              child: isWide
                  ? _WideLayout(
                      emailCtrl: _emailCtrl,
                      passCtrl: _passCtrl,
                      obscure: _obscure,
                      onToggleObscure: () =>
                          setState(() => _obscure = !_obscure),
                      onSubmit: _submit,
                      onOpenSignup: _openSignup,
                    )
                  : _NarrowLayout(
                      emailCtrl: _emailCtrl,
                      passCtrl: _passCtrl,
                      obscure: _obscure,
                      onToggleObscure: () =>
                          setState(() => _obscure = !_obscure),
                      onSubmit: _submit,
                      onOpenSignup: _openSignup,
                      compact: w < 480,
                    ),
            ),
          );
        },
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Wide layout  (≥ 860 px) — full-height split: brand panel left, form right
// ─────────────────────────────────────────────────────────────────────────────
class _WideLayout extends StatelessWidget {
  final TextEditingController emailCtrl;
  final TextEditingController passCtrl;
  final bool obscure;
  final VoidCallback onToggleObscure;
  final VoidCallback onSubmit;
  final VoidCallback onOpenSignup;

  const _WideLayout({
    required this.emailCtrl,
    required this.passCtrl,
    required this.obscure,
    required this.onToggleObscure,
    required this.onSubmit,
    required this.onOpenSignup,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        // ── LEFT — brand panel ──────────────────────────────────────────────
        const Expanded(flex: 55, child: _BrandPanel(isWide: true)),

        // ── RIGHT — form panel ──────────────────────────────────────────────
        Expanded(
          flex: 45,
          child: Container(
            color: AppColors.background,
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 48,
                  vertical: 32,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: _WebLoginForm(
                    emailCtrl: emailCtrl,
                    passCtrl: passCtrl,
                    obscure: obscure,
                    onToggleObscure: onToggleObscure,
                    onSubmit: onSubmit,
                    onOpenSignup: onOpenSignup,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Narrow layout  (< 860 px) — full-screen phone design
//   • Background fills entire screen with gradient + orb glow
//   • Top half: logo + tagline hero
//   • Bottom sheet-style card: compact login form, anchored to bottom
// ─────────────────────────────────────────────────────────────────────────────
class _NarrowLayout extends StatelessWidget {
  final TextEditingController emailCtrl;
  final TextEditingController passCtrl;
  final bool obscure;
  final bool compact;
  final VoidCallback onToggleObscure;
  final VoidCallback onSubmit;
  final VoidCallback onOpenSignup;

  const _NarrowLayout({
    required this.emailCtrl,
    required this.passCtrl,
    required this.obscure,
    required this.compact,
    required this.onToggleObscure,
    required this.onSubmit,
    required this.onOpenSignup,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        // ── Full-screen gradient background ───────────────────────────────
        Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF1A0A14), Color(0xFF0D0D0D)],
              stops: [0.0, 0.55],
            ),
          ),
        ),

        // ── Pink glow orb behind logo ─────────────────────────────────────
        Positioned(
          top: -60,
          left: 0,
          right: 0,
          child: Center(child: _Orb(size: 320, opacity: 0.18)),
        ),

        // ── Faint floating notes ──────────────────────────────────────────
        const Positioned(
          top: 72,
          right: 36,
          child: _FloatingNote('♪', 22, .15),
        ),
        const Positioned(
          top: 130,
          left: 28,
          child: _FloatingNote('♫', 16, .10),
        ),
        const Positioned(
          top: 200,
          right: 60,
          child: _FloatingNote('♩', 18, .08),
        ),

        // ── Top hero: logo + tagline ──────────────────────────────────────
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 32, 28, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Image.asset(
                  'assets/images/Lloopin.png',
                  height: compact ? 38 : 46,
                  fit: BoxFit.contain,
                ),
                SizedBox(height: compact ? 16 : 20),
                Text(
                  'One play is\nnever enough.',
                  style: AppFonts.display(
                    fontSize: compact ? 52 : 64,
                    fontWeight: FontWeight.w700,
                    height: 1.0,
                    letterSpacing: 0,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Your music. Your loop. Forever.',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.5),
                    fontSize: 17,
                    fontFamily: 'Tangerine',
                    fontFamilyFallback: const ['cursive', 'serif'],
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),

        // ── Bottom card: form ─────────────────────────────────────────────
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: _PhoneFormCard(
            emailCtrl: emailCtrl,
            passCtrl: passCtrl,
            obscure: obscure,
            compact: compact,
            onToggleObscure: onToggleObscure,
            onSubmit: onSubmit,
            onOpenSignup: onOpenSignup,
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Phone form card — rounded top card anchored to bottom of screen
// ─────────────────────────────────────────────────────────────────────────────
class _PhoneFormCard extends StatelessWidget {
  final TextEditingController emailCtrl;
  final TextEditingController passCtrl;
  final bool obscure;
  final bool compact;
  final VoidCallback onToggleObscure;
  final VoidCallback onSubmit;
  final VoidCallback onOpenSignup;

  const _PhoneFormCard({
    required this.emailCtrl,
    required this.passCtrl,
    required this.obscure,
    required this.compact,
    required this.onToggleObscure,
    required this.onSubmit,
    required this.onOpenSignup,
  });

  @override
  Widget build(BuildContext context) {
    final bottomPad =
        MediaQuery.of(context).viewInsets.bottom +
        MediaQuery.of(context).padding.bottom;
    final hp = compact ? 20.0 : 24.0;

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.5),
            blurRadius: 32,
            offset: const Offset(0, -8),
          ),
        ],
      ),
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(hp, 8, hp, bottomPad + 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            // Handle bar
            Center(
              child: Container(
                margin: const EdgeInsets.only(top: 10, bottom: 20),
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),

            // Greeting
            Text(
              'Welcome back',
              style: AppFonts.display(
                fontSize: compact ? 46 : 54,
                fontWeight: FontWeight.w700,
                height: 1.0,
                letterSpacing: 0,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Sign in to pick up where you left off.',
              style: TextStyle(
                color: AppColors.muted,
                fontSize: 13,
                height: 1.4,
              ),
            ),
            SizedBox(height: compact ? 20 : 24),

            // Email field
            TextField(
              controller: emailCtrl,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              style: const TextStyle(fontSize: 15),
              decoration: InputDecoration(
                labelText: 'Email address',
                labelStyle: const TextStyle(
                  fontFamily: 'Tangerine',
                  fontFamilyFallback: ['cursive', 'serif'],
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: Colors.white54,
                ),
                prefixIcon: const Icon(Icons.mail_outline_rounded, size: 20),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 16,
                ),
              ),
            ),
            const SizedBox(height: 14),

            // Password field
            TextField(
              controller: passCtrl,
              obscureText: obscure,
              onSubmitted: (_) => onSubmit(),
              style: const TextStyle(fontSize: 15),
              decoration: InputDecoration(
                labelText: 'Password',
                labelStyle: const TextStyle(
                  fontFamily: 'Tangerine',
                  fontFamilyFallback: ['cursive', 'serif'],
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: Colors.white54,
                ),
                prefixIcon: const Icon(Icons.lock_outline_rounded, size: 20),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 16,
                ),
                suffixIcon: IconButton(
                  onPressed: onToggleObscure,
                  icon: Icon(
                    obscure
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    size: 20,
                  ),
                ),
              ),
            ),
            SizedBox(height: compact ? 20 : 24),

            // Buttons
            BlocConsumer<AuthBloc, AuthState>(
              listener: (context, state) {
                if (state is AuthUnauthenticated && state.message != null) {
                  LoopinSnackBar.show(context, state.message!);
                }
              },
              builder: (context, state) {
                final loading = state is AuthLoading;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Sign in
                    SizedBox(
                      height: 52,
                      child: FilledButton(
                        onPressed: loading ? null : onSubmit,
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.accent,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                          elevation: 0,
                        ),
                        child: loading
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text(
                                'Sign in',
                                style: TextStyle(
                                  fontFamily: 'Tangerine',
                                  fontFamilyFallback: ['cursive', 'serif'],
                                  fontSize: 28,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(height: 10),

                    // Guest
                    SizedBox(
                      height: 48,
                      child: OutlinedButton.icon(
                        onPressed: loading
                            ? null
                            : () => context.read<AuthBloc>().add(
                                const GuestRequested(),
                              ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white60,
                          side: BorderSide(
                            color: Colors.white.withValues(alpha: 0.12),
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        icon: const Icon(
                          Icons.person_outline_rounded,
                          size: 17,
                        ),
                        label: const Text(
                          'Continue as guest',
                          style: TextStyle(
                            fontFamily: 'Tangerine',
                            fontFamilyFallback: ['cursive', 'serif'],
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),

            SizedBox(height: compact ? 16 : 20),

            // Sign up row
            Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'New to Loopin? ',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.4),
                      fontSize: 13,
                    ),
                  ),
                  GestureDetector(
                    onTap: onOpenSignup,
                    child: Text(
                      'Create an account',
                      style: TextStyle(
                        color: AppColors.accent,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        decoration: TextDecoration.underline,
                        decorationColor: AppColors.accent.withValues(
                          alpha: 0.5,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Brand panel — full-height on wide screens
// ─────────────────────────────────────────────────────────────────────────────
class _BrandPanel extends StatelessWidget {
  final bool isWide;
  const _BrandPanel({required this.isWide});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1A0A14), Color(0xFF160D18), Color(0xFF0D0D0D)],
          stops: [0.0, 0.5, 1.0],
        ),
      ),
      child: Stack(
        children: [
          // Decorative orbs
          Positioned(
            top: -80,
            right: -60,
            child: _Orb(size: 340, opacity: 0.14),
          ),
          Positioned(
            bottom: -60,
            left: -40,
            child: _Orb(size: 220, opacity: 0.08),
          ),

          // Floating notes
          const Positioned(
            top: 60,
            right: 56,
            child: _FloatingNote('♪', 28, .18),
          ),
          const Positioned(
            top: 160,
            left: 32,
            child: _FloatingNote('♫', 20, .12),
          ),
          const Positioned(
            bottom: 180,
            right: 80,
            child: _FloatingNote('♬', 32, .10),
          ),
          const Positioned(
            bottom: 90,
            left: 56,
            child: _FloatingNote('♩', 22, .14),
          ),

          // Content
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 56),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Image.asset(
                  'assets/images/Lloopin.png',
                  height: 54,
                  fit: BoxFit.contain,
                ),
                const Spacer(),

                Text(
                  'One play is\nnever enough.',
                  style: AppFonts.display(
                    fontSize: 80,
                    fontWeight: FontWeight.w700,
                    height: 1.0,
                    letterSpacing: 0,
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  'Find your rhythm. Keep your favourites close.\nLet every track take you somewhere.',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.6),
                    fontSize: 20,
                    height: 1.75,
                    fontFamily: 'Tangerine',
                    fontFamilyFallback: const ['cursive', 'serif'],
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 28),

                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: const [
                    _Chip(
                      icon: Icons.headphones_rounded,
                      label: 'Made for listening',
                    ),
                    _Chip(
                      icon: Icons.favorite_rounded,
                      label: 'Personal library',
                    ),
                    _Chip(icon: Icons.loop_rounded, label: 'Endless loops'),
                  ],
                ),

                const Spacer(),

                Row(
                  children: [
                    Container(
                      width: 28,
                      height: 2,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            AppColors.accent,
                            AppColors.accent.withValues(alpha: 0),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'Because one play is never enough.',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.38),
                        fontSize: 12,
                        letterSpacing: .4,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Web login form — used in the wide split layout
// ─────────────────────────────────────────────────────────────────────────────
class _WebLoginForm extends StatelessWidget {
  final TextEditingController emailCtrl;
  final TextEditingController passCtrl;
  final bool obscure;
  final VoidCallback onToggleObscure;
  final VoidCallback onSubmit;
  final VoidCallback onOpenSignup;

  const _WebLoginForm({
    required this.emailCtrl,
    required this.passCtrl,
    required this.obscure,
    required this.onToggleObscure,
    required this.onSubmit,
    required this.onOpenSignup,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Welcome back',
          style: AppFonts.display(
            fontSize: 60,
            fontWeight: FontWeight.w700,
            letterSpacing: 0,
            height: 1.0,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Sign in to pick up right where you left off.',
          style: TextStyle(color: AppColors.muted, fontSize: 14, height: 1.5),
        ),
        const SizedBox(height: 32),

        TextField(
          controller: emailCtrl,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          style: const TextStyle(fontSize: 15),
          decoration: InputDecoration(
            labelText: 'Email address',
            labelStyle: const TextStyle(
              fontFamily: 'Tangerine',
              fontFamilyFallback: ['cursive', 'serif'],
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: Colors.white54,
            ),
            hintText: 'you@example.com',
            hintStyle: TextStyle(
              color: Colors.white.withValues(alpha: 0.25),
              fontSize: 14,
            ),
            prefixIcon: const Icon(Icons.mail_outline_rounded, size: 20),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 18,
              vertical: 18,
            ),
          ),
        ),
        const SizedBox(height: 16),

        TextField(
          controller: passCtrl,
          obscureText: obscure,
          onSubmitted: (_) => onSubmit(),
          style: const TextStyle(fontSize: 15),
          decoration: InputDecoration(
            labelText: 'Password',
            labelStyle: const TextStyle(
              fontFamily: 'Tangerine',
              fontFamilyFallback: ['cursive', 'serif'],
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: Colors.white54,
            ),
            hintText: '••••••••',
            hintStyle: TextStyle(
              color: Colors.white.withValues(alpha: 0.25),
              fontSize: 14,
            ),
            prefixIcon: const Icon(Icons.lock_outline_rounded, size: 20),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 18,
              vertical: 18,
            ),
            suffixIcon: IconButton(
              onPressed: onToggleObscure,
              icon: Icon(
                obscure
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                size: 20,
              ),
            ),
          ),
        ),
        const SizedBox(height: 28),

        BlocConsumer<AuthBloc, AuthState>(
          listener: (context, state) {
            if (state is AuthUnauthenticated && state.message != null) {
              LoopinSnackBar.show(context, state.message!);
            }
          },
          builder: (context, state) {
            final loading = state is AuthLoading;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 54,
                  child: FilledButton(
                    onPressed: loading ? null : onSubmit,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.accent,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      elevation: 0,
                    ),
                    child: loading
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Text(
                            'Sign in',
                            style: TextStyle(
                              fontFamily: 'Tangerine',
                              fontFamilyFallback: ['cursive', 'serif'],
                              fontSize: 28,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.3,
                            ),
                          ),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 52,
                  child: OutlinedButton.icon(
                    onPressed: loading
                        ? null
                        : () => context.read<AuthBloc>().add(
                            const GuestRequested(),
                          ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white70,
                      side: BorderSide(
                        color: Colors.white.withValues(alpha: 0.14),
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    icon: const Icon(Icons.person_outline_rounded, size: 18),
                    label: const Text(
                      'Continue as guest',
                      style: TextStyle(
                        fontFamily: 'Tangerine',
                        fontFamilyFallback: ['cursive', 'serif'],
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),

        const SizedBox(height: 28),

        Row(
          children: [
            Expanded(
              child: Divider(color: Colors.white.withValues(alpha: 0.1)),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Text(
                'New to Loopin?',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.38),
                  fontSize: 12,
                ),
              ),
            ),
            Expanded(
              child: Divider(color: Colors.white.withValues(alpha: 0.1)),
            ),
          ],
        ),
        const SizedBox(height: 14),

        SizedBox(
          height: 50,
          child: OutlinedButton(
            onPressed: onOpenSignup,
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.accent,
              side: BorderSide(
                color: AppColors.accent.withValues(alpha: 0.5),
                width: 1.2,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              backgroundColor: AppColors.accent.withValues(alpha: 0.04),
            ),
            child: const Text(
              'Create an account',
              style: TextStyle(
                fontFamily: 'Tangerine',
                fontFamilyFallback: ['cursive', 'serif'],
                fontSize: 24,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Helpers
// ─────────────────────────────────────────────────────────────────────────────
class _Orb extends StatelessWidget {
  final double size;
  final double opacity;
  const _Orb({required this.size, required this.opacity});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [
            AppColors.accent.withValues(alpha: opacity),
            AppColors.accent.withValues(alpha: 0),
          ],
        ),
      ),
    );
  }
}

class _FloatingNote extends StatelessWidget {
  final String symbol;
  final double size;
  final double opacity;
  const _FloatingNote(this.symbol, this.size, this.opacity);

  @override
  Widget build(BuildContext context) {
    return Transform.rotate(
      angle: -math.pi / 12,
      child: Text(
        symbol,
        style: TextStyle(
          fontSize: size,
          color: Colors.white.withValues(alpha: opacity),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  final IconData icon;
  final String label;
  const _Chip({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.055),
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
        borderRadius: BorderRadius.circular(32),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: AppColors.accent),
          const SizedBox(width: 7),
          Text(
            label,
            style: const TextStyle(fontSize: 12, color: Colors.white70),
          ),
        ],
      ),
    );
  }
}
