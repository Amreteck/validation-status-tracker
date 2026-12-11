# Validation status tracker

A one-page tracker for equipment qualification (QPRA, URS, IQ, OQ, PQ, summary reports), process validation work packages and equipment periodic reviews.

- Lifecycle matrix, status by area and a process validation timeline
- Filterable document tables with inline status changes, editing, adding and deleting
- Periodic review scheduling by risk category and interval
- Change log, undo, CSV export (opens in Excel) and JSON backup and import

All equipment, documents, names and dates are made-up sample data. Edits are saved in your own browser (localStorage) only.

The site is a single static `index.html` with no build step, served by GitHub Pages.

## Shared tracker with sign-in (optional)

Fill in `config.js` with a Supabase project's URL and publishable key to turn on accounts, roles and the **Users** admin tab:

1. Create a Supabase project and run `supabase/schema.sql` in its SQL Editor.
2. In Authentication > URL Configuration, set the Site URL to this site's address.
3. Put the Project URL and publishable key in `config.js` (never the secret or service_role key).
4. Create the first account on the site: it becomes the admin. Admins invite others by email in the Users tab and set each person's role: Viewer, Editor or Admin.

With `config.js` empty, edits are saved in each visitor's own browser instead.
