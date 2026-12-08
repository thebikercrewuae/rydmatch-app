import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:sizer/sizer.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../services/social_auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../services/analytics_service.dart';
import '../../services/session_service.dart';
import '../../services/referral_service.dart';
import '../../widgets/app_icons.dart';
import '../../widgets/app_logo_widget.dart';
// BrandLogoFull is exported from app_logo_widget.dart

enum _RegistrationStep { signup, success }

class RegistrationScreen extends StatefulWidget {
  const RegistrationScreen({super.key});

  @override
  State<RegistrationScreen> createState() => _RegistrationScreenState();
}

class _RegistrationScreenState extends State<RegistrationScreen>
    with TickerProviderStateMixin {
  _RegistrationStep _step = _RegistrationStep.signup;
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmPasswordController =
      TextEditingController();
  final TextEditingController _referralCodeController = TextEditingController();
  bool _isLoading = false;
  bool _acceptedTerms = false;
  bool _acceptedPrivacy = false;
  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  String? _errorMessage;
  late AnimationController _successAnimController;
  late Animation<double> _successScaleAnim;
  bool _referralApplied = false;
  bool? _referralCodeValid; // null = not checked, true = valid, false = invalid
  bool _isValidatingCode = false;

  @override
  void initState() {
    super.initState();
    _successAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    _successScaleAnim = CurvedAnimation(
      parent: _successAnimController,
      curve: Curves.elasticOut,
    );
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _referralCodeController.dispose();
    _successAnimController.dispose();
    super.dispose();
  }

  bool get _isFormValid =>
      _emailController.text.isNotEmpty &&
      _passwordController.text.isNotEmpty &&
      _confirmPasswordController.text.isNotEmpty &&
      _acceptedTerms &&
      _acceptedPrivacy &&
      (_referralCodeController.text.trim().isEmpty ||
          _referralCodeValid == true);

  Future<void> _validateReferralCode() async {
    final code = _referralCodeController.text.trim();
    if (code.isEmpty) return;

    setState(() {
      _isValidatingCode = true;
      _referralCodeValid = null;
    });

    final isValid = await ReferralService().validateReferralCode(code);

    setState(() {
      _isValidatingCode = false;
      _referralCodeValid = isValid;
    });
  }

  void _signUp() async {
    setState(() => _errorMessage = null);

    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final confirm = _confirmPasswordController.text;

    if (!RegExp(r'^[\w.-]+@[\w.-]+\.[a-zA-Z]{2,}$').hasMatch(email)) {
      setState(() => _errorMessage = 'Please enter a valid email address.');
      return;
    }
    if (password.length < 8) {
      setState(() => _errorMessage = 'Password must be at least 8 characters.');
      return;
    }
    if (password != confirm) {
      setState(() => _errorMessage = 'Passwords do not match.');
      return;
    }

    setState(() => _isLoading = true);

    try {
      // Create real Supabase auth user
      final supabase = Supabase.instance.client;
      final authResponse = await supabase.auth.signUp(
        email: email,
        password: password,
        ).timeout(const Duration(seconds: 10));
      try {
        await supabase.auth.signInWithPassword(
          email: email,
          password: password,
        ).timeout(const Duration(seconds: 5));
      } catch (_) {}

      debugPrint('📝 SignUp user: ${authResponse.user?.id}');
      debugPrint('📝 SignUp session exists: ${authResponse.session != null}');
      debugPrint('📝 currentUser: ${supabase.auth.currentUser?.id}');

      if (authResponse.user == null) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Sign up failed. Please try again.';
        });
        return;
      }

      // If signUp didn't create a session, sign in explicitly
      if (supabase.auth.currentUser == null ||
          supabase.auth.currentSession == null) {
        debugPrint('⚠️ No session after signUp — signing in...');
        try {
          await supabase.auth.signInWithPassword(
            email: email,
            password: password,
        ).timeout(const Duration(seconds: 5));
          debugPrint('✅ Sign in success: ${supabase.auth.currentUser?.id}');
        } catch (signInError) {
          debugPrint('❌ Sign in after signup failed: $signInError');
        }
      }

      // Upsert a profile row so discovery can find this user
      final currentUser = supabase.auth.currentUser;
      debugPrint('👤 Final currentUser: ${currentUser?.id}');

      if (currentUser != null) {
        try {
          // Persist the local session flags so the user stays signed in
          // across app launches. Without this, a freshly-registered
          // pioneer would be bounced back to the login screen next launch.
          await SessionService.saveSession(staySignedIn: true).timeout(const Duration(seconds: 3));
        } catch (e) {
          debugPrint('Registration: saveSession failed: $e');
        }

        try {
          await supabase.from('user_profiles').upsert({
            'id': currentUser.id,
            'email': email,
            'full_name': email.split('@').first,
            'is_profile_complete': false,
          }, onConflict: 'id');
        } catch (_) {
          // Non-critical
        }
      }

      // Apply referral code if provided
      final referralCode = _referralCodeController.text.trim();
      bool applied = false;
      if (referralCode.isNotEmpty) {
        applied = await ReferralService().applyReferralCode(referralCode).timeout(const Duration(seconds: 5));
      }

      try { await AnalyticsService.instance.logRegistrationCompleted(
        referralCodeEntered: referralCode.isNotEmpty,
        referralApplied: applied,
); } catch (_) {}

      if (mounted) {
        setState(() {
          _isLoading = false;
          _referralApplied = applied;
          _step = _RegistrationStep.success;
        });
        _successAnimController.forward();
        await Future.delayed(const Duration(seconds: 2));
        if (mounted) {
          // Check if user joined via event QR code - show welcome screen, skip profile setup
          final prefs = await SharedPreferences.getInstance();
          if (!mounted) return;
          final hasPendingGroupToken = prefs.getString('pending_join_group_token') != null;
          if (hasPendingGroupToken) {
            Navigator.pushNamedAndRemoveUntil(context, '/event-joiner-welcome', (route) => false);
          } else {
            Navigator.pushReplacementNamed(context, '/profile-setup-screen');
          }
        }
      }
    } on AuthException catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = e.message;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'An error occurred. Please try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;

    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: Stack(
        children: [
          // Background
          SizedBox.expand(
            child: Image.network(
              'https://images.pexels.com/photos/1715193/pexels-photo-1715193.jpeg',
              fit: BoxFit.cover,
              semanticLabel:
                  'Rider on open road at sunset with dramatic sky',
              errorBuilder: (_, __, ___) =>
                  const ColoredBox(color: Color(0xFF0D1B2A)),
            ),
          ),
          // Gradient overlay
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  const Color(0xFF1B365D).withValues(alpha: 0.85),
                  const Color(0xFF0D1B2A).withValues(alpha: 0.97),
                ],
                stops: const [0.0, 0.65],
              ),
            ),
          ),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.only(
                    left: 6.w,
                    right: 6.w,
                    bottom: MediaQuery.viewInsetsOf(context).bottom + 2.h,
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        // Header with full logo
                        SizedBox(height: keyboardOpen ? 2.h : 5.h),
                        Center(
                          child: BrandLogoFull(
                            width: keyboardOpen ? 44.w : 55.w,
                          ),
                        ),
                        SizedBox(height: keyboardOpen ? 2.h : 4.h),
                        // Content card
                        Container(
                          width: double.infinity,
                          padding: EdgeInsets.all(5.w),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(20.0),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.2),
                                blurRadius: 30,
                                offset: const Offset(0, 10),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _step == _RegistrationStep.signup
                                    ? 'Join RydMatch'
                                    : 'You\'re in!',
                                style: GoogleFonts.dmSans(
                                  fontSize: 17.sp,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF1B365D),
                                ),
                              ),
                              SizedBox(height: 0.5.h),
                              Text(
                                _step == _RegistrationStep.signup
                                    ? 'Create your account to find your perfect riding partner.'
                                    : 'Account created successfully.',
                                style: GoogleFonts.dmSans(
                                  fontSize: 11.sp,
                                  color: const Color(0xFF666666),
                                ),
                              ),
                              SizedBox(height: 2.5.h),
                              _step == _RegistrationStep.signup
                                  ? _buildSignUpStep()
                                  : _buildSuccessStep(),
                            ],
                          ),
                        ),
                        SizedBox(height: 3.h),
                        // Sign in link
                        if (_step == _RegistrationStep.signup)
                          Padding(
                            padding: EdgeInsets.only(bottom: 2.h),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  'Already have an account? ',
                                  style: GoogleFonts.dmSans(
                                    fontSize: 12.sp,
                                    color: Colors.white.withValues(alpha: 0.8),
                                  ),
                                ),
                                GestureDetector(
                                  onTap: () => Navigator.pushReplacementNamed(
                                    context,
                                    '/login-screen',
                                  ),
                                  child: Text(
                                    'Sign In',
                                    style: GoogleFonts.dmSans(
                                      fontSize: 12.sp,
                                      fontWeight: FontWeight.w700,
                                      color: const Color(0xFFE85A4F),
                                      decoration: TextDecoration.underline,
                                      decorationColor: const Color(0xFFE85A4F),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (_step == _RegistrationStep.signup) ...[
                          SizedBox(height: 2.h),
          // Social login options
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () async {
                final success = await SocialAuthService().signInWithGoogle();
                if (!context.mounted) return;
                if (success) {
                  final prefs = await SharedPreferences.getInstance();
                if (!context.mounted) return;
                  final hasPendingGroupToken = prefs.getString('pending_join_group_token') != null;
                  if (hasPendingGroupToken) {
                    Navigator.pushNamedAndRemoveUntil(context, '/event-joiner-welcome', (route) => false);
                  } else {
                    Navigator.pushNamedAndRemoveUntil(context, '/main-screen', (route) => false);
                  }
                }
              },
              icon: const Icon(Icons.g_mobiledata, color: Colors.white, size: 20),
              label: Text('Continue with Google', style: GoogleFonts.dmSans(fontSize: 13.sp, fontWeight: FontWeight.w600, color: Colors.white)),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
                padding: EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
          SizedBox(height: 1.5.h),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () async {
                final success = await SocialAuthService().signInWithApple();
                if (!context.mounted) return;
                if (success) {
                  final prefs = await SharedPreferences.getInstance();
                if (!context.mounted) return;
                  final hasPendingGroupToken = prefs.getString('pending_join_group_token') != null;
                  if (hasPendingGroupToken) {
                    Navigator.pushNamedAndRemoveUntil(context, '/event-joiner-welcome', (route) => false);
                  } else {
                    Navigator.pushNamedAndRemoveUntil(context, '/main-screen', (route) => false);
                  }
                }
              },
              icon: const Icon(Icons.apple, color: Colors.white, size: 22),
              label: Text('Continue with Apple', style: GoogleFonts.dmSans(fontSize: 13.sp, fontWeight: FontWeight.w600, color: Colors.white)),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
                padding: EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
          SizedBox(height: 2.h),

                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              GestureDetector(
                                onTap: () =>
                                    Navigator.pushNamed(context, '/terms'),
                                child: Text(
                                  'Terms of Service',
                                  style: GoogleFonts.dmSans(
                                    fontSize: 10.sp,
                                    color: Colors.white.withValues(alpha: 0.45),
                                    decoration: TextDecoration.underline,
                                    decorationColor: Colors.white.withValues(
                                      alpha: 0.3,
                                    ),
                                  ),
                                ),
                              ),
                              Padding(
                                padding: EdgeInsets.symmetric(horizontal: 2.w),
                                child: Text(
                                  'Â·',
                                  style: GoogleFonts.dmSans(
                                    fontSize: 10.sp,
                                    color: Colors.white.withValues(alpha: 0.3),
                                  ),
                                ),
                              ),
                              GestureDetector(
                                onTap: () =>
                                    Navigator.pushNamed(context, '/privacy'),
                                child: Text(
                                  'Privacy Policy',
                                  style: GoogleFonts.dmSans(
                                    fontSize: 10.sp,
                                    color: Colors.white.withValues(alpha: 0.45),
                                    decoration: TextDecoration.underline,
                                    decorationColor: Colors.white.withValues(
                                      alpha: 0.3,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: 4.h),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSignUpStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Email field
        Text(
          'Email address',
          style: GoogleFonts.dmSans(
            fontSize: 13.sp,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF1B365D),
          ),
        ),
        SizedBox(height: 1.h),
        TextFormField(
          controller: _emailController,
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
          style: GoogleFonts.dmSans(
            fontSize: 13.sp,
            color: const Color(0xFF1B365D),
          ),
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            filled: true,
            fillColor: const Color(0xFFF8F9FA),
            hintText: 'you@example.com',
            hintStyle: GoogleFonts.dmSans(
              color: const Color(0xFF9E9E9E),
              fontSize: 13.sp,
            ),
            prefixIcon: Icon(AppIcons.email, color: const Color(0xFF9E9E9E)),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12.0),
            ),
            contentPadding: EdgeInsets.symmetric(
              horizontal: 3.w,
              vertical: 1.8.h,
            ),
          ),
        ),
        SizedBox(height: 2.h),
        // Password field
        Text(
          'Password',
          style: GoogleFonts.dmSans(
            fontSize: 13.sp,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF1B365D),
          ),
        ),
        SizedBox(height: 1.h),
        TextFormField(
          controller: _passwordController,
          obscureText: _obscurePassword,
          style: GoogleFonts.dmSans(
            fontSize: 13.sp,
            color: const Color(0xFF1B365D),
          ),
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            filled: true,
            fillColor: const Color(0xFFF8F9FA),
            hintText: 'Min. 8 characters',
            hintStyle: GoogleFonts.dmSans(
              color: const Color(0xFF9E9E9E),
              fontSize: 13.sp,
            ),
            prefixIcon: Icon(AppIcons.lock, color: const Color(0xFF9E9E9E)),
            suffixIcon: IconButton(
              icon: Icon(
                _obscurePassword
                    ? Icons.visibility_off_rounded
                    : Icons.visibility_rounded,
                color: const Color(0xFF9E9E9E),
              ),
              onPressed: () =>
                  setState(() => _obscurePassword = !_obscurePassword),
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12.0),
            ),
            contentPadding: EdgeInsets.symmetric(
              horizontal: 3.w,
              vertical: 1.8.h,
            ),
          ),
        ),
        SizedBox(height: 2.h),
        // Confirm password field
        Text(
          'Confirm password',
          style: GoogleFonts.dmSans(
            fontSize: 13.sp,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF1B365D),
          ),
        ),
        SizedBox(height: 1.h),
        TextFormField(
          controller: _confirmPasswordController,
          obscureText: _obscureConfirmPassword,
          style: GoogleFonts.dmSans(
            fontSize: 13.sp,
            color: const Color(0xFF1B365D),
          ),
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            filled: true,
            fillColor: const Color(0xFFF8F9FA),
            hintText: 'Re-enter your password',
            hintStyle: GoogleFonts.dmSans(
              color: const Color(0xFF9E9E9E),
              fontSize: 13.sp,
            ),
            prefixIcon: Icon(AppIcons.lock, color: const Color(0xFF9E9E9E)),
            suffixIcon: IconButton(
              icon: Icon(
                _obscureConfirmPassword
                    ? Icons.visibility_off_rounded
                    : Icons.visibility_rounded,
                color: const Color(0xFF9E9E9E),
              ),
              onPressed: () => setState(
                () => _obscureConfirmPassword = !_obscureConfirmPassword,
              ),
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12.0),
            ),
            contentPadding: EdgeInsets.symmetric(
              horizontal: 3.w,
              vertical: 1.8.h,
            ),
          ),
        ),
        SizedBox(height: 2.h),
        // Referral code field
        Text(
          'Referral code (optional)',
          style: GoogleFonts.dmSans(
            fontSize: 13.sp,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF1B365D),
          ),
        ),
        SizedBox(height: 1.h),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextFormField(
                controller: _referralCodeController,
                textCapitalization: TextCapitalization.characters,
                style: GoogleFonts.dmSans(
                  fontSize: 13.sp,
                  letterSpacing: 1.5,
                  color: const Color(0xFF1B365D),
                ),
                onChanged: (val) {
                  setState(() => _referralCodeValid = null);
                },
                decoration: InputDecoration(
                  filled: true,
                  fillColor: const Color(0xFFF8F9FA),
                  hintText: 'Enter a friend\'s code',
                  hintStyle: GoogleFonts.dmSans(
                    color: const Color(0xFF9E9E9E),
                    fontSize: 13.sp,
                  ),
                  prefixIcon: Icon(
                    Icons.card_giftcard_rounded,
                    color: _referralCodeValid == true
                        ? const Color(0xFF2D5A27)
                        : _referralCodeValid == false
                        ? const Color(0xFFE85A4F)
                        : const Color(0xFF9E9E9E),
                  ),
                  suffixIcon: _referralCodeValid == true
                      ? const Icon(
                          Icons.check_circle_rounded,
                          color: Color(0xFF2D5A27),
                        )
                      : _referralCodeValid == false
                      ? const Icon(
                          Icons.cancel_rounded,
                          color: Color(0xFFE85A4F),
                        )
                      : null,
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12.0),
                    borderSide: BorderSide(
                      color: _referralCodeValid == true
                          ? const Color(0xFF2D5A27)
                          : _referralCodeValid == false
                          ? const Color(0xFFE85A4F)
                          : const Color(0xFFBDBDBD),
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12.0),
                    borderSide: BorderSide(
                      color: _referralCodeValid == true
                          ? const Color(0xFF2D5A27)
                          : _referralCodeValid == false
                          ? const Color(0xFFE85A4F)
                          : const Color(0xFF1B365D),
                      width: 2,
                    ),
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12.0),
                  ),
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 3.w,
                    vertical: 1.8.h,
                  ),
                  helperText: _referralCodeValid == true
                      ? '✓ Valid code! You and your friend each get 7 free Premium days.'
                      : _referralCodeValid == false
                      ? 'Invalid code. Please check and try again.'
                      : 'Both you and your friend earn 7 premium trial days!',
                  helperMaxLines: 3,
                  helperStyle: GoogleFonts.dmSans(
                    fontSize: 10.sp,
                    color: _referralCodeValid == true
                        ? const Color(0xFF2D5A27)
                        : _referralCodeValid == false
                        ? const Color(0xFFE85A4F)
                        : const Color(0xFF2D5A27),
                  ),
                ),
              ),
            ),
            SizedBox(width: 2.w),
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: SizedBox(
                height: 56,
                child: ElevatedButton(
                  onPressed:
                      (_referralCodeController.text.trim().isNotEmpty &&
                          !_isValidatingCode)
                      ? _validateReferralCode
                      : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1B365D),
                    disabledBackgroundColor: const Color(
                      0xFF1B365D,
                    ).withValues(alpha: 0.3),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12.0),
                    ),
                    elevation: 0,
                    padding: EdgeInsets.symmetric(horizontal: 3.w),
                  ),
                  child: _isValidatingCode
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        )
                      : Text(
                          'Check',
                          style: GoogleFonts.dmSans(
                            fontSize: 12.sp,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: 2.h),
        // Error message
        if (_errorMessage != null)
          Padding(
            padding: EdgeInsets.only(bottom: 1.5.h),
            child: Container(
              padding: EdgeInsets.all(3.w),
              decoration: BoxDecoration(
                color: const Color(0xFFFFEDEC),
                borderRadius: BorderRadius.circular(10.0),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.error_outline,
                    color: Color(0xFFE85A4F),
                    size: 18,
                  ),
                  SizedBox(width: 2.w),
                  Expanded(
                    child: Text(
                      _errorMessage!,
                      style: GoogleFonts.dmSans(
                        fontSize: 11.sp,
                        color: const Color(0xFFE85A4F),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        // Terms of Service checkbox
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 24,
              height: 24,
              child: Checkbox(
                value: _acceptedTerms,
                activeColor: const Color(0xFFE85A4F),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(4.0),
                ),
                onChanged: (v) => setState(() => _acceptedTerms = v ?? false),
              ),
            ),
            SizedBox(width: 2.w),
            Expanded(
              child: RichText(
                text: TextSpan(
                  style: GoogleFonts.dmSans(
                    fontSize: 11.sp,
                    color: const Color(0xFF666666),
                  ),
                  children: [
                    const TextSpan(text: 'I agree to the '),
                    TextSpan(
                      text: 'Terms of Service',
                      style: GoogleFonts.dmSans(
                        fontSize: 11.sp,
                        color: const Color(0xFFE85A4F),
                        fontWeight: FontWeight.w700,
                        decoration: TextDecoration.underline,
                        decorationColor: const Color(0xFFE85A4F),
                      ),
                      recognizer: TapGestureRecognizer()
                        ..onTap = () => Navigator.pushNamed(context, '/terms'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: 1.h),
        // Privacy Policy checkbox
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 24,
              height: 24,
              child: Checkbox(
                value: _acceptedPrivacy,
                activeColor: const Color(0xFFE85A4F),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(4.0),
                ),
                onChanged: (v) => setState(() => _acceptedPrivacy = v ?? false),
              ),
            ),
            SizedBox(width: 2.w),
            Expanded(
              child: RichText(
                text: TextSpan(
                  style: GoogleFonts.dmSans(
                    fontSize: 11.sp,
                    color: const Color(0xFF666666),
                  ),
                  children: [
                    const TextSpan(text: 'I acknowledge the '),
                    TextSpan(
                      text: 'Privacy Policy',
                      style: GoogleFonts.dmSans(
                        fontSize: 11.sp,
                        color: const Color(0xFFE85A4F),
                        fontWeight: FontWeight.w700,
                        decoration: TextDecoration.underline,
                        decorationColor: const Color(0xFFE85A4F),
                      ),
                      recognizer: TapGestureRecognizer()
                        ..onTap = () =>
                            Navigator.pushNamed(context, '/privacy'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: 3.h),
        SizedBox(
          width: double.infinity,
          height: 6.5.h,
          child: ElevatedButton(
            onPressed: (_isFormValid && !_isLoading) ? _signUp : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFE85A4F),
              disabledBackgroundColor: const Color(
                0xFFE85A4F,
              ).withValues(alpha: 0.4),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12.0),
              ),
              elevation: 0,
            ),
            child: _isLoading
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      color: Colors.white,
                      strokeWidth: 2.5,
                    ),
                  )
                : Text(
                    'Create Account',
                    style: GoogleFonts.dmSans(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildSuccessStep() {
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 4.h),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            ScaleTransition(
              scale: _successScaleAnim,
              child: Container(
                width: 22.w,
                height: 22.w,
                decoration: BoxDecoration(
                  color: const Color(0xFF2D5A27).withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  AppIcons.check,
                  color: Color(0xFF2D5A27),
                  size: 56,
                ),
              ),
            ),
            SizedBox(height: 3.h),
            Text(
              'Account Created!',
              style: GoogleFonts.dmSans(
                fontSize: 18.sp,
                fontWeight: FontWeight.w800,
                color: const Color(0xFF1B365D),
              ),
            ),
            SizedBox(height: 1.h),
            if (_referralApplied) ...[
              Container(
                margin: EdgeInsets.symmetric(horizontal: 4.w),
                padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.5.h),
                decoration: BoxDecoration(
                  color: const Color(0xFF2D5A27).withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12.0),
                  border: Border.all(
                    color: const Color(0xFF2D5A27).withValues(alpha: 0.3),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.card_giftcard_rounded,
                      color: Color(0xFF2D5A27),
                      size: 20,
                    ),
                    SizedBox(width: 2.w),
                    Flexible(
                      child: Text(
                        '🎉 7-day Premium trial activated for you and your friend!',
                        style: GoogleFonts.dmSans(
                          fontSize: 11.sp,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF2D5A27),
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: 1.5.h),
            ],
            Text(
              'Setting up your profile...',
              style: GoogleFonts.dmSans(
                fontSize: 12.sp,
                color: const Color(0xFF666666),
              ),
            ),
            SizedBox(height: 3.h),
            const CircularProgressIndicator(
              color: Color(0xFFE85A4F),
              strokeWidth: 3,
            ),
          ],
        ),
      ),
    );
  }
}
