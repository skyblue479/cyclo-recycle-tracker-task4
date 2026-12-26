import 'dart:async';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart' show FirebaseFirestore;
import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuth, User, FirebaseAuthException;
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/semantics.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'admin/admin_login_screen.dart';
import 'admin/admin_dashboard_screen.dart';
import 'firebase_options.dart';
import 'models/app_notification.dart';
import 'models/collection_point.dart';
import 'models/recycle_record.dart';
import 'models/user.dart';
import 'services/cyclo_repository.dart';
import 'services/firebase_identity_service.dart';
import 'services/in_memory_cyclo_repository.dart';
import 'services/integration_session_factory.dart';
import 'services/integration_session_gate.dart';
import 'services/firestore_cyclo_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final app = await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  debugPrint('Firebase initialized: ${app.options.projectId}');

  final auth = FirebaseAuth.instanceFor(app: app);
  final db = FirebaseFirestore.instanceFor(app: app);
  final identityService = FirebaseIdentityService(auth: auth, firestore: db);
  // Use the verified Firebase session and persistent repository. The separate
  // emulator entry point continues to inject its own isolated clients.
  runApp(CycloApp(identityService: identityService,
    integrationSessionFactory: liveSessionFactory(auth, db)));

  if (kIsWeb) {
    SemanticsBinding.instance.ensureSemantics();
  }
}

const Color primaryGreen = Color(0xFF237A57);
const Color darkGreen = Color(0xFF185C40);
const Color lightGreen = Color(0xFFE8F5EE);
const Color backgroundColor = Color(0xFFF7FAF8);

class Voucher {
  final String name;
  final String merchant;
  final String category;
  final String description;
  final String terms;
  final int points;
  final IconData icon;
  final Color color;

  const Voucher({
    required this.name,
    required this.merchant,
    required this.category,
    required this.description,
    required this.terms,
    required this.points,
    required this.icon,
    required this.color,
  });
}

class RedemptionRecord {
  final String voucherName;
  final String merchant;
  final int points;
  final String code;
  final DateTime date;
  final DateTime expiryDate;

  const RedemptionRecord({
    required this.voucherName,
    required this.merchant,
    required this.points,
    required this.code,
    required this.date,
    required this.expiryDate,
  });
}


class CycloApp extends StatefulWidget {
  // Null only for the isolated legacy baseline and widget tests.
  final FirebaseIdentityService? identityService;
  final IntegrationSessionFactory? integrationSessionFactory;
  const CycloApp({super.key, this.identityService, this.integrationSessionFactory})
      : assert(integrationSessionFactory == null || identityService != null);

  @override
  State<CycloApp> createState() => _CycloAppState();
}

class _CycloAppState extends State<CycloApp> {
  late final CycloRepository repository = InMemoryCycloRepository(
    includeDemoAccounts: widget.identityService == null,
  );
  final Map<String, CycloUser> accounts = {};
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();
  final _rootNavigator = GlobalKey<NavigatorState>();
  StreamSubscription<User?>? _authSubscription;
  StreamSubscription<String?>? _adminRoleSubscription;
  int _adminWatchGeneration = 0;
  bool _initialAuthEvent = true;
  bool _restoringSession = false;
  String? _restoringUid;
  CycloUser? currentUser;
  String? _adminUid;
  String? _adminName;
  bool _showAdminLogin = false;
  bool _switching = false;
  bool _signOutFailed = false;

  @override
  void initState() {
    super.initState();
    final service = widget.identityService;
    if (service == null) return;
    _restoringSession = true;
    _authSubscription = service.authChanges.listen(
      _onAuthChanged,
      onError: (Object error) {
        if (!mounted) return;
        _initialAuthEvent = false;
        unawaited(_switchMode(false));
      },
    );
  }

  void _onAuthChanged(User? user) {
    if (!mounted) return;
    if (_initialAuthEvent) {
      _initialAuthEvent = false;
      _restoringUid = user?.uid;
      if (user == null) {
        setState(() => _restoringSession = false);
      } else {
        unawaited(_restoreSession(user));
      }
      return;
    }
    if (_restoringSession && user?.uid != _restoringUid) {
      setState(() {
        _restoringSession = false;
        _restoringUid = null;
      });
    }
    // Explicit login callbacks own new sign-ins. A changed account must never
    // inherit the current dashboard (including changes from another tab).
    if ((currentUser != null && user?.uid != currentUser!.uid) ||
        (_adminUid != null && user?.uid != _adminUid)) {
      _stopAdminWatch();
      _rootNavigator.currentState?.popUntil((route) => route.isFirst);
      setState(() {
        currentUser = null;
        _adminUid = null;
        _adminName = null;
        _showAdminLogin = false;
      });
    }
  }

  bool _canRestore(String uid) => mounted && _restoringSession &&
      !_switching && _restoringUid == uid &&
      widget.identityService?.currentUser?.uid == uid;

  Future<void> _restoreSession(User user) async {
    final service = widget.identityService!;
    final uid = user.uid;
    const timeout = Duration(seconds: 15);
    try {
      // Revalidate the restored account rather than trusting stored UI state.
      await user.reload().timeout(timeout);
      if (!_canRestore(uid)) return;
      final adminName = await service.activeAdminDisplayName().timeout(timeout);
      if (!_canRestore(uid)) return;
      if (adminName != null) {
        setState(() {
          _adminUid = uid;
          _adminName = adminName;
          _showAdminLogin = true;
          _restoringSession = false;
          _restoringUid = null;
        });
        _watchAdmin(uid);
        return;
      }
      final profile = await service.loadProfile().timeout(timeout);
      if (!_canRestore(uid)) return;
      if (profile == null) {
        // Missing profiles can be recovered using the existing login form.
        await _switchMode(false);
        return;
      }
      setState(() {
        currentUser = CycloUser(
          uid: profile.uid,
          fullName: profile.fullName,
          username: profile.username,
          email: profile.email,
          password: '',
        );
        _restoringSession = false;
        _restoringUid = null;
      });
    } catch (_) {
      if (_canRestore(uid)) {
        await _switchMode(false);
        if (mounted) {
          _messengerKey.currentState?.showSnackBar(
            const SnackBar(content: Text('Session could not be verified. Please sign in again.')),
          );
        }
      }
    } finally {
      if (mounted && _restoringSession && _restoringUid == uid) {
        setState(() {
          _restoringSession = false;
          _restoringUid = null;
        });
      }
    }
  }

  void _stopAdminWatch() {
    _adminWatchGeneration++;
    final old = _adminRoleSubscription;
    _adminRoleSubscription = null;
    if (old != null) unawaited(old.cancel());
  }

  void _watchAdmin(String uid) {
    _stopAdminWatch();
    final generation = _adminWatchGeneration;
    final service = widget.identityService!;
    bool isCurrent() => mounted && !_switching &&
        generation == _adminWatchGeneration && _adminUid == uid &&
        service.currentUser?.uid == uid;

    void revoke() {
      if (!isCurrent()) return;
      unawaited(_switchMode(true));
      _messengerKey.currentState?.showSnackBar(
        const SnackBar(content: Text('Admin authorization is no longer verified. Please sign in again.')),
      );
    }

    _adminRoleSubscription = service.watchActiveAdminDisplayName(uid).listen(
      (name) {
        if (!isCurrent()) return;
        if (name == null) {
          revoke();
        } else if (name != _adminName) {
          setState(() => _adminName = name);
        }
      },
      onError: (Object error) => revoke(),
    );
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    _stopAdminWatch();
    repository.dispose();
    super.dispose();
  }

  Future<void> _switchMode(bool admin) async {
    if (_switching || !mounted) return;
    _stopAdminWatch();
    _rootNavigator.currentState?.popUntil((route) => route.isFirst);
    // Hide the protected dashboard immediately, even if sign-out fails.
    setState(() {
      _switching = true;
      _signOutFailed = false;
      _restoringSession = false;
      _restoringUid = null;
      currentUser = null;
      _adminUid = null;
      _adminName = null;
      _showAdminLogin = admin;
    });
    try {
      await widget.identityService?.signOut();
    } catch (_) {
      if (mounted) setState(() => _signOutFailed = true);
    } finally {
      if (mounted) setState(() => _switching = false);
    }
  }

  Future<void> _logout() => _switchMode(false);

  Future<void> _handleAdminAuthenticated(String uid, String name) async {
    final service = widget.identityService;
    if (service == null || service.currentUser?.uid != uid ||
        !_showAdminLogin || _switching) {
      throw StateError('Admin session changed.');
    }
    // The login screen already checked the active role on the server.
    if (!mounted) return;
    setState(() {
      currentUser = null;
      _adminUid = uid;
      _adminName = name;
    });
    _watchAdmin(uid);
  }

