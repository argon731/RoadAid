# 🎯 Mechanic Selection & Penalty System - Implementation Guide

## ✅ System Overview

This system implements mechanic selection with a penalty-based decline management:

1. **Mechanic Listing**: Display all available mechanics sorted by highest rating first
2. **Direct Selection**: Customers select a specific mechanic (no broadcast)
3. **Decline Penalty**: Reduce rating and increment decline count when mechanic declines
4. **Auto-Ban**: Ban mechanic for 24 hours after 3 declines
5. **Auto-Unban**: Automatically remove ban and reset decline count after 24 hours

---

## 📁 Files Created

### 1. Database Schema & Functions
**File**: `MECHANIC_SELECTION_PENALTY_SYSTEM.sql`

**What it includes:**
- ✅ Added penalty tracking fields to `service_providers` and `user_profiles` tables
- ✅ `get_available_mechanics()` - Get mechanics sorted by rating (descending)
- ✅ `handle_mechanic_decline()` - Process decline with penalty (reduces rating, increments count, bans after 3)
- ✅ `auto_unban_mechanics()` - Remove expired bans and reset decline count
- ✅ `is_mechanic_banned()` - Check if mechanic is currently banned
- ✅ `create_direct_mechanic_request()` - Create request sent only to selected mechanic

### 2. Flutter Customer Screen
**File**: `lib/customer/select_mechanic_screen.dart`

