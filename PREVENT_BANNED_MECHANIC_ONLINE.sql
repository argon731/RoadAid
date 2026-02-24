-- =====================================================
-- DATABASE-LEVEL BAN ENFORCEMENT
-- =====================================================
-- This ensures banned mechanics CANNOT go online even if Flutter code is bypassed
-- Run this in Supabase SQL Editor after updating the handle_mechanic_decline function

-- =====================================================
-- TRIGGER: Prevent banned mechanics from going online
-- =====================================================
CREATE OR REPLACE FUNCTION check_mechanic_ban_before_online()
RETURNS TRIGGER AS $$acc
DECLARE
    v_is_banned BOOLEAN;
    v_ban_until TIMESTAMP WITH TIME ZONE;
    v_mechanic_name TEXT;
BEGIN
    -- Only check when trying to go online (status = 'available' AND is_accepting_requests = true)
    IF NEW.current_status = 'available' AND NEW.is_accepting_requests = true THEN
        -- Check if mechanic is banned
        SELECT 
            up.is_banned,
            up.ban_until,
            up.first_name || ' ' || up.last_name
        INTO 
            v_is_banned,
            v_ban_until,
            v_mechanic_name
        FROM user_profiles up
        WHERE up.id = NEW.mechanic_id;

        -- If banned and ban is still active
        IF v_is_banned = true AND (v_ban_until IS NULL OR v_ban_until > NOW()) THEN
            RAISE EXCEPTION 'BANNED_MECHANIC: % (%) is currently banned and cannot go online. Ban expires: %', 
                v_mechanic_name, 
                NEW.mechanic_id, 
                COALESCE(v_ban_until::TEXT, 'unknown');
        END IF;
    END IF;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Drop existing trigger if it exists
DROP TRIGGER IF EXISTS prevent_banned_mechanic_online ON mechanic_availability_status;

-- Create trigger
CREATE TRIGGER prevent_banned_mechanic_online
    BEFORE INSERT OR UPDATE ON mechanic_availability_status
    FOR EACH ROW
    EXECUTE FUNCTION check_mechanic_ban_before_online();

-- =====================================================
-- FUNCTION: Auto-expire bans (reset decline count after ban expires)
-- =====================================================
CREATE OR REPLACE FUNCTION auto_expire_mechanic_bans()
RETURNS void AS 
$function$
BEGIN
    -- Reset ban status for expired bans
    UPDATE user_profiles
    SET
        is_banned = false,
        decline_count = 0,  -- Reset decline count after ban expires
        ban_until = NULL,
        ban_reason = NULL,
        updated_at = NOW()
    WHERE is_banned = true
      AND ban_until IS NOT NULL
      AND ban_until <= NOW()
      AND role = 'mechanic';

    -- Also update service_providers table
    UPDATE service_providers sp
    SET
        is_banned = false,
        decline_count = 0,
        ban_until = NULL,
        ban_reason = NULL,
        updated_at = NOW()
    FROM user_profiles up
    WHERE sp.user_id = up.id
      AND up.is_banned = false
      AND sp.is_banned = true;

    RAISE NOTICE 'Auto-expired bans for mechanics with ban_until <= NOW()';
END;
$function$
LANGUAGE plpgsql;

-- =====================================================
-- Note: Auto-expire bans runs automatically every 5 minutes
-- You can manually trigger it anytime by running:
-- SELECT auto_expire_mechanic_bans();
-- =====================================================

-- =====================================================
-- VERIFICATION QUERIES
-- =====================================================

-- 1. Test: Try to make a banned mechanic go online (should fail)
/*
UPDATE mechanic_availability_status
SET 
    current_status = 'available',
    is_accepting_requests = true
WHERE mechanic_id = 'banned-mechanic-uuid';
-- Expected: ERROR: BANNED_MECHANIC: [name] is currently banned...
*/

-- 2. Check all currently banned mechanics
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
        WHEN up.ban_until > NOW() 
        THEN EXTRACT(EPOCH FROM (up.ban_until - NOW()))/3600 || ' hours remaining'
        ELSE 'Expired - ready to reset'
    END as ban_status
FROM user_profiles up
LEFT JOIN service_providers sp ON up.id = sp.user_id
WHERE up.role = 'mechanic'
AND up.is_banned = true
ORDER BY up.ban_until DESC;

-- 3. Manually expire bans now (for testing)
-- SELECT auto_expire_mechanic_bans();

-- 4. Check mechanic availability status
SELECT 
    mas.mechanic_id,
    up.first_name || ' ' || up.last_name AS mechanic_name,
    mas.current_status,
    mas.is_accepting_requests,
    up.is_banned,
    up.ban_until
FROM mechanic_availability_status mas
INNER JOIN user_profiles up ON mas.mechanic_id = up.id
WHERE up.role = 'mechanic';
