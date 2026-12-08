import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Centralized analytics service with selective dual-logging.
///
/// **Firebase Analytics** receives privacy-minimized, aggregated data for
/// marketing intelligence. No user IDs, names, emails, phone numbers,
/// private messages, or precise GPS coordinates are sent to Firebase.
/// Note: Firebase Analytics is not fully anonymous — it collects
/// app-instance identifiers and automatic device/usage data. Custom
/// payloads are privacy-minimized, not anonymized.
///
/// **Supabase** receives full operational records with user IDs and
/// contextual data for business intelligence, reporting, and audit.
///
/// All public methods are non-blocking (fire-and-forget). Analytics
/// must never delay user actions, safety features, or realtime
/// functionality. Each call has a 3-second timeout and graceful
/// error handling.
class AnalyticsService {
  AnalyticsService._();

  static final AnalyticsService instance = AnalyticsService._();

  // ── Platform availability ──────────────────────────────

  bool get _firebaseAvailable {
    if (kIsWeb) return false;
    if (defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      return false;
    }
    return Firebase.apps.isNotEmpty;
  }

  // ── Core routing (internal, never called directly) ────

  /// Converts Boolean values to integers (1/0) for Firebase compatibility.
  Map<String, Object> _sanitizeForFirebase(Map<String, Object>? params) {
    if (params == null) return {};
    final sanitized = <String, Object>{};
    params.forEach((key, value) {
      if (value is bool) {
        sanitized[key] = value ? 1 : 0;
      } else {
        sanitized[key] = value;
      }
    });
    return sanitized;
  }

  /// Logs to Firebase Analytics only (internal).
  Future<void> _logFirebaseOnly(
    String name, {
    Map<String, Object>? parameters,
  }) async {
    try {
      if (!_firebaseAvailable) return;
      final sanitized = _sanitizeForFirebase(parameters);
      await FirebaseAnalytics.instance
          .logEvent(name: name, parameters: sanitized)
          .timeout(const Duration(seconds: 3));
    } catch (e) {
      debugPrint('Analytics [Firebase] failed - $name: $e');
    }
  }

  /// Logs to Supabase only (internal).
  Future<void> _logSupabaseOnly(
    String eventType, {
    Map<String, dynamic>? data,
  }) async {
    try {
      final client = Supabase.instance.client;
      final user = client.auth.currentUser;
      if (user == null) return;
      await client.from('analytics_events').insert({
        'user_id': user.id,
        'event_type': eventType,
        'event_data': data ?? {},
      }).timeout(const Duration(seconds: 3));
    } catch (e) {
      debugPrint('Analytics [Supabase] failed - $eventType: $e');
    }
  }

  /// Logs to both platforms with differentiated payloads (internal).
  Future<void> _logBoth(
    String name, {
    Map<String, Object>? firebaseParams,
    Map<String, dynamic>? supabaseData,
  }) async {
    await Future.wait([
      _logFirebaseOnly(name, parameters: firebaseParams),
      _logSupabaseOnly(name, data: supabaseData),
    ]);
  }

  // ── Public API ─────────────────────────────────────────
  // Analytics methods return Futures.

  Future<void> logProfileCreated() =>
      _logBoth('profile_created');

  /// Profile updated — Supabase only (operational record).
  Future<void> logProfileUpdated() =>
      _logSupabaseOnly('profile_updated');

  Future<void> logRegistrationCompleted({
    required bool referralCodeEntered,
    required bool referralApplied,
  }) =>
      _logBoth('registration_completed',
          firebaseParams: {
            'referral_code_entered': referralCodeEntered,
            'referral_applied': referralApplied,
          },
          supabaseData: {
            'referral_code_entered': referralCodeEntered,
            'referral_applied': referralApplied,
          });

  Future<void> logProfileSetupStarted({required int totalSteps}) =>
      _logBoth('profile_setup_started',
          firebaseParams: {'total_steps': totalSteps},
          supabaseData: {'total_steps': totalSteps});

