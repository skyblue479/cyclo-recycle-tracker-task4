import 'package:material_ui/material_ui.dart';

import '../services/cyclo_repository.dart';
import 'admin_dashboard_screen.dart';
import 'admin_widgets.dart';

class AdminLoginScreen extends StatefulWidget {
  final CycloRepository repository;
  const AdminLoginScreen({super.key, required this.repository});

  @override
  State<AdminLoginScreen> createState() => _AdminLoginScreenState();
}

class _AdminLoginScreenState extends State<AdminLoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _hidePassword = true;
  String? _loginError;

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _login() {
    if (!_formKey.currentState!.validate()) return;
    final admin = widget.repository.authenticateAdmin(
      _usernameController.text.trim(),
      _passwordController.text,
    );
    if (admin == null) {
      setState(() => _loginError = 'Invalid admin username or password.');
      return;
    }
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => AdminDashboardScreen(
          repository: widget.repository,
          adminName: admin.displayName,
        ),
      ),
    );
  }

  InputDecoration _decoration(String label, IconData icon) => InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, color: adminPrimaryGreen),
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Colors.black12)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: adminPrimaryGreen, width: 1.5)),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: adminBackground,
      appBar: AppBar(
        title: const Text('Admin Portal', style: TextStyle(fontWeight: FontWeight.bold)),
        foregroundColor: adminPrimaryGreen,
        backgroundColor: Colors.white,
        elevation: 0,
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Card(
                color: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          width: 74,
                          height: 74,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: adminLightGreen, borderRadius: BorderRadius.circular(22)),
                          child: const Icon(Icons.admin_panel_settings_outlined, size: 42, color: adminPrimaryGreen),
                        ),
                        const SizedBox(height: 18),
                        const Text('CYCLO ADMIN', style: TextStyle(color: adminDarkGreen, fontSize: 24, fontWeight: FontWeight.w900, letterSpacing: 1.4)),
                        const SizedBox(height: 5),
                        const Text('Sign in to manage recycling submissions.', style: TextStyle(color: Colors.grey)),
                        const SizedBox(height: 22),
                        TextFormField(
                          controller: _usernameController,
                          textInputAction: TextInputAction.next,
                          decoration: _decoration('Admin username', Icons.person_outline),
                          validator: (value) => value == null || value.trim().isEmpty ? 'Please enter your username.' : null,
                          onChanged: (_) => setState(() => _loginError = null),
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _passwordController,
                          obscureText: _hidePassword,
                          onFieldSubmitted: (_) => _login(),
                          decoration: _decoration('Password', Icons.lock_outline).copyWith(
                            suffixIcon: IconButton(
                              tooltip: _hidePassword ? 'Show password' : 'Hide password',
                              onPressed: () => setState(() => _hidePassword = !_hidePassword),
                              icon: Icon(_hidePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                            ),
                          ),
                          validator: (value) => value == null || value.isEmpty ? 'Please enter your password.' : null,
                          onChanged: (_) => setState(() => _loginError = null),
                        ),
                        if (_loginError != null) ...[
                          const SizedBox(height: 12),
                          Text(_loginError!, style: const TextStyle(color: Colors.red, fontWeight: FontWeight.w600)),
                        ],
                        const SizedBox(height: 20),
                        SizedBox(
                          height: 50,
                          child: ElevatedButton.icon(
                            onPressed: _login,
                            icon: const Icon(Icons.login),
                            label: const Text('Sign In'),
                            style: ElevatedButton.styleFrom(backgroundColor: adminPrimaryGreen, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                          ),
                        ),
                        const SizedBox(height: 15),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(color: adminLightGreen, borderRadius: BorderRadius.circular(13)),
                          child: const Text('Demo credentials\nUsername: admin\nPassword: admin123', style: TextStyle(color: adminDarkGreen, fontSize: 12, height: 1.5)),
                        ),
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
  }
}
