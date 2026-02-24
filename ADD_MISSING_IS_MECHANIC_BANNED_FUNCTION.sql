-- =====================================================
-- MISSING FUNCTION: is_mechanic_banned
-- =====================================================
-- This is the RPC function that Flutter app calls to check ban status
-- Run this FIRST before running other SQL files!

CREATE OR REPLACE FUNCTION is_mechanic_banned(p_mechanic_id UUID)
RETURNS JSONB 
LANGUAGE plpgsql
AS $$
DECLARE
    v_is_banned BOOLEAN;
    v_ban_until TIMESTAMP WITH TIME ZONE;
    v_ban_reason TEXT;
    v_decline_count INTEGER;
BEGIN
    -- Get mechanic's ban status from user_profiles
    SELECT
        COALESCE(up.is_banned, false),
        up.ban_until,
        up.ban_reason,
        COALESCE(up.decline_count, 0)
    INTO
        v_is_banned,
        v_ban_until,
        v_ban_reason,
        v_decline_count
    FROM user_profiles up
    WHERE up.id = p_mechanic_id;

    -- Check if ban has expired (auto-expire check)
    IF v_is_banned AND v_ban_until IS NOT NULL AND v_ban_until <= NOW() THEN
        -- Ban expired, clear it
        UPDATE user_profiles
        SET 
            is_banned = false,
            decline_count = 0,
            ban_until = NULL,
            ban_reason = NULL
        WHERE id = p_mechanic_id;
        
        -- Also update service_providers
        UPDATE service_providers
        SET 
            is_banned = false,
            decline_count = 0,
            ban_until = NULL,
            ban_reason = NULL
        WHERE user_id = p_mechanic_id;
        
        v_is_banned := false;
        v_ban_until := NULL;
        v_ban_reason := NULL;
        v_decline_count := 0;
    END IF;

    -- Return ban status as JSONB
    RETURN jsonb_build_object(
        'is_banned', v_is_banned,
        'ban_until', v_ban_until,
        'ban_reason', v_ban_reason,
        'decline_count', v_decline_count,
        'can_accept_requests', NOT v_is_banned
    );
END;
$$;

-- Grant permission to authenticated users (mechanics)
GRANT EXECUTE ON FUNCTION is_mechanic_banned TO authenticated;

-- Test query (uncomment to test):
-- SELECT * FROM is_mechanic_banned('your-mechanic-uuid-here');
