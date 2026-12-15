# Parité interface ↔ API — domaine « contenu ». Tiré dans `namespace :api / :v1`
# par `draw(:api_contenu)` (config/routes.rb).
#
# Chaque route appelle la MÊME méthode de modèle que son pendant web ; les
# contrôleurs vivent sous `Api::V1::Contenu`. Les chemins FIXES (`…/reorder`,
# `…/bulk`) sont déclarés AVANT leurs voisins à `:id`.

# ── Gestes de spine sur tout recording ─────────────────────────────────────────
get    "recordings/:id/gestures",               to: "contenu/recording_gestures#gestures"
post   "recordings/:id/close_comments",         to: "contenu/recording_gestures#close_comments"
post   "recordings/:id/reopen_comments",        to: "contenu/recording_gestures#reopen_comments"
post   "recordings/:id/subscribers",            to: "contenu/recording_gestures#add_subscriber"
delete "recordings/:id/subscribers/:user_id",   to: "contenu/recording_gestures#remove_subscriber"
post   "recordings/:id/public_link",            to: "contenu/recording_gestures#create_public_link"
patch  "recordings/:id/public_link",            to: "contenu/recording_gestures#update_public_link"
post   "recordings/:id/up_next",                to: "contenu/recording_gestures#add_up_next"
delete "recordings/:id/up_next",                to: "contenu/recording_gestures#remove_up_next"

# ── Sous-tâches d'une tâche ou d'une carte ─────────────────────────────────────
patch  "recordings/:id/subtasks/reorder",       to: "contenu/todos#reorder_subtasks"
post   "recordings/:id/subtasks",               to: "contenu/todos#create_subtask"
delete "recordings/:id/subtasks/:subtask_id",   to: "contenu/todos#destroy_subtask"

# ── Tableau de messages ────────────────────────────────────────────────────────
post   "message_boards/:message_board_id/messages", to: "contenu/messages#create"
patch  "messages/:id",                              to: "contenu/messages#update"
post   "messages/:id/pin",                          to: "contenu/messages#pin"
delete "messages/:id/pin",                          to: "contenu/messages#unpin"
get    "message_boards/:message_board_id/categories",              to: "contenu/message_categories#index"
post   "message_boards/:message_board_id/categories",              to: "contenu/message_categories#create"
patch  "message_boards/:message_board_id/categories/:category_id", to: "contenu/message_categories#update"
delete "message_boards/:message_board_id/categories/:category_id", to: "contenu/message_categories#destroy"

# ── Brouillons ─────────────────────────────────────────────────────────────────
get    "drafts",                to: "contenu/drafts#index"
get    "drafts/shared/:token",  to: "contenu/drafts#shared"
post   "drafts",                to: "contenu/drafts#create"
get    "drafts/:id",            to: "contenu/drafts#show", constraints: { id: /\d+/ }
patch  "drafts/:id",            to: "contenu/drafts#update"
delete "drafts/:id",            to: "contenu/drafts#destroy"
post   "drafts/:id/publish",    to: "contenu/drafts#publish"
post   "drafts/:id/unschedule", to: "contenu/drafts#unschedule"
post   "drafts/:id/share",      to: "contenu/drafts#share"

# ── Docs & Fichiers ────────────────────────────────────────────────────────────
get    "vaults/:id",                   to: "contenu/vault_items#show"
post   "vaults/:vault_id/documents",   to: "contenu/vault_items#create_document"
patch  "documents/:id",                to: "contenu/vault_items#update_document"
post   "vaults/:vault_id/cloud_links", to: "contenu/vault_items#create_cloud_link"
patch  "cloud_links/:id",              to: "contenu/vault_items#update_cloud_link"
patch  "vaults/:id/reorder",           to: "contenu/vault_items#reorder"
patch  "vaults/:id/expansion",         to: "contenu/vault_items#expansion"
patch  "vault_folders/keep_open",      to: "contenu/vault_items#keep_open"
post   "vaults/:vault_id/bulk",        to: "contenu/vault_items#bulk"

# ── Tableau de cartes ──────────────────────────────────────────────────────────
patch  "card_tables/:card_table_id/columns/reorder", to: "contenu/card_tables#reorder_columns"
post   "card_tables/:card_table_id/columns",         to: "contenu/card_tables#create_column"
patch  "card_columns/:id",                           to: "contenu/card_tables#update_column"
post   "card_columns/:id/archive",                   to: "contenu/card_tables#archive_column"
delete "card_columns/:id",                           to: "contenu/card_tables#destroy_column"
post   "card_columns/:card_column_id/cards",         to: "contenu/card_tables#create_card"
patch  "cards/:id",                                  to: "contenu/card_tables#update_card"

