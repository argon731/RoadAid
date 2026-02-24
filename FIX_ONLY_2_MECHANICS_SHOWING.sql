-- =====================================================
-- DIAGNOSE: Why Only 2 of 6 Mechanics Show Up
-- =====================================================
-- ⚠️ UPDATED: Now checks shop_mechanics table (mechanics must be assigned to shops!)
-- Run this query to see which mechanics are included/excluded and WHY

SELECT 
  up.id AS mechanic_id,
  up.first_name || ' ' || up.last_name AS mechanic_name,
  up.email,
  
  -- SHOP ASSIGNMENT CHECK (NEW!)
  sm.shop_id,
  CASE WHEN sm.id IS NOT NULL THEN '✅ Assigned to shop' ELSE '❌ NOT in shop_mechanics table' END AS shop_assignment,
  
  CASE WHEN sm.is_active = true THEN '✅' ELSE '❌ Not active in shop' END AS shop_is_active,
  CASE WHEN sm.is_available = true THEN '✅' ELSE '❌ Not available in shop' END AS shop_is_available,
  
  -- STATUS CHECKS
  up.user_type AS user_type_check,
  CASE WHEN up.user_type = 'mechanic' THEN '✅' ELSE '❌ Not mechanic' END AS is_mechanic,
  
  up.status AS status_check,
  CASE WHEN up.status = 'active' THEN '✅' ELSE '❌ Not active' END AS is_active,
  
  sp.is_available AS sp_available_check,
  CASE WHEN sp.is_available = true THEN '✅' ELSE '❌ Not available in service_providers' END AS is_marked_available,
  
  sp.is_verified AS verified_check,
  CASE WHEN sp.is_verified = true THEN '✅' ELSE '❌ Not verified' END AS is_verified_check,
  
  -- LOCATION CHECKS
  sp.current_latitude,
  sp.current_longitude,
  CASE 
    WHEN sp.current_latitude IS NOT NULL AND sp.current_longitude IS NOT NULL 
    THEN '✅ Location set' 
    ELSE '❌ No location' 
  END AS location_status,
  
  -- BAN STATUS
  COALESCE(up.is_banned, false) AS is_banned,
  up.ban_until,
  CASE 
    WHEN COALESCE(up.is_banned, false) = true AND up.ban_until > NOW() 
    THEN '❌ Currently banned until ' || up.ban_until::TEXT
    ELSE '✅ Not banned' 
  END AS ban_status,
  
  -- FINAL VERDICT
  CASE 
    WHEN sm.id IS NULL THEN '❌ EXCLUDED: Not in shop_mechanics table (mechanic not assigned to any shop!)'
    WHEN sm.is_active != true THEN '❌ EXCLUDED: Not active in shop'
    WHEN sm.is_available != true THEN '❌ EXCLUDED: Not available in shop'
    WHEN up.user_type != 'mechanic' THEN '❌ EXCLUDED: Not a mechanic'
    WHEN up.status != 'active' THEN '❌ EXCLUDED: Status not active'
    WHEN sp.is_available != true THEN '❌ EXCLUDED: Not marked as available in service_providers'
    WHEN sp.is_verified != true THEN '❌ EXCLUDED: Not verified'
    WHEN sp.current_latitude IS NULL OR sp.current_longitude IS NULL THEN '❌ EXCLUDED: Location not set'
    WHEN COALESCE(up.is_banned, false) = true AND up.ban_until > NOW() THEN '❌ EXCLUDED: Currently banned'
    ELSE '✅ WILL SHOW IN LIST'
  END AS final_verdict,
  
  -- RATING INFO
  sp.rating,
  sp.total_reviews

FROM user_profiles up
LEFT JOIN service_providers sp ON up.id = sp.user_id
LEFT JOIN shop_mechanics sm ON sm.mechanic_id = up.id
WHERE up.user_type = 'mechanic'
ORDER BY 
  CASE 
    WHEN sm.id IS NOT NULL
    AND sm.is_active = true
    AND sm.is_available = true
    AND up.user_type = 'mechanic' 
    AND up.status = 'active' 
    AND sp.is_available = true 
    AND sp.is_verified = true 
    AND sp.current_latitude IS NOT NULL 
    AND sp.current_longitude IS NOT NULL
    AND (COALESCE(up.is_banned, false) = false OR up.ban_until <= NOW())
    THEN 0 
    ELSE 1 
  END,
  sp.rating DESC;

