/// Centralized English interface string definitions for CloudeX (Part 3).
/// User-created content (filenames, lyrics, notes, documents) preserves its original language.
class AppStrings {
  AppStrings._();

  // App Identity
  static const String appName = 'CloudeX';
  static const String developerBrand = 'BYTEX';

  // Main Navigation
  static const String navHome = 'Home';
  static const String navPhotos = 'Photos';
  static const String navLibrary = 'Library';

  // Greetings
  static String greetingForHour(int hour) {
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }

  // Home Dashboard
  static const String studioShortcut = 'Studio';
  static const String statusConnected = 'Connected';
  static const String statusOffline = 'Offline';
  static const String statusSyncing = 'Syncing';
  static const String storageOverview = 'Storage Overview';
  static const String manageStorage = 'Manage';
  static const String quickActions = 'Quick Actions';
  static const String favorites = 'Favorites';
  static const String media = 'Media';
  static const String docs = 'Docs';
  static const String music = 'Music';
  static const String albums = 'Albums';
  static const String seeAll = 'See All';
  static const String recentFiles = 'Recent Files';

  // Categories
  static const String catAll = 'All';
  static const String catPhotos = 'Photos';
  static const String catVideos = 'Videos';
  static const String catAudio = 'Audio';
  static const String catDocuments = 'Documents';
  static const String catArchives = 'Archives';
  static const String catApkPackages = 'APK Packages';
  static const String catOther = 'Other Files';
  static const String catDownloads = 'Downloads';

  // Library & File Manager
  static const String libraryTitle = 'Library';
  static const String locationsAndCollections = 'LOCATIONS & COLLECTIONS';
  static const String fileManager = 'File Manager';
  static const String allFiles = 'All Files';
  static const String createFolder = 'New Folder';
  static const String rename = 'Rename';
  static const String move = 'Move';
  static const String copy = 'Copy';
  static const String share = 'Share';
  static const String delete = 'Delete';
  static const String selectAll = 'Select All';
  static const String clearSelection = 'Done';
  static const String fileInformation = 'File Information';
  static const String lockToVault = 'Lock to Private Vault';
  static const String restoreToStorage = 'Move to General Storage';
  static const String markOffline = 'Make Available Offline';
  static const String removeOffline = 'Remove Offline Copy';

  // Trash
  static const String trash = 'Trash';
  static const String emptyTrash = 'Empty Trash';
  static const String restore = 'Restore';
  static const String deletePermanently = 'Delete Permanently';
  static const String trashRetentionNotice =
      'Items in Trash are automatically and permanently deleted after 30 days.';
  static const String trashEmptyTitle = 'Trash is Empty';
  static const String trashEmptySubtitle =
      'Deleted files will appear here for 30 days before permanent removal.';

  // Private Vault
  static const String privateVault = 'Private Vault';
  static const String privateVaultEnclave = 'Private Vault Enclave';
  static const String addPrivateFile = 'Add Private File';
  static const String lockVault = 'Lock';
  static const String changeDataset = 'Change Dataset';
  static const String enterPin = 'Enter Vault PIN';
  static const String createPin = 'Create 6-Digit Vault PIN';
  static const String confirmPin = 'Confirm 6-Digit Vault PIN';
  static const String vaultEncryptionNotice =
      'Files in Private Vault are protected with AES-256-GCM encryption and isolated in your Vault dataset.';
  static const String biometricPromptReason =
      'Authenticate to unlock your Private Vault';

  // CloudeX Learn & BTX
  static const String cloudexLearn = 'CloudeX Learn';
  static const String courses = 'Courses';
  static const String subjects = 'Subjects';
  static const String modules = 'Modules';
  static const String lessons = 'Lessons';
  static const String studyNotes = 'Study Notes';
  static const String videoLesson = 'Video';
  static const String quiz = 'Quiz';
  static const String flashcards = 'Flashcards';
  static const String certificates = 'Certificates';
  static const String importBtx = 'Import BTX Package';
  static const String practiceMode = 'Practice Mode';
  static const String examMode = 'Examination Mode';

  // Friends & Sharing
  static const String friendsAndSharing = 'Friends & Sharing';
  static const String findFriends = 'Find Friends';
  static const String friendRequests = 'Friend Requests';
  static const String sharedWithMe = 'Shared with Me';
  static const String sentShares = 'Sent Shares';

  // Antigravity Studio & OTA
  static const String antigravityStudio = 'Antigravity Studio';
  static const String chat = 'Chat';
  static const String terminalAndExecution = 'Terminal & Execution';
  static const String installUpdate = 'Install Update';
  static const String checkForUpdates = 'Check for Updates';
  static const String understandImage = 'Understand Image';
  static const String askAi = 'Ask AI';

  // Profile & Settings
  static const String profileAndSettings = 'Profile & Settings';
  static const String sectionAccount = 'Account';
  static const String sectionAppearance = 'Appearance';
  static const String sectionCloudStorage = 'Cloud Storage';
  static const String sectionUploadsAndDevice = 'Uploads & Device';
  static const String sectionPrivacyAndSecurity = 'Privacy & Security';
  static const String sectionNotifications = 'Notifications';
  static const String sectionAbout = 'About CloudeX';
  static const String themeSystem = 'System Default';
  static const String themeLight = 'Light Mode';
  static const String themeDark = 'Dark Mode';
  static const String reduceMotion = 'Reduce Motion';

  // Common Actions & States
  static const String cancel = 'Cancel';
  static const String confirm = 'Confirm';
  static const String save = 'Save';
  static const String retry = 'Retry';
  static const String close = 'Close';
  static const String search = 'Search';
  static const String loading = 'Loading...';
  static const String noItemsFound = 'No items found';
}

