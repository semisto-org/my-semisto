class OpenapiGenerator
  module Paths
    # Parité interface ↔ API — domaine « contenu ». Une entrée par route de
    # `config/routes/api_contenu.rb` ; chemins relatifs à /api/v1.
    module Contenu
      module_function

      def path(name, description = nil) = param(name, "path", "integer", description, required: true)

      def query(name, type = "string", description = nil, **opts) = param(name, "query", type, description, **opts)

      def param(name, where, type, description, required: false, enum: nil, items: nil)
        schema = { "type" => type }
        schema["enum"] = enum if enum
        schema["items"] = { "type" => items } if items
        entry = { "name" => name, "in" => where, "required" => required, "schema" => schema }
        entry["description"] = description if description
        entry
      end

      def op(summary, *parameters)
        entry = { "summary" => summary }
        entry["parameters"] = parameters if parameters.any?
        entry
      end

      def order_param
        query("order", "array",
              "The COMPLETE order of the container, as [{ id, position }] — the same shape the screen sends.",
              items: "object")
      end

      def notify_params
        [
          query("notify", "string", "Who is notified on publish: subscribers (default), selected, none.",
                enum: %w[subscribers selected none]),
          query("notify_user_ids", "array", "With notify=selected — project members to notify.", items: "integer")
        ]
      end

      def todo_params
        [
          query("title"), query("due_on", "string", "ISO date"),
          query("notes", "string", "Rich text (HTML)"),
          query("assignee_ids", "array", nil, items: "integer"),
          query("completion_watcher_ids", "array", nil, items: "integer"),
          query("recurrence", "string", nil, enum: Recurring::RECURRENCES), query("recurrence_until"),
          query("subtask_titles", "array", "Sub-tasks to add, one per title.", items: "string"),
          query("subtask_assignee_ids", "array", nil, items: "integer"),
          query("subtask_due_ons", "array", nil, items: "string")
        ]
      end

      def paths
        spine_paths.merge(tool_paths).merge(todo_paths).merge(personal_paths)
      end

      def spine_paths
        {
          "/recordings/{id}/close_comments" => {
            "post" => op("Close the comment thread of a recording (still readable, no new comments)", path("id"))
          },
          "/recordings/{id}/reopen_comments" => {
            "post" => op("Reopen a closed comment thread", path("id"))
          },
          "/recordings/{id}/subscribers" => {
            "post" => op("Subscribe SOMEONE ELSE to a recording (must be able to see it; 403 not_a_viewer otherwise)",
                         path("id"), query("user_id", "integer", nil, required: true))
          },
          "/recordings/{id}/subscribers/{user_id}" => {
            "delete" => op("Unsubscribe someone from a recording", path("id"), path("user_id"))
          },
          "/recordings/{id}/gestures" => {
            "get" => op("What the more menu offers on a recording to me: movable, copyable, spotlightable, spotlighted, unspotlightable, shareable, " \
                        "bookmarked (my own bookmark on it, offered even without write access), public_link, the destination projects (where I write, HQ first), the change log and notified (display names, null without write access). " \
                        "No write access to the project: no write gesture offered, the bookmark and the log stay available. 403 forbidden on an " \
                        "unpublished Playbook page you cannot edit", path("id"))
          },
          "/recordings/{id}/public_link" => {
            "post" => op("Get (create or reactivate) the public link of a recording. Like the screen: 404 unless you write in its " \
                         "project; 422 not_shareable for what the public page cannot show (only a Document, a Message, " \
                         "or an event with minutes); 403 impersonation_refused during an impersonation",
                         path("id"), query("include_comments", "boolean")),
            "patch" => op("Deactivate or reactivate the public link (404 public_link_not_found if none; 404 unless you write in its project; " \
                          "reactivating checks again: 422 not_shareable; 403 impersonation_refused during an impersonation)",
                          path("id"), query("active", "boolean", nil, required: true))
          },
          "/recordings/{id}/up_next" => {
            "post" => op("Put a recording on my Up Next list (idempotent)", path("id")),
            "delete" => op("Take a recording off my Up Next list (idempotent)", path("id"))
          },
          "/recordings/{id}/subtasks" => {
            "post" => op("Add a sub-task to a to-do or a card", path("id"), query("title", "string", nil, required: true),
                         query("due_on"), query("assignee_ids", "array", nil, items: "integer"))
          },
          "/recordings/{id}/subtasks/{subtask_id}" => {
            "delete" => op("Trash a sub-task of a to-do or a card (recoverable)", path("id"), path("subtask_id"))
          },
          "/recordings/{id}/subtasks/reorder" => {
            "patch" => op("Reorder the sub-tasks of a to-do or a card", path("id"), order_param)
          }
        }
      end

      def tool_paths
        {
          "/message_boards/{message_board_id}/messages" => {
            "post" => op("Post a message (category, notify chooser) — or schedule it as a draft with " \
                         "commit_action=schedule + publish_at (hub time zone)",
                         path("message_board_id"), query("title"), query("body", "string", "Rich text (HTML)"),
                         query("message_category_id", "integer"),
                         query("commit_action", "string", nil, enum: %w[publish schedule]), query("publish_at"),
                         *notify_params)
          },
          "/messages/{id}" => {
            "patch" => op("Edit a message (its author or a hub admin; 403 not_editable otherwise)",
                          path("id"), query("title"), query("body"), query("message_category_id", "integer"))
          },
          "/messages/{id}/pin" => {
            "post" => op("Pin a message to the top of its board (max 10; 422 pin_cap)", path("id")),
            "delete" => op("Unpin a message", path("id"))
          },
          "/message_boards/{message_board_id}/categories" => {
            "get" => op("List the message categories of a board (seeded from the hub defaults)", path("message_board_id")),
            "post" => op("Add a message category at the end", path("message_board_id"),
                         query("name", "string", nil, required: true), query("emoji"))
          },
          "/message_boards/{message_board_id}/categories/{category_id}" => {
            "patch" => op("Rename a message category (messages follow)", path("message_board_id"), path("category_id"),
                          query("name"), query("emoji")),
            "delete" => op("Delete a message category (messages are detached)", path("message_board_id"),
                           path("category_id"))
          },
          "/drafts" => {
            "get" => op("List my drafts in this hub"),
            "post" => op("Save a message draft (optionally attached to a board, optionally scheduled)",
                         query("title"), query("body"), query("message_board_id", "integer"),
                         query("message_category_id", "integer"), query("publish_at"), *notify_params)
          },
          "/drafts/shared/{token}" => {
            "get" => op("Read a draft shared for review (read-only; 404 unless the token matches and the reader sees the destination project)",
                        path("token"))
          },
          "/drafts/{id}" => {
            "get" => op("Read one of my drafts: hub_id, editable_here (false when the app editor cannot read the body), body with its attached files (`<action-text-attachment sgid>`), destination {id, title, project_id, project} or null", path("id")),
            "patch" => op("Edit one of my drafts (present keys only; empty publish_at unschedules). The body keeps its attached files " \
                          "(`<action-text-attachment sgid>` kept, `signed-id` of a direct upload of mine attached, any other removed, including an " \
                          "attachment with no sgid: GET never returns one). Refused to the screen session when the app editor cannot read the " \
                          "body (GET `editable_here: false`): 422 not_editable_here",
                          path("id"), query("title"), query("body"), query("message_category_id", "integer"),
                          query("publish_at"), *notify_params),
            "delete" => op("Delete one of my drafts", path("id"))
          },
          "/drafts/{id}/publish" => {
            "post" => op("Publish a draft now through the single publishing path (422 destination_gone if access was lost)",
                         path("id"))
          },
          "/drafts/{id}/unschedule" => { "post" => op("Cancel a draft's scheduled publication", path("id")) },
          "/drafts/{id}/share" => {
            "post" => op("Share a draft for review: returns a read-only URL (readers also need project access)", path("id"))
          },
          "/vaults/{id}" => {
            "get" => op("List a Docs & Files folder: sub-folders and items, each Upload with its file.download_url " \
                        "(recursive=true for the whole tree)",
                        path("id"),
                        query("recursive", "boolean",
                              "true: every sub-folder comes with its own `folders` and `items`, down the whole tree."),
                        query("sort", "string", "Order within each folder (default: kind, as the screen).",
                              enum: VaultOrdering::SORTS))
              .merge("description" => "Response: { vault: { …recording, folders: [...], items: [...] }, truncated }. " \
                                      "Items are serialized like GET /recordings/{id}: an Upload carries " \
                                      "`file` { filename, content_type, byte_size, checksum (base64 MD5), download_url, expires_at } and its `caption`; " \
                                      "a Document carries `attachments` (files dropped in its body) with the same block; " \
                                      "a CloudLink carries `cloud_link` { url, service }. " \
                                      "download_url is a signed ActiveStorage URL valid #{FileDownload::TTL.inspect}, usable WITHOUT " \
                                      "token or session (follow redirects: curl -L): hand it to another service to import the file. " \
                                      "truncated=true when the tree exceeded #{::Api::V1::Contenu::VaultItemsController::MAX_ITEMS} items " \
                                      "or #{::Api::V1::Contenu::VaultItemsController::MAX_DEPTH} levels: list the cut sub-folders one by one. " \
                                      "`view` is what the screen reads of ME on this folder: keep_folders_open, open_folder_ids (the sub-folders open for me) " \
                                      "and archive { state: none|preparing|ready|missing, file } (file: the zip, same signed block as an Upload, when ready; " \
                                      "the zip is asked by the screen's GET /vaults/{id}/download).")
          },
          "/vaults/{vault_id}/documents" => {
            "post" => op("Publish a document in a Docs & Files folder — or save it as a draft (commit_action=draft) " \
                         "or schedule it (commit_action=schedule + publish_at)",
                         path("vault_id"), query("title"), query("body"),
                         query("commit_action", "string", nil, enum: %w[publish draft schedule]), query("publish_at"),
                         *notify_params)
          },
          "/documents/{id}" => {
            "patch" => op("Edit a document (the previous version is kept)", path("id"), query("title"), query("body"))
          },
          "/vaults/{vault_id}/cloud_links" => {
            "post" => op("Add a cloud link (Google Docs, Dropbox…) to a Docs & Files folder",
                         path("vault_id"), query("url", "string", nil, required: true), query("service"),
                         query("notes"), query("title"), *notify_params)
          },
          "/cloud_links/{id}" => {
            "patch" => op("Edit a cloud link (absent keys are kept)", path("id"), query("url"), query("service"),
                          query("notes"), query("title"))
          },
          "/vaults/{id}/reorder" => {
            "patch" => op("Sort a Docs & Files folder manually", path("id"),
                          query("ids", "array", "Child recording ids, in order.", required: true, items: "integer"))
          },
          "/vaults/{id}/expansion" => {
            "patch" => op("Open (open=true) or fold a sub-folder IN PLACE, for me only (a reading preference, allowed in a read-only project). " \
                          "Folding one while « keep folders open » is on freezes the others open and switches the preference off, as the screen does",
                          path("id"), query("open", "boolean", nil, required: true))
          },
          "/vault_folders/keep_open" => {
            "patch" => op("« Keep folders open »: a personal preference. On, every folder of a list shows open and no expansion row is written. " \
                          "Response: { keep_folders_open }",
                          query("keep_open", "boolean", nil, required: true))
          },
          "/vaults/{vault_id}/bulk" => {
            "post" => op("Bulk action on items of a Docs & Files folder (download excluded: it produces a file)",
                         path("vault_id"),
                         query("bulk_action", "string", nil, required: true,
                                                             enum: ::Api::V1::Contenu::VaultItemsController::BULK_ACTIONS),
                         query("ids", "array", nil, items: "integer"), query("target_folder_id", "integer"),
                         query("title"), query("color"))
          },
          "/card_tables/{card_table_id}/columns" => {
            "post" => op("Add a work column to a card table (before Done)", path("card_table_id"),
                         query("title", "string", nil, required: true))
          },
          "/card_tables/{card_table_id}/columns/reorder" => {
            "patch" => op("Reorder the work columns of a card table (system columns never move)",
                          path("card_table_id"), order_param)
          },
          "/card_columns/{id}" => {
            "patch" => op("Configure a column: title, color, On hold (403 column_locked when the column forbids it)",
                          path("id"), query("title"), query("color"), query("on_hold_enabled", "boolean")),
            "delete" => op("Trash an EMPTY work column (422 column_not_empty)", path("id"))
          },
          "/card_columns/{id}/archive" => {
            "post" => op("Archive a work column with its cards", path("id"))
          },
          "/card_columns/{card_column_id}/cards" => {
            "post" => op("Add a card to a column, with optional sub-tasks [{ title, due_on, assignee_ids }]",
                         path("card_column_id"), query("title", "string", nil, required: true), query("due_on"),
                         query("content"), query("assignee_ids", "array", nil, items: "integer"),
                         query("subtasks", "array", nil, items: "object"))
          },
          "/cards/{id}" => {
            "patch" => op("Edit a card (present keys only). content keeps its attached files (<action-text-attachment sgid>), takes new ones (<action-text-attachment signed-id> from POST /direct_uploads) and drops the ones it no longer carries; 422 invalid_signed_id / upload_incomplete", path("id"), query("title"), query("due_on"),
                          query("content"), query("assignee_ids", "array", nil, items: "integer"))
          },
          "/questionnaires/{questionnaire_id}/questions" => {
            "post" => op("Ask a new check-in question (frequency, hour, participants)", path("questionnaire_id"),
                         query("title", "string", nil, required: true), query("frequency"),
                         query("ask_hour", "integer"), query("participant_ids", "array", nil, items: "integer"))
          },
          "/questions/{id}" => {
            "patch" => op("Edit a check-in question, including the pause (present keys only)", path("id"),
                          query("title"), query("frequency"), query("ask_hour", "integer"), query("paused", "boolean"),
                          query("participant_ids", "array", nil, items: "integer"))
          },
          "/questions/{question_id}/answers" => {
            "post" => op("Answer a check-in question", path("question_id"), query("body", "string", nil, required: true))
          },
          "/questions/{question_id}/checkin_optout" => {
            "post" => op("Stop asking me this question (idempotent)", path("question_id")),
            "delete" => op("Ask me this question again (idempotent)", path("question_id"))
          },
          "/folders" => {
            "get" => op("List the project folders of the hub"),
            "post" => op("Create a project folder", query("name", "string", nil, required: true), query("color"),
                         query("icon"))
          },
          "/folders/{id}" => {
            "patch" => op("Edit a project folder", path("id"), query("name"), query("color"), query("icon")),
            "delete" => op("Delete a project folder (its projects are unfiled, not deleted)", path("id"))
          },
          "/folders/reorder" => { "patch" => op("Reorder the project folders of the hub", order_param) },
          "/projects/{project_id}/needle_updates" => {
            "post" => op("Set the project health needle (project members only)", path("project_id"),
                         query("status", "string", nil, required: true, enum: NeedleUpdate::STATUSES), query("note"))
          },
          "/projects/{project_id}/nova_sharing" => {
            "post" => op("Share the project with the Nova network (hub admin)", path("project_id")),
            "delete" => op("Stop sharing the project with Nova (hub admin)", path("project_id"))
          },
          "/concepts/{id}/calibration" => {
            "patch" => op("Calibrate a design scene: width, rescale, drone data or a traced segment",
                          path("id"), query("scene_width_m", "number"), query("rescale_percent", "number"),
                          query("calibrate_from_drone", "boolean"),
                          query("calibrate", "object", "Traced segment { ax, ay, bx, by, distance_m }."))
          }
        }
      end

      def todo_paths
        {
          "/todolists/{todolist_id}/todos" => {
            "post" => op("Add a to-do to a list or a group, at the end, under `apres` or at the top (`en_tete`)",
                         path("todolist_id"), *todo_params, query("apres", "integer"), query("en_tete", "boolean"))
          },
          "/todosets/{todoset_id}/todos" => {
            "post" => op("Add a LOOSE to-do (no list) to a To-dos tool", path("todoset_id"), *todo_params)
          },
          "/todos/{id}" => {
            "patch" => op("Edit a to-do like its page does (present keys only; sub-task edits; completed)",
                          path("id"), *todo_params, query("subtasks", "object"), query("completed", "boolean"))
          },
          "/todosets/{todoset_id}/todos/bulk" => {
            "post" => op("Bulk action on to-dos (trash requires confirmed=true)", path("todoset_id"),
                         query("bulk_action", "string", nil, required: true, enum: TodoBulk::ACTIONS),
                         query("ids", "array", nil, items: "integer"), query("assignee_ids", "array", nil, items: "integer"),
                         query("due_on"), query("days", "integer"), query("target_id", "integer"),
                         query("confirmed", "boolean"))
          },
          "/todolists/{todolist_id}/todos/reorder" => {
            "patch" => op("Reorder the to-dos of a list or group (foreign ids are moved in first)",
                          path("todolist_id"), order_param)
          },
          "/todos/{id}/nest" => {
            "post" => op("Nest a to-do under another to-do (422 nest_refused)", path("id"),
                         query("host_id", "integer", nil, required: true))
          },
          "/todos/{id}/unnest" => {
            "post" => op("Turn a sub-task back into a to-do", path("id"), query("list_id", "integer"))
          },
          "/todosets/{todoset_id}/todolists" => {
            "post" => op("Create a to-do list", path("todoset_id"), query("title", "string", nil, required: true),
                         query("description"), query("track_on_hill", "boolean"))
          },
          "/todosets/{todoset_id}/todolists/reorder" => {
            "patch" => op("Reorder the lists of a To-dos tool", path("todoset_id"), order_param)
          },
          "/todolists/{id}" => {
            "patch" => op("Rename a to-do list, change its description or its hill position", path("id"),
                          query("title"), query("description"), query("hill_position", "integer"))
          },
          "/todolists/{id}/hill" => {
            "post" => op("Track a list on the hill chart", path("id")),
            "delete" => op("Stop tracking a list on the hill chart", path("id"))
          },
          "/todolists/{todolist_id}/todo_groups" => {
            "post" => op("Add a group to a to-do list", path("todolist_id"), query("title", "string", nil, required: true))
          },
          "/todolists/{todolist_id}/todo_groups/reorder" => {
            "patch" => op("Reorder the groups of a to-do list", path("todolist_id"), order_param)
          },
          "/todo_groups/{id}" => {
            "patch" => op("Rename a to-do group", path("id"), query("title", "string", nil, required: true))
          },
          "/todolists/{id}/demote" => {
            "post" => op("Turn a to-do list into a group of another list of the same tool", path("id"),
                         query("target_todolist_id", "integer", nil, required: true))
          },
          "/todo_groups/{id}/promote" => {
            "post" => op("Turn a to-do group into a list of its tool", path("id"))
          },
          "/todosets/{id}/move" => {
            "post" => op("Move all lists (and loose to-dos) of a To-dos tool to another project", path("id"),
                         query("target_project_id", "integer", nil, required: true))
          },
          "/todolist_templates" => { "get" => op("List the to-do list templates of the hub") },
          "/todosets/{todoset_id}/template_copies" => {
            "post" => op("Drop a to-do list template into a To-dos tool", path("todoset_id"),
                         query("template_id", "integer", nil, required: true),
                         query("anchor", "string", "Anchor date (ISO); unreadable → today."))
          },
          "/todosets/{todoset_id}/hill_chart_updates" => {
            "post" => op("Save a hill chart update: dragged positions, note, notify chooser", path("todoset_id"),
                         query("positions", "object", "{ \"<todolist_id>\": 0..100 }"), query("note"), *notify_params)
          }
        }
      end

      def personal_paths
        {
          "/mutes" => {
            "post" => op("Mute a person's notifications (Shhh)", query("muted_id", "integer", nil, required: true))
          },
          "/mutes/{id}" => { "delete" => op("Unmute a person (id = the muted user)", path("id")) },
          "/channel_mutes" => {
            "post" => op("Mute a channel (a Chat room or a ping conversation) for me: no notification, push or badge, except @mentions",
                         query("kind", "string", "campfire | ping", required: true),
                         query("id", "integer", "campfire: the Campfire recording id · ping: the conversation id", required: true)),
            "delete" => op("Unmute a channel",
                           query("kind", "string", "campfire | ping", required: true),
                           query("id", "integer", nil, required: true))
          },
          "/thread_unfollows" => {
            "post" => op("Stop following a thread for me (Slack-like): its replies no longer notify me, except @mentions; replying in it follows it again",
                         query("kind", "string", "campfire | ping", required: true),
                         query("id", "integer", "campfire: the Campfire recording id · ping: the conversation id", required: true),
                         query("message_id", "integer", "a message of the thread (its root is used)", required: true)),
            "delete" => op("Follow a thread again",
                           query("kind", "string", "campfire | ping", required: true),
                           query("id", "integer", nil, required: true),
                           query("message_id", "integer", nil, required: true))
          },
          "/my/boost_notifications" => {
            "post" => op("Get notified about new boosts every 3 hours"),
            "delete" => op("Stop boost notifications")
          },
          "/my/notes" => {
            "get" => op("Read my personal notes for this hub (first tab as `note`, every tab in `tabs`)"),
            "put" => op("Replace the body of one of my notes (first tab when `id` is omitted). The body keeps its attached files " \
                        "(`<action-text-attachment sgid>` kept, `signed-id` of a direct upload of mine attached, any other removed; 422 invalid_signed_id / " \
                        "upload_incomplete). An attachment with no sgid (a rule, a remote image, inline content) is removed too: GET never returns one, so " \
                        "a client that must keep it edits the note in the v1 editor. Tables, highlights and checklists round-trip. A note whose body holds markup the app editor would " \
                        "strip (`editable_here: false`, e.g. alignment, code language) is refused to the screen session (422 not_editable_here)",
                        query("body", "string", nil, required: true),
                        query("id", "integer", nil))
          },
          "/my/notes/tabs" => {
            "post" => op("Add a tab to my notes, at the end (title optional, « Nouvelle note » by default). 201 {note}",
                         query("title", "string", nil))
          },
          "/my/notes/tabs/{id}" => {
            "patch" => op("Rename one of my notes (title, cut to 60 characters; blank is 422 title_blank) and/or replace its body (same attachment rules as PUT /my/notes: an attachment with no sgid is removed). Returns {note}",
                          path("id"), query("title", "string", nil), query("body", "string", nil)),
            "delete" => op("Delete one of my notes. The last one stays (422 last_note). Returns {tabs}", path("id"))
          },
          "/my/notes/tabs/{id}/move" => {
            "patch" => op("Move one of my notes to `position` (0 = first) and renumber the row. Returns {tabs}",
                          path("id"), query("position", "integer", nil, required: true))
          }
        }
      end
    end
  end
end
