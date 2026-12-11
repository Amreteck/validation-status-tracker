/* Validation status tracker settings.
 *
 * Leave both values empty: edits are saved in each visitor's own browser.
 *
 * Fill both in to use the shared tracker with sign-in, roles and the Users (admin) tab:
 *   supabaseUrl  Project URL (Supabase dashboard > Project Settings > API)
 *   supabaseKey  Publishable key (sb_publishable_... or the legacy "anon" key).
 *                It is meant to be public. Never put the secret or service_role key here.
 * The database must be set up first with supabase/schema.sql.
 */
window.VT_CONFIG = {
  supabaseUrl: '',
  supabaseKey: '',
};
