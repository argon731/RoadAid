// =====================================================
// INTEGRATION CODE FOR mechanic_request_service.dart
// =====================================================
// Add this import at the top of the file:

import 'mechanic_penalty_service.dart';

// =====================================================
// REPLACE the existing rejectRequest method with this updated version:
// =====================================================

/// Reject a service request with penalty logic
Future<bool> rejectRequest(String? routingId, String requestId, {bool isLocationBased = false, String? reason}) async {
  try {
    _cancelCurrentRequestTimeout();
    
    // Clean up notification tracking for all request types
    _notifiedRequestIds.remove(requestId);
    _currentPendingRequestId = null;

    // Get current mechanic ID
    final mechanicId = _supabase.auth.currentUser?.id;
    if (mechanicId == null) {
      print('❌ No mechanic ID found');
      return false;
    }

    // Apply penalty logic for all request types
    print('⚠️ Applying decline penalty to mechanic: $mechanicId');
    final penaltyResult = await MechanicPenaltyService.instance.handleMechanicDecline(
      mechanicId: mechanicId,
      requestId: requestId,
      declineReason: reason ?? 'Mechanic declined the request',
    );

    if (penaltyResult['success'] != true) {
      print('❌ Failed to apply penalty: ${penaltyResult['message']}');
      // Continue with rejection even if penalty fails
    } else {
      // Check if mechanic was banned
      if (penaltyResult['is_banned'] == true) {
        print('🚫 MECHANIC BANNED: ${penaltyResult['message']}');
        
        // Show ban notification to mechanic
        await _showBanNotification(penaltyResult);
      } else {
        print('⚠️ Penalty applied: ${penaltyResult['message']}');
        print('   Decline count: ${penaltyResult['decline_count']}/3');
        print('   New rating: ${penaltyResult['new_rating']}');
      }
    }

    // Handle location-based requests differently
    if (isLocationBased || routingId == null) {
      print('✅ Location-based request rejected with penalty: $requestId');
      return true;
    }

    // Original routing-based rejection logic
    // Remove this mechanic from routing for this request
    await _supabase
        .from('request_routing')
        .delete()
        .eq('id', routingId);

    // Check if there are other available mechanics for this request
    final otherRoutings = await _supabase
        .from('request_routing')
        .select('id')
        .eq('request_id', requestId);

    if (otherRoutings.isEmpty) {
      // No other mechanics available, notify customer
      await _supabase.from('service_requests').update({
        'status': 'rejected',
        'rejection_reason': reason ?? 'No available mechanics',
        'rejected_at': DateTime.now().toIso8601String(),
      }).eq('id', requestId);

      // Send notification to customer
      await _sendCustomerNotification(requestId, 'no_mechanics_available');
    }

    _currentPendingRequestId = null;
    print('✅ Request rejected successfully with penalty applied: $requestId');
    return true;
  } catch (e) {
    print('❌ Error rejecting request: $e');
    return false;
  }
}

/// Show ban notification to mechanic
Future<void> _showBanNotification(Map<String, dynamic> banInfo) async {
  try {
    final mechanicId = _supabase.auth.currentUser?.id;
    if (mechanicId == null) return;

    final banUntil = banInfo['ban_until'];
    final message = banInfo['message'] ?? 'You have been banned for 24 hours';

    // Create a notification in the database
    await _supabase.from('notifications').insert({
      'user_id': mechanicId,
      'title': '🚫 Account Temporarily Suspended',
      'body': message,
      'type': 'ban_notification',
      'data': {
        'ban_until': banUntil,
        'decline_count': banInfo['decline_count'],
        'reason': 'Exceeded maximum decline limit (3 declines)',
      },
      'read': false,
      'created_at': DateTime.now().toIso8601String(),
    });

    print('📬 Ban notification sent to mechanic');
  } catch (e) {
    print('❌ Error sending ban notification: $e');
  }
}

// =====================================================
// ADD these new helper methods to the service class:
// =====================================================

/// Check if current mechanic is banned before accepting requests
Future<bool> canAcceptRequests() async {
  try {
    final mechanicId = _supabase.auth.currentUser?.id;
    if (mechanicId == null) return false;

    final banStatus = await MechanicPenaltyService.instance.isMechanicBanned(mechanicId);
    return banStatus['can_accept_requests'] == true;
  } catch (e) {
    print('❌ Error checking ban status: $e');
    return false;
  }
}