-- =====================================================
-- QUICK FIX: Make All 6 Mechanics Visible
-- =====================================================
-- ⚠️ IMPORTANT: Mechanics must be in shop_mechanics table!
-- Run these fixes in order:

-- Fix 0: CHECK if mechanics are in shop_mechanics table
SELECT 
  up.id,
  up.first_name || ' ' || up.last_name AS mechanic_name,
  CASE WHEN sm.id IS NOT NULL THEN '✅ In shop_mechanics' ELSE '❌ NOT in shop_mechanics' END AS shop_status,
  sm.shop_id,
  sm.is_active AS shop_is_active,
  sm.is_available AS shop_is_available
FROM user_profiles up
LEFT JOIN shop_mechanics sm ON sm.mechanic_id = up.id
WHERE up.user_type = 'mechanic';

-- Fix 1: If mechanics are NOT in shop_mechanics, add them to a shop
-- ⚠️ IMPORTANT: You need to have at least one shop created first!
-- Replace 'YOUR-SHOP-UUID-HERE' with an actual shop ID from your shops table

-- First, get available shops:
SELECT id, shop_name, owner_id FROM shops WHERE is_active = true LIMIT 5;

-- Then assign mechanics to a shop (uncomment and replace shop ID):
/*
INSERT INTO shop_mechanics (shop_id, mechanic_id, role, is_active, is_available)
SELECT 
  'YOUR-SHOP-UUID-HERE'::UUID AS shop_id,
  up.id AS mechanic_id,
  'mechanic' AS role,
  true AS is_active,
  true AS is_available
FROM user_profiles up
WHERE up.user_type = 'mechanic'
  AND NOT EXISTS (
    SELECT 1 FROM shop_mechanics sm WHERE sm.mechanic_id = up.id
  )
ON CONFLICT (shop_id, mechanic_id) DO UPDATE
SET is_active = true, is_available = true;
*/

-- Fix 2: Mark all shop_mechanics as active and available
UPDATE shop_mechanics
SET 
  is_active = true,
  is_available = true,
  updated_at = NOW()
WHERE mechanic_id IN (
  SELECT id FROM user_profiles WHERE user_type = 'mechanic'
);

-- Fix 3: Mark all mechanics as available AND verified in service_providers
UPDATE service_providers sp
SET 
  is_available = true,
  is_verified = true,
  updated_at = NOW()
WHERE sp.user_id IN (
  SELECT id FROM user_profiles WHERE user_type = 'mechanic'
);

-- Fix 4: Set default location for mechanics without one (Manila coordinates)
UPDATE service_providers sp
SET 
  current_latitude = 14.5995,
  current_longitude = 120.9842,
  updated_at = NOW()
WHERE sp.user_id IN (
  SELECT id FROM user_profiles WHERE user_type = 'mechanic'
)
AND (current_latitude IS NULL OR current_longitude IS NULL);

-- Fix 5: Ensure user_profiles status is active
UPDATE user_profiles
SET 
  status = 'active',
  updated_at = NOW()
WHERE user_type = 'mechanic' AND status != 'active';

-- =====================================================
-- VERIFY: Check all mechanics after fixes
-- =====================================================
SELECT 
  up.first_name || ' ' || up.last_name AS mechanic_name,
  sm.shop_id AS assigned_shop,
  sm.is_active AS shop_active,
  sm.is_available AS shop_available,
  sp.is_available AS sp_available,
  sp.is_verified AS sp_verified,
  CONCAT(sp.current_latitude, ', ', sp.current_longitude) AS location,
  up.status
FROM user_profiles up
LEFT JOIN service_providers sp ON up.id = sp.user_id
LEFT JOIN shop_mechanics sm ON sm.mechanic_id = up.id
WHERE up.user_type = 'mechanic';

-- =====================================================
-- TEST: Get available mechanics after fixes
-- =====================================================
-- Replace with your actual customer location
SELECT * FROM get_available_mechanics(14.5995, 120.9842, 50);