# ── To-dos : tâches ────────────────────────────────────────────────────────────
post   "todosets/:todoset_id/todos/bulk",       to: "contenu/todos#bulk"
post   "todosets/:todoset_id/todos",            to: "contenu/todos#create_loose"
patch  "todolists/:todolist_id/todos/reorder",  to: "contenu/todos#reorder"
post   "todolists/:todolist_id/todos",          to: "contenu/todos#create"
patch  "todos/:id",                             to: "contenu/todos#update"
post   "todos/:id/nest",                        to: "contenu/todos#nest"
post   "todos/:id/unnest",                      to: "contenu/todos#unnest"

# ── To-dos : listes, groupes, outil, colline, modèles ──────────────────────────
patch  "todosets/:todoset_id/todolists/reorder",      to: "contenu/todolists#reorder"
post   "todosets/:todoset_id/todolists",              to: "contenu/todolists#create"
patch  "todolists/:id",                               to: "contenu/todolists#update"
post   "todolists/:id/hill",                          to: "contenu/todolists#track"
delete "todolists/:id/hill",                          to: "contenu/todolists#untrack"
patch  "todolists/:todolist_id/todo_groups/reorder",  to: "contenu/todolists#reorder_groups"
post   "todolists/:todolist_id/todo_groups",          to: "contenu/todolists#create_group"
patch  "todo_groups/:id",                             to: "contenu/todolists#update_group"
post   "todolists/:id/demote",                        to: "contenu/todolists#demote"
post   "todo_groups/:id/promote",                     to: "contenu/todolists#promote"
post   "todosets/:id/move",                           to: "contenu/todolists#move_todoset"
get    "todolist_templates",                          to: "contenu/todolists#templates"
post   "todosets/:todoset_id/template_copies",        to: "contenu/todolists#copy_template"
post   "todosets/:todoset_id/hill_chart_updates",     to: "contenu/todolists#hill_chart_update"

# ── Check-ins ──────────────────────────────────────────────────────────────────
post   "questionnaires/:questionnaire_id/questions", to: "contenu/questions#create"
patch  "questions/:id",                              to: "contenu/questions#update"
post   "questions/:question_id/answers",             to: "contenu/questions#answer"
post   "questions/:question_id/checkin_optout",      to: "contenu/questions#opt_out"
delete "questions/:question_id/checkin_optout",      to: "contenu/questions#opt_in"

# ── Dossiers de projets (accueil) ──────────────────────────────────────────────
patch  "folders/reorder", to: "contenu/folders#reorder"
get    "folders",         to: "contenu/folders#index"
post   "folders",         to: "contenu/folders#create"
patch  "folders/:id",     to: "contenu/folders#update"
delete "folders/:id",     to: "contenu/folders#destroy"

# ── En-tête de projet : santé, partage Nova ────────────────────────────────────
post   "projects/:project_id/needle_updates", to: "contenu/project_gestures#needle_update"
post   "projects/:project_id/nova_sharing",   to: "contenu/project_gestures#share_with_nova"
delete "projects/:project_id/nova_sharing",   to: "contenu/project_gestures#unshare_with_nova"

# ── Conception : calage d'une scène ────────────────────────────────────────────
patch  "concepts/:id/calibration", to: "contenu/concepts#calibrate"

# ── Réglages personnels de contenu (sans scope projecto) ───────────────────────
post   "mutes",                   to: "contenu/preferences#mute"
delete "mutes/:id",               to: "contenu/preferences#unmute"
post   "channel_mutes",           to: "contenu/preferences#mute_channel"
delete "channel_mutes",           to: "contenu/preferences#unmute_channel"
post   "thread_unfollows",        to: "contenu/preferences#unfollow_thread"
delete "thread_unfollows",        to: "contenu/preferences#follow_thread"
post   "my/boost_notifications",  to: "contenu/preferences#enable_boost_notifications"
delete "my/boost_notifications",  to: "contenu/preferences#disable_boost_notifications"
get    "my/notes",                to: "contenu/preferences#notes"
put    "my/notes",                to: "contenu/preferences#update_notes"
post   "my/notes/tabs",           to: "contenu/preferences#create_note_tab"
patch  "my/notes/tabs/:id",       to: "contenu/preferences#update_note_tab", constraints: { id: /\d+/ }
delete "my/notes/tabs/:id",       to: "contenu/preferences#destroy_note_tab", constraints: { id: /\d+/ }
patch  "my/notes/tabs/:id/move",  to: "contenu/preferences#move_note_tab", constraints: { id: /\d+/ }