  Future<void> _handleAuthenticated(CycloUser user) async {
    final service = widget.identityService;
    if (service != null) {
      if (_switching || _showAdminLogin || user.uid == null ||
          service.currentUser?.uid != user.uid) {
        throw StateError('Authentication session changed.');
      }
      // No legacy password or account copy. The profile already lives in Firestore.
      if (mounted) setState(() => currentUser = user);
      return;
    }
    final existing = repository.users.where(
      (item) => item.username.toLowerCase() == user.username.toLowerCase(),
    );
    if (existing.isEmpty) {
      await repository.createUser(user);
    } else {
      await repository.updateUser(user);
    }
    if (!mounted) return;
    setState(() => currentUser = user);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      scaffoldMessengerKey: _messengerKey,
      navigatorKey: _rootNavigator,
      debugShowCheckedModeBanner: false,
      title: 'Cyclo - Recycle Points Tracker',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: primaryGreen),
        scaffoldBackgroundColor: backgroundColor,
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.white,
          foregroundColor: primaryGreen,
          elevation: 0,
        ),
      ),
      home: _restoringSession || _switching
          ? Scaffold(
              body: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(),
                    const SizedBox(height: 16),
                    Text(_restoringSession ? 'Verifying session...' : 'Signing out...'),
                  ],
                ),
              ),
            )
          : _signOutFailed
              ? Scaffold(
                  body: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('Sign-out failed. Your dashboard is locked. Retry before refreshing or leaving this shared device.', textAlign: TextAlign.center),
                          const SizedBox(height: 16),
                          FilledButton(
                            onPressed: () => _switchMode(_showAdminLogin),
                            child: const Text('Retry sign out'),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
          : widget.integrationSessionFactory != null && (_adminUid != null || currentUser?.uid != null)
          ? IntegrationSessionGate(
              key: ValueKey('E1:${_adminUid ?? currentUser!.uid}:${_adminUid != null}'),
              uid: _adminUid ?? currentUser!.uid!,
              adminScope: _adminUid != null,
              factory: widget.integrationSessionFactory!,
              onLogout: _logout,
              dashboardBuilder: (repo) => repo.adminScope
                  ? AdminDashboardScreen(repository: repo, adminName: _adminName ?? 'Administrator', onFirebaseLogout: _logout)
                  : MainNavigation(repository: repo, user: currentUser!, onLogout: _logout,
                      onSecureAdminPortal: () => _switchMode(true)),
            )
          : _adminName != null
          ? AdminDashboardScreen(
              repository: repository,
              adminName: _adminName!,
              readOnlyPreview: true,
              onFirebaseLogout: _logout,
            )
          : _showAdminLogin && widget.identityService != null
              ? AdminLoginScreen(
                  repository: repository,
                  identityService: widget.identityService,
                  onAdminAuthenticated: _handleAdminAuthenticated,
                  onBackToUser: () => _switchMode(false),
                )
              : currentUser == null
                  ? CycloAuthScreen(
                      accounts: accounts,
                      repository: repository,
                      onAuthenticated: _handleAuthenticated,
                      identityService: widget.identityService,
                      onAdminLogin: widget.identityService == null ? null : () => _switchMode(true),
                    )
                  : MainNavigation(
                      repository: repository,
                      user: currentUser!,
                      onLogout: _logout,
                      firebaseIdentityOnly: widget.identityService != null,
                      onSecureAdminPortal: widget.identityService == null ? null : () => _switchMode(true),
                    ),
    );
  }
}

class CycloAuthScreen extends StatefulWidget {
  final Map<String, CycloUser> accounts;
  final CycloRepository repository;
  final Future<void> Function(CycloUser) onAuthenticated;
  final FirebaseIdentityService? identityService;
  final VoidCallback? onAdminLogin;

  const CycloAuthScreen({
    super.key,
    required this.accounts,
    required this.repository,
    required this.onAuthenticated,
    this.identityService,
    this.onAdminLogin,
  });

  @override
  State<CycloAuthScreen> createState() => _CycloAuthScreenState();
}

