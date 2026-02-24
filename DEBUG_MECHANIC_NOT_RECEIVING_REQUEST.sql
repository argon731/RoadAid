-- =====================================================
-- DEBUG: Bakit hindi natatanggap ng mechanic ang request?
-- =====================================================
-- Customer created request pero hindi lumalabas sa mechanic screen

-- Step 1: CHECK the service request details
-- Replace 'yuji fuma' with actual mechanic name or use request ID
SELECT 
  sr.id AS request_id,
  sr.title,
  sr.status,
  sr.request_type,
  sr.created_at,
  
  -- CUSTOMER INFO
  sr.customer_id,
  c.first_name || ' ' || c.last_name AS customer_name,
  
  -- MECHANIC ASSIGNMENT
  sr.assigned_mechanic_id,
  m.first_name || ' ' || m.last_name AS assigned_mechanic_name,
  m.email AS mechanic_email,
  
  -- PROVIDER INFO
  sr.provider_id,
  sp.user_id AS provider_user_id,
  
  -- REQUEST FLAGS
  sr.is_broadcast_request,
  sr.can_accept_by_any_mechanic,
  sr.broadcast_status,
  
  -- TIMESTAMPS
  sr.broadcast_started_at,
  sr.accepted_at,
  sr.rejected_at

FROM service_requests sr
LEFT JOIN user_profiles c ON sr.customer_id = c.id
LEFT JOIN user_profiles m ON sr.assigned_mechanic_id = m.id
LEFT JOIN service_providers sp ON sr.provider_id = sp.id
WHERE sr.created_at > NOW() - INTERVAL '1 hour'  -- Recent requests only
ORDER BY sr.created_at DESC
LIMIT 10;

-- Step 2: CHECK if mechanic ID matches
-- Replace these with actual values:
SELECT 
  up.id AS mechanic_user_id,
  up.first_name || ' ' || up.last_name AS mechanic_name,
  up.email,
  sp.id AS provider_id,
  sm.shop_id,
  sm.is_active AS shop_active,
  sm.is_available AS shop_available
FROM user_profiles up
LEFT JOIN service_providers sp ON up.id = sp.user_id
LEFT JOIN shop_mechanics sm ON up.id = sm.mechanic_id
WHERE up.user_type = 'mechanic'
  AND (up.first_name ILIKE '%yuji%' OR up.last_name ILIKE '%fuma%' OR up.email ILIKE '%yuji%');

-- Step 3: CHECK request broadcasts (if using broadcast system)
SELECT 
  rb.id,
  rb.request_id,
  rb.mechanic_id,
  m.first_name || ' ' || m.last_name AS mechanic_name,
  rb.notification_sent_at,
  rb.viewed_at,
  rb.response_status,
  rb.distance_km
FROM request_broadcasts rb
LEFT JOIN user_profiles m ON rb.mechanic_id = m.id
WHERE rb.request_id IN (
  SELECT id FROM service_requests 
  WHERE created_at > NOW() - INTERVAL '1 hour'
)
ORDER BY rb.notification_sent_at DESC;

-- =====================================================
-- COMMON ISSUES AND FIXES
-- =====================================================

-- ISSUE 1: assigned_mechanic_id is NULL
-- Fix: Update the request with correct mechanic ID
/*
UPDATE service_requests
SET 
  assigned_mechanic_id = 'CORRECT-MECHANIC-UUID',
  provider_id = 'CORRECT-PROVIDER-UUID',
  updated_at = NOW()
WHERE id = 'REQUEST-UUID-HERE';
*/

-- ISSUE 2: provider_id doesn't match mechanic
-- Fix: Set correct provider_id from service_providers table
/*
UPDATE service_requests sr
SET 
  provider_id = sp.id,
  updated_at = NOW()
FROM service_providers sp
WHERE sr.assigned_mechanic_id = sp.user_id
  AND sr.id = 'REQUEST-UUID-HERE';
*/

-- ISSUE 3: Request status is wrong
-- Fix: Set status to 'pending' so mechanic can see it
/*
UPDATE service_requests
SET 
  status = 'pending',
  updated_at = NOW()
WHERE id = 'REQUEST-UUID-HERE';
*/

-- ISSUE 4: Direct mechanic request not using correct field
-- Fix for create_direct_mechanic_request function:
/*
-- Check if function properly sets assigned_mechanic_id:
SELECT 
  id,
  assigned_mechanic_id,
  provider_id,
  request_type,
  status
FROM service_requests
WHERE id = 'REQUEST-UUID-HERE';
*/

-- =====================================================
-- REAL-TIME SUBSCRIPTION CHECK
-- =====================================================
-- Check if mechanic's real-time subscription filter is correct

-- Mechanic should be listening to:
-- 1. WHERE assigned_mechanic_id = mechanic.id
-- 2. WHERE provider_id IN (SELECT id FROM service_providers WHERE user_id = mechanic.id)
-- 3. WHERE status = 'pending'

-- Test query that mechanic's subscription should use:
SELECT 
  id,
  title,
  description,
  status,
  created_at
FROM service_requests
WHERE assigned_mechanic_id = 'MECHANIC-USER-ID'  -- Replace with actual mechanic user ID
  AND status = 'pending'
ORDER BY created_at DESC;

-- Alternative: Check by provider_id
SELECT 
  sr.id,
  sr.title,
  sr.description,
  sr.status,
  sr.created_at
FROM service_requests sr
WHERE sr.provider_id IN (
  SELECT id FROM service_providers WHERE user_id = 'MECHANIC-USER-ID'
)
  AND sr.status = 'pending'
ORDER BY sr.created_at DESC;

-- =====================================================
-- QUICK FIX: Manually notify mechanic
-- =====================================================
-- If the request exists but mechanic didn't get notified:

-- 1. Get the latest request ID and mechanic ID
SELECT 
  sr.id AS request_id,
  sr.assigned_mechanic_id,
  m.first_name || ' ' || m.last_name AS mechanic_name
FROM service_requests sr
JOIN user_profiles m ON sr.assigned_mechanic_id = m.id
WHERE sr.created_at > NOW() - INTERVAL '10 minutes'
ORDER BY sr.created_at DESC
LIMIT 1;

-- 2. Insert manual notification
/*
INSERT INTO notifications (user_id, title, body, type, data, read, created_at)
VALUES (
  'MECHANIC-USER-ID',
  'New Service Request',
  'You have a new service request waiting',
  'service_request',
  jsonb_build_object('request_id', 'REQUEST-ID-HERE'),
  false,
  NOW()
);
*/

-- =====================================================
-- VERIFY MECHANIC CAN SEE REQUEST
-- =====================================================
-- Run this with mechanic's actual user ID to see what they should see:
SELECT 
  sr.id,
  sr.title,
  sr.status,
  sr.assigned_mechanic_id,
  sr.provider_id,
  sr.created_at,
  c.first_name || ' ' || c.last_name AS customer_name
FROM service_requests sr
LEFT JOIN user_profiles c ON sr.customer_id = c.id
WHERE (
  sr.assigned_mechanic_id = 'MECHANIC-USER-ID'
  OR sr.provider_id IN (
    SELECT id FROM service_providers WHERE user_id = 'MECHANIC-USER-ID'
  )
)
  AND sr.status IN ('pending', 'awaiting_payment', 'paid')
ORDER BY sr.created_at DESC;
