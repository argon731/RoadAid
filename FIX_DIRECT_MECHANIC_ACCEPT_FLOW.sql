-- =====================================================
-- FIX: Direct Mechanic Accept Flow
-- =====================================================
-- Problem: accept_request_fifo might not properly handle 
--          direct_mechanic requests (routing_type = 'direct_mechanic')
-- 
-- Solution: Add explicit handling for direct_mechanic requests
--           similar to broadcast and shop_based
-- =====================================================

CREATE OR REPLACE FUNCTION accept_request_fifo(
    p_routing_id text,
    p_mechanic_user_id text
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
    v_request_id text;
    v_request_status text;
    v_assigned_mechanic text;
    v_routing_type text;
    v_request_type text;
    v_shop_id uuid;
    v_mechanic_shop_id uuid;
    v_rows_updated int;
BEGIN
    RAISE NOTICE '🔧 Starting accept_request_fifo for routing: %, mechanic: %', p_routing_id, p_mechanic_user_id;
    
    -- Get request details from routing
    SELECT request_id, routing_type
    INTO v_request_id, v_routing_type
    FROM request_routing 
    WHERE id = p_routing_id::uuid
    AND eligible_mechanic_id = p_mechanic_user_id::uuid;
    
    IF NOT FOUND THEN
        RAISE NOTICE '❌ Routing entry not found for routing_id: %, mechanic: %', p_routing_id, p_mechanic_user_id;
        RETURN false;
    END IF;
    
    RAISE NOTICE '✅ Routing found - request_id: %, routing_type: %', v_request_id, v_routing_type;
    
    -- Get request type and shop_id from service_requests
    SELECT status, assigned_mechanic_id, request_type, shop_id
    INTO v_request_status, v_assigned_mechanic, v_request_type, v_shop_id
    FROM service_requests 
    WHERE id = v_request_id::uuid;
    
    IF NOT FOUND THEN
        RAISE NOTICE '❌ Service request % not found', v_request_id;
        RETURN false;
    END IF;
    
    RAISE NOTICE '✅ Request found - status: %, type: %, routing_type: %, shop_id: %', 
        v_request_status, v_request_type, v_routing_type, v_shop_id;
    
    IF v_request_status != 'pending' OR v_assigned_mechanic IS NOT NULL THEN
        RAISE NOTICE '❌ Request % no longer available (status: %, assigned: %)', 
            v_request_id, v_request_status, v_assigned_mechanic;
        RETURN false;
    END IF;
    
    -- Get mechanic's shop_id
    SELECT shop_id INTO v_mechanic_shop_id
    FROM mechanic_availability_status
    WHERE mechanic_id = p_mechanic_user_id::uuid;
    
    RAISE NOTICE '✅ Mechanic shop: %', v_mechanic_shop_id;
    
    -- 🎯 NEW: Handle direct_mechanic requests 
    IF v_routing_type = 'direct_mechanic' OR v_request_type = 'direct_mechanic' THEN
        RAISE NOTICE '🎯 Handling as DIRECT MECHANIC request (customer selected this specific mechanic)';
        
        -- For direct mechanic selection, no shop validation needed
        -- Customer specifically chose this mechanic, so assign directly
        RAISE NOTICE '🔄 Assigning direct mechanic request...';
        
        UPDATE service_requests 
        SET 
            assigned_mechanic_id = p_mechanic_user_id::uuid,
            status = 'assigned',
            assigned_at = NOW(),
            updated_at = NOW()
        WHERE id = v_request_id::uuid
        AND status = 'pending' 
        AND assigned_mechanic_id IS NULL;
        
        GET DIAGNOSTICS v_rows_updated = ROW_COUNT;
        RAISE NOTICE '🔧 Rows updated: %', v_rows_updated;
        
        IF v_rows_updated = 0 THEN
            RAISE NOTICE '❌ Request % was just assigned to another mechanic', v_request_id;
            RETURN false;
        END IF;
        
        RAISE NOTICE '✅ Direct mechanic request assigned successfully';
        
        -- Update mechanic availability
        UPDATE mechanic_availability_status 
        SET 
            current_status = 'busy',
            current_request_id = v_request_id::uuid,
            is_accepting_requests = false,
            last_status_update = NOW()
        WHERE mechanic_id = p_mechanic_user_id::uuid;
        
        RAISE NOTICE '✅ Mechanic availability updated';
        
        -- Clean up routing table
        DELETE FROM request_routing 
        WHERE request_id = v_request_id::uuid;
        
        RAISE NOTICE '✅ Routing entries cleaned up';
        RAISE NOTICE '🎉 Direct mechanic request accepted successfully: %', v_request_id;
        RETURN true;
    END IF;
    
    -- Handle broadcast requests
    IF v_request_type = 'broadcast' OR v_routing_type = 'broadcast' THEN
        RAISE NOTICE '📢 Handling as broadcast request';
        DECLARE
            v_result jsonb;
        BEGIN
            SELECT accept_broadcast_request(
                v_request_id::uuid, 
                p_mechanic_user_id::uuid, 
                p_mechanic_user_id::uuid
            ) INTO v_result;
            
            IF v_result->>'success' = 'true' THEN
                RAISE NOTICE '✅ Broadcast request accepted successfully: %', v_request_id;
                RETURN true;
            ELSE
                RAISE NOTICE '❌ Broadcast request acceptance failed: %', v_result->>'error';
                RETURN false;
            END IF;
        END;
    END IF;
    
    -- Handle shop-based requests - verify mechanic belongs to the shop
    IF v_request_type = 'shop_based' AND v_shop_id IS NOT NULL THEN
        RAISE NOTICE '🏪 Validating shop isolation for shop-based request';
        IF v_mechanic_shop_id IS NULL OR v_mechanic_shop_id != v_shop_id THEN
            RAISE NOTICE '❌ Shop isolation violation: Mechanic shop % does not match request shop %', 
                v_mechanic_shop_id, v_shop_id;
            RETURN false;
        END IF;
        RAISE NOTICE '✅ Shop validation passed';
    END IF;
    
    -- Default: Race condition safe assignment for location-based requests
    RAISE NOTICE '🔄 Attempting to assign request...';
    UPDATE service_requests 
    SET 
        assigned_mechanic_id = p_mechanic_user_id::uuid,
        status = 'assigned',
        assigned_at = NOW(),
        updated_at = NOW()
    WHERE id = v_request_id::uuid
    AND status = 'pending' 
    AND assigned_mechanic_id IS NULL;
    
    GET DIAGNOSTICS v_rows_updated = ROW_COUNT;
    RAISE NOTICE '🔧 Rows updated: %', v_rows_updated;
    
    IF v_rows_updated = 0 THEN
        RAISE NOTICE '❌ Request % was just assigned to another mechanic (or status changed)', v_request_id;
        RETURN false;
    END IF;
    
    RAISE NOTICE '✅ Request assigned successfully';
    
    -- Update mechanic availability
    UPDATE mechanic_availability_status 
    SET 
        current_status = 'busy',
        current_request_id = v_request_id::uuid,
        is_accepting_requests = false,
        last_status_update = NOW()
    WHERE mechanic_id = p_mechanic_user_id::uuid;
    
    RAISE NOTICE '✅ Mechanic availability updated';
    
    -- Clean up routing table
    DELETE FROM request_routing 
    WHERE request_id = v_request_id::uuid;
    
    RAISE NOTICE '✅ Routing entries cleaned up';
    RAISE NOTICE '🎉 Request accepted successfully: % (type: %)', v_request_id, v_request_type;
    RETURN true;
    
EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE '💥 Error in accept_request_fifo: %', SQLERRM;
    RETURN false;
END;
$$;

COMMENT ON FUNCTION accept_request_fifo IS 
'Accept a service request with proper shop isolation and race condition handling. 
Handles direct_mechanic, broadcast, shop-based, and location-based requests correctly.
Now with explicit direct_mechanic handling and detailed logging.';

-- Grant permission
GRANT EXECUTE ON FUNCTION accept_request_fifo TO authenticated;


-- =====================================================================
-- VERIFICATION QUERY: Check if direct mechanic flow is working
-- =====================================================================
-- Run this after mechanic attempts to accept

-- Step 1: Check routing entry exists
SELECT 
  rr.id AS routing_id,
  rr.request_id,
  rr.routing_type,
  rr.eligible_mechanic_id,
  rr.is_notified,
  
  -- Service Request info
  sr.status AS request_status,
  sr.assigned_mechanic_id,
  sr.request_type,
  sr.title,
  
  -- Mechanic info
  up.first_name || ' ' || up.last_name AS mechanic_name,
  
  -- Check if matches
  CASE 
    WHEN rr.eligible_mechanic_id = sr.assigned_mechanic_id THEN '✅ MATCHED'
    WHEN sr.assigned_mechanic_id IS NULL THEN '⏳ NOT ASSIGNED YET'
    ELSE '❌ ASSIGNED TO SOMEONE ELSE'
  END AS assignment_status
FROM request_routing rr
INNER JOIN service_requests sr ON rr.request_id = sr.id
LEFT JOIN user_profiles up ON rr.eligible_mechanic_id = up.id
WHERE sr.created_at > NOW() - INTERVAL '1 hour'
  AND rr.routing_type = 'direct_mechanic'
ORDER BY sr.created_at DESC
LIMIT 10;


-- Step 2: Check mechanic availability status
SELECT 
  mas.mechanic_id,
  up.first_name || ' ' || up.last_name AS mechanic_name,
  mas.current_status,
  mas.is_accepting_requests,
  mas.current_request_id,
  mas.last_status_update
FROM mechanic_availability_status mas
INNER JOIN user_profiles up ON mas.mechanic_id = up.id
WHERE up.user_type = 'mechanic'
ORDER BY mas.last_status_update DESC
LIMIT 5;


-- Step 3: Check service request status
SELECT 
  id AS request_id,
  title,
  status,
  request_type,
  assigned_mechanic_id,
  created_at,
  assigned_at,
  accepted_at,
  
  -- Time since creation
  EXTRACT(EPOCH FROM (NOW() - created_at)) AS seconds_since_creation,
  
  -- Check if assigned
  CASE 
    WHEN assigned_mechanic_id IS NOT NULL THEN '✅ ASSIGNED'
    WHEN status = 'pending' THEN '⏳ WAITING FOR MECHANIC'
    ELSE '❌ ' || status
  END AS assignment_status
FROM service_requests
WHERE created_at > NOW() - INTERVAL '1 hour'
  AND request_type = 'direct_mechanic'
ORDER BY created_at DESC
LIMIT 10;


-- =====================================================================
-- DIAGNOSTIC: Check full flow for recent direct_mechanic request
-- =====================================================================
WITH recent_request AS (
  SELECT id FROM service_requests 
  WHERE request_type = 'direct_mechanic' 
  ORDER BY created_at DESC 
  LIMIT 1
)
SELECT 
  'Service Request' AS table_name,
  jsonb_build_object(
    'id', sr.id,
    'status', sr.status,
    'assigned_mechanic_id', sr.assigned_mechanic_id,
    'created_at', sr.created_at,
    'assigned_at', sr.assigned_at
  ) AS data
FROM service_requests sr, recent_request
WHERE sr.id = recent_request.id

UNION ALL

SELECT 
  'Request Routing' AS table_name,
  jsonb_build_object(
    'routing_id', rr.id,
    'routing_type', rr.routing_type,
    'eligible_mechanic_id', rr.eligible_mechanic_id,
    'is_notified', rr.is_notified,
    'exists', 'YES'
  ) AS data
FROM request_routing rr, recent_request
WHERE rr.request_id = recent_request.id

UNION ALL

SELECT 
  'Mechanic Availability' AS table_name,
  jsonb_build_object(
    'current_status', mas.current_status,
    'is_accepting_requests', mas.is_accepting_requests,
    'current_request_id', mas.current_request_id
  ) AS data
FROM mechanic_availability_status mas
INNER JOIN service_requests sr ON sr.assigned_mechanic_id = mas.mechanic_id
WHERE sr.id = (SELECT id FROM recent_request);


-- =====================================================================
-- MANUAL TEST: Simulate mechanic acceptance
-- =====================================================================
/*
-- Replace with actual IDs from your database:
SELECT accept_request_fifo(
  'ROUTING_ID_HERE',  -- Get from request_routing table
  'MECHANIC_USER_ID_HERE'  -- Mechanic's user_profiles.id
);

-- Should return TRUE if successful
-- Check logs with: SHOW server_log; (if available)
-- Or check the tables directly with queries above
*/
