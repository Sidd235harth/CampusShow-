# CampusShow

CampusShow is a campus event booking app built with Expo, TypeScript, Expo Router, and Supabase.

## Phase 1 setup

1. Install Node.js 22.13 or newer and npm.
2. Create a Supabase project.
3. In Supabase, open **SQL Editor**, paste the contents of [`supabase/schema.sql`](supabase/schema.sql), and run it. It creates the schema, read policies, safe seat inventory view, and demo data.
4. Copy the environment template and set `EXPO_PUBLIC_SUPABASE_URL` and `EXPO_PUBLIC_SUPABASE_PUBLISHABLE_KEY` from the Supabase project Connect panel. In PowerShell:

   ```powershell
   Copy-Item .env.example .env
   notepad .env
   ```

   The publishable key is intended for client use; never put a service-role key in the app.
5. Install dependencies and start Expo:

   ```powershell
   npm.cmd install
   npx.cmd expo install expo-router react-native-safe-area-context react-native-screens expo-linking expo-constants expo-status-bar expo-sqlite react-native-url-polyfill react-dom react-native-web
   npx.cmd expo install --fix
   npx.cmd expo start --clear
   ```

6. In the Supabase dashboard, check **Authentication > URL Configuration** and leave email/password enabled. For a fast campus demo, you can disable email confirmation under **Authentication > Providers > Email**; otherwise new users must confirm the email before signing in.

The app starts with email/password sign-up and sign-in. Session persistence uses Expo SQLite local storage. No database credentials are checked into the repository.

## Current schema scope

The schema separates venue metadata from per-show seat inventory. Open-air shows use a quantity picker in a later phase because their venue has `has_seat_map = false` and the seed does not create seat rows for them. Direct client writes to seats and bookings are revoked; Phase 3 will add the transactional RPC functions for holds and confirmation.
