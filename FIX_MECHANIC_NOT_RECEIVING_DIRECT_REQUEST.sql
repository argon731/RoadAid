-- =====================================================================
-- FIX: Mechanic Not Receiving Direct Request
-- =====================================================================
-- PROBLEM: create_direct_mechanic_request inserts into service_requests
--          but mechanic's listener (MechanicRequestService) only watches
--          request_routing and request_broadcasts tables
--
-- SOLUTION: Modify create_direct_mechanic_request to also insert into
--           request_routing so existing listener picks it up
--
-- UPDATE: Added ON CONFLICT clause to handle duplicate key constraint
--         "request_routing_unique_mechanic_per_request" gracefully
-- =====================================================================

-- Drop and recreate the function with request_routing insert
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
  v_provider_id UUID;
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
    p_mechanic_id,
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

  -- 🔥 FIX: Insert into request_routing so mechanic's listener picks it up
  -- Use ON CONFLICT to handle duplicate entries gracefully (e.g., if customer retries)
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
    'direct_mechanic', -- Direct mechanic selection routing
    false, -- Will be marked true when popup shown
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
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Grant execute permission
GRANT EXECUTE ON FUNCTION create_direct_mechanic_request TO authenticated;

COMMENT ON FUNCTION create_direct_mechanic_request IS 
'Create a service request sent directly to a specific mechanic (not broadcast). 
Also inserts into request_routing table so mechanic receives real-time notification.';


-- =====================================================================
-- VERIFICATION QUERY: Check if request was properly created
-- =====================================================================
-- Run this after customer creates request

SELECT 
  -- Service Request
  sr.id AS request_id,
  sr.title,
  sr.status,
  sr.assigned_mechanic_id,
  sr.provider_id,
  sr.request_type,
  sr.created_at AS request_created,
  
  -- Request Routing (should exist for direct requests now)
  rr.id AS routing_id,
  rr.eligible_mechanic_id,
  rr.is_notified,
  rr.created_at AS routing_created,
  
  -- Mechanic Info
  up.first_name || ' ' || up.last_name AS mechanic_name,
  sp.is_available AS mechanic_available,
  
  -- Check if in shop_mechanics
  sm.shop_id,
  sm.is_active AS shop_active
FROM service_requests sr
LEFT JOIN request_routing rr ON sr.id = rr.request_id
LEFT JOIN user_profiles up ON sr.assigned_mechanic_id = up.id
LEFT JOIN service_providers sp ON sp.user_id = up.id
LEFT JOIN shop_mechanics sm ON sm.mechanic_id = up.id
WHERE sr.created_at > NOW() - INTERVAL '1 hour'
  AND sr.request_type = 'direct_mechanic'
ORDER BY sr.created_at DESC
LIMIT 10;


-- =====================================================================
-- Manual Fix for Existing Request (if needed)
-- =====================================================================
-- If customer already created request but mechanic didn't receive it,
-- run this to insert the missing request_routing entry:

/*
-- Step 1: Find the request ID
SELECT id, title, assigned_mechanic_id, created_at 
FROM service_requests 
WHERE customer_id = 'YOUR_USER_ID_HERE'
  AND status = 'pending'
ORDER BY created_at DESC 
LIMIT 5;

-- Step 2: Insert into request_routing (replace UUIDs with actual values)
INSERT INTO request_routing (
  request_id,
  eligible_mechanic_id,
  routing_type,
  is_notified,
  created_at
) VALUES (
  'REQUEST_ID_FROM_STEP_1',  -- Replace with actual request ID
  'MECHANIC_ID_FROM_STEP_1',  -- Replace with assigned_mechanic_id
  'direct_mechanic',          -- Direct mechanic selection
  false,
  NOW()
)
ON CONFLICT (request_id, eligible_mechanic_id) 
DO UPDATE SET 
  routing_type = 'direct_mechanic',
  is_notified = false,
  created_at = NOW();

-- Mechanic should now receive the request!
*/


-- =====================================================================
-- DIAGNOSTIC: Check why mechanic not receiving
-- =====================================================================
SELECT 
  'Request exists?' AS check_type,
  CASE 
    WHEN COUNT(*) > 0 THEN '✅ YES' 
    ELSE '❌ NO' 
  END AS result,
  COUNT(*) AS count
FROM service_requests sr
WHERE sr.status = 'pending'
  AND sr.request_type = 'direct_mechanic'
  AND sr.created_at > NOW() - INTERVAL '1 hour'

UNION ALL

SELECT 
  'Routing exists?' AS check_type,
  CASE 
    WHEN COUNT(*) > 0 THEN '✅ YES' 
    ELSE '❌ NO - THIS IS THE PROBLEM!' 
  END AS result,
  COUNT(*) AS count
FROM service_requests sr
INNER JOIN request_routing rr ON sr.id = rr.request_id
WHERE sr.status = 'pending'
  AND sr.request_type = 'direct_mechanic'
  AND sr.created_at > NOW() - INTERVAL '1 hour'

UNION ALL

SELECT 
  'Mechanic available?' AS check_type,
  CASE 
    WHEN bool_and(sp.is_available) THEN '✅ YES' 
    ELSE '❌ NO - Mechanic offline!' 
  END AS result,
  COUNT(*) AS count
FROM service_requests sr
INNER JOIN service_providers sp ON sp.user_id = sr.assigned_mechanic_id
WHERE sr.status = 'pending'
  AND sr.request_type = 'direct_mechanic'
  AND sr.created_at > NOW() - INTERVAL '1 hour';
