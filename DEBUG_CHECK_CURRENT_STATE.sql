-- =====================================================
-- CHECK EXACT DATABASE STATE RIGHT NOW
-- =====================================================
-- This shows EXACTLY what's in both tables

-- Check user_profiles
SELECT 
    'user_profiles' as source,
    id,
    email,
    first_name || ' ' || last_name as name,
    is_banned,
    ban_until,
    ban_reason,
    decline_count,
    role
FROM user_profiles 
WHERE id = 'e4cbf14b-5729-45ef-a124-1f2e05acad8c';

-- Check service_providers
SELECT 
    'service_providers' as source,
    id as provider_id,
    user_id,
    is_banned,
    ban_until,
    ban_reason,
    decline_count,
    rating
FROM service_providers 
WHERE user_id = 'e4cbf14b-5729-45ef-a124-1f2e05acad8c';

-- Check mechanic_availability_status
SELECT 
    'availability_status' as source,
    mechanic_id,
    current_status,
    is_accepting_requests,
    updated_at
FROM mechanic_availability_status 
WHERE mechanic_id = 'e4cbf14b-5729-45ef-a124-1f2e05acad8c';