  Future<void> logProfileSetupStepViewed({
    required int stepIndex,
    required String stepName,
    required int totalSteps,
  }) =>
      _logBoth('profile_setup_step_viewed',
          firebaseParams: {
            'step_index': stepIndex,
            'step_number': stepIndex + 1,
            'total_steps': totalSteps,
          },
          supabaseData: {
            'step_index': stepIndex,
            'step_number': stepIndex + 1,
            'step_name': stepName,
            'total_steps': totalSteps,
          });

  Future<void> logProfileSetupStepCompleted({
    required int stepIndex,
    required String stepName,
    required int totalSteps,
  }) =>
      _logBoth('profile_setup_step_completed',
          firebaseParams: {
            'step_index': stepIndex,
            'step_number': stepIndex + 1,
            'total_steps': totalSteps,
          },
          supabaseData: {
            'step_index': stepIndex,
            'step_number': stepIndex + 1,
            'step_name': stepName,
            'total_steps': totalSteps,
          });

  Future<void> logProfileSetupSkipped({
    required int stepIndex,
    required String stepName,
    required int totalSteps,
  }) =>
      _logBoth('profile_setup_skipped',
          firebaseParams: {
            'step_index': stepIndex,
            'step_number': stepIndex + 1,
            'total_steps': totalSteps,
          },
          supabaseData: {
            'step_index': stepIndex,
            'step_number': stepIndex + 1,
            'step_name': stepName,
            'total_steps': totalSteps,
          });

  Future<void> logSwipe({
    required String direction,
    required String swipedUserId,
    String? swipedUserName,
  }) {
    final eventType = direction == 'right'
        ? 'swipe_right'
        : direction == 'top'
            ? 'super_like'
            : 'swipe_left';
    return _logBoth(eventType,
        firebaseParams: {'direction': direction},
        supabaseData: {
          'swiped_user_id': swipedUserId,
          if (swipedUserName != null) 'swiped_user_name': swipedUserName,
        });
  }

  Future<void> logMatchCreated({required String matchedUserId}) =>
      _logBoth('match_created',
          firebaseParams: {},
          supabaseData: {'matched_user_id': matchedUserId});

  Future<void> logMessageSent({String? conversationId}) =>
      _logBoth('message_sent',
          firebaseParams: {},
          supabaseData: {
            if (conversationId != null) 'conversation_id': conversationId,
          });

  Future<void> logRideGroupCreated({
    required String groupId,
    required int inviteeCount,
    required bool hasPlannedRoute,
    String? rideCommunity,
    bool isOpenRide = false,
  }) =>
      _logBoth('ride_group_created',
          firebaseParams: {
            'invitee_count': inviteeCount,
            'has_planned_route': hasPlannedRoute,
            'is_open_ride': isOpenRide,
          },
          supabaseData: {
            'group_id': groupId,
            'invitee_count': inviteeCount,
            'has_planned_route': hasPlannedRoute,
            'is_open_ride': isOpenRide,
            if (rideCommunity != null)
              'ride_community': rideCommunity,
          });

  Future<void> logRideGroupJoined({required String groupId}) =>
      _logBoth('ride_group_joined',
          firebaseParams: {},
          supabaseData: {'group_id': groupId});

  Future<void> logLiveRideStarted({
    required String sessionId,
    String? rideGroupId,
  }) =>
      _logBoth('live_ride_started',
          firebaseParams: {},
          supabaseData: {
            'session_id': sessionId,
            if (rideGroupId != null) 'ride_group_id': rideGroupId,
          });

  Future<void> logLiveRideJoined({
    required String sessionId,
    String? rideGroupId,
    required bool reusedExistingSession,
  }) =>
      _logBoth('live_ride_joined',
          firebaseParams: {
            'reused_existing_session': reusedExistingSession,
          },
          supabaseData: {
            'session_id': sessionId,
            if (rideGroupId != null) 'ride_group_id': rideGroupId,
            'reused_existing_session': reusedExistingSession,
          });

