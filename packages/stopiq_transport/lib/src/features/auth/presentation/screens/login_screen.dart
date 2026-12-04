import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stopiq_transport/src/core/design/app_text_styles.dart';
import 'package:stopiq_transport/src/core/design/design_tokens.dart';
import 'package:stopiq_transport/src/core/widgets/app_button.dart';
import 'package:stopiq_transport/src/core/widgets/app_card.dart';
import 'package:stopiq_transport/src/features/auth/presentation/auth_providers.dart';

/// Screen allowing users to authenticate via email/password or phone number.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _phoneController = TextEditingController();
  final _otpController = TextEditingController();
  bool _isEmailMode = true;

  // OTP resend cooldown
  int _resendCooldown = 0;
  Timer? _resendTimer;

  @override
  void initState() {
    super.initState();
    _emailController.clear();
    _passwordController.clear();
    _phoneController.clear();
    _otpController.clear();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(loginControllerProvider.notifier).resetPhoneState();
    });
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _phoneController.dispose();
    _otpController.dispose();
    _resendTimer?.cancel();
    super.dispose();
  }

  void _startResendCooldown() {
    _resendCooldown = 30;
    _resendTimer?.cancel();
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() {
        _resendCooldown--;
        if (_resendCooldown <= 0) {
          timer.cancel();
        }
      });
    });
  }

  String _formatPhoneNumber(String phone) {
    var cleaned = phone.replaceAll(RegExp(r'[\s\-()]+'), '');
    if (cleaned.startsWith('+')) {
      return cleaned;
    }
    if (cleaned.startsWith('91') && cleaned.length == 12) {
      return '+$cleaned';
    }
    return '+91$cleaned';
  }

  void _switchToEmailMode() {
    setState(() => _isEmailMode = true);
    ref.read(loginControllerProvider.notifier).resetPhoneState();
    _otpController.clear();
  }

  void _switchToPhoneMode() {
    setState(() => _isEmailMode = false);
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;

    final controller = ref.read(loginControllerProvider.notifier);

    if (_isEmailMode) {
      controller.login(_emailController.text.trim(), _passwordController.text);
    } else {
      final verId = ref.read(verificationIdProvider);
      if (verId == null) {
        final formattedPhone = _formatPhoneNumber(_phoneController.text.trim());
        controller.sendVerificationCode(formattedPhone);
        _startResendCooldown();
      } else {
        controller.verifyOtp(_otpController.text.trim());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // Listen for authentication errors and show SnackBars reactively
    ref.listen<AsyncValue<void>>(loginControllerProvider, (previous, next) {
      if (next is AsyncError) {
        String message = next.error.toString();
        // Clean up Firebase error message if it has [bracket/code] prefixes
        if (message.contains(']')) {
          message = message.substring(message.indexOf(']') + 1).trim();
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              message,
              style: AppTextStyles.body.copyWith(color: Colors.white),
            ),
            backgroundColor: AppColors.critical,
          ),
        );
      }
    });

    final loginState = ref.watch(loginControllerProvider);
    final isLoading = loginState is AsyncLoading;
    final verificationId = ref.watch(verificationIdProvider);

    return Scaffold(
      backgroundColor: AppColors.bgPrimary,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s24),
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // App Branding
                  Center(
                    child: Column(
                      children: [
                        Image.asset(
                          'packages/stopiq_transport/assets/images/school_bus.png',
                          width: 88,
                          height: 88,
                        ),
                        const SizedBox(height: AppSpacing.s16),
                        Text(
                          'StopIQ',
                          style: AppTextStyles.h1.copyWith(letterSpacing: -1.0),
                        ),
                        const SizedBox(height: AppSpacing.s8),
                        Text(
                          'School Transport Operating System',
                          style: AppTextStyles.caption.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.s40),

                  // Login Form Card
                  AppCard(
                    padding: const EdgeInsets.all(AppSpacing.s24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Sign In', style: AppTextStyles.h2),
                        const SizedBox(height: AppSpacing.s20),

                        // Login Mode Tab Toggle
                        Row(
                          children: [
                            Expanded(
                              child: GestureDetector(
                                onTap: _switchToEmailMode,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: AppSpacing.s12,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _isEmailMode
                                        ? AppColors.emerald.withValues(
                                            alpha: 0.15,
                                          )
                                        : Colors.transparent,
                                    border: Border.all(
                                      color: _isEmailMode
                                          ? AppColors.emerald
                                          : AppColors.divider,
                                    ),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Center(
                                    child: Text(
                                      'Email',
                                      style: AppTextStyles.body.copyWith(
                                        color: _isEmailMode
                                            ? AppColors.emerald
                                            : AppColors.textSecondary,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: AppSpacing.s12),
                            Expanded(
                              child: GestureDetector(
                                onTap: _switchToPhoneMode,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: AppSpacing.s12,
                                  ),
                                  decoration: BoxDecoration(
                                    color: !_isEmailMode
                                        ? AppColors.emerald.withValues(
                                            alpha: 0.15,
                                          )
                                        : Colors.transparent,
                                    border: Border.all(
                                      color: !_isEmailMode
                                          ? AppColors.emerald
                                          : AppColors.divider,
                                    ),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Center(
                                    child: Text(
                                      'Phone',
                                      style: AppTextStyles.body.copyWith(
                                        color: !_isEmailMode
                                            ? AppColors.emerald
                                            : AppColors.textSecondary,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.s24),

                        if (_isEmailMode) ...[
                          // Email Field
                          Text(
                            'Email Address',
                            style: AppTextStyles.caption.copyWith(
                              color: AppColors.textSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.s8),
                          TextFormField(
                            controller: _emailController,
                            keyboardType: TextInputType.emailAddress,
                            textInputAction: TextInputAction.next,
                            enabled: !isLoading,
                            style: AppTextStyles.body,
                            decoration: const InputDecoration(
                              hintText: 'name@school.com',
                            ),
                            validator: (value) {
                              if (value == null || value.trim().isEmpty) {
                                return 'Email is required';
                              }
                              if (!value.contains('@')) {
                                return 'Please enter a valid email';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: AppSpacing.s20),

                          // Password Field
                          Text(
                            'Password',
                            style: AppTextStyles.caption.copyWith(
                              color: AppColors.textSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.s8),
                          TextFormField(
                            controller: _passwordController,
                            obscureText: true,
                            textInputAction: TextInputAction.done,
                            enabled: !isLoading,
                            style: AppTextStyles.body,
                            decoration: const InputDecoration(
                              hintText: '••••••••',
                            ),
                            onFieldSubmitted: (_) => _submit(),
                            validator: (value) {
                              if (value == null || value.isEmpty) {
                                return 'Password is required';
                              }
                              if (value.length < 6) {
                                return 'Password must be at least 6 characters';
                              }
                              return null;
                            },
                          ),
                        ] else ...[
                          if (verificationId == null) ...[
                            // Phone Number Field
                            Text(
                              'Phone Number',
                              style: AppTextStyles.caption.copyWith(
                                color: AppColors.textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.s8),
                            TextFormField(
                              controller: _phoneController,
                              keyboardType: TextInputType.phone,
                              textInputAction: TextInputAction.done,
                              enabled: !isLoading,
                              style: AppTextStyles.body,
                              decoration: const InputDecoration(
                                hintText: 'e.g. 8892359611',
                              ),
                              onFieldSubmitted: (_) => _submit(),
                              validator: (value) {
                                if (value == null || value.trim().isEmpty) {
                                  return 'Phone number is required';
                                }
                                return null;
                              },
                            ),
                          ] else ...[
                            // Verification Code (OTP) Field
                            Text(
                              'Verification Code',
                              style: AppTextStyles.caption.copyWith(
                                color: AppColors.textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.s4),
                            Text(
                              'Sent to ${_phoneController.text}',
                              style: AppTextStyles.caption.copyWith(
                                color: AppColors.textMuted,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.s8),
                            TextFormField(
                              controller: _otpController,
                              keyboardType: TextInputType.number,
                              textInputAction: TextInputAction.done,
                              enabled: !isLoading,
                              style: AppTextStyles.body,
                              decoration: const InputDecoration(
                                hintText: '123456',
                              ),
                              onFieldSubmitted: (_) => _submit(),
                              validator: (value) {
                                if (value == null || value.trim().isEmpty) {
                                  return 'Verification code is required';
                                }
                                if (value.trim().length < 6) {
                                  return 'Enter a 6-digit code';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: AppSpacing.s12),
                            Row(
                              children: [
                                GestureDetector(
                                  onTap: () {
                                    ref
                                        .read(loginControllerProvider.notifier)
                                        .resetPhoneState();
                                    _otpController.clear();
                                  },
                                  child: Text(
                                    'Change Number',
                                    style: AppTextStyles.caption.copyWith(
                                      color: AppColors.emerald,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.s16),
                                GestureDetector(
                                  onTap: _resendCooldown > 0
                                      ? null
                                      : () {
                                          ref
                                              .read(
                                                loginControllerProvider
                                                    .notifier,
                                              )
                                              .resetPhoneState();
                                          _otpController.clear();
                                          // Re-trigger send after a frame to let state reset
                                          WidgetsBinding.instance
                                              .addPostFrameCallback((_) {
                                                _submit();
                                              });
                                        },
                                  child: Text(
                                    _resendCooldown > 0
                                        ? 'Resend in ${_resendCooldown}s'
                                        : 'Resend Code',
                                    style: AppTextStyles.caption.copyWith(
                                      color: _resendCooldown > 0
                                          ? AppColors.textMuted
                                          : AppColors.emerald,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                        const SizedBox(height: AppSpacing.s32),

                        // Submit Button
                        AppButton(
                          label: isLoading
                              ? 'Signing In...'
                              : (_isEmailMode
                                    ? 'Sign In'
                                    : (verificationId == null
                                          ? 'Send Verification Code'
                                          : 'Verify & Sign In')),
                          onPressed: isLoading ? null : _submit,
                          isFullWidth: true,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
