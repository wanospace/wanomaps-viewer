# Phase 05 S1 — backend foundation (done, 8 December 2026)

The owner approved the proposal on 8 December 2026 ("Setuju semua").

## Applied to Supabase `zbvnywrvxkrvkwdqfubt`

| Migration (recorded version) | Contents |
|---|---|
| `20261208082018_workspaces_areas.sql` | See the list below. |
| `20261208082300_workspace_indexes.sql` | Indexes on `workspace_id` (used by every policy) and on cascading keys |

The first migration contains:
- PostGIS 3.3.7 in schema `extensions`
- workspaces, members (owner / editor / viewer) and a personal workspace at sign-up; the existing owner account was backfilled
- area categories: 7 built-in, plus custom ones per workspace
- areas with server-side boundary validation, area / perimeter on the ellipsoid, versions and boundary history
- `validate_boundary`, `area_overlaps`
- projects, layers, field records, attachments, analysis results
- append-only activity log written by triggers
- RLS on every table
- private buckets `projects` and `attachments` with workspace-folder policies

Data written: one workspace and its membership for the owner's existing account. Nothing else was written, and no existing data was changed.

## Test: `supabase/tests/phase5_rls_test.sql`

Run in one transaction that always rolls back. Afterwards there were no test users left (checked). **19 / 19 passed:**
- a personal workspace for each new member
- area of 0.01° × 0.01° at 1° S: **1,230,727 m²**, equal to the closed-form WGS 84 ellipsoid value
- self-intersection rejected with its reason; empty geometry and lines rejected
- an area cannot be created in another member's workspace
- a boundary edit bumps the version and keeps the old boundary; the workspace cannot be changed
- the overlap warning finds the overlapping area
- a project takes its workspace from its area, even when the client sends another one
- archiving is recorded in the activity log; clients cannot write history
- storage: a member can write to their own workspace folder, but not to another one
- the other member sees **nothing** of workspace 1 (areas, projects, records, history, activity, workspace, files), and cannot edit, delete or add
- signed-out clients have no access
- account deletion removes the personal workspace and its areas

## Advisors after the migrations

- **Security:**
  - `is_member` and `delete_my_account` are callable by signed-in users. This is intended: `is_member` only answers about the caller's own membership.
  - Leaked-password protection is off. This is an open owner task in the dashboard.
- **Performance:** foreign keys without an index were fixed by the second migration. "Unused index" notices are expected on empty tables.

## Shortcuts (known limits)

- Workspace membership is read-only, and the personal workspace is deleted with its owner. Sharing needs an ownership hand-over first (Phase 07).
- `created_by` keys on child tables are not indexed. This is fine while workspaces are personal.
- Storage objects of a deleted account are not removed automatically. Account deletion should also empty the workspace folders; this is planned with S4, when the phone uploads files.
- **Free-plan limits:** a 50 MB maximum file size and 1 GB of storage in total. Large WMP packages (> 50 MB) cannot be uploaded until the storage decision (proposal §6) is made.
