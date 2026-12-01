# Backend

Supabase project (Postgres + PostGIS, Auth, Storage, Edge Functions). See `docs/CONCEPT.md` §11.

- [`supabase/`](supabase): database migrations, access rules and Edge Functions.
- [`refdata-pipeline/`](refdata-pipeline/README.md): builds the on-device reference database.
- [`api-tests/`](api-tests): checks real API responses against `contracts/openapi.yaml`.

## Local development

Requires Docker, Node.js and the [Supabase CLI](https://supabase.com/docs/guides/local-development). Nothing here touches a hosted project.

```bash
supabase start --workdir backend
```

After changing a migration, rebuild the database and run both test suites:

```bash
supabase db reset --workdir backend
supabase test db --workdir backend
cd backend/api-tests && npm ci && npm test
```

Stop the stack when you're done:

```bash
supabase stop --workdir backend
```

## Announcements

A short message at the top of the Feed for every user, signed in or not (for example "the aircraft type list stays small for now"). The apps read it with `get_announcements()` and let people dismiss it; nobody can write to the table through the API. Post with the script, which needs only a logged-in Supabase CLI:

```bash
backend/scripts/post_announcement.sh --local post "Title" "Body" ["German title" "German body"] [--expires 2026-12-31]
backend/scripts/post_announcement.sh --local list
backend/scripts/post_announcement.sh --local off <id>
```

`--remote` runs it against production. Without German text, German users see the English one. A changed text needs a new announcement, because people who dismissed the old one by id won't see an edit.

## Access rules

[`20261104100100_access.sql`](supabase/migrations/20261104100100_access.sql) denies everything by default, then grants specific columns and rows. New tables get no client access, and every new function in `public` must revoke `PUBLIC` execute, or the database tests fail.

Implemented endpoints: `/v1/checkins` (upload only), `/v1/config`, `/v1/devices`, `/v1/me/entitlements`, `/v1/me/progress` and `/v1/refdata/manifest`.

## Before going live

- Set up custom SMTP. Supabase's built-in email only delivers to project team members, so nobody else can sign up without it.
- Add the Apple and Google credentials and enable both providers in [`config.toml`](supabase/config.toml). Only email sign-in is enabled for now.
- Add `https://wingspot.site/auth/callback` to the allowed redirect URLs once the domain is registered and serves Universal Links.
- Before the end of 2026, when the legacy `anon` and `service_role` keys stop working: the Edge Functions already prefer the new keys ([`_shared/keys.ts`](supabase/functions/_shared/keys.ts)). Check that the hosted functions have `SUPABASE_PUBLISHABLE_KEYS` and `SUPABASE_SECRET_KEYS`, deploy `me`, `checkins` and `send-push`, then deactivate the legacy keys in the dashboard and test account deletion, photo deletion and a push notification (they can be activated again).

Email confirmation is on in the hosted project and off for local development. Never run `supabase config push`: it would copy local auth settings to the hosted project.
