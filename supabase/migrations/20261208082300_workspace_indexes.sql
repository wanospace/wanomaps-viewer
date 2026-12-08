-- Indexes for the columns every RLS policy filters on (workspace_id) and for cascading deletes
-- (performance advisor, 8 Dec 2026). created_by keys on child tables are left unindexed:
-- shortcut: user deletion scans them, fine while workspaces are personal; index when accounts share data.
create index projects_workspace on public.projects (workspace_id);
create index layers_workspace on public.layers (workspace_id);
create index layers_project on public.layers (project_id);
create index field_records_workspace on public.field_records (workspace_id);
create index field_records_project on public.field_records (project_id);
create index attachments_workspace on public.attachments (workspace_id);
create index attachments_area on public.attachments (area_id);
create index analysis_results_workspace on public.analysis_results (workspace_id);
create index area_boundary_versions_workspace on public.area_boundary_versions (workspace_id);
create index areas_category on public.areas (category_id);
create index workspaces_created_by on public.workspaces (created_by);
