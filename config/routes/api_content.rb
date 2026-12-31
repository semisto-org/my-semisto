# Parité interface ↔ API — domaine « contenu ». Tiré dans `namespace :api / :v1`
# par `draw(:api_content)` (config/routes.rb).
#
# Chaque route appelle la MÊME méthode de modèle que son pendant web ; les
# contrôleurs vivent sous `Api::V1::Content`. Les chemins FIXES (`…/reorder`,
# `…/bulk`) sont déclarés AVANT leurs voisins à `:id`.

# ── Gestes de spine sur tout recording ─────────────────────────────────────────
get    "recordings/:id/gestures",               to: "content/recording_gestures#gestures"
post   "recordings/:id/subscribers",            to: "content/recording_gestures#add_subscriber"
delete "recordings/:id/subscribers/:user_id",   to: "content/recording_gestures#remove_subscriber"
post   "recordings/:id/public_link",            to: "content/recording_gestures#create_public_link"
patch  "recordings/:id/public_link",            to: "content/recording_gestures#update_public_link"
post   "recordings/:id/up_next",                to: "content/recording_gestures#add_up_next"
delete "recordings/:id/up_next",                to: "content/recording_gestures#remove_up_next"

# ── Sous-tâches d'une tâche ou d'une carte ─────────────────────────────────────
patch  "recordings/:id/subtasks/reorder",       to: "content/todos#reorder_subtasks"
post   "recordings/:id/subtasks",               to: "content/todos#create_subtask"
delete "recordings/:id/subtasks/:subtask_id",   to: "content/todos#destroy_subtask"

# ── Tableau de messages ────────────────────────────────────────────────────────
post   "message_boards/:message_board_id/messages", to: "content/messages#create"
patch  "messages/:id",                              to: "content/messages#update"
post   "messages/:id/pin",                          to: "content/messages#pin"
delete "messages/:id/pin",                          to: "content/messages#unpin"
get    "message_boards/:message_board_id/categories",              to: "content/message_categories#index"
post   "message_boards/:message_board_id/categories",              to: "content/message_categories#create"
patch  "message_boards/:message_board_id/categories/:category_id", to: "content/message_categories#update"
delete "message_boards/:message_board_id/categories/:category_id", to: "content/message_categories#destroy"

# ── Brouillons ─────────────────────────────────────────────────────────────────
get    "drafts",                to: "content/drafts#index"
get    "drafts/shared/:token",  to: "content/drafts#shared"
post   "drafts",                to: "content/drafts#create"
get    "drafts/:id",            to: "content/drafts#show", constraints: { id: /\d+/ }
patch  "drafts/:id",            to: "content/drafts#update"
delete "drafts/:id",            to: "content/drafts#destroy"
post   "drafts/:id/publish",    to: "content/drafts#publish"
post   "drafts/:id/unschedule", to: "content/drafts#unschedule"
post   "drafts/:id/share",      to: "content/drafts#share"

# ── Docs & Fichiers ────────────────────────────────────────────────────────────
get    "vaults/:id",                   to: "content/vault_items#show"
post   "vaults/:vault_id/documents",   to: "content/vault_items#create_document"
patch  "documents/:id",                to: "content/vault_items#update_document"
post   "vaults/:vault_id/cloud_links", to: "content/vault_items#create_cloud_link"
patch  "cloud_links/:id",              to: "content/vault_items#update_cloud_link"
patch  "vaults/:id/reorder",           to: "content/vault_items#reorder"
patch  "vaults/:id/expansion",         to: "content/vault_items#expansion"
patch  "vault_folders/keep_open",      to: "content/vault_items#keep_open"
post   "vaults/:vault_id/bulk",        to: "content/vault_items#bulk"

# ── Tableau de cartes ──────────────────────────────────────────────────────────
patch  "card_tables/:card_table_id/columns/reorder", to: "content/card_tables#reorder_columns"
post   "card_tables/:card_table_id/columns",         to: "content/card_tables#create_column"
patch  "card_columns/:id",                           to: "content/card_tables#update_column"
post   "card_columns/:id/archive",                   to: "content/card_tables#archive_column"
delete "card_columns/:id",                           to: "content/card_tables#destroy_column"
post   "card_columns/:card_column_id/cards",         to: "content/card_tables#create_card"
patch  "cards/:id",                                  to: "content/card_tables#update_card"

