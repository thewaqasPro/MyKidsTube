import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/app_provider.dart';
import '../utils/app_feedback.dart';
import '../utils/constants.dart';
import 'parent_dashboard_screen.dart';

class ParentAccountAuthScreen extends StatefulWidget {
  final bool openDashboardOnSuccess;

  const ParentAccountAuthScreen({
    super.key,
    this.openDashboardOnSuccess = true,
  });

  @override
  State<ParentAccountAuthScreen> createState() => _ParentAccountAuthScreenState();
}

class _ParentAccountAuthScreenState extends State<ParentAccountAuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _serverController = TextEditingController();

  bool _canResetPassword = false;
  bool _isRegistering = false;
  bool _isSubmitting = false;
  bool _showServerField = false;
  bool _obscurePassword = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    final provider = Provider.of<AppProvider>(context, listen: false);
    _serverController.text = provider.vpsUrl;
    provider.isPasswordResetAvailable().then((available) {
      if (mounted) setState(() => _canResetPassword = available);
    });
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _serverController.dispose();
    super.dispose();
  }

  Future<void> _requestPasswordReset() async {
    final email = _emailController.text.trim();
    if (!email.contains('@')) {
      setState(() => _errorMessage = 'Enter your email address above first.');
      return;
    }
    final result = await Provider.of<AppProvider>(context, listen: false).requestPasswordReset(email);
    if (!mounted) return;
    setState(() => _errorMessage = result['success'] == true ? null : result['error']?.toString());
    if (result['success'] == true) {
      AppFeedback.showSuccess(context, 'If this email has an account, a reset link is on its way.');
    }
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    final provider = Provider.of<AppProvider>(context, listen: false);
    final serverUrl = _serverController.text.trim();

    final result = _isRegistering
        ? await provider.signUpParentAccount(
            name: _nameController.text.trim(),
            email: _emailController.text.trim(),
            password: _passwordController.text,
            serverUrl: serverUrl.isNotEmpty ? serverUrl : null,
          )
        : await provider.signInParentAccount(
            email: _emailController.text.trim(),
            password: _passwordController.text,
            serverUrl: serverUrl.isNotEmpty ? serverUrl : null,
          );

    if (!mounted) return;

    if (result['success'] == true) {
      setState(() => _isSubmitting = false);
      if (widget.openDashboardOnSuccess) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => const ParentDashboardScreen(isUsingDefaultPinOverride: false),
          ),
        );
      } else {
        Navigator.of(context).pop(true);
      }
    } else {
      setState(() {
        _isSubmitting = false;
        _errorMessage = result['error']?.toString() ?? 'Authentication failed. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KidColors.bgDark,
      appBar: AppBar(
        title: Text(
          _isRegistering ? 'Create Parent Account' : 'Parent Cloud Sign In',
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
        ),
        backgroundColor: KidColors.cardDark,
        elevation: 0,
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: KidColors.cardDark,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white12),
              ),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.amberAccent.withValues(alpha: 0.14),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.family_restroom_rounded,
                          color: Colors.amberAccent,
                          size: 36,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      _isRegistering ? 'Start Your Family Library' : 'Manage Your Kids Remotely',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Sign in on your own phone to add videos, set screen time limits, and control your kids\' paired devices from anywhere.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white60, fontSize: 13, height: 1.4),
                    ),
                    const SizedBox(height: 20),

                    if (_errorMessage != null) ...[
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.redAccent.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.redAccent.withValues(alpha: 0.4)),
                        ),
                        child: Text(
                          _errorMessage!,
                          style: const TextStyle(color: Colors.redAccent, fontSize: 12.5, fontWeight: FontWeight.w600),
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],

                    if (_isRegistering) ...[
                      TextFormField(
                        controller: _nameController,
                        style: const TextStyle(color: Colors.white, fontSize: 14),
                        decoration: _inputDecoration('Parent Name', Icons.person_outline_rounded),
                        validator: (val) {
                          if (_isRegistering && (val == null || val.trim().isEmpty)) {
                            return 'Please enter your name';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                    ],

                    TextFormField(
                      controller: _emailController,
                      keyboardType: TextInputType.emailAddress,
                      style: const TextStyle(color: Colors.white, fontSize: 14),
                      decoration: _inputDecoration('Email Address', Icons.email_outlined),
                      validator: (val) {
                        if (val == null || !val.contains('@')) {
                          return 'Enter a valid email address';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),

                    TextFormField(
                      controller: _passwordController,
                      obscureText: _obscurePassword,
                      style: const TextStyle(color: Colors.white, fontSize: 14),
                      decoration: _inputDecoration('Password', Icons.lock_outline_rounded).copyWith(
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscurePassword ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                            color: Colors.white54,
                            size: 20,
                          ),
                          onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                        ),
                      ),
                      validator: (val) {
                        if (val == null || val.length < 8) {
                          return 'Password must be at least 8 characters';
                        }
                        return null;
                      },
                    ),

                    if (_canResetPassword && !_isRegistering)
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: _requestPasswordReset,
                          child: const Text('Forgot password?', style: TextStyle(color: Colors.amberAccent, fontSize: 12)),
                        ),
                      ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: () => setState(() => _showServerField = !_showServerField),
                        icon: const Icon(Icons.dns_outlined, size: 15, color: Colors.white54),
                        label: Text(
                          _showServerField ? 'Hide Server URL' : 'Custom Server URL',
                          style: const TextStyle(color: Colors.white54, fontSize: 12),
                        ),
                      ),
                    ),

                    if (_showServerField) ...[
                      TextFormField(
                        controller: _serverController,
                        style: const TextStyle(color: Colors.white, fontSize: 13),
                        decoration: _inputDecoration('Backend Server URL', Icons.cloud_outlined),
                      ),
                      const SizedBox(height: 12),
                    ],

                    const SizedBox(height: 10),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: KidColors.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: _isSubmitting ? null : _submit,
                      child: _isSubmitting
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
                            )
                          : Text(
                              _isRegistering ? 'Create Account & Continue' : 'Sign In as Parent',
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                            ),
                    ),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: _isSubmitting
                          ? null
                          : () => setState(() {
                                _isRegistering = !_isRegistering;
                                _errorMessage = null;
                              }),
                      child: Text(
                        _isRegistering
                            ? 'Already have a parent account? Sign In'
                            : 'New here? Create Parent Account',
                        style: const TextStyle(color: Colors.amberAccent, fontWeight: FontWeight.w600),
                      ),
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

  InputDecoration _inputDecoration(String label, IconData icon) {
    return InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(color: Colors.white54, fontSize: 13.5),
      prefixIcon: Icon(icon, color: Colors.white54, size: 20),
      filled: true,
      fillColor: KidColors.bgDark,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Colors.white12),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Colors.white12),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Colors.amberAccent),
      ),
    );
  }
}
