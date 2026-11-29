# Horizore update server (Supabase)

How updates work:

1. You build an installer (`Horizore-1.4.1.pkg`), upload it to Supabase and add a row with its
   version and **commits** (one per line).
2. When you switch the row to **published**, every running Horizore hears about it within seconds
   (Supabase Realtime). Copies that are closed find it the next time they open; as a fallback the app
   also checks every 30 minutes.
3. The update window lists the commits. **Download** fetches the `.pkg`; **Install and Quit** saves
   the app's settings, opens the installer and quits so it can replace the app. Settings are kept:
   they live outside the app (preferences and the settings database).

Automatic checks can be turned off in Horizore ▸ Settings ▸ Updates. **Horizore ▸ Check for Updates…**
always works.

## One-time setup

1. Create a project at [supabase.com](https://supabase.com) (the free plan is enough).
2. Open **SQL Editor ▸ + ▸ Create a new snippet**, paste the contents of [`schema.sql`](schema.sql)
   and click **Run**. This creates the `releases` table, the public `releases` storage bucket and turns
   on Realtime for the table.
   - Already ran an older `schema.sql` (without Realtime)? Run [`realtime.sql`](realtime.sql) the
     same way. It is safe to run more than once.
3. Open **Project Settings ▸ API** (or **API Keys**) and copy:
   - the **Project URL**, e.g. `https://abcdefghijklmnop.supabase.co`
   - the **anon / publishable** key (public, safe to put in the app)

   ⚠️ Never copy the **service_role / secret** key into the app or the repo. It can change anything.
4. In Xcode, open `UpdateChecker.swift` and paste them into `UpdateConfig`:
   ```swift
   static let supabaseURL = "https://abcdefghijklmnop.supabase.co"
   static let anonKey = "eyJ…"   // or "sb_publishable_…"
   ```
5. Build and run, then choose **Horizore ▸ Check for Updates…**. With no releases yet it says
   you're up to date.

## Publishing a new version

1. **Version.** In Xcode (target ▸ General ▸ Version, `MARKETING_VERSION`) set the new version, e.g.
   `1.4.1`. It must be higher than what people have. Add it to `CHANGELOG.md`.
2. **Build the app.** **Product ▸ Archive**, then in the Organizer **Distribute App ▸ Copy App**
   (or **Custom ▸ Copy App**) and save it, e.g. to the Desktop. You get `Horizore.app`.
3. **Make the installer.** In Terminal, from this folder:
   ```sh
   ./make-pkg.sh ~/Desktop/Horizore.app
   ```
   It creates `Horizore-1.4.1.pkg` next to the app (the version is read from the app).
4. **Upload.** In Supabase open **Storage ▸ releases ▸ Upload file** and pick the `.pkg`. Click it ▸
   **Get URL** and copy the public link, e.g.
   `https://abcdefghijklmnop.supabase.co/storage/v1/object/public/releases/Horizore-1.4.1.pkg`.
5. **Add the release.** **Table Editor ▸ releases ▸ Insert ▸ Insert row**:

   | Column | What to type | Example |
   |---|---|---|
   | `version` | the new version | `1.4.1` |
   | `notes` | the commits, **one per line** (a leading `-` is fine) | `Fix cube flicker`<br>`Add object panel` |
   | `download_url` | the link from step 4 | `https://…/Horizore-1.4.1.pkg` |
   | `min_macos` | oldest macOS it runs on, or empty | `12.0` |
   | `published` | **false** for now | `false` |

   Leave `id` and `published_at` empty; they fill themselves in. **Save**.
6. **Publish.** Check the row (paste the link in a browser: it should download the `.pkg`), then set
   `published` to **true** and **Save**. Running copies of Horizore show the update right away.

To pull a broken release, set its `published` back to **false**.

Tip: to copy your git commits since the last release, run in the project folder
`git log --pretty="- %s" v1.4.0..HEAD` (replace `v1.4.0` with the previous release's tag) and paste
the output into `notes`.

## What users see

Horizore and its installer aren't signed with an Apple Developer ID, so the first time macOS may block
the installer. Click **Done**, open **System Settings ▸ Privacy & Security** and click **Open Anyway**
next to the installer, then follow the installer. Horizore then opens with all its settings.

## Keep the bundle identifier the same

Settings are stored per bundle identifier (`PRODUCT_BUNDLE_IDENTIFIER`). As long as it doesn't change
between versions, every update keeps the settings. Changing it would start the app with fresh settings.
