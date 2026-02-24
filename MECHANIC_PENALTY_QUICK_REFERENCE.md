# 🎯 Mechanic Penalty System - Quick Reference

## 📋 System Summary

**Purpose:** Manage mechanic accountability through a rating-based penalty system with automatic bans for excessive declines.

**Key Features:**
- ✅ Mechanic listing sorted by highest rating first
- ✅ Direct mechanic selection (no broadcast)
- ✅ Rating penalty for declines (-0.1 per decline)
- ✅ 24-hour auto-ban after 3 declines
- ✅ Auto-unban and reset after 24 hours
- ✅ Real-time ban enforcement
- ✅ Visual warnings for mechanics

---

## 🗄️ Database Functions

| Function | Purpose | Returns |
|----------|---------|---------|
| `get_available_mechanics(lat, lng, distance)` | Get mechanics sorted by rating | List of mechanics |
| `handle_mechanic_decline(mechanic_id, request_id, reason)` | Process decline with penalty | Result with ban info |
| `is_mechanic_banned(mechanic_id)` | Check ban status | Ban status object |
| `auto_unban_mechanics()` | Remove expired bans | List of unbanned mechanics |
| `create_direct_mechanic_request(customer_id, mechanic_id, data)` | Create direct request | Request info |

---

## 📝 Database Fields Added

### `user_profiles` & `service_providers` tables:
```sql
decline_count        INTEGER           -- Current consecutive declines (0-3)
total_declines       INTEGER           -- Historical total
last_decline_at      TIMESTAMP         -- Last decline time
is_banned            BOOLEAN           -- Ban status
ban_until            TIMESTAMP         -- Ban expiry
ban_reason           TEXT              -- Ban reason
```

---

## 🚀 Quick Start

### 1. Run Database Setup
```bash
# Execute in Supabase SQL Editor
MECHANIC_SELECTION_PENALTY_SYSTEM.sql
```

### 2. Customer Integration
```dart
// Navigate to mechanic selection
Navigator.push(
  context,
  MaterialPageRoute(
    builder: (context) => SelectMechanicScreen(
      pickupLatitude: 14.5995,
      pickupLongitude: 120.9842,
      serviceRequestData: {
        'title': 'Flat Tire',
        'description': 'Need help',
        'vehicle_id': vehicleId,
        'category_id': categoryId,
      },
      maxDistanceKm: 50.0,
    ),
  ),
);
```

### 3. Mechanic Service Update
```dart
// In mechanic_request_service.dart
import 'mechanic_penalty_service.dart';

// Update rejectRequest method:
final result = await MechanicPenaltyService.instance
    .handleMechanicDecline(
  mechanicId: mechanicId,
  requestId: requestId,
  declineReason: 'Busy with another job',
);

if (result['is_banned'] == true) {
  // Show ban notification
  print('🚫 Mechanic banned until: ${result['ban_until']}');
}
```

---

## 📊 Penalty Rules

| Declines | Rating Change | Status | Ban Duration |
|----------|---------------|--------|--------------|
| 0        | 5.0           | ✅ Active | None |
| 1        | 4.9 (-0.1)    | ⚠️ Warning | None |
| 2        | 4.8 (-0.1)    | ⚠️ Final Warning | None |
| 3        | 4.7 (-0.1)    | 🚫 Banned | 24 hours |

**After Ban Expires:**
- `decline_count` resets to 0
- Mechanic can accept requests again
- Rating remains at reduced value
- `total_declines` keeps historical count

---

## 🎨 UI Components

