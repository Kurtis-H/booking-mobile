import 'package:material_ui/material_ui.dart';

import '../session.dart';
import '../theme.dart';

/// Runs a sign-in, shows its error, and pops with true when it succeeds.
mixin _Attempt<T extends StatefulWidget> on State<T> {
  String? error;
  bool busy = false;

  Future<void> attempt(Future<void> Function(Session session) action) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action(SessionScope.of(context));
      if (mounted) Navigator.of(context).pop(true);
    } on SignInException catch (e) {
      if (mounted) setState(() => error = e.message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}

Widget _field({
  required String id,
  required TextEditingController controller,
  required String label,
  bool password = false,
  String? helper,
  String? error,
  Iterable<String>? autofill,
  TextInputType? keyboard,
  TextInputAction? action,
  ValueChanged<String>? onSubmitted,
}) =>
    Semantics(
      identifier: id,
      child: TextField(
        key: ValueKey(id),
        controller: controller,
        obscureText: password,
        autocorrect: false,
        enableSuggestions: !password && keyboard != TextInputType.emailAddress,
        keyboardType: keyboard,
        textInputAction: action,
        autofillHints: autofill,
        decoration: InputDecoration(
          labelText: label,
          helperText: helper,
          helperMaxLines: 2,
          errorText: error,
          errorMaxLines: 3,
          border: const OutlineInputBorder(),
        ),
        onSubmitted: onSubmitted,
      ),
    );

/// Returns true (via Navigator.pop) when sign-in succeeds.
class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key});

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> with _Attempt<SignInScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _key = TextEditingController();

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _key.dispose();
    super.dispose();
  }

  void _signIn() => attempt((s) => s.signIn(_email.text, _password.text));

  Future<void> _createAccount() async {
    final created = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (_) => const SignUpScreen()));
    if (created == true && mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final notice = SessionScope.of(context).notice;
    return Scaffold(
      appBar: AppBar(title: const Text('Sign in')),
      body: AutofillGroup(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const Icon(Icons.confirmation_number_outlined, size: 40, color: Palette.accent),
            const SizedBox(height: 12),
            Text('Sign in to book seats', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 4),
            if (notice != null)
              Semantics(
                liveRegion: true,
                child: Container(
                  key: const ValueKey('session-notice'),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Palette.accentSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(notice),
                ),
              )
            else
              const Text(
                'You can browse events without signing in.',
                style: TextStyle(color: Palette.muted),
              ),
            const SizedBox(height: 20),
            _field(
              id: 'email-field',
              controller: _email,
              label: 'Email',
              keyboard: TextInputType.emailAddress,
              action: TextInputAction.next,
              autofill: const [AutofillHints.email, AutofillHints.username],
            ),
            const SizedBox(height: 12),
            _field(
              id: 'password-field',
              controller: _password,
              label: 'Password',
              password: true,
              error: error,
              action: TextInputAction.done,
              autofill: const [AutofillHints.password],
              onSubmitted: busy ? null : (_) => _signIn(),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: busy ? null : _signIn,
              child: Text(busy ? 'Signing in…' : 'Sign in'),
            ),
            TextButton(
              onPressed: busy ? null : _createAccount,
              child: const Text('Create an account'),
            ),
            if ((Session.demoEmail, Session.demoPassword) case (final email?, final password?)) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Palette.accentSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                        'This is a demo of the booking API. You can sign in as a test buyer.'),
                    TextButton(
                      onPressed: busy ? null : () => attempt((s) => s.signIn(email, password)),
                      child: const Text('Use the demo account'),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 8),
            ExpansionTile(
              key: const ValueKey('api-key-option'),
              tilePadding: EdgeInsets.zero,
              title: const Text('Use an API key instead (for testers)'),
              childrenPadding: const EdgeInsets.only(bottom: 8),
              children: [
                _field(
                  id: 'api-key-field',
                  controller: _key,
                  label: 'API key',
                  password: true,
                  onSubmitted: busy ? null : (v) => attempt((s) => s.signInWithKey(v)),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: busy ? null : () => attempt((s) => s.signInWithKey(_key.text)),
                  child: const Text('Sign in with the key'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Returns true (via Navigator.pop) when the account is made and signed in.
class SignUpScreen extends StatefulWidget {
  const SignUpScreen({super.key});

  @override
  State<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends State<SignUpScreen> with _Attempt<SignUpScreen> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  void _create() => attempt((s) => s.signUp(_name.text, _email.text, _password.text));

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Create an account')),
        body: AutofillGroup(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              _field(
                id: 'name-field',
                controller: _name,
                label: 'Name',
                action: TextInputAction.next,
                autofill: const [AutofillHints.name],
              ),
              const SizedBox(height: 12),
              _field(
                id: 'email-field',
                controller: _email,
                label: 'Email',
                keyboard: TextInputType.emailAddress,
                action: TextInputAction.next,
                autofill: const [AutofillHints.email],
              ),
              const SizedBox(height: 12),
              _field(
                id: 'new-password-field',
                controller: _password,
                label: 'Password',
                password: true,
                helper: 'At least ${Session.minPasswordLength} characters. '
                    'A short phrase is easy to remember.',
                error: error,
                action: TextInputAction.done,
                autofill: const [AutofillHints.newPassword],
                onSubmitted: busy ? null : (_) => _create(),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: busy ? null : _create,
                child: Text(busy ? 'Creating your account…' : 'Create account'),
              ),
            ],
          ),
        ),
      );
}
