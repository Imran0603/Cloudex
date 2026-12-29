import 'dart:async';
import 'dart:math';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../services/account_service.dart';
import '../services/cloud_state.dart';
import '../studio/studio_web_bridge_stub.dart'
    if (dart.library.js_interop) '../studio/studio_web_bridge_web.dart';

enum _AuthStep {
  welcome,
  emailSignIn,
  phoneSignIn,
  createAccount,
  verifyCode,
}

enum _VerifyKind {
  email,
  phone,
}

/// First-Time Setup & Authentication Screen for CloudeX.
/// Matches the iOS Liquid Glass OLED Dark & Light Mode design with:
/// - Welcome Landing (Email, Phone Number, Google, Guest, Create New Account)
/// - Create New Account (Email | Phone Number segmented toggle)
/// - 6-Digit OTP Verification (Email & Phone) with countdown timer
class CloudeXAuthScreen extends StatefulWidget {
  /// 0 = Welcome/Landing (or Sign In when opened modally), 1 = Create Account, 2 = Phone OTP
  final int initialTab;
  final bool isFirstTimeSetup;

  const CloudeXAuthScreen({
    super.key,
    this.initialTab = 0,
    this.isFirstTimeSetup = false,
  });

  static Future<bool?> show(
    BuildContext context, {
    int initialTab = 0,
    bool isFirstTimeSetup = false,
  }) {
    return Navigator.of(context).push<bool>(
      CupertinoPageRoute(
        fullscreenDialog: true,
        builder: (_) => CloudeXAuthScreen(
          initialTab: initialTab,
          isFirstTimeSetup: isFirstTimeSetup,
        ),
      ),
    );
  }

  @override
  State<CloudeXAuthScreen> createState() => _CloudeXAuthScreenState();
}

class _CloudeXAuthScreenState extends State<CloudeXAuthScreen> {
  late _AuthStep _step;
  bool _createWithPhone = false;
  bool _phoneWithPassword = false;
  _VerifyKind _verifyKind = _VerifyKind.email;

  final _nameCtrl = TextEditingController();
  final _courseCodeCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmPasswordCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController(text: '+60');
  int _studyYear = 1;
  int _studySemester = 1;
  int _uniStartYear = DateTime.now().year;
  int _studyDurationYears = 4;
  int _uniEndYear = DateTime.now().year + 4;

  late final List<TextEditingController> _otpCtrls;
  late final List<FocusNode> _otpFocusNodes;

  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  bool _isLoading = false;
  String? _errorMessage;
  String? _infoMessage;
  String? _expectedLocalEmailCode;

  Timer? _resendTimer;
  int _resendSeconds = 58;

  @override
  void initState() {
    super.initState();
    _otpCtrls = List.generate(6, (_) => TextEditingController());
    _otpFocusNodes = List.generate(6, (_) => FocusNode());

    if (widget.isFirstTimeSetup) {
      _step = _AuthStep.welcome;
    } else if (widget.initialTab == 1) {
      _step = _AuthStep.createAccount;
    } else if (widget.initialTab == 2) {
      _step = _AuthStep.phoneSignIn;
    } else {
      _step = _AuthStep.welcome;
    }
  }

  @override
  void dispose() {
    _resendTimer?.cancel();
    _nameCtrl.dispose();
    _courseCodeCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmPasswordCtrl.dispose();
    _phoneCtrl.dispose();
    for (final c in _otpCtrls) {
      c.dispose();
    }
    for (final f in _otpFocusNodes) {
      f.dispose();
    }
    super.dispose();
  }

  void _goToStep(_AuthStep next) {
    setState(() {
      _step = next;
      _errorMessage = null;
      _infoMessage = null;
    });
  }

