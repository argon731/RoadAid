import 'package:supabase_flutter/supabase_flutter.dart';

/// Service for managing mechanic penalties, bans, and request handling
class MechanicPenaltyService {
  static final MechanicPenaltyService _instance = MechanicPenaltyService._internal();
  static MechanicPenaltyService get instance => _instance;
  MechanicPenaltyService._internal();

  final _supabase = Supabase.instance.client;

  /// Get available mechanics sorted by rating (highest first)
  Future<List<Map<String, dynamic>>> getAvailableMechanics({
    required double customerLat,
    required double customerLng,
    double maxDistanceKm = 50.0,
  }) async {
    try {
      final response = await _supabase.rpc(
        'get_available_mechanics',
        params: {
          'p_customer_lat': customerLat,
          'p_customer_lng': customerLng,
          'p_max_distance_km': maxDistanceKm,
        },
      );

      return List<Map<String, dynamic>>.from(response ?? []);
    } catch (e) {
      print('❌ Error getting available mechanics: $e');
      rethrow;
    }
  }

  /// Check if a mechanic is currently banned
  Future<Map<String, dynamic>> isMechanicBanned(String mechanicId) async {
    try {
      final response = await _supabase.rpc(
        'is_mechanic_banned',
        params: {
          'p_mechanic_id': mechanicId,
        },
      );

      return Map<String, dynamic>.from(response ?? {});
    } catch (e) {
      print('❌ Error checking mechanic ban status: $e');
      return {
        'is_banned': false,
        'can_accept_requests': true,
        'error': e.toString(),
      };
    }
  }

  /// Handle mechanic decline with penalty logic
  /// - Reduces mechanic's rating
  /// - Increments decline_count
  /// - Auto-bans mechanic after 3 declines for 24 hours
  Future<Map<String, dynamic>> handleMechanicDecline({
    required String mechanicId,
    required String requestId,
    String? declineReason,
  }) async {
    try {
      print('🔴 Handling mechanic decline...');
      print('   Mechanic ID: $mechanicId');
      print('   Request ID: $requestId');
      print('   Reason: ${declineReason ?? 'Not specified'}');

      final response = await _supabase.rpc(
        'handle_mechanic_decline',
        params: {
          'p_mechanic_id': mechanicId,
          'p_request_id': requestId,
          'p_decline_reason': declineReason,
        },
      );

      final result = Map<String, dynamic>.from(response ?? {});
      
      if (result['success'] == true) {
        final isBanned = result['is_banned'] ?? false;
        final declineCount = result['decline_count'] ?? 0;
        final newRating = result['new_rating'] ?? 0.0;
        
        print('✅ Decline handled successfully');
        print('   Decline count: $declineCount');
        print('   New rating: $newRating');
        print('   Is banned: $isBanned');
        
        if (isBanned) {
          print('🚫 MECHANIC BANNED FOR 24 HOURS');
          print('   Ban until: ${result['ban_until']}');
        }
      } else {
        print('❌ Decline handling failed: ${result['message']}');
      }

      return result;
    } catch (e) {
      print('❌ Error handling mechanic decline: $e');
      return {
        'success': false,
        'error': e.toString(),
        'message': 'Failed to process decline: $e',
      };
    }
  }

  /// Create a direct mechanic request (sent only to selected mechanic)
  Future<Map<String, dynamic>> createDirectMechanicRequest({
    required String customerId,
    required String mechanicId,
    required Map<String, dynamic> requestData,
  }) async {
    try {
      print('📨 Creating direct mechanic request...');
      print('   Customer ID: $customerId');
      print('   Mechanic ID: $mechanicId');

      // First check if mechanic is banned
      final banStatus = await isMechanicBanned(mechanicId);
      if (banStatus['is_banned'] == true) {
        return {
          'success': false,
          'error': 'mechanic_banned',
          'message': 'Selected mechanic is currently banned and cannot accept requests',
          'ban_info': banStatus,
        };
      }

      final response = await _supabase.rpc(
        'create_direct_mechanic_request',
        params: {
          'p_customer_id': customerId,
          'p_mechanic_id': mechanicId,
          'p_request_data': requestData,
        },
      );

      final result = Map<String, dynamic>.from(response ?? {});
      
      if (result['success'] == true) {
        print('✅ Direct request created successfully');
        print('   Request ID: ${result['request_id']}');
      } else {
        print('❌ Request creation failed: ${result['message']}');
      }

      return result;
    } catch (e) {
      print('❌ Error creating direct mechanic request: $e');
      return {
        'success': false,
        'error': e.toString(),
        'message': 'Failed to create request: $e',
      };
    }
  }

