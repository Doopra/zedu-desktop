import 'dart:async';

import 'package:zedu/core/core.dart';
import 'package:zedu/features/features.dart';

class ResetPasswordView extends ConsumerStatefulWidget {
  const ResetPasswordView({super.key, required this.email});

  final String email;

  @override
  ConsumerState<ResetPasswordView> createState() => _ResetPasswordViewState();
}

class _ResetPasswordViewState extends ConsumerState<ResetPasswordView> {
  final _formKey = GlobalKey<FormState>();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  final List<TextEditingController> _tokenControllers = List.generate(
    6,
    (_) => TextEditingController(),
  );
  late final List<FocusNode> _focusNodes = List.generate(
    6,
    (index) => FocusNode(onKeyEvent: (_, event) => _onCodeKey(index, event)),
  );

  Timer? _timer;
  int _secondsLeft = 300;

  /// True while a resend request is in flight, so a second click cannot send
  /// another email.
  bool _resending = false;

  /// The digit each box held after its last change, so a paste into a filled
  /// box can leave the old digit out.
  final List<String> _boxDigits = List.filled(_codeLength, '');

  @override
  void initState() {
    super.initState();
    _startTimer();
    // Selecting a box's digit when it gets focus makes a paste or a typed
    // digit replace it instead of landing next to it.
    for (var i = 0; i < _codeLength; i++) {
      final node = _focusNodes[i];
      final controller = _tokenControllers[i];
      node.addListener(() {
        if (node.hasFocus && controller.text.isNotEmpty) {
          controller.selection = TextSelection(
            baseOffset: 0,
            extentOffset: controller.text.length,
          );
        }
      });
    }
  }

