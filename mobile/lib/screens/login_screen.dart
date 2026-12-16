import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../screens/profile_screen.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import 'register_screen.dart';

/// Email/password sign-in connected to the backend, with a guest path.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _obscure = true;
  bool _busy = false;
  String? _errorMessage;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _errorMessage = null;
    });

    final res = await context.read<AppState>().signIn(
      email: _email.text.trim(),
      password: _password.text,
    );

    if (!mounted) return;
    setState(() => _busy = false);

    if (!res.success) {
      setState(() => _errorMessage = res.message);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res.message),
          action: res.isOffline
              ? SnackBarAction(
                  label: 'Guest Mode',
                  onPressed: () => context.read<AppState>().continueAsGuest(),
                )
              : null,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.type;
    final p = context.palette;
    final pad = MediaQuery.paddingOf(context);

    return Scaffold(
      body: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.fromLTRB(
          Space.screen,
          pad.top + Space.s8,
          Space.screen,
          pad.bottom + Space.s24,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: AutofillGroup(
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(
                      alignment: Alignment.centerRight,
                      child: CircleIconButton(
                        icon: AppIcons.settings,
                        tooltip: 'API Settings',
                        onPressed: () => Navigator.of(context).push(
                          FadeSlideRoute(
                            builder: (_) => const SettingsScreen(),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: Space.s32),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        width: Sizes.avatarLarge,
                        height: Sizes.avatarLarge,
                        decoration: BoxDecoration(
                          color: p.accent,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(AppIcons.leaf, size: 28, color: p.onAccent),
                      ),
                    ),
                    const SizedBox(height: Space.s24),
                    Semantics(
                      header: true,
                      child: Text('Spice & Scale', style: t.display),
                    ),
                    const SizedBox(height: Space.s8),
                    Text(
                      'Sri Lankan recipes, smarter weight loss.',
                      style: t.bodySecondary,
                    ),
                    const SizedBox(height: Space.s40),
                    if (_errorMessage != null) ...[
                      NoticeBanner(
                        icon: AppIcons.error,
                        tone: Tone.error,
                        message: _errorMessage!,
                      ),
                      const SizedBox(height: Space.s16),
                    ],
                    TextFormField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      autofillHints: const [AutofillHints.email],
                      decoration: const InputDecoration(
                        hintText: 'Email',
                        prefixIcon: Icon(AppIcons.mail, size: IconSizes.inline),
                      ),
                      validator: (v) {
                        final value = (v ?? '').trim();
                        if (value.isEmpty) return 'Enter your email';
                        if (!value.contains('@') || !value.contains('.')) {
                          return 'Enter a valid email address';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: Space.s12),
                    TextFormField(
                      controller: _password,
                      obscureText: _obscure,
                      textInputAction: TextInputAction.done,
                      autofillHints: const [AutofillHints.password],
                      onFieldSubmitted: (_) => _submit(),
                      decoration: InputDecoration(
                        hintText: 'Password',
                        prefixIcon: const Icon(
                          AppIcons.lock,
                          size: IconSizes.inline,
                        ),
                        suffixIcon: IconButton(
                          tooltip: _obscure ? 'Show password' : 'Hide password',
                          icon: Icon(
                            _obscure ? AppIcons.eyeOff : AppIcons.eye,
                            size: IconSizes.inline,
                          ),
                          onPressed: () => setState(() => _obscure = !_obscure),
                        ),
                      ),
                      validator: (v) => (v ?? '').length < 6
                          ? 'Password must be at least 6 characters'
                          : null,
                    ),
                    const SizedBox(height: Space.s24),
                    AppButton(
                      label: 'Log In',
                      loading: _busy,
                      onPressed: _submit,
                    ),
                    const SizedBox(height: Space.s12),
                    AppButton.secondary(
                      label: 'Continue as Guest',
                      onPressed: _busy
                          ? null
                          : () => context.read<AppState>().continueAsGuest(),
                    ),
                    const SizedBox(height: Space.s32),
                    Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text("Don't have an account?", style: t.bodySecondary),
                        TextButton(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const RegisterScreen(),
                            ),
                          ),
                          child: const Text('Sign Up'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