  /// SOS — Supabase only (operational record with GPS).
  /// Non-blocking: never delays safety functionality.
  Future<void> logSosTriggered({double? latitude, double? longitude}) =>
      _logSupabaseOnly('sos_triggered', data: {
        if (latitude != null) 'latitude': latitude,
        if (longitude != null) 'longitude': longitude,
        'triggered_at': DateTime.now().toIso8601String(),
      });

  /// Discovery tab became visible — Firebase only (marketing engagement).
  Future<void> discoveryViewed() =>
      _logFirebaseOnly('discovery_viewed');

  /// Open Ride details viewed — Firebase only (marketing engagement).
  Future<void> openRideViewed() =>
      _logFirebaseOnly('open_ride_viewed');

  /// Open Ride successfully joined — Firebase only.
  /// Supabase already records this via join_open_ride RPC.
  Future<void> openRideJoined() =>
      _logFirebaseOnly('open_ride_joined');

  /// Invite share sheet opened — Firebase only.
  /// We cannot confirm the invitation was actually sent (native share sheet
  /// doesn't report delivery), so we use 'invite_share_opened' not 'invite_sent'.
  Future<void> inviteShareOpened() =>
      _logFirebaseOnly('invite_share_opened');

  /// Ride completed — dual-logged.
  /// Firebase: privacy-minimized marketing engagement data.
  // Use unawaited() at call sites to avoid delaying user actions.
  // Each logging destination handles its own errors and timeout.
  /// Supabase: full record with session ID (operational: ride history).
  /// Only called when a ride is explicitly completed (not cancelled/abandoned).
  Future<void> logRideCompleted({String? sessionId}) =>
      _logBoth('ride_completed',
          firebaseParams: {},
          supabaseData: {
            if (sessionId != null) 'session_id': sessionId,
            'completed_at': DateTime.now().toIso8601String(),
          });

  /// Premium conversion — distinguishes paid vs free vs restored.
  /// [source] should be one of: 'paid_subscription', 'beta_premium',
  /// 'restored_subscription', 'renewed_subscription'.
  /// Premium conversion
  /// [source] should be one of: 'paid_subscription', 'beta_premium',
  /// 'restored_subscription', 'renewed_subscription'.
  Future<void> logPremiumConverted({
    String? plan,
    required String source,
  }) =>
      _logBoth('premium_converted',
          firebaseParams: {
            if (plan != null) 'plan': plan,
            'conversion_source': source,
          },
          supabaseData: {
            if (plan != null) 'plan': plan,
            'conversion_source': source,
            'converted_at': DateTime.now().toIso8601String(),
          });

  Future<void> logPremiumScreenView() =>
      _logBoth('premium_screen_view');

  Future<void> logPremiumSubscribeStarted({
    required bool betaUnlockEnabled,
    String? price,
    String? currencyCode,
  }) =>
      _logBoth('premium_subscribe_started',
          firebaseParams: {
            'beta_unlock_enabled': betaUnlockEnabled,
            if (price != null) 'price': price,
            if (currencyCode != null) 'currency_code': currencyCode,
          },
          supabaseData: {
            'beta_unlock_enabled': betaUnlockEnabled,
            if (price != null) 'price': price,
            if (currencyCode != null) 'currency_code': currencyCode,
          });

  Future<void> logPremiumPurchaseResult({
    required String status,
    required String source,
    String? productId,
    String? price,
    String? currencyCode,
    String? errorCode,
  }) =>
      _logBoth('premium_purchase_result',
          firebaseParams: {
            'status': status,
            'source': source,
          },
          supabaseData: {
            'status': status,
            'source': source,
            if (productId != null) 'product_id': productId,
            if (price != null) 'price': price,
            if (currencyCode != null) 'currency_code': currencyCode,
            if (errorCode != null) 'error_code': errorCode,
          });
}