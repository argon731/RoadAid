# ✅ MECHANIC OFFLINE VISIBILITY FIX

## 📋 USER REQUIREMENT
"dapat kita padin lahat ng mechanic then if offline di sila mapipindot"
**Translation:** All mechanics should be visible, but if offline they should not be clickable

## 🔄 PREVIOUS BEHAVIOR (WRONG)
- SQL filtered OUT offline mechanics completely using:
  ```sql
  WHERE mas.current_status = 'available' AND mas.is_accepting_requests = true
  ```
- Customer **could NOT see** offline mechanics at all
- Only online mechanics appeared in the list

## ✅ NEW BEHAVIOR (CORRECT)
- SQL returns **ALL mechanics** (online + offline)
- Each mechanic has `is_available` field indicating their status:
  - `true` = ONLINE (mechanic clicked "Go Online")
  - `false` = OFFLINE (mechanic clicked "Go Offline" or never went online)
- Customer **sees ALL mechanics** in the list
- **Online mechanics**: Clickable, full opacity, green "AVAILABLE" badge
- **Offline mechanics**: Not clickable, 60% opacity, gray "OFFLINE" badge

## 📝 CHANGES MADE

### 1. SQL (MECHANIC_SELECTION_PENALTY_SYSTEM.sql)

#### Changed JOIN Type
```sql
-- BEFORE: INNER JOIN (hides mechanics without status)
INNER JOIN mechanic_availability_status mas ON mas.mechanic_id = up.id

-- AFTER: LEFT JOIN (includes all mechanics)
LEFT JOIN mechanic_availability_status mas ON mas.mechanic_id = up.id
```

#### Removed Filtering WHERE Clause
```sql
-- BEFORE: Filtered out offline mechanics
AND mas.current_status = 'available'
AND mas.is_accepting_requests = true

-- AFTER: No filtering, show all mechanics
-- (Removed these WHERE conditions)
```

#### Updated is_available Field
```sql
-- BEFORE: Used service_providers.is_available (static field)
sp.is_available

-- AFTER: Calculated from mechanic_availability_status (real-time)
CASE 
    WHEN mas.current_status = 'available' AND mas.is_accepting_requests = true THEN true
    ELSE false
END AS is_available
```

#### Updated Sort Order
```sql
-- BEFORE: Sorted by rating only
ORDER BY 
    COALESCE(sp.rating, 0.0) DESC,
    COALESCE(sp.total_reviews, 0) DESC,
    distance_km ASC

-- AFTER: Online first, then by rating
ORDER BY 
    CASE 
        WHEN mas.current_status = 'available' AND mas.is_accepting_requests = true THEN 0
        ELSE 1
    END ASC,
    COALESCE(sp.rating, 0.0) DESC,
    COALESCE(sp.total_reviews, 0) DESC,
    distance_km ASC
```

### 2. Flutter UI (lib/customer/select_mechanic_screen.dart)

#### Visual Changes to Mechanic Cards

**Status Badge:**
```dart
// BEFORE: Showed "BUSY" in orange
'BUSY'  // Orange color

// AFTER: Shows "OFFLINE" in gray
'OFFLINE'  // Gray color
```

**Card Opacity:**
```dart
// ADDED: Grayed out appearance for offline mechanics
Opacity(
  opacity: !isAvailable || isBanned ? 0.6 : 1.0,  // 60% opacity if offline
  child: InkWell(...)
)
```

**Card Border:**
```dart
// BEFORE: Orange border for unavailable
Colors.orange.shade200

// AFTER: Gray border for offline
Colors.grey.shade300
```

#### Updated Header Info
```dart
// BEFORE: Simple count
'X mechanics available • Sorted by rating'

// AFTER: Detailed explanation
'X mechanics found • Sorted by availability & rating'
'🟢 Available = Online & accepting requests'
'⚫ Offline = Not accepting requests (cannot select)'
```

#### Added Offline Check
```dart
// ADDED: Show notification when trying to click offline mechanic
if (!isAvailable) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text('This mechanic is currently offline and cannot accept requests'),
      backgroundColor: Colors.orange,
    ),
  );
  return;
}
```

## 🔍 HOW IT WORKS

### When Mechanic Goes ONLINE:
1. Mechanic clicks "Go Online" button in dashboard → angkas_mechanic_dashboard.dart line 1070
2. Calls `updateAvailabilityStatus(status: 'available', isAcceptingRequests: true)`
3. Updates `mechanic_availability_status` table:
   ```
   current_status = 'available'
   is_accepting_requests = true
   ```
4. SQL query returns `is_available = true` for this mechanic
5. **Customer sees**: Green "AVAILABLE" badge, full opacity, **clickable**

### When Mechanic Goes OFFLINE:
1. Mechanic clicks "Go Offline" button → angkas_mechanic_dashboard.dart line 1099
2. Calls `updateAvailabilityStatus(status: 'offline', isAcceptingRequests: false)`
3. Updates `mechanic_availability_status` table:
   ```
   current_status = 'offline'
   is_accepting_requests = false
   ```
4. SQL query returns `is_available = false` for this mechanic
5. **Customer sees**: Gray "OFFLINE" badge, 60% opacity, **NOT clickable**

## 🎯 EXACT STATUS ALIGNMENT

| Mechanic Dashboard | Database Table | SQL Query | Customer UI | Clickable? |
|-------------------|----------------|-----------|-------------|------------|
| Go Online clicked | `current_status='available'`<br>`is_accepting_requests=true` | `is_available=true` | 🟢 AVAILABLE<br>Full opacity | ✅ YES |
| Go Offline clicked | `current_status='offline'`<br>`is_accepting_requests=false` | `is_available=false` | ⚫ OFFLINE<br>60% opacity | ❌ NO |

## 📊 VISUAL INDICATORS

### Online Mechanic Card:
```
┌─────────────────────────────────────┐
│ 🔵 Photo  John Doe    [🟢 AVAILABLE]│
│          ⭐⭐⭐⭐⭐ 5.0 (10)         │
│          📍 2.5 km away              │
└─────────────────────────────────────┘
✅ Full opacity (1.0)
✅ Clickable
✅ Green border (if selected)
```

### Offline Mechanic Card:
```
┌─────────────────────────────────────┐
│ ⚪ Photo  Jane Doe    [⚫ OFFLINE]  │ (60% opacity)
│          ⭐⭐⭐⭐⭐ 4.8 (8)          │
│          📍 1.2 km away              │
└─────────────────────────────────────┘
❌ 60% opacity (0.6)
❌ Not clickable (onTap: null)
❌ Gray border
```

## 🧪 TESTING STEPS

### Test 1: Mechanic Goes OFFLINE
1. **Mechanic App**: Open dashboard, click "Go Offline" button
2. **Database Check**: Run query to verify status:
   ```sql
   SELECT 
     up.first_name || ' ' || up.last_name AS mechanic_name,
     mas.current_status,
     mas.is_accepting_requests
   FROM user_profiles up
   LEFT JOIN mechanic_availability_status mas ON mas.mechanic_id = up.id
   WHERE up.user_type = 'mechanic';
   ```
3. **Customer App**: Open "Select Mechanic" screen
4. **Expected Result**: 
   - ✅ Mechanic still visible in list
   - ✅ Shows gray "OFFLINE" badge
   - ✅ Card is grayed out (60% opacity)
   - ✅ Tapping does nothing (not clickable)

### Test 2: Mechanic Goes ONLINE
1. **Mechanic App**: Click "Go Online" button
2. **Customer App**: Refresh mechanic list
3. **Expected Result**:
   - ✅ Mechanic shows green "AVAILABLE" badge
   - ✅ Card is full opacity (100%)
   - ✅ Tapping opens confirmation dialog
   - ✅ Can send service request

### Test 3: Mixed List
1. Have 3 mechanics: 2 online, 1 offline
2. **Customer App**: View mechanic list
3. **Expected Result**:
   - ✅ All 3 mechanics visible
   - ✅ 2 online mechanics appear FIRST (sorted by rating)
   - ✅ 1 offline mechanic appears LAST
   - ✅ Only online mechanics are clickable

## 🚀 DEPLOYMENT STEPS

### Step 1: Run SQL Script
```bash
1. Open Supabase Dashboard
2. Go to SQL Editor
3. Copy entire MECHANIC_SELECTION_PENALTY_SYSTEM.sql
4. Paste and click "Run"
5. Verify: "Success. No rows returned"
```

### Step 2: Restart Flutter App
```bash
# Stop app if running
flutter clean

# Restart
flutter run
```

### Step 3: Test Immediately
1. Mechanic: Go offline
2. Customer: Check if visible but not clickable ✅
3. Mechanic: Go online
4. Customer: Check if clickable ✅

## 📌 KEY POINTS

✅ **ALL mechanics always visible** (online + offline)  
✅ **Offline mechanics = grayed out + not clickable**  
✅ **Online mechanics = full color + clickable**  
✅ **Status badge shows "OFFLINE" (not "BUSY")**  
✅ **SQL bases availability on EXACT same table mechanic dashboard updates**  
✅ **Real-time sync**: Mechanic status change → Customer sees it immediately  

## 🔗 RELATED FILES
- SQL: `MECHANIC_SELECTION_PENALTY_SYSTEM.sql` (lines 47-165)
- Flutter: `lib/customer/select_mechanic_screen.dart` (lines 79-95, 447-675)
- Mechanic Dashboard: `lib/mechanic/angkas_mechanic_dashboard.dart` (lines 1070-1101)
- Service: `lib/services/mechanic_request_service.dart` (lines 1051-1095)

## ✨ RESULT
**Perfect alignment**: Customer list now shows EXACTLY what mechanic dashboard updates. All mechanics visible, but only online ones are clickable. No more confusion! 🎯