  /// Auto-unban mechanics whose ban period has expired
  /// This should be called periodically or when checking mechanic availability
  Future<List<Map<String, dynamic>>> autoUnbanMechanics() async {
    try {
      final response = await _supabase.rpc('auto_unban_mechanics');
      
      final unbannedMechanics = List<Map<String, dynamic>>.from(response ?? []);
      
      if (unbannedMechanics.isNotEmpty) {
        print('✅ Auto-unbanned ${unbannedMechanics.length} mechanic(s)');
        for (var mechanic in unbannedMechanics) {
          print('   - Mechanic ID: ${mechanic['mechanic_id']}');
          print('     Was banned until: ${mechanic['was_banned_until']}');
        }
      }

      return unbannedMechanics;
    } catch (e) {
      print('❌ Error auto-unbanning mechanics: $e');
      return [];
    }
  }

  /// Get mechanic decline statistics
  Future<Map<String, dynamic>?> getMechanicDeclineStats(String mechanicId) async {
    try {
      final response = await _supabase
          .from('user_profiles')
          .select('decline_count, total_declines, last_decline_at, is_banned, ban_until, ban_reason')
          .eq('id', mechanicId)
          .single();

      return Map<String, dynamic>.from(response);
    } catch (e) {
      print('❌ Error getting mechanic decline stats: $e');
      return null;
    }
  }

  /// Reject request with penalty (wrapper for backward compatibility)
  Future<bool> rejectRequestWithPenalty({
    required String mechanicId,
    required String requestId,
    String? reason,
  }) async {
    final result = await handleMechanicDecline(
      mechanicId: mechanicId,
      requestId: requestId,
      declineReason: reason,
    );

    return result['success'] == true;
  }

  /// Check if mechanic can accept requests (not banned)
  Future<bool> canMechanicAcceptRequests(String mechanicId) async {
    final banStatus = await isMechanicBanned(mechanicId);
    return banStatus['can_accept_requests'] == true;
  }

  /// Get penalty warning message for mechanic
  Future<String?> getPenaltyWarningMessage(String mechanicId) async {
    try {
      final stats = await getMechanicDeclineStats(mechanicId);
      if (stats == null) return null;

      final declineCount = stats['decline_count'] ?? 0;
      final isBanned = stats['is_banned'] ?? false;

      if (isBanned) {
        final banUntil = stats['ban_until'];
        if (banUntil != null) {
          final banDate = DateTime.parse(banUntil);
          final remainingHours = banDate.difference(DateTime.now()).inHours;
          return '🚫 You are currently banned from accepting requests.\n'
                 'Ban expires in $remainingHours hours.';
        }
        return '🚫 You are currently banned from accepting requests.';
      }

      if (declineCount == 1) {
        return '⚠️ Warning: You have declined 1 request. '
               'After 3 declines, you will be banned for 24 hours.';
      } else if (declineCount == 2) {
        return '⚠️ FINAL WARNING: You have declined 2 requests. '
               'One more decline will result in a 24-hour ban!';
      }

      return null;
    } catch (e) {
      print('❌ Error getting penalty warning: $e');
      return null;
    }
  }

  /// Stream for monitoring mechanic ban status changes
  Stream<Map<String, dynamic>> watchMechanicBanStatus(String mechanicId) {
    return _supabase
        .from('user_profiles')
        .stream(primaryKey: ['id'])
        .eq('id', mechanicId)
        .map((data) {
          if (data.isEmpty) return {};
          final profile = data.first;
          return {
            'is_banned': profile['is_banned'] ?? false,
            'ban_until': profile['ban_until'],
            'decline_count': profile['decline_count'] ?? 0,
            'total_declines': profile['total_declines'] ?? 0,
          };
        });
  }
}
