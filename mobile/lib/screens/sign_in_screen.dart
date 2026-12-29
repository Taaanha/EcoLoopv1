import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key, required this.client});
  final SupabaseClient client;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _name = TextEditingController();
  bool _creating = false;
  bool _busy = false;
  String? _error;
  String? _success;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
      _success = null;
    });
    try {
      if (_creating) {
        final result = await widget.client.auth.signUp(
          email: _email.text.trim(),
          password: _password.text,
          data: {'display_name': _name.text.trim()},
        );
        if (result.session == null) {
          _success = 'Check your email to confirm your account, then sign in.';
        }
      } else {
        await widget.client.auth.signInWithPassword(
          email: _email.text.trim(),
          password: _password.text,
        );
      }
    } on AuthException catch (e) {
      _error = e.message;
    } catch (e) {
      _error = 'Could not connect to Supabase. Check the app configuration and connection.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(26),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: const Color(0xff173f31),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Icon(Icons.eco, color: Color(0xffd7e8ba)),
                  ),
                  const SizedBox(height: 28),
                  const Text(
                    'ECOLOOP · COMMUNITY CLIMATE',
                    style: TextStyle(
                      letterSpacing: 1.5,
                      fontWeight: FontWeight.w700,
                      fontSize: 11,
                      color: Color(0xff6f8577),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _creating ? 'Grow the good.' : 'Welcome back.',
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: const Color(0xff1a4937),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _creating
                        ? 'Create an account to track your community impact.'
                        : 'Sign in to see your climate impact and keep the loop moving.',
                    style: const TextStyle(
                      color: Color(0xff76847b),
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 26),
                  Form(
                    key: _form,
                    child: Column(
                      children: [
                        if (_creating) ...[
                          TextFormField(
                            controller: _name,
                            decoration: const InputDecoration(
                              labelText: 'Display name',
                              prefixIcon: Icon(Icons.person_outline),
                            ),
                            validator: (v) => (v == null || v.trim().isEmpty)
                                ? 'Enter your name'
                                : null,
                          ),
                          const SizedBox(height: 12),
                        ],
                        TextFormField(
                          controller: _email,
                          keyboardType: TextInputType.emailAddress,
                          decoration: const InputDecoration(
                            labelText: 'Email',
                            prefixIcon: Icon(Icons.mail_outline),
                          ),
                          validator: (v) => (v == null || !v.contains('@'))
                              ? 'Enter a valid email'
                              : null,
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _password,
                          obscureText: true,
                          decoration: const InputDecoration(
                            labelText: 'Password',
                            prefixIcon: Icon(Icons.lock_outline),
                          ),
                          validator: (v) => (v == null || v.length < 8)
                              ? 'Use at least 8 characters'
                              : null,
                        ),
                        if (_error != null) _Notice(_error!, isError: true),
                        if (_success != null) _Notice(_success!),
                        const SizedBox(height: 16),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: _busy ? null : _submit,
                            icon: _busy
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.arrow_forward),
                            label: Text(
                              _creating ? 'Create account' : 'Sign in',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Align(
                    alignment: Alignment.center,
                    child: TextButton(
                      onPressed: _busy
                          ? null
                          : () => setState(() {
                              _creating = !_creating;
                              _error = null;
                              _success = null;
                            }),
                      child: Text(
                        _creating
                            ? 'Already have an account? Sign in'
                            : 'New to EcoLoop? Create an account',
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  const _PrivacyNote(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice(this.message, {this.isError = false});
  final String message;
  final bool isError;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(top: 12),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: isError ? const Color(0xffffefed) : const Color(0xffeaf3e9),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Text(
      message,
      style: TextStyle(
        color: isError ? const Color(0xffa33b31) : const Color(0xff406b48),
        fontSize: 13,
      ),
    ),
  );
}

class _PrivacyNote extends StatelessWidget {
  const _PrivacyNote();
  @override
  Widget build(BuildContext context) => const Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(Icons.shield_outlined, size: 17, color: Color(0xff66806c)),
      SizedBox(width: 8),
      Expanded(
        child: Text(
          'Your records are private to your account. Community summaries only show area totals after at least five households contribute.',
          style: TextStyle(
            fontSize: 11,
            color: Color(0xff7d8981),
            height: 1.45,
          ),
        ),
      ),
    ],
  );
}