class _CycloAuthScreenState extends State<CycloAuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _usernameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool isRegister = false;
  bool hidePassword = true;
  bool hideConfirmPassword = true;
  bool _isSubmitting = false;

  @override
  void dispose() {
    _nameController.dispose();
    _usernameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<CycloIdentity?> _completeMissingProfile(FirebaseIdentityService service) async {
    if (!mounted) return null;
    String name = '';
    String username = '';
    final key = GlobalKey<FormState>();
    final result = await showDialog<List<String>>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Complete your profile'),
        content: Form(
          key: key,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Your login exists, but your profile has not been saved.'),
                TextFormField(
                  decoration: const InputDecoration(labelText: 'Full name'),
                  onChanged: (value) => name = value,
                  validator: (value) => value == null || value.trim().isEmpty ||
                      value.trim().length > 100 ? 'Enter a name (1–100 characters).' : null,
                ),
                TextFormField(
                  decoration: const InputDecoration(labelText: 'Username'),
                  onChanged: (value) => username = value,
                  validator: (value) {
                    try {
                      FirebaseIdentityService.validateProfile('Name', value ?? '');
                      return null;
                    } on ArgumentError {
                      return 'Use 3–30 letters, digits, underscores or hyphens.';
                    }
                  },
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (key.currentState?.validate() == true) {
                Navigator.pop(dialogContext, [name, username]);
              }
            },
            child: const Text('Save profile'),
          ),
        ],
      ),
    );
    if (result == null) return null;
    return service.completeProfile(fullName: result[0], username: result[1]);
  }

  Future<void> _submitFirebase(FirebaseIdentityService service) async {
    final registering = isRegister;
    final identifier = _usernameController.text.trim();
    final email = _emailController.text.trim().toLowerCase();
    final name = _nameController.text.trim();
    final password = _passwordController.text;
    bool authenticated = false;
    try {
      CycloIdentity? profile;
      if (registering) {
        FirebaseIdentityService.validateProfile(name, identifier);
        await service.registerCredentials(email, password);
        authenticated = true;
        profile = await service.completeProfile(fullName: name, username: identifier);
      } else {
        await service.signIn(identifier, password);
        authenticated = true;
        if (await service.activeAdminDisplayName() != null) {
          await service.signOut();
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Use Admin Portal to sign in with an administrator account.')),
            );
          }
          return;
        }
        profile = await service.loadProfile();
        profile ??= await _completeMissingProfile(service);
      }
      if (profile == null || !mounted) {
        await service.signOut();
        return;
      }
      // Only identity attributes are mapped to the old UI model.
      await widget.onAuthenticated(CycloUser(
        uid: profile.uid,
        fullName: profile.fullName,
        username: profile.username,
        email: profile.email,
        password: '',
      ));
    } catch (error) {
      if (authenticated) {
        try { await service.signOut(); } catch (_) { /* fail closed in UI */ }
      }
      String message = 'Unable to complete authentication. Please retry.';
      if (error is FirebaseAuthException) {
        message = switch (error.code) {
          'email-already-in-use' => 'Email already registered. Sign in to complete any missing profile.',
          'invalid-email' => 'Enter a valid email address.',
          'weak-password' => 'Choose a stronger password.',
          'invalid-credential' || 'wrong-password' || 'user-not-found' => 'Incorrect email or password.',
          'too-many-requests' => 'Too many attempts. Try again later.',
          _ => message,
        };
      } else if (error is ArgumentError) {
        message = 'Check your full name and username (3–30 valid characters).';
      } else if (authenticated) {
        message = 'Profile could not be loaded or saved. Sign in again and choose another username if needed.';
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      }
    } finally {
      if (mounted) {
        _passwordController.clear();
        _confirmPasswordController.clear();
      }
    }
  }

  Future<void> submit() async {
    if (_isSubmitting || _formKey.currentState?.validate() != true) return;

    setState(() => _isSubmitting = true);
    try {
      final service = widget.identityService;
      if (service != null) {
        await _submitFirebase(service);
        return;
      }
      final username = _usernameController.text.trim();
      final email = _emailController.text.trim().toLowerCase();
      final password = _passwordController.text;

      if (isRegister) {
        final usernameExists = widget.repository.users.any(
              (user) => user.username.toLowerCase() == username.toLowerCase(),
            ) ||
            widget.accounts.keys.any(
              (key) => key.toLowerCase() == username.toLowerCase(),
            );
        final emailExists = widget.repository.users.any(
              (user) => user.email.toLowerCase() == email,
            ) ||
            widget.accounts.values.any(
              (user) => user.email.toLowerCase() == email,
            );

        if (usernameExists || emailExists) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Username or email is already registered.'),
              ),
            );
          }
          return;
        }

        final user = CycloUser(
          fullName: _nameController.text.trim(),
          username: username,
          email: email,
          password: password,
        );
        await widget.onAuthenticated(user);
        widget.accounts[username] = user;
        return;
      }

      CycloUser? matchedUser;
      final candidates = [
        ...widget.repository.users,
        ...widget.accounts.values,
      ];
      for (final user in candidates) {
        final identifier = username.toLowerCase();
        if ((user.username.toLowerCase() == identifier ||
                user.email.toLowerCase() == identifier) &&
            user.password == password) {
          matchedUser = user;
          break;
        }
      }

      if (matchedUser == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Incorrect username/email or password.'),
            ),
          );
        }
        return;
      }

      await widget.onAuthenticated(matchedUser);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Unable to complete sign in: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  InputDecoration fieldDecoration(String label, IconData icon) {
    return InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon, color: primaryGreen),
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Colors.black12),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: primaryGreen, width: 1.5),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 25, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 12),
                    Container(
                      height: 86,
                      width: 86,
                      decoration: BoxDecoration(
                        color: lightGreen,
                        borderRadius: BorderRadius.circular(26),
                      ),
                      child: const Icon(
                        Icons.recycling,
                        color: primaryGreen,
                        size: 52,
                      ),
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      'CYCLO',
                      style: TextStyle(
                        color: darkGreen,
                        fontSize: 30,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 4,
                      ),
                    ),
                    const SizedBox(height: 5),
                    const Text(
                      'Recycle more. Earn more. Live greener.',
                      style: TextStyle(color: Colors.grey, fontSize: 14),
                    ),
                    const SizedBox(height: 30),
                    Text(
                      isRegister ? 'Create your account' : 'Welcome back!',
                      style: const TextStyle(
                        fontSize: 25,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      isRegister
                          ? 'Join Cyclo and start tracking your recycling journey.'
                          : 'Log in to continue your recycling journey.',
                      style: const TextStyle(color: Colors.grey),
                    ),
                    const SizedBox(height: 23),
                    if (isRegister) ...[
                      TextFormField(
                        controller: _nameController,
                        textCapitalization: TextCapitalization.words,
                        decoration: fieldDecoration('Full name', Icons.badge_outlined),
                        validator: (value) =>
                            value == null || value.trim().isEmpty
                                ? 'Please enter your full name.'
                                : null,
                      ),
                      const SizedBox(height: 14),
                    ],
                    TextFormField(
                      controller: _usernameController,
                      decoration: fieldDecoration(
                        isRegister ? 'Username' : widget.identityService != null ? 'Email address' : 'Username or email',
                        Icons.person_outline,
                      ),
                      validator: (value) {
                        if (value == null || value.trim().isEmpty) {
                          return 'Please enter your username or email.';
                        }
                        if (widget.identityService != null && !isRegister &&
                            !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value.trim())) {
                          return 'Please enter a valid email address.';
                        }
                        if (isRegister && value.trim().contains(' ')) {
                          return 'Username cannot contain spaces.';
                        }
                        return null;
                      },
                    ),
                    if (isRegister) ...[
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _emailController,
                        keyboardType: TextInputType.emailAddress,
                        decoration: fieldDecoration('Email address', Icons.email_outlined),
                        validator: (value) {
                          final email = value?.trim() ?? '';
                          if (email.isEmpty) return 'Please enter your email.';
                          if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                              .hasMatch(email)) {
                            return 'Please enter a valid email address.';
                          }
                          return null;
                        },
                      ),
                    ],
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _passwordController,
                      obscureText: hidePassword,
                      decoration: fieldDecoration('Password', Icons.lock_outline).copyWith(
                        suffixIcon: IconButton(
                          onPressed: () =>
                              setState(() => hidePassword = !hidePassword),
                          icon: Icon(
                            hidePassword ? Icons.visibility_off : Icons.visibility,
                          ),
                        ),
                      ),
                      validator: (value) {
                        if (value == null || value.isEmpty) {
                          return 'Please enter your password.';
                        }
                        if (isRegister && value.length < 6) {
                          return 'Password must be at least 6 characters.';
                        }
                        return null;
                      },
                    ),
                    if (isRegister) ...[
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _confirmPasswordController,
                        obscureText: hideConfirmPassword,
                        decoration: fieldDecoration(
                          'Confirm password',
                          Icons.lock_reset_outlined,
                        ).copyWith(
                          suffixIcon: IconButton(
                            onPressed: () => setState(
                              () => hideConfirmPassword = !hideConfirmPassword,
                            ),
                            icon: Icon(
                              hideConfirmPassword
                                  ? Icons.visibility_off
                                  : Icons.visibility,
                            ),
                          ),
                        ),
                        validator: (value) {
                          if (value == null || value.isEmpty) {
                            return 'Please confirm your password.';
                          }
                          if (value != _passwordController.text) {
                            return 'Passwords do not match.';
                          }
                          return null;
                        },
                      ),
                    ],
                    const SizedBox(height: 22),
                    SizedBox(
                      height: 53,
                      child: ElevatedButton(
                        onPressed: _isSubmitting ? null : submit,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: primaryGreen,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: _isSubmitting
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : Text(
                          isRegister ? 'Create Account' : 'Login',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 15),
                    Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 2,
                      children: [
                        Text(
                          isRegister
                              ? 'Already have an account? '
                              : "Don't have an account? ",
                          style: const TextStyle(color: Colors.grey),
                        ),
                        TextButton(
                          onPressed: _isSubmitting ? null : () => setState(() {
                            isRegister = !isRegister;
                            _formKey.currentState?.reset();
                          }),
                          child: Text(
                            isRegister ? 'Login' : 'Register',
                            style: const TextStyle(
                              color: primaryGreen,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (widget.onAdminLogin != null && !isRegister)
                      TextButton.icon(
                        onPressed: _isSubmitting ? null : widget.onAdminLogin,
                        icon: const Icon(Icons.admin_panel_settings_outlined),
                        label: const Text('Admin Portal'),
                      ),
                    const SizedBox(height: 12),
                    Text(
                      widget.identityService != null
                          ? 'Firebase identity enabled. Sign in with email. Use a unique test password; recycling data integration is pending.'
                          : 'Student prototype: account details are kept temporarily in app memory. Do not use a real or reused password. Secure database authentication will be added during system integration.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.grey, fontSize: 11),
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

class MainNavigation extends StatefulWidget {
  final CycloRepository repository;
  final CycloUser user;
  final VoidCallback onLogout;
  final bool firebaseIdentityOnly;
  final VoidCallback? onSecureAdminPortal;

  const MainNavigation({
    super.key,
    required this.repository,
    required this.user,
    required this.onLogout,
    this.firebaseIdentityOnly = false,
    this.onSecureAdminPortal,
  });

  @override
  State<MainNavigation> createState() => _MainNavigationState();
}

class _MainNavigationState extends State<MainNavigation> {
  int selectedIndex = 0;
  String selectedCollectionPoint = 'Tzu Chi Recycling Centre - Sungai Chua';
  final List<RedemptionRecord> redemptions = [];

  @override
  void initState() {
    super.initState();
    widget.repository.addListener(_repositoryChanged);
    _syncSelectedCentre();
  }

  @override
  void didUpdateWidget(covariant MainNavigation oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository) {
      oldWidget.repository.removeListener(_repositoryChanged);
      widget.repository.addListener(_repositoryChanged);
      _syncSelectedCentre();
    }
  }

  @override
  void dispose() {
    widget.repository.removeListener(_repositoryChanged);
    super.dispose();
  }

  void _syncSelectedCentre() {
    final centres = widget.repository.centres;
    if (!centres.any((centre) => centre.name == selectedCollectionPoint)) {
      selectedCollectionPoint = centres.isEmpty ? '' : centres.first.name;
    }
  }

  void _repositoryChanged() {
    if (!mounted) return;
    setState(_syncSelectedCentre);
  }

  FirestoreCycloRepository? get persistent => widget.repository is FirestoreCycloRepository
      ? widget.repository as FirestoreCycloRepository : null;
  String get ownerKey => persistent == null ? widget.user.username : widget.user.uid!;
  List<RecycleRecord> get records => widget.repository.recordsForUser(ownerKey);
  List<AppNotification> get userNotifications => widget.repository.notificationsForUser(ownerKey);

  final List<Voucher> vouchers = const [
    // Eco-Friendly rewards
    Voucher(
      name: 'RM5 Reusable Essentials Voucher',
      merchant: 'Eco-Shop (Demo Merchant)',
      category: 'Eco-Friendly',
      description: 'RM5 off selected reusable bags, bottles and food containers.',
      terms: 'Prototype voucher only. Suggested for selected reusable and eco-friendly products. Not valid for real purchases. Eco-Shop is shown as an illustrative merchant; no official partnership is claimed.',
      points: 200,
      icon: Icons.shopping_bag_outlined,
      color: Colors.orange,
    ),
    Voucher(
      name: 'RM8 Green Living Voucher',
      merchant: 'Eco-Shop (Demo Merchant)',
      category: 'Eco-Friendly',
      description: 'RM8 off selected green-living essentials.',
      terms: 'Prototype voucher only. Suggested for selected green-living products. Not valid for real purchases. No official merchant partnership is claimed.',
      points: 320,
      icon: Icons.eco_outlined,
      color: Colors.orange,
    ),
    Voucher(
      name: '10% Reusable Items Discount',
      merchant: 'MR.DIY (Demo Merchant)',
      category: 'Eco-Friendly',
      description: '10% off selected reusable household items.',
      terms: 'Prototype voucher only. Suggested for selected reusable household items. Not valid for real purchases. MR.DIY is shown as an illustrative merchant; no official partnership is claimed.',
      points: 300,
      icon: Icons.discount_outlined,
      color: Colors.deepPurple,
    ),
    Voucher(
      name: 'RM10 Home Essentials Voucher',
      merchant: 'MR.DIY (Demo Merchant)',
      category: 'Eco-Friendly',
      description: 'RM10 off selected household essentials.',
      terms: 'Prototype voucher only. Suggested for selected household essentials. Not valid for real purchases. No official merchant partnership is claimed.',
      points: 550,
      icon: Icons.home_outlined,
      color: Colors.deepPurple,
    ),
    Voucher(
      name: 'RM10 Green Living Voucher',
      merchant: 'Ninso (Demo Merchant)',
      category: 'Eco-Friendly',
      description: 'RM10 off selected household and reusable products.',
      terms: 'Prototype voucher only. Suggested for selected household and reusable products. Not valid for real purchases. Ninso is shown as an illustrative merchant; no official partnership is claimed.',
      points: 500,
      icon: Icons.eco_outlined,
      color: Colors.teal,
    ),
    Voucher(
      name: 'RM15 Everyday Essentials Voucher',
      merchant: 'Ninso (Demo Merchant)',
      category: 'Eco-Friendly',
      description: 'RM15 off selected everyday essentials.',
      terms: 'Prototype voucher only. Suggested for selected everyday essentials. Not valid for real purchases. No official merchant partnership is claimed.',
      points: 700,
      icon: Icons.local_mall_outlined,
      color: Colors.teal,
    ),

    // Food & Beverage rewards
    Voucher(
      name: 'RM5 Beverage Voucher',
      merchant: 'ZUS Coffee (Demo Merchant)',
      category: 'Food & Beverage',
      description: 'RM5 off one selected beverage.',
      terms: 'Prototype voucher only. Suggested for one selected beverage. Not valid at ZUS Coffee outlets or in its app. No official merchant partnership is claimed.',
      points: 350,
      icon: Icons.coffee_outlined,
      color: Colors.brown,
    ),
    Voucher(
      name: 'RM8 Coffee Treat Voucher',
      merchant: 'ZUS Coffee (Demo Merchant)',
      category: 'Food & Beverage',
      description: 'RM8 off a selected coffee order.',
      terms: 'Prototype voucher only. Not valid at ZUS Coffee outlets or in its app. No official merchant partnership is claimed.',
      points: 520,
      icon: Icons.local_cafe_outlined,
      color: Colors.brown,
    ),
    Voucher(
      name: 'RM3 Tealive Treat',
      merchant: 'Tealive (Demo Merchant)',
      category: 'Food & Beverage',
      description: 'RM3 off one selected drink.',
      terms: 'Prototype voucher only. Suggested for one selected drink. Not valid at Tealive outlets or in its app. No official merchant partnership is claimed.',
      points: 250,
      icon: Icons.local_drink_outlined,
      color: Colors.purple,
    ),
    Voucher(
      name: 'RM6 Tea Time Voucher',
      merchant: 'Tealive (Demo Merchant)',
      category: 'Food & Beverage',
      description: 'RM6 off selected drinks.',
      terms: 'Prototype voucher only. Not valid at Tealive outlets or in its app. No official merchant partnership is claimed.',
      points: 420,
      icon: Icons.emoji_food_beverage_outlined,
      color: Colors.purple,
    ),

    // Lifestyle rewards
    Voucher(
      name: 'RM5 Personal Care Voucher',
      merchant: 'Watsons (Demo Merchant)',
      category: 'Lifestyle',
      description: 'RM5 off selected personal care products.',
      terms: 'Prototype voucher only. Suggested for selected personal care products. Not valid at Watsons stores or in its app. No official merchant partnership is claimed.',
      points: 400,
      icon: Icons.spa_outlined,
      color: Colors.pink,
    ),
    Voucher(
      name: 'RM10 Wellness Essentials Voucher',
      merchant: 'Watsons (Demo Merchant)',
      category: 'Lifestyle',
      description: 'RM10 off selected wellness essentials.',
      terms: 'Prototype voucher only. Suggested for selected wellness essentials. Not valid at Watsons stores or in its app. No official merchant partnership is claimed.',
      points: 650,
      icon: Icons.favorite_border,
      color: Colors.pink,
    ),
  ];

  int get totalEarnedPoints => persistent?.wallet?.earnedPoints ?? records
      .where((record) => record.isApproved && record.pointsCredited)
      .fold(0, (sum, record) => sum + record.effectivePoints);

  int get totalPoints => persistent?.wallet?.availablePoints ??
      totalEarnedPoints - redemptions.fold(0, (sum, record) => sum + record.points);

  int get pendingCount => records.where((record) => record.isPending).length;

  int get approvedCount => records.where((record) => record.isApproved && record.pointsCredited).length;

  double get totalWeight => records
      .where((record) => record.isApproved && record.pointsCredited)
      .fold(0.0, (sum, record) => sum + record.effectiveWeight);

  Future<void> addRecord({
    required String material,
    required double weight,
    required int points,
    required Uint8List evidence,
    String? evidenceName,
  }) async {
    if (widget.firebaseIdentityOnly) {
      throw StateError('Persistent submissions will be enabled after repository integration.');
    }
    final repo = persistent;
    if (repo != null) {
      final selectedMaterial = repo.materialByName(material);
      final centres = repo.centres.where((c) => c.isActive && c.name == selectedCollectionPoint).toList();
      if (selectedMaterial == null || centres.length != 1) {
        throw StateError('Select an active material and collection point.');
      }
      await repo.createStagedSubmission(materialId: selectedMaterial.id, centreId: centres.single.id, weight: weight);
      return;
    }
    await widget.repository.createSubmission(
      userId: widget.user.username,
      userName: widget.user.fullName,
      material: material,
      weight: weight,
      estimatedPoints: points,
      collectionPoint: selectedCollectionPoint,
      evidence: evidence,
      evidenceName: evidenceName,
    );
  }

  void openAdminPortal() {
    if (widget.firebaseIdentityOnly || persistent != null) {
      final switchPortal = widget.onSecureAdminPortal;
      if (switchPortal == null) return;
      showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Switch to Admin Portal?'),
          content: const Text('Your current user session will be signed out. Sign in with your administrator account to continue.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Continue')),
          ],
        ),
      ).then((confirmed) {
        if (mounted && confirmed == true) switchPortal();
      });
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AdminLoginScreen(repository: widget.repository),
      ),
    );
  }

  void redeemVoucher(Voucher voucher) {
    if (widget.firebaseIdentityOnly || persistent != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Persistent voucher redemption is not enabled yet.')),
      );
      return;
    }
    if (totalPoints < voucher.points) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Not enough points to redeem this voucher.')),
      );
      return;
    }

    final now = DateTime.now();
    final code = 'CYC-${now.microsecondsSinceEpoch}';

    setState(() {
      redemptions.insert(
        0,
        RedemptionRecord(
          voucherName: voucher.name,
          merchant: voucher.merchant,
          points: voucher.points,
          code: code,
          date: now,
          expiryDate: now.add(const Duration(days: 30)),
        ),
      );
    });

    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Voucher Redeemed! 🎉'),
        content: Text(
          '${voucher.name}\n${voucher.merchant}\n\n'
          'Points used: ${voucher.points} pts\n'
          'Voucher code: $code\n\n'
          'Prototype voucher only. It cannot be used for a real purchase.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      HomeScreen(
        totalPoints: totalPoints,
        totalWeight: totalWeight,
        approvedCount: approvedCount,
        pendingCount: pendingCount,
        notifications: userNotifications,
        onNotificationRead: (id) => widget.repository.markNotificationRead(id),
        onRecycle: () => setState(() => selectedIndex = 1),
        onRewards: () => setState(() => selectedIndex = 3),
      ),
      RecycleScreen(
        collectionPoints: widget.repository.centres.where((c) => c.isActive).toList(),
        materialRates: widget.repository.materialRates,
        metadataOnly: persistent != null,
        selectedPoint: selectedCollectionPoint,
        onPointChanged: (value) =>
            setState(() => selectedCollectionPoint = value),
        onSubmit: addRecord,
      ),
      CollectionPointsScreen(
        points: widget.repository.centres,
        selectedPoint: selectedCollectionPoint,
        onUsePoint: (value) {
          setState(() {
            selectedCollectionPoint = value;
            selectedIndex = 1;
          });
        },
      ),
      RewardsScreen(
        points: totalPoints,
        vouchers: persistent == null ? vouchers : persistent!.vouchers.where((v) => v.isActive).map((v) => Voucher(
          name: v.name, merchant: v.merchant, category: v.category, description: v.description,
          terms: v.terms, points: v.pointsCost, icon: Icons.card_giftcard_outlined, color: primaryGreen,
        )).toList(),
        redemptions: redemptions,
        onRedeem: redeemVoucher,
      ),
      HistoryScreen(records: records, redemptions: redemptions),
      ProfileScreen(
        totalPoints: totalPoints,
        totalEarnedPoints: totalEarnedPoints,
        approvedCount: approvedCount,
        totalWeight: totalWeight,
        userName: widget.user.fullName,
        email: widget.user.email,
        onLogout: widget.onLogout,
        onAdminPortal: openAdminPortal,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 840;
        final pageStack = Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1280),
            child: IndexedStack(index: selectedIndex, children: pages),
          ),
        );

        return Scaffold(
          body: Row(
            children: [
              if (isWide)
                NavigationRail(
                  selectedIndex: selectedIndex,
                  onDestinationSelected: (index) =>
                      setState(() => selectedIndex = index),
                  labelType: constraints.maxWidth >= 1200
                      ? NavigationRailLabelType.none
                      : NavigationRailLabelType.all,
                  extended: constraints.maxWidth >= 1200,
                  indicatorColor: lightGreen,
                  destinations: const [
                    NavigationRailDestination(
                      icon: Icon(Icons.home_outlined),
                      selectedIcon: Icon(Icons.home),
                      label: Text('Home'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.recycling_outlined),
                      selectedIcon: Icon(Icons.recycling),
                      label: Text('Recycle'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.location_on_outlined),
                      selectedIcon: Icon(Icons.location_on),
                      label: Text('Locations'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.card_giftcard_outlined),
                      selectedIcon: Icon(Icons.card_giftcard),
                      label: Text('Rewards'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.history),
                      selectedIcon: Icon(Icons.history),
                      label: Text('History'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.person_outline),
                      selectedIcon: Icon(Icons.person),
                      label: Text('Profile'),
                    ),
                  ],
                ),
              Expanded(
                child: persistent != null
                    ? Column(children: [
                        const Material(color: lightGreen, child: Padding(padding: EdgeInsets.all(8),
                          child: Text('Assessment mode: recycling details saved to Firestore. Photo upload, points approval and redemption are deferred.'))),
                        Expanded(child: pageStack),
                      ])
                    : widget.firebaseIdentityOnly
                    ? Column(
                        children: [
                          const Material(
                            color: lightGreen,
                            child: Padding(
                              padding: EdgeInsets.all(10),
                              child: Text('Development preview: Firebase account active. Recycling data is not connected yet; submissions and redemptions are disabled.'),
                            ),
                          ),
                          Expanded(child: pageStack),
                        ],
                      )
                    : pageStack,
              ),
            ],
          ),
          bottomNavigationBar: isWide
              ? null
              : NavigationBar(
                  selectedIndex: selectedIndex,
                  onDestinationSelected: (index) =>
                      setState(() => selectedIndex = index),
                  indicatorColor: lightGreen,
                  destinations: const [
                    NavigationDestination(
                      icon: Icon(Icons.home_outlined),
                      selectedIcon: Icon(Icons.home),
                      label: 'Home',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.recycling_outlined),
                      selectedIcon: Icon(Icons.recycling),
                      label: 'Recycle',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.location_on_outlined),
                      selectedIcon: Icon(Icons.location_on),
                      label: 'Locations',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.card_giftcard_outlined),
                      selectedIcon: Icon(Icons.card_giftcard),
                      label: 'Rewards',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.history),
                      selectedIcon: Icon(Icons.history),
                      label: 'History',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.person_outline),
                      selectedIcon: Icon(Icons.person),
                      label: 'Profile',
                    ),
                  ],
                ),
        );
      },
    );
  }
}

