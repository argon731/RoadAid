-- =====================================================
-- CHECK IF MECHANIC IS ACTUALLY BANNED
-- =====================================================
-- Run this in Supabase SQL Editor to see your ban status

-- Replace 'YOUR_EMAIL_HERE' with your mechanic email
SELECT 
    up.id,
    up.email,
    up.first_name || ' ' || up.last_name AS full_name,
    up.is_banned,
    up.ban_until,
    up.ban_reason,
    up.decline_count,
    sp.rating AS current_rating,
    CASE 
        WHEN up.is_banned = false THEN '✅ NOT BANNED - Can go online'
        WHEN up.ban_until <= NOW() THEN '⏰ BAN EXPIRED - Run auto_expire_mechanic_bans()'
        ELSE '🚫 CURRENTLY BANNED - ' || 
             ROUND(EXTRACT(EPOCH FROM (up.ban_until - NOW()))/3600, 1) || ' hours remaining'
    END as status
FROM user_profiles up
LEFT JOIN service_providers sp ON up.id = sp.user_id
WHERE up.role = 'mechanic'
  AND up.email = 'YOUR_EMAIL_HERE';  -- <-- CHANGE THIS!

-- OR check ALL mechanics:
/*
SELECT 
    up.email,
    up.first_name || ' ' || up.last_name AS name,
    up.is_banned,
    up.decline_count,
    sp.rating,
    up.ban_until
FROM user_profiles up
LEFT JOIN service_providers sp ON up.id = sp.user_id
WHERE up.role = 'mechanic'
ORDER BY up.is_banned DESC, up.ban_until DESC;
*/