/// Get penalty warning for current mechanic
Future<String?> getPenaltyWarning() async {
  try {
    final mechanicId = _supabase.auth.currentUser?.id;
    if (mechanicId == null) return null;

    return await MechanicPenaltyService.instance.getPenaltyWarningMessage(mechanicId);
  } catch (e) {
    print('❌ Error getting penalty warning: $e');
    return null;
  }
}

/// Get mechanic decline statistics
Future<Map<String, dynamic>?> getMyDeclineStats() async {
  try {
    final mechanicId = _supabase.auth.currentUser?.id;
    if (mechanicId == null) return null;

    return await MechanicPenaltyService.instance.getMechanicDeclineStats(mechanicId);
  } catch (e) {
    print('❌ Error getting decline stats: $e');
    return null;
  }
}

// =====================================================
// UPDATE the acceptRequest method to check ban status:
// =====================================================

/// Accept a service request (with ban check)
Future<bool> acceptRequest(String routingId, String requestId, {bool isLocationBased = false}) async {
  try {
    // Check if mechanic is banned
    final canAccept = await canAcceptRequests();
    if (!canAccept) {
      print('🚫 Cannot accept request: Mechanic is banned');
      
      // Show error to mechanic
      final banStatus = await MechanicPenaltyService.instance.isMechanicBanned(
        _supabase.auth.currentUser!.id
      );
      
      throw Exception(
        'You are currently banned from accepting requests.\n'
        'Ban expires: ${banStatus['ban_until']}\n'
        'Reason: ${banStatus['ban_reason']}'
      );
    }

    // Continue with original accept logic...
    _cancelCurrentRequestTimeout();
    
    _notifiedRequestIds.remove(requestId);
    _currentPendingRequestId = null;

    final mechanicId = _supabase.auth.currentUser?.id;
    if (mechanicId == null) {
      throw Exception('Not authenticated');
    }

    // ... rest of your existing accept logic ...

    print('✅ Request accepted successfully: $requestId');
    return true;
  } catch (e) {
    print('❌ Error accepting request: $e');
    return false;
  }
}

// =====================================================
// USAGE IN DASHBOARD/UI:
// =====================================================

/*
Example: Show penalty warning in mechanic dashboard

class MechanicDashboard extends StatefulWidget {
  @override
  _MechanicDashboardState createState() => _MechanicDashboardState();
}

class _MechanicDashboardState extends State<MechanicDashboard> {
  String? _penaltyWarning;
  Map<String, dynamic>? _declineStats;

  @override
  void initState() {
    super.initState();
    _loadPenaltyInfo();
  }

  Future<void> _loadPenaltyInfo() async {
    final warning = await MechanicRequestService.instance.getPenaltyWarning();
    final stats = await MechanicRequestService.instance.getMyDeclineStats();
    
    setState(() {
      _penaltyWarning = warning;
      _declineStats = stats;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          // Show penalty warning banner
          if (_penaltyWarning != null)
            Container(
              padding: EdgeInsets.all(16),
              color: Colors.orange.shade100,
              child: Row(
                children: [
                  Icon(Icons.warning_amber, color: Colors.orange.shade700),
                  SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      _penaltyWarning!,
                      style: TextStyle(
                        color: Colors.orange.shade900,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          
          // Show decline statistics
          if (_declineStats != null && _declineStats!['decline_count'] > 0)
            ListTile(
              leading: Icon(Icons.trending_down, color: Colors.red),
              title: Text('Recent Declines'),
              subtitle: Text(
                '${_declineStats!['decline_count']} out of 3 before ban'
              ),
              trailing: Text(
                'Total: ${_declineStats!['total_declines']}',
                style: TextStyle(color: Colors.grey),
              ),
            ),
          
          // Rest of dashboard content...
        ],
      ),
    );
  }
}
*/

// =====================================================
// MONITORING & MAINTENANCE:
// =====================================================

/*
Add to your app initialization or background service:

// Auto-unban check on app startup
Future<void> initializeApp() async {
  // ... other initialization ...
  
  // Trigger auto-unban
  await MechanicPenaltyService.instance.autoUnbanMechanics();
  
  print('✅ App initialized with penalty system');
}

// Periodic auto-unban (every hour)
Timer.periodic(Duration(hours: 1), (timer) async {
  await MechanicPenaltyService.instance.autoUnbanMechanics();
});
*/
