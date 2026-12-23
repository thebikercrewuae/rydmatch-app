import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Centralized analytics service.
/// Firebase Analytics is temporarily disabled (iOS 27 compatibility).
/// Supabase analytics continue working normally.

class AnalyticsService {
  AnalyticsService._();

  static final AnalyticsService instance = AnalyticsService._();

  // â”€â”€ Core routing (internal) â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

  /// Firebase Analytics â€” temporarily disabled.
  Future<void> _logFirebaseOnly(
    String name, {
    Map<String, Object>? parameters,
  }) async {
    return;
  }

  /// Supabase only (internal).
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

  /// Logs to both Firebase (no-op) and Supabase.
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

  // â”€â”€ Public API â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

  Future<void> logProfileCreated() =>
      _logBoth('profile_created');

  /// Profile updated â€” Supabase only (operational record).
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
            ? 'swipe_super'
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

  /// SOS â€” Supabase only (operational record with GPS).
  Future<void> logSosTriggered({double? latitude, double? longitude}) =>
      _logSupabaseOnly('sos_triggered', data: {
        if (latitude != null) 'latitude': latitude,
        if (longitude != null) 'longitude': longitude,
        'triggered_at': DateTime.now().toIso8601String(),
      });

  /// Discovery tab became visible â€” Firebase only (marketing engagement).
  Future<void> discoveryViewed() =>
      _logFirebaseOnly('discovery_viewed');

  /// Open Ride details viewed â€” Firebase only (marketing engagement).
  Future<void> openRideViewed() =>
      _logFirebaseOnly('open_ride_viewed');

  /// Open Ride joined â€” Firebase only.
  Future<void> openRideJoined() =>
      _logFirebaseOnly('open_ride_joined');

  /// Invite sent â€” Firebase only.
  Future<void> inviteSent() =>
      _logFirebaseOnly('invite_sent');

  /// Invite share sheet opened â€” Firebase only (cannot confirm actual send).
  Future<void> inviteShareOpened() =>
      _logFirebaseOnly('invite_share_opened');

  /// Ride completed â€” both Firebase and Supabase.
  Future<void> logRideCompleted({required String sessionId}) =>
      _logBoth('ride_completed',
          firebaseParams: {},
          supabaseData: {
            'session_id': sessionId,
            'completed_at': DateTime.now().toIso8601String(),
          });

  /// Premium conversion â€” distinguishes paid vs free vs restored.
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