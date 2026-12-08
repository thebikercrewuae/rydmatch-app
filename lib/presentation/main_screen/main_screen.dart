import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../widgets/custom_bottom_bar.dart';
import '../../services/profile_service.dart';
import '../../services/notification_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../services/pioneer_service.dart';
import '../../services/proximity_service.dart';
import '../../services/event_service.dart';
import '../../services/background_proximity_service.dart';
import '../../services/premium_service.dart';
import '../../services/rating_service.dart';
import '../../widgets/notification_banner_overlay.dart';
import '../../theme/app_theme.dart';
import '../discovery_screen/discovery_screen.dart';
import 'package:image_picker/image_picker.dart';

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> with WidgetsBindingObserver {
  int _currentIndex = 0;
  bool _profileIncomplete = false;
  final NotificationService _notificationService = NotificationService.instance;

  // Only screens that live inside the IndexedStack (Discover tab)
  final List<Widget> _screens = const [DiscoveryScreen()];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _notificationService.addListener(_onNotificationsChanged);
    _notificationService.initialize();
    PremiumService().refresh(reason: 'main_screen_init');
    _ensurePioneerMembership();
    _maybePromptForReview();
    _checkNearbyMatches();
    _startBackgroundProximity();
    _checkPendingJoinGroup();
    _checkProfileComplete();
  }

  Future<void> _ensurePioneerMembership() async {
    // Best-effort: the database trigger on user_profiles already awards
    // pioneer membership when a profile is marked complete. This client
    // call is a safety net that also lets the app surface the member's
    // number without an extra round trip on the profile screen.
    try {
      await PioneerService.instance.claimCurrentUserMembership();
    } catch (e) {
      debugPrint('MainScreen: pioneer membership claim failed: ');
    }
  }

  Future<void> _checkPendingJoinGroup() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('pending_join_group_token');
      if (token == null || token.isEmpty) return;
      await prefs.remove('pending_join_group_token');
      final group = await EventService.instance.joinGroupByQr(token);
      if (group != null && mounted) {
        final groupName = group['name'] as String? ?? 'Group';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(['Joined ', groupName, ' successfully!'].join()),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (_) {}
  }

  Future<void> _startBackgroundProximity() async {
    try {
      final enabled = await ProximityService.instance.isProximityEnabled();
      if (enabled) {
        await BackgroundProximityService().initialize();
        await BackgroundProximityService().start();
      }
    } catch (e) {
      debugPrint('Background proximity start failed');
    }
  }

  Future<void> _checkNearbyMatches() async {
    try {
      final enabled = await ProximityService.instance.isProximityEnabled();
      if (!enabled) return;

      // Get user's location from profile
      final supabase = Supabase.instance.client;
      final userId = supabase.auth.currentUser?.id;
      if (userId == null) return;

      final profile = await supabase
          .from('user_profiles')
          .select('latitude, longitude')
          .eq('id', userId)
          .maybeSingle();

      final lat = (profile?['latitude'] as num?)?.toDouble();
      final lng = (profile?['longitude'] as num?)?.toDouble();
      if (lat == null || lng == null) return;

      // Check for nearby matches
      final nearby = await ProximityService.instance.checkNearbyMatches(lat, lng);
      if (nearby.isEmpty || !mounted) return;

      // Show notification banner
      final count = nearby.length;
      final nearest = nearby.first;
      final nearestKm = nearest.distanceKm.toStringAsFixed(1);

      _notificationService.showProximityAlert(
        count == 1
            ? [nearest.name, ' is ', nearestKm, ' km away'].join()
            : [count.toString(), ' matched riders nearby! Nearest: ', nearestKm, ' km'].join(),
        'Open Discover to see their profiles',
      );
    } catch (e) {
      debugPrint('Proximity check failed');
    }
  }

  Future<void> _maybePromptForReview() async {
    // Increment app open count for rating engagement gate
    final prefs = await SharedPreferences.getInstance();
    final openCount = (prefs.getInt('app_open_count') ?? 0) + 1;
    await prefs.setInt('app_open_count', openCount);
    // Wait for the main screen to settle before prompting, so we don't
    // interrupt the first impression. Gates (7-day age, 90-day cap,
    // once per session) live in RatingService.
    await Future.delayed(const Duration(seconds: 10));
    if (!mounted) return;
    await RatingService.instance.maybePromptForReview(context);
  }

  void _onNotificationsChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _notificationService.removeListener(_onNotificationsChanged);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      PremiumService().refresh(reason: 'app_resumed');
    }
  }

  Future<void> _handleProfileTap() async {
    final isComplete = await ProfileService.isProfileComplete();
    if (!mounted) return;
    final route = isComplete ? '/profile-view-screen' : '/profile-setup-screen';
    Navigator.of(context, rootNavigator: true).pushNamed(route).then((_) {
      if (mounted) setState(() => _currentIndex = 0);
    });
    setState(() => _currentIndex = 3);
  }



  Future<void> _checkProfileComplete() async {
    try {
      final isComplete = await ProfileService.isProfileComplete();
      if (mounted && !isComplete) {
        setState(() => _profileIncomplete = true);
      }
    } catch (_) {}
  }

  Widget _buildProfileReminderBanner() {
    if (!_profileIncomplete) return const SizedBox.shrink();
    return Material(
      color: Colors.transparent,
      child: Container(
        margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFF1A6BFF).withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFF1A6BFF).withValues(alpha: 0.3)),
        ),
        child: Row(
          children: [
            const Icon(Icons.info_outline, color: Color(0xFF1A6BFF), size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Complete your profile',
                    style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Finish setup to discover riders near you',
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 11),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: () {
                Navigator.of(context, rootNavigator: true)
                    .pushNamed('/profile-setup-screen')
                    .then((_) {
                      if (mounted) {
                        _checkProfileComplete();
                        setState(() => _currentIndex = 0);
                      }
                    });
              },
              style: TextButton.styleFrom(
                minimumSize: Size.zero,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('Finish', style: TextStyle(color: Color(0xFF1A6BFF), fontSize: 13, fontWeight: FontWeight.w600)),
            ),
            IconButton(
              icon: const Icon(Icons.close, size: 16, color: Colors.white38),
              onPressed: () => setState(() => _profileIncomplete = false),
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              padding: EdgeInsets.zero,
            ),
          ],
        ),
      ),
    );
  }
  Future<void> _openCameraToPost() async {
    try {
      final photo = await ImagePicker().pickImage(
        source: ImageSource.camera,
        imageQuality: 85,
        maxWidth: 2048,
      );
      if (photo == null || !mounted) return;

      // Navigate to create post screen with the photo
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pushNamed(
          '/create-post-screen',
          arguments: {'photoPath': photo.path},
        );
      }
    } catch (e) {
      // If camera fails (permission denied or not available), fall back to create post screen
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pushNamed('/create-post-screen');
      }
    }
  }
  void _openNotifications() {
    Navigator.of(
      context,
      rootNavigator: true,
    ).pushNamed('/notifications-screen');
  }

  @override
  Widget build(BuildContext context) {
    final unreadCount = _notificationService.unreadCount;

    return Theme(
      data: AppTheme.lightTheme,
      child: PopScope(
        canPop: false,
        child: NotificationBannerOverlay(
          child: Scaffold(
            appBar: AppBar(
              backgroundColor: const Color(0xFF1B365D),
              elevation: 0,
              automaticallyImplyLeading: false,
              flexibleSpace: Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF1B365D), Color(0xFF2A4A7A)],
                  ),
                ),
              ),
              title: Text(
                'RydMatch',
                style: GoogleFonts.dmSans(
                  fontSize: 18.0,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
              actions: [
                IconButton(
                  icon: const Icon(
                    Icons.camera_alt_outlined,
                    color: Colors.white,
                  ),
                  onPressed: _openCameraToPost,
                  tooltip: 'Take Photo',
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 8.0),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      IconButton(
                        icon: const Icon(
                          Icons.notifications_outlined,
                          color: Colors.white,
                        ),
                        onPressed: _openNotifications,
                        tooltip: 'Notifications',
                      ),
                      if (unreadCount > 0)
                        Positioned(
                          top: 6.0,
                          right: 6.0,
                          child: IgnorePointer(
                            child: Container(
                              constraints: const BoxConstraints(
                                minWidth: 16.0,
                                minHeight: 16.0,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4.0,
                                vertical: 1.0,
                              ),
                              decoration: const BoxDecoration(
                                color: Color(0xFFE85A4F),
                                shape: BoxShape.circle,
                              ),
                              child: Text(
                                unreadCount > 99 ? '99+' : '$unreadCount',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 9.0,
                                  fontWeight: FontWeight.w700,
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            body: ColoredBox(
              color: AppTheme.backgroundLight,
              child: Column(
                children: [
                  _buildProfileReminderBanner(),
                  Expanded(
                    child: IndexedStack(index: 0, children: _screens),
                  ),
                ],
              ),
            ),
            bottomNavigationBar: Padding(
              padding: const EdgeInsets.only(bottom: 0),
              child: CustomBottomBar(
                currentIndex: _currentIndex,
                onTap: (index) {
                  if (index == 1) {
                    Navigator.of(
                      context,
                      rootNavigator: true,
                    ).pushNamed('/matches-screen').then((_) {
                      if (mounted) setState(() => _currentIndex = 0);
                    });
                    setState(() => _currentIndex = 1);
                    return;
                  }
                  if (index == 2) {
                    Navigator.of(
                      context,
                      rootNavigator: true,
                    ).pushNamed('/events-screen').then((_) {
                      if (mounted) setState(() => _currentIndex = 0);
                    });
                    setState(() => _currentIndex = 2);
                    return;
                  }
                  if (index == 3) {
                    _handleProfileTap();
                    return;
                  }
                  if (index == 4) {
                    Navigator.of(
                      context,
                      rootNavigator: true,
                    ).pushNamed('/route-planner-screen').then((_) {
                      if (mounted) setState(() => _currentIndex = 0);
                    });
                    setState(() => _currentIndex = 4);
                    return;
                  }
                  setState(() => _currentIndex = index);
                },
                badgeCounts: const {},
              ),
            ),
          ),
        ),
      ),
    );
  }
}
