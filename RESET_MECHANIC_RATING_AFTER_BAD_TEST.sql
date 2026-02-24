-- =====================================================
-- RESTORE ALL MECHANICS' RATINGS
-- Based on actual review average (not wrong penalty values)
-- =====================================================
-- Recalculates each mechanic's correct average rating from their actual reviews
-- Also clears any test bans/decline counts

-- Step 1: Check all mechanics BEFORE reset
SELECT 
    up.first_name || ' ' || up.last_name as name,
    sp.rating as current_avg_rating,
    (SELECT COUNT(*) FROM reviews r WHERE r.provider_id = sp.id) as review_count,
    (SELECT COALESCE(AVG(r.rating), 5.0) FROM reviews r WHERE r.provider_id = sp.id) as correct_avg,
    sp.rating * (SELECT COUNT(*) FROM reviews r WHERE r.provider_id = sp.id) as current_cumulative_stars,
    up.is_banned,
    up.decline_count
FROM user_profiles up
INNER JOIN service_providers sp ON up.id = sp.user_id
WHERE up.role = 'mechanic'
ORDER BY up.first_name;

-- Step 2: Restore EACH mechanic's rating to their ACTUAL review average
-- Mechanics with reviews → use real average
-- Mechanics with NO reviews → default to 5.0
UPDATE service_providers sp
SET 
    rating = COALESCE(
        (SELECT AVG(r.rating) FROM reviews r WHERE r.provider_id = sp.id),
        5.0
    ),
    decline_count = 0,
    is_banned = false,
    ban_until = NULL,
    ban_reason = NULL,
    updated_at = NOW()
WHERE sp.user_id IN (
    SELECT id FROM user_profiles WHERE role = 'mechanic'
);

-- Step 3: Clear ban/decline on user_profiles for ALL mechanics
UPDATE user_profiles
SET 
    decline_count = 0,
    is_banned = false,
    ban_until = NULL,
    ban_reason = NULL,
    updated_at = NOW()
WHERE role = 'mechanic';

-- Step 4: Verify ALL mechanics AFTER reset
SELECT 
    up.first_name || ' ' || up.last_name as name,
    sp.rating as restored_avg_rating,
    (SELECT COUNT(*) FROM reviews r WHERE r.provider_id = sp.id) as review_count,
    ROUND(sp.rating * (SELECT COUNT(*) FROM reviews r WHERE r.provider_id = sp.id), 2) as cumulative_stars,
    up.is_banned,
    up.decline_count
FROM user_profiles up
INNER JOIN service_providers sp ON up.id = sp.user_id
WHERE up.role = 'mechanic'
ORDER BY up.first_name;