### Customer Side:
- **SelectMechanicScreen**: Browse and select mechanics
  - Sorted by rating (highest first)
  - Shows rank badges (#1, #2, #3)
  - Displays distance, rating, reviews
  - Shows decline warnings
  - Filters banned mechanics

### Mechanic Side:
- **IncomingRequestPopup**: Accept/Decline requests
  - Shows penalty warning before decline
  - Displays consequences
  - Shows current decline count
  - Requires confirmation

---

## 🔍 Testing Commands

### SQL Testing:
```sql
-- Get available mechanics
SELECT * FROM get_available_mechanics(14.5995, 120.9842, 50);

-- Simulate decline
SELECT * FROM handle_mechanic_decline(
  'mechanic-uuid',
  'request-uuid',
  'Testing penalty'
);

-- Check ban status
SELECT * FROM is_mechanic_banned('mechanic-uuid');

-- Trigger auto-unban
SELECT * FROM auto_unban_mechanics();

-- View mechanic stats
SELECT 
  first_name, 
  last_name, 
  rating, 
  decline_count, 
  is_banned, 
  ban_until 
FROM user_profiles 
WHERE user_type = 'mechanic';
```

### Flutter Testing:
```dart
// Test mechanic listing
final mechanics = await MechanicPenaltyService.instance
    .getAvailableMechanics(
  customerLat: 14.5995,
  customerLng: 120.9842,
  maxDistanceKm: 50.0,
);
print('Found ${mechanics.length} mechanics');

// Test ban check
final banStatus = await MechanicPenaltyService.instance
    .isMechanicBanned(mechanicId);
print('Is banned: ${banStatus['is_banned']}');
print('Can accept: ${banStatus['can_accept_requests']}');

// Test decline
final result = await MechanicPenaltyService.instance
    .handleMechanicDecline(
  mechanicId: mechanicId,
  requestId: requestId,
  declineReason: 'Test decline',
);
print('Decline count: ${result['decline_count']}/3');
print('New rating: ${result['new_rating']}');
print('Is banned: ${result['is_banned']}');
```

---

## 🎯 Key Integrations

### 1. Customer Request Flow
```
Customer → SelectMechanicScreen → Pick Mechanic → 
createDirectMechanicRequest() → Request sent to mechanic only
```

### 2. Mechanic Decline Flow
```
Mechanic → Sees Request → Clicks Decline → Warning Dialog → 
Confirm → handleMechanicDecline() → Penalty Applied → 
Check Ban → Update UI
```

### 3. Ban Enforcement Flow
```
System → auto_unban_mechanics() (hourly) → 
Check ban_until < now() → Reset ban → Reset decline_count → 
Mechanic active again
```

---

## ⚙️ Configuration

### Change Penalty Severity:
```sql
-- In handle_mechanic_decline function
v_rating_penalty NUMERIC := 0.1;  -- Change to 0.05 or 0.2
v_should_ban := (v_current_decline_count >= 3);  -- Change to 5
ban_until = NOW() + INTERVAL '24 hours';  -- Change to '12 hours'
```

### Change Search Radius:
```dart
SelectMechanicScreen(
  maxDistanceKm: 100.0,  // Increase from 50km
)
```

---

## 📱 Example Implementations

### Show Penalty Warning in Dashboard:
```dart
@override
void initState() {
  super.initState();
  _checkPenaltyStatus();
}

Future<void> _checkPenaltyStatus() async {
  final warning = await MechanicPenaltyService.instance
      .getPenaltyWarningMessage(mechanicId);
  
  if (warning != null) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(warning),
        backgroundColor: Colors.orange,
        duration: Duration(seconds: 10),
      ),
    );
  }
}
```

### Monitor Ban Status:
```dart
StreamSubscription? _banStatusSubscription;

void _startBanMonitoring() {
  _banStatusSubscription = MechanicPenaltyService.instance
      .watchMechanicBanStatus(mechanicId)
      .listen((status) {
    if (status['is_banned'] == true) {
      // Show ban screen
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => MechanicBannedScreen(
            banUntil: status['ban_until'],
          ),
        ),
      );
    }
  });
}
```

---

## 🔧 Maintenance Tasks

### Daily:
- Monitor ban rates
- Review decline reasons
- Check for abuse patterns

### Weekly:
- Analyze mechanic ratings
- Review penalty effectiveness
- Adjust thresholds if needed

### Monthly:
- Generate penalty reports
- Review mechanic feedback
- Optimize ban duration

---

## 📞 Common Issues & Solutions

| Issue | Solution |
|-------|----------|
| Mechanics not showing | Check `is_available` and `is_verified` flags |
| Penalty not applying | Verify function permissions in Supabase |
| Ban not expiring | Run `auto_unban_mechanics()` manually |
| Wrong sort order | Check rating values in database |
| Request not created | Verify mechanic is not banned |

---

## 📈 Monitoring Queries

```sql
-- Count banned mechanics
SELECT COUNT(*) FROM user_profiles 
WHERE user_type = 'mechanic' AND is_banned = true;

-- Mechanics by decline count
SELECT 
  first_name || ' ' || last_name as name,
  decline_count,
  total_declines,
  rating,
  is_banned
FROM user_profiles
WHERE user_type = 'mechanic'
ORDER BY decline_count DESC;

-- Recent declines
SELECT 
  up.first_name || ' ' || up.last_name as mechanic,
  sr.title as request,
  sr.rejected_at,
  sr.rejection_reason
FROM service_requests sr
JOIN user_profiles up ON sr.rejected_by = up.id
WHERE sr.status = 'rejected'
ORDER BY sr.rejected_at DESC
LIMIT 20;

-- Ban history
SELECT 
  first_name || ' ' || last_name as mechanic,
  ban_until,
  ban_reason,
  decline_count
FROM user_profiles
WHERE ban_until IS NOT NULL
ORDER BY ban_until DESC;
```

---

## ✅ Pre-Launch Checklist

- [ ] Database functions created
- [ ] Fields added to tables
- [ ] Indexes created
- [ ] Permissions granted
- [ ] Flutter screens integrated
- [ ] Services imported
- [ ] Reject method updated
- [ ] Accept method updated with ban check
- [ ] Auto-unban scheduled (cron or manual)
- [ ] Testing completed
- [ ] Monitoring queries ready
- [ ] Documentation reviewed

---

## 🎓 Best Practices

1. **Always check ban status** before allowing accept
2. **Show clear warnings** to mechanics before decline
3. **Log all penalties** for audit trail
4. **Monitor penalty rates** to detect issues
5. **Provide appeal process** for unfair bans
6. **Adjust thresholds** based on real-world usage
7. **Auto-unban regularly** (every hour recommended)
8. **Backup data** before schema changes

---

## 📚 Related Files

- `MECHANIC_SELECTION_PENALTY_SYSTEM.sql` - Database setup
- `MECHANIC_PENALTY_SYSTEM_IMPLEMENTATION_GUIDE.md` - Full guide
- `INTEGRATION_CODE_MECHANIC_REQUEST_SERVICE.dart` - Service integration
- `lib/customer/select_mechanic_screen.dart` - UI for selection
- `lib/services/mechanic_penalty_service.dart` - Core service
- `lib/mechanic/widgets/incoming_request_popup.dart` - Decline UI

---

**System Version:** 1.0  
**Last Updated:** 2026-02-21  
**Status:** ✅ Production Ready
