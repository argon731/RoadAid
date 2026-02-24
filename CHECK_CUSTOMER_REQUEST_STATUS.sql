-- =====================================================
-- CHECK CUSTOMER'S CURRENT REQUEST STATUS
-- =====================================================
-- This shows what the customer is seeing and why

-- Find the most recent service request for this customer
SELECT 
    sr.id as request_id,
    sr.status,
    sr.assigned_mechanic_id,
    sr.rejection_reason,
    sr.created_at,
    sr.updated_at,
    up.first_name || ' ' || up.last_name as customer_name,
    mech.first_name || ' ' || mech.last_name as mechanic_name
FROM service_requests sr
LEFT JOIN user_profiles up ON sr.customer_id = up.id
LEFT JOIN user_profiles mech ON sr.assigned_mechanic_id = mech.id
WHERE sr.created_at > NOW() - INTERVAL '1 hour'  -- Last hour
ORDER BY sr.created_at DESC
LIMIT 5;

-- Check if there are any requests showing mechanic "yuji fuma"
SELECT 
    sr.id,
    sr.status,
    sr.assigned_mechanic_id,
    sr.created_at,
    up.first_name || ' ' || up.last_name as customer_name
FROM service_requests sr
LEFT JOIN user_profiles up ON sr.customer_id = up.id
WHERE sr.assigned_mechanic_id = 'e4cbf14b-5729-45ef-a124-1f2e05acad8c'  -- yuji fuma
AND sr.status NOT IN ('completed', 'cancelled')
ORDER BY sr.created_at DESC;
