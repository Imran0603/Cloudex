typedef StudioBoardCallback = void Function(String board);
typedef StudioThemeCallback = void Function(bool isDark);
typedef StudioAccentCallback = void Function(String accent);

void Function() listenStudioBoardSwitch(
  StudioBoardCallback onBoard, {
  StudioThemeCallback? onTheme,
  StudioAccentCallback? onAccent,
}) =>
    () {};

void postStudioMention(String id, String title, String file) {}

Future<Map<String, dynamic>> triggerWebGoogleSignInPopup() async => {
      'ok': false,
      'error': 'Web Google Sign-In popup is only available on Web.',
    };

Future<Map<String, dynamic>> triggerWebSendPhoneOtp(String phoneNumber) async =>
    {'ok': false, 'error': 'Web Phone OTP is only available on Web.'};

Future<Map<String, dynamic>> triggerWebVerifyPhoneOtp(String otpCode) async =>
    {'ok': false, 'error': 'Web Phone OTP is only available on Web.'};