class HomeScreen extends StatelessWidget {
  final int totalPoints;
  final double totalWeight;
  final int approvedCount;
  final int pendingCount;
  final List<AppNotification> notifications;
  final ValueChanged<String> onNotificationRead;
  final VoidCallback onRecycle;
  final VoidCallback onRewards;

  const HomeScreen({
    super.key,
    required this.totalPoints,
    required this.totalWeight,
    required this.approvedCount,
    required this.pendingCount,
    required this.notifications,
    required this.onNotificationRead,
    required this.onRecycle,
    required this.onRewards,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('CYCLO',
            style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 2)),
        actions: const [
          Padding(
            padding: EdgeInsets.only(right: 18),
            child: Icon(Icons.eco, size: 27),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text('Hello, Recycler! 👋',
              style: TextStyle(fontSize: 25, fontWeight: FontWeight.bold)),
          const SizedBox(height: 5),
          const Text('Small actions create a greener future.',
              style: TextStyle(color: Colors.grey)),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(23),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [primaryGreen, darkGreen],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(22),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(children: [
                  Icon(Icons.stars, color: Colors.white),
                  SizedBox(width: 8),
                  Text('AVAILABLE POINTS',
                      style: TextStyle(
                          color: Colors.white70,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1)),
                ]),
                const SizedBox(height: 12),
                Text('$totalPoints pts',
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 38,
                        fontWeight: FontWeight.bold)),
                const Text('Earn points after your recycling is verified.',
                    style: TextStyle(color: Colors.white70)),
                const SizedBox(height: 16),
                OutlinedButton(
                  onPressed: onRewards,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white),
                  ),
                  child: const Text('Explore Rewards'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          const Text('Verified Environmental Impact',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: SummaryCard(
                icon: Icons.scale_outlined,
                title: 'Approved Weight',
                value: '${totalWeight.toStringAsFixed(1)} kg',
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: SummaryCard(
                icon: Icons.verified_outlined,
                title: 'Approved Records',
                value: '$approvedCount',
              ),
            ),
          ]),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.orange.shade50,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(children: [
              const Icon(Icons.pending_actions, color: Colors.orange),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '$pendingCount submission(s) waiting for Admin verification.',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 22),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
                color: lightGreen, borderRadius: BorderRadius.circular(18)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(children: [
                  Icon(Icons.eco, color: primaryGreen),
                  SizedBox(width: 8),
                  Text('Make an Impact!',
                      style:
                          TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                ]),
                const SizedBox(height: 8),
                const Text(
                    'Bring your recyclables to a collection point, submit photo evidence and earn points after verification.'),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: onRecycle,
                    icon: const Icon(Icons.recycling),
                    label: const Text('Submit Recycling'),
                    style: ElevatedButton.styleFrom(
                        backgroundColor: primaryGreen,
                        foregroundColor: Colors.white),
                  ),
                ),
              ],
            ),
          ),
          if (notifications.isNotEmpty) ...[
            const SizedBox(height: 18),
            const Text('Notifications', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            ...notifications.take(3).map((notification) => Card(
              color: Colors.white,
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                dense: true,
                leading: Icon(notification.type == 'approved' ? Icons.verified_outlined : notification.type == 'rejected' ? Icons.info_outline : Icons.notifications_active_outlined, color: primaryGreen),
                title: Text(notification.title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                subtitle: Text(notification.message, style: const TextStyle(fontSize: 11)),
                trailing: notification.isRead ? const Icon(Icons.check, size: 17, color: Colors.grey) : const Icon(Icons.circle, size: 9, color: primaryGreen),
                onTap: () => onNotificationRead(notification.id),
              ),
            )),
          ],
          const SizedBox(height: 20),
          const Text('Eco Tip of the Day 🌱',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          const Text(
            'Clean and separate recyclable materials before sending them for recycling.',
            style: TextStyle(color: Colors.grey),
          ),
          const SizedBox(height: 10),
          const Text(
            'Environmental impact and points are calculated from approved records only.',
            style: TextStyle(color: Colors.grey, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class SummaryCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String value;

  const SummaryCard({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
          color: Colors.white, borderRadius: BorderRadius.circular(17)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: primaryGreen, size: 28),
          const SizedBox(height: 12),
          Text(value,
              style:
                  const TextStyle(fontSize: 21, fontWeight: FontWeight.bold)),
          const SizedBox(height: 5),
          Text(title,
              style: const TextStyle(fontSize: 12, color: Colors.grey)),
        ],
      ),
    );
  }
}

