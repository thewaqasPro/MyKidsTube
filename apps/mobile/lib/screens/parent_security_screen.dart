import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/app_provider.dart';
import '../services/parent_pin_service.dart';
import 'parent_gate_dialog.dart';
import '../utils/app_feedback.dart';
import '../utils/constants.dart';
import '../widgets/dashboard_ui.dart';

import 'parent_dashboard_screen.dart';

class ParentSecurityScreen extends StatefulWidget {
  final bool isForceChange;
  final Widget? destinationOnSuccess;

  const ParentSecurityScreen({
    super.key,
    this.isForceChange = false,
    this.destinationOnSuccess,
  });

  @override
  State<ParentSecurityScreen> createState() => _ParentSecurityScreenState();
}

class _ParentSecurityScreenState extends State<ParentSecurityScreen> {
  final TextEditingController _currentPinController = TextEditingController();
  final TextEditingController _newPinController = TextEditingController();
  final TextEditingController _confirmPinController = TextEditingController();

  bool _isObscured = true;
  bool _isSaving = false;
  bool _isUsingDefaultPin = false;

  @override
  void initState() {
    super.initState();
    if (widget.isForceChange) {
      _currentPinController.text = '1234';
    }
    final provider = Provider.of<AppProvider>(context, listen: false);
    provider.isUsingDefaultPin().then((isDefault) {
      if (mounted) setState(() => _isUsingDefaultPin = isDefault);
    });
  }

  @override
  void dispose() {
    _currentPinController.dispose();
    _newPinController.dispose();
    _confirmPinController.dispose();
    super.dispose();
  }

  Future<void> _changePin() async {
    final current = _currentPinController.text.trim();
    final newPin = _newPinController.text.trim();
    final confirm = _confirmPinController.text.trim();

    if (current.isEmpty || newPin.isEmpty || confirm.isEmpty) {
      _showMessage('Please fill in all PIN fields.', isError: true);
      return;
    }

    if (newPin.length < 4 || !RegExp(r'^\d+$').hasMatch(newPin)) {
      _showMessage('New PIN must be at least 4 numeric digits.', isError: true);
      return;
    }

    if (newPin == ParentPinService.defaultPin) {
      _showMessage('1234 is the default PIN. Please choose another one.', isError: true);
      return;
    }

    if (newPin != confirm) {
      _showMessage('New PIN and confirmation do not match.', isError: true);
      return;
    }

    setState(() => _isSaving = true);
    final provider = Provider.of<AppProvider>(context, listen: false);
    final result = await provider.changeParentPin(currentPin: current, newPin: newPin);
    final locked = await provider.pinLockRemaining();
    if (!mounted) return;
    setState(() => _isSaving = false);

    if (result == PinCheck.ok) {
      _currentPinController.clear();
      _newPinController.clear();
      _confirmPinController.clear();
      setState(() => _isUsingDefaultPin = false);
      _showMessage('Parent PIN successfully updated!');
      if (widget.isForceChange) {
        await Future.delayed(const Duration(milliseconds: 300));
        if (!mounted) return;
        if (widget.destinationOnSuccess != null) {
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(builder: (_) => widget.destinationOnSuccess!),
          );
        } else {
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(builder: (_) => const ParentDashboardScreen()),
          );
        }
      }
    } else {
      _showMessage(
        result == PinCheck.locked
            ? ParentGateDialog.lockMessage(locked)
            : 'Incorrect current PIN. Please try again.',
        isError: true,
      );
    }
  }

  void _showMessage(String text, {bool isError = false}) {
    isError ? AppFeedback.showError(context, text) : AppFeedback.showSuccess(context, text);
  }

  Widget _pinField(TextEditingController controller, String label) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: TextField(
          controller: controller,
          obscureText: _isObscured,
          keyboardType: TextInputType.number,
          style: const TextStyle(color: Colors.white, fontSize: 16),
          decoration: InputDecoration(
            labelText: label,
            labelStyle: const TextStyle(color: KidColors.textMuted),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: KidColors.borderDark),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: dashAccent),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KidColors.bgDark,
      appBar: AppBar(
        title: const Text('Parent PIN'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_isUsingDefaultPin || widget.isForceChange) ...[
              const DashCard(
                child: DashRow(
                  icon: Icons.warning_amber_rounded,
                  title: 'Choose your own PIN',
                  subtitle: 'The default PIN 1234 is easy to guess.',
                  color: KidColors.sun,
                ),
              ),
              const SizedBox(height: 16),
            ],
            DashCard(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // A forced change always starts from the default PIN, which is filled in already
                    if (!widget.isForceChange) _pinField(_currentPinController, 'Current PIN'),
                    _pinField(_newPinController, 'New PIN (at least 4 digits)'),
                    _pinField(_confirmPinController, 'New PIN again'),
                    Row(
                      children: [
                        TextButton(
                          style: TextButton.styleFrom(foregroundColor: KidColors.textMuted),
                          onPressed: () => setState(() => _isObscured = !_isObscured),
                          child: Text(_isObscured ? 'Show numbers' : 'Hide numbers'),
                        ),
                        const Spacer(),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF2878D8),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          onPressed: _isSaving ? null : _changePin,
                          child: Text(_isSaving ? 'Saving…' : 'Save PIN'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                'After 5 wrong tries the PIN is locked for a while. '
                'If you forget it on a paired kid device, reset it from the parent phone.',
                style: dashHintStyle,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