# ── To-dos : tâches ────────────────────────────────────────────────────────────
post   "todosets/:todoset_id/todos/bulk",       to: "content/todos#bulk"
post   "todosets/:todoset_id/todos",            to: "content/todos#create_loose"
patch  "todolists/:todolist_id/todos/reorder",  to: "content/todos#reorder"
post   "todolists/:todolist_id/todos",          to: "content/todos#create"
patch  "todos/:id",                             to: "content/todos#update"
post   "todos/:id/nest",                        to: "content/todos#nest"
post   "todos/:id/unnest",                      to: "content/todos#unnest"

# ── To-dos : listes, groupes, outil, colline, modèles ──────────────────────────
patch  "todosets/:todoset_id/todolists/reorder",      to: "content/todolists#reorder"
post   "todosets/:todoset_id/todolists",              to: "content/todolists#create"
patch  "todolists/:id",                               to: "content/todolists#update"
post   "todolists/:id/hill",                          to: "content/todolists#track"
delete "todolists/:id/hill",                          to: "content/todolists#untrack"
patch  "todolists/:todolist_id/todo_groups/reorder",  to: "content/todolists#reorder_groups"
post   "todolists/:todolist_id/todo_groups",          to: "content/todolists#create_group"
patch  "todo_groups/:id",                             to: "content/todolists#update_group"
post   "todolists/:id/demote",                        to: "content/todolists#demote"
post   "todo_groups/:id/promote",                     to: "content/todolists#promote"
post   "todosets/:id/move",                           to: "content/todolists#move_todoset"
get    "todolist_templates",                          to: "content/todolists#templates"
post   "todosets/:todoset_id/template_copies",        to: "content/todolists#copy_template"
post   "todosets/:todoset_id/hill_chart_updates",     to: "content/todolists#hill_chart_update"

# ── Check-ins ──────────────────────────────────────────────────────────────────
post   "questionnaires/:questionnaire_id/questions", to: "content/questions#create"
patch  "questions/:id",                              to: "content/questions#update"
post   "questions/:question_id/answers",             to: "content/questions#answer"
post   "questions/:question_id/checkin_optout",      to: "content/questions#opt_out"
delete "questions/:question_id/checkin_optout",      to: "content/questions#opt_in"

# ── Dossiers de projets (accueil) ──────────────────────────────────────────────
patch  "folders/reorder", to: "content/folders#reorder"
get    "folders",         to: "content/folders#index"
post   "folders",         to: "content/folders#create"
patch  "folders/:id",     to: "content/folders#update"
delete "folders/:id",     to: "content/folders#destroy"

# ── En-tête de projet : santé, partage Nova ────────────────────────────────────
post   "projects/:project_id/needle_updates", to: "content/project_gestures#needle_update"
post   "projects/:project_id/nova_sharing",   to: "content/project_gestures#share_with_nova"
delete "projects/:project_id/nova_sharing",   to: "content/project_gestures#unshare_with_nova"

# ── Conception : calage d'une scène ────────────────────────────────────────────
patch  "concepts/:id/calibration", to: "content/concepts#calibrate"

# ── Réglages personnels de contenu (sans scope projecto) ───────────────────────
post   "mutes",                   to: "content/preferences#mute"
delete "mutes/:id",               to: "content/preferences#unmute"
post   "channel_mutes",           to: "content/preferences#mute_channel"
delete "channel_mutes",           to: "content/preferences#unmute_channel"
post   "thread_unfollows",        to: "content/preferences#unfollow_thread"
delete "thread_unfollows",        to: "content/preferences#follow_thread"
post   "my/boost_notifications",  to: "content/preferences#enable_boost_notifications"
delete "my/boost_notifications",  to: "content/preferences#disable_boost_notifications"
get    "my/notes",                to: "content/preferences#notes"
put    "my/notes",                to: "content/preferences#update_notes"
post   "my/notes/tabs",           to: "content/preferences#create_note_tab"
patch  "my/notes/tabs/:id",       to: "content/preferences#update_note_tab", constraints: { id: /\d+/ }
delete "my/notes/tabs/:id",       to: "content/preferences#destroy_note_tab", constraints: { id: /\d+/ }
patch  "my/notes/tabs/:id/move",  to: "content/preferences#move_note_tab", constraints: { id: /\d+/ }
