-- =====================================================
-- TEST IF is_mechanic_banned FUNCTION EXISTS
-- =====================================================
-- This calls the function to see what it returns

SELECT * FROM is_mechanic_banned('e4cbf14b-5729-45ef-a124-1f2e05acad8c');

-- If you get "function does not exist" error, you need to run:
-- ADD_MISSING_IS_MECHANIC_BANNED_FUNCTION.sql

-- If it returns { is_banned: true }, then database still thinks you're banned
-- If it returns { is_banned: false }, then problem is in Flutter app cache
