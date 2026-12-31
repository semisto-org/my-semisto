# Parité interface ↔ API — domaine « projets ». Tiré dans `namespace :api / :v1`
# par `draw(:api_projects)` (config/routes.rb).
#
# Règle de ce fichier : tout ce qui pend sous `/projects/…` y pend par
# `:project_id`, jamais par `:id` — `/projects/:id` est la ressource déclarée au
# registre (`Api::V1::ResourceRegistry`, actions index/show/create/update), et
# le gate de complétude compte toute action CRUD montée sous `/projects/:id…`.

# ── Les gestes d'un projet (ProjectsController) ─────────────────────────────
post   "projects/from_template",          to: "projects/gestures#from_template"
patch  "projects/:project_id/star",       to: "projects/gestures#star"
delete "projects/:project_id/star",       to: "projects/gestures#unstar"
patch  "projects/:project_id/filing",     to: "projects/gestures#filing"
post   "projects/:project_id/trash",      to: "projects/gestures#trash"
post   "projects/:project_id/merge",      to: "projects/gestures#merge"
post   "projects/:project_id/template",   to: "projects/gestures#save_as_template"
delete "projects/:project_id/icon",       to: "projects/gestures#remove_icon"
patch  "projects/:project_id/chat",       to: "projects/gestures#chat"

# ── Personnes du projet (Projects::PeopleController, Projects::GroupsController)
post   "projects/:project_id/invitations",          to: "projects/people_gestures#invitee"
patch  "projects/:project_id/people/:user_id/role", to: "projects/people_gestures#role"
patch  "projects/:project_id/notifications",        to: "projects/people_gestures#notifications"
post   "projects/:project_id/hub_groups",           to: "projects/people_gestures#create_group"

# ── Le dock d'outils (ToolsController) — `reorder` AVANT `:id` ───────────────
patch  "projects/:project_id/tools/reorder", to: "projects/tools#reorder"
patch  "projects/:project_id/tools/:id",     to: "projects/tools#update"
delete "projects/:project_id/tools/:id",     to: "projects/tools#destroy"

# ── L'amont et le suivi d'un design (Projects::*Controller) ─────────────────
patch "projects/:project_id/follow_up",                to: "projects/design_records#follow_up"
patch "projects/:project_id/plant_records/:id",        to: "projects/design_records#plant_record"
patch "projects/:project_id/interview",                to: "projects/design_records#interview"
patch "projects/:project_id/site_analysis",            to: "projects/design_records#site_analysis"
post  "projects/:project_id/methodology/toggle",       to: "projects/design_records#toggle_methodology"
patch "projects/:project_id/methodology_items/:id",    to: "projects/design_records#methodology_notes"
patch "projects/:project_id/soil_samples/:id",         to: "projects/design_records#soil_sample"
patch "projects/:project_id/quotes/:id",               to: "projects/quotes#update"
patch "projects/:project_id/quote_lines/:id",          to: "projects/quotes#update_line"
patch "projects/:project_id/holders/:holder_id/contact", to: "projects/holder_contacts#update"
patch "projects/:project_id/worksite_photos",          to: "projects/worksite_photos#update"

# ── Conception : l'éditeur du plan (Conception::*Controller) ────────────────
scope "conception", module: "conception", as: "conception" do
  patch  "annotations/:id",         to: "annotations#update"
  patch  "canvas_features/:id",     to: "canvas_features#update"
  patch  "patches/:id",             to: "patches#update"
  post   "patches/:id/items",       to: "patches#add_item"
  post   "patches/:id/markers",     to: "patches#place_markers"
  delete "patches/:id/markers",     to: "patches#clear_markers"
  patch  "patch_items/:id",         to: "patch_items#update"
  patch  "plant_markers/:id",       to: "plant_markers#update"
  patch  "sketch_layers/:id",       to: "sketch_layers#update"
  post   "concepts/:id/data_layers",    to: "concepts#data_layers"
  post   "concepts/:id/survey",         to: "concepts#survey"
  post   "concepts/:id/isolated_plant", to: "concepts#isolated_plant"
  patch  "backgrounds/:id",         to: "backgrounds#update"
  delete "backgrounds/:id",         to: "backgrounds#destroy"
  post   "versions",                to: "versions#create"
  post   "versions/:id/restore",    to: "versions#restore"
  post   "palette_items",           to: "palette_items#create"
  patch  "palette_items/:id",       to: "palette_items#update"
  delete "palette_items/:id",       to: "palette_items#destroy"
  delete "designs/:design_id/publication", to: "publications#destroy"
end
patch "conceptio/settings", to: "conceptio_settings#update"

# ── Discussions : pings, salons, bots ───────────────────────────────────────
patch  "pings/:id/name",       to: "pings#rename"
post   "pings/:id/members",    to: "pings#add_member"
delete "pings/:id/membership", to: "pings#leave"
patch  "pings/:id/cover",      to: "pings#cover"
delete "pings/:id/cover",      to: "pings#remove_cover"
patch  "pings/:ping_id/messages/:id",       to: "ping_messages#update"
delete "pings/:ping_id/messages/:id",       to: "ping_messages#destroy"
post   "pings/:ping_id/messages/:id/boost", to: "ping_messages#boost"
delete "pings/:ping_id/messages/:id/boost", to: "ping_messages#unboost"
delete "pings/:ping_id/messages/:id/preview", to: "ping_messages#hide_preview"
post   "recordings/:recording_id/lines/:id/boost", to: "campfire_lines#boost"
delete "recordings/:recording_id/lines/:id/boost", to: "campfire_lines#unboost"
delete "recordings/:recording_id/lines/:id/preview", to: "campfire_lines#hide_preview"
get    "recordings/:recording_id/chatbots",                to: "chatbots#index"
post   "recordings/:recording_id/chatbots",                to: "chatbots#create"
patch  "recordings/:recording_id/chatbots/:id",            to: "chatbots#update"
delete "recordings/:recording_id/chatbots/:id",            to: "chatbots#destroy"
post   "recordings/:recording_id/chatbots/:id/regenerate", to: "chatbots#regenerate"

# ── Calendrier et pointages ─────────────────────────────────────────────────
post  "calendar/events", to: "calendar_events#create"
post  "timesheets",      to: "timesheet_entries#create"
get   "timesheets/:id",  to: "timesheet_entries#show"
patch "timesheets/:id",  to: "timesheet_entries#update"

# ── Contacto ────────────────────────────────────────────────────────────────
scope "contacto", module: "contacto", as: "contacto" do
  get    "contacts",                   to: "contacts#index"
  get    "contacts/duplicates",        to: "contacts#duplicates"
  post   "contacts/logos",             to: "contacts#logos"
  get    "contacts/:id",               to: "contacts#show"
  post   "contacts",                   to: "contacts#create"
  patch  "contacts/:id",               to: "contacts#update"
  delete "contacts/:id",               to: "contacts#destroy"
  post   "contacts/:id/portal_access", to: "contacts#portal_access"
end
