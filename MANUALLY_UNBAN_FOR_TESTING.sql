-- =====================================================
-- MANUALLY UNBAN MECHANIC (For Testing)
-- =====================================================
-- This updates BOTH tables to clear ban status
-- Replace 'YOUR_MECHANIC_UUID' with your actual mechanic ID

-- Step 1: Update user_profiles
UPDATE user_profiles
SET 
    is_banned = false,
    ban_until = NULL,
    ban_reason = NULL,
    decline_count = 0,
    updated_at = NOW()
WHERE id = 'e4cbf14b-5729-45ef-a124-1f2e05acad8c';  -- ← Your UUID

-- Step 2: Update service_providers (IMPORTANT!)
UPDATE service_providers
SET 
    is_banned = false,
    ban_until = NULL,
    ban_reason = NULL,
    decline_count = 0,
    updated_at = NOW()
WHERE user_id = 'e4cbf14b-5729-45ef-a124-1f2e05acad8c';  -- ← Your UUID

-- Step 3: Verify unban successful
SELECT 
    'user_profiles' as table_name,
    is_banned,
    ban_until,
    ban_reason,
    decline_count
FROM user_profiles 
WHERE id = 'e4cbf14b-5729-45ef-a124-1f2e05acad8c'

UNION ALL

SELECT 
    'service_providers' as table_name,
    is_banned,
    ban_until,
    ban_reason,
    decline_count
FROM service_providers 
WHERE user_id = 'e4cbf14b-5729-45ef-a124-1f2e05acad8c';

-- Expected result: Both rows should show is_banned = false, decline_count = 0