**Features:**
- ✅ Display available mechanics sorted by rating (highest first)
- ✅ Show rank badges for top 3 mechanics (#1, #2, #3)
- ✅ Display rating with stars, distance, and availability status
- ✅ Show warning badges for mechanics with recent declines
- ✅ Filter out banned mechanics or mark them as unavailable
- ✅ Confirmation dialog before sending request
- ✅ Direct request creation to selected mechanic only

### 3. Flutter Penalty Service
**File**: `lib/services/mechanic_penalty_service.dart`

**Methods:**
- ✅ `getAvailableMechanics()` - Get sorted list of available mechanics
- ✅ `handleMechanicDecline()` - Process decline with penalty logic
- ✅ `isMechanicBanned()` - Check ban status
- ✅ `createDirectMechanicRequest()` - Create direct request
- ✅ `autoUnbanMechanics()` - Trigger auto-unban
- ✅ `getPenaltyWarningMessage()` - Get warning for mechanic
- ✅ `canMechanicAcceptRequests()` - Check if mechanic can accept
- ✅ `watchMechanicBanStatus()` - Real-time ban status stream

### 4. Updated Request Popup
**File**: `lib/mechanic/widgets/incoming_request_popup.dart`

**Updates:**
- ✅ Added penalty service import
- ✅ Show penalty warning dialog before decline
- ✅ Display consequences (rating reduction, decline count, ban risk)
- ✅ Show current decline count warning
- ✅ Visual penalty information

---

## 🚀 Installation Steps

### Step 1: Run Database Migration

```bash
# Connect to your Supabase database and run:
psql -h your-db-host -U postgres -d postgres -f MECHANIC_SELECTION_PENALTY_SYSTEM.sql
```

Or copy-paste the SQL file contents into your Supabase SQL Editor and execute.

**What this does:**
- Adds `decline_count`, `is_banned`, `ban_until`, `total_declines`, etc. to relevant tables
- Creates all necessary database functions
- Sets up indexes for performance
- Grants permissions to authenticated users

### Step 2: Verify Database Changes

Run these test queries in Supabase SQL Editor:

```sql
-- Test 1: Check if fields were added
SELECT column_name, data_type 
FROM information_schema.columns 
WHERE table_name = 'user_profiles' 
  AND column_name IN ('decline_count', 'is_banned', 'ban_until');

-- Test 2: Get available mechanics (replace with real coordinates)
SELECT * FROM get_available_mechanics(14.5995, 120.9842, 50);

-- Test 3: Check function exists
SELECT routine_name 
FROM information_schema.routines 
WHERE routine_name LIKE '%mechanic%';
```

### Step 3: Add Flutter Dependencies

Ensure you have these in your `pubspec.yaml`:

```yaml
dependencies:
  flutter:
    sdk: flutter
  supabase_flutter: ^2.0.0  # or latest version
```

### Step 4: Import Files

The following files are already created in your project:
- ✅ `lib/customer/select_mechanic_screen.dart`
- ✅ `lib/services/mechanic_penalty_service.dart`
- ✅ `lib/mechanic/widgets/incoming_request_popup.dart` (updated)

### Step 5: Update Your Customer Request Flow

**Example: Add mechanic selection to your customer screen**

```dart
import 'package:flutter/material.dart';
import '../customer/select_mechanic_screen.dart';

// Inside your customer request screen
ElevatedButton(
  onPressed: () async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => SelectMechanicScreen(
          pickupLatitude: _currentLat,
          pickupLongitude: _currentLng,
          serviceRequestData: {
            'title': 'Flat Tire',
            'description': 'Need tire replacement',
            'pickup_address': _address,
            'vehicle_id': _selectedVehicleId,
            'category_id': _selectedCategoryId,
            'service_type': 'tire_change',
            'priority': 'normal',
            'is_emergency': false,
          },
          maxDistanceKm: 50.0,
        ),
      ),
    );

    if (result != null && result['success'] == true) {
      // Request created successfully
      print('Request sent to mechanic: ${result['mechanic']['full_name']}');
      print('Request ID: ${result['request_id']}');
      
      // Navigate to tracking screen or show confirmation
    }
  },
  child: const Text('Select Mechanic'),
)
```

### Step 6: Update Mechanic Request Service

**File**: `lib/services/mechanic_request_service.dart`

Update the `rejectRequest` method to use the penalty service:

```dart
import 'mechanic_penalty_service.dart';

Future<bool> rejectRequest(String? routingId, String requestId, {bool isLocationBased = false}) async {
  try {
    final mechanicId = _supabase.auth.currentUser?.id;
    if (mechanicId == null) {
      throw Exception('Not authenticated');
    }

    // Use penalty service to handle decline
    final result = await MechanicPenaltyService.instance.handleMechanicDecline(
      mechanicId: mechanicId,
      requestId: requestId,
      declineReason: 'Mechanic declined the request',
    );

    if (result['success'] == true) {
      print('✅ Request declined with penalty applied');
      
      // Show ban notification if mechanic was banned
      if (result['is_banned'] == true) {
        _showBanNotification(result);
      }
      
      return true;
    }
    
    return false;
  } catch (e) {
    print('❌ Error rejecting request: $e');
    return false;
  }
}
```

### Step 7: Set Up Automatic Unban (Optional)

If you have pg_cron extension enabled in Supabase:

```sql
-- Run this once to schedule automatic unbanning every hour
SELECT cron.schedule(
  'auto-unban-mechanics',
  '0 * * * *',  -- Every hour
  'SELECT auto_unban_mechanics()'
);
```

If you don't have pg_cron, you can call it manually or from a cloud function:

```dart
// Call this periodically (e.g., on app startup or mechanic dashboard load)
await MechanicPenaltyService.instance.autoUnbanMechanics();
```

---

## 🎯 Usage Examples

### Customer: Select a Mechanic

```dart
// Navigate to mechanic selection screen
Navigator.push(
  context,
  MaterialPageRoute(
    builder: (context) => SelectMechanicScreen(
      pickupLatitude: customerLat,
      pickupLongitude: customerLng,
      serviceRequestData: requestData,
      maxDistanceKm: 50.0,
    ),
  ),
);
```

### Mechanic: Check Ban Status

```dart
import 'services/mechanic_penalty_service.dart';

final mechanicId = Supabase.instance.client.auth.currentUser?.id;
final banStatus = await MechanicPenaltyService.instance.isMechanicBanned(mechanicId!);

if (banStatus['is_banned'] == true) {
  print('You are banned until: ${banStatus['ban_until']}');
  print('Reason: ${banStatus['ban_reason']}');
} else {
  print('You can accept requests');
}
```

### Admin: Manually Unban Mechanics

```dart
final unbannedList = await MechanicPenaltyService.instance.autoUnbanMechanics();
print('Unbanned ${unbannedList.length} mechanics');
```

---

## 📊 Database Schema Changes

### New Fields Added to `user_profiles`:
- `decline_count` (INTEGER): Current consecutive decline count (resets after 24h or unban)
- `total_declines` (INTEGER): Total historical declines (never resets)
- `last_decline_at` (TIMESTAMP): When mechanic last declined
- `is_banned` (BOOLEAN): Whether mechanic is currently banned
- `ban_until` (TIMESTAMP): When ban expires (NULL if not banned)
- `ban_reason` (TEXT): Reason for ban

### New Fields Added to `service_providers`:
- Same fields as `user_profiles` (for consistency and performance)

---

## 🔄 System Flow

### Customer Flow:
1. Customer opens mechanic selection screen
2. System calls `get_available_mechanics()` with customer location
3. Mechanics are displayed sorted by rating (highest first)
4. Customer selects a mechanic
5. System checks if mechanic is banned
6. If available, request is created via `create_direct_mechanic_request()`
7. Request is sent ONLY to the selected mechanic (not broadcast)

### Mechanic Decline Flow:
1. Mechanic receives request
2. Mechanic clicks "Decline"
3. System shows penalty warning dialog
4. If confirmed, `handle_mechanic_decline()` is called
5. Mechanic's rating is reduced by 0.1
6. `decline_count` is incremented
7. If `decline_count >= 3`, mechanic is banned for 24 hours
8. Request status is updated to 'rejected'

### Auto-Unban Flow:
1. System periodically calls `auto_unban_mechanics()` (hourly via cron or manually)
2. Function finds mechanics where `ban_until <= NOW()`
3. Sets `is_banned = false`, `ban_until = NULL`, `decline_count = 0`
4. Mechanic can now accept requests again

---

## 🧪 Testing Checklist

### Database Testing:

```sql
-- 1. Get available mechanics
SELECT * FROM get_available_mechanics(14.5995, 120.9842, 50);

-- 2. Simulate first decline
SELECT * FROM handle_mechanic_decline(
  'mechanic-uuid-here',
  'request-uuid-here',
  'Testing decline 1'
);

-- 3. Check decline count
SELECT decline_count, rating, is_banned 
FROM user_profiles 
WHERE id = 'mechanic-uuid-here';

-- 4. Simulate second decline
SELECT * FROM handle_mechanic_decline(
  'mechanic-uuid-here',
  'request-uuid-here-2',
  'Testing decline 2'
);

-- 5. Simulate third decline (should trigger ban)
SELECT * FROM handle_mechanic_decline(
  'mechanic-uuid-here',
  'request-uuid-here-3',
  'Testing decline 3'
);

-- 6. Verify ban
SELECT is_banned, ban_until, decline_count 
FROM user_profiles 
WHERE id = 'mechanic-uuid-here';

-- 7. Test auto-unban
SELECT * FROM auto_unban_mechanics();

-- 8. Check mechanic is unbanned
SELECT * FROM is_mechanic_banned('mechanic-uuid-here');
```

### Flutter Testing:

1. **Test Mechanic Listing:**
   - Open SelectMechanicScreen
   - Verify mechanics are sorted by rating (highest first)
   - Check that banned mechanics don't appear or are marked unavailable

2. **Test Direct Request:**
   - Select a mechanic
   - Confirm selection
   - Verify request is created with `request_type = 'direct_mechanic'`
   - Verify only selected mechanic receives notification

3. **Test Decline Penalty:**
   - As mechanic, receive a request
   - Click "Decline"
   - Verify warning dialog appears
   - Confirm decline
   - Check rating decreased and decline_count increased

4. **Test Ban:**
   - Decline 3 requests as a mechanic
   - Verify mechanic is banned
   - Try to accept a new request (should be blocked)
   - Verify mechanic doesn't appear in customer's available list

5. **Test Unban:**
   - Wait 24 hours OR manually update `ban_until` to past date
   - Call `autoUnbanMechanics()`
   - Verify mechanic can accept requests again
   - Verify decline_count reset to 0

---

## ⚙️ Configuration Options

### Adjust Penalty Severity

Edit the database function in `MECHANIC_SELECTION_PENALTY_SYSTEM.sql`:

```sql
-- Change rating penalty (currently 0.1 per decline)
v_rating_penalty NUMERIC := 0.1; -- Reduce to 0.05 for lighter penalty

-- Change ban threshold (currently 3 declines)
v_should_ban := (v_current_decline_count >= 3); -- Change to 5 for more lenient

-- Change ban duration (currently 24 hours)
ban_until = CASE 
  WHEN v_should_ban THEN NOW() + INTERVAL '24 hours' -- Change to '12 hours' or '48 hours'
```

### Adjust Maximum Distance

In the Flutter screen:

```dart
SelectMechanicScreen(
  maxDistanceKm: 100.0, // Increase from default 50km
)
```

---

## 🚨 Important Notes

1. **Ban Enforcement**: Banned mechanics are automatically excluded from `get_available_mechanics()` query

2. **Real-time Updates**: The system uses database-level enforcement, so bans are immediately effective

3. **Rating Protection**: Rating cannot go below 0.0 (enforced by `GREATEST(0.0, ...)`)

4. **Audit Logging**: All declines are logged in the `audit_logs` table for tracking

5. **Auto-Unban Timing**: Set up pg_cron for automatic hourly checks, or call manually when mechanics log in

6. **Request Type**: Direct requests are marked with `request_type = 'direct_mechanic'` and `can_accept_by_any_mechanic = false`

---

## 🐛 Troubleshooting

### Issue: Mechanics not showing in list
**Solution:** Check if:
- Mechanics have `is_available = true`
- Mechanics have `is_verified = true`
- Mechanics have valid lat/lng coordinates
- Mechanics are within the specified distance

### Issue: Penalty not applying
**Solution:** 
- Verify the database function exists: `SELECT * FROM pg_proc WHERE proname = 'handle_mechanic_decline';`
- Check function permissions: `GRANT EXECUTE ON FUNCTION handle_mechanic_decline TO authenticated;`
- Review Supabase logs for errors

### Issue: Auto-unban not working
**Solution:**
- If using pg_cron: Verify cron job exists: `SELECT * FROM cron.job;`
- If manual: Call `autoUnbanMechanics()` on app startup or periodically
- Check if `ban_until` dates are in the future

---

## 📈 Future Enhancements

Consider adding:
- **Grace Period**: First decline doesn't count (warning only)
- **Decline Reasons**: Track why mechanics decline to identify patterns
- **Escalating Penalties**: Increase penalty severity for repeat offenders
- **Appeal System**: Allow mechanics to contest unfair bans
- **Dashboard**: Show mechanics their decline history and ban status
- **Notifications**: Send email/SMS when mechanic is banned or unbanned

---

## 📞 Support

If you encounter issues:
1. Check console logs for error messages
2. Verify database functions were created successfully
3. Test with sample data using SQL queries above
4. Review Supabase logs for backend errors

---

## ✅ Completion Checklist

- [ ] Run `MECHANIC_SELECTION_PENALTY_SYSTEM.sql` in Supabase
- [ ] Verify database fields added successfully
- [ ] Test database functions with sample data
- [ ] Integrate `SelectMechanicScreen` into customer flow
- [ ] Update mechanic request service to use penalty service
- [ ] Test mechanic decline flow with penalty warnings
- [ ] Set up auto-unban (cron or manual)
- [ ] Test full flow: select → request → decline → ban → unban
- [ ] Monitor system in production for 24 hours
- [ ] Adjust penalties based on real-world usage

---

**System Status: ✅ READY FOR DEPLOYMENT**

All components are implemented and ready to use. Follow the installation steps above to integrate into your application.