  void _startTimer() {
    if (!mounted) return;
    setState(() => _secondsLeft = 300);
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      // Pop the view mid-countdown and a later tick would still fire; without
      // this guard the callback calls setState() after dispose and crashes.
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_secondsLeft > 0) {
        setState(() => _secondsLeft--);
      } else {
        timer.cancel();
      }
    });
  }

  @override
  void dispose() {
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    for (var controller in _tokenControllers) {
      controller.dispose();
    }
    for (var node in _focusNodes) {
      node.dispose();
    }
    _timer?.cancel();
    super.dispose();
  }

  /// Backspace in an empty code box clears the previous box and moves back to
  /// it. `onChanged` does not fire for a box that is already empty, so this is
  /// the only way to keep walking back after the last digit was cleared.
  KeyEventResult _onCodeKey(int index, KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.backspace ||
        index == 0 ||
        _tokenControllers[index].text.isNotEmpty) {
      return KeyEventResult.ignored;
    }
    _tokenControllers[index - 1].clear();
    _focusNodes[index - 1].requestFocus();
    return KeyEventResult.handled;
  }

  Future<void> _onResetPasswordPressed() async {
    if (!_formKey.currentState!.validate()) return;

    final token = _tokenControllers.map((c) => c.text).join();

    if (token.length != _codeLength) {
      AppToastService.show(
        context,
        type: AppToastType.error,
        message: 'Please enter the 6-digit verification code.',
      );
      return;
    }

    final success = await ref
        .read(authNotifierProvider.notifier)
        .resetPassword(
          email: widget.email,
          token: token,
          newPassword: _newPasswordController.text,
        );

    if (success && mounted) {
      AppToastService.show(
        context,
        type: AppToastType.success,
        message: 'Password updated successfully!',
      );
      context.go(AppRouter.login);
    }
  }

  Future<void> _onResendCodePressed() async {
    if (_secondsLeft > 0 || _resending) return;
    setState(() => _resending = true);

    // Trigger forgot password again to resend code
    try {
      final success = await ref
          .read(authNotifierProvider.notifier)
          .forgotPassword(email: widget.email);
      if (success && mounted) {
        // The old code no longer works, so its digits should not stay.
        for (final controller in _tokenControllers) {
          controller.clear();
        }
        _focusNodes.first.requestFocus();
        AppToastService.show(
          context,
          type: AppToastType.success,
          message: 'New code sent to your email.',
        );
        _startTimer();
      }
    } finally {
      if (mounted) setState(() => _resending = false);
    }
  }

  static const _codeLength = 6;

  /// Keeps one digit per box. A pasted part of a code fills the boxes from
  /// [index] on, a whole code fills every box, and focus moves to the box
  /// after the last digit.
  void _onCodeChanged(int index, String value) {
    final oldDigit = _boxDigits[index];
    if (value.length <= 1) {
      _boxDigits[index] = value;
      if (value.isNotEmpty && index < _codeLength - 1) {
        _focusNodes[index + 1].requestFocus();
      } else if (value.isEmpty && index > 0) {
        _focusNodes[index - 1].requestFocus();
      }
      return;
    }

    // Two characters means a digit was typed into a filled box: keep the new
    // one (just before the cursor) and move on, as for a single digit.
    if (value.length == 2 && oldDigit.isNotEmpty) {
      final controller = _tokenControllers[index];
      final cursor = controller.selection.baseOffset;
      final typed = value[cursor >= 1 && cursor <= 2 ? cursor - 1 : 1];
      controller.value = TextEditingValue(
        text: typed,
        selection: const TextSelection.collapsed(offset: 1),
      );
      _boxDigits[index] = typed;
      if (index < _codeLength - 1) _focusNodes[index + 1].requestFocus();
      return;
    }

    // A paste into a box that already held a digit lands next to it (before
    // or after, by the cursor): leave that old digit out of the pasted code.
    var pasted = value;
    if (oldDigit.isNotEmpty) {
      final cursor = _tokenControllers[index].selection.baseOffset;
      if (cursor == value.length && value.startsWith(oldDigit)) {
        pasted = value.substring(oldDigit.length);
      } else if (value.endsWith(oldDigit)) {
        pasted = value.substring(0, value.length - oldDigit.length);
      }
    }

    // A whole code fills every box, whichever box it was pasted into.
    final start = pasted.length >= _codeLength ? 0 : index;
    final digits = pasted.split('');
    var last = start;
    for (var i = 0; i < digits.length && start + i < _codeLength; i++) {
      last = start + i;
      _tokenControllers[last].text = digits[i];
      _boxDigits[last] = digits[i];
    }
    if (last < _codeLength - 1) {
      _focusNodes[last + 1].requestFocus();
    } else {
      _focusNodes[last].requestFocus();
    }
  }

  Widget _buildOTPInput() {
    final theme = Theme.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: List.generate(6, (index) {
        return SizedBox(
          width: 56,
          height: 56,
          child: TextFormField(
            controller: _tokenControllers[index],
            focusNode: _focusNodes[index],
            textAlign: TextAlign.center,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              // More than one digit is a paste (or typing over a filled box);
              // _onCodeChanged spreads it over the boxes. One extra character
              // leaves room for a full code pasted next to a box's old digit.
              LengthLimitingTextInputFormatter(_codeLength + 1),
            ],
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w600,
            ),
            decoration: InputDecoration(
              filled: true,
              fillColor: context.colors.background,
              counterText: '',
              contentPadding: EdgeInsets.zero,
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: context.colors.divider),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: context.colors.primary, width: 2),
              ),
            ),
            onChanged: (value) => _onCodeChanged(index, value),
          ),
        );
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AuthState>(authNotifierProvider, (previous, next) {
      if (next.error != null && previous?.error != next.error) {
        AppToastService.show(
          context,
          type: AppToastType.error,
          message: next.error!,
        );
      }
    });

    final authState = ref.watch(authNotifierProvider);

    // Format the email to mask it like pl***@gmail.com
    final maskedEmail = maskEmail(widget.email);

    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        toolbarHeight: 80,
        backgroundColor: context.colors.background,
        elevation: 0,
        title: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 40),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Image.asset('assets/pngs/zedu_logo.png', width: 83, height: 31),
              Text.rich(
                TextSpan(
                  text: 'Go back to login? ',
                  style: context.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w400,
                    color: context.colors.textPrimary,
                    fontFamily: FontFamily.roboto,
                  ),
                  children: [
                    TextSpan(
                      text: 'Sign in',
                      style: context.textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w400,
                        color: context.colors.primary,
                        fontFamily: FontFamily.roboto,
                      ),
                      recognizer: TapGestureRecognizer()
                        ..onTap = () => context.go(AppRouter.login),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Center(
          child: SizedBox(
            width: 520,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                context.gapV(80),
                Text(
                  'Reset Password',
                  style: context.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                context.gapV(12),
                Text(
                  'Choose a new password for your account',
                  style: context.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: context.colors.textPrimary,
                  ),
                ),
                context.gapV(8),
                Text(
                  'We have sent a code to your email $maskedEmail',
                  style: context.textTheme.bodyMedium?.copyWith(
                    color: context.colors.textSecondary,
                  ),
                ),
                context.gapV(48),
                Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Enter verification code',
                        style: context.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      context.gapV(8),
                      _buildOTPInput(),
                      context.gapV(24),
                      AppTextField(
                        isPassword: true,
                        controller: _newPasswordController,
                        label: 'Enter new password',
                        hint: 'Password',
                        textInputAction: TextInputAction.next,
                        validator: (value) =>
                            Validators.validatePassword(context, value),
                      ),
                      context.gapV(16),
                      AppTextField(
                        isPassword: true,
                        controller: _confirmPasswordController,
                        label: 'Confirm new password',
                        hint: 'Confirm new Password',
                        textInputAction: TextInputAction.done,
                        onFieldSubmitted: (_) => _onResetPasswordPressed(),
                        validator: (value) {
                          if (value != _newPasswordController.text) {
                            return 'Passwords do not match';
                          }
                          return null;
                        },
                      ),
                      context.gapV(32),
                      AppButton(
                        label: 'Reset Password',
                        loading: authState.isLoading,
                        onPressed: _onResetPasswordPressed,
                      ),
                      context.gapV(16),
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            side: BorderSide(color: context.colors.divider),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          onPressed: () => context.go(AppRouter.login),
                          child: Text(
                            'Back to Login',
                            style: context.textTheme.titleMedium?.copyWith(
                              color: context.colors.primary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                      context.gapV(32),
                      Center(
                        child: Text.rich(
                          TextSpan(
                            text: 'Try another way? ',
                            style: context.textTheme.bodyMedium?.copyWith(
                              color: context.colors.textPrimary,
                              fontWeight: FontWeight.w400,
                            ),
                            children: [
                              TextSpan(
                                text: 'Use current password',
                                style: context.textTheme.bodyMedium?.copyWith(
                                  color: context.colors.primary,
                                  fontWeight: FontWeight.w500,
                                ),
                                recognizer: TapGestureRecognizer()
                                  ..onTap = () {
                                    context.go(
                                      AppRouter.changePassword,
                                      extra: widget.email,
                                    );
                                  },
                              ),
                            ],
                          ),
                        ),
                      ),
                      context.gapV(16),
                      Center(
                        child: Text.rich(
                          TextSpan(
                            text: 'Resend code ',
                            style: context.textTheme.bodyMedium?.copyWith(
                              color: _secondsLeft > 0
                                  ? context.colors.textPrimary
                                  : context.colors.primary,
                              fontWeight: FontWeight.w500,
                            ),
                            recognizer: TapGestureRecognizer()
                              ..onTap = _onResendCodePressed,
                            children: [
                              if (_secondsLeft > 0)
                                TextSpan(
                                  text:
                                      'after ${_secondsLeft ~/ 60}:${(_secondsLeft % 60).toString().padLeft(2, '0')} mins',
                                  style: context.textTheme.bodyMedium?.copyWith(
                                    color: context.colors.primary,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                context.gapV(48),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
