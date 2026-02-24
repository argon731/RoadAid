    -- =====================================================
    -- MECHANIC SELECTION AND PENALTY SYSTEM
    -- =====================================================
    -- This implements:
    -- 1. Mechanic listing sorted by rating
    -- 2. Direct mechanic selection (no broadcast)
    -- 3. Decline penalty with rating reduction (-1.0 FULL STAR per decline)
    -- 4. Auto-ban after 3 declines for 24 hours
    -- 5. Auto-unban and reset after 24 hours
    -- 6. 🌟 RATING REWARD: +0.05 per successful job completion
    -- 7. 📈 UNLIMITED RATING: No maximum cap - ratings can increase infinitely!
    -- 8. 📊 Customer reviews also increase ratings (average calculation)
    -- 9. 🏪 SHOP-BASED: Only shows mechanics assigned to shops (shop_mechanics table)
    -- =====================================================

    -- Step 1: Add penalty tracking fields to service_providers table
    ALTER TABLE public.service_providers
    ADD COLUMN IF NOT EXISTS decline_count INTEGER DEFAULT 0,
    ADD COLUMN IF NOT EXISTS last_decline_at TIMESTAMP WITH TIME ZONE,
    ADD COLUMN IF NOT EXISTS is_banned BOOLEAN DEFAULT false,
    ADD COLUMN IF NOT EXISTS ban_until TIMESTAMP WITH TIME ZONE,
    ADD COLUMN IF NOT EXISTS ban_reason TEXT,
    ADD COLUMN IF NOT EXISTS total_declines INTEGER DEFAULT 0;

    -- Add index for performance
    CREATE INDEX IF NOT EXISTS idx_service_providers_ban_until ON public.service_providers(ban_until);
    CREATE INDEX IF NOT EXISTS idx_service_providers_is_banned ON public.service_providers(is_banned);

    -- Add penalty tracking to user_profiles for mechanics
    ALTER TABLE public.user_profiles
    ADD COLUMN IF NOT EXISTS decline_count INTEGER DEFAULT 0,
    ADD COLUMN IF NOT EXISTS last_decline_at TIMESTAMP WITH TIME ZONE,
    ADD COLUMN IF NOT EXISTS is_banned BOOLEAN DEFAULT false,
    ADD COLUMN IF NOT EXISTS ban_until TIMESTAMP WITH TIME ZONE,
    ADD COLUMN IF NOT EXISTS ban_reason TEXT,
    ADD COLUMN IF NOT EXISTS total_declines INTEGER DEFAULT 0;

    -- Add index for performance
    CREATE INDEX IF NOT EXISTS idx_user_profiles_ban_until ON public.user_profiles(ban_until);
    CREATE INDEX IF NOT EXISTS idx_user_profiles_is_banned ON public.user_profiles(is_banned);

    -- =====================================================
    -- FUNCTION: Get Available Mechanics (Sorted by Rating)
    -- =====================================================
    -- 🏪 SHOP-BASED: Only returns mechanics assigned to shops via shop_mechanics table
    -- �️ SHOW ALL: Shows ALL mechanics (online and offline) but returns availability status
    -- 
    -- Mechanics must meet basic requirements:
    -- - Assigned to a shop (shop_mechanics.id IS NOT NULL)
    -- - Active in shop (shop_mechanics.is_active = true)
    -- - Active user (user_profiles.status = 'active')
    -- - Verified provider (service_providers.is_verified = true)
    -- - Has location set (current_latitude/longitude NOT NULL)
    -- - Not permanently banned
    -- 
    -- Returns availability status so UI can disable offline mechanics
    -- =====================================================
    CREATE OR REPLACE FUNCTION get_available_mechanics(
    p_customer_lat NUMERIC,
    p_customer_lng NUMERIC,
    p_max_distance_km NUMERIC DEFAULT 50
    )
    RETURNS TABLE (
    mechanic_id UUID,
    user_id UUID,
    first_name TEXT,
    last_name TEXT,
    full_name TEXT,
    email TEXT,
    phone_number TEXT,
    profile_image_url TEXT,
    rating NUMERIC,
    total_reviews INTEGER,
    is_available BOOLEAN,
    is_verified BOOLEAN,
    current_latitude NUMERIC,
    current_longitude NUMERIC,
    distance_km NUMERIC,
    is_banned BOOLEAN,
    ban_until TIMESTAMP WITH TIME ZONE,
    decline_count INTEGER,
    total_declines INTEGER
    ) AS $$
    BEGIN
    RETURN QUERY
    SELECT
        sp.id AS mechanic_id,
        sp.user_id,
        up.first_name::TEXT,
        up.last_name::TEXT,
        (up.first_name || ' ' || up.last_name)::TEXT AS full_name,
        up.email::TEXT,
        up.phone_number::TEXT,
        up.profile_image_url::TEXT,
        COALESCE(sp.rating, 0.0) AS rating,
        COALESCE(sp.total_reviews, 0) AS total_reviews,
        -- ✅ is_available based on actual online/offline status
        -- true = ONLINE (clickable), false = OFFLINE (not clickable)
        CASE 
            WHEN mas.current_status = 'available' AND mas.is_accepting_requests = true THEN true
            ELSE false
        END AS is_available,
        sp.is_verified,
        sp.current_latitude,
        sp.current_longitude,
        -- Calculate distance using Haversine formula
        (
        6371 * acos(
            cos(radians(p_customer_lat)) * 
            cos(radians(sp.current_latitude)) * 
            cos(radians(sp.current_longitude) - radians(p_customer_lng)) + 
            sin(radians(p_customer_lat)) * 
            sin(radians(sp.current_latitude))
        )
        )::NUMERIC AS distance_km,
        COALESCE(up.is_banned, false) AS is_banned,
        up.ban_until,
        COALESCE(up.decline_count, 0) AS decline_count,
        COALESCE(up.total_declines, 0) AS total_declines
    FROM shop_mechanics sm
    INNER JOIN user_profiles up ON sm.mechanic_id = up.id
    INNER JOIN service_providers sp ON sp.user_id = up.id
    LEFT JOIN mechanic_availability_status mas ON mas.mechanic_id = up.id
    WHERE
        -- Shop mechanic must be active
        sm.is_active = true
        -- User profile checks
        AND up.user_type = 'mechanic'
        AND up.status = 'active'
        -- Service provider checks
        AND sp.is_verified = true
        -- ⚠️ REMOVED: current_status and is_accepting_requests filters
        -- Now ALL mechanics appear, but is_available field indicates if they're online
        -- Exclude permanently banned mechanics only
        AND (up.is_banned = false OR up.ban_until IS NULL OR up.ban_until < NOW())
        -- Check if mechanic is within service radius
        AND (
        sp.current_latitude IS NOT NULL 
        AND sp.current_longitude IS NOT NULL
        AND (
            6371 * acos(
            cos(radians(p_customer_lat)) * 
            cos(radians(sp.current_latitude)) * 
            cos(radians(sp.current_longitude) - radians(p_customer_lng)) + 
            sin(radians(p_customer_lat)) * 
            sin(radians(sp.current_latitude))
            )
        )::NUMERIC <= p_max_distance_km
        )
    -- Sort by: Online first, then highest rating, then closest distance
    ORDER BY 
        CASE 
            WHEN mas.current_status = 'available' AND mas.is_accepting_requests = true THEN 0
            ELSE 1
        END ASC,
        COALESCE(sp.rating, 0.0) DESC,
        COALESCE(sp.total_reviews, 0) DESC,
        distance_km ASC
    LIMIT 50;
    END;
    $$ LANGUAGE plpgsql STABLE;

    -- =====================================================
    -- FUNCTION: Handle Mechanic Decline (With Penalty Logic)
    -- =====================================================
    CREATE OR REPLACE FUNCTION handle_mechanic_decline(
    p_mechanic_id UUID,
    p_request_id UUID,
    p_decline_reason TEXT DEFAULT NULL
    )
    RETURNS JSONB AS $$
    DECLARE
    v_current_decline_count INTEGER;
    v_new_rating NUMERIC;
    v_current_rating NUMERIC;
    v_should_ban BOOLEAN := false;
    v_rating_penalty NUMERIC := 1.0; -- Reduce rating by 1.0 FULL STAR per decline
    v_result JSONB;
    BEGIN
    -- Get current decline count and rating
    SELECT 
        COALESCE(up.decline_count, 0),
        COALESCE(sp.rating, 5.0)
    INTO 
        v_current_decline_count,
        v_current_rating
    FROM user_profiles up
    INNER JOIN service_providers sp ON up.id = sp.user_id
    WHERE up.id = p_mechanic_id;

    -- Increment decline count
    v_current_decline_count := v_current_decline_count + 1;

    -- Calculate new rating (minimum 0.0)
    v_new_rating := GREATEST(0.0, v_current_rating - v_rating_penalty);

    -- Check if mechanic should be banned (3 or more declines)
    v_should_ban := (v_current_decline_count >= 3);

    -- Update user_profiles
    UPDATE user_profiles
    SET
        decline_count = v_current_decline_count,
        total_declines = COALESCE(total_declines, 0) + 1,
        last_decline_at = NOW(),
        is_banned = v_should_ban,
        ban_until = CASE 
        WHEN v_should_ban THEN NOW() + INTERVAL '24 hours'
        ELSE ban_until
        END,
        ban_reason = CASE
        WHEN v_should_ban THEN 'Exceeded maximum decline limit (3 declines)'
        ELSE ban_reason
        END,
        updated_at = NOW()
    WHERE id = p_mechanic_id;

    -- Update service_providers rating
    UPDATE service_providers
    SET
        rating = v_new_rating,
        decline_count = v_current_decline_count,
        total_declines = COALESCE(total_declines, 0) + 1,
        last_decline_at = NOW(),
        is_banned = v_should_ban,
        ban_until = CASE 
        WHEN v_should_ban THEN NOW() + INTERVAL '24 hours'
        ELSE ban_until
        END,
        ban_reason = CASE
        WHEN v_should_ban THEN 'Exceeded maximum decline limit (3 declines)'
        ELSE ban_reason
        END,
        updated_at = NOW()
    WHERE user_id = p_mechanic_id;

    -- Update service request
    UPDATE service_requests
    SET
        status = 'rejected',
        rejected_at = NOW(),
        rejected_by = p_mechanic_id,
        rejection_reason = COALESCE(p_decline_reason, 'Mechanic declined the request'),
        decline_count = COALESCE(decline_count, 0) + 1,
        last_declined_at = NOW(),
        updated_at = NOW()
    WHERE id = p_request_id;

    -- Build result
    v_result := jsonb_build_object(
        'success', true,
        'mechanic_id', p_mechanic_id,
        'request_id', p_request_id,
        'decline_count', v_current_decline_count,
        'new_rating', v_new_rating,
        'old_rating', v_current_rating,
        'rating_penalty', v_rating_penalty,
        'is_banned', v_should_ban,
        'ban_until', CASE 
        WHEN v_should_ban THEN (NOW() + INTERVAL '24 hours')::TEXT
        ELSE NULL
        END,
        'message', CASE
        WHEN v_should_ban THEN 'Mechanic banned for 24 hours due to 3 declines'
        ELSE 'Decline recorded. Rating reduced by ' || v_rating_penalty
        END
    );

    -- Log the action
    INSERT INTO audit_logs (
        user_id,
        role,
        action,
        table_name,
        record_id,
        old_values,
        new_values,
        additional_data,
        success,
        created_at
    ) VALUES (
        p_mechanic_id,
        'mechanic',
        'decline_request_with_penalty',
        'service_requests',
        p_request_id,
        jsonb_build_object('old_rating', v_current_rating),
        jsonb_build_object('new_rating', v_new_rating),
        v_result,
        true,
        NOW()
    );

    RETURN v_result;
    END;
    $$ LANGUAGE plpgsql;

    -- =====================================================
    -- FUNCTION: Reward Mechanic for Job Completion
    -- =====================================================
    CREATE OR REPLACE FUNCTION reward_mechanic_completion(
    p_mechanic_id UUID,
    p_request_id UUID
    )
    RETURNS JSONB AS $$
    DECLARE
    v_current_rating NUMERIC;
    v_new_rating NUMERIC;
    v_rating_boost NUMERIC := 0.05; -- Increase rating by 0.05 per completion
    v_result JSONB;
    BEGIN
    -- Get current rating
    SELECT 
        COALESCE(sp.rating, 5.0)
    INTO 
        v_current_rating
    FROM service_providers sp
    WHERE sp.user_id = p_mechanic_id;

    -- Calculate new rating (NO MAXIMUM CAP - can increase infinitely!)
    v_new_rating := v_current_rating + v_rating_boost;

    -- Update service_providers rating
    UPDATE service_providers
    SET
        rating = v_new_rating,
        updated_at = NOW()
    WHERE user_id = p_mechanic_id;

    -- Update user_profiles rating
    UPDATE user_profiles
    SET
        rating = v_new_rating,
        updated_at = NOW()
    WHERE id = p_mechanic_id;

    -- Build result
    v_result := jsonb_build_object(
        'success', true,
        'mechanic_id', p_mechanic_id,
        'request_id', p_request_id,
        'old_rating', v_current_rating,
        'new_rating', v_new_rating,
        'rating_boost', v_rating_boost,
        'message', 'Job completed! Rating increased by ' || v_rating_boost
    );

    -- Log the action
    INSERT INTO audit_logs (
        user_id,
        role,
        action,
        table_name,
        record_id,
        old_values,
        new_values,
        additional_data,
        success,
        created_at
    ) VALUES (
        p_mechanic_id,
        'mechanic',
        'job_completion_reward',
        'service_requests',
        p_request_id,
        jsonb_build_object('old_rating', v_current_rating),
        jsonb_build_object('new_rating', v_new_rating),
        v_result,
        true,
        NOW()
    );

    RETURN v_result;
    END;
    $$ LANGUAGE plpgsql;

    -- =====================================================
    -- FUNCTION: Auto-Unban Mechanics (Reset after 24 hours)
    -- =====================================================
    CREATE OR REPLACE FUNCTION auto_unban_mechanics()
    RETURNS TABLE (
    mechanic_id UUID,
    unbanned_at TIMESTAMP WITH TIME ZONE,
    was_banned_until TIMESTAMP WITH TIME ZONE
    ) AS $$
    BEGIN
    -- Update user_profiles
    UPDATE user_profiles
    SET
        is_banned = false,
        ban_until = NULL,
        ban_reason = NULL,
        decline_count = 0, -- Reset decline count
        updated_at = NOW()
    WHERE
        is_banned = true
        AND ban_until IS NOT NULL
        AND ban_until <= NOW();

    -- Update service_providers and return results
    RETURN QUERY
    UPDATE service_providers sp
    SET
        is_banned = false,
        ban_until = NULL,
        ban_reason = NULL,
        decline_count = 0, -- Reset decline count
        updated_at = NOW()
    WHERE
        sp.is_banned = true
        AND sp.ban_until IS NOT NULL
        AND sp.ban_until <= NOW()
    RETURNING 
        sp.user_id AS mechanic_id,
        NOW() AS unbanned_at,
        sp.ban_until AS was_banned_until;
    END;
    $$ LANGUAGE plpgsql;

    -- =====================================================
    -- FUNCTION: Check if Mechanic is Banned
    -- =====================================================
    CREATE OR REPLACE FUNCTION is_mechanic_banned(p_mechanic_id UUID)
    RETURNS JSONB AS $$
    DECLARE
    v_is_banned BOOLEAN;
    v_ban_until TIMESTAMP WITH TIME ZONE;
    v_ban_reason TEXT;
    v_decline_count INTEGER;
    BEGIN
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

    -- Auto-unban if ban period expired
    IF v_is_banned AND v_ban_until IS NOT NULL AND v_ban_until <= NOW() THEN
        PERFORM auto_unban_mechanics();
        v_is_banned := false;
        v_ban_until := NULL;
        v_ban_reason := NULL;
        v_decline_count := 0;
    END IF;

    RETURN jsonb_build_object(
        'is_banned', v_is_banned,
        'ban_until', v_ban_until,
        'ban_reason', v_ban_reason,
        'decline_count', v_decline_count,
        'can_accept_requests', NOT v_is_banned
    );
    END;
    $$ LANGUAGE plpgsql;

    -- =====================================================
    -- FUNCTION: Create Direct Mechanic Request
    -- =====================================================
    CREATE OR REPLACE FUNCTION create_direct_mechanic_request(
    p_customer_id UUID,
    p_mechanic_id UUID,
    p_request_data JSONB
    )
    RETURNS JSONB AS $$
    DECLARE
    v_request_id UUID;
    v_is_banned JSONB;
    v_mechanic_available BOOLEAN;
    v_result JSONB;
    BEGIN
    -- Check if mechanic is banned
    v_is_banned := is_mechanic_banned(p_mechanic_id);
    
    IF (v_is_banned->>'is_banned')::BOOLEAN THEN
        RETURN jsonb_build_object(
        'success', false,
        'error', 'mechanic_banned',
        'message', 'Selected mechanic is currently banned and cannot accept requests',
        'ban_info', v_is_banned
        );
    END IF;

    -- Check if mechanic is available
    SELECT is_available INTO v_mechanic_available
    FROM service_providers
    WHERE user_id = p_mechanic_id;

    IF NOT v_mechanic_available THEN
        RETURN jsonb_build_object(
        'success', false,
        'error', 'mechanic_unavailable',
        'message', 'Selected mechanic is currently unavailable'
        );
    END IF;

    -- Get provider_id
    DECLARE
        v_provider_id UUID;
    BEGIN
        SELECT id INTO v_provider_id
        FROM service_providers
        WHERE user_id = p_mechanic_id;

        IF v_provider_id IS NULL THEN
        RETURN jsonb_build_object(
            'success', false,
            'error', 'provider_not_found',
            'message', 'Mechanic service provider record not found'
        );
        END IF;

        -- Create service request (direct to specific mechanic)
        -- NOTE: assigned_mechanic_id is NULL initially - mechanic must accept first
        INSERT INTO service_requests (
        customer_id,
        provider_id,
        assigned_mechanic_id,
        request_type,
        status,
        title,
        description,
        pickup_latitude,
        pickup_longitude,
        pickup_address,
        vehicle_id,
        category_id,
        service_type,
        priority,
        is_emergency,
        can_accept_by_any_mechanic,
        is_broadcast_request,
        created_at,
        updated_at
        ) VALUES (
        p_customer_id,
        v_provider_id,
        NULL, -- Don't pre-assign - let mechanic accept first
        'direct_mechanic', -- Direct selection, not broadcast
        'pending',
        p_request_data->>'title',
        p_request_data->>'description',
        (p_request_data->>'pickup_latitude')::NUMERIC,
        (p_request_data->>'pickup_longitude')::NUMERIC,
        p_request_data->>'pickup_address',
        (p_request_data->>'vehicle_id')::UUID,
        (p_request_data->>'category_id')::UUID,
        p_request_data->>'service_type',
        COALESCE(p_request_data->>'priority', 'normal'),
        COALESCE((p_request_data->>'is_emergency')::BOOLEAN, false),
        false, -- Only selected mechanic can accept
        false, -- Not a broadcast request
        NOW(),
        NOW()
        )
        RETURNING id INTO v_request_id;

        -- Insert into request_routing so mechanic receives real-time notification
        -- Use ON CONFLICT to prevent duplicate key errors if customer retries
        -- The unique constraint is on (request_id, eligible_mechanic_id)
        INSERT INTO request_routing (
        request_id,
        eligible_mechanic_id,
        routing_type,
        is_notified,
        created_at
        ) VALUES (
        v_request_id,
        p_mechanic_id,
        'direct_mechanic',
        false,
        NOW()
        )
        ON CONFLICT (request_id, eligible_mechanic_id) 
        DO UPDATE SET 
        routing_type = 'direct_mechanic',
        is_notified = false,
        created_at = NOW();

        -- Log in audit_logs
        INSERT INTO audit_logs (
        user_id,
        role,
        action,
        table_name,
        record_id,
        new_values,
        additional_data,
        created_at
        ) VALUES (
        p_customer_id,
        'customer',
        'CREATE_DIRECT_REQUEST',
        'service_requests',
        v_request_id,
        jsonb_build_object(
            'request_id', v_request_id,
            'status', 'pending',
            'request_type', 'direct_mechanic'
        ),
        jsonb_build_object(
            'mechanic_id', p_mechanic_id,
            'provider_id', v_provider_id,
            'routing_type', 'direct_mechanic'
        ),
        NOW()
        );

        v_result := jsonb_build_object(
        'success', true,
        'request_id', v_request_id,
        'mechanic_id', p_mechanic_id,
        'provider_id', v_provider_id,
        'request_type', 'direct_mechanic',
        'message', 'Request sent directly to selected mechanic'
        );

        RETURN v_result;
        
    EXCEPTION WHEN OTHERS THEN
        RETURN jsonb_build_object(
        'success', false,
        'error', 'internal_error',
        'message', SQLERRM
        );
    END;
    END;
    $$ LANGUAGE plpgsql SECURITY DEFINER;

    -- =====================================================
    -- TRIGGER: Auto-reward mechanic on job completion
    -- =====================================================
    CREATE OR REPLACE FUNCTION trigger_reward_mechanic_completion()
    RETURNS TRIGGER AS $$
    BEGIN
    -- Only reward if status changed to 'completed' and mechanic is assigned
    IF NEW.status = 'completed' 
        AND OLD.status != 'completed' 
        AND NEW.assigned_mechanic_id IS NOT NULL THEN
        
        -- Call reward function
        PERFORM reward_mechanic_completion(
        NEW.assigned_mechanic_id,
        NEW.id
        );
        
        RAISE NOTICE '⭐ Mechanic % rewarded for completing job %', 
                    NEW.assigned_mechanic_id, NEW.id;
    END IF;
    
    RETURN NEW;
    END;
    $$ LANGUAGE plpgsql;

    -- Drop existing trigger if it exists
    DROP TRIGGER IF EXISTS trigger_auto_reward_completion ON service_requests;

    -- Create trigger
    CREATE TRIGGER trigger_auto_reward_completion
    AFTER UPDATE ON service_requests
    FOR EACH ROW
    WHEN (NEW.status = 'completed' AND OLD.status IS DISTINCT FROM 'completed')
    EXECUTE FUNCTION trigger_reward_mechanic_completion();

    -- =====================================================
    -- SCHEDULED JOB: Auto-unban mechanics every hour
    -- =====================================================
    -- Run this to set up automatic unbanning
    -- Uncomment if using pg_cron extension:
    -- SELECT cron.schedule(
    --   'auto-unban-mechanics',
    --   '0 * * * *', -- Every hour
    --   'SELECT auto_unban_mechanics()'
    -- );

    -- =====================================================
    -- GRANT PERMISSIONS
    -- =====================================================
    GRANT EXECUTE ON FUNCTION get_available_mechanics TO authenticated;
    GRANT EXECUTE ON FUNCTION handle_mechanic_decline TO authenticated;
    GRANT EXECUTE ON FUNCTION reward_mechanic_completion TO authenticated;
    GRANT EXECUTE ON FUNCTION auto_unban_mechanics TO authenticated;
    GRANT EXECUTE ON FUNCTION is_mechanic_banned TO authenticated;
    GRANT EXECUTE ON FUNCTION create_direct_mechanic_request TO authenticated;

    -- =====================================================
    -- TEST QUERIES
    -- =====================================================

    -- Test 1: Get available mechanics near a location
    -- SELECT * FROM get_available_mechanics(14.5995, 120.9842, 50);

    -- Test 2: Check mechanic online/offline status
    -- SELECT 
    --   up.first_name || ' ' || up.last_name AS mechanic_name,
    --   mas.current_status,
    --   mas.is_accepting_requests,
    --   mas.last_status_update,
    --   CASE 
    --     WHEN mas.current_status = 'available' AND mas.is_accepting_requests = true THEN '🟢 ONLINE'
    --     ELSE '🔴 OFFLINE'
    --   END AS display_status
    -- FROM user_profiles up
    -- LEFT JOIN mechanic_availability_status mas ON mas.mechanic_id = up.id
    -- WHERE up.user_type = 'mechanic'
    -- ORDER BY mas.last_status_update DESC;

    -- Test 3: Reward mechanic for job completion
    -- SELECT * FROM reward_mechanic_completion('mechanic-uuid-here', 'request-uuid-here');

    -- Test 4: Check if a mechanic is banned
    -- SELECT * FROM is_mechanic_banned('mechanic-uuid-here');

    -- Test 5: Handle a decline
    -- SELECT * FROM handle_mechanic_decline('mechanic-uuid-here', 'request-uuid-here', 'Busy with another job');

    -- Test 6: Auto-unban mechanics
    -- SELECT * FROM auto_unban_mechanics();

    -- Test 7: Create direct mechanic request
    -- SELECT * FROM create_direct_mechanic_request(
    --   'customer-uuid',
    --   'mechanic-uuid',
    --   '{"title": "Flat Tire", "description": "Need tire change", "pickup_latitude": 14.5995, "pickup_longitude": 120.9842}'::jsonb
    -- );

    COMMENT ON FUNCTION get_available_mechanics IS 'Get all mechanics sorted by availability and rating - SHOP-BASED: shows mechanics assigned to shops via shop_mechanics table. Returns ALL mechanics (online & offline) with is_available flag indicating if clickable. Online mechanics appear first, then sorted by rating.';
    COMMENT ON FUNCTION reward_mechanic_completion IS 'Reward mechanic with rating boost (+0.05) for successful job completion - NO MAXIMUM CAP';
    COMMENT ON FUNCTION handle_mechanic_decline IS 'Handle mechanic decline with penalty logic (reduce rating, increment decline_count, auto-ban after 3 declines)';
    COMMENT ON FUNCTION auto_unban_mechanics IS 'Automatically unban mechanics after 24-hour ban period and reset decline_count';
    COMMENT ON FUNCTION is_mechanic_banned IS 'Check if a mechanic is currently banned';
    COMMENT ON FUNCTION create_direct_mechanic_request IS 'Create a service request sent directly to a specific mechanic (not broadcast). Creates request_routing entry for real-time notification.';