  void _startResendCountdown() {
    _resendTimer?.cancel();
    setState(() => _resendSeconds = 58);
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_resendSeconds <= 1) {
        timer.cancel();
        setState(() => _resendSeconds = 0);
      } else {
        setState(() => _resendSeconds--);
      }
    });
  }

  void _clearOtpBoxes() {
    for (final c in _otpCtrls) {
      c.clear();
    }
  }

  String get _currentOtp => _otpCtrls.map((c) => c.text.trim()).join();

  void _finishAuthSuccess() {
    if (!mounted) return;
    setState(() => _isLoading = false);
    if (!widget.isFirstTimeSetup && Navigator.of(context).canPop()) {
      Navigator.of(context).pop(true);
    }
    // When isFirstTimeSetup is true, AccountService.notifyListeners() updates
    // BytexCloudApp which automatically transitions to RootNavigationContainer.
  }

  Future<void> _handleEmailSignIn(
    AccountService accountService,
    CloudState cloudState,
  ) async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _infoMessage = null;
    });

    final err = await accountService.signInWithEmail(
      email: _emailCtrl.text,
      password: _passwordCtrl.text,
    );
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _isLoading = false;
        _errorMessage = err;
      });
      return;
    }

    await cloudState.reloadCredentialsFromStorage();
    if (cloudState.isConnected) {
      await accountService.restoreAccountMetadataFromCloud(
        repoId: cloudState.repoId,
        hfToken: cloudState.hfToken,
      );
      await cloudState.reloadCredentialsFromStorage(syncRemote: false);
    }
    _finishAuthSuccess();
  }

  Future<void> _handlePhonePasswordSignIn(
    AccountService accountService,
    CloudState cloudState,
  ) async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _infoMessage = null;
    });

    final err = await accountService.signInWithPhoneAndPassword(
      phoneNumber: _phoneCtrl.text,
      password: _passwordCtrl.text,
    );
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _isLoading = false;
        _errorMessage = err;
      });
      return;
    }

    await cloudState.reloadCredentialsFromStorage();
    if (cloudState.isConnected) {
      await accountService.restoreAccountMetadataFromCloud(
        repoId: cloudState.repoId,
        hfToken: cloudState.hfToken,
      );
      await cloudState.reloadCredentialsFromStorage(syncRemote: false);
    }
    _finishAuthSuccess();
  }

  Future<void> _handleCreateAccount(
    AccountService accountService,
    CloudState cloudState,
  ) async {
    final fullName = _nameCtrl.text.trim();
    final courseCode = _courseCodeCtrl.text.trim().toUpperCase();

    if (fullName.isEmpty) {
      setState(() => _errorMessage = 'Please enter your full name.');
      return;
    }
    if (courseCode.isEmpty) {
      setState(
          () => _errorMessage = 'Please enter your course code (e.g. UR6523006).');
      return;
    }

    if (_createWithPhone) {
      await _handleSendPhoneOtp(accountService);
      return;
    }

    final email = _emailCtrl.text.trim();
    final password = _passwordCtrl.text;
    final confirm = _confirmPasswordCtrl.text;

    if (!email.contains('@') || !email.contains('.')) {
      setState(() => _errorMessage = 'Please enter a valid email address.');
      return;
    }
    if (password.length < 6) {
      setState(
          () => _errorMessage = 'Password must be at least 6 characters.');
      return;
    }
    if (password != confirm) {
      setState(() => _errorMessage = 'Passwords do not match.');
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _infoMessage = null;
    });

    final usernameBase = email
        .split('@')
        .first
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9_.]'), '');
    final err = await accountService.signUpWithEmail(
      displayName: fullName,
      username: usernameBase.length >= 3 ? usernameBase : '${usernameBase}123',
      email: email,
      password: password,
      courseCode: courseCode,
      studyYear: _studyYear,
      studySemester: _studySemester,
      uniStartYear: _uniStartYear,
      uniEndYear: _uniEndYear,
      studyDurationYears: _studyDurationYears,
    );
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _isLoading = false;
        _errorMessage = err;
      });
      return;
    }

    if (cloudState.isConnected) {
      await accountService.backupAccountMetadataToCloud(
        repoId: cloudState.repoId,
        hfToken: cloudState.hfToken,
      );
    }

    final code = (100000 + Random().nextInt(900000)).toString();
    _expectedLocalEmailCode = code;
    _clearOtpBoxes();
    _startResendCountdown();
    setState(() {
      _isLoading = false;
      _verifyKind = _VerifyKind.email;
      _step = _AuthStep.verifyCode;
      _infoMessage = 'Verification code: $code';
    });
  }

  Future<void> _handleSendPhoneOtp(AccountService accountService) async {
    final phone = _phoneCtrl.text.trim();
    if (phone.length < 8) {
      setState(() => _errorMessage = 'Enter a valid phone number.');
      return;
    }
    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _infoMessage = null;
    });

    final res = await accountService.sendPhoneOtp(phone);
    if (!mounted) return;

    if (res['ok'] == true) {
      final preview = res['otpCode']?.toString();
      _clearOtpBoxes();
      _startResendCountdown();
      setState(() {
        _isLoading = false;
        _verifyKind = _VerifyKind.phone;
        _step = _AuthStep.verifyCode;
        _infoMessage =
            preview != null ? 'Verification code: $preview' : null;
      });
    } else {
      setState(() {
        _isLoading = false;
        _errorMessage =
            res['error']?.toString() ?? 'Failed to send verification code.';
      });
    }
  }

  Future<void> _handleVerifyCode(
    AccountService accountService,
    CloudState cloudState,
  ) async {
    final code = _currentOtp;
    if (code.length < 6) {
      setState(() => _errorMessage = 'Please enter all 6 digits.');
      return;
    }

    if (_verifyKind == _VerifyKind.email) {
      if (_expectedLocalEmailCode != null &&
          code != _expectedLocalEmailCode) {
        setState(
            () => _errorMessage = 'Invalid verification code. Please retry.');
        return;
      }
      _finishAuthSuccess();
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final err = await accountService.verifyPhoneOtpAndSignIn(
      phoneNumber: _phoneCtrl.text,
      otpCode: code,
      displayName: _nameCtrl.text.trim(),
      courseCode: _courseCodeCtrl.text.trim().toUpperCase(),
      studyYear: _courseCodeCtrl.text.trim().isNotEmpty ? _studyYear : null,
      studySemester:
          _courseCodeCtrl.text.trim().isNotEmpty ? _studySemester : null,
      uniStartYear:
          _courseCodeCtrl.text.trim().isNotEmpty ? _uniStartYear : null,
      uniEndYear: _courseCodeCtrl.text.trim().isNotEmpty ? _uniEndYear : null,
      studyDurationYears: _courseCodeCtrl.text.trim().isNotEmpty
          ? _studyDurationYears
          : null,
    );
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _isLoading = false;
        _errorMessage = err;
      });
      return;
    }

    await cloudState.reloadCredentialsFromStorage();
    if (cloudState.isConnected) {
      await accountService.restoreAccountMetadataFromCloud(
        repoId: cloudState.repoId,
        hfToken: cloudState.hfToken,
      );
      await cloudState.reloadCredentialsFromStorage(syncRemote: false);
      await accountService.backupAccountMetadataToCloud(
        repoId: cloudState.repoId,
        hfToken: cloudState.hfToken,
      );
    }
    _finishAuthSuccess();
  }

  Future<void> _handleGoogleSignIn(
    AccountService accountService,
    CloudState cloudState,
  ) async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _infoMessage = null;
    });

    if (kIsWeb) {
      final res = await triggerWebGoogleSignInPopup();
      if (!mounted) return;
      if (res['ok'] != true) {
        setState(() {
          _isLoading = false;
          if (res['cancelled'] != true) {
            _errorMessage =
                res['error']?.toString() ?? 'Google Sign-In failed.';
          }
        });
        return;
      }
      final email = res['email']?.toString() ?? '';
      final name = res['displayName']?.toString() ?? email.split('@').first;
      await accountService.signInWithGoogle(
        email: email,
        displayName: name,
      );
      if (!mounted) return;
    } else {
      final err = await accountService.signInWithNativeGooglePicker();
      if (!mounted) return;
      if (err != null) {
        setState(() {
          _isLoading = false;
          if (err != 'Google Sign-In was cancelled.') {
            _errorMessage = err;
          }
        });
        return;
      }
    }

    await cloudState.reloadCredentialsFromStorage();
    if (cloudState.isConnected) {
      await accountService.restoreAccountMetadataFromCloud(
        repoId: cloudState.repoId,
        hfToken: cloudState.hfToken,
      );
      await cloudState.reloadCredentialsFromStorage(syncRemote: false);
      await accountService.backupAccountMetadataToCloud(
        repoId: cloudState.repoId,
        hfToken: cloudState.hfToken,
      );
    }
    _finishAuthSuccess();
  }

  Future<void> _handleGuestContinue(AccountService accountService) async {
    setState(() => _isLoading = true);
    await accountService.continueAsGuest();
    _finishAuthSuccess();
  }

  Future<void> _handleForgotPassword(AccountService accountService) async {
    final email = _emailCtrl.text.trim();
    if (!email.contains('@')) {
      setState(() {
        _errorMessage = 'Enter your email address first to reset password.';
      });
      return;
    }
    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _infoMessage = null;
    });
    final msg = await accountService.requestAccountRecovery(email);
    if (!mounted) return;
    setState(() {
      _isLoading = false;
      _infoMessage = msg;
    });
  }

  void _showLegalDialog(String title, String body) {
    showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(title),
        content: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(body),
        ),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final accountService = context.watch<AccountService>();
    final cloudState = context.watch<CloudState>();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final bgColor = isDark ? const Color(0xFF000000) : const Color(0xFFF4F6FB);
    final textPrimary = isDark ? Colors.white : const Color(0xFF0E1320);
    final textSecondary =
        isDark ? const Color(0xFF9BA1AC) : const Color(0xFF5D6675);

    return Scaffold(
      backgroundColor: bgColor,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: constraints.maxHeight - 28,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _buildTopNavBar(isDark, textPrimary),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 240),
                      child: _buildCurrentStep(
                        isDark: isDark,
                        textPrimary: textPrimary,
                        textSecondary: textSecondary,
                        accountService: accountService,
                        cloudState: cloudState,
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildTopNavBar(bool isDark, Color textPrimary) {
    final showBack = _step != _AuthStep.welcome;
    final showClose = !showBack && !widget.isFirstTimeSetup;

    if (!showBack && !showClose) {
      return const SizedBox(height: 38);
    }

    return Align(
      alignment: Alignment.centerLeft,
      child: GestureDetector(
        onTap: () {
          if (showBack) {
            if (_step == _AuthStep.verifyCode) {
              _resendTimer?.cancel();
              _goToStep(_AuthStep.createAccount);
            } else {
              _goToStep(_AuthStep.welcome);
            }
          } else {
            Navigator.of(context).pop(false);
          }
        },
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isDark
                ? Colors.white.withValues(alpha: 0.08)
                : Colors.white.withValues(alpha: 0.92),
            border: Border.all(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.14)
                  : Colors.black.withValues(alpha: 0.06),
            ),
            boxShadow: isDark
                ? null
                : [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.05),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
          ),
          child: Icon(
            showBack ? CupertinoIcons.back : CupertinoIcons.xmark,
            size: 18,
            color: textPrimary,
          ),
        ),
      ),
    );
  }

  Widget _buildCurrentStep({
    required bool isDark,
    required Color textPrimary,
    required Color textSecondary,
    required AccountService accountService,
    required CloudState cloudState,
  }) {
    switch (_step) {
      case _AuthStep.welcome:
        return _buildWelcomeView(
          isDark: isDark,
          textPrimary: textPrimary,
          textSecondary: textSecondary,
          accountService: accountService,
          cloudState: cloudState,
        );
      case _AuthStep.emailSignIn:
        return _buildEmailSignInView(
          isDark: isDark,
          textPrimary: textPrimary,
          textSecondary: textSecondary,
          accountService: accountService,
          cloudState: cloudState,
        );
      case _AuthStep.phoneSignIn:
        return _buildPhoneSignInView(
          isDark: isDark,
          textPrimary: textPrimary,
          textSecondary: textSecondary,
          accountService: accountService,
          cloudState: cloudState,
        );
      case _AuthStep.createAccount:
        return _buildCreateAccountView(
          isDark: isDark,
          textPrimary: textPrimary,
          textSecondary: textSecondary,
          accountService: accountService,
          cloudState: cloudState,
        );
      case _AuthStep.verifyCode:
        return _buildVerifyCodeView(
          isDark: isDark,
          textPrimary: textPrimary,
          textSecondary: textSecondary,
          accountService: accountService,
          cloudState: cloudState,
        );
    }
  }

  Widget _buildIconTile({
    required bool isDark,
    required IconData icon,
    double size = 76,
    double iconSize = 36,
  }) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [
                  const Color(0xFF141B24),
                  const Color(0xFF0A0D12),
                ]
              : [
                  const Color(0xFFFFFFFF),
                  const Color(0xFFEEF3FB),
                ],
        ),
        border: Border.all(
          color: isDark
              ? const Color(0xFF283A52).withValues(alpha: 0.75)
              : Colors.white,
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0A84FF)
                .withValues(alpha: isDark ? 0.22 : 0.14),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Icon(
        icon,
        size: iconSize,
        color: const Color(0xFF0A84FF),
      ),
    );
  }

  Widget _buildGlassPillButton({
    required bool isDark,
    required Color textPrimary,
    required String label,
    required VoidCallback? onTap,
    Widget? leading,
    bool showChevron = false,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: _isLoading ? null : onTap,
        borderRadius: BorderRadius.circular(28),
        child: Container(
          height: 54,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: isDark
                  ? [
                      const Color(0xFF161C24),
                      const Color(0xFF0B0E14),
                    ]
                  : [
                      const Color(0xFFFFFFFF),
                      const Color(0xFFF3F6FC),
                    ],
            ),
            border: Border.all(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.14)
                  : Colors.black.withValues(alpha: 0.06),
            ),
            boxShadow: isDark
                ? null
                : [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.04),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
          ),
          child: Row(
            children: [
              if (leading != null) ...[
                leading,
                const SizedBox(width: 14),
              ],
              Expanded(
                child: Text(
                  label,
                  textAlign: showChevron ? TextAlign.left : TextAlign.center,
                  style: TextStyle(
                    color: textPrimary,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w500,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
              if (showChevron)
                Icon(
                  CupertinoIcons.chevron_right,
                  size: 16,
                  color: textPrimary.withValues(alpha: 0.55),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPrimaryBlueButton({
    required String label,
    required VoidCallback? onTap,
    bool showArrow = false,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? Colors.white : const Color(0xFF18181B);
    final fg = isDark ? const Color(0xFF09090B) : Colors.white;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: _isLoading ? null : onTap,
        borderRadius: BorderRadius.circular(28),
        child: Container(
          height: 54,
          width: double.infinity,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            color: bg,
          ),
          child: Center(
            child: _isLoading
                ? CupertinoActivityIndicator(color: fg)
                : Text(
                    label,
                    style: TextStyle(
                      color: fg,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.2,
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  Future<void> _showWheelPicker<T>({
    required String title,
    required List<T> items,
    required T current,
    required String Function(T) labelBuilder,
    required ValueChanged<T> onSelected,
  }) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textPrimary = isDark ? Colors.white : const Color(0xFF09090B);
    final bg = isDark ? const Color(0xFF141519) : Colors.white;
    int selectedIdx = items.indexOf(current);
    if (selectedIdx < 0) selectedIdx = 0;

    await showCupertinoModalPopup<void>(
      context: context,
      builder: (sheetCtx) => Container(
        height: 270,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              const SizedBox(height: 8),
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: textPrimary.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Row(
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        decoration: TextDecoration.none,
                      ),
                    ),
                    const Spacer(),
                    CupertinoButton(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      minimumSize: Size.zero,
                      onPressed: () {
                        onSelected(items[selectedIdx]);
                        Navigator.of(sheetCtx).pop();
                      },
                      child: Text(
                        'Done',
                        style: TextStyle(
                          color: isDark
                              ? const Color(0xFF0A84FF)
                              : const Color(0xFF007AFF),
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: CupertinoPicker(
                  scrollController:
                      FixedExtentScrollController(initialItem: selectedIdx),
                  itemExtent: 38,
                  onSelectedItemChanged: (idx) {
                    HapticFeedback.selectionClick();
                    selectedIdx = idx;
                  },
                  children: items
                      .map(
                        (item) => Center(
                          child: Text(
                            labelBuilder(item),
                            style: TextStyle(
                              color: textPrimary,
                              fontSize: 17,
                              fontWeight: FontWeight.w500,
                              decoration: TextDecoration.none,
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPillPicker({
    required bool isDark,
    required Color textPrimary,
    required Color textSecondary,
    required String label,
    required String value,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 52,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(26),
          color: isDark
              ? const Color(0xFF0E1218)
              : Colors.white.withValues(alpha: 0.94),
          border: Border.all(
            color: isDark
                ? Colors.white.withValues(alpha: 0.14)
                : Colors.black.withValues(alpha: 0.08),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: textSecondary.withValues(alpha: 0.8),
                      fontSize: 10.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              CupertinoIcons.chevron_up_chevron_down,
              size: 13,
              color: textSecondary,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPillTextField({
    required bool isDark,
    required Color textPrimary,
    required Color textSecondary,
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    bool obscureText = false,
    Widget? suffix,
    TextInputType? keyboardType,
  }) {
    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        color: isDark
            ? const Color(0xFF0E1218)
            : Colors.white.withValues(alpha: 0.94),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.14)
              : Colors.black.withValues(alpha: 0.08),
        ),
      ),
      child: Row(
        children: [
          Icon(icon, size: 19, color: textSecondary),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: controller,
              obscureText: obscureText,
              keyboardType: keyboardType,
              style: TextStyle(
                color: textPrimary,
                fontSize: 15,
              ),
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: TextStyle(
                  color: textSecondary.withValues(alpha: 0.78),
                  fontSize: 15,
                ),
                border: InputBorder.none,
                isDense: true,
              ),
            ),
          ),
          if (suffix != null) suffix,
        ],
      ),
    );
  }

  Widget _buildStatusBanners() {
    if (_errorMessage == null && _infoMessage == null) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        children: [
          if (_errorMessage != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFFF453A).withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: const Color(0xFFFF453A).withValues(alpha: 0.35),
                ),
              ),
              child: Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color(0xFFFF453A),
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          if (_infoMessage != null)
            Container(
              width: double.infinity,
              margin: EdgeInsets.only(top: _errorMessage != null ? 8 : 0),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFF0A84FF).withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: const Color(0xFF0A84FF).withValues(alpha: 0.35),
                ),
              ),
              child: Text(
                _infoMessage!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color(0xFF0A84FF),
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildWelcomeView({
    required bool isDark,
    required Color textPrimary,
    required Color textSecondary,
    required AccountService accountService,
    required CloudState cloudState,
  }) {
    return Column(
      key: const ValueKey('step_welcome'),
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: Image.asset(
            'assets/icon/app_icon.png',
            width: 84,
            height: 84,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) =>
                _buildIconTile(isDark: isDark, icon: CupertinoIcons.cloud),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          'CloudeX',
          style: TextStyle(
            color: textPrimary,
            fontSize: 32,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.6,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Your Cloud. Learn. Create. Share.',
          style: TextStyle(
            color: textSecondary,
            fontSize: 15,
            fontWeight: FontWeight.w400,
          ),
        ),
        const SizedBox(height: 30),
        _buildStatusBanners(),
        _buildGlassPillButton(
          isDark: isDark,
          textPrimary: textPrimary,
          label: 'Continue with Email',
          leading: Icon(CupertinoIcons.mail, size: 20, color: textPrimary),
          showChevron: true,
          onTap: () => _goToStep(_AuthStep.emailSignIn),
        ),
        const SizedBox(height: 12),
        _buildGlassPillButton(
          isDark: isDark,
          textPrimary: textPrimary,
          label: 'Continue with Phone Number',
          leading: Icon(CupertinoIcons.phone, size: 20, color: textPrimary),
          showChevron: true,
          onTap: () => _goToStep(_AuthStep.phoneSignIn),
        ),
        const SizedBox(height: 22),
        Row(
          children: [
            Expanded(
              child: Divider(
                color: textSecondary.withValues(alpha: 0.25),
                thickness: 0.8,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Text(
                'or continue with',
                style: TextStyle(
                  color: textSecondary,
                  fontSize: 13,
                ),
              ),
            ),
            Expanded(
              child: Divider(
                color: textSecondary.withValues(alpha: 0.25),
                thickness: 0.8,
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),
        _buildGlassPillButton(
          isDark: isDark,
          textPrimary: textPrimary,
          label: 'Continue with Google',
          leading: const _GoogleGLogo(size: 20),
          onTap: () => _handleGoogleSignIn(accountService, cloudState),
        ),
        const SizedBox(height: 12),
        _buildGlassPillButton(
          isDark: isDark,
          textPrimary: textPrimary,
          label: 'Continue as Guest',
          leading: Icon(CupertinoIcons.person, size: 20, color: textPrimary),
          onTap: () => _handleGuestContinue(accountService),
        ),
        const SizedBox(height: 24),
        _buildPrimaryBlueButton(
          label: 'Create New Account',
          onTap: () => _goToStep(_AuthStep.createAccount),
        ),
      ],
    );
  }

  Widget _buildEmailSignInView({
    required bool isDark,
    required Color textPrimary,
    required Color textSecondary,
    required AccountService accountService,
    required CloudState cloudState,
  }) {
    return Column(
      key: const ValueKey('step_email_signin'),
      children: [
        _buildIconTile(
          isDark: isDark,
          icon: CupertinoIcons.mail,
          size: 68,
          iconSize: 30,
        ),
        const SizedBox(height: 18),
        Text(
          'Sign In with Email',
          style: TextStyle(
            color: textPrimary,
            fontSize: 26,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Welcome back to CloudeX.',
          style: TextStyle(color: textSecondary, fontSize: 14.5),
        ),
        const SizedBox(height: 26),
        _buildStatusBanners(),
        _buildPillTextField(
          isDark: isDark,
          textPrimary: textPrimary,
          textSecondary: textSecondary,
          controller: _emailCtrl,
          hint: 'Email address',
          icon: CupertinoIcons.mail,
          keyboardType: TextInputType.emailAddress,
        ),
        const SizedBox(height: 12),
        _buildPillTextField(
          isDark: isDark,
          textPrimary: textPrimary,
          textSecondary: textSecondary,
          controller: _passwordCtrl,
          hint: 'Password',
          icon: CupertinoIcons.lock,
          obscureText: _obscurePassword,
          suffix: GestureDetector(
            onTap: () => setState(() => _obscurePassword = !_obscurePassword),
            child: Icon(
              _obscurePassword
                  ? CupertinoIcons.eye_slash
                  : CupertinoIcons.eye,
              size: 19,
              color: textSecondary,
            ),
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: CupertinoButton(
            padding: const EdgeInsets.symmetric(vertical: 8),
            onPressed: () => _handleForgotPassword(accountService),
            child: const Text(
              'Forgot Password?',
              style: TextStyle(
                color: Color(0xFF0A84FF),
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        _buildPrimaryBlueButton(
          label: 'Sign In',
          showArrow: true,
          onTap: () => _handleEmailSignIn(accountService, cloudState),
        ),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              "Don't have an account? ",
              style: TextStyle(color: textSecondary, fontSize: 13.5),
            ),
            GestureDetector(
              onTap: () => _goToStep(_AuthStep.createAccount),
              child: const Text(
                'Create New Account',
                style: TextStyle(
                  color: Color(0xFF0A84FF),
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildPhoneSignInView({
    required bool isDark,
    required Color textPrimary,
    required Color textSecondary,
    required AccountService accountService,
    required CloudState cloudState,
  }) {
    final activePillBg = isDark ? Colors.white : const Color(0xFF18181B);
    final activePillFg = isDark ? const Color(0xFF09090B) : Colors.white;
    return Column(
      key: const ValueKey('step_phone_signin'),
      children: [
        _buildIconTile(
          isDark: isDark,
          icon: CupertinoIcons.phone,
          size: 68,
          iconSize: 30,
        ),
        const SizedBox(height: 18),
        Text(
          'Continue with Phone',
          style: TextStyle(
            color: textPrimary,
            fontSize: 26,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          _phoneWithPassword
              ? 'Sign in with your linked phone number and password.'
              : "We'll send a 6-digit verification code via SMS.",
          textAlign: TextAlign.center,
          style: TextStyle(color: textSecondary, fontSize: 14.5),
        ),
        const SizedBox(height: 20),
        Container(
          height: 42,
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(21),
            color: isDark
                ? const Color(0xFF10151D)
                : const Color(0xFFE6E6EC),
            border: Border.all(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.1)
                  : Colors.black.withValues(alpha: 0.05),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() {
                    _phoneWithPassword = false;
                    _errorMessage = null;
                    _infoMessage = null;
                  }),
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(17),
                      color: !_phoneWithPassword
                          ? activePillBg
                          : Colors.transparent,
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      'SMS Code',
                      style: TextStyle(
                        color: !_phoneWithPassword
                            ? activePillFg
                            : textSecondary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() {
                    _phoneWithPassword = true;
                    _errorMessage = null;
                    _infoMessage = null;
                  }),
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(17),
                      color: _phoneWithPassword
                          ? activePillBg
                          : Colors.transparent,
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      'Password',
                      style: TextStyle(
                        color:
                            _phoneWithPassword ? activePillFg : textSecondary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        _buildStatusBanners(),
        _buildPillTextField(
          isDark: isDark,
          textPrimary: textPrimary,
          textSecondary: textSecondary,
          controller: _phoneCtrl,
          hint: '+60 12-345 6789',
          icon: CupertinoIcons.phone,
          keyboardType: TextInputType.phone,
        ),
        if (_phoneWithPassword) ...[
          const SizedBox(height: 12),
          _buildPillTextField(
            isDark: isDark,
            textPrimary: textPrimary,
            textSecondary: textSecondary,
            controller: _passwordCtrl,
            hint: 'Password',
            icon: CupertinoIcons.lock,
            obscureText: _obscurePassword,
            suffix: GestureDetector(
              onTap: () =>
                  setState(() => _obscurePassword = !_obscurePassword),
              child: Icon(
                _obscurePassword
                    ? CupertinoIcons.eye_slash
                    : CupertinoIcons.eye,
                size: 19,
                color: textSecondary,
              ),
            ),
          ),
        ],
        const SizedBox(height: 22),
        _buildPrimaryBlueButton(
          label: _phoneWithPassword ? 'Sign In' : 'Send Code',
          onTap: () => _phoneWithPassword
              ? _handlePhonePasswordSignIn(accountService, cloudState)
              : _handleSendPhoneOtp(accountService),
        ),
      ],
    );
  }

  Widget _buildCreateAccountView({
    required bool isDark,
    required Color textPrimary,
    required Color textSecondary,
    required AccountService accountService,
    required CloudState cloudState,
  }) {
    return Column(
      key: const ValueKey('step_create_account'),
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Image.asset(
            'assets/icon/app_icon.png',
            width: 68,
            height: 68,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => _buildIconTile(
              isDark: isDark,
              icon: CupertinoIcons.cloud,
              size: 68,
              iconSize: 32,
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Create New Account',
          style: TextStyle(
            color: textPrimary,
            fontSize: 26,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Join CloudeX and start your journey.',
          style: TextStyle(color: textSecondary, fontSize: 14.5),
        ),
        const SizedBox(height: 20),
        Container(
          height: 44,
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            color: isDark
                ? const Color(0xFF10151D)
                : const Color(0xFFE6ECF6),
            border: Border.all(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.1)
                  : Colors.black.withValues(alpha: 0.05),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() {
                    _createWithPhone = false;
                    _errorMessage = null;
                  }),
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      color: !_createWithPhone
                          ? const Color(0xFF0A84FF)
                          : Colors.transparent,
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      'Email',
                      style: TextStyle(
                        color: !_createWithPhone ? Colors.white : textSecondary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() {
                    _createWithPhone = true;
                    _errorMessage = null;
                  }),
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      color: _createWithPhone
                          ? const Color(0xFF0A84FF)
                          : Colors.transparent,
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      'Phone Number',
                      style: TextStyle(
                        color: _createWithPhone ? Colors.white : textSecondary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        _buildStatusBanners(),
        _buildPillTextField(
          isDark: isDark,
          textPrimary: textPrimary,
          textSecondary: textSecondary,
          controller: _nameCtrl,
          hint: 'Full name',
          icon: CupertinoIcons.person,
        ),
        const SizedBox(height: 12),
        _buildPillTextField(
          isDark: isDark,
          textPrimary: textPrimary,
          textSecondary: textSecondary,
          controller: _courseCodeCtrl,
          hint: 'Course code (e.g. UR6523006)',
          icon: CupertinoIcons.book,
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _buildPillPicker(
                isDark: isDark,
                textPrimary: textPrimary,
                textSecondary: textSecondary,
                label: 'Current Year',
                value: 'Year $_studyYear',
                onTap: () => _showWheelPicker<int>(
                  title: 'Current Year',
                  items: const [1, 2, 3, 4, 5],
                  current: _studyYear,
                  labelBuilder: (y) => 'Year $y',
                  onSelected: (y) => setState(() => _studyYear = y),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _buildPillPicker(
                isDark: isDark,
                textPrimary: textPrimary,
                textSecondary: textSecondary,
                label: 'Semester',
                value: 'Sem $_studySemester',
                onTap: () => _showWheelPicker<int>(
                  title: 'Current Semester',
                  items: const [1, 2, 3, 4],
                  current: _studySemester,
                  labelBuilder: (s) => 'Semester $s',
                  onSelected: (s) => setState(() => _studySemester = s),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _buildPillPicker(
                isDark: isDark,
                textPrimary: textPrimary,
                textSecondary: textSecondary,
                label: 'Start Uni',
                value: '$_uniStartYear',
                onTap: () => _showWheelPicker<int>(
                  title: 'Start University',
                  items: List.generate(15, (i) => 2018 + i),
                  current: _uniStartYear,
                  labelBuilder: (y) => '$y',
                  onSelected: (y) => setState(() {
                    _uniStartYear = y;
                    _uniEndYear = _uniStartYear + _studyDurationYears;
                  }),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _buildPillPicker(
                isDark: isDark,
                textPrimary: textPrimary,
                textSecondary: textSecondary,
                label: 'End Uni',
                value: '$_uniEndYear',
                onTap: () => _showWheelPicker<int>(
                  title: 'Graduation Year',
                  items: List.generate(16, (i) => _uniStartYear + 1 + i),
                  current: _uniEndYear <= _uniStartYear
                      ? _uniStartYear + 1
                      : _uniEndYear,
                  labelBuilder: (y) => '$y',
                  onSelected: (y) => setState(() {
                    _uniEndYear = y;
                    _studyDurationYears =
                        (_uniEndYear - _uniStartYear).clamp(1, 8);
                  }),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _buildPillPicker(
                isDark: isDark,
                textPrimary: textPrimary,
                textSecondary: textSecondary,
                label: 'Duration',
                value: '$_studyDurationYears yrs',
                onTap: () => _showWheelPicker<int>(
                  title: 'Study Duration',
                  items: const [1, 2, 3, 4, 5, 6, 7],
                  current: _studyDurationYears.clamp(1, 7),
                  labelBuilder: (d) => d == 1 ? '1 year' : '$d years',
                  onSelected: (d) => setState(() {
                    _studyDurationYears = d;
                    _uniEndYear = _uniStartYear + _studyDurationYears;
                  }),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_createWithPhone)
          _buildPillTextField(
            isDark: isDark,
            textPrimary: textPrimary,
            textSecondary: textSecondary,
            controller: _phoneCtrl,
            hint: '+60 12-345 6789',
            icon: CupertinoIcons.phone,
            keyboardType: TextInputType.phone,
          )
        else ...[
          _buildPillTextField(
            isDark: isDark,
            textPrimary: textPrimary,
            textSecondary: textSecondary,
            controller: _emailCtrl,
            hint: 'Email address',
            icon: CupertinoIcons.mail,
            keyboardType: TextInputType.emailAddress,
          ),
          const SizedBox(height: 12),
          _buildPillTextField(
            isDark: isDark,
            textPrimary: textPrimary,
            textSecondary: textSecondary,
            controller: _passwordCtrl,
            hint: 'Password',
            icon: CupertinoIcons.lock,
            obscureText: _obscurePassword,
            suffix: GestureDetector(
              onTap: () =>
                  setState(() => _obscurePassword = !_obscurePassword),
              child: Icon(
                _obscurePassword
                    ? CupertinoIcons.eye_slash
                    : CupertinoIcons.eye,
                size: 19,
                color: textSecondary,
              ),
            ),
          ),
          const SizedBox(height: 12),
          _buildPillTextField(
            isDark: isDark,
            textPrimary: textPrimary,
            textSecondary: textSecondary,
            controller: _confirmPasswordCtrl,
            hint: 'Confirm password',
            icon: CupertinoIcons.lock,
            obscureText: _obscureConfirmPassword,
            suffix: GestureDetector(
              onTap: () => setState(
                  () => _obscureConfirmPassword = !_obscureConfirmPassword),
              child: Icon(
                _obscureConfirmPassword
                    ? CupertinoIcons.eye_slash
                    : CupertinoIcons.eye,
                size: 19,
                color: textSecondary,
              ),
            ),
          ),
        ],
        const SizedBox(height: 22),
        _buildPrimaryBlueButton(
          label: _createWithPhone ? 'Continue' : 'Create Account',
          showArrow: true,
          onTap: () => _handleCreateAccount(accountService, cloudState),
        ),
        const SizedBox(height: 16),
        Wrap(
          alignment: WrapAlignment.center,
          children: [
            Text(
              'By creating an account, you agree to the ',
              style: TextStyle(color: textSecondary, fontSize: 12.5),
            ),
            GestureDetector(
              onTap: () => _showLegalDialog(
                'Terms of Service',
                'CloudeX provides cloud storage, learning tools, and encrypted workspace features. Keep your credentials and vault PIN secure.',
              ),
              child: const Text(
                'Terms of Service',
                style: TextStyle(
                  color: Color(0xFF0A84FF),
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            Text(
              ' and ',
              style: TextStyle(color: textSecondary, fontSize: 12.5),
            ),
            GestureDetector(
              onTap: () => _showLegalDialog(
                'Privacy Policy',
                'Your Private Vault files are encrypted on-device before upload. CloudeX never sells or shares your personal data.',
              ),
              child: const Text(
                'Privacy Policy.',
                style: TextStyle(
                  color: Color(0xFF0A84FF),
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildVerifyCodeView({
    required bool isDark,
    required Color textPrimary,
    required Color textSecondary,
    required AccountService accountService,
    required CloudState cloudState,
  }) {
    final isEmail = _verifyKind == _VerifyKind.email;
    final target =
        isEmail ? _emailCtrl.text.trim() : _phoneCtrl.text.trim();

    return Column(
      key: const ValueKey('step_verify_code'),
      children: [
        _buildIconTile(
          isDark: isDark,
          icon: isEmail ? CupertinoIcons.mail : CupertinoIcons.phone,
          size: 72,
          iconSize: 32,
        ),
        const SizedBox(height: 20),
        Text(
          isEmail ? 'Verify Your Email' : 'Verify Your Phone',
          style: TextStyle(
            color: textPrimary,
            fontSize: 26,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          isEmail
              ? "We've sent a 6-digit verification code to\n$target"
              : 'Enter the 6-digit code sent to\n$target',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: textSecondary,
            fontSize: 14.5,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 28),
        _buildStatusBanners(),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: List.generate(6, (idx) {
            final hasFocus = _otpFocusNodes[idx].hasFocus;
            return SizedBox(
              width: 46,
              height: 56,
              child: TextField(
                controller: _otpCtrls[idx],
                focusNode: _otpFocusNodes[idx],
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                maxLength: 1,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                style: TextStyle(
                  color: textPrimary,
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                ),
                onChanged: (val) {
                  setState(() {});
                  if (val.isNotEmpty && idx < 5) {
                    _otpFocusNodes[idx + 1].requestFocus();
                  } else if (val.isEmpty && idx > 0) {
                    _otpFocusNodes[idx - 1].requestFocus();
                  }
                },
                decoration: InputDecoration(
                  counterText: '',
                  filled: true,
                  fillColor: isDark
                      ? const Color(0xFF0E1218)
                      : Colors.white.withValues(alpha: 0.96),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(
                      color: hasFocus
                          ? const Color(0xFF0A84FF)
                          : (isDark
                              ? Colors.white.withValues(alpha: 0.16)
                              : Colors.black.withValues(alpha: 0.1)),
                      width: hasFocus ? 1.6 : 1.0,
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(
                      color: Color(0xFF0A84FF),
                      width: 1.8,
                    ),
                  ),
                ),
              ),
            );
          }),
        ),
        const SizedBox(height: 22),
        if (_resendSeconds > 0)
          Text(
            "Didn't receive the code? Resend in ${_resendSeconds}s",
            style: TextStyle(color: textSecondary, fontSize: 13.5),
          )
        else
          GestureDetector(
            onTap: () {
              if (_verifyKind == _VerifyKind.phone) {
                _handleSendPhoneOtp(accountService);
              } else {
                final code = (100000 + Random().nextInt(900000)).toString();
                _expectedLocalEmailCode = code;
                _startResendCountdown();
                setState(() => _infoMessage = 'New verification code: $code');
              }
            },
            child: const Text(
              "Didn't receive the code? Resend Code",
              style: TextStyle(
                color: Color(0xFF0A84FF),
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        const SizedBox(height: 26),
        _buildPrimaryBlueButton(
          label: 'Verify',
          onTap: () => _handleVerifyCode(accountService, cloudState),
        ),
      ],
    );
  }
}

class _GoogleGLogo extends StatelessWidget {
  final double size;
  const _GoogleGLogo({this.size = 20});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _GoogleGLogoPainter(),
    );
  }
}

class _GoogleGLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width * 0.42;
    final stroke = size.width * 0.19;
    final rect = Rect.fromCircle(center: center, radius: radius);

    Paint arcPaint(Color color) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;

    canvas.drawArc(rect, -0.5, 1.5, false, arcPaint(const Color(0xFF4285F4)));
    canvas.drawArc(rect, 1.0, 1.3, false, arcPaint(const Color(0xFF34A853)));
    canvas.drawArc(rect, 2.3, 1.1, false, arcPaint(const Color(0xFFFBBC05)));
    canvas.drawArc(rect, 3.4, 2.1, false, arcPaint(const Color(0xFFEA4335)));

    final barPaint = Paint()
      ..color = const Color(0xFF4285F4)
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;
    canvas.drawLine(
      Offset(center.dx, center.dy),
      Offset(center.dx + radius + stroke * 0.35, center.dy),
      barPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