class RecycleScreen extends StatefulWidget {
  final List<CollectionPoint> collectionPoints;
  final Map<String, int> materialRates;
  final String selectedPoint;
  final ValueChanged<String> onPointChanged;
  final bool metadataOnly;
  final Future<void> Function({
    required String material,
    required double weight,
    required int points,
    required Uint8List evidence,
    String? evidenceName,
  }) onSubmit;

  const RecycleScreen({
    super.key,
    required this.collectionPoints,
    required this.materialRates,
    required this.selectedPoint,
    required this.onPointChanged,
    required this.onSubmit,
    this.metadataOnly = false,
  });

  @override
  State<RecycleScreen> createState() => _RecycleScreenState();
}

class _RecycleScreenState extends State<RecycleScreen> {
  String selectedMaterial = 'Plastic';
  final TextEditingController weightController = TextEditingController();
  final ImagePicker picker = ImagePicker();
  Uint8List? evidenceBytes;
  String? evidenceName;
  bool _isSubmitting = false;
  static const int _maxEvidenceBytes = 10 * 1024 * 1024;

  int get calculatedPoints {
    final weight = double.tryParse(weightController.text) ?? 0;
    return (weight * (widget.materialRates[selectedMaterial] ?? 0)).round();
  }

  @override
  void didUpdateWidget(covariant RecycleScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.materialRates.containsKey(selectedMaterial) && widget.materialRates.isNotEmpty) {
      selectedMaterial = widget.materialRates.keys.first;
    }
  }

  Future<void> chooseImage(ImageSource source) async {
    try {
      final file = await picker.pickImage(
        source: source,
        imageQuality: 75,
        maxWidth: 1400,
      );
      if (file == null) return;
      final fileSize = await file.length();
      if (fileSize > _maxEvidenceBytes) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please choose an image smaller than 10 MB.')),
        );
        return;
      }
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      setState(() {
        evidenceBytes = bytes;
        evidenceName = file.name;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Unable to select image: $e')),
      );
    }
  }

  Future<void> submitRecycle() async {
    if (_isSubmitting) return;
    final weight = double.tryParse(weightController.text);

    if (weight == null || !weight.isFinite || weight <= 0 || weight > 1000) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid weight between 0 and 1000 kg.')),
      );
      return;
    }

    if (widget.materialRates.isEmpty || !widget.materialRates.containsKey(selectedMaterial)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No recyclable material rates are available. Please contact an administrator.')),
      );
      return;
    }

    if (widget.selectedPoint.isEmpty || !widget.collectionPoints.any((point) => point.name == widget.selectedPoint)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No collection centre is available. Please contact an administrator.')),
      );
      return;
    }

    if (!widget.metadataOnly && evidenceBytes == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please upload a photo as recycling evidence.')),
      );
      return;
    }

    final points = (weight * (widget.materialRates[selectedMaterial] ?? 0)).round();

    setState(() => _isSubmitting = true);
    try {
      await widget.onSubmit(
        material: selectedMaterial,
        weight: weight,
        points: points,
        evidence: evidenceBytes ?? Uint8List(0),
        evidenceName: evidenceName,
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Unable to submit recycling: $error')),
      );
      return;
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
    if (!mounted) return;

    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Submission Received!'),
        content: Text(
          '${widget.metadataOnly ? 'Your recycling details have been saved (no photo uploaded).' : 'Your recycling evidence has been submitted.'}\n\n'
          'Collection point: ${widget.selectedPoint}\n'
          'Material: $selectedMaterial\n'
          'Weight: ${weight.toStringAsFixed(1)} kg\n'
          'Estimated points: $points pts\n\n'
          'Status: PENDING ADMIN VERIFICATION\n'
          'Points will only be credited after approval.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Done'),
          ),
        ],
      ),
    );

    weightController.clear();
    setState(() {
      evidenceBytes = null;
      evidenceName = null;
    });
  }

  @override
  void dispose() {
    weightController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Recycle Materials',
            style: TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text('Submit Your Recycling',
              style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Text(
            widget.metadataOnly ? 'Enter the material, collection point and measured weight. Photo evidence is deferred in this assessment version.' : 'Visit a collection point first. Upload a clear photo of your recyclables and the weighing scale.',
            style: TextStyle(color: Colors.grey),
          ),
          const SizedBox(height: 22),
          const Text('Collection Point',
              style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            key: ValueKey(widget.selectedPoint),
            initialValue: widget.collectionPoints.any((point) => point.name == widget.selectedPoint) ? widget.selectedPoint : null,
            isExpanded: true,
            decoration: InputDecoration(
              filled: true,
              fillColor: Colors.white,
              border:
                  OutlineInputBorder(borderRadius: BorderRadius.circular(13)),
              prefixIcon: const Icon(Icons.location_on_outlined),
            ),
            hint: Text(widget.collectionPoints.isEmpty
                ? 'No collection centres available'
                : 'Choose a collection centre'),
            items: widget.collectionPoints
                .map((p) => DropdownMenuItem(
                      value: p.name,
                      child: Text(p.name, overflow: TextOverflow.ellipsis),
                    ))
                .toList(),
            onChanged: widget.collectionPoints.isEmpty ? null : (value) {
              if (value != null) widget.onPointChanged(value);
            },
          ),
          const SizedBox(height: 20),
          const Text('Select Material',
              style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            decoration: InputDecoration(
              filled: true,
              fillColor: Colors.white,
              border:
                  OutlineInputBorder(borderRadius: BorderRadius.circular(13)),
              prefixIcon: const Icon(Icons.recycling),
            ),
            key: ValueKey(selectedMaterial),
            initialValue: widget.materialRates.containsKey(selectedMaterial) ? selectedMaterial : null,
            hint: Text(widget.materialRates.isEmpty
                ? 'No materials available'
                : 'Choose a material'),
            isExpanded: true,
            items: widget.materialRates.keys
                .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                .toList(),
            onChanged: (value) {
              if (value != null) setState(() => selectedMaterial = value);
            },
          ),
          const SizedBox(height: 20),
          const Text('Actual Weight (kg)',
              style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          TextField(
            controller: weightController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              filled: true,
              fillColor: Colors.white,
              hintText: 'Enter the weight shown on the scale',
              suffixText: 'kg',
              border:
                  OutlineInputBorder(borderRadius: BorderRadius.circular(13)),
              prefixIcon: const Icon(Icons.scale_outlined),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 20),
          if (!widget.metadataOnly) ...[
          const Text('Photo Evidence',
              style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          const Text(
            'Take a photo showing the recyclable materials. Include the scale reading where possible.',
            style: TextStyle(color: Colors.grey, fontSize: 13),
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.black12),
            ),
            child: Column(
              children: [
                if (evidenceBytes != null) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.memory(
                      evidenceBytes!,
                      height: 190,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const SizedBox(
                        height: 190,
                        child: Center(child: Text('Unable to preview this image.')),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(evidenceName ?? 'Evidence image',
                      style: const TextStyle(color: Colors.grey)),
                  TextButton.icon(
                    onPressed: () => setState(() {
                      evidenceBytes = null;
                      evidenceName = null;
                    }),
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Remove photo'),
                  ),
                ] else ...[
                  const Icon(Icons.add_a_photo_outlined,
                      size: 48, color: primaryGreen),
                  const SizedBox(height: 8),
                  const Text('No evidence photo selected',
                      style: TextStyle(color: Colors.grey)),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => chooseImage(ImageSource.camera),
                        icon: const Icon(Icons.camera_alt_outlined),
                        label: const Text('Camera'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => chooseImage(ImageSource.gallery),
                        icon: const Icon(Icons.photo_library_outlined),
                        label: const Text('Gallery'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          ],
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
                color: lightGreen, borderRadius: BorderRadius.circular(17)),
            child: Column(
              children: [
                const Text('Estimated Points',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Text('$calculatedPoints pts',
                    style: const TextStyle(
                        fontSize: 32,
                        color: primaryGreen,
                        fontWeight: FontWeight.bold)),
                Text('Illustrative rate: ${widget.materialRates[selectedMaterial] ?? 0} pts/kg'),
                const SizedBox(height: 6),
                const Text(
                  'Points are not credited until an Admin verifies your submission.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey, fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            height: 52,
            child: ElevatedButton.icon(
              onPressed: _isSubmitting ? null : submitRecycle,
              icon: _isSubmitting
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.send),
              label: Text(_isSubmitting ? 'Submitting...' : 'Submit for Verification'),
              style: ElevatedButton.styleFrom(
                  backgroundColor: primaryGreen,
                  foregroundColor: Colors.white),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            widget.metadataOnly ? 'Saved as a pending record. No points are credited without evidence and approval.' : 'Important: The uploaded photo is supporting evidence, not automatic proof of the actual weight or recycling transaction. Admin verification is still required.',
            style: TextStyle(color: Colors.grey, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class CollectionPointsScreen extends StatelessWidget {
  final List<CollectionPoint> points;
  final String selectedPoint;
  final ValueChanged<String> onUsePoint;

  const CollectionPointsScreen({
    super.key,
    required this.points,
    required this.selectedPoint,
    required this.onUsePoint,
  });

  Future<void> openMap(String url) async {
    final uri = Uri.parse(url);
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Recycling Locations',
            style: TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Container(
            padding: const EdgeInsets.all(17),
            decoration: BoxDecoration(
                color: lightGreen, borderRadius: BorderRadius.circular(16)),
            child: const Row(
              children: [
                Icon(Icons.info_outline, color: primaryGreen, size: 28),
                SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Choose a collection point, bring your sorted recyclables and check the latest opening hours before visiting.',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          if (points.isEmpty)
            const Card(
              color: Colors.white,
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Text('No recycling centres are currently available. Please check again later.', textAlign: TextAlign.center, style: TextStyle(color: Colors.grey)),
              ),
            ),
          ...points.map((point) {
            final isSelected = point.name == selectedPoint;
            return Card(
              color: Colors.white,
              margin: const EdgeInsets.only(bottom: 14),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const CircleAvatar(
                          backgroundColor: lightGreen,
                          child: Icon(Icons.recycling, color: primaryGreen),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(point.name,
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 16)),
                        ),
                        if (isSelected)
                          const Icon(Icons.check_circle, color: primaryGreen),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(point.address,
                        style: const TextStyle(color: Colors.black87)),
                    const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.access_time,
                            size: 17, color: Colors.grey),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(point.hours,
                              style: const TextStyle(
                                  color: Colors.grey, fontSize: 13)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(point.note,
                        style:
                            const TextStyle(color: Colors.grey, fontSize: 12)),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => openMap(point.mapUrl),
                            icon: const Icon(Icons.directions_outlined),
                            label: const Text('Directions'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ElevatedButton(
                            onPressed: () => onUsePoint(point.name),
                            style: ElevatedButton.styleFrom(
                                backgroundColor: primaryGreen,
                                foregroundColor: Colors.white),
                            child: const Text('Select Location'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }),
          const SizedBox(height: 8),
          const Text(
            'Location information is provided as a reference for this prototype. Cyclo has not established official partnerships with these centres. Confirm accepted materials and operating hours directly with the centre.',
            style: TextStyle(color: Colors.grey, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class RewardsScreen extends StatefulWidget {
  final int points;
  final List<Voucher> vouchers;
  final List<RedemptionRecord> redemptions;
  final ValueChanged<Voucher> onRedeem;

  const RewardsScreen({
    super.key,
    required this.points,
    required this.vouchers,
    required this.redemptions,
    required this.onRedeem,
  });

  @override
  State<RewardsScreen> createState() => _RewardsScreenState();
}

class _RewardsScreenState extends State<RewardsScreen> {
  String selectedCategory = 'All';

  final List<String> categories = const [
    'All',
    'Eco-Friendly',
    'Food & Beverage',
    'Lifestyle',
  ];

  void showVoucherDetails(BuildContext context, Voucher voucher) {
    final canRedeem = widget.points >= voucher.points;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) => Padding(
        padding: const EdgeInsets.fromLTRB(22, 24, 22, 28),
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                CircleAvatar(
                  radius: 26,
                  backgroundColor: voucher.color.withValues(alpha: 0.12),
                  child: Icon(voucher.icon, color: voucher.color),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(voucher.name,
                      style: const TextStyle(
                          fontSize: 18, fontWeight: FontWeight.bold)),
                ),
              ]),
              const SizedBox(height: 16),
              Text(voucher.merchant,
                  style: const TextStyle(
                      color: primaryGreen, fontWeight: FontWeight.bold)),
              const SizedBox(height: 5),
              Chip(
                label: Text(voucher.category),
                backgroundColor: lightGreen,
                side: BorderSide.none,
              ),
              Text(voucher.description),
              const SizedBox(height: 14),
              const Text('Terms & Conditions',
                  style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 5),
              Text(voucher.terms,
                  style: const TextStyle(color: Colors.grey, fontSize: 13)),
              const SizedBox(height: 14),
              Text('Required: ${voucher.points} pts',
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, color: primaryGreen)),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: canRedeem
                      ? () {
                          Navigator.pop(sheetContext);
                          widget.onRedeem(voucher);
                        }
                      : null,
                  style: ElevatedButton.styleFrom(
                      backgroundColor: primaryGreen,
                      foregroundColor: Colors.white),
                  child: Text(canRedeem ? 'Redeem Voucher' : 'Not Enough Points'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final nextVoucher = widget.vouchers
        .where((v) => v.points > widget.points)
        .toList()
      ..sort((a, b) => a.points.compareTo(b.points));
    final target = nextVoucher.isEmpty ? null : nextVoucher.first;
    final progress = target == null
        ? 1.0
        : (widget.points / target.points).clamp(0.0, 1.0).toDouble();
    final visibleVouchers = selectedCategory == 'All'
        ? widget.vouchers
        : widget.vouchers
            .where((voucher) => voucher.category == selectedCategory)
            .toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Rewards Centre',
            style: TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
                gradient: const LinearGradient(
                    colors: [primaryGreen, darkGreen]),
                borderRadius: BorderRadius.circular(18)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('YOUR AVAILABLE BALANCE',
                    style: TextStyle(color: Colors.white70)),
                const SizedBox(height: 8),
                Text('${widget.points} pts',
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 32,
                        fontWeight: FontWeight.bold)),
                const Text('Turn verified recycling into rewards.',
                    style: TextStyle(color: Colors.white70)),
              ],
            ),
          ),
          const SizedBox(height: 18),
          if (target != null) ...[
            Text('Next reward: ${target.name}',
                style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 7),
            LinearProgressIndicator(
              value: progress,
              minHeight: 9,
              borderRadius: BorderRadius.circular(10),
              color: primaryGreen,
              backgroundColor: lightGreen,
            ),
            const SizedBox(height: 5),
            Text(
                '${(target.points - widget.points).clamp(0, target.points)} more points to unlock',
                style: const TextStyle(color: Colors.grey, fontSize: 12)),
          ] else
            const Text('You have enough points for all available vouchers! 🎉',
                style: TextStyle(
                    color: primaryGreen, fontWeight: FontWeight.bold)),
          const SizedBox(height: 24),
          const Text('Available Vouchers',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 5),
          const Text('Choose a category and explore rewards from our demo merchants.',
              style: TextStyle(color: Colors.grey)),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: categories.map((category) {
                final isSelected = selectedCategory == category;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(category),
                    selected: isSelected,
                    selectedColor: lightGreen,
                    onSelected: (_) =>
                        setState(() => selectedCategory = category),
                    labelStyle: TextStyle(
                      color: isSelected ? darkGreen : Colors.black87,
                      fontWeight:
                          isSelected ? FontWeight.bold : FontWeight.normal,
                    ),
                    side: BorderSide(
                        color: isSelected ? primaryGreen : Colors.black12),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 12),
          Text('${visibleVouchers.length} vouchers available',
              style: const TextStyle(
                  color: Colors.grey, fontSize: 12, fontWeight: FontWeight.w600)),
          const SizedBox(height: 10),
          ...visibleVouchers.map((voucher) {
            final canRedeem = widget.points >= voucher.points;
            return Card(
              color: Colors.white,
              margin: const EdgeInsets.only(bottom: 13),
              child: Padding(
                padding: const EdgeInsets.all(15),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      CircleAvatar(
                        backgroundColor: voucher.color.withValues(alpha: 0.12),
                        child: Icon(voucher.icon, color: voucher.color),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(voucher.name,
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold)),
                            Text(voucher.merchant,
                                style: const TextStyle(
                                    color: primaryGreen, fontSize: 12)),
                          ],
                        ),
                      ),
                    ]),
                    const SizedBox(height: 10),
                    Text(voucher.description,
                        style: const TextStyle(color: Colors.grey)),
                    const SizedBox(height: 8),
                    Row(children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 5),
                        decoration: BoxDecoration(
                            color: lightGreen,
                            borderRadius: BorderRadius.circular(20)),
                        child: Text(voucher.category,
                            style: const TextStyle(
                                color: darkGreen, fontSize: 11)),
                      ),
                      const Spacer(),
                      Text('${voucher.points} pts',
                          style: const TextStyle(
                              color: primaryGreen,
                              fontWeight: FontWeight.bold,
                              fontSize: 16)),
                    ]),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => showVoucherDetails(context, voucher),
                          child: const Text('View Details'),
                        ),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: ElevatedButton(
                          onPressed: canRedeem
                              ? () => showVoucherDetails(context, voucher)
                              : null,
                          style: ElevatedButton.styleFrom(
                              backgroundColor: primaryGreen,
                              foregroundColor: Colors.white),
                          child: Text(canRedeem ? 'Redeem' : 'Need More Points'),
                        ),
                      ),
                    ]),
                  ],
                ),
              ),
            );
          }),
          const SizedBox(height: 18),
          const Text('My Vouchers',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          if (widget.redemptions.isEmpty)
            const Card(
              color: Colors.white,
              child: Padding(
                padding: EdgeInsets.all(18),
                child: Text('No vouchers redeemed yet.',
                    style: TextStyle(color: Colors.grey)),
              ),
            )
          else
            ...widget.redemptions.map((r) => Card(
                  color: Colors.white,
                  child: ListTile(
                    leading: const CircleAvatar(
                      backgroundColor: lightGreen,
                      child: Icon(Icons.confirmation_number,
                          color: primaryGreen),
                    ),
                    title: Text(r.voucherName),
                    subtitle: Text(
                      '${r.merchant}\nCode: ${r.code}\nExpires: ${r.expiryDate.day}/${r.expiryDate.month}/${r.expiryDate.year}',
                    ),
                    isThreeLine: true,
                    trailing: Text('-${r.points} pts',
                        style: const TextStyle(
                            color: Colors.red, fontWeight: FontWeight.bold)),
                  ),
                )),
          const SizedBox(height: 12),
          const Text(
            'Prototype vouchers only. Merchant names and offers are illustrative examples, not official partnerships. Voucher codes cannot be used for real purchases.',
            style: TextStyle(color: Colors.grey, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class HistoryScreen extends StatelessWidget {
  final List<RecycleRecord> records;
  final List<RedemptionRecord> redemptions;

  const HistoryScreen({
    super.key,
    required this.records,
    required this.redemptions,
  });

  void showEvidence(BuildContext context, RecycleRecord record) {
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Submitted Evidence'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: record.hasEvidence
                  ? Image.memory(record.evidence, height: 220, width: double.infinity, fit: BoxFit.cover, errorBuilder: (_, _, _) => Container(height: 150, width: double.infinity, color: lightGreen, alignment: Alignment.center, child: const Text('Unable to display photo evidence', style: TextStyle(color: darkGreen))))
                  : Container(height: 150, width: double.infinity, color: lightGreen, alignment: Alignment.center, child: const Text('No photo evidence available', style: TextStyle(color: darkGreen))),
            ),
            const SizedBox(height: 10),
            Text(record.collectionPoint,
                style: const TextStyle(fontSize: 12, color: Colors.grey)),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasActivity = records.isNotEmpty || redemptions.isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: const Text('My History',
            style: TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: !hasActivity
          ? const Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.history, size: 70, color: Colors.grey),
                  SizedBox(height: 12),
                  Text('No Activity Yet',
                      style:
                          TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
                  SizedBox(height: 6),
                  Text('Your recycling and voucher history will appear here.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey)),
                ],
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (records.isNotEmpty) ...[
                  const Text('Recycling Submissions',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 10),
                  ...records.map((record) {
                    final statusColor = record.status == 'Approved'
                        ? Colors.green
                        : record.status == 'Rejected'
                            ? Colors.red
                            : Colors.orange;
                    return Card(
                      color: Colors.white,
                      margin: const EdgeInsets.only(bottom: 10),
                      child: ListTile(
                        leading: const CircleAvatar(
                          backgroundColor: lightGreen,
                          child: Icon(Icons.recycling, color: primaryGreen),
                        ),
                        title: Text(record.effectiveMaterial),
                        subtitle: Text(
                          '${record.effectiveWeight.toStringAsFixed(1)} kg • ${record.date.day}/${record.date.month}/${record.date.year}\n'
                          '${record.collectionPoint}\nStatus: ${record.status}'
                          '${record.isRejected && (record.rejectionReason?.isNotEmpty ?? false) ? '\nReason: ${record.rejectionReason}' : ''}',
                        ),
                        isThreeLine: true,
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(record.isApproved ? '${record.effectivePoints} pts' : record.isRejected ? '0 pts' : '${record.points} est.',
                                style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: statusColor)),
                            const SizedBox(height: 4),
                            const Icon(Icons.image_outlined, size: 18),
                          ],
                        ),
                        onTap: () => showEvidence(context, record),
                      ),
                    );
                  }),
                ],
                if (redemptions.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  const Text('Voucher Redemption History',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 10),
                  ...redemptions.map((r) => Card(
                        color: Colors.white,
                        child: ListTile(
                          leading: const CircleAvatar(
                            backgroundColor: lightGreen,
                            child: Icon(Icons.confirmation_number,
                                color: primaryGreen),
                          ),
                          title: Text(r.voucherName),
                          subtitle: Text(
                              '${r.merchant}\nCode: ${r.code}\n${r.date.day}/${r.date.month}/${r.date.year}'),
                          isThreeLine: true,
                          trailing: Text('-${r.points} pts',
                              style: const TextStyle(
                                  color: Colors.red,
                                  fontWeight: FontWeight.bold)),
                        ),
                      )),
                ],
              ],
            ),
    );
  }
}

class ProfileScreen extends StatelessWidget {
  final int totalPoints;
  final int totalEarnedPoints;
  final int approvedCount;
  final double totalWeight;
  final String userName;
  final String email;
  final VoidCallback onLogout;
  final VoidCallback onAdminPortal;

  const ProfileScreen({
    super.key,
    required this.totalPoints,
    required this.totalEarnedPoints,
    required this.approvedCount,
    required this.totalWeight,
    required this.userName,
    required this.email,
    required this.onLogout,
    required this.onAdminPortal,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('My Profile',
            style: TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const SizedBox(height: 12),
          const CircleAvatar(
            radius: 46,
            backgroundColor: lightGreen,
            child: Icon(Icons.person, size: 54, color: primaryGreen),
          ),
          const SizedBox(height: 14),
          Center(
            child: Text(userName,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          ),
          Center(
            child: Text(email,
                style: const TextStyle(color: Colors.grey)),
          ),
          const SizedBox(height: 24),
          Card(
            color: Colors.white,
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.stars, color: primaryGreen),
                  title: const Text('Available Points'),
                  trailing: Text('$totalPoints pts',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.emoji_events, color: primaryGreen),
                  title: const Text('Total Points Earned'),
                  trailing: Text('$totalEarnedPoints pts',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.recycling, color: primaryGreen),
                  title: const Text('Approved Records'),
                  trailing: Text('$approvedCount',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.scale, color: primaryGreen),
                  title: const Text('Verified Recycled Weight'),
                  trailing: Text('${totalWeight.toStringAsFixed(1)} kg',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          const Card(
            color: Colors.white,
            child: Column(
              children: [
                ListTile(
                  leading: Icon(Icons.info_outline, color: primaryGreen),
                  title: Text('About Cyclo'),
                  subtitle: Text(
                      'Recycle more, earn more, and support responsible consumption.'),
                ),
                Divider(height: 1),
                ListTile(
                  leading: Icon(Icons.eco_outlined, color: primaryGreen),
                  title: Text('SDG 12'),
                  subtitle:
                      Text('Responsible Consumption and Production'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: onAdminPortal,
              icon: const Icon(Icons.admin_panel_settings_outlined),
              label: const Text('Open Admin Portal'),
              style: ElevatedButton.styleFrom(backgroundColor: primaryGreen, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () {
                showDialog(
                  context: context,
                  builder: (dialogContext) => AlertDialog(
                    title: const Text('Log out?'),
                    content: const Text('Are you sure you want to log out of Cyclo?'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dialogContext),
                        child: const Text('Cancel'),
                      ),
                      ElevatedButton(
                        onPressed: () {
                          Navigator.pop(dialogContext);
                          onLogout();
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: primaryGreen,
                          foregroundColor: Colors.white,
                        ),
                        child: const Text('Log out'),
                      ),
                    ],
                  ),
                );
              },
              icon: const Icon(Icons.logout),
              label: const Text('Log Out'),
            ),
          ),
          const SizedBox(height: 18),
          const Center(
            child: Text('CYCLO v2.0.0',
                style: TextStyle(color: Colors.grey, fontSize: 12)),
          ),
          const SizedBox(height: 10),
          const Text(
            'Prototype note: data is currently stored in app memory and resets when the app restarts. The repository layer is prepared for database integration by the system integration team.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey, fontSize: 11),
          ),
        ],
      ),
    );
  }
}
