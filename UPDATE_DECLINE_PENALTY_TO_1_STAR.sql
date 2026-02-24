-- =====================================================
-- UPDATE: Decline Penalty = 1 CUMULATIVE STAR (not 1 average star)
-- =====================================================
-- Run this in Supabase SQL Editor to update the penalty system
-- Deducts exactly 1 cumulative star per decline (e.g. 50 → 49 → 48 → 47)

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
    v_review_count INTEGER;
    v_rating_penalty NUMERIC;
    v_should_ban BOOLEAN := false;
    v_result JSONB;
BEGIN
    -- Get current decline count, rating, AND review count
    SELECT 
        COALESCE(up.decline_count, 0),
        COALESCE(sp.rating, 5.0),
        COALESCE(
            (SELECT COUNT(*) FROM reviews r WHERE r.provider_id = sp.id),
            0
        )
    INTO 
        v_current_decline_count,
        v_current_rating,
        v_review_count
    FROM user_profiles up
    INNER JOIN service_providers sp ON up.id = sp.user_id
    WHERE up.id = p_mechanic_id;

    -- Increment decline count
    v_current_decline_count := v_current_decline_count + 1;

    -- ⭐ PENALTY = 1 cumulative star
    -- If reviews > 0: penalty = 1 / review_count (so cumulative = avg × reviews decreases by 1)
    -- If no reviews: penalty = 0.1 (small deduction on raw rating)
    IF v_review_count > 0 THEN
        v_rating_penalty := 1.0 / v_review_count::NUMERIC;
    ELSE
        v_rating_penalty := 0.1;
    END IF;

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
        'review_count', v_review_count,
        'is_banned', v_should_ban,
        'ban_until', CASE 
            WHEN v_should_ban THEN (NOW() + INTERVAL '24 hours')::TEXT
            ELSE NULL
        END,
        'message', CASE
            WHEN v_should_ban THEN 'Mechanic banned for 24 hours due to 3 declines'
            ELSE 'Decline recorded. -1 cumulative star (avg changed by ' || ROUND(v_rating_penalty, 4) || ')'
        END
    );

    RETURN v_result;

EXCEPTION
    WHEN OTHERS THEN
        RETURN jsonb_build_object(
            'success', false,
            'error', SQLERRM,
            'message', 'Failed to handle mechanic decline'
        );
END;
$$ LANGUAGE plpgsql;

-- =====================================================
-- VERIFICATION QUERY
-- =====================================================
-- Run this to verify the function was updated correctly:
-- SELECT handle_mechanic_decline(
--     'your-mechanic-uuid'::UUID,
--     'your-request-uuid'::UUID,
--     'Test decline'
-- );
