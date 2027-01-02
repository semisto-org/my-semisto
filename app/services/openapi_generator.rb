# Generates the OpenAPI 3.1 spec from the app itself (routes + recordable
# registry) so it cannot drift from the data model. Served live at
# GET /api/v1/openapi (consumed by My Semisto + the public website).
class OpenapiGenerator
  def self.call = new.call

  def call
    {
      "openapi" => "3.1.0",
      "info" => { "title" => "Terranova API", "version" => "v1" },
      "servers" => [ { "url" => "/api/v1" } ],
      "paths" => paths,
      "components" => { "schemas" => schemas }
    }
  end

  private

  # 2026-10-13 — how a file leaves Terranova through a token. Said on every
  # operation that returns Upload recordings, so `list_operations` finds it.
  FILE_DOWNLOAD_NOTE = "An Upload recording carries `file` { filename, content_type, byte_size, checksum (base64 MD5), " \
                       "download_url, expires_at }; a recording with a rich body carries `attachments` (files dropped " \
                       "in it) with the same block. download_url is a signed ActiveStorage URL valid " \
                       "#{FileDownload::TTL.inspect}, usable WITHOUT token or session (follow redirects: curl -L): pass it " \
                       "to another service (e.g. Semisto Designer import_from_url) to copy the file. Read again for a fresh one " \
                       "once expires_at is past. To walk a whole Docs & Files folder: GET /vaults/{id}?recursive=true."

  # Les surfaces ajoutées pour la parité interface ↔ API (MCP, 2026-10-05)
  # vivent chacune dans leur module (`OpenapiGenerator::Paths::*`) : six
  # domaines écrits en parallèle n'ont pas à se disputer ce seul littéral.
  PATH_MODULES = %w[Content ProjectsList Meetings Academy Administratio Settings Semos Marketplace Missions TeamMissions EventRegistrations LibraryAccess MailSpace Terranova ContactRelationship ContactRequests ContactLists OrganisationLogo ContactSuggestions].freeze

  # Fusion PAR VERBE : un module qui ajoute un `post` à un chemin déjà décrit
  # (`/academio/types`, `/administratio/expenses/{id}`…) ne doit pas effacer les verbes existants.
  def paths
    PATH_MODULES.reduce(core_paths) do |acc, name|
      acc.merge(OpenapiGenerator::Paths.const_get(name).paths) { |_path, here, addition| here.merge(addition) }
    end
  end

  def core_paths
    {
      "/health" => { "get" => { "summary" => "Health check", "security" => [] } },
      "/direct_uploads" => {
        "post" => {
          "summary" => "Send a file without multipart (JSON clients, MCP): reserve a direct upload. Then PUT the bytes to `upload_url` with `headers` " \
                       "exactly (no token; `curl` is ready to run), and pass `signed_id` in `documents` of an expense or revenue " \
                       "(POST/PATCH /administratio/expenses|revenues). 422 invalid_upload | invalid_purpose | too_large (#{ApiDirectUpload::MAX_BYTES / 1.megabyte} MB, " \
                       "#{ApiDirectUpload::PURPOSES.map { |k, v| "#{v / 1.megabyte} MB for purpose #{k}" }.join(", ")}); " \
                       "a file reserved with a purpose attaches only to that use (training_document: POST /my/activities/{id}/documents; " \
                       "venue_photo, team only: POST/PATCH /academio/locations and .../{id}/photos; " \
                       "project_upload, team only, up to the v1 cap: POST /my/projects/{id}/uploads and .../uploads/{id}/replace, POST /my/library/uploads and /my/library/uploads/{id}/version); " \
                       "on the piece, 422 invalid_signed_id (not reserved by you for this hub) | upload_incomplete (bytes not PUT yet). " \
                       "The member-space session (portal magic link, often with NO user) reserves too, in the name of the MEMBER and only with a `purpose` " \
                       "of the member list (#{ApiDirectUpload::MEMBER_PURPOSES.join(", ")}; 422 invalid_purpose otherwise, none included), " \
                       "same size cap (#{ApiDirectUpload::MAX_BYTES / 1.megabyte} MB, then the screen's own limit when it attaches), " \
                       "#{ApiDirectUpload::MEMBER_RESERVATIONS_PER_WINDOW} reservations per 10 minutes per member (429 rate_limited), 403 impersonation_refused " \
                       "while impersonating, 403 cross_origin from another origin. A member's signed_id attaches only for the same member, the same hub " \
                       "and the same purpose (avatar: PATCH /my/profile; listing photos: /my/marketplace/listings; mission news photo; " \
                       "expense receipt: /my/experience; notebook manuscript; trainer document, up to #{ApiDirectUpload::PURPOSES.fetch("training_document") / 1.megabyte} MB: " \
                       "POST /my/activities/{id}/documents, a trainer of that activity only). Reservations never attached are purged after #{ApiDirectUpload::UNATTACHED_RETENTION.inspect}",
          "requestBody" => {
            "required" => true,
            "content" => { "application/json" => { "schema" => {
              "type" => "object", "required" => %w[filename byte_size checksum],
              "properties" => {
                "filename" => { "type" => "string" },
                "byte_size" => { "type" => "integer", "description" => "Exact size in bytes (wc -c < file)" },
                "checksum" => { "type" => "string", "description" => "Base64 MD5 of the file (openssl md5 -binary file | base64)" },
                "content_type" => { "type" => "string", "description" => "MIME type; guessed from the filename when absent" },
                "purpose" => { "type" => "string", "enum" => ApiDirectUpload::PURPOSES.keys + ApiDirectUpload::MEMBER_PURPOSES,
                               "description" => "Optional use of the file (raises the size cap for training_document and project_upload); REQUIRED, from the member list, for a member-space session" }
              }
            } } }
          }
        }
      },
      "/me" => {
        "get" => {
          "summary" => "Identity of the token bearer: hubs and role per hub, interface grants, " \
                       "and the token's effective scopes (carried ∩ bearer's real rights). " \
                       "`name` is the FULL name (« Prénom Nom »); `first_name` and `last_name` sit beside it. `member_space`: the person has a way into the member space (association member, garden holder or invited intern), like the v1 « Membre / Hub » switch. `asbl_member`: the person belongs to the association (opens the directory and the marketplace). `active_member`: a team account with an open membership in the current hub (the menu shows Agenda, Projets, Bibliothèque, Tâches, Playbook and Outils to them only). " \
                       "`superadmin`: the bearer is a superadmin. `impersonation`: {target_name, hub_name, collapsed} while the screen session impersonates someone, else null. " \
                       "`tint` (my background tint key or null), `tint_color` (its hex) and `tints` [{key, name, color}] (the closed palette; set it with PATCH /account/background_tint). " \
                       "`avatar_url` (ActiveStorage path, or null without an uploaded photo — then the UI shows initials)."
        }
      },
      "/recordings" => {
        "get" => {
          "summary" => "List recordings (filter by type, project_id, assigned_to); Uploads carry a temporary file.download_url",
          "description" => FILE_DOWNLOAD_NOTE,
          "parameters" => [
            { "name" => "type", "in" => "query", "schema" => { "type" => "string", "enum" => Recording::RECORDABLE_TYPES } },
            { "name" => "project_id", "in" => "query", "schema" => { "type" => "integer" } },
            {
              "name" => "assigned_to", "in" => "query", "schema" => { "type" => "integer" },
              "description" => "User id — restricts to Todo recordings assigned to that user. " \
                               "Combined with a `type` other than Todo, the request is contradictory and returns 422 (assigned_to_todo_only)."
            },
            {
              "name" => "offset", "in" => "query", "schema" => { "type" => "integer" },
              "description" => "Pagination: skip that many recordings (newest first). Pages are 100 long — " \
                               "iterate offset += 100 until a page comes back shorter than 100."
            }
          ]
        },
        "post" => {
          "summary" => "Create a recording of any recordable type",
          "parameters" => [
            {
              "name" => "completion_watcher_ids", "in" => "query",
              "schema" => { "type" => "array", "items" => { "type" => "integer" } },
              "description" => "Todo only — users notified every time the to-do is completed. " \
                               "Silently bounded to the project members."
            },
            {
              "name" => "recurrence", "in" => "query", "schema" => { "type" => "string", "enum" => Recurring::RECURRENCES },
              "description" => "Todo only — makes the to-do a recurring SERIES and creates its first instance. " \
                               "Ignored without a due_on (the anchor). Pair with recurrence_until / recurrence_config."
            },
            {
              "name" => "status", "in" => "query", "schema" => { "type" => "string", "enum" => (Quote::STATUSES + PlaybookPage::STATUSES).uniq },
              "description" => "Quote: a quote is always born a DRAFT. Any other value returns 422 use_quote_transitions: " \
                               "`sent` and `accepted` are the residue of the quote_send / quote_accept gestures (activity event, " \
                               "holder email, Administratio revenue), never a field you set. " \
                               "PlaybookPage: draft (default), review or published — only a published page is shown to the whole team."
            },
            # 2026-10-24 — le Playbook.
            {
              "name" => "key_page", "in" => "query", "schema" => { "type" => "boolean", "default" => false },
              "description" => "PlaybookPage only — a key page asks every reader to confirm « J'ai lu »."
            },
            {
              "name" => "review_on", "in" => "query", "schema" => { "type" => "string", "format" => "date" },
              "description" => "PlaybookPage only — on that date the page's authors get a reminder to review it."
            },
            # 2026-10-27 — l'outil « Rétrospective ».
            {
              "name" => "kind", "in" => "query", "schema" => { "type" => "string", "enum" => (Retrospective::KINDS + RetroNote::KINDS).uniq },
              "description" => "Retrospective: end_of_project (default) or follow_up. RetroNote (required): where the sticky note goes — " \
                               "high / low (step 1, timeline: strong or difficult moment) or keep / improve / start / stop (step 3, KISS). " \
                               "A RetroNote's text is its title, whitespace squished (blank: 422 title_required); its parent_id must be a Retrospective (422 invalid_parent). " \
                               "Only its author may rewrite that text (PATCH title: 403 not_editable)."
            },
            {
              "name" => "held_on", "in" => "query", "schema" => { "type" => "string", "format" => "date" },
              "description" => "Retrospective only — the session date. A Retrospective's parent_id must be the tool's " \
                               "RetrospectiveBoard (422 invalid_parent); it is born with its project sheet prefilled from the project " \
                               "(planned dates, logged hours, quote and invoiced amount for a design project, team)."
            },
            {
              "name" => "facilitator_id", "in" => "query", "schema" => { "type" => "integer" },
              "description" => "Retrospective only — the facilitator, a project member (ignored otherwise)."
            },
            {
              "name" => "assignee_ids", "in" => "query", "schema" => { "type" => "array", "items" => { "type" => "integer" } },
              "description" => "Todo only. A Todo posted with parent_id = a Retrospective is a DECIDED ACTION (step 4): it is filed in " \
                               "the retrospective's own to-do list « Actions — <title> » (created on first use, a To-dos tool is " \
                               "installed if the project has none), with title, assignee_ids and due_on. " \
                               "At most #{Retrospective::MAX_ACTIONS} per retrospective (422 retro_actions_full); its assignees must be able to see the project (422 not_project_members)."
            },
            # #1139 — la note courte de la ligne d'heures. Elle s'écrivait déjà,
            # sans être documentée nulle part ; elle se relit maintenant dans
            # `timesheet.description`.
            {
              "name" => "description", "in" => "query", "schema" => { "type" => "string", "maxLength" => Timesheet::NOTE_MAX },
              "description" => "Timesheet and QuoteLine only. On a Timesheet it is the short note on the line " \
                               "(\"Semisto Day\"), bounded to #{Timesheet::NOTE_MAX} characters and read back in timesheet.description."
            },
            # #1242 — la nuance que le tiroir de pointage écrit sous « Facturable ».
            {
              "name" => "beyond_package", "in" => "query", "schema" => { "type" => "boolean", "default" => false },
              "description" => "Timesheet only — the hours go BEYOND the client's agreed package. " \
                               "Billable all the same (never subtracted from the billable total), just reported " \
                               "on a separate line. Requires billable: true — 422 invalid otherwise."
            }
          ],
          "requestBody" => {
            "description" => "Upload only — the file itself, sent as multipart/form-data alongside the query parameters. " \
                             "Required for type=Upload (422 file_required otherwise); ignored for every other type. " \
                             "Without a title, the recording is named after the uploaded filename. " \
                             "Set parent_id to a Vault to file it there, or to a Document to attach it inside that document.",
            "content" => {
              "multipart/form-data" => {
                "schema" => {
                  "type" => "object",
                  "properties" => { "file" => { "type" => "string", "format" => "binary" } },
                  "required" => [ "file" ]
                }
              }
            }
          }
        }
      },
      "/recordings/{id}" => {
        "get" => { "summary" => "Show a recording (an Upload carries its file with a temporary download_url)",
                   "description" => FILE_DOWNLOAD_NOTE },
        "patch" => {
          "summary" => "Update a recording (title, body, due_on) and complete/reopen a Todo",
          "parameters" => [
            { "name" => "title", "in" => "query", "schema" => { "type" => "string" } },
            { "name" => "body", "in" => "query", "schema" => { "type" => "string" }, "description" => "Rich-text body, when the recordable has one" },
            { "name" => "due_on", "in" => "query", "schema" => { "type" => "string", "format" => "date", "nullable" => true }, "description" => "Todo and Card; send an empty value to clear it" },
            {
              "name" => "completed", "in" => "query", "schema" => { "type" => "boolean" },
              "description" => "Todo only — goes through the model's completion mechanics (records the activity event and the completer). " \
                               "On any other recordable type: 422 (completed_todo_only)."
            },
            {
              "name" => "meeting_type_id", "in" => "query", "schema" => { "type" => "integer", "nullable" => true },
              "description" => "ScheduleEntry only — sets the meeting type (must belong to the event's hub; " \
                               "send an empty value to clear it). Read back in event.meeting_type."
            },
            {
              "name" => "meeting_type_name", "in" => "query", "schema" => { "type" => "string" },
              "description" => "ScheduleEntry only — finds an EXISTING meeting type by name (case-insensitive) " \
                               "in the event's hub, then sets it. Never creates one (422 unknown_meeting_type): " \
                               "types are managed by hub admins (POST /meeting_types). Takes precedence over meeting_type_id."
            },
            {
              # ISC-1261 (#1255) — le MODE RÉUNION, écrit par la même porte que
              # l'écran. Documenté ici parce que c'est lui qui décide si les
              # sous-ressources de réunion répondent, et le refus qu'il produit
              # (422 not_a_meeting) doit être connu AVANT l'appel.
              "name" => "meeting_mode", "in" => "query", "schema" => { "type" => "boolean" },
              "description" => "ScheduleEntry only — turns the MEETING MODE on or off (read it back in event.meeting_mode). " \
                               "It defaults to TRUE on creation, including when the key is absent: an event composed by " \
                               "an import or an agent stays a meeting. OFF hides (never deletes) the agenda, the manual " \
                               "status, the projection wall, the transcript, the minutes and the meeting type; notes, " \
                               "comments, meeting actions, participants, presence and the group timesheets all stay. " \
                               "Turning it back on finds everything intact. ORGANIZERS only (403 organizers_only); " \
                               "422 meeting_running when the meeting is currently running — end it first."
            },
            {
              "name" => "completion_watcher_ids", "in" => "query",
              "schema" => { "type" => "array", "items" => { "type" => "integer" } },
              "description" => "Todo only — REPLACES the list of users notified on completion (send an empty array to clear it). " \
                               "Silently bounded to the project members."
            },
            {
              "name" => "recurrence", "in" => "query", "schema" => { "type" => "string", "enum" => Recurring::RECURRENCES },
              "description" => "Todo only — sets or changes the recurrence rule (future unfinished instances are regenerated). " \
                               "Send \"none\" to stop the series: future unfinished instances are trashed and the to-do becomes standalone. " \
                               "Refused implicitly on an instance (the schedule belongs to the series)."
            },
            # 2026-10-27 — l'outil « Rétrospective ».
            {
              "name" => "voted", "in" => "query", "schema" => { "type" => "boolean" },
              "description" => "RetroNote (keep / improve / start / stop) only — casts (true) or withdraws (false) the token " \
                               "bearer's vote. #{Retrospective::VOTES_PER_PERSON} votes per person and per retrospective (422 invalid when none is left)."
            },
            {
              "name" => "retrospective_fields", "in" => "query", "schema" => { "type" => "object" },
              "description" => "Retrospective only — send any of: kind, held_on, facilitator_id, follow_up_on, " \
                               "#{Retrospective::TEXT_FIELDS.join(", ")}, project_sheet[row][planned|actual] " \
                               "(rows: #{Retrospective::SHEET_ROWS.join(", ")}), aar[axis][#{Retrospective::AAR_COLUMNS.join("|")}] " \
                               "(axes: #{Retrospective::AAR_AXES.join(", ")}), checklist[item] (booleans: #{Retrospective::CHECKLIST_ITEMS.join(", ")}), " \
                               "follow_up_observations[#{Retrospective::OBSERVATIONS.join("|")}]. Grids are merged cell by cell; unknown keys are ignored. " \
                               "Read everything back in `retrospective` of GET /recordings/{id}."
            },
            {
              "name" => "status", "in" => "query", "schema" => { "type" => "string" },
              "description" => "Quote only — REFUSED (422 use_quote_transitions), along with sent_on, accepted_on and accepted_via. " \
                               "Use quote_send / quote_accept. These keys used to be ignored in silence behind a 200."
            }
          ]
        },
        "delete" => { "summary" => "Trash a recording" }
      },
      # ISC-440 — les GESTES de la spine, hérités par tous les recordables. Ils
      # étaient routés et testés sans être documentés ici : un spec qui tait dix
      # routes n'est pas un spec complet.
      "/recordings/{id}/comments" => { "post" => {
        "summary" => "Comment the recording (body: HTML). voice_note (optional): the signed_id of a file sent through POST /direct_uploads by the bearer for this hub, " \
                     "an audio recording of at most 25 MB that may stand in for the text (422 invalid_signed_id, upload_incomplete, voice_note_too_large, or invalid when it is not audio)",
        "parameters" => [
          { "name" => "voice_note", "in" => "query", "required" => false, "schema" => { "type" => "string" } },
          { "name" => "kind", "in" => "query", "schema" => { "type" => "string", "enum" => %w[internal reply] },
            "description" => "reply also emails the original sender of a forward; anything else is internal" }
        ]
      } },
      "/recordings/{id}/boost" => {
        "post" => { "summary" => "Boost (short reaction; content defaults to 🙌)" },
        "delete" => { "summary" => "Remove YOUR boost only: boost_id (optional) names which of yours, otherwise your first one" }
      },
      "/recordings/{id}/subscription" => {
        "post" => { "summary" => "Subscribe to notifications. user_id (optional) subscribes that person instead, who must be able to see the recording (403 not_subscribable otherwise)" },
        "delete" => { "summary" => "Unsubscribe. user_id (optional) unsubscribes that person, under the same guard" }
      },
      "/recordings/{id}/read" => { "post" => { "summary" => "Mark read" } },
      "/recordings/{id}/bookmark" => {
        "post" => { "summary" => "Bookmark (idempotent)" },
        "delete" => { "summary" => "Remove YOUR bookmark" }
      },
      "/recordings/{id}/spotlight" => {
        "post" => { "summary" => "Spotlight on the project page — collective, ≤10 per project, project members only. " \
                                 "422 spotlight_cap when the project is full; 403 spotlight_members_only otherwise. " \
                                 "Only types with a page of their own can be spotlighted." },
        "delete" => { "summary" => "Remove the spotlight (anyone in the project, not just whoever raised it)" }
      },
      # #1160 — the QUOTE lifecycle, through the spine. Each gesture calls the
      # very service the screen calls (QuoteDispatch / QuoteAcceptance /
      # QuoteVersioning): no status can be set as a plain field any more, so the
      # API can no longer claim an offer was sent that nobody ever received.
      # Guards, in that order: 404 outside the design coordination door (another
      # hub, a dropped design, a worksite you do not coordinate), 403
      # coordination_read_only when you are not a member of the project, 422
      # not_a_quote when the recording is anything else.
      "/recordings/{id}/quote_send" => {
        "post" => {
          "summary" => "Send the quote to its holder (Quote only): sets it to `sent` (the FIRST sent_on keeps running the validity), " \
                       "records the `quote_sent` activity event, reconciles the holder's contact with a member account, and mails " \
                       "ConceptioMailer.quote_to_holder to the first holder that has an email. " \
                       "The response says who it went to (`sent_to: {name, email}`) or `sent_to: null` with `warning: \"no_holder\"` " \
                       "— the gesture stays possible without a holder (the designer hands the quote over) but never pretends it wrote to someone. " \
                       "422 already_accepted on an ACCEPTED quote (a signature is not asked twice); 403 coordination_read_only; 422 not_a_quote.",
          "parameters" => [
            { "name" => "sent_on", "in" => "query", "schema" => { "type" => "string", "format" => "date" },
              "description" => "Dates a send made outside the app (a PDF offer mailed by hand). Ignored once sent_on is set." },
            { "name" => "notify", "in" => "query", "schema" => { "type" => "boolean", "default" => true },
              "description" => "false records the state WITHOUT mailing the holder — for that same outside-the-app case. Default true: the screen's behaviour." }
          ]
        }
      },
      "/recordings/{id}/quote_accept" => {
        "post" => {
          "summary" => "Accept the quote on the team's side (Quote only) — an agreement received elsewhere. " \
                       "IDEMPOTENT: sets `accepted`, `accepted_via=team`, records the `quote_accepted` event once, and drops ONE draft " \
                       "Revenue into Administratio (never two — `revenue_id` is the proof, and it is returned at the top level). " \
                       "403 coordination_read_only; 422 not_a_quote.",
          "parameters" => [
            { "name" => "accepted_on", "in" => "query", "schema" => { "type" => "string", "format" => "date" },
              "description" => "Dates an agreement received earlier. Never moves a date already set." }
          ]
        }
      },
      "/recordings/{id}/quote_new_version" => {
        "post" => {
          "summary" => "Create the NEXT version of the quote (Quote only): version + 1, back to `draft`, lines copied in order, " \
                       "same recording title. The source quote is left untouched — a sent quote is not rewritten. " \
                       "201 with the NEW recording serialized. 403 coordination_read_only; 422 not_a_quote."
        }
      },
      "/recordings/{id}/archive" => { "post" => { "summary" => "Archive (with children) — drops the spotlight" } },
      "/recordings/{id}/restore" => { "post" => { "summary" => "Restore from archive or trash" } },
      "/recordings/{id}/assignees" => { "patch" => { "summary" => "REPLACE assignees (todo/card; project members only)" } },
      "/recordings/{id}/column" => { "patch" => { "summary" => "Move a card to a column (done column timestamps completion)" } },
      "/recordings/{id}/move" => { "patch" => {
        "summary" => "Move to another project (same tool, children follow) or into another container",
        "description" => "A Timesheet (hours line) moves with target_project_id only, by hub ADMINS: " \
                         "journaled as `moved`, detached from its meeting batch. 403 admins_only; 422 " \
                         "mileage_claim_locked (already in a mileage claim: fix that expense's allocation instead), " \
                         "time_tracking_disabled (target has no time tracking). Archived targets are allowed.",
        "parameters" => [
          { "name" => "destination_parent_id", "in" => "query", "schema" => { "type" => "integer" },
            "description" => "Recording id of a container (e.g. another to-do list) to move into, instead of a project" }
        ]
      } },
      "/recordings/{id}/copy" => { "post" => {
        "summary" => "Copy to another project or into another container",
        "parameters" => [
          { "name" => "destination_parent_id", "in" => "query", "schema" => { "type" => "integer" },
            "description" => "Recording id of a container (e.g. another to-do list) to copy into, instead of a project" }
        ]
      } },
      "/recordings/{id}/merge" => {
        "post" => { "summary" => "Merge Contacts: {id} survives, merged_recording_id disappears (irreversible; same hub, same kind)" }
      },
      # Phase 12 T1 (ISC-818/822) — manual meeting status of a ScheduleEntry.
      # Both transitions go through the model, which enforces the organizer
      # guard: a token whose bearer does not organize the event gets 403.
      "/recordings/{id}/meeting_start" => {
        "post" => { "summary" => "Start the meeting (ScheduleEntry only; ORGANIZERS only — 403 organizers_only otherwise; " \
                                 "422 meeting_state if already started; 422 not_a_meeting when the meeting mode is off)" }
      },
      "/recordings/{id}/meeting_end" => {
        "post" => { "summary" => "End the meeting (ScheduleEntry only; ORGANIZERS only — 403; 422 meeting_state unless currently running)" }
      },
      "/recordings/{id}/meeting_held" => {
        "post" => { "summary" => "Record a PAST meeting nobody started as held (ScheduleEntry only): sets both timestamps at once " \
                                 "so the after-meeting (minutes, action triage, next edition's recap) opens. " \
                                 "Optional meeting_started_at / meeting_ended_at (ISO 8601) default to the event's planned schedule. " \
                                 "ORGANIZERS only (403 organizers_only); 422 meeting_state when the event is not past, already started, " \
                                 "or when the proposed hours do not hold (end before start, end in the future). " \
                                 "Real attendees stay empty — nobody was on the page." }
      },
      "/recordings/{id}/meeting_reset" => {
        "post" => { "summary" => "Undo a meeting started or ended by mistake (ScheduleEntry only): clears both timestamps, " \
                                 "the meeting is upcoming again. Minutes, notes, tasks and agenda stay. " \
                                 "Organizers and hub admins only (403 organizers_only); 422 meeting_state when the meeting never started." }
      },
      "/recordings/{id}/meeting_resume" => {
        "post" => { "summary" => "Resume a meeting ended too early (ScheduleEntry only): clears the end timestamp, the meeting is running again " \
                                 "(start kept). Organizers and hub admins only (403 organizers_only); 422 meeting_state when it has not ended." }
      },
      # T9 (ISC-821/822) — the meeting's video link, created on Google Meet and
      # written into the event's `location` (no parallel field: the whole app
      # already reads the video link from there).
      "/recordings/{id}/meeting_link" => {
        "post" => { "summary" => "Create a Google Meet space and put its link in the event's location (ScheduleEntry only). " \
                                 "Anyone who can see the event; 422 meeting_link_exists when a link is already there " \
                                 "(force=true replaces it: organizers, the event's creator or a hub admin only, else 403 organizers_only); " \
                                 "429 rate_limited beyond 10 links in 10 minutes per person; 503 google_meet_unavailable (with a `missing` list) when the " \
                                 "Google OAuth credentials are not configured yet; 502 google_meet_error when Google refused. " \
                                 "No Google Calendar event is ever created by THIS gesture — pushing the event " \
                                 "to Google Calendar is a separate, opt-in gesture (/recordings/{id}/google_sync)." }
      },
      # G1 Phase 14 (ISC-1088, #1172) — replay the ONE-WAY push of an event to
      # Google Calendar (Terranova → Google, never the other way round). The
      # mirror is normally kept by a job on every meaningful change; this path
      # is the manual retry after a refusal, or after switching the hub toggle on.
      "/recordings/{id}/google_sync" => {
        "post" => { "summary" => "Push (create or update) the event in the Google Calendar of google@semisto.org and " \
                                 "invite organizers + participants (ScheduleEntry only — 422 not_a_schedule_entry otherwise). " \
                                 "ORGANIZERS only (403 organizers_only); 403 impersonation_refused while impersonating; " \
                                 "429 rate_limited beyond 10 pushes per 10 minutes per user. " \
                                 "IDEMPOTENT: `event.google_event_id` makes a second push an update, never a duplicate. " \
                                 "409 google_sync_disabled when the hub toggle is off (off by default); " \
                                 "422 google_not_configured (with a `missing` list) when the Google OAuth credentials are absent; " \
                                 "502 google_calendar_error when Google refused. Read `event.google_sync_state` " \
                                 "(off|pending|synced|failed) to know where the mirror stands. ONE WAY ONLY: changes made " \
                                 "in Google never come back into Terranova." }
      },
      # ISC-1045 (#1161) — cancel an event WITHOUT deleting it. The event stays
      # visible everywhere (struck through, never actionable), reminders go
      # quiet, participants are notified, and the iCal feed says CANCELLED.
      "/recordings/{id}/cancel" => {
        "post" => { "summary" => "Cancel the event WITHOUT deleting it (ScheduleEntry only — 422 schedule_entry_only otherwise). " \
                                 "Optional `reason` (shown on the banner and in the notification). Same rights as Edit/Delete — no organizer guard. " \
                                 "422 meeting_state when the meeting is running or ended, when it is already cancelled, or on a SERIES PARENT " \
                                 "(cancel an occurrence, never the rule). A cancelled occurrence is detached from its series." },
        "delete" => { "summary" => "Reinstate a cancelled event (ScheduleEntry only). 422 meeting_state when it is not cancelled. " \
                                   "Reminders resume on their own — the job reads the state when it runs." }
      },
      # ISC-401 — les lignes de chat d'un Campfire, via SON recording.
      "/recordings/{recording_id}/lines" => {
        "get" => { "summary" => "Chat lines of a Campfire recording (newest first, pages of 100, offset). " \
                                "Each line carries its thread fields: thread_parent_id, also_in_channel, " \
                                "thread_replies_count, last_thread_reply_at. `thread_parent_id` filters to the replies of ONE thread. " \
                                "A line also carries `attachment` (the file posted with it) and `voice_note`, each null or the " \
                                "usual file block { filename, content_type, byte_size, checksum (base64 MD5), download_url, " \
                                "expires_at }: download_url is a signed ActiveStorage URL valid 30 minutes, usable WITHOUT token." },
        "post" => { "summary" => "Post a chat line (body: text). Authored by the token bearer. Optional `thread_parent_id` " \
                                 "replies in that line's thread (422 thread_parent_not_found when it is not in this Campfire); " \
                                 "`also_in_channel` (default true) also shows the reply in the main channel flow." }
      },
      "/recordings/{recording_id}/lines/{id}" => {
        "patch" => { "summary" => "Edit YOUR OWN line only: rich_body (HTML, as the v1 editor sends it) or body (plain text)" },
        "delete" => { "summary" => "Delete YOUR OWN line only (a hub admin may delete anyone's line)" }
      },
      # ISC-811/822 — l'ordre du jour d'un ScheduleEntry, via SON recording.
      # Écriture réservée aux ORGANISATEURS de l'événement (garde au modèle) :
      # tout écart part en 403 organizers_only.
      # ISC-1261 (#1255) — TOUTES les sous-ressources de réunion ci-dessous
      # répondent **422 not_a_meeting** sur un événement dont le mode réunion est
      # éteint — ni 404 ni 403 : le client doit distinguer « ça n'existe pas » et
      # « je n'ai pas le droit » de « cet événement n'est pas une réunion ».
      "/recordings/{recording_id}/agenda_items" => {
        "get" => { "summary" => "Agenda of a ScheduleEntry recording (points and pauses, ordered by position). " \
                                "422 not_a_meeting when the event's meeting mode is off." },
        "post" => { "summary" => "Add an agenda item (kind: point|pause, title, owner_id, duration_minutes, " \
                                 "description as rich HTML). ORGANIZERS of the event only (403 organizers_only " \
                                 "otherwise). A pause never has an owner, and never a description either " \
                                 "(422). The `description` is written when PREPARING the meeting and reads " \
                                 "under the item title — it is NOT the shared note, which is written DURING " \
                                 "the meeting (see .../note). Empty rich HTML stores nothing. Items read back " \
                                 "has_description, description_html and description_text." }
      },
      "/recordings/{recording_id}/agenda_items/reorder" => {
        "patch" => { "summary" => "Reorder the whole agenda: order[][id, position]. ORGANIZERS only." }
      },
      "/recordings/{recording_id}/agenda_items/{id}" => {
        "patch" => { "summary" => "Edit an agenda item (title, owner_id, duration_minutes, description as " \
                                  "rich HTML). ORGANIZERS only. Sending empty rich HTML for `description` " \
                                  "DELETES the description. 422 on a pause with a description." },
        "delete" => { "summary" => "Delete an agenda item. ORGANIZERS only." }
      },
      # ISC-1063 (#1168) — l'état « traité » d'un point, indépendant du curseur :
      # marquer traité un point qu'on n'a pas abordé ne déplace pas la réunion.
      "/recordings/{recording_id}/agenda_items/{id}/cover" => {
        "patch" => {
          "summary" => "Mark an agenda item as COVERED (already dealt with). ORGANIZERS only. " \
                       "Covering an item that is NOT the current one leaves the meeting cursor untouched " \
                       "— that is the point of this route. Covering the CURRENT item also moves the cursor " \
                       "to the first UNCOVERED item downstream (or releases it at the end of the agenda). " \
                       "Errors: 403 organizers_only, 422 pause_not_coverable (a break is never covered), " \
                       "404 outside your hub, 401 without a token, 403 without the `projecto` scope."
        },
        "delete" => {
          "summary" => "Un-cover an agenda item (back to « to be covered »). ORGANIZERS only. " \
                       "Never touches the meeting cursor. Errors: 403 organizers_only."
        }
      },
      # Michael, 2026-12-16 — reporter un point non traité à la prochaine réunion du même type.
      "/recordings/{recording_id}/agenda_items/{id}/postpone" => {
        "post" => {
          "summary" => "Postpone an uncovered agenda point to the next meeting of the same type: it lands " \
                       "there as a PROPOSAL (postponed_from = this meeting), which that meeting's organizers " \
                       "accept or not. The point stays here, uncovered. Replaying it creates no duplicate. " \
                       "ORGANIZERS of this meeting only. Returns agenda_item and postponed_to " \
                       "{recording_id, title, starts_at}. Errors: 403 organizers_only, 422 no_next_meeting " \
                       "(with the message to show), 422 pause_not_postponable."
        }
      },
      # ISC-1069 (#1169) — la note PARTAGÉE d'un point : une seule par point,
      # écrite par quiconque voit l'événement (pas de garde organisateur ici —
      # c'est la note DE LA RÉUNION, pas celle de quelqu'un).
      "/recordings/{recording_id}/agenda_items/{agenda_item_id}/note" => {
        "get" => {
          "summary" => "Read the SHARED note of an agenda item (body_html, body_text, has_note, " \
                       "excerpt, last_author, updated_at). A point with no note yet reads as an " \
                       "empty note, never a 404. Errors: 404 outside your hub, 401 without a token, " \
                       "403 without the `projecto` scope."
        },
        "put" => {
          "summary" => "Write the SHARED note of an agenda item (body_html). Created on first write, " \
                       "rewritten afterwards (idempotent upsert). Open to anyone who can SEE the event " \
                       "— unlike the agenda itself, there is no organizer guard. Pass `background=1` " \
                       "for a save fired while leaving the page: a background save never empties a " \
                       "note that has content. Errors: 422 pause_has_no_note (a break is never " \
                       "documented), 400 param_missing, 404 outside your hub, 401 without a token, " \
                       "403 without the `projecto` scope."
        }
      },
      # ISC-1584 — les PROPOSITIONS de points, à part de l'ordre du jour. Les
      # participants proposent ; les organisateurs valident, reportent, suppriment.
      "/recordings/{recording_id}/agenda_proposals" => {
        "get" => {
          "summary" => "Agenda item PROPOSALS of a ScheduleEntry recording — kept apart from the agenda " \
                       "until an organizer decides. Returns `agenda_proposals` (id, title, description, " \
                       "author, postponed_from, postponed_at, refused_at, refused_by, refusal_note, supporters), and for the token holder: `can_propose`, " \
                       "`can_decide` (is an organizer), `proposals_closed` and `postpone_target` (the edition a postpone would " \
                       "land in, or null when there is none). 422 not_a_meeting when meeting mode is off."
        },
        "post" => {
          "summary" => "Propose an agenda item (title, optional plain-text description). PARTICIPANTS and " \
                       "ORGANIZERS of the event only (403 participants_only otherwise). Refused on a " \
                       "cancelled event (409 event_cancelled), on a meeting that has ENDED or whose date " \
                       "has PASSED without it running (409 proposals_closed — organizers keep their " \
                       "gestures on existing proposals), and in a project you can only read (403 " \
                       "read_only_project) — unless you are a DESIGNATED PARTICIPANT of the event, who " \
                       "may propose and withdraw their own proposal there. Organizers are notified (kind `agenda_proposal`)."
        }
      },
      "/recordings/{recording_id}/agenda_proposals/{id}" => {
        "delete" => {
          "summary" => "Delete a proposal. ORGANIZERS, or its AUTHOR withdrawing their own " \
                       "(403 author_or_organizers_only otherwise). Nothing is added to the agenda."
        }
      },
      "/recordings/{recording_id}/agenda_proposals/{id}/accept" => {
        "post" => {
          "summary" => "ACCEPT a proposal: it becomes an agenda POINT at the end of the agenda (title and " \
                       "description carried over, owner = the proposal's author when still a human of the " \
                       "hub) and the proposal disappears. Returns the created `agenda_item`. ORGANIZERS only " \
                       "(403 organizers_only), never on a cancelled event (409 event_cancelled)."
        }
      },
      "/recordings/{recording_id}/agenda_proposals/{id}/postpone" => {
        "post" => {
          "summary" => "POSTPONE a proposal to the next meeting of the same type: the next future edition " \
                       "(same meeting_type, meeting mode on, not cancelled, not trashed/archived, visible to " \
                       "you, starting after now and after this event), where it stays a PROPOSAL. Returns " \
                       "the proposal and `postponed_to`. ORGANIZERS only (403 organizers_only). " \
                       "422 no_next_meeting — with a human-readable `message` to show — when no such " \
                       "edition is planned yet, or when the event has no meeting type."
        }
      },
      # Michael, 2026-12-15 — le refus MOTIVÉ et les soutiens (« 👍 »).
      "/recordings/{recording_id}/agenda_proposals/{id}/refuse" => {
        "post" => {
          "summary" => "REFUSE a proposal with an optional `note` saying why (max 2000 characters). The " \
                       "proposal STAYS listed, marked refused, with the note; organizers may still accept, " \
                       "postpone or delete it. The author is notified (kind `agenda_proposal_refused`). " \
                       "ORGANIZERS only (403 organizers_only)."
        }
      },
      "/recordings/{recording_id}/agenda_proposals/{id}/refusal_note" => {
        "patch" => {
          "summary" => "Edit the refusal `note` of a refused proposal, or delete it with an empty `note` " \
                       "(the proposal stays refused). The author is notified again when a new or changed " \
                       "note awaits them (the previous notification is replaced). ORGANIZERS only " \
                       "(403 organizers_only); 409 not_refused when the proposal is not refused."
        }
      },
      "/recordings/{recording_id}/agenda_proposals/{id}/support" => {
        "post" => {
          "summary" => "SUPPORT (thumbs up) a proposal. Participants and organizers who could propose, " \
                       "never the author on their own proposal (403 supporters_only); 409 proposals_closed " \
                       "once the meeting has ended, 409 event_cancelled. Idempotent. Returns the proposal with `supporters`."
        },
        "delete" => {
          "summary" => "Withdraw your support of a proposal. Idempotent. Returns the proposal with `supporters`."
        }
      },
      # ISC-1302 (#1259) — la transcription serveur d'un fichier audio/vidéo de
      # Docs & Files. `{upload_id}` est l'identifiant du RECORDING du fichier,
      # comme partout ailleurs ici.
      "/uploads/{upload_id}/transcript" => {
        "get" => {
          "summary" => "State of the file's most recent server transcription — status " \
                       "(pending/processing/ready/failed/unavailable), slice progress, and, once ready, " \
                       "`document_id` / `document_recording_id` of the Document it produced, failure_message (the sentence " \
                       "the screen shows for a failed one) and processing_elapsed_seconds. `documents` lists every ready " \
                       "transcription's Document, newest first. " \
                       "Errors: 404 transcript_not_found (never transcribed), 404 outside your hub."
        },
        "post" => {
          "summary" => "Transcribe this audio/video file on the server. Queued behind the SAME " \
                       "single-slot lock as meeting transcriptions. Re-running on an already " \
                       "transcribed file creates a SECOND transcription and a second Document — " \
                       "nothing is ever overwritten. Errors: 409 transcript_processing (one is " \
                       "already in flight), 422 not_transcribable (the file has no audio track), " \
                       "403 read_only_project (not a member of the project), 403 without the " \
                       "`projecto` scope."
        }
      },
      "/recordings/{recording_id}/meeting_notes" => {
        "get" => { "summary" => "Meeting notes of a ScheduleEntry recording — one per person, newest first, readable by anyone who sees the event" },
        "post" => { "summary" => "Write MY note (body: HTML) — created on first write, rewritten on subsequent posts (idempotent upsert)" }
      },
      # ISC-1050 (#1162) — l'import Word d'une note, en multipart. Même service
      # et même upsert que l'écran ; c'est la porte de reprise des anciennes
      # notes Word.
      "/recordings/{recording_id}/meeting_notes/import" => {
        "post" => {
          "summary" => "Import MY meeting note from a Word .docx (multipart). " \
                       "Converted to Lexxy HTML (headings, bold/italic/strikethrough, links, nested lists, quotes; " \
                       "tables flattened one row per paragraph; images ignored and reported in `warnings`). " \
                       "Upserts the token bearer's own note — 201 on creation, 200 afterwards. " \
                       "Errors: 400 param_missing (no file), 415 unsupported_file (not a .docx), " \
                       "413 file_too_large (> 10 MB), 422 unreadable_docx, 422 empty_document, 403 author_only.",
          "parameters" => [
            {
              "name" => "mode", "in" => "query",
              "schema" => { "type" => "string", "enum" => %w[append replace], "default" => "append" },
              "description" => "append (default) adds the imported HTML after the existing note; replace overwrites it."
            }
          ],
          "requestBody" => {
            "required" => true,
            "content" => {
              "multipart/form-data" => {
                "schema" => {
                  "type" => "object",
                  "properties" => {
                    "file" => { "type" => "string", "format" => "binary" },
                    "mode" => { "type" => "string", "enum" => %w[append replace] }
                  },
                  "required" => [ "file" ]
                }
              }
            }
          }
        }
      },
      "/recordings/{recording_id}/meeting_notes/{id}" => {
        "patch" => { "summary" => "Edit a meeting note by id (body: HTML). AUTHOR only (403 author_only otherwise)." }
      },
      # T5 (ISC-813/814/822) — le relevé d'actions d'un ScheduleEntry, via SON
      # recording. OUVERT à quiconque voit l'événement (D2) ; la promotion est
      # bornée AU MODÈLE aux projets accessibles au porteur du jeton.
      "/recordings/{recording_id}/meeting_actions" => {
        "get" => { "summary" => "Meeting actions of a ScheduleEntry recording (ordered by position)" },
        "post" => { "summary" => "Add a meeting action (body, owner_id?, assignee_ids[]?, project_id?, todolist_recording_id?). Open to anyone who can see the event (D2). Authored by the token bearer. " \
                                 "ISC-1053: a REAL spine Todo is composed WITH it, in the list of its subject: todolist_recording_id (a list of the hub's « Tâches »), " \
                                 "or project_id (a project, or the one list of an Academy activity; the todo joins its loose tasks). Either must be one the bearer can write in (422 otherwise). " \
                                 "With neither: the activity's list for a session of an Academy activity, the hub's « Tâches » without a list for an event the whole hub may open, " \
                                 "the project's loose tasks for a closed project. A meeting no longer makes a dated list of its own. " \
                                 "The response carries todo_recording_id and todolist_title. If a closed project has no " \
                                 "todoset the action is still created, without a todo (todo_recording_id null)." }
      },
      "/recordings/{recording_id}/meeting_actions/{id}" => {
        "patch" => { "summary" => "Edit a meeting action (body, owner_id, assignee_ids[]) — open to anyone with access. assignee_ids sets ONE OR MORE assignees on the action's Todo (humans of the event's hub, others ignored); the first becomes owner_id. An empty array clears them." },
        "delete" => { "summary" => "Delete a meeting action — open to anyone with access. ISC-1057: its Todo goes to the project trash with it (restorable)." }
      },
      # ISC-1055/1059 (#1167) — RANGER la tâche née avec l'action.
      "/recordings/{recording_id}/meeting_actions/{id}/todo" => {
        "patch" => { "summary" => "Move the action's Todo to another project/list (project_id OR todolist_recording_id). " \
                                  "It moves WITH its subtasks and comments, landing at the foot of the target list. " \
                                  "Target project MUST be accessible to the bearer (422 project_off_limits otherwise; " \
                                  "422 no_todolist when the target project has no list; 422 no_todo when the action has no todo yet)." }
      },
      "/recordings/{recording_id}/meeting_actions/{id}/done_inline" => {
        "post" => { "summary" => "Mark 'settled during the meeting' (done_inline_at)" },
        "delete" => { "summary" => "Unmark 'settled during the meeting'" }
      },
      "/recordings/{recording_id}/meeting_actions/{id}/promote" => {
        "post" => { "summary" => "Promote into a REAL spine Todo (project_id, todolist_recording_id?, assignee_id?, due_on? — never defaulted). Target project MUST be accessible to the bearer (403 project_off_limits otherwise; 409 already_promoted; 422 no_todolist)." }
      },
      # #1140 — pointer les heures de TOUS les participants d'une réunion en un
      # appel. Le pendant exact de la modale de la page : une durée et une note
      # pour tout le monde, des kilomètres et une nature par personne.
      "/recordings/{recording_id}/timesheets" => {
        "post" => { "summary" => "Log the meeting's hours for SEVERAL people at once (ScheduleEntry only). " \
                                 "Body: hours (decimal > 0), description (note, ≤140 chars), " \
                                 "people[] of { user_id, kilometers?, billable?, beyond_package? } — one Timesheet recording per person, " \
                                 "composed in the meeting's project, worked_on = the meeting's day in the hub's time zone, " \
                                 "creator = the token bearer. All or nothing (one transaction). " \
                                 "Organizers and hub admins log anyone; any other invited or attended participant logs their OWN line only " \
                                 "(403 not_organizer otherwise); 422 time_tracking_disabled when the project does not " \
                                 "track time (#112); 422 meeting_state before the meeting is over; 422 invalid " \
                                 "(no one listed, someone outside the hub, hours ≤ 0). " \
                                 "GET /recordings/{id} exposes participants, attendees and duration_minutes to prepare the call." }
      },
      # T6 (ISC-810/817/822) — « La dernière fois » : la mémoire d'une réunion
      # récurrente d'une édition à l'autre.
      "/recordings/{recording_id}/last_time" => {
        "get" => { "summary" => "Recap of the PREVIOUS edition of the same meeting type (ScheduleEntry only): " \
                                "a narrative summary of its minutes (one or two paragraphs — summary, " \
                                "summary_paragraphs, summary_by_nova), per-person action tally (never the raw " \
                                "list), and the actions still outstanding. Bounded to what the bearer can see; " \
                                "200 with last_time: null when there is no previous edition. " \
                                "open_tasks lists every task still open from ALL earlier editions of the type, " \
                                "each with the meeting it was first noted in (since, since_recording_id) and " \
                                "whether this meeting already keeps it (carried)." }
      },
      "/recordings/{recording_id}/last_time/carry/{meeting_action_id}" => {
        "post" => { "summary" => "Carry one still-outstanding action of ANY earlier edition into this one " \
                                 "(same body, same task, origin kept in carried_from_id). Idempotent. " \
                                 "assignee_id hands it to someone else on the way. " \
                                 "403 not_previous_edition if the action does not come from a visible earlier " \
                                 "edition; 409 already_settled if it is already done." }
      },
      # T8 (ISC-815/831/832/822) — le compte rendu rédigé par Nova, et les
      # engagements qu'elle a lus sans les trouver au relevé. La lecture du
      # compte rendu voyage déjà avec l'événement (`event.minutes*`).
      "/recordings/{recording_id}/minutes" => {
        "post" => { "summary" => "Ask Nova to write the meeting minutes (async job; 202 queued). ORGANIZERS only (403 organizers_only); the meeting must be ended (409 meeting_wrong_state); a hand-written or hand-edited minutes is protected (409 minutes_by_hand) unless force=true." }
      },
      "/recordings/{recording_id}/minutes/share" => {
        "post" => { "summary" => "Notify participants (absentees included) that the minutes are ready. ORGANIZERS only." }
      },
      "/recordings/{recording_id}/meeting_action_suggestions" => {
        "get" => { "summary" => "Forgotten actions Nova suggested for this meeting (pending=true to keep only the undecided ones). Readable by anyone who sees the event." }
      },
      "/recordings/{recording_id}/meeting_action_suggestions/{id}/accept" => {
        "post" => { "summary" => "Accept a suggestion: a REAL meeting action is created in the relevé, authored by Nova; who accepted is kept on the suggestion (409 already_resolved)." }
      },
      "/recordings/{recording_id}/meeting_action_suggestions/{id}" => {
        "delete" => { "summary" => "Dismiss a suggestion — nothing is created, the trace is kept (409 already_resolved)." }
      },
      # T10 Réunions (ISC-834/822) — la page du TYPE de réunion.
      "/meeting_types" => {
        "get" => { "summary" => "Meeting types of the current hub (id, name, description, topics_call_enabled, organizer_reminder_enabled, tasks_reminder_enabled, links)." },
        "post" => { "summary" => "Create a meeting type (hub ADMINS only, 403 forbidden). Body: {meeting_type: {name, description}}. " \
                                 "Names are unique per hub (422). Events only PICK existing types." }
      },
      "/poles" => {
        "get" => { "summary" => "Poles of the current hub (id, canonical_key, label, enabled), in display order — " \
                                "the ids to use as a project's pole_id. contribution_rules: the pole's rules for its " \
                                "contribution to the common pot (rate_percent of an activity's net profit, effective_from), newest first." }
      },
      # ISC-1569 — les « Liens utiles » d'un type, en écriture (admins du hub).
      "/meeting_types/{meeting_type_id}/links" => {
        "post" => { "summary" => "Add a useful link to a meeting type (hub ADMINS only, 403 forbidden). Body: {link: {label, url}}. " \
                                 "url must be http(s)://host… or an internal path starting with a single / — anything else " \
                                 "(javascript:, data:, //host, relative) is refused with 422. The link is appended last." }
      },
      "/meeting_types/{meeting_type_id}/links/{id}" => {
        "patch" => { "summary" => "Update a useful link's label/url (hub ADMINS only; same URL rules, 422)." },
        "delete" => { "summary" => "Remove a useful link (hub ADMINS only). It disappears from every meeting of the type." }
      },
      "/meeting_types/{meeting_type_id}/links/{id}/move" => {
        "patch" => { "summary" => "Move a useful link one step (direction=up|down; hub ADMINS only). At either end nothing moves " \
                                  "and moved=false is returned; the reordered list comes back in links." }
      },
      "/meeting_types/{id}" => {
        "delete" => { "summary" => "Delete a meeting type (hub ADMINS only). Its events are kept and simply lose their type; its useful links go with it." },
        "get" => { "summary" => "One meeting type with its editions (bounded to what the bearer can see): " \
                                "per-edition action completion (actions_total/settled/outstanding/completion_percent) " \
                                "and the DECISIONS register: recorded decisions (id) and the lines only written in the " \
                                "minutes (id null), each once, newest first." },
        "patch" => { "summary" => "Update a meeting type (hub ADMINS only, 403 forbidden). Body: {meeting_type: {name, description, " \
                                  "topics_call_enabled, organizer_reminder_enabled, tasks_reminder_enabled}} (the three booleans may also be sent at the root). " \
                                  "Renaming: every edition follows the new name (unique per hub, 422). topics_call_enabled turns " \
                                  "the 7-day CALL FOR TOPICS notification (kind meeting_topics) on or off; organizer_reminder_enabled " \
                                  "the 5-day reminder to the organizers (kind reminder); tasks_reminder_enabled the 3-day reminder to whoever still " \
                                  "carries an open task (kind meeting_tasks). All off by default; events without a type get none." }
      },
      # ISC-407 (solde) — activité, journal d'un recording, « la totale ».
      "/activity" => { "get" => { "summary" => "Activity feed, same access rule as the screen (filter: project_id, offset)" } },
      "/everything" => { "get" => { "summary" => "The whole spine at a glance: counts by type + 20 most recent" } },
      "/recordings/{recording_id}/events" => { "get" => { "summary" => "Change journal of one recording (who did what, when)" } },
      # ISC-407 — la recherche globale : même index unique, même portée que l'écran.
      "/search" => {
        "get" => {
          "summary" => "Global search (accent-insensitive), scoped to what the bearer can see.",
          "parameters" => [
            { "name" => "q", "in" => "query", "required" => true, "schema" => { "type" => "string" } },
            { "name" => "type", "in" => "query", "schema" => { "type" => "string", "enum" => Recording::RECORDABLE_TYPES } },
            { "name" => "project_id", "in" => "query", "schema" => { "type" => "integer" } },
            { "name" => "offset", "in" => "query", "schema" => { "type" => "integer" } }
          ]
        }
      },
      # ISC-408 — les notifications du porteur, scopées hub (aucune fuite inter-hubs).
      "/notifications" => {
        "get" => {
          "summary" => "The bearer's notifications in the current hub (newest first).",
          "parameters" => [
            { "name" => "unread", "in" => "query", "schema" => { "type" => "string", "enum" => [ "1" ] } },
            { "name" => "offset", "in" => "query", "schema" => { "type" => "integer" } }
          ]
        }
      },
      "/notifications/{id}/read" => { "post" => { "summary" => "Mark read (read=0 to mark unread). Own notifications only." } },
      "/notifications/read_all" => { "post" => { "summary" => "Mark all unread notifications read (current hub; group=<project key> limits it to one project group)" } },
      "/notifications/silence" => {
        "post" => { "summary" => "Global Shhh: silence the calm-notify pipeline for the bearer" },
        "delete" => { "summary" => "Un-silence notifications" }
      },
      # ISC-395 — qui participe à un projet ; ajout/retrait bornés aux membres du hub.
      "/projects/{project_id}/people" => {
        "get" => { "summary" => "Project members (people — id, name = full name, first_name, last_name, email) and the project's access mode" },
        "post" => { "summary" => "Add a hub member to the project (user_id)" }
      },
      "/projects/{project_id}/people/{id}" => {
        "delete" => { "summary" => "Remove a member from the project" }
      },
      # #1021 (ISC-863) — les groupes du hub liés à un projet. Lier invite toutes
      # les personnes du groupe (memberships dérivées) ; délier retire celles que
      # plus aucun groupe lié ne porte. Les invitées en propre ne bougent jamais.
      "/projects/{project_id}/groups" => {
        "get" => { "summary" => "Hub groups with their link status for this project (linked, members, derived_here)" },
        "post" => {
          "summary" => "Link a hub group to the project — invites all its people (idempotent). Hub admins only.",
          "parameters" => [
            { "name" => "group_id", "in" => "query", "required" => true, "schema" => { "type" => "integer" } }
          ]
        }
      },
      "/projects/{project_id}/groups/{id}" => {
        "delete" => { "summary" => "Unlink a group (`id` = group id) — removes derived access no other linked group carries. 422 last_human_member if it would empty the project." }
      },
      # ISC-410 — les vues du matin.
      "/my/timesheets" => { "get" => { "summary" => "The bearer's timesheets (time-tracking-enabled projects only) + total hours. " \
                                                    "Each line carries billable and beyond_package (#1242 — billable hours logged beyond " \
                                                    "the client's agreed package; still counted in billable and in total_hours)." } },
      "/my/timesheets/report" => { "get" => {
        "summary" => "« Mes heures » (#747), as the v1 screen reads it: my timesheets in the current hub over a range, from the same " \
                     "query as the v1 screen, Reporting and the profile (Reports::TimesheetQuery, time-tracking-enabled projects only). " \
                     "Range: preset (month|quarter|year|all, default year) or from/to (ISO dates, they win). Requires projecto. Read only. " \
                     "from, to, preset; ratio {share (whole percent, null without hours), total_hours, within_package_hours, " \
                     "beyond_package_hours, volunteer_hours, billable_hours, value_cents and valued_hours (null without rates)}; " \
                     "by_project [{project_id, name, hours, within_package_hours, beyond_package_hours, volunteer_hours, reporting_url or null}]; " \
                     "entries [{id, worked_on, project {id, name}, description, hours, nature (billable|beyond_package|volunteer), " \
                     "kilometers, kilometers_locked, trashable, edit_url}], newest first; csv_url (GET /my/timesheets/export over the same range). " \
                     "Lines are corrected with PATCH /timesheets/{id} and trashed with DELETE /recordings/{id}.",
        "parameters" => [
          { "name" => "preset", "in" => "query", "schema" => { "type" => "string", "enum" => %w[month quarter year all] } },
          { "name" => "from", "in" => "query", "schema" => { "type" => "string", "format" => "date" } },
          { "name" => "to", "in" => "query", "schema" => { "type" => "string", "format" => "date" } }
        ]
      } },
      "/my/timesheets/export" => { "get" => {
        "summary" => "« Mes heures » as CSV (text/csv), the v1 export (#1163): same range parameters as /my/timesheets/report, newest first; " \
                     "columns Date, Projet, Heures, Facturable, Hors_forfait, Kilometres, Phase, Description. Requires projecto.",
        "parameters" => [
          { "name" => "preset", "in" => "query", "schema" => { "type" => "string", "enum" => %w[month quarter year all] } },
          { "name" => "from", "in" => "query", "schema" => { "type" => "string", "format" => "date" } },
          { "name" => "to", "in" => "query", "schema" => { "type" => "string", "format" => "date" } }
        ]
      } },
      "/my/timesheets/form" => { "get" => {
        "summary" => "What the « Nouveau timesheet » form needs (the v1 tray): today, note_max, designer_url (design projects log their " \
                     "hours in Terranova), groups [{label, projects [{id, name}]}] (where I can log time in the current hub: pôles, the " \
                     "collective, Academy activities; accessible, time tracking enabled, active, never a design project) and today_entries [{id, project, hours, nature}]. " \
                     "Entries are created with POST /timesheets. Requires projecto."
      } },
      "/my/bookmarks" => { "get" => { "summary" => "The bearer's bookmarks in the current hub, most recent first: the elements of projects, plus the contacts (with contacto, or academio " \
                                                      "for those of its directory) and the email conversations (with mail, among the mailboxes one opens): " \
                                                      "[{bookmark_id, id (of the recording, or of the conversation for the type MailConversation), type, type_label (the type's name in the bearer's language), " \
                                                      "title (may be null), detail (an email: its correspondent and its mailbox; else null), project, project_id, " \
                                                      "lien (React path relative to /app when LienV2 knows one, else null → /ouvrir)}]" } },
      "/my/bookmarks/{id}" => { "delete" => { "summary" => "Remove one of YOUR bookmarks, by its bookmark_id, whatever it is on. 204; 404 for someone else's.",
                                              "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ] } },
      # v2 — l'accueil unique.
      "/home" => { "get" => { "summary" => "The v2 home for the bearer, all hubs merged: agir (unread messages, today's and overdue " \
                                           "tasks, unread mentions, and waiting: the three latest unread requests a person made of me, " \
                                           "[{id (notification), kind mention|task|event|email|mail_review, actor, actor_short, title, created_at, hub_id}], with waiting_others counting the rest), week (events I take part in or registered to through their form, " \
                                           "in the next 7 days; each with video_url (the agenda's rule: the first link of the location, or of " \
                                           "the notes with projecto; null for a cancelled event or a meeting marked over; the screen decides " \
                                           "when to offer « Rejoindre »), duration_minutes (null all day or without an end), registered, ended (marked over before its time), " \
                                           "has_agenda, people (at most three first names, organizers first, without me) and people_others), " \
                                           "projects (own projects others touched in the last 7 days; each with detail, at most two of " \
                                           "{kind messages|todos|documents, count, by (documents: who last edited)}, among recordings I can read), " \
                                           "hub {news (latest « Nouvelles du mois », projecto), welcome (at most 3 directory newcomers of my hubs, projecto: " \
                                           "{id, name, role, municipality, hub_id}), thanks (the latest mission thank with a note addressed to me, 14 days, projecto: " \
                                           "{note, from, mission_id, at, hub_id}), playbook (a key page I have not read, team + projecto only: " \
                                           "{recording_id, title, hub_id}), upcoming (next hub events across my hubs, team + projecto: [{id, title, starts_at, " \
                                           "all_day, pole, openable, website_url, hub_id}]), admins ([{hub_id, name, people: [{id, name, me}]}])}, you {semos (AccueilMembre states: activate | wallet with balance_cents, " \
                                           "month_gain_cents, month_gain_reason; projecto in the wallet's hub or where Semos are open), notebooks (two latest " \
                                           "Carnets I can read, ASBL members with projecto: [{id, title, authors, cover, url}]), next_activity (my next Academy " \
                                           "activity as a participant, projecto: {id, name, day}), marketplace_new (listings others published in my hubs in the last " \
                                           "7 days; ASBL members with projecto), herbarium ({lived} when I have stamps, projecto in any of my hubs)}, " \
                                           "directory_invitation (true when the directory invite should show, else null; never while impersonating), " \
                                           "to_designs (true when a garden holder who is not an association member should go to /my/designs, else null), and " \
                                           "feedback ({user_id, hub_id} of the feedback recipient " \
                                           "when I may write to them; team sessions only). Every field without content is null, a block without any is null. " \
                                           "Every line carries hub_id. Open to the portal session (member blocks for enrollment hubs; team blocks nil)." } },
      "/my/tasks" => { "post" => { "summary" => "Quick create from « Mes tâches » (QuickTask), in the hub of X-Hub-Id: title, destination project|meeting|reminder, due_on (project and reminder), project_id or schedule_entry_id. A project gets a to-do in its loose to-dos, assigned to me; a meeting gets an agenda point when I organize it, a proposal otherwise; a reminder is mine. 201 with the message the screen says; 422 invalid with messages. Scope projecto." },
                       "get" => { "summary" => "My open tasks, all hubs merged: assigned to-dos and cards, plus « ma journée » " \
                                               "(Up Next, flagged priority), and open personal reminders (reminders [{id, title, due_on, hub_id, completed_at, saved_message_id, notes_excerpt (the start of its details as plain text, or null)}]). Every line carries hub_id." } },
      "/my/tasks/completed" => { "get" => { "summary" => "My last completed tasks (50) and reminders, all hubs merged, most recent first." } },
      "/my/drafts" => { "get" => { "summary" => "My drafts, all hubs merged (MesBrouillons, v1 drafts#index hub by hub), newest first: id, kind (message|document), title, excerpt, hub_id, publish_at, scheduled, updated_at, shared, destination {project_id, project, place} or null, v2 (true when the React screen reopens it: the composer of its kind for an active destination in a project the v2 opens, or the free draft page /drafts/<id> for a draft with no destination; and a body the React editor can round-trip, attached files included), url (that screen, else the v1 editor /open/draft/<id>). Gestures: POST /drafts/{id}/publish, DELETE /drafts/{id}, POST /drafts/{id}/unschedule, with the row's hub in X-Hub-Id." } },
      "/my/tasks/choices" => { "get" => { "summary" => "What quick create and « Déplacer » offer, hub by hub: projects where a to-do can be born (QuickTask#projects), upcoming meetings where I can add or propose a point (organizes says which), and move destinations (TaskMove#destinations: « project:<id> » for the project's loose to-dos, « list:<recording id> » for a list or group)." } },
      "/my/tasks/{id}/move" => { "patch" => { "summary" => "Move one of my to-dos (TaskMove#move_todo!) to a destination offered by /my/tasks/choices, in the hub of X-Hub-Id. 422 move_refused otherwise. Scope projecto." } },
      "/my/tasks/delegated" => { "get" => { "summary" => "Tasks I assigned to others, grouped by person, all hubs merged: open ones (groups) and the 50 most recently completed (completed)." } },
      "/agenda" => { "get" => { "summary" => "Personal agenda, all hubs merged: events between start and end (YYYY-MM-DD, at most 62 days; 366 with period=year, the year view: events only whatever show says, nothing remembered, without the occurrences of series that come back every month or more often, birthdays empty, and annee true in the answer), scope tout|me, pole legend, school holidays and birthdays. Filters of the v1 calendar: show (events|tasks|events_tasks, remembered per person; dated to-dos come back as taches), person_id (a member of my hubs; replaces scope moi), q (title contains), project_ids[] and starred (only projects I can read). Also total (events the filters hide are total minus evenements), upcoming {this_week, next_week, later} (from today, same filters, no cancelled event) invitations and upcoming_invitations (same groups; the meetings accepted from an email, for those who open its mailbox: {id, title, starts_at, ends_at, all_day, location, video_url, organizer, tentative, hub_id, mailbox, personal, url}; empty without the mail scope, for a year and under the filters project_ids and starred) and subscriptions (the iCal feed of each hub under the same filters; the permanent token is only returned to the screen session, an empty list for a Bearer token). Each event carries can_write (true when the bearer writes in the event's project, the same door as Modifier; the week grid is draggable only then), organizers (names), participants (count), people_count (distinct organizers and participants), people (their names, organizers first, without duplicates: the faces of the week tile), in_progress (clock window; never an all-day event), in_progress_meeting (meeting started and not finished, including all-day and before the planned window), ended (marked over before its planned end) and video_url (the meeting's video link, only while it can be joined and only for an event the reader may open; read in the event's notes only with the projecto scope, else from its location alone; null otherwise)." } },
      "/my/bar" => { "get" => { "summary" => "The « My Bar » summary, the personal bar at the bottom of the team screens: date, tasks {today, overdue, week} " \
                                             "(the buckets of « Mes tâches », all hubs merged: today is « Ma journée », overdue, due today or starred), " \
                                             "events (« Mon agenda », scope moi, events only, today and the next 6 days, all hubs merged, same rows as /agenda), " \
                                             "poles (the legend of those events), next_event (today's first event not over, never all-day nor cancelled: " \
                                             "{id, title, starts_at, ends_at, location, video_url, openable, hub_id, state soon|ongoing}, or null) and " \
                                             "hours_today (my hours logged today in the current hub; null without the projecto scope). " \
                                             "The portal session is refused (member_session_only)." } },
      "/agenda/filters" => { "get" => { "summary" => "The choices of the agenda filters: personnes (members of my hubs) and projects (the projects I can read, with hub, pole key, archived, favorite)." } },
      "/my/projects" => { "get" => { "summary" => "Projects list, all hubs merged: view mine (member, default) or all (everything readable, read_only flagged), with pole, pin, last activity and news dot; kind_key and featured per row; `types` (Project::KINDS order, for the directory groups) and `accueil` {qg, featured, active, templates, recent} (the v1 home bands, hub by hub, on the accessible_to rule; recent = up to ten projects I opened, newest first, not pinned, not the HQ nor featured: {id, name, hub_id})." } },
      "/my/projects/new" => { "get" => { "summary" => "The « Nouveau projet » form of the current hub (v1 projects#new): hub {id, name}, several_hubs, types [{value, label}] " \
                                                   "(Project::FORM_KINDS), default_type, types_with_timesheets (kinds born with time tracking ticked), tools " \
                                                   "[{kind, label}] (the picker, all ticked by default), always_tools (kinds always sent, never offered), templates " \
                                                   "[{id, name}] (the hub's active templates). Create with POST /projects or POST /projects/from_template." } },
      "/my/projects/{project_id}/todoset" => { "get" => { "summary" => "The « Tâches » tab of a project, the project taken among all my hubs (404 when I cannot open it): project header " \
                                                                       "(hub_id, read_only, archived, v1 tool roots), then its todoset (null without the tool): loose tasks, lists in v1 order with " \
                                                                       "their groups, open tasks and completed ones (folded). Gestures stay on PATCH /recordings/{id}, POST /todolists/{id}/todos " \
                                                                       "and POST /todosets/{id}/todos, with the project's hub in X-Hub-Id. listes_terminees_affichees " \
                                                                       "is the bearer's remembered « show completed lists » choice. destinations lists the projects the bearer " \
                                                                       "writes in (empty when read-only), the targets of POST /todosets/{id}/move ; groups are created, renamed " \
                                                                       "and reordered by POST /todolists/{id}/todo_groups, PATCH /todo_groups/{id} and PATCH /todolists/{id}/todo_groups/reorder, " \
                                                                       "lists by PATCH /todosets/{id}/todolists/reorder. q filters like the v1 « Filter… » (title AND body, accents ignored; a list whose title matches stays whole, " \
                                                                       "a list with no match disappears; filtre echoes it). subscriber is the bearer's subscription to the tool (POST/DELETE /recordings/{id}/subscription); personnes " \
                                                                       "and targets (people to assign, lists and groups to move to) feed POST /todosets/{id}/todos/bulk, both empty when read-only.",
                                                          "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true,
                                                                              "schema" => { "type" => "integer" } },
                                                                            { "name" => "q", "in" => "query", "required" => false, "schema" => { "type" => "string" },
                                                                              "description" => "The v1 « Filter… »: keeps the tasks whose title or body contains the text (accents ignored)." } ] },
                                                          "patch" => { "summary" => "Remember, for the bearer, whether this project's Tasks tool shows its completed lists (v1 #792, the key todoset:<id>:completed_lists is fixed server side, the project being taken like GET). Body {shown_finished_lists: boolean}; answers {project_todoset: {id, shown_finished_lists}}. 404 when the project cannot be opened (a closed session included), 422 invalid_value, 403 impersonation_refused during an impersonation. A display choice: a reader may make it. Scope projecto.",
                                                                       "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true,
                                                                                           "schema" => { "type" => "integer" } } ] } },
      "/my/hub_tasks/todolists" => { "post" => {
        "summary" => "A new list of the current hub's « Tâches » section, or a mini-project: a list with an objective, someone responsible and an end (its steps are its groups, its discussion its comments). " \
                     "Body {title, mini_project (boolean), objective (one sentence, 200 characters), responsible_id (an active member), ends_on (YYYY-MM-DD), group_ids}. " \
                     "group_ids keeps it to the members of these groups, its creator and the person responsible; empty or absent, every active member. 201 with {project_todolist} as GET /my/hub_tasks/todolists/{id}. " \
                     "422 title_required, unknown_person, invalid_date, unknown_group, would_lock_you_out; 403 hub_tasks_forbidden. Scope projecto." } },
      "/my/hub_tasks/todolists/{id}" => { "patch" => {
        "summary" => "Change what makes a list of the section a mini-project, or who it is kept to: mini_project, objective, responsible_id, ends_on, group_ids, each only when present (null or empty clears). " \
                     "Title and description go through PATCH /todolists/{id}. Whoever loses access is no longer assigned, subscribed nor notified under the list. Answers {project_todolist}. " \
                     "404 for a list the bearer cannot see, same 422 codes as POST /my/hub_tasks/todolists. Scope projecto.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ] } },
      "/my/hub_tasks/todolists/{id}/files" => { "post" => {
        "summary" => "Attach files to a list of the section. Body {signed_ids: [...]} from POST /direct_uploads (30 files at most on a list). 201 with {project_todolist}, its files [{id, name, size, type, added_at, url}]. " \
                     "422 files_required, too_many_files, invalid_signed_id, upload_incomplete. Scope projecto.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ] } },
      "/my/hub_tasks/todolists/{id}/files/{file_id}" => { "delete" => {
        "summary" => "Remove a file from a list of the section, for good. Answers {project_todolist}. Scope projecto.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "file_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ] } },
      "/my/hub_tasks/academy_activities" => { "get" => {
        "summary" => "The Academy activities of the current hub as cards of its « Tâches » section: each activity has ONE list of tasks, shown on its own page and here. " \
                     "Only the sessions the bearer can open, tasks tool on, not cancelled, to come or under way (by first day), then those finished for less than 60 days that still have open tasks. " \
                     "date, academy_activities [{id (the ParticipantList recording, as in /my/academy/sessions/{id}/tasks), project_id, name, from, until, open, done, overdue (counts), " \
                     "dated (one open task at least has a due date), mine (one is assigned to the bearer), preview [{id, title, due_on}] (the two next), people [{id, name}]}]. " \
                     "403 hub_tasks_forbidden for someone who is not an active member. Scope projecto." } },
      "/my/marketplace" => { "get" => { "summary" => "The members' marketplace screen, every hub the bearer is an ASBL member of merged, as My Semisto shows it: " \
                                                     "published listings (unvalidated ones included, flagged validated=false; archived and withdrawn ones never), " \
                                                     "newest first, with v1's price, stock and place labels and a photo; « Proposé par Semisto » outlets on sale " \
                                                     "(outlets) unless a kind filter is set; moderation { to_reread } only for a moderator of one of these hubs. " \
                                                     "With filter=semisto, semos {wallet {status, balance_cents, spendable_cents} or null, vouchers [the bearer's last 30 vouchers, " \
                                                     "as /my/semos/outlets/{id} lists them]}; semos is null otherwise. " \
                                                     "kind (product|service|rental), filter=semisto (outlets only) or filter=mine (the bearer's own listings in every status, " \
                                                     "with status; no outlets) and q (every word, accents ignored). pay (semos|donation) keeps the listings payable that way " \
                                                     "(donation also hides the outlets, which sell in Semos only) and validated=1 (or true) keeps the validated ones, as v1's " \
                                                     "« Mode de paiement » and « Validées seulement »; both are echoed in filtres. " \
                                                     "Requires the projecto scope. Every hub the bearer is an ASBL member of is merged; X-Hub-Id does not narrow it. " \
                                                     "At most 200 listings (truncated: true when more exist). 403 not_a_member without an ASBL membership.",
                                        "parameters" => [ { "name" => "kind", "in" => "query", "required" => false, "schema" => { "type" => "string", "enum" => MarketplaceListing::KINDS } },
                                                          { "name" => "filter", "in" => "query", "required" => false, "schema" => { "type" => "string", "enum" => %w[semisto mine] } },
                                                          { "name" => "q", "in" => "query", "required" => false, "schema" => { "type" => "string" } },
                                                          { "name" => "pay", "in" => "query", "required" => false, "schema" => { "type" => "string", "enum" => MarketplaceOrder::PAYMENT_KINDS } },
                                                          { "name" => "validated", "in" => "query", "required" => false, "schema" => { "type" => "string", "enum" => %w[1 true] } } ] } },
      "/my/marketplace/listings/{id}" => {
        "get" => { "summary" => "A marketplace listing's page, as My Semisto shows it: kind and its label, status (published|archived|withdrawn), validated, title, " \
                                "price { semos, donation } and the location and stock labels from v1, description_html, photos [{id, url}] (1200 px), author " \
                                "{id, name, initials, avatar_url, directory_url}, mine, withdrawal_reason (when withdrawn), reward (the author's, once validated), " \
                                "moderator (the bearer moderates its hub), can_edit (its author or an admin of its hub), can_request, hub (only when the bearer is a member of several hubs). " \
                                "Readable in every hub the bearer is an ASBL member of; an archived listing only by its author, a withdrawn one by its author " \
                                "or a moderator of its hub; 404 otherwise. Requires the projecto scope. 403 not_a_member without an ASBL membership.",
                   "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ] },
        "patch" => { "summary" => "Correct a listing (its author, or an admin of its hub for a listing they can read; 404 otherwise): kind, title, description (HTML), price_semos and donation_euros " \
                                  "(« 0,5 », « 20 »), unit, stock, unlimited, location_kind (pickup|online), location, forest_garden_pledge (required again when the " \
                                  "title or the kind changes, which also sends it back to review; neither applies to an admin correcting someone else's listing), photos [signed_id from POST /direct_uploads, images only, " \
                                  "read from their bytes], remove_photo_ids []. 200 {id, message}; 422 invalid {message, fields}. A gesture of the screen: " \
                                  "403 screen_only for a Bearer token, 403 impersonation_refused while impersonating.",
                     "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ] }
      },
      "/my/marketplace/listings/{id}/edit" => { "get" => {
        "summary" => "What the edit form needs, for the author or an admin of the hub (404 otherwise): hubs, kinds, photo limits and listing (its current values and photos, mine, author_name).",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ] } },
      "/my/marketplace/listings/new" => { "get" => {
        "summary" => "What the « Publier une annonce » form needs: hubs the bearer can publish in, default_hub_id (the hub of the Semos wallet first), " \
                     "kinds, max_photos, max_photo_bytes, photo_types." } },
      "/my/marketplace/listings" => { "post" => {
        "summary" => "Publish a listing, online at once and awaiting review (as v1): hub_id (one of the bearer's hubs, the default otherwise) and the " \
                     "fields of PATCH /my/marketplace/listings/{id}. 201 {id, message}; 422 invalid {message, fields}. A gesture of the screen: 403 " \
                     "screen_only for a Bearer token, 403 impersonation_refused while impersonating." } },
      "/my/marketplace/listings/{id}/archive" => { "patch" => {
        "summary" => "Take one's own listing off the marketplace (the author only); it stays readable by the author. Same guards as PATCH.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ] } },
      "/my/marketplace/listings/{id}/republish" => { "patch" => {
        "summary" => "Put one's own archived or withdrawn listing back online (the author only), without its badge after a withdrawal. Same guards as PATCH.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ] } },
      "/my/marketplace/exchanges" => { "get" => {
        "summary" => "« Mes échanges », as the v1 screen: incoming (I am the seller) and outgoing (I am the buyer), newest first. Each row: " \
                     "id, role, listing {id, title}, quantity (null for a rental), period (a rental's days), other {id, name}, price, status " \
                     "(requested|accepted|refused|received|cancelled), status_label, created_on. Members of the association only (403 not_a_member). Scope projecto." } },
      "/my/marketplace/exchanges/{id}" => { "get" => {
        "summary" => "One exchange, for its buyer or seller only (404 otherwise): the row, heading, next_step (what happens now, said to the " \
                     "one looking), message and seller_note {label, text}, payment_pending (with paid=1, back from Stripe), and gestures: " \
                     "answer {note_label} (the seller, while requested), receive {label, confirm} (the buyer, accepted, in Semos), pay {hint} " \
                     "(the buyer, accepted, as a donation), cancel (either, while open). Scope projecto.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "paid", "in" => "query", "schema" => { "type" => "string" } } ] } },
      "/my/marketplace/listings/{listing_id}/exchanges" => { "post" => {
        "summary" => "« Je prends »: ask for a published listing of one of my hubs, not mine. quantity (1 to the stock, max 99) or, for a " \
                     "rental, starts_on and ends_on (ISO dates, not in the past, free of accepted rentals); payment_kind (semos|donation, " \
                     "among those the listing offers); message (optional). The seller is told by email. 201 {id, message}; 422 order_refused " \
                     "{message}; 404 not_found. A gesture of the screen only (403 screen_only for a Bearer token), refused while impersonating. Scope projecto.",
        "parameters" => [ { "name" => "listing_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ] } },
      "/my/marketplace/exchanges/{id}/accept" => { "patch" => {
        "summary" => "The seller accepts a requested exchange, with an optional seller_note; the stock is reserved (a rental's dates are " \
                     "checked again). The buyer is told by email. Answers the exchange as GET does, plus flash (the v1 sentence). 422 order_refused, 404 for anyone else. Same guards as POST.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ] } },
      "/my/marketplace/exchanges/{id}/refuse" => { "patch" => {
        "summary" => "The seller refused a requested exchange, with an optional seller_note. The buyer is told by email. Same guards and answers as accept.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ] } },
      "/my/marketplace/exchanges/{id}/cancel" => { "patch" => {
        "summary" => "The buyer or the seller cancels an open exchange; a reserved stock comes back. Refused once the donation is paid. " \
                     "The other one is told by email. Same guards and answers as accept.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ] } },
      "/my/marketplace/exchanges/{id}/receive" => { "patch" => {
        "summary" => "« Reçu », in Semos (the buyer, accepted): the transfer to the seller leaves now and for good, the seller is told by " \
                     "email once it is committed. Requires an Idempotency-Key header (16 to 100 letters, digits, - or _), one per screen: " \
                     "a replay answers 200 with the first result and writes nothing; 422 idempotency_key_required without one; 409 " \
                     "idempotency_key_reused for a key served to another exchange. 422 order_refused {message} (not accepted, below the " \
                     "floor, a frozen wallet). Same guards as POST.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ] } },
      "/my/marketplace/exchanges/{id}/pay" => { "post" => {
        "summary" => "« Reçu », as a donation (the buyer, accepted): opens a Stripe Checkout session for the donation to Semisto, as v1 " \
                     "does (same return page and webhook). method: bancontact (default) or card. 200 {id, checkout_url}; 503 " \
                     "payment_unavailable; 422 order_refused. Same guards as POST.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "method", "in" => "query", "schema" => { "type" => "string", "enum" => %w[bancontact card] } } ] } },
      "/my/projects/{project_id}/messages" => { "get" => {
        "summary" => "The message board tab of a project, resolved in the project's own hub (one of mine; 404 otherwise, " \
                     "and for anything not openable there, like a closed Academy session): projet {id, name, hub_id, archived, " \
                     "writable (false when read only)}, tools {tasks, documents} (root recording ids or null), tables " \
                     "[{id, title}] (every visible board), table {id, title} (the one shown, or null), drafts (my own " \
                     "drafts bound for it: id, title, publish_at, excerpt), categories [{id, label}], messages (pinned first, " \
                     "then newest) with category, author, created_at, excerpt, comments (count), pinned, read.",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "board", "in" => "query", "required" => false, "schema" => { "type" => "integer" },
                            "description" => "One of tableaux[].id (default: the first); any other id gives 404." },
                          { "name" => "q", "in" => "query", "required" => false, "schema" => { "type" => "string" },
                            "description" => "The v1 « Filter… »: keeps the messages whose title or body contains the text (accents ignored), pinned ones included." },
                          { "name" => "sort", "in" => "query", "required" => false, "schema" => { "type" => "string", "enum" => MessageBoardSort::SORTS, "default" => "newest" },
                            "description" => "Order of the unpinned messages: newest post, latest comment (the most recently discussed thread first) or alpha (A-Z, accents ignored); any other value is newest." } ]
      },
        "post" => {
          "summary" => "Write on a project's message board, resolved like the board tab. commit_action publish (default) posts the " \
                       "message through Message.post! (category, « who is notified », news of the month) and answers 201 {message: {id}}; " \
                       "draft saves MY draft bound for the board (category and notify choice kept) and answers 201 {draft: {id, publish_at}}; " \
                       "schedule does the same with publish_at (the hub's local time). 403 read_only_project when I cannot write, " \
                       "403 category_reserved for « Nouvelles du mois » unless hub admin, 404 for an unknown board_id, 422 title_required " \
                       "(publish), body_required (draft, schedule), publish_at_required and publish_at_past (schedule). With draft_id, the gesture " \
                       "applies to MY draft of that board instead (v1 drafts#update): draft and schedule save it (200 {draft}), publish saves " \
                       "then publishes it through Draft#publish! (201 {message: {id}}; 422 destination_gone when the project closed to me); " \
                       "another user's draft, another kind, another board or a body the React editor cannot round-trip gives 404. " \
                       "Title, body and publish_at must be strings (422 invalid with field otherwise).",
          "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
          "requestBody" => { "required" => true, "content" => { "application/json" => { "schema" => {
            "type" => "object",
            "properties" => {
              "board_id" => { "type" => "integer", "description" => "One of the visible boards (default: the first)." },
              "draft_id" => { "type" => "integer", "description" => "Reopen my draft bound for this board." },
              "title" => { "type" => "string" },
              "body" => { "type" => "string", "description" => "HTML, sanitized when rendered." },
              "category_id" => { "type" => "integer", "nullable" => true },
              "notify" => { "type" => "string", "enum" => Draft::NOTIFY_MODES, "default" => "subscribers" },
              "notify_user_ids" => { "type" => "array", "items" => { "type" => "integer" } },
              "commit_action" => { "type" => "string", "enum" => %w[publish draft schedule], "default" => "publish" },
              "publish_at" => { "type" => "string", "description" => "schedule only: date and time, in the hub's time zone." },
              "voice_note" => { "type" => "string", "description" => "The body's voice note (v1 shared/_voice_recorder): the signed_id of an audio file from POST /direct_uploads, 25 MB at most (422 voice_note_too_large, invalid_voice_note, invalid_signed_id, upload_incomplete, with field voice_note). Publish only: with draft or schedule, 422 voice_note_publish_only (a draft keeps title and body, as v1)." }
            }
          } } } }
        } },
      "/my/projects/{project_id}/messages/new" => { "get" => {
        "summary" => "The « Nouveau message » composer of a project's message board, resolved like the board tab: project {id, name, " \
                     "hub_id}, board {id, title}, categories [{id, label, news}] (as v1 offers them: « Nouvelles du mois » only to a hub admin), " \
                     "subscribers [{id, name}] (who notify=subscribers will warn, without me), people [{id, name}] (who can be picked one by one). " \
                     "403 read_only_project when I cannot write; 404 for an unknown board_id. With draft_id, draft (my draft bound for this " \
                     "board, as GET /drafts shapes it, plus time_zone: the hub's IANA zone for publish_at) to reopen it; 404 for any other draft, " \
                     "and for a draft whose body the React editor cannot round-trip (attachments, hr, tables...).",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "board_id", "in" => "query", "required" => false, "schema" => { "type" => "integer" } },
                          { "name" => "draft_id", "in" => "query", "required" => false, "schema" => { "type" => "integer" } } ]
      } },
      "/my/projects/{project_id}/messages/{id}/pin" => {
        "post" => { "summary" => "Pin a message on top of its board (v1 messages#pin); 204. At most ten per board: 422 pin_cap. " \
                                 "403 read_only_project when I cannot write.",
                    "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                                      { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ] },
        "delete" => { "summary" => "Unpin a message; 204.",
                      "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                                        { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ] }
      },
      "/my/projects/{project_id}/messages/{id}" => { "get" => {
        "summary" => "One message of a project's message board (the v1 message page), resolved like the board tab (404 when the " \
                     "project cannot be opened, or when the message is trashed or outside its visible boards): projet {id, name, " \
                     "hub_id, archived, writable}, table {id, title, leading}, message {id, title, status, category, author, " \
                     "created_at, body_html (rendered by ActionText, sanitized), pinned, voice_note ({url, type, size} or null)}, comments [{id, author, " \
                     "created_at, body_html, nature, voice_note ({url, type, size} or null), boosts [{id, content, author, mine}], can_boost, can_edit, can_trash, bookmarked, notified [names], " \
                     "source_html (sanitized source with attached files, or null: only when I may edit it and every attachment is a file)}], " \
                     "boosts [{id, content, author, mine (my own, removable)}], subscribers [{id, name}], subscriber (the bearer), references [{id, title, kind, project}] (where this record is linked, only from projects the bearer can open), " \
                     "lecteurs {seen [{id, name, first_seen_at}], not_seen [{id, name}]} (who read the message, author and Nova excluded, as the v1 \"Vu par\"), " \
                     "edit (null unless I may edit it: author or hub admin, in a project I can write; else {body_editable (false only when " \
                     "the body carries an element the editor cannot keep, which stays as is), body_source_html (sanitized, attached files kept as " \
                     "<action-text-attachment sgid filename ...>, or null), categories " \
                     "[{id, label, news}]}). Gestures stay on POST /recordings/{id}/comments, /read, /subscription, /archive, /restore and " \
                     "DELETE /recordings/{id} (trash), with the project's hub in X-Hub-Id.",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      },
        "patch" => {
          "summary" => "Edit a message (v1 messages#update, Message#revise!): only the keys sent change. Author or hub admin only " \
                       "(403 not_editable); 403 read_only_project, 403 category_reserved, 422 title_required for an empty title, " \
                       "422 body_not_editable when body is sent for a message whose body carries an element the editor cannot keep, such as an attachment or an image it would drop (a raw video, embedded frame or foldable block is NOT one: the editor keeps it as an opaque `bloc-garde` token in the source HTML and the server restores the stored block. A raw such tag is kept only when it is, byte for byte once parsed as HTML5, a block the stored body already carries, and a block is kept at most as many times as the stored body holds it, whether sent raw or as a token; any other raw such tag is dropped. A bearer-token client that reads the raw body and sends it back with a corrected typo therefore loses nothing) (edit.body_editable false). " \
                       "The body keeps its attached files (<action-text-attachment sgid>), takes new ones (<action-text-attachment " \
                       "signed-id> from POST /direct_uploads; 422 invalid_signed_id / upload_incomplete if not the bearer's in this hub) " \
                       "and drops the ones it no longer carries. " \
                       "Answers the message page, as GET.",
          "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                            { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
          "requestBody" => { "required" => true, "content" => { "application/json" => { "schema" => {
            "type" => "object",
            "properties" => { "title" => { "type" => "string" }, "body" => { "type" => "string" },
                              "category_id" => { "type" => "integer", "nullable" => true },
                              "voice_note" => { "type" => "string", "description" => "The body's voice note (v1 shared/_voice_recorder): the signed_id of an audio file from POST /direct_uploads, 25 MB at most (422 voice_note_too_large, invalid_voice_note, invalid_signed_id, upload_incomplete, with field voice_note). Publish only: with draft or schedule, 422 voice_note_publish_only (a draft keeps title and body, as v1)." },
                              "remove_voice_note" => { "type" => "boolean", "description" => "Remove the voice note; a new voice_note in the same call wins." } }
          } } } }
        } },
      "/my/projects/{project_id}/todolists/{id}" => { "get" => {
        "summary" => "One to-do list of a project (the v1 list page), resolved like the Tasks tab (404 when the project cannot be opened, " \
                     "when the list is trashed, is the loose-to-dos system list, or lives outside the project's To-dos tool). Requires " \
                     "projecto, checked in the project's hub. date, project {id, name, hub_id, archived, read_only, writable}, todoset {id, title}, " \
                     "list (the list shape of GET /my/projects/{project_id}/todoset, plus status, author, created_at and description_html " \
                     "rendered by ActionText, sanitized), fraction {done, total}, comments, boosts, subscribers, subscriber, " \
                     "edit {description_editable, description_source_html} or null when read-only. Gestures stay on PATCH /todolists/{id}, " \
                     "POST /todolists/{id}/todos, PATCH /recordings/{id} and the recordings spine, with the project's hub in X-Hub-Id.",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/projects/{project_id}/hill_chart" => { "get" => {
        "summary" => "The Hill Chart of a project's To-dos tool (v1 hill_charts), resolved like the Tasks tab (404 when the project cannot be opened " \
                     "or has no To-dos tool). Requires projecto. date, project {id, name, hub_id, archived, read_only}, todoset {id, title}, " \
                     "lists [{id, title, tracked, position 0..100, color}] (ordinary active lists, tracked or not), snapshots (newest first) " \
                     "[{id, created_at, author, note_html, comments, points [{list_id, title, color, position}]}], subscribers (notified by default), " \
                     "people (who can be picked to be notified).",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/projects/{project_id}/hill_chart/snapshots/{id}" => { "get" => {
        "summary" => "The discussion page of one Hill Chart snapshot (v1 hill_chart_snapshots#show), resolved like the Tasks tab (404 when the " \
                     "project cannot be opened, has no To-dos tool, or the snapshot is not under it). Requires projecto. " \
                     "projet {id, name, hub_id, archived, writable}, todoset {id, title}, snapshot {id, created_at, author, note_html, " \
                     "comments, points [{list_id, title, color, position}]}, comments, boosts, subscribers, subscriber. " \
                     "Comments and subscriptions stay on /recordings/{id}/…, with the project's hub in X-Hub-Id.",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/projects/{project_id}/hill_chart/updates" => { "post" => {
        "summary" => "« Save this update » (v1 hill_charts#create, HillChartSnapshot.record!): positions { \"<list_id>\": 0..100 } for the tracked lists, " \
                     "note (HTML), notify (subscribers by default, selected, none) and notify_user_ids. Answers the hill chart, as GET. " \
                     "403 read_only_project, 403 impersonation_refused.",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
        "requestBody" => { "required" => true, "content" => { "application/json" => { "schema" => {
          "type" => "object",
          "properties" => { "positions" => { "type" => "object" }, "note" => { "type" => "string" },
                            "notify" => { "type" => "string", "enum" => %w[subscribers selected none] },
                            "notify_user_ids" => { "type" => "array", "items" => { "type" => "integer" } } }
        } } } }
      } },
      "/my/projects/{project_id}/hill_chart/lists/{id}/tracking" => {
        "post" => { "summary" => "Track a list on the hill (v1 todolists#track_on_hill). Answers the hill chart. 403 read_only_project, 403 impersonation_refused.",
                    "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } }, { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ] },
        "delete" => { "summary" => "Stop tracking a list on the hill (v1 todolists#untrack_on_hill). Answers the hill chart.",
                      "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } }, { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ] }
      },
      "/my/projects/{project_id}/todolist_templates" => { "get" => {
        "summary" => "The to-do list templates of the project's hub (v1 todolist_template_copies#new): projet {id, name, hub_id}, todoset {id, title}, todolist_templates [{id, name, tasks, items [{title, offset}] (first five)}], " \
                     "can_manage (hub admin: may create templates in the hub settings), read_only.",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/projects/{project_id}/template_copies" => { "post" => {
        "summary" => "Use a template (v1 todolist_template_copies#create, TodolistTemplate#instantiate!): template_id and anchor (YYYY-MM-DD, today when unreadable) " \
                     "drop a list with its tasks into the project's To-dos tool. Answers liste {id, title, tasks}. 403 read_only_project, 403 impersonation_refused, 404.",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
        "requestBody" => { "required" => true, "content" => { "application/json" => { "schema" => {
          "type" => "object", "required" => %w[template_id],
          "properties" => { "template_id" => { "type" => "integer" }, "anchor" => { "type" => "string" } }
        } } } }
      } },
      "/my/projects/{project_id}/card_tables/{id}" => { "get" => {
        "summary" => "The card table of a project (the v1 card table page), resolved like the Tasks tab (404 when the project cannot be " \
                     "opened, or the table is not the root of the project's card table tool). Requires projecto, checked in the project's hub. " \
                     "projet {id, name, hub_id, archived, read_only, writable}, table {id, title}, columns [{id, kind, name, title, color, " \
                     "on_hold_enabled, renamable, removable, holdable, collapsible, collapsed (mine), watchers, watched, cards [{id, title, " \
                     "due_on, on_hold, completed_at, subtasks {total, done} or null, assignees}]}], archived (count), archived_columns [{id, name, color, archived_at, cards (count)}] (reopen with POST /recordings/{id}/restore), colors, people (empty " \
                     "when read only). Gestures stay on POST /card_tables/{id}/columns, PATCH /card_columns/{id}, POST /card_columns/{id}/cards, " \
                     "PATCH /recordings/{id}/column and the spine, with the project's hub in X-Hub-Id.",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/projects/{project_id}/card_columns/{id}" => { "get" => {
        "summary" => "One column of the card table (the v1 column page, used by Not now and Done), with its cards (each with auteur and finished_on, the completion day, " \
                     "falling back on the last update when completed_at is null), and the thread (comments, boosts, subscribers, subscriber). Same resolution and errors as the card table.",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/projects/{project_id}/card_columns/{id}/collapse" => { "post" => {
        "summary" => "Collapse or expand MY view of a work column (a personal screen state). 403 read_only_project or column_locked.",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/projects/{project_id}/cards/{id}" => { "get" => {
        "summary" => "One card (the v1 card page): carte {id, title, due_on, on_hold, done, completed_at, author, assignees, content_html " \
                     "(rendered by ActionText, sanitized), content_editable (false only when the notes carry an element the editor cannot keep), content_source_html " \
                     "(attached files kept as <action-text-attachment sgid filename ...>)}, column, destinations (columns and On hold " \
                     "zones to move to), position, subtasks, events (dated moves), the thread, people (empty when read only). " \
                     "Gestures stay on PATCH /cards/{id} (content keeps, takes via <action-text-attachment signed-id> and drops attached files; 422 invalid_signed_id / upload_incomplete), PATCH /recordings/{id}/column, /recordings/{id}/subtasks, PATCH /todos/{id}, " \
                     "/comments, /subscription and DELETE /recordings/{id}.",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/projects/{project_id}/todos/{id}" => { "get" => {
        "summary" => "One to-do of a project (the v1 to-do page), resolved like the Tasks tab (404 when the project cannot be " \
                     "opened, or when the to-do is trashed, under a trashed list or parent, or outside the project's visible To-dos " \
                     "tool: card subtasks and retrospective actions included). Requires projecto, checked in the project's hub. " \
                     "project {id, name, hub_id, archived, writable}, todoset {id, title}, list {id, title} or null (loose to-dos), " \
                     "group and parent_todo ({id, title} or null), todo {id, title, status, completed, completed_at, completer, creator, " \
                     "created_at, due_on, notes_html (rendered by ActionText, sanitized), notes_editable (false only when the notes hold " \
                     "an element the editor cannot keep), notes_source_html (the source with attached files described, for the editor; null " \
                     "unless I can write and the notes are editable), assignees, completion_watchers, recurrence {role, label, series, instances} or null, " \
                     "repeat {rule, until, options [{value, label}]} or null (the « Repeat » field: only to a writer, on a to-do with a due date that is not an occurrence), " \
                     "up_next {on} or null (« Tâche priority »: offered to a writer on a to-do neither completed nor a series; on says whether it is in the bearer's list; POST|DELETE /recordings/{id}/up_next), " \
                     "nest_hosts [{id, title}] (« Ranger sous une tâche »: the sibling to-dos that can host this one, empty for a series, an occurrence, a to-do with subtasks, a subtask or a reader; POST /todos/{id}/nest {host_id})}, subtasks " \
                     "[{id, title, completed, due_on, assignees}], comments [{id, author, created_at, body_html, voice_note ({url, type, size} or null)}], " \
                     "boosts [{id, content, author, mine}], subscribers, subscribed (the bearer), references [{id, title, kind, project}] (where this record is linked, only from projects the bearer can open), people (who can be assigned; empty when read only). Gestures stay on " \
                     "PATCH /todos/{id} (notes keep their attached files; a screen session writing notes the editor cannot keep gets 422 notes_not_editable; recurrence and recurrence_until set the rule), /recordings/{id}/subtasks, /comments, /subscription, /move, /copy and DELETE /recordings/{id}, " \
                     "with the project's hub in X-Hub-Id.",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/projects/{project_id}/retrospectives" => { "get" => {
        "summary" => "The « Rétrospective » tool of a project (v1 retrospective_boards#show and the « Nouvelle rétrospective » form), " \
                     "resolved like the Tasks tab (404 when the project cannot be opened or has no visible retrospective board). " \
                     "Requires projecto, checked in the project's hub. board_id picks one of the visible boards (the first one " \
                     "otherwise; an unknown id is 404). project {id, name, hub_id, writable}, board {id, title}, boards [{id, title}], " \
                     "retrospectives newest first [{id, title, kind, kind_label, held_on, held_on_label, facilitator {id, name} or null, " \
                     "notes_count, actions_count, creator, created_at}], kinds [{value, label, default_title}], default_held_on, " \
                     "members (who can facilitate; empty when read only). Create with POST /recordings (type Retrospective, " \
                     "parent_id = board id).",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "board_id", "in" => "query", "required" => false, "schema" => { "type" => "integer" } } ]
      } },
      "/my/projects/{project_id}/retrospectives/{id}" => { "get" => {
        "summary" => "One retrospective of the board (v1 retrospectives#show), resolved like GET /my/projects/{project_id}/retrospectives " \
                     "(404 when the retro is trashed or lives on another board); reading it counts as a visit. retrospective " \
                     "{id, title, kind, kind_label, held_on, held_on_label, facilitator, steps (observations only for a follow-up), " \
                     "project_sheet {row: {planned, actual}}, client_rating, client_liked, client_wished, key_moments, tensions, " \
                     "aar {axis: {planned, happened, why, lesson}}, checklist {item: bool}, follow_up_on, follow_up_observations, " \
                     "notes [{id, kind, text, author, mine, votes_count, voted}], votes_left, votes_per_person, max_actions, " \
                     "actions [{id, title, completed, assignees, due_on, due_on_label}], actions_list {id, title} or null}, members. " \
                     "Fields, notes, votes and actions are written through POST /recordings and PATCH /recordings/{id}.",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "board_id", "in" => "query", "required" => false, "schema" => { "type" => "integer" } } ]
      } },
      "/my/projects/{project_id}/todos/{id}/destinations" => { "get" => {
        "summary" => "Where the to-do can be moved or copied, resolved like GET /my/projects/{project_id}/todos/{id}: every project " \
                     "of its hub the bearer can write to that has a To-dos tool, with its active lists and their groups (the system " \
                     "list of loose to-dos is never offered). destinations {move, copy}: [{project {id, name}, entries [{id, label}]}]; " \
                     "move leaves the to-do's current container out, copy offers it. Pass an entry id as destination_parent_id to " \
                     "PATCH /recordings/{id}/move or POST /recordings/{id}/copy.",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/projects/{project_id}/documents" => { "post" => {
        "summary" => "Write a document in a project's « Docs & fichiers » vault, resolved like the other project tabs. vault_id is " \
                     "one of the project's folders under a visible vault (default: the first vault's root; any other id gives 404). " \
                     "commit_action publish (default) posts it through Document.post! (« who is notified ») and answers 201 " \
                     "{document: {id}}; draft saves MY draft bound for the folder and answers 201 {draft: {id, publish_at}}; schedule " \
                     "does the same with publish_at (the hub's local time, in the future). 403 read_only_project; 422 title_required " \
                     "(publish), body_required (draft, schedule), publish_at_required and publish_at_past (schedule). With draft_id, the gesture " \
                     "applies to MY draft of that folder (draft and schedule save it, 200; publish saves then publishes it through " \
                     "Draft#publish!, 201 {document: {id}}; 422 destination_gone); any other draft gives 404. Title, body and " \
                     "publish_at must be strings (422 invalid with field otherwise).",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
        "requestBody" => { "required" => true, "content" => { "application/json" => { "schema" => {
          "type" => "object",
          "properties" => {
            "vault_id" => { "type" => "integer" },
            "draft_id" => { "type" => "integer", "description" => "Reopen my draft bound for this folder." },
            "title" => { "type" => "string" },
            "body" => { "type" => "string", "description" => "HTML, sanitized when rendered." },
            "notify" => { "type" => "string", "enum" => Draft::NOTIFY_MODES, "default" => "subscribers" },
            "notify_user_ids" => { "type" => "array", "items" => { "type" => "integer" } },
            "commit_action" => { "type" => "string", "enum" => %w[publish draft schedule], "default" => "publish" },
            "publish_at" => { "type" => "string", "description" => "schedule only: date and time, in the hub's time zone." },
            "voice_note" => { "type" => "string", "description" => "The body's voice note (v1 shared/_voice_recorder): the signed_id of an audio file from POST /direct_uploads, 25 MB at most (422 voice_note_too_large, invalid_voice_note, invalid_signed_id, upload_incomplete, with field voice_note). Publish only: with draft or schedule, 422 voice_note_publish_only (a draft keeps title and body, as v1)." }
          }
        } } } }
      } },
      "/my/projects/{project_id}/documents/new" => { "get" => {
        "summary" => "The « Nouveau document » composer: project {id, name, hub_id}, vault {id, title} (the folder it will be " \
                     "posted in), subscribers [{id, name}] (who notify=subscribers will warn, without me), people [{id, name}] (who can be " \
                     "picked one by one). 403 read_only_project when I cannot write; 404 for a folder outside the project's visible vaults. " \
                     "With draft_id, draft (my draft bound for this folder, as GET /drafts shapes it, plus time_zone: the hub's IANA zone) to " \
                     "reopen it; 404 for any other draft, and for a body the React editor cannot round-trip (attachments, hr, tables...).",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "vault_id", "in" => "query", "required" => false, "schema" => { "type" => "integer" } },
                          { "name" => "draft_id", "in" => "query", "required" => false, "schema" => { "type" => "integer" } } ]
      } },
      "/my/projects/{project_id}/documents/{id}" => {
        "get" => {
          "summary" => "One document of a project's vault (the v1 document page), resolved like the other project tabs (404 when " \
                       "the project cannot be opened, or when the document is trashed or outside the project's visible vaults): projet " \
                       "{id, name, hub_id, archived, writable}, folder {id, title} (its folder), document {id, title, status, author, " \
                       "created_at, body_html (rendered by ActionText, sanitized), voice_note ({url, type, size} or null)}, versions [{id, author, created_at, " \
                       "body_html}] (newest first), comments, boosts, subscribers, subscriber, references [{id, title, kind, project}] (where this record is linked, only from projects the bearer can open), edit (null unless I can " \
                       "write in the project; else {body_editable (false only when the body carries an element the editor cannot keep), body_source_html (attached files kept " \
                       "as <action-text-attachment sgid ...>)}). " \
                       "Gestures stay on POST /recordings/{id}/comments, /read, /subscription, /archive, /restore and DELETE " \
                       "/recordings/{id}, with the project's hub in X-Hub-Id.",
          "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } }, { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        },
        "patch" => {
          "summary" => "Edit a document (v1 documents#update, Document#revise!: the previous version is kept). 403 " \
                       "read_only_project, 422 title_required for an empty title, 422 body_not_editable when body is sent for a document " \
                       "whose body carries an element the editor cannot keep. The body keeps its attached files (<action-text-attachment sgid>), " \
                       "takes new ones (<action-text-attachment signed-id> from POST /direct_uploads; 422 invalid_signed_id / " \
                       "upload_incomplete if not the bearer's in this hub) and drops the ones it no longer carries. " \
                       "Answers the document page, as GET.",
          "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } }, { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
          "requestBody" => { "required" => true, "content" => { "application/json" => { "schema" => {
            "type" => "object",
            "properties" => { "title" => { "type" => "string" }, "body" => { "type" => "string" },
                              "voice_note" => { "type" => "string", "description" => "The body's voice note (v1 shared/_voice_recorder): the signed_id of an audio file from POST /direct_uploads, 25 MB at most (422 voice_note_too_large, invalid_voice_note, invalid_signed_id, upload_incomplete, with field voice_note). Publish only: with draft or schedule, 422 voice_note_publish_only (a draft keeps title and body, as v1)." },
                              "remove_voice_note" => { "type" => "boolean", "description" => "Remove the voice note; a new voice_note in the same call wins." } }
          } } } }
        }
      },
      "/my/projects/{project_id}/uploads" => { "post" => {
        "summary" => "Add files to a folder of a project's « Docs & fichiers » vault (v1 uploads#create), resolved like the other " \
                     "project tabs. Reserve and PUT each file with POST /direct_uploads in the project's hub first, then pass the " \
                     "signed_ids here (at most 50). vault_id is one of the project's folders under a visible vault (default: the " \
                     "first vault's root; any other id gives 404). Each file lands on its own: 201 {uploads [{id, title}], failures " \
                     "[{signed_id, code}]} when at least one landed; 422 no_file_added, with the same uploads and failures, when none did. 403 read_only_project; 422 " \
                     "files_required, too_many_files.",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
        "requestBody" => { "required" => true, "content" => { "application/json" => { "schema" => {
          "type" => "object",
          "properties" => {
            "vault_id" => { "type" => "integer" },
            "signed_ids" => { "type" => "array", "items" => { "type" => "string" } },
            "caption" => { "type" => "string" }
          }
        } } } }
      } },
      "/my/projects/{project_id}/uploads/{id}" => {
        "get" => {
          "summary" => "One file of a project's vault (the v1 file page), resolved like the other project tabs (404 when the " \
                       "project cannot be opened, or when the file is trashed or outside the project's visible vaults): projet {id, " \
                       "name, hub_id, archived, writable}, folder {id, title}, file {id, title, status, author, created_at, caption, " \
                       "notes_html (sanitized), file {filename, content_type, byte_size, checksum, download_url, preview_url, " \
                       "expires_at} (signed links that open without a session and expire), transcribable}, versions [{id, filename, " \
                       "author, created_at, file}] (newest first), neighbours {previous, following} ({id, title} or null, the files next to " \
                       "it in its folder), comments, boosts, subscribers, subscriber, edit (null unless I can write; else " \
                       "{notes_editable, notes_source_html}). Gestures stay on /recordings/{id}/…, with the project's hub in X-Hub-Id.",
          "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } }, { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        },
        "patch" => {
          "summary" => "Rename and annotate a file (v1 uploads#update): title, caption, notes (HTML). 403 read_only_project, 422 " \
                       "title_required, 422 notes_not_editable when notes are sent while they carry attachments. Answers the file " \
                       "page, as GET.",
          "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } }, { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
          "requestBody" => { "required" => true, "content" => { "application/json" => { "schema" => {
            "type" => "object",
            "properties" => { "title" => { "type" => "string" }, "caption" => { "type" => "string" }, "notes" => { "type" => "string" } }
          } } } }
        }
      },
      "/my/projects/{project_id}/uploads/{id}/replace" => { "post" => {
        "summary" => "Replace a file with a new version (v1 uploads#replace, Upload#replace_with!): the current file is kept in " \
                     "versions. signed_id comes from POST /direct_uploads in the project's hub. 403 read_only_project; 422 " \
                     "invalid_signed_id, upload_incomplete, too_large. Answers the file page, as GET.",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } }, { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
        "requestBody" => { "required" => true, "content" => { "application/json" => { "schema" => {
          "type" => "object", "required" => [ "signed_id" ], "properties" => { "signed_id" => { "type" => "string" } }
        } } } }
      } },
      "/people/{id}/activity" => { "get" => {
        "summary" => "What a member of the current hub did recently (v1 reports#person_activity), read with my rights " \
                     "(Event.visible_to), in the shape of /my/activity: jours, more_available (cursor), plus person {id, name, " \
                     "display_name, me} and period_days. days is the period (default 30, 1..365; the screen offers 7, 30, 90). q filters by item title or project name; cursor_at, cursor_id, after_day continue. " \
                     "404 for someone outside the hub or not human (an agent such as Nova), like v1 hub_people.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "q", "in" => "query", "required" => false, "schema" => { "type" => "string" } },
                          { "name" => "days", "in" => "query", "required" => false, "schema" => { "type" => "integer" } },
                          { "name" => "cursor_at", "in" => "query", "required" => false, "schema" => { "type" => "string" } },
                          { "name" => "cursor_id", "in" => "query", "required" => false, "schema" => { "type" => "integer" } },
                          { "name" => "after_day", "in" => "query", "required" => false, "schema" => { "type" => "string" } } ]
      } },
      "/people/faces" => { "get" => {
        "summary" => "The faces of the current hub: faces [{id, name, display_name, avatar_url}] for every member of the hub " \
                     "(X-Hub-Id), avatar_url null without an uploaded avatar, nothing more than the person card shows. The app reads it once so an " \
                     "avatar drawn from a name shows the photo; people without a photo keep their initials."
      } },
      "/people/{id}/card" => { "get" => {
        "summary" => "The card of a member of the current hub (v1 people/:id/card): id, name, display_name, avatar_url (null without an uploaded avatar), me, role (the hub " \
                     "role, translated), groups (the hub's), local_time (null without a time zone), away (null unless current or " \
                     "upcoming; else {current, title, dates, message}), pingable. 404 for someone outside the hub.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/projects/{project_id}/cloud_links/new" => { "get" => {
        "summary" => "The « Lien cloud » form of a folder (v1 cloud_links#new), resolved like the other project tabs: project " \
                     "{id, name, hub_id}, vault {id, title} (the folder; default: the first vault's root), subscribers and people (who " \
                     "notify can warn), services [{key, label}] (v1's list; none means « deduced from the address »). 403 " \
                     "read_only_project; 404 for a folder outside the project's visible vaults.",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "vault_id", "in" => "query", "required" => false, "schema" => { "type" => "integer" } } ]
      } },
      "/my/projects/{project_id}/cloud_links" => { "post" => {
        "summary" => "Add a cloud link to a folder (v1 cloud_links#create, CloudLink.post!), warning subscribers, chosen people " \
                     "or no one. A title left empty falls back to the address. 201 {cloud_link {id}}; 403 read_only_project; 422 " \
                     "url_required, url_invalid (not an http(s) address), invalid (field service).",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
        "requestBody" => { "required" => true, "content" => { "application/json" => { "schema" => {
          "type" => "object",
          "properties" => {
            "vault_id" => { "type" => "integer" }, "url" => { "type" => "string" }, "title" => { "type" => "string" },
            "service" => { "type" => "string" }, "notes" => { "type" => "string" },
            "notify" => { "type" => "string", "enum" => %w[subscribers selected none] },
            "notify_user_ids" => { "type" => "array", "items" => { "type" => "integer" } }
          }
        } } } }
      } },
      "/my/projects/{project_id}/inboxes/{id}" => { "get" => {
        "summary" => "A project's « Transferts d'e-mails » (v1 inboxes#show), resolved like the other project tabs (404 when the " \
                     "project cannot be opened, the inbox is trashed or its tool is switched off in the hub): project {id, name, " \
                     "hub_id, archived, writable}, inbox {id, title, address}, forwards [{id, title, from, created_at, snippet, " \
                     "forwarded_by, comments_count}], newest first.",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/projects/{project_id}/inbox_forwards/{id}" => { "get" => {
        "summary" => "One forwarded e-mail (v1 inbox_forwards#show), resolved like the inbox; opening it marks it read. project, " \
                     "inbox {id, title}, forward {id, title, status, forwarded_by, from_name, from_email, created_at, body_html, " \
                     "attachments [{id, name, size, url}]}, can_reply (I write to the project and the sender is known), " \
                     "comments (each with nature internal|reply|inbound), boosts, subscribers, subscriber. Comment " \
                     "with POST /recordings/{id}/comments; kind \"reply\" answers the sender by e-mail.",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/projects/{project_id}/cloud_links/{id}" => {
        "get" => {
          "summary" => "One cloud link of a project's vault (the v1 link page), resolved like the other project tabs (404 when the " \
                       "project cannot be opened, or when the link is trashed or outside the project's visible vaults): projet {id, " \
                       "name, hub_id, archived, writable}, folder {id, title}, link {id, title, status, author, created_at, url, " \
                       "url_sure (the address when it is http(s), else null), service, effective_service, service_label, notes_html}, " \
                       "comments, boosts, subscribers, subscriber, edit (null unless I can write; else {notes_editable, " \
                       "notes_source_html, services}). Gestures stay on /recordings/{id}/…, with the project's hub in X-Hub-Id.",
          "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } }, { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        },
        "patch" => {
          "summary" => "Edit a cloud link (v1 cloud_links#update, CloudLink#revise!): url, title, service, notes; absent keys keep " \
                       "their value. The notes keep their attached files (<action-text-attachment sgid>), take new ones (<action-text-attachment " \
                       "signed-id> from POST /direct_uploads; 422 invalid_signed_id / upload_incomplete if not the bearer's in this hub) and drop the " \
                       "ones they no longer carry. 403 read_only_project; 422 url_required, url_invalid, invalid (service), notes_not_editable " \
                       "(notes with an element the editor cannot keep, which stay as they are). Answers the link page, as GET.",
          "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } }, { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
          "requestBody" => { "required" => true, "content" => { "application/json" => { "schema" => {
            "type" => "object",
            "properties" => { "url" => { "type" => "string" }, "title" => { "type" => "string" }, "service" => { "type" => "string" }, "notes" => { "type" => "string" } }
          } } } }
        }
      },
      "/my/projects/{project_id}/folders" => { "post" => {
        "summary" => "Create a folder in a folder of a project's vault (v1 vault_folders#create). 201 {folder {id, title}}; 403 " \
                     "read_only_project; 404 for a folder outside the project's visible vaults; 422 title_required.",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
        "requestBody" => { "required" => true, "content" => { "application/json" => { "schema" => {
          "type" => "object", "properties" => { "vault_id" => { "type" => "integer" }, "title" => { "type" => "string" } }
        } } } }
      } },
      "/my/projects/{project_id}/folders/{id}" => { "patch" => {
        "summary" => "Rename a folder (the v1 selection bar's rename). 403 read_only_project; 422 title_required, root_folder (a " \
                     "vault's root is the tool itself). Answers {folder {id, title, parent_id}}.",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } }, { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
        "requestBody" => { "required" => true, "content" => { "application/json" => { "schema" => {
          "type" => "object", "required" => [ "title" ], "properties" => { "title" => { "type" => "string" } }
        } } } }
      } },
      "/my/projects/{project_id}/folders/{id}/destinations" => { "get" => {
        "summary" => "Where a folder can be moved, as with the v1 selection bar: the folder above its own (when that is not the " \
                     "vault's root it already sits in), then its sibling folders. {folder {id, title, parent_id}, destinations [{id, " \
                     "title, higher (true for the folder above)}]}. 403 read_only_project; 422 root_folder.",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } }, { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/projects/{project_id}/folders/{id}/move" => { "patch" => {
        "summary" => "Move a folder to one of its destinations (the v1 selection bar's move). 403 read_only_project; 422 " \
                     "root_folder, invalid_destination (target_id is not one of the destinations). Answers {folder {id, title, parent_id}}.",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } }, { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
        "requestBody" => { "required" => true, "content" => { "application/json" => { "schema" => {
          "type" => "object", "required" => [ "target_id" ], "properties" => { "target_id" => { "type" => "integer" } }
        } } } }
      } },
      "/my/projects/{project_id}/vaults/{id}/archive" => { "post" => {
        "summary" => "Prepare a zip of a selection of a project's vault folder (the v1 selection bar's « Télécharger », VaultBulk#download). " \
                     "Requires write access, 403 read_only_project for a reader (v1 hides the selection from readers and guards the download); the selection is read from the folder's active children, so an id " \
                     "of another folder, project or hub never joins it. 202 {bulk_action, count, archive {state: preparing}}: the archive is built " \
                     "in the background and its signed link is read in GET /vaults/{id} (view.archive). 404 for a folder outside the project's " \
                     "visible vaults; 422 empty_selection.",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } }, { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
        "requestBody" => { "required" => true, "content" => { "application/json" => { "schema" => {
          "type" => "object", "required" => [ "ids" ], "properties" => { "ids" => { "type" => "array", "items" => { "type" => "integer" } } }
        } } } }
      } },
      "/my/projects/{project_id}/home" => { "get" => {
        "summary" => "The home page of a project, resolved in the project's own hub (one of mine; 404 otherwise, and for " \
                     "anything not openable there: closed Academy session, trash, template). Requires projecto, " \
                     "checked before the lookup. projet {id, name, hub_id, kind, pole, description (plain text), archived, read_only, " \
                     "access, access_request (v1's access-request mailto when read only, else null), manage (Project#manageable_by?: " \
                     "the settings screen is open), star (my pin), member, me (my user id), can_leave (member and not the last human), " \
                     "can_make_template (manageable, never the HQ), hq, nova_sharing (shared to the Nova network; POST|DELETE /projects/{id}/nova_sharing, hub admins), " \
                     "design, conception_url (design projects only), former_tools [{name, url}] (design projects: the moved tools' v1 pages)}, chat {offered (the hub offers Chat), active (a room is on), " \
                     "can_manage (switch it with PATCH /projects/{id}/chat), rooms [{id (recording id), name, unread}]}, tools (the v1 tabs only, in " \
                     "order; no schedule nor chat): id, kind, name, description, root (root recording id or null), " \
                     "url (external links, http/https only), preview (latest messages, unfinished todo lists with faites/total, latest vault items, " \
                     "card columns with total; a message row adds author {id, name}, excerpt (plain text), comments_count, read (a Read of mine, or my own " \
                     "message) and created_at; a vault row adds updated_at, edited_by (actor of its latest created/updated event, else its creator), " \
                     "file_kind (pdf|image|file, uploads) and items_count (active items, folders)); a todoset adds for_me [{id, title, due_on}] (up to " \
                     "three incomplete to-dos assigned to me in its lists, groups and loose to-dos, soonest due first, undated last). featured (spotlighted recordings: id, title, type), members (human members, by name).",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/projects/{project_id}/people" => { "get" => {
        "summary" => "The « Personnes » screen of a project (v1 projects/people#show), resolved like the project home. projet {id, name, " \
                     "hub_id, access, hq}; members (humans, by name): id, name, role (admin|member, the project role), creator, me, " \
                     "email (the person's address), admin_hub (hub admin, said apart from the project role), groups [{id, name}] (linked groups carrying the person; a hub admin takes them out with DELETE /hub_settings/groups/{id}/members/{user_id}), " \
                     "retrait (null when removable by me, else not_allowed, owner (the creator, never offered to others), last_member, " \
                     "last_project_admin or carried_by_groups); my_notifications (my ProjectMembership#notify, null when not a member); " \
                     "can_add (I write the project); hub_admin (invitee by e-mail, " \
                     "change roles, remove others); candidates [{id, name}] (hub people not in the project, when can_add); " \
                     "hub_admins [{id, name}] (whom to ask, when I am not one); sourdine per member (my « Shhh » on that person, never on me); hub_groups [{id, name, handle, linked, members, drifted_here, preview}] (the hub's groups, linked or not to the project); can_manage_groups (hub admin: create, link, unlink); can_change_access (hub admin, never the HQ). Gestures: POST /projects/{id}/people, " \
                     "POST /projects/{id}/invitations, DELETE /projects/{id}/people/{user_id}, PATCH /my/hub/settings/projects/{id}/members/{user_id}/role, PATCH /projects/{id}/notifications, POST /hub_settings/groups (create a group), DELETE /hub_settings/groups/{id}/members/{user_id} (take a person out of a group), POST /projects/{id}/groups and DELETE /projects/{id}/groups/{group_id} (link, unlink), POST /mutes and DELETE /mutes/{user_id} (« Shhh »), POST /my/messaging/pings (write to a person).",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/projects/{project_id}/people/access" => { "patch" => {
        "summary" => "Switch a project between invite_only and all_access from the « Personnes » screen (v1 projects/people#show access sentence). " \
                     "Screen only (session cookie, 403 screen_only for a token), hub admins only (403 forbidden), never the HQ " \
                     "(422 hq_access_fixed), 422 invalid_access for another value. Body {access}. Returns the same project_people as the GET.",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/projects/{project_id}/trash" => { "get" => {
        "summary" => "The trash of a project (v1 projects#trash), for members of the project, all-access projects and hub admins (404 otherwise). " \
                     "projet {id, name, hub_id}; retention_days (the automatic purge delay); elements, most recently trashed first: " \
                     "id, title (a comment is named by its excerpt), kind, trashed_at, kept (why the purge will never take it, e.g. a paid registration, else null); truncated. Restore with POST /recordings/{id}/restore. " \
                     "There is no permanent deletion here, as in v1: the purge is automatic.",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/projects/{project_id}/archived" => { "get" => {
        "summary" => "The archived items of a project (v1 projects#archived), same access as the trash. projet {id, name, hub_id}; " \
                     "elements: id, title, kind, archived_at, with_parent (the title of the parent archived in the same gesture, else null; " \
                     "only the parent is restored, the child comes back with it); truncated. Restore with POST /recordings/{id}/restore.",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/project_archives" => { "get" => {
        "summary" => "« Projets archivés » of the current hub (v1 projects#archives). hub {id, name}; dossier (filter by folder_id, a folder of " \
                     "another hub is a 404); hub_admin; trash_days; archives: archived non-template projects I can open " \
                     "(id, name, folder, can_unarchive = I manage the project, pole_color = the pole hex colour; unarchive with PATCH /projects/{id} status active); " \
                     "trash: trashed projects, hub admins only (restored from the hub trash).",
        "parameters" => [ { "name" => "folder_id", "in" => "query", "required" => false, "schema" => { "type" => "integer" } } ]
      } },
      "/my/folders" => { "get" => {
        "summary" => "The project folders of each of my hubs (the « Dossiers » row of the v1 projects home), in the order set by hand. " \
                     "folders [{id, hub_id, name, icon (an emoji or null), color (hex), projects_total (the active non-template projects I can open in it)}]. " \
                     "A folder that has projects but none I can open is left out (ISC-909); an empty folder stays, as a place to file into. " \
                     "Create, rename and delete go through POST|PATCH|DELETE /folders; filing a project goes through PATCH /projects/{id} (folder_id)."
      } },
      "/my/folders/{id}" => { "get" => {
        "summary" => "A folder page (v1 folders#show) in the hub chosen by X-Hub-Id; a folder of another hub is a 404. dossier {id, hub_id, name, icon, color, projects_total}, " \
                     "hub {id, name}, projects (the lines of GET /my/projects: the active non-template projects of the folder I can open, by name), " \
                     "activity [{id, actor, text, context, le, link {app|v1} or null}] (the 12 latest events of those projects only), " \
                     "archives_total (the archived projects of the folder I can open; open them with GET /my/project_archives?folder_id=).",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/projects/{project_id}/settings" => { "get" => {
        "summary" => "The « Réglages du projet » screen (v1 projects#edit and the ··· toggles), resolved like the project home. " \
                     "Project admins and hub admins only (Project#manageable_by?), 403 project_admins_only otherwise. projet {id, name, " \
                     "hub_id, kind, access, hq (its access never changes), archived, description_editable (false when the description carries something other than files), " \
                     "description_html (the source the editor takes, or null), description_source_html (the same with its attached files as <action-text-attachment sgid>, sent back by PATCH /projects/{id})}, tools (the v1 tabs, Project#settings_tools: id, kind, " \
                     "name, enabled), can_archive (never the HQ), can_trash (hub admin, never the HQ), trash_days. Gestures: " \
                     "PATCH /projects/{id} (name, description, access, status), PATCH /projects/{project_id}/tools/{id} (enabled), " \
                     "POST /projects/{project_id}/trash, with the project's hub in X-Hub-Id.",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/projects/{project_id}/activity" => { "get" => {
        "summary" => "The activity feed of a project, as the v1 project Activity tab reads it (same engine: Event.visible_to bounded " \
                     "to the project, slices of #{::ActivityController::PAGE_LIMIT} events, days with silence, folds and timesheet summary). " \
                     "Resolved in the project's own hub (one of mine); 404 when not accessible there (invite_only without being a member, " \
                     "trash, template). Requires projecto, checked before the lookup. Read only. " \
                     "projet {id, name, hub_id, kind, pole, archived}, tabs {messages, tasks, documents}, " \
                     "days [{date, more_available (continuation of the previous slice's last day), silence, active, people, clocking, " \
                     "rows [{kind (gesture|repli|subject), id, text|title, type, digest, actor|actors, recording_id, link {app|v1}}]}] " \
                     "(trashed items left out), more_available {cursor_at, cursor_id, after_day} or null: pass them back for the next slice.",
        "parameters" => [
          { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
          { "name" => "cursor_at", "in" => "query", "schema" => { "type" => "string", "format" => "date-time" } },
          { "name" => "cursor_id", "in" => "query", "schema" => { "type" => "integer" } },
          { "name" => "after_day", "in" => "query", "schema" => { "type" => "string", "format" => "date" } }
        ]
      } },
      "/my/projects/{project_id}/essentials" => { "get" => {
        "summary" => "The essentials of a period for one project (« L'essentiel », default content of the v1 project Activity tab). Resolved in the project's own hub (one of mine); 404 when not accessible there (invite_only without being a member, trash, template). Requires projecto, checked before the lookup. Read only. "\
                     "project_essentiel: projet {id, name, hub_id, kind, pole, archived}, tabs {messages, tasks, documents} and essentiel shape: periode (7|14|30), periods, from, until (dates), empty, counts {messages, events, tasks, hours, hours_label, people_hours}, max_tasks_per_project, messages [{recording_id, title, author, date, excerpt, comments, project {id, name, pole}, link {app|v1}}], events [{recording_id, title, date, all_day, start, finish, location, project, people, attendees (true: who attended, false: who was invited), link}], tasks [{project, tasks [{recording_id, title, finished_on, by, link}]}], hours [{person, hours, hours_label, projects [{id, name, hours, hours_label}]}].",
        "parameters" => [
          { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
          { "name" => "period", "in" => "query", "schema" => { "type" => "integer", "enum" => [ 7, 14, 30 ] } }
        ]
      } },
      "/my/projects/{project_id}/reporting" => { "get" => {
        "summary" => "The Reporting tab of a project, read only, with the figures of the v1 screen computed the same way. Resolved in " \
                     "the project's own hub (one of mine) with v1's rule, readable_in_hub; 404 otherwise (trash, template, an Academy " \
                     "session I am not in, a project not mine when my membership reads « Ses projets »). Requires projecto, checked " \
                     "before the lookup. projet {id, name, hub_id, kind, pole, archived, design, academy}, tabs {messages, tasks, " \
                     "documents}, hours {total, in_package, beyond_package, volunteers} (active timesheets), finances " \
                     "{revenues_cents, expenses_cents} (excl. VAT, null on a design project), academy {participants, collected_cents, " \
                     "memberships, categories [{label, taken, quota}]} or null, clockings [{id, person, date, description, hours, " \
                     "nature (billable|beyond_package|volunteer)}] newest first, time_tracking (time tracking enabled).",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/notebooks" => { "get" => {
        "summary" => "The member space notebooks (« Carnets », v1 /my/notebooks), for MY member record, all hubs: the published notebooks of the hubs I am enrolled in. " \
                     "404 no_member without one; 403 not_a_member unless an association member (allowed while impersonating). Read only. notebooks {manage (an admin of one of my hubs, never while impersonating), " \
                     "atelier (proposals awaiting the editorial team, null unless I am in it), open_requests, hubs [{id, name}] (the association hubs I can propose in), " \
                     "notebooks [{id, title, authors or null, online, description_html, cover (url or null)}] newest first, " \
                     "proposals [{id, title, step, state, steps [4] or null, reached or null, word or null, remove (withdrawable), " \
                     "envoi {button, help, accept} or null (the manuscript can be sent)}]}."
      } },
      "/my/notebooks/{id}" => { "get" => {
        "summary" => "One notebook for the reader (v1 /my/notebooks/:id). Opening it records a read (not while impersonating). 404 when it is a draft or outside my hubs. " \
                     "notebook {id, title, authors, online, description_html, cover, document_url (the PDF bytes, for the reader only, session cookie), " \
                     "merci {state (sans_auteur|done|sans_portefeuille|indisponible|opened), account or null, text, wallet_card, invitee, button, confirm, help}}.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/notebooks/{id}/thank" => { "post" => {
        "summary" => "Thank the authors (v1 « Remercier Patrick »): 0.1 Semos from my wallet, shared between them, once per notebook. Returns notebook and message. " \
                     "Screen only (403 screen_only for a Bearer token: Semos leave the wallet). Same origin for a session. 403 impersonation_refused while impersonating; 422 refused when already thanked or nobody can receive Semos.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/notebooks/proposals" => { "post" => {
        "summary" => "Propose a notebook topic (v1 /my/notebooks/propose): title and description (rich text, HTML), in hub_id, one of my association hubs " \
                     "(optional when I have only one). The reviewers are emailed. 201 with notebooks (the refreshed list), proposal_id and message. " \
                     "422 invalid {message, fields {attribute: message}}; 403 impersonation_refused while impersonating.",
        "requestBody" => { "content" => { "application/json" => { "schema" => { "type" => "object", "properties" => {
          "hub_id" => { "type" => "integer" }, "title" => { "type" => "string" }, "description" => { "type" => "string" } } } } } }
      } },
      "/my/notebooks/proposals/{id}/manuscript" => { "patch" => {
        "summary" => "Send (or resend) the manuscript of one of MY proposals, once its topic is approved: manuscript is the signed_id of a direct upload " \
                     "reserved by me for the request hub (POST /direct_uploads). A new version replaces the previous one; the reviewers are emailed. " \
                     "Returns notebooks and message. 422 manuscript_missing, invalid (wrong file type), invalid_signed_id or upload_incomplete; " \
                     "409 wrong_stage; 404 when the proposal is not mine; 403 impersonation_refused.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
        "requestBody" => { "content" => { "application/json" => { "schema" => { "type" => "object", "properties" => { "manuscript" => { "type" => "string" } } } } } }
      } },
      "/my/notebooks/proposals/{id}" => { "delete" => {
        "summary" => "Withdraw one of MY proposals (deleted, with its manuscript) while it has not reached the design step. Returns notebooks and message. " \
                     "409 not_withdrawable; 404 when not mine; 403 impersonation_refused.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/notebooks/requests" => {
        "get" => {
          "summary" => "Requested notebook topics (v1 /my/notebooks/requests), in the hubs I am enrolled in. requests {hubs [{id, name}], " \
                       "ouvertes [{id, title, requested, description_html, votes, vote (mine), remove (I can withdraw it)}] most voted first, " \
                       "done [{id, title, notebook {id, title} or null}] (the last 20 fulfilled)}. 404 no_member; 403 not_a_member."
        },
        "post" => {
          "summary" => "Request a notebook topic: title, description (HTML), hub_id (one of my association hubs, optional when I have one). My vote is cast. " \
                       "201 with requests, request_id and message. 422 invalid {message, fields}; 403 impersonation_refused.",
          "requestBody" => { "content" => { "application/json" => { "schema" => { "type" => "object", "properties" => {
            "hub_id" => { "type" => "integer" }, "title" => { "type" => "string" }, "description" => { "type" => "string" } } } } } }
        }
      },
      "/my/notebooks/requests/{id}" => { "delete" => {
        "summary" => "Withdraw MY open request while nobody else voted for it. Returns requests and message. 409 cannot_withdraw; 404 outside my hubs; 403 impersonation_refused.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/notebooks/requests/{id}/vote" => {
        "post" => { "summary" => "Vote for an open request (no effect on a resolved one). Returns requests. 404 outside my hubs; 403 impersonation_refused.",
                    "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ] },
        "delete" => { "summary" => "Remove my vote from an open request. Returns requests. 404 outside my hubs; 403 impersonation_refused.",
                      "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ] }
      },
      "/my/notebooks/workshop" => { "get" => {
        "summary" => "The notebooks workshop (v1 /my/notebooks/workshop), for the editorial team of my hubs (reviewers, designer, hub admins); 403 not_in_team otherwise. " \
                     "workshop {groups {review, design, author} of [{id, title, step, state, propose, author {email, phone} or null, description_html, " \
                     "manuscrit (file download with version) or null, last_word, gestures [approve_topic|approve_manuscript|request_changes|decline|publish] (those my role allows), " \
                     "attente or null}], issues [{id, title, step, state, online}] (the last 10 published or declined)}."
      } },
      "/my/notebooks/workshop/{id}/{step}" => { "patch" => {
        "summary" => "A workshop gesture. step: approve_topic, request_changes, approve_manuscript, decline (reviewers, with an optional note emailed to the author), " \
                     "publish (designer, with pdf: the signed_id of a direct upload reserved by me for the request hub, with purpose notebook_pdf from a member session, which only a hub admin or a designer may reserve; required unless a PDF is already attached). " \
                     "Returns workshop and message. 403 not_your_role, not_in_team or impersonation_refused; 409 wrong_stage; 422 unknown_step, pdf_required, invalid, invalid_signed_id.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "step", "in" => "path", "required" => true, "schema" => { "type" => "string",
                            "enum" => %w[approve_topic request_changes approve_manuscript decline publish] } } ],
        "requestBody" => { "content" => { "application/json" => { "schema" => { "type" => "object", "properties" => {
          "note" => { "type" => "string" }, "pdf" => { "type" => "string" } } } } } }
      } },
      "/my/member_home" => { "get" => {
        "summary" => "The member space home (#377, the « Membre » profile of the single home) for MY member record, all hubs. " \
                     "404 no_member without one. Read only. Every block is null (or []) when it has nothing to show. " \
                     "member_home {first_name, today (date), member_since (date of the earliest association enrollment) or null, " \
                     "directory_invitation (false while impersonating), to_designs (a garden holder who is not an association member: v1 sends them to /my/designs), " \
                     "news {id, hub, title, author, published_at, lead, url} or null (the latest « Nouvelles du mois » of my hubs), " \
                     "activity {id, name, dates, place, carpooling (false once the activity is past or done), documents, url} or null (my next Academy activity where I am registered, never a trainer or granted access), " \
                     "semos null (Semos not open in my hubs) or {state: activate} (no wallet yet) or {state: wallet, balance_cents, month_gain_cents, month_gain_reason}, " \
                     "notebooks [{id, title, authors, cover, url}] (at most 2, readable by me, association members only), " \
                     "herbarium {lived, stamps [{key, pole, title, date, year, plant, inclinaison, to_pick, link}]} or null, " \
                     "mercis [{de face, a {first_name} or null (me), note, mission {id, title, link}}]}. " \
                     "A face is {id, name, first_name, avatar_url, link (null unless the member is in the directory)}."
      } },
      "/my/playbook" => { "get" => {
        "summary" => "The Playbook of the current hub (v1 /playbook), as PlaybookVue reads it: 404 unless I am a reader (a member of the hub, and the hub has an HQ project). " \
                     "Requires projecto. playbook {toc {chapters [{id, title, link, pages [{id, title, link, status {key, label} or null}]}], management}, " \
                     "a_lire [{id, title, link}] (published key pages I have not read), to_read_title or null, management (true for a hub admin: new chapter, trash)}. " \
                     "Draft and review pages appear only to those who may write them."
      } },
      "/my/playbook/chapters" => { "post" => {
        "summary" => "Create a chapter, last (v1 PlaybookChaptersController#create; PlaybookChapter.compose!). Hub admins only (403 admins_only). " \
                     "422 title_required. Returns 201 playbook_chapter and notice. Same origin for a session; 403 impersonation_refused while impersonating.",
        "requestBody" => { "content" => { "application/json" => { "schema" => {
          "type" => "object", "required" => %w[title], "properties" => { "title" => { "type" => "string" }, "description" => { "type" => "string", "description" => "HTML" } }
        } } } }
      } },
      "/my/playbook/chapters/{id}" => {
        "get" => {
          "summary" => "One chapter of the Playbook (v1 /playbook/chapters/{id}): playbook_chapter {toc, id, title, description_html, coauthors [{id, name, avatar_url}], " \
                       "pages [{id, title, link, status, key, authors}], gestures {write (admins and co-authors: new page, page order), edit (admins)}}. 404 for another hub or a trashed chapter.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        },
        "patch" => {
          "summary" => "Rename a chapter or change its description (v1 PlaybookChaptersController#update). Hub admins only. 422 title_required for an empty title. " \
                       "Returns playbook_chapter and notice. 403 impersonation_refused while impersonating.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
          "requestBody" => { "content" => { "application/json" => { "schema" => {
            "type" => "object", "properties" => { "title" => { "type" => "string" }, "description" => { "type" => "string", "description" => "HTML" } }
          } } } }
        },
        "delete" => {
          "summary" => "Put a chapter in the Playbook trash (v1 recordings#trash), always recoverable by an admin. Hub admins only. Returns notice and lien.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        }
      },
      "/my/playbook/chapters/{id}/edit" => { "get" => {
        "summary" => "The chapter form (v1 /playbook/chapters/{id}/edit), hub admins only: playbook_chapter_edit {id, title, link, description {editable, source_html}, " \
                     "v1 (the v1 form, when the description carries attachments the app editor cannot keep) or null, coauthors [{id, name}], candidates [{id, name}], rank {position, total}}.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/playbook/chapters/{id}/move" => { "patch" => {
        "summary" => "Move a chapter one step up or down (v1 PlaybookChaptersController#deplacer). Hub admins only. 422 invalid for another direction. Returns playbook_chapter_edit and notice.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
        "requestBody" => { "content" => { "application/json" => { "schema" => {
          "type" => "object", "required" => %w[direction], "properties" => { "direction" => { "type" => "string", "enum" => %w[up down] } }
        } } } }
      } },
      "/my/playbook/chapters/{id}/coauthors" => { "post" => {
        "summary" => "Make a person of the hub team a co-author of the chapter (v1 PlaybookCoauthorsController#create). Hub admins only. 422 invalid for anyone else. " \
                     "Returns playbook_chapter_edit and notice.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
        "requestBody" => { "content" => { "application/json" => { "schema" => {
          "type" => "object", "required" => %w[user_id], "properties" => { "user_id" => { "type" => "integer" } }
        } } } }
      } },
      "/my/playbook/chapters/{id}/coauthors/{user_id}" => { "delete" => {
        "summary" => "Remove a co-author (v1 PlaybookCoauthorsController#destroy). Hub admins only. Returns playbook_chapter_edit and notice.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "user_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/playbook/chapters/{id}/pages/new" => { "get" => {
        "summary" => "The new page form (v1 /playbook/chapters/{id}/pages/new): hub admins and co-authors of the chapter, 404 otherwise. " \
                     "playbook_page_new {chapter {id, title, link}, statuses [{key, label}], members [{id, name}], authors [ids]}.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/playbook/chapters/{id}/pages" => { "post" => {
        "summary" => "Write a page, last in the chapter (v1 PlaybookPagesController#create; PlaybookPage.compose!). Hub admins and co-authors, 404 otherwise. " \
                     "Authors are bounded to the hub team (me when none). 422 title_required, or invalid (status, review_on). Returns 201 lien and notice. " \
                     "403 impersonation_refused while impersonating.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
        "requestBody" => { "content" => { "application/json" => { "schema" => { "$ref" => "#/components/schemas/PlaybookPageInput" } } } }
      } },
      "/my/playbook/pages/{id}" => {
        "get" => {
          "summary" => "One page of the Playbook (v1 /playbook/pages/{id}); opening it counts a visit. 404 for a draft or review page I may not write. " \
                       "playbook_page {toc, id, title, chapter {id, title, link}, authors, updated, history {label, link} or null, status, " \
                       "revision {text, overdue} or null (writers only), body_html (sanitized ActionText; a video link alone on its line becomes the player), " \
                       "page_key {read, invitee, readers {title, names} (hub admins only)} or null, previous, following, comment_prompt, hub_id, " \
                       "thread (comments, boosts, subscribers, as every recording), gestures {edit}}.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        },
        "patch" => {
          "summary" => "Change a page (v1 PlaybookPagesController#update; PlaybookPage#revise! keeps the previous version, the writer becomes an author). " \
                       "Hub admins and co-authors of the chapter (403 forbidden). Only the fields sent change; author_ids replaces the authors. " \
                       "422 title_required or invalid. Returns lien and notice. 403 impersonation_refused while impersonating.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
          "requestBody" => { "content" => { "application/json" => { "schema" => { "$ref" => "#/components/schemas/PlaybookPageInput" } } } }
        },
        "delete" => {
          "summary" => "Put a page in the Playbook trash (v1 recordings#trash), always recoverable by an admin. Hub admins and co-authors. Returns notice and lien (the chapter).",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        }
      },
      "/my/playbook/pages/{id}/edit" => { "get" => {
        "summary" => "The page form (v1 /playbook/pages/{id}/edit), hub admins and co-authors: playbook_page_edit {id, title, link, chapter, body {editable, source_html}, " \
                     "v1 (the v1 form, when the body carries attachments the app editor cannot keep) or null, status, page_key, reviewed_on (ISO date) or null, " \
                     "authors [ids], statuses, members}.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/playbook/pages/{id}/move" => { "patch" => {
        "summary" => "Move a page one step up or down in its chapter (v1 PlaybookPagesController#deplacer). Hub admins and co-authors. Returns playbook_chapter and notice.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
        "requestBody" => { "content" => { "application/json" => { "schema" => {
          "type" => "object", "required" => %w[direction], "properties" => { "direction" => { "type" => "string", "enum" => %w[up down] } }
        } } } }
      } },
      "/my/playbook/pages/{id}/history" => { "get" => {
        "summary" => "The version history of a page (v1 /playbook/pages/{id}/history): playbook_history {toc, id, title, link, intro, empty, " \
                     "versions [{author, label, title {before, after} or null, chunks [{kind: egal|retire|added, text}]}]}.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/playbook/pages/{id}/read" => { "post" => {
        "summary" => "« J'ai lu » on a published key page (v1 PlaybookPagesController#read). 422 not_a_key_page otherwise. Returns playbook_page and notice. " \
                     "Same origin for a session. 403 impersonation_refused while impersonating.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/playbook/trash" => { "get" => {
        "summary" => "The Playbook trash (v1 /playbook/trash), hub admins only: playbook_trash {intro, empty, elements [{id, title, kind, chapter or null, deleted_on}]}. Nothing is ever purged."
      } },
      "/my/playbook/trash/{id}/restore" => { "post" => {
        "summary" => "Restore a trashed chapter or page (v1 recordings#restore). Hub admins only; 404 for anything else. Returns playbook_trash and notice.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/missions/journey" => { "get" => {
        "summary" => "My Food Forest Hero journey (« Mon parcours », v1 /my/missions/journey), for MY member record: private, never shown in the directory. " \
                     "Opening it awards the badges I have earned (not while impersonating), like v1. 404 no_member; 403 not_a_member unless an association member " \
                     "(allowed while impersonating). member_journey {level {key or null, name, text}, levels [{key, name, reached}], upcoming (text or null), " \
                     "counter {number, label, help} (months I sowed, never goes down), week {intent or null (this week only), monday_email}, " \
                     "mercis {total, rows [{text, note or null}]} (last 20), badges {won, total, list [{key, name, comment, won, le or null}]}, " \
                     "crests [{mission_id, title, alt, image}], missions [{id, title, period}] newest first, is_private}."
      } },
      "/my/missions/week" => { "patch" => {
        "summary" => "« Ma semaine »: my private intention for the week (week_intention, up to 500 characters; empty clears it) and the Monday email " \
                     "(heroes_weekly_email, boolean). Only the fields sent change. Returns member_journey and notice. 403 impersonation_refused while impersonating; " \
                     "422 invalid when week_intention is not a string.",
        "requestBody" => { "content" => { "application/json" => { "schema" => { "type" => "object", "properties" => {
          "week_intention" => { "type" => "string", "nullable" => true }, "heroes_weekly_email" => { "type" => "boolean" } } } } } }
      } },
      "/my/missions/proposal" => { "get" => {
        "summary" => "The « Proposer une mission » form (v1 /my/missions/propose): member_mission_proposal {hubs [{id, name}] (only when I belong to several), " \
                     "chantiers [{key, label}], durations [{key, label}], intro}. 404 no_member, 403 not_a_member, 404 without a hub; " \
                     "403 impersonation_refused while impersonating, like v1."
      } },
      "/my/missions/proposals" => { "post" => {
        "summary" => "Propose a mission idea (v1 MissionProposalsController#create): title (required, 120 max), description (HTML), category, duration_kind " \
                     "(one_off|role), hub_id (one of mine, else my first hub). It is saved as « Proposée » and the hub admins get an email. 201 {id, link, notice}; " \
                     "422 invalid with field and message. Same origin for a session; 403 impersonation_refused while impersonating.",
        "requestBody" => { "content" => { "application/json" => { "schema" => { "type" => "object", "required" => [ "title" ], "properties" => {
          "title" => { "type" => "string" }, "description" => { "type" => "string" }, "category" => { "type" => "string" },
          "duration_kind" => { "type" => "string", "enum" => Mission::DURATION_KINDS }, "hub_id" => { "type" => "integer" } } } } } }
      } },
      "/my/missions/positioning" => {
        "get" => {
          "summary" => "« Mon positionnement » (v1 /my/missions/positioning), the Welcome Day questionnaire: member_positioning {path, chantiers [], time, duration, " \
                       "location, profession, attracted, contributions, message, hero_alerts, max_worksites, text_limit, read_only (true while impersonating), texts (the v1 questionnaire sentences: intro, legends *_label, worksites_hint, field labels, alerts, submit), " \
                       "choix {paths, chantiers, times, durations: [{key, label}]}}. 404 no_member, 403 not_a_member unless impersonating."
        },
        "patch" => {
          "summary" => "Save my positioning (v1 HeroProfileController#update). Every questionnaire field is taken from the request (one left out is cleared); " \
                       "hero_alerts changes only when sent. More than max_worksites: 422 too_many_chantiers (field chantiers), nothing written. " \
                       "Returns member_positioning, notice and lien. Same origin for a session; 403 impersonation_refused while impersonating.",
          "requestBody" => { "content" => { "application/json" => { "schema" => { "type" => "object", "properties" => {
            "path" => { "type" => "string" }, "chantiers" => { "type" => "array", "items" => { "type" => "string" } },
            "time" => { "type" => "string" }, "duration" => { "type" => "string" }, "location" => { "type" => "string" },
            "profession" => { "type" => "string" }, "attracted" => { "type" => "string" }, "contributions" => { "type" => "string" },
            "message" => { "type" => "string" }, "hero_alerts" => { "type" => "boolean" } } } } } }
        }
      },
      "/my/missions" => { "get" => {
        "summary" => "« Food Forest Heroes », the volunteer missions of the member space, as v1 /my/missions reads them for MY member record: " \
                     "missions of my hubs (Mission.hub_ids_for), searchable (q) and filtered by chantier (category). 404 no_member, 403 not_a_member " \
                     "(unless impersonating). Requires projecto. Read only. member_missions {admin, q, category, categories [{key, label}], " \
                     "links {journey, propose, positioning, welcome, new (admin only, else null)}, quest null or {state, done, total, step}, " \
                     "for_you null (when searching or filtering) or {complete, missions [card]}, open/filled/completed/archived (admin only) [card], " \
                     "proposals [{id, title, by, category, vote {count, label, voted, can_vote}}], week {heroes_of_month [{hub_id, title, open, vote_call, " \
                     "vote_href, winners []}], challenge {title, text, percent}, feed [{kind, before, mission {id, title}, after, quote, date}]}}. " \
                     "A card is {id, title, category {key, label} or null, status {key, label}, first_step, duration, location, remote, places, " \
                     "interested (open missions only), cover {url, alt} or null, crest_url}.",
        "parameters" => [
          { "name" => "q", "in" => "query", "schema" => { "type" => "string", "maxLength" => 100 } },
          { "name" => "category", "in" => "query", "schema" => { "type" => "string", "enum" => Mission::CATEGORIES } }
        ]
      } },
      "/my/missions/{id}" => { "get" => {
        "summary" => "One mission, as v1 /my/missions/{id} shows it: a mission of my hubs that members may see (open, filled, completed, proposed), " \
                     "or any status for an admin of its hub; 404 otherwise. member_mission {id, title, admin, member_visible, status, category, first_step, " \
                     "v1_href, accomplished, assignment (my live assignment: state pending|active, commitment_href, manage_href, kit lines), photos [{url, caption, alt}], " \
                     "description_html, outcomes [{title, achieved}], indicators [{name, value, unit, percent}], updates {can_post, post_href, items}, " \
                     "details {duration, location, remote, places, envelope}, referent, proposal {by, vote, decision_note, can_decide} or null, crest_url, " \
                     "crest {status pending|failed|null, error, configured (the Magnific key is set), attached} for an admin of the hub (not on a proposed idea), else null, " \
                     "team {places, manage_href, heroes, thanks_count, thanks, past} or null, sown or null, interest {open, can_act, mine {note} or null, items} or null}. " \
                     "The *_href links are the v1 pages, served only on the dedicated portal host.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/missions/{id}/interest" => {
        "post" => {
          "summary" => "« Ça m'intéresse » (v1 MissionsController#interest): raise my hand on an OPEN mission, with an optional note (500 chars max, " \
                       "visible to the hub's members), or change it. 422 mission_closed otherwise. May award the « Semeur » badge of the welcome quest. " \
                       "Returns member_mission and notice. Same origin for a session. 403 impersonation_refused while impersonating.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
          "requestBody" => { "content" => { "application/json" => { "schema" => {
            "type" => "object", "properties" => { "note" => { "type" => "string", "maxLength" => 500 } }
          } } } }
        },
        "delete" => {
          "summary" => "Withdraw my interest (v1 MissionsController#withdraw_interest). Returns member_mission and notice. 403 impersonation_refused while impersonating.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        }
      },
      "/my/missions/{id}/vote" => {
        "post" => {
          "summary" => "Support (« +1 ») a proposed mission idea (v1 MissionProposalsController#vote). Never one's own idea (422 invalid); " \
                       "422 not_a_proposal once decided. Returns member_mission and notice. 403 impersonation_refused while impersonating.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        },
        "delete" => {
          "summary" => "Withdraw my « +1 » (v1 MissionProposalsController#unvote). Returns member_mission and notice. 403 impersonation_refused while impersonating.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        }
      },
      # v2 : la vie d'une mission, côté membre (MyMissionLifeController).
      "/my/missions/{id}/updates" => { "post" => {
        "summary" => "Post a news item on a mission (v1 MissionLifeController#create_update): body (rich HTML, required) and an optional photo (signed_id of " \
                     "POST /direct_uploads, an image of 10 MB at most). A Hero, the referent or a hub admin only (404 otherwise); 422 mission_closed once the " \
                     "mission is completed or archived. Returns member_mission and notice. Same origin for a session. 403 impersonation_refused while impersonating.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
        "requestBody" => { "content" => { "application/json" => { "schema" => {
          "type" => "object", "required" => [ "body" ], "properties" => { "body" => { "type" => "string" }, "photo" => { "type" => "string" } }
        } } } }
      } },
      "/my/missions/{id}/updates/{update_id}" => { "delete" => {
        "summary" => "Delete a news item (v1 MissionLifeController#destroy_update): its author, or a hub admin. Returns member_mission and notice. 403 impersonation_refused while impersonating.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ] + [ { "name" => "update_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/missions/{id}/pause" => {
        "post" => {
          "summary" => "A Hero takes a break (v1 MissionLifeController#pause): until (ISO date, tomorrow to three months ahead, else 422 invalid). Returns member_mission and notice. " \
                       "404 unless I carry the mission. 403 impersonation_refused while impersonating.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
          "requestBody" => { "content" => { "application/json" => { "schema" => {
            "type" => "object", "required" => [ "until" ], "properties" => { "until" => { "type" => "string", "format" => "date" } }
          } } } }
        },
        "delete" => {
          "summary" => "End my break (v1 MissionLifeController#resume). Returns member_mission and notice. 403 impersonation_refused while impersonating.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        }
      },
      "/my/missions/{id}/renew" => { "post" => {
        "summary" => "« Je continue » (v1 MissionLifeController#renew): a role is renewed every six months. Screen only (403 screen_only for a token). " \
                     "Returns member_mission and notice. 403 impersonation_refused while impersonating.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/missions/{id}/handover" => { "post" => {
        "summary" => "Hand the mission over (v1 MissionLifeController#handover): my place reopens, my history stays; handover_note (2000 chars) is for the team. " \
                     "Emails the team. Screen only (403 screen_only for a token). Returns member_mission and notice. 403 impersonation_refused while impersonating.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
        "requestBody" => { "content" => { "application/json" => { "schema" => {
          "type" => "object", "properties" => { "handover_note" => { "type" => "string", "maxLength" => 2000 } }
        } } } }
      } },
      "/my/missions/{id}/assignments/{assignment_id}/remove" => { "post" => {
        "summary" => "A hub admin removes a Hero (v1 MissionLifeController#remove): reason (private, 2000 chars) is shown to admins only; in public the person « a passé le relais ». " \
                     "Screen only. 404 for a non-admin. Returns member_mission and notice. 403 impersonation_refused while impersonating.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ] + [ { "name" => "assignment_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
        "requestBody" => { "content" => { "application/json" => { "schema" => {
          "type" => "object", "properties" => { "reason" => { "type" => "string", "maxLength" => 2000 } }
        } } } }
      } },
      "/my/missions/{id}/complete" => { "post" => {
        "summary" => "A hub admin declares the mission accomplished (v1 MissionLifeController#complete): every Hero gets a thank-you email. Only an open or filled mission " \
                     "(422 mission_closed, 422 already_completed). Screen only. 404 for a non-admin. Returns member_mission and notice. 403 impersonation_refused while impersonating.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/missions/{id}/crest" => { "post" => {
        "summary" => "A hub admin has the mission crest generated, or redone, with Magnific (v1 MissionLifeController#crest). 422 crest_no_key when the key is not set (nothing starts), " \
                     "422 crest_failed (with the reason), 200 with the pending sentence when it is already being created. Screen only. 404 for a non-admin or a proposed idea. " \
                     "Returns member_mission (crest.status becomes pending) and notice. 403 impersonation_refused while impersonating.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/missions/{id}/thanks" => { "post" => {
        "summary" => "Thank a Hero of the mission (v1 HeroesTogetherController#thank): to_member_id (an active Hero, 404 otherwise; never myself, 422 invalid) and a note of 280 characters at most. " \
                     "Returns member_mission and notice. 403 impersonation_refused while impersonating.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
        "requestBody" => { "content" => { "application/json" => { "schema" => {
          "type" => "object", "required" => [ "to_member_id" ], "properties" => { "to_member_id" => { "type" => "integer" }, "note" => { "type" => "string", "maxLength" => 280 } }
        } } } }
      } },
      "/my/member_home/directory_join" => { "post" => {
        "summary" => "Join the member directory (v1 /my/directory/join): my member record becomes visible_in_directory. Returns member_home. Same origin for a session. 403 impersonation_refused while impersonating."
      } },
      "/my/member_home/directory_snooze" => { "post" => {
        "summary" => "Silence the directory invitation for a month (v1 /my/directory/snooze). Returns member_home. Same origin for a session. 403 impersonation_refused while impersonating."
      } },
      "/my/herbarium" => { "get" => {
        "summary" => "My herbarium (v1 /my/herbarium), as MySemisto::Herbarium reads it for MY member record, all hubs: one stamp per lived activity " \
                     "(Academy activities I am registered to, Food Forest Heroes missions whose engagement was accepted), and the empty circles of what comes. " \
                     "Association members only (403 not_a_member, except while impersonating); 404 no_member without a member record. " \
                     "herbarium {empty, counts {cueillis, since (year) or null, to_pick}, to_pick [stamp] (soonest first), " \
                     "years [{year, stamps [stamp]}] (newest first), activities (show « Voir mes activités »)}. " \
                     "A stamp is {key, pole (academy|heroes), title, date, year, plant, inclinaison, to_pick, link or null}."
      } },
      "/my/trainer" => { "get" => {
        "summary" => "My trainer space (v1 /my/trainer, MySemisto::TrainerController#index): the activities I lead (MySemisto::TrainerActivities, all hubs) " \
                     "and the files the Academy team shares with trainers (MySemisto::TrainerResources, per hub I train in). Association members only " \
                     "(403 not_a_member, except while impersonating); 404 no_member without a member record; 404 not_a_trainer when I lead nothing. " \
                     "Requires projecto. Read only. trainer_space {resources [{hub, folders [{title or null, items [{id, name, kind (file|link), href}]}]}], " \
                     "several_hubs, sections [{key (upcoming|past), label, count, activities [{id, name, type, status {key, label, color}, dates, sessions, " \
                     "place, confirmed, href}]}] (empty sections left out)}. A file's href is its signed download link."
      } },
      "/my/trainer/{id}" => { "get" => {
        "summary" => "One activity in my trainer space (v1 /my/trainer/{id}): an activity I lead, else 404 (never 403). Same member rules as /my/trainer. " \
                     "Requires projecto. Read only. trainer_activity {id, name, type, status, experience_href (/app/member/experience/{id}, when a " \
                     "proposal of mine was selected) or null, dates (when there is no session) or null, sessions [{id, line, title, cancelled, album_url, " \
                     "album_input}], places, seats {confirmed, hint, capacity, awaiting}, general_documents [document], session_documents [{session_id, " \
                     "label, documents}], documents_empty, trainer_tools {max_bytes, sessions} or null, cannot_upload (why not, when I am also registered) " \
                     "or null}. Documents are those of /my/activities/{id}; the gestures (deposit, removal, album) go through /my/activities/{id}/documents " \
                     "and /my/activities/{id}/sessions/{session_id}/album.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/experience" => { "get" => {
        "summary" => "Semisto Experience, member side (v1 /my/experience): the activities where a proposal of mine (an ExperienceTrainer of my " \
                     "contacts, member_id or email, all hubs) was selected, upcoming then past, my proposals under review, and my link to propose on " \
                     "another date. Association members only (403 not_a_member, except while impersonating); 404 no_member without a member record; " \
                     "404 not_a_trainer when I am no Experience trainer. Requires projecto. Read only. experience {subtitle, sections [{key (upcoming|past), " \
                     "label, sessions [{id, name, cancelled (label) or null, date, place or null, registered (upcoming only) or null, href}]}] (empty " \
                     "sections left out), pending_label, pending [{id, title, date, status}], empty (sentence when there is nothing) or null, propose [{label, href}]}."
      } },
      "/my/experience/{id}" => { "get" => {
        "summary" => "One Semisto Experience activity of mine (v1 /my/experience/{id}): {id} is the activity; 404 unless my proposal is the selected " \
                     "one (never 403). Same member rules as /my/experience. Requires projecto. Read only. experience_session {id, name, subtitle, " \
                     "cancelled_notice or null, registrants {title, gauge, below_min or null, people [{relay_id, name, messages or null, replied or null, " \
                     "write, href}] (names only, never contact details), none, privacy}, after {title, body, links [{key, label, href}]}, documents " \
                     "{title, body, label, href}, profitability (before the day, not cancelled) {title, hint, headers, rows [{key (now|min|max), label, " \
                     "revenue, costs, share}], note} or null, statement (from the day, or once cancelled) {title, status, no_rule or null, figures " \
                     "[{key, label, amount}] or null, footnote, invoice {key (invoice|volunteer), title, lines, hint}} or null, feedbacks {title, summary, " \
                     "max, items [{id, rating, comment}], privacy} (anonymous) or null, email {title, hint, subject_label, body_label, send_label, " \
                     "confirm, can_send, history_title, history [{id, subject, meta, body}]}}. Amounts are written, in euros.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/experience/{id}/email" => { "post" => {
        "summary" => "« Écrire aux inscrits » (v1 ExperienceController#email): one email per registrant through their relay (nobody sees the " \
                     "others' addresses), copy to the coordination. Screen only (403 screen_only for a token); 403 impersonation_refused while " \
                     "impersonating; 10 per hour per person (429 rate_limited with its message). 422 nobody (no registrant with an email) or " \
                     "invalid_email {message, fields}. Returns 201 {experience_session, notice}.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
        "requestBody" => { "required" => true, "content" => { "application/json" => { "schema" => {
          "type" => "object", "required" => %w[subject body],
          "properties" => { "subject" => { "type" => "string" }, "body" => { "type" => "string" } }
        } } } }
      } },
      "/my/experience/{id}/messages/{relay_id}" => {
        "get" => {
          "summary" => "The relay thread with ONE registrant of my Semisto Experience activity (v1 ExperienceController#conversation): 404 unless the " \
                       "activity is mine and the relay belongs to it and is still open (registrant active, not cancelled). Same member rules as " \
                       "/my/experience. Requires projecto. Read only. experience_conversation {id, activity_id, title, subtitle, back {label, href}, empty, " \
                       "messages [{id, direction (to_participant|to_trainer), author, date, subject or null, body, attachments (sentence) or null}] " \
                       "(the last 100, oldest first), form {title, hint, subject_label, body_label, send_label, no_email (sentence when the registrant " \
                       "has no email) or null}}. No address ever appears.",
          "parameters" => [
            { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
            { "name" => "relay_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } }
          ]
        },
        "post" => {
          "summary" => "Write to that registrant through the relay (v1 #write): they get an email without seeing my address. Screen only (403 " \
                       "screen_only for a token); 403 impersonation_refused while impersonating; 30 per hour per person (429 rate_limited). 422 " \
                       "no_email or invalid_message {message, fields}. Returns 201 {experience_conversation, notice}.",
          "parameters" => [
            { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
            { "name" => "relay_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } }
          ],
          "requestBody" => { "required" => true, "content" => { "application/json" => { "schema" => {
            "type" => "object", "required" => %w[body],
            "properties" => { "subject" => { "type" => "string" }, "body" => { "type" => "string" } }
          } } } }
        }
      },
      "/my/experience/{id}/attendance" => {
        "get" => {
          "summary" => "Attendance of my Semisto Experience activity (v1 ExperienceController#attendance): one column per session day, one row per " \
                       "active registrant (names only). 404 unless the activity is mine. Same member rules as /my/experience. Requires projecto. " \
                       "experience_attendance {activity_id, title, subtitle, back {label, href}, empty (sentence) or null, not_yet (sentence when no " \
                       "day has come) or null, people_label, entries [{id, label, long_label or null, open}], participants [{id, name, present " \
                       "[entry ids]}], count (sentence) or null, save_label}. A day opens for ticking from its date.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        },
        "put" => {
          "summary" => "Save the attendance (v1 #save_attendance): present lists the ticked boxes as \"entryId-participantId\"; every open day " \
                       "is rewritten from it (unticked means absent), days still to come are left as they are. 403 impersonation_refused while " \
                       "impersonating. Returns 200 " \
                       "{experience_attendance, notice}.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
          "requestBody" => { "required" => true, "content" => { "application/json" => { "schema" => {
            "type" => "object", "required" => %w[present],
            "properties" => { "present" => { "type" => "array", "items" => { "type" => "string" } } }
          } } } }
        }
      },
      "/my/experience/{id}/expenses" => {
        "get" => {
          "summary" => "My expenses for my Semisto Experience activity (v1 ExperienceController#expenses). 404 unless the activity is mine. Same member " \
                       "rules as /my/experience. Requires projecto. experience_expenses {activity_id, title, subtitle, back {label, href}, mine_title, " \
                       "total, none, items [{id, name, unplanned (label) or null, meta, amount, can_destroy}], destroy_label, destroy_confirm, " \
                       "planned_title, planned [label], cap_hint, form {title, planned_label, choose, options [{value, label}], name_label, " \
                       "name_placeholder, supplier_label, date_label, date_default, amount_label, document_label, unplanned_hint, submit_label}}. " \
                       "Amounts are written, in euros.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        },
        "post" => {
          "summary" => "Record an expense with its receipt (v1 #create_expense): planned_cost is the index of a planned cost of my proposal or " \
                       "\"unplanned\" (the coordination is then told by email); amount is what I paid, in euros; document is the signed_id of a " \
                       "POST /direct_uploads (an image or a PDF, 15 MB at most, not attached elsewhere). Screen only (403 screen_only for a " \
                       "token); 403 impersonation_refused while impersonating. 422 invalid_expense {message, fields (planned_cost, amount: " \
                       "missing or above 100 000 €, invoice_date: before 2000 or more than a year ahead, document, or the expense's own)}. Returns 201 " \
                       "{experience_expenses, notice}.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
          "requestBody" => { "required" => true, "content" => { "application/json" => { "schema" => {
            "type" => "object", "required" => %w[planned_cost amount document],
            "properties" => {
              "planned_cost" => { "type" => "string" }, "name" => { "type" => "string" }, "supplier" => { "type" => "string" },
              "invoice_date" => { "type" => "string", "format" => "date" }, "amount" => { "type" => "string" }, "document" => { "type" => "string" }
            }
          } } } }
        }
      },
      "/my/experience/{id}/expenses/{expense_id}" => { "delete" => {
        "summary" => "Remove one of my expenses (v1 #destroy_expense) while accounting has not processed it (status processing, no reconciled " \
                     "transaction); 422 locked otherwise; 404 for an expense that is not mine for this activity. Screen only (403 screen_only " \
                     "for a token). 403 impersonation_refused while " \
                     "impersonating. The finance journal keeps the record. Returns 200 {experience_expenses, notice}.",
        "parameters" => [
          { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
          { "name" => "expense_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } }
        ]
      } },
      "/my/activities" => { "get" => {
        "summary" => "My Academy activities, member side (v1 /my/academy), as MySemisto::AccessibleActivities reads them for MY member record, all hubs: " \
                     "activities I am registered to, that I lead, or that I was granted access to. Association members only (403 not_a_member, except " \
                     "while impersonating); 404 no_member without a member record. Requires projecto. Read only. member_activities {trainer_space " \
                     "(a path when I only lead activities and have no registration: v1 sends me to the trainer space; sections is then empty) or null, " \
                     "whatsapp_url, sections [{key (ongoing|upcoming|past), label, color, activities [card]}] (empty sections left out)}. " \
                     "A card is {id, name, type or null, status {key, label, color}, dates, sessions (label) or null, documents (label) or null, album, href (the v2 sheet)}."
      } },
      "/my/activities/{id}" => { "get" => {
        "summary" => "One Academy activity, member side (v1 /my/academy/{id}): an activity of MySemisto::AccessibleActivities, else 404 (never 403). " \
                     "Same member rules as /my/activities. Requires projecto. Read only. member_activity {id, trainer_space (a path when I only lead it: " \
                     "v1 sends me to the trainer space; nothing else is then given) or null, name, eyebrow, album_url, progress {label, percent} or null, " \
                     "registration {state, label, amounts} or null (registered only), featured session or null, sessions [session] (when more than one), " \
                     "general_documents [document], documents_empty, carpooling {can_act, mine {place, status {key, label, color}, city, postal_code, country}, " \
                     "options [{key, label, color}], countries [{code, label}], drivers and seekers {title, riders [{id, first_name, place, contactable}]}} or null " \
                     "(registered only, until the activity is past; riders are anonymised: first name and departure place, never an address), " \
                     "trainer_tools {max_bytes (per file, the smaller of the deposit and direct upload limits), sessions [{id, label}]} or null (a trainer who is not registered: the deposit, removal and album gestures), participants [{name, email, phone}] or null (only when the activity shares its directory, and never to a Bearer token), " \
                     "whatsapp_url, v1_href}. Rich text (notes_html, day_program_html, meals_html, accommodation_html) is sanitized like ActionText. A session is {id, index, topic, dates, state, pill {key, label}, notes_html, practical, album_url, album_input (the stored link, for trainer_tools only, else null), documents, feedback}; " \
                     "the featured session is {id, state, eyebrow, countdown, heading, dates, appointment, notes_html, practical, album_url, album_input, documents, feedback}. feedback is null " \
                     "(not registered, or a session not started yet), {state: open} or {state: done, rating, would_recommend, comment}. practical is " \
                     "{locations [{name, address}], day_program_html (the day's schedule), meals_html, accommodation_html, packing []} or null. A document is {id, name, meta, date, download_url}."
      } },
      "/my/activities/{id}/sessions/{session_id}/feedback" => { "post" => {
        "summary" => "My review of one session of the activity (v1 MySemisto::SessionFeedbacksController#create, rules of MySemisto::FeedbackSubmission): " \
                     "registered members only (404 otherwise), on a session of this activity that has started. 422 invalid_session, future_session, " \
                     "invalid_rating (1 to 5), recommend_required; 409 duplicate (one review per session, never edited). 403 impersonation_refused while " \
                     "impersonating. Same origin for a session. Returns 201 with member_activity (the sheet, read again) and notice.",
        "parameters" => [
          { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
          { "name" => "session_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } }
        ],
        "requestBody" => { "content" => { "application/json" => { "schema" => {
          "type" => "object", "required" => %w[rating would_recommend],
          "properties" => {
            "rating" => { "type" => "integer", "minimum" => 1, "maximum" => 5 },
            "would_recommend" => { "type" => "boolean" },
            "comment" => { "type" => "string", "maxLength" => 5000 }
          }
        } } } }
      } },
      "/my/activities/{id}/carpooling" => { "patch" => {
        "summary" => "My trip for the activity's carpooling (v1 MySemisto::CarpoolingController#update): registered members only (404 otherwise). " \
                     "Writes carpooling (none|seeking|offering, 422 invalid_option otherwise), departure_city, departure_postal_code and departure_country " \
                     "(BE, FR, LU, NL, DE, CH or empty; 422 invalid_country otherwise) on MY participant. 403 impersonation_refused while impersonating. " \
                     "Same origin for a session. Returns member_activity (the sheet, read again) and notice.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
        "requestBody" => { "content" => { "application/json" => { "schema" => {
          "type" => "object", "required" => %w[carpooling],
          "properties" => {
            "carpooling" => { "type" => "string", "enum" => %w[none seeking offering] },
            "departure_city" => { "type" => "string", "maxLength" => 100 },
            "departure_postal_code" => { "type" => "string", "maxLength" => 20 },
            "departure_country" => { "type" => "string", "enum" => [ "", "BE", "FR", "LU", "NL", "DE", "CH" ] }
          }
        } } } }
      } },
      "/my/activities/{id}/carpooling/contact" => { "post" => {
        "summary" => "Anonymous carpooling relay (v1 MySemisto::CarpoolingController#contact): sends my message by e-mail to another participant of the " \
                     "activity, whose reply comes back to me; no address goes through the API. Registered members only, from the screen only " \
                     "(403 screen_only for a Bearer token). participant_id is a rider id of the sheet's carpooling lists (offering or seeking); any " \
                     "other target (not listed, another activity, me, no e-mail) is the same 404. 422 empty_message. 429 rate_limited beyond 10 " \
                     "messages in 10 minutes. 403 impersonation_refused while impersonating. Same origin. Returns 202 with notice.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
        "requestBody" => { "content" => { "application/json" => { "schema" => {
          "type" => "object", "required" => %w[participant_id message],
          "properties" => {
            "participant_id" => { "type" => "integer" },
            "message" => { "type" => "string", "maxLength" => 5000 }
          }
        } } } }
      } },
      "/my/activities/{id}/documents" => { "post" => {
        "summary" => "A trainer's document deposit on the activity (v1 MySemisto::DocumentsController#create, rules of MySemisto::DocumentDeposit): " \
                     "only a trainer who is not registered (MySemisto::ActivityRights#can_upload?), 404 otherwise; it serves the member sheet and the " \
                     "trainer space. files are signed_id values from POST /direct_uploads (reserved by me for my current hub). session_id: a session of " \
                     "this activity, or empty for the general documents. 422 deposit_refused (no file, a file over 200 MB, a session of another activity) " \
                     "with its message; 422 invalid_signed_id or upload_incomplete; duplicate signed_id values count once, and a file already attached elsewhere is 422 upload_already_used. 403 impersonation_refused while impersonating. Same origin for a " \
                     "session. Returns 201 with count and notice; read the sheet again.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
        "requestBody" => { "content" => { "application/json" => { "schema" => {
          "type" => "object", "required" => %w[files],
          "properties" => {
            "files" => { "type" => "array", "items" => { "type" => "string" } },
            "session_id" => { "type" => "integer", "nullable" => true },
            "name" => { "type" => "string" }
          }
        } } } }
      } },
      "/my/activities/{id}/documents/{document_id}" => { "delete" => {
        "summary" => "A trainer removes a document of the activity (v1 MySemisto::DocumentsController#destroy): same rights as the deposit; " \
                     "document_id is the document id of the sheet (its recording); a document of another activity is 404. It goes to the trash. " \
                     "Returns notice.",
        "parameters" => [
          { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
          { "name" => "document_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } }
        ]
      } },
      "/my/activities/{id}/sessions/{session_id}/album" => { "patch" => {
        "summary" => "A trainer sets the photo album link of one session (v1 MySemisto::PhotoAlbumsController#update): same rights as the deposit; " \
                     "a session of another activity is 404; empty removes the link; 422 invalid_album when it is not a link. Returns notice.",
        "parameters" => [
          { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
          { "name" => "session_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } }
        ],
        "requestBody" => { "content" => { "application/json" => { "schema" => {
          "type" => "object", "properties" => { "photo_album_url" => { "type" => "string" } }
        } } } }
      } },
      "/my/directory" => { "get" => {
        "summary" => "The member directory (v1 /my/directory): members who opted in (visible_in_directory, with an email), all hubs, by name. " \
                     "Association members only (403 not_a_member, except while impersonating); 404 no_member without a member record. " \
                     "directory {stats {members, municipalities}, directory_invitation, me {id, municipality, municipality_key, position [lat, lng] or null}, " \
                     "popular [{label, number, key}] (the ten most carried skills), members [card]}. A card is {id, name, letter (A-Z or #), city, " \
                     "commune (the last part of the city: the map shows the commune, never the address), municipality_key (the commune name normalized by the server, " \
                     "the map's only grouping key), bio (plain text), skills [], color, initials, avatar_url, position [lat, lng] or null}. " \
                     "Every position (cards and moi) is the member's COMMUNE, geocoded from the commune name alone (outside any request) and rounded " \
                     "to 2 decimals; no member's coordinates enter it. No city, or a commune not geocoded yet: position null."
      } },
      "/my/directory/{id}" => { "get" => {
        "summary" => "A member's directory record (v1 /my/directory/:id): the card plus bio_html, email, phone, dialable, linkedin, " \
                     "activities [{id, name, dates, color}] (Academy activities the member took part in), semos (I can send them Semos). 404 when not in the directory.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/nursery" => { "get" => {
        "summary" => "The nursery's page for the association's members whose membership is paid (or offered) today: the latest plant list published " \
                     "in one of their hubs, and how to reach the nursery. 404 no_member without a member record; 403 not_in_good_standing when no " \
                     "membership is in order, except while impersonating. Requires projecto. nursery {list {id, name, published_on, sections [{name, " \
                     "price_note, plants [{name, variety, latin, quantity, status (available|growing), note}]}]} or null, contact {email, member {id, " \
                     "name, city, avatar_url} or null (only when in the member directory)} or null, reply_to (my email)}. Blank keys are left out of a plant."
      } },
      "/my/nursery/requests" => { "post" => {
        "summary" => "Send my request to the nursery: an e-mail to the list's contact address, which replies to me. A message, plants (the lines " \
                     "chosen in the list, as text), or both. Nothing is reserved. Screen only (403 screen_only for a Bearer token); 403 " \
                     "impersonation_refused while impersonating; 422 with message and field when empty or too long; 10 per hour.",
        "requestBody" => { "content" => { "application/json" => { "schema" => { "type" => "object", "properties" => {
          "message" => { "type" => "string" }, "plants" => { "type" => "array", "items" => { "type" => "string" } }
        } } } } }
      } },
      "/nursery/plant_list" => { "put" => {
        "summary" => "Publish the nursery's plant list for the current hub (hub admins). The whole list is sent each time; the previous ones are kept, " \
                     "members read the latest by published_on. contact_member_id (a member of the hub) links to that member's directory page. " \
                     "Answers plant_list {id, name, published_on, plants_count}; 422 invalid with message, or contact_member_not_found.",
        "requestBody" => { "content" => { "application/json" => { "schema" => {
          "type" => "object", "required" => %w[name published_on contact_email sections], "properties" => {
            "name" => { "type" => "string" }, "published_on" => { "type" => "string", "format" => "date" },
            "contact_email" => { "type" => "string" }, "contact_member_id" => { "type" => "integer" },
            "sections" => { "type" => "array", "items" => { "type" => "object", "required" => %w[name plants], "properties" => {
              "name" => { "type" => "string" }, "price_note" => { "type" => "string" },
              "plants" => { "type" => "array", "items" => { "type" => "object", "required" => %w[name status], "properties" => {
                "name" => { "type" => "string" }, "variety" => { "type" => "string" }, "latin" => { "type" => "string" },
                "quantity" => { "type" => "integer" }, "status" => { "type" => "string", "enum" => Nursery::PlantList::STATUSES },
                "note" => { "type" => "string" }
              } } }
            } } }
          }
        } } } }
      } },
      "/my/profile" => {
        "get" => {
          "summary" => "« Mon profil » (v1 /my/profile): MY member record. Requires projecto. 404 no_member without one; 403 not_a_member when it does not open " \
                       "the member portal (no membership, garden or internship invitation), except while impersonating. member_profile {id, name, first_name, " \
                       "last_name, email, phone, city, located, linkedin_url, bio_html (bold and italic only), expertise [], avatar {url, initials, color}, " \
                       "visible_in_directory, asbl_member, internship {available, status, location_missing} or null (invited people only), " \
                       "heroes {shown, status} or null (association members only)}."
        },
        "patch" => {
          "summary" => "Update my profile, as the v1 form: first_name, last_name, bio (HTML, reduced to bold and italic), email, phone, city " \
                       "(geocoded on save), linkedin_url, expertise [string], avatar (the signed_id of MY direct upload: PNG, JPEG, WebP or GIF, 5 MB at most). " \
                       "Absent keys are left alone. Answers {member_profile, notice, badge_won (true when this save completed the welcome quest)}; 422 invalid with message and fields {field: [message]}. " \
                       "Changing email (the portal login) is screen only: 403 screen_only for a Bearer token, and nothing is saved. " \
                       "Allowed while impersonating, as in v1. Same origin required with the session cookie.",
          "requestBody" => { "content" => { "application/json" => { "schema" => { "type" => "object", "properties" => {
            "first_name" => { "type" => "string" }, "last_name" => { "type" => "string" }, "bio" => { "type" => "string" },
            "email" => { "type" => "string" }, "phone" => { "type" => "string" }, "city" => { "type" => "string" },
            "linkedin_url" => { "type" => "string" }, "expertise" => { "type" => "array", "items" => { "type" => "string" } },
            "avatar" => { "type" => "string" }
          } } } } }
        }
      },
      "/my/profile/avatar" => { "delete" => {
        "summary" => "Remove my profile photo (initials show instead). Answers {member_profile, notice}."
      } },
      "/my/profile/visibility" => { "patch" => {
        "summary" => "Show me in the member directory, or not: {visible_in_directory: boolean}. Answers {member_profile, notice}.",
        "requestBody" => { "content" => { "application/json" => { "schema" => { "type" => "object", "required" => [ "visible_in_directory" ],
                                                                               "properties" => { "visible_in_directory" => { "type" => "boolean" } } } } } }
      } },
      "/my/profile/internship" => { "patch" => {
        "summary" => "Available for a Design Labs internship, or not: {available: boolean}. Only for a person a hub invited (403 not_invited); " \
                     "the model requires a location (422 invalid with its message). Answers {member_profile, notice}.",
        "requestBody" => { "content" => { "application/json" => { "schema" => { "type" => "object", "required" => [ "available" ],
                                                                               "properties" => { "available" => { "type" => "boolean" } } } } } }
      } },
      "/my/profile/heroes" => { "patch" => {
        "summary" => "Show my first name in « Qui a semé » (Food Forest Heroes), or count without it: {shown: boolean}. " \
                     "Association members only (403 not_a_member). Answers {member_profile, notice}.",
        "requestBody" => { "content" => { "application/json" => { "schema" => { "type" => "object", "required" => [ "shown" ],
                                                                               "properties" => { "shown" => { "type" => "boolean" } } } } } }
      } },
      "/my/session" => { "delete" => {
        "summary" => "« Me déconnecter » (v1 DELETE /my/logout): signs out of the member portal and, outside impersonation, closes this " \
                     "browser's app session too. Answers {redirect} (the portal's login page). Screen only: 403 screen_only for a Bearer token."
      } },
      "/my/news/{id}" => { "get" => {
        "summary" => "A « Nouvelle du mois » in full (v1 /my/news/{id}): id, title, published_on, byline (date and author, as the screen " \
                     "writes it), body_html. Only the monthly news of the headquarters of the hubs the bearer is a member of, 404 not_found " \
                     "otherwise. Requires projecto. Read only.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/welcome" => { "get" => {
        "summary" => "The welcome tour of a newcomer (v1 /welcome/projects and /welcome/tour/{step}), read from the bearer's current hub: " \
                     "person {id, name, first_name}, projects [{id, name, pole {label, color} or null}] (the ones open to the bearer), " \
                     "nova {name, projects_count, skills [titles]}, tools {project {id, name} or null, items [{id, kind, name}]} (the dock of " \
                     "the bearer's richest project, with the hub's own names), meeting_types [{id, name}]. 404 not_found while the hub's welcome " \
                     "screen is off. Requires projecto. Read only."
      } },
      "/my/membership" => { "get" => {
        "summary" => "« Mon adhésion » (v1 /my/membership), the third tab of « Mon profil ». Requires projecto. Association members only " \
                     "(403 not_a_member, except while impersonating); 404 no_member. member_membership {enrollments [{id, hub (named only when " \
                     "there are several) or null, type (adherent|effectif), type_label, joined_on, effectif_since, fee (the fee's standing, in words), " \
                     "pay {url, label} or null (the payment page of the pending fee; screen only: always null for a Bearer token), " \
                     "full_member_request {pending (text) or null} or null (null for an effectif)}], assemblies [{id, date, title, documents, url}] " \
                     "(the general assemblies of my effectif periods; url opens the portal page), can_request (false while impersonating)}."
      } },
      "/my/assemblies/{id}" => { "get" => {
        "summary" => "A general assembly of the Espace Membre (v1 /my/assemblies/:id). Requires projecto. Association members only " \
                     "(403 not_a_member, except while impersonating); 404 no_member. Read only: no registration, proxy or vote here, so no screen-only gesture. " \
                     "404 not_found for an assembly outside my effectif periods or another hub's. member_assembly {id, date, held_on (ISO), upcoming, " \
                     "title or null, notes (agenda) or null, documents [{id, filename, content_type, byte_size, download_url}]}.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/membership/full_member_request" => { "post" => {
        "summary" => "Ask to become a full member (member effectif), decided at the next general assembly: {enrollment_id, motivation (optional)}. " \
                     "Sends the confirmation e-mail and alerts the hub's admins, as v1. Screen only (403 screen_only for a Bearer token); " \
                     "403 impersonation_refused while impersonating; 404 not_found for an enrollment that is not mine; 422 already_effectif " \
                     "or request_pending, with message; 422 invalid with fields.motivation beyond #{FullMemberRequest::MOTIVATION_MAX} characters. " \
                     "Answers {member_membership, notice}.",
        "requestBody" => { "content" => { "application/json" => { "schema" => { "type" => "object", "required" => [ "enrollment_id" ], "properties" => {
          "enrollment_id" => { "type" => "integer" }, "motivation" => { "type" => "string" }
        } } } } }
      } },
      "/my/card" => {
        "get" => {
          "summary" => "« Ma carte de membre » (v1 /my/card). Requires projecto. Association members only (403 not_a_member, except while impersonating); " \
                       "404 no_member. member_card {name, initials, color, avatar_url, plant, fruit, sentence, show_stamps, show_semos, status, since, number, " \
                       "hubs [], valid, semos (only when my Semos wallet is open) or null, qr_svg (to my directory record, only when I am in the directory) or null, " \
                       "stamps [{pole, label}], choices {plants [{key, label}], fruits [{key, label}], max_sentence}, can_edit}."
        },
        "patch" => {
          "summary" => "Make the card mine: card_plant, card_fruit, card_phrase (#{MySemisto::MemberCard::MAX_SENTENCE} characters at most), " \
                       "card_show_stamps, card_show_semos (booleans). Answers {member_card, notice}; 422 invalid with fields; " \
                       "403 impersonation_refused while impersonating, as in v1.",
          "requestBody" => { "content" => { "application/json" => { "schema" => { "type" => "object", "properties" => {
            "card_plant" => { "type" => "string", "enum" => MySemisto::MemberCard::PLANTS },
            "card_fruit" => { "type" => "string", "enum" => MySemisto::MemberCard::FRUITS },
            "card_phrase" => { "type" => "string" },
            "card_show_stamps" => { "type" => "boolean" }, "card_show_semos" => { "type" => "boolean" }
          } } } } }
        }
      },
      "/my/activity" => { "get" => {
        "summary" => "« Mon activité », as the v1 screen reads it (#742): MY events in the current hub, project access honoured " \
                     "(Event.visible_to), slices of #{MyActivity::PAGE_LIMIT}, consecutive creations folded into a batch. " \
                     "q filters on the item's title or the project's name. Requires projecto. Read only. " \
                     "days [{date, today, more_available (continuation of the previous slice's last day), silence, " \
                     "entries [{id, at, hour, sentence, context, excerpt, link {app|v1} or null, elements [{id, title, checkmark, link}]}]}] " \
                     "(trashed items left out), more_available {cursor_at, cursor_id, after_day} or null: pass them back, with the same q, for the next slice.",
        "parameters" => [
          { "name" => "q", "in" => "query", "schema" => { "type" => "string" } },
          { "name" => "cursor_at", "in" => "query", "schema" => { "type" => "string", "format" => "date-time" } },
          { "name" => "cursor_id", "in" => "query", "schema" => { "type" => "integer" } },
          { "name" => "after_day", "in" => "query", "schema" => { "type" => "string", "format" => "date" } }
        ]
      } },
      "/my/hub/activity" => { "get" => {
        "summary" => "The hub activity feed, as the v1 Activity screen reads it (feed and page): same engine as the project tab " \
                     "(Event.visible_to: the current hub, project access honoured; slices of #{::ActivityController::PAGE_LIMIT} events, " \
                     "days with silence, folds and timesheet summary). Filters: project_id, person_id (a member of the hub, anyone else is " \
                     "ignored), q (item title, project name or actor name). Requires projecto. Read only. " \
                     "filters {project_id, person_id, q} (as applied), projects [{id, name, pole}] and people [{id, name}] (the choices of the two filters: " \
                     "the projects I can read, the members of the hub), days [{date, more_available, silence, active, people, clocking, " \
                     "projects [{id, name, pole, starred (the project is starred by the reader, as the v1 star on the project pill), rows [as the project tab: genre, id, text|title, type, digest, actor|actors, recording_id, link {app|v1}]}]}] " \
                     "(trashed items left out), more_available {cursor_at, cursor_id, after_day} or null: pass them back, with the same filters, for the next slice.",
        "parameters" => [
          { "name" => "project_id", "in" => "query", "schema" => { "type" => "integer" } },
          { "name" => "person_id", "in" => "query", "schema" => { "type" => "integer" } },
          { "name" => "q", "in" => "query", "schema" => { "type" => "string" } },
          { "name" => "cursor_at", "in" => "query", "schema" => { "type" => "string", "format" => "date-time" } },
          { "name" => "cursor_id", "in" => "query", "schema" => { "type" => "integer" } },
          { "name" => "after_day", "in" => "query", "schema" => { "type" => "string", "format" => "date" } }
        ]
      } },
      "/my/hub/essentials" => { "get" => {
        "summary" => "The essentials of a period for the hub (« L'essentiel », v1 activity#index): published messages, events held, completed tasks by project, hours by person. Same calculation as the screen (Reports::ActivityDigest, current hub, project access honoured by Recording.visible_to). Filters: period (7, 14 or 30 days, 7 otherwise), project_id (a project I can read, anything else is ignored), person_id (a member of the hub, anyone else is ignored). Requires projecto. Read only. "\
                     "hub_essentiel: essentiel shape: periode (7|14|30), periods, from, until (dates), empty, counts {messages, events, tasks, hours, hours_label, people_hours}, max_tasks_per_project, messages [{recording_id, title, author, date, excerpt, comments, project {id, name, pole}, link {app|v1}}], events [{recording_id, title, date, all_day, start, finish, location, project, people, attendees (true: who attended, false: who was invited), link}], tasks [{project, tasks [{recording_id, title, finished_on, by, link}]}], hours [{person, hours, hours_label, projects [{id, name, hours, hours_label}]}]. Plus filtres {project_id, person_id} (as applied), projects [{id, name, pole}] and people [{id, name}] (the choices of the filters).",
        "parameters" => [
          { "name" => "period", "in" => "query", "schema" => { "type" => "integer", "enum" => [ 7, 14, 30 ] } },
          { "name" => "project_id", "in" => "query", "schema" => { "type" => "integer" } },
          { "name" => "person_id", "in" => "query", "schema" => { "type" => "integer" } }
        ]
      } },
      "/my/everything" => { "get" => {
        "summary" => "« Tout », the launcher of the v1 « La totale » (#772): the four screens (messages, files, tasks, comments) " \
                     "with their title and subtitle. Requires projecto. Read only. everything {screens [{key, title, subtitle}]}."
      } },
      "/my/everything/{screen}" => { "get" => {
        "summary" => "One « Tout » screen, as the v1 /everything/{screen} reads it: up to #{EverythingView::PER_GROUP_LIMIT} items of the current hub " \
                     "visible to me (Recording.visible_to), newest first, optionally only one person's (person_id, a person of the hub; " \
                     "anyone else is ignored). messages = Message + InboxForward, files = Document + Upload + CloudLink, " \
                     "tasks = Todo + Card, comments = Comment + Answer. Requires projecto. Read only. everything_screen {key, title, subtitle, " \
                     "limit, person_id, people [{id, name}], items [{id, type, type_label, title, project {id, name}, holder, creator {id, name}, " \
                     "created_at, completed (tasks only), excerpt (messages and comments), link {app|v1}, and as the v1 row shows: " \
                     "tasks and cards assignees [{id, name}], due_on, comments_count, subtasks {total, done} or null; " \
                     "messages category, comments_count}]}. A to-do opens in the app only inside a project's todoset, " \
                     "otherwise (a card's subtask, a retro action) in v1.",
        "parameters" => [
          { "name" => "screen", "in" => "path", "required" => true, "schema" => { "type" => "string", "enum" => EverythingView::KEYS } },
          { "name" => "person_id", "in" => "query", "schema" => { "type" => "integer" } }
        ]
      } },
      "/my/boosts" => { "get" => {
        "summary" => "« Mes boosts », as the v1 /boosts reads it (ISC-188, #1040): the boosts OTHERS gave on what I created in the " \
                     "current hub (my visible recordings, my chat lines, my ping messages), newest day first, one card per boosted item. " \
                     "Requires projecto. Read only. my_boosts {notify (the « every 3 hours » setting), days [{date, label, cards [{key, " \
                     "type_label, title, excerpt, link {app|v1} or null (trashed), boosts [{id, content, booster {id, name}, created_at}]}]}]}."
      } },
      "/my/boosts/notifications" => { "patch" => {
        "summary" => "Turns the « notify me of new boosts every 3 hours » setting on or off (ISC-189). Never real time: at most one " \
                     "notice per 3-hour window. Requires projecto. my_boosts_notifications {enabled}.",
        "requestBody" => { "content" => { "application/json" => { "schema" => {
          "type" => "object", "required" => [ "enabled" ], "properties" => { "enabled" => { "type" => "boolean" } }
        } } } }
      } },
      "/my/projects/{project_id}/reporting/design" => { "get" => {
        "summary" => "The report of a DESIGN project, as the v1 Reporting tab shows it (Financio::ProjectReport, amounts excl. VAT). " \
                     "Resolved in the project's own hub (one of mine) with v1's rule, readable_in_hub; 404 for any other kind of project, " \
                     "trash, template, or a project not mine when my membership reads « Ses projets ». Requires projecto, checked before the " \
                     "lookup. projet {id, name, hub_id, internal, can_write (the quote amount and « Projet interne » are written through " \
                     "PATCH /projects/{id}, design_quote_euros and design_kind), entered_quote_cents}, money {offer {source (designer|terranova|manual), " \
                     "cents, version, accepted_on, url, min_hours, max_hours} or null, quote_cents, invoice_cents, collected_cents, " \
                     "attached_revenues, revenues_count, contribution_cents, contribution_rate, prestations_cents, alert {level (watch|loss), " \
                     "percentage, expenses_cents, quote_cents} or null, expenses_cents, expenses [{id, name, supplier, date, note, amount_cents}], " \
                     "base_margin_cents, margin_cents (null without quote nor linked revenue)}, time {hours {billable, beyond_package, semos, total}, " \
                     "planned_share, per_hour_cents, reference_rate_cents, beyond_package_value_cents, by_person, by_phase, by_month " \
                     "[{label, billable, beyond_package, semos, total}] (month label AAAA-MM)}.",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/notifications" => { "get" => { "summary" => "« Pour toi », all hubs merged: is_yours (mentions, comments, messages, assignments, check-ins, unread) and has_news (other unread of the last 7 days), one line per thread, messaging, boosts, reminders and event created/updated left out." } },
      "/my/notifications/history" => { "get" => { "summary" => "The notification history of the current hub (v1 notifications#index): notifications_history {hub {id, name}, news (unread), previous (read), 100 each, newest first; one line per notification {id, ids, kind, sentence, complement, actors, actors_total, title, recording_id, project, hub_id, created_at, read, group (project key), arretable, hint (small text under the line: transcript cause or gesture, meeting topics invite; null otherwise), brief ({sentence, url} of the J-5 meeting reminder, url = the event agenda anchor; null otherwise)}}. Mine only, this hub only (plus hub-less ones), messaging left out. Gestures: POST /notifications/{id}/read (read=0 to mark unread), POST /notifications/read_all (group=<key> for one project), DELETE /recordings/{id}/subscription (stop)." } },
      "/my/search" => {
        "get" => {
          "summary" => "Search, all hubs merged (or one, hub_id): same index and same access rule as the v1 screen, hub by hub (visible_to, active). " \
                       "Facets tool (messages|todos|cards|files|events|checkins|chats|comments), sort (best_match|most_recent), " \
                       "period (last_12_months|all_time), person (an author among the people of the searched hubs; unknown: ignored, ignored_person), " \
                       "without_chats (hide chats and direct messages), archived (include archived items), projects (project ids, comma separated or repeated, " \
                       "20 at most; scope=current with project=<id> is the v1 current-project scope and replaces projects). " \
                       "Returns my_search {q, tool, sort_order, period, person, ignored_person, without_chats, archives, hub_id, projects [{id, name}] (the retained project filter), hubs, tools, " \
                       "results (every line carries hub_id, plus evenement (start, all day) and task (done, assignees); 100 at most, truncated beyond), " \
                       "found_projects [{id, name, hub_id}] (visible projects whose name contains q), conversations [{kind (chat|ping), label, excerpt (segments), author, date, location, url (the Messagerie), hub_id}] " \
                       "(chat lines and direct messages I can read, 50 at most, newest first; none with without_chats, with an outil other than chats, and no direct message when projets is set), " \
                       "contacts [{id, name, email, hub_id}] (20 per hub), facets {people [{id, name}], projects [{id, name, hub_id}]}}. " \
                       "Projects and contacts ignore the other filters, as in v1. Requires projecto; q capped at 200 chars; an empty q returns no line.",
          "parameters" => [
            { "name" => "q", "in" => "query", "schema" => { "type" => "string" } },
            { "name" => "tool", "in" => "query", "schema" => { "type" => "string", "enum" => SearchController::TOOL_FACETS.keys } },
            { "name" => "sort", "in" => "query", "schema" => { "type" => "string", "enum" => SearchController::SORTS } },
            { "name" => "period", "in" => "query", "schema" => { "type" => "string", "enum" => SearchController::TIME_RANGES } },
            { "name" => "person", "in" => "query", "schema" => { "type" => "integer" } },
            { "name" => "without_chats", "in" => "query", "schema" => { "type" => "boolean" } },
            { "name" => "archived", "in" => "query", "schema" => { "type" => "boolean" } },
            { "name" => "projects", "in" => "query", "schema" => { "type" => "string" } },
            { "name" => "scope", "in" => "query", "schema" => { "type" => "string", "enum" => %w[current] } },
            { "name" => "project", "in" => "query", "schema" => { "type" => "integer" } },
            { "name" => "hub_id", "in" => "query", "schema" => { "type" => "integer" } }
          ]
        }
      },
      # v2 : la liste de la lentille Contacts (lentille contacto).
      "/my/contacts" => { "get" => {
        "summary" => "The Contacts list in the current hub, with the rules of the v1 /contacto/contacts screen. Requires contacto " \
                     "(the bearer's lens grant in this hub; 403 insufficient_scope otherwise). contacts_list {type (person|organisation), " \
                     "filters {q, tag_id, access, sort_order, direction}, labels [{id, name}] (the hub tags), total, page, pages, per_page (60), export_max (the CSV export cap), " \
                     "other_family (matches of the search in the other family, null without q), admin, links {new_item (v2 form), duplicates (v2), merging (v2)}, " \
                     "rows [{id, name, initials, organisation, row (e-mail, else phone), url (the v2 card /app/contacts/{id}), organisations [names], labels [names], " \
                     "logo_url, site, city, people (number of linked people) (organisations only, else null), access (hub admins and persons only: membre|promote|without_email, else null), last_visit, never_came, updated}]}.",
        "parameters" => [
          { "name" => "type", "in" => "query", "required" => false, "schema" => { "type" => "string", "enum" => %w[person organisation] } },
          { "name" => "q", "in" => "query", "required" => false, "description" => "Search in every field (the Academy search).", "schema" => { "type" => "string" } },
          { "name" => "tag_id", "in" => "query", "required" => false, "description" => "A tag of this hub.", "schema" => { "type" => "integer" } },
          { "name" => "access", "in" => "query", "required" => false, "description" => "Persons only: on = ASBL member, off = the rest.", "schema" => { "type" => "string", "enum" => %w[on off] } },
          { "name" => "sort", "in" => "query", "required" => false, "schema" => { "type" => "string", "enum" => %w[name updated] } },
          { "name" => "direction", "in" => "query", "required" => false, "schema" => { "type" => "string", "enum" => %w[asc desc] } },
          { "name" => "page", "in" => "query", "required" => false, "schema" => { "type" => "integer" } }
        ]
        },
        "post" => {
        "summary" => "Create a contact, as the v1 Contacto form: contact {kind, organisation_name, first_name, last_name, email, phone, vat_number, street, postal_code, " \
                     "city, country, linkedin_url, website_url, region, internship_invited, send_internship_invitation, notes (HTML), tag_list (comma separated)}. Requires contacto. " \
                     "201 with contact {id, name, url} and message; 422 invalid with messages and fields.",
        "requestBody" => { "content" => { "application/json" => { "schema" => { "type" => "object", "properties" => { "contact" => { "type" => "object" } }, "required" => [ "contact" ] } } } }
        }
      },
      "/my/contacts/export" => { "get" => {
        "summary" => "The same filtered list as GET /my/contacts, every page, as a CSV file (UTF-8 BOM, « ; » separator): Nom, E-mail, Téléphone, " \
                     "Organisations (persons), Site web (organisations), Étiquettes, Accès My Semisto and Dernière connexion (persons; the access cell is empty for non admins), Mise à jour. " \
                     "Requires contacto, as the list. Refused (422 export_trop_grand) beyond export_max rows (10 000, given by the list): " \
                     "narrow the filter. 10 exports per minute per person (429 rate_limited).",
        "parameters" => [
          { "name" => "type", "in" => "query", "required" => false, "schema" => { "type" => "string", "enum" => %w[person organisation] } },
          { "name" => "q", "in" => "query", "required" => false, "description" => "Search in every field (the Academy search).", "schema" => { "type" => "string" } },
          { "name" => "tag_id", "in" => "query", "required" => false, "description" => "A tag of this hub.", "schema" => { "type" => "integer" } },
          { "name" => "access", "in" => "query", "required" => false, "description" => "Persons only: on = ASBL member, off = the rest.", "schema" => { "type" => "string", "enum" => %w[on off] } },
          { "name" => "sort", "in" => "query", "required" => false, "schema" => { "type" => "string", "enum" => %w[name updated] } },
          { "name" => "direction", "in" => "query", "required" => false, "schema" => { "type" => "string", "enum" => %w[asc desc] } }
        ],
        "responses" => { "200" => { "description" => "The CSV file.", "content" => { "text/csv" => { "schema" => { "type" => "string" } } } } }
      } },
      # v2 (C2) : la fiche d'un contact dans la lentille Contacts, son formulaire, ses gestes.
      "/my/contacts/{id}" => {
        "get" => {
          "summary" => "One contact's card in the Contacts lens, as the v1 /contacto/contacts/{id} screen reads it. Requires contacto " \
                       "(403 insufficient_scope otherwise); 404 for a contact of another hub. contacts_record {contact {id, name, initials, organisation, email, " \
                       "other_emails [{id, email}], phone, vat, linkedin (people only, http(s) only), site, logo_url, searchable_logo (organisations only: its website, its logo, and whether there is a website or an own e-mail domain to search it on), region (people only), last_visit {le, label} or null, stage, membership_declined, " \
                       "labels, linked {title, contacts [{id, name, url, logo_url}]}, notes_html (sanitized) or null}, links {edit (v2), merging (v2, this record preselected)}, access_tab (true for a person when the reader is a hub admin: GET /my/contacts/{id}/access), " \
                       "academy {followed, led} (as GET /my/academy/contacts/{id} historique) only when the bearer also has academio and there is some, else null; " \
                       "bookmarked (by the caller), commentable, comments [{id, author {id, name}, created_on, body_html}], activity [{id, actor, action, le}] (20 latest)}.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        },
        "patch" => {
          "summary" => "Update a contact, as the v1 Contacto edit form: contact {the POST /my/contacts fields, plus organisation_ids (people only; empty list unlinks all) " \
                       "and new_organisation_names (comma separated, created in the hub)}. Requires contacto; 404 for another hub. All or nothing. " \
                       "200 with contact {id, name, url} and message; 422 invalid with messages and fields {field: [messages]}.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        },
        "delete" => {
          "summary" => "Delete a contact, as the v1 « Supprimer » (Contact#destroy, not the trash). Requires contacto; 404 for another hub. 200 with message.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        }
      },
      "/my/contacts/{id}/edit" => { "get" => {
        "summary" => "The edit form of a contact (v1 /contacto/contacts/{id}/edit). Requires contacto; 404 for another hub. contacts_form {title, return_to {label, url}, " \
                     "contact_id, field_values {kind, organisation_name, first_name, last_name, email, phone, tag_list, vat_number, street, postal_code, city, country, " \
                     "linkedin_url, website_url, region, internship_invited, send_internship_invitation (false)}, notes_html, notes_editable (false when the notes hold something other than files), notes_source_html " \
                     "(the notes with their files as <action-text-attachment sgid>, sent back by PATCH /my/contacts/{id}), organisations [{id, name}] and linked_organisations (people only), " \
                     "hub_labels, edition_v1}.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/contacts/new" => { "get" => {
        "summary" => "What the « Nouveau contact » form opens with (v1 /contacto/contacts/new). Requires contacto. contacts_form {title, return_to, " \
                     "values {kind, organisation_name, first_name, last_name, email, phone, tag_list}, hub_labels, notes_html}.",
        "parameters" => [ { "name" => "kind", "in" => "query", "required" => false, "schema" => { "type" => "string", "enum" => %w[person organisation] } } ]
      } },
      "/my/contacts/{id}/emails/{email_id}" => { "delete" => {
        "summary" => "Remove another address of a contact (other_emails on its card). The main one is edited with the card. Requires contacto; 404 for another hub. 204.",
        "parameters" => %w[id email_id].map { |name| { "name" => name, "in" => "path", "required" => true, "schema" => { "type" => "integer" } } }
      } },
      "/my/contacts/{id}/bookmark" => {
        "post" => { "summary" => "Bookmark a contact (idempotent), for the caller only; listed by GET /my/bookmarks. Requires contacto; 404 for another hub. 201 {bookmarked}.",
                    "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ] },
        "delete" => { "summary" => "Remove YOUR bookmark from a contact. Requires contacto. 200 {bookmarked}.",
                      "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ] }
      },
      "/my/contacts/{id}/comments" => { "post" => {
        "summary" => "Comment on a contact's card, as the v1 « Commenter » (Recording#comment!, @mentions notified). Requires contacto; 404 for another hub. " \
                     "body (HTML) required, 422 invalid when empty. 201 with commentaire {id, author, created_on, body_html} and message.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
        "requestBody" => { "content" => { "application/json" => { "schema" => { "type" => "object", "properties" => { "body" => { "type" => "string" } }, "required" => [ "body" ] } } } }
      } },
      "/my/contacts/{id}/access" => { "get" => {
        "summary" => "The Accès tab of a contact's card: who this PERSON is in this hub. Hub ADMINS only (403 forbidden), requires contacto; 404 for a " \
                     "contact of another hub, 422 person_only for an organisation. contact_access {contact {id, name, first_name}, my_semisto {state: membre, " \
                     "promote or without_email; promote with POST /contacto/contacts/{id}/portal_access}, account (an account found through the linked " \
                     "member or the e-mail), hub {id, name, active, and when active membership_id, user_id, role, projects_access (own|all: " \
                     "/my/hub/settings/people/{membership_id}/projects_access), only_admin, me, lenses (governed by this hub)}, " \
                     "lenses [{key, label}] (the ones a hub admin manages: /my/hub/settings/people/{membership_id}/lenses), projects [{id, name, url, " \
                     "archive, role (admin|member: /my/hub/settings/projects/{id}/members/{user_id}/role), last_human, groups}], addable_projects [{id, name}] (every active project of the hub), enable {possible, new_account}, " \
                     "impersonation {possible, mode (team|member), partielle}, sees {member_space, application, admin, projects, readable_projects, lenses}}. Role and leaving the hub: " \
                     "/hub_settings/people/{membership_id}; login link: /my/hub/settings/people/{membership_id}/login-link.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/contacts/{id}/access/hub" => { "post" => {
        "summary" => "Make the person active in the hub (a membership), by the Réglages invite gesture: an existing account joins without an e-mail; " \
                     "without one, an account is created and invited. 422 email_required. 201 {contact_access, invitee}. Hub ADMINS only, requires contacto.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/contacts/{id}/access/projects" => { "post" => {
        "summary" => "Add the person to an active project of the hub, even one the admin is not a member of. 422 not_in_hub when the person is not " \
                     "active in the hub; 404 for a project of another hub. 201 {contact_access}. Hub ADMINS only, requires contacto.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "project_id", "in" => "query", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/contacts/{id}/access/projects/{project_id}" => { "delete" => {
        "summary" => "Remove the person from a project of the hub, with the guards of DELETE /projects/{id}/people: 422 last_member (a project never " \
                     "stays without a human), 422 carried_by_groups {groups}, 404 not_a_member. 200 {contact_access}. Hub ADMINS only, requires contacto.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/contacts/{id}/access/impersonation" => { "post" => {
        "summary" => "Open My Semisto as this person. A person ACTIVE in the hub, for a superadmin: the team impersonation (same as POST " \
                     "/network/impersonations, switches this browser's session) → 201 {mode: team, redirect, message}, 409 already_impersonating. " \
                     "Otherwise the member space (v1 impersonate): a 5-minute impersonation token for the LINKED member → 201 {mode: member, url, " \
                     "expires_in}. Both write an Event my_semisto.impersonated on the contact. An authentication door: only from the screen's session, " \
                     "403 screen_only for a Bearer token; 422 impersonation_unavailable without an e-mail or a linked member. Hub ADMINS only, requires contacto.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/contacts/vat" => { "get" => {
        "summary" => "What a VAT number says about a company, to fill the contact form while typing (v1 /vat_lookup). Requires contacto. vat_lookup as " \
                     "GET /my/academy/contacts/vat. 422 invalid_vat_number; 429 rate_limited beyond 30 lookups a minute per person.",
        "parameters" => [ { "name" => "number", "in" => "query", "required" => true, "schema" => { "type" => "string" } } ]
      } },
      # v2 (C3) : les doublons et la fusion de contacts (lentille contacto).
      "/my/contacts/duplicates" => { "get" => {
        "summary" => "The probable duplicate groups of the current hub (ContactDoublons: same e-mail, same name ignoring case, accents and order, " \
                     "same phone digits, same VAT number, same company name without its legal form; same kind only; demo records excluded). " \
                     "Requires contacto (403 insufficient_scope otherwise). contacts_duplicates {total, groups [{key, type (person|organisation), " \
                     "reasons [{key, label}], proposed_id (the record the v1 screen proposed to keep), records [{id, name, initials, organisation, email, phone, vat, created_on, url (the v1 record), gate [what the record carries, as labels], weight}]}]}."
      } },
      "/my/contacts/merge" => {
        "get" => {
          "summary" => "Choose and compare records to merge, as the v1 /contacto/merges/new screen. Without contact_id: the hub records " \
                       "(search q, first 60 by name, demo excluded). With contact_id (a record of this hub, 404 otherwise): losing (the record " \
                       "that will be absorbed, with transfer {registrations, labels, links}), suggestions (the other records of its duplicate group) " \
                       "and candidates (other records of the same kind, search q, first 60). contacts_merge {duplicate_groups, q, losing, suggestions, " \
                       "candidates, total}; every record is {id, name, initials, organisation, email, phone, vat, created_on, url (the v1 record), gate [what the record carries, as labels], weight}. Requires contacto.",
          "parameters" => [
            { "name" => "contact_id", "in" => "query", "required" => false, "schema" => { "type" => "integer" } },
            { "name" => "q", "in" => "query", "required" => false, "description" => "Search in every field (the Academy search).", "schema" => { "type" => "string" } }
          ]
        },
        "post" => {
          "summary" => "Merge: the kept record absorbs each listed record (Contact#merge_into!: registrations, accounting pieces, sales, designs, " \
                       "feedbacks, tags, links, meeting voices, funded subsidies, Academy roles (project access and facilitators, session facilitators, " \
                       "training type trainers), and the comments, subscribers, boosts, bookmarks and incoming references of its record move to the " \
                       "kept record; its blank fields are filled, a different e-mail, phone or member goes to its notes; the absorbed records are deleted). All or nothing, IRREVERSIBLE: " \
                       "confirm before calling. Every record must belong to the current hub (404 otherwise). 422 nothing_to_merge (no other record), " \
                       "422 merge_refused (different kinds). Answers {message, absorbed [names], kept {id, name, initials, organisation, email, phone, vat, created_on, url (the v1 record), gate [what the record carries, as labels], weight}}. Requires contacto; " \
                       "a session cookie must come from the same origin.",
          "requestBody" => { "required" => true, "content" => { "application/json" => { "schema" => {
            "type" => "object", "required" => %w[keep_id absorbed_ids],
            "properties" => {
              "keep_id" => { "type" => "integer", "description" => "The record that stays." },
              "absorbed_ids" => { "type" => "array", "items" => { "type" => "integer" }, "description" => "The records merged into it, then deleted." }
            }
          } } } }
        }
      },
      # v2 : l'accueil « Activités » de l'Academy (lentille academio).
      "/my/academy/activities" => { "get" => {
        "summary" => "The Academy « Activités » home in the current hub, as the v1 /academio/activities screen reads it. Requires academio " \
                     "(the bearer's lens grant in this hub; 403 insufficient_scope otherwise). " \
                     "tabs and subtabs [{key, label, url}] (the lens tabs; url is the v2 screen when it exists, the v1 one otherwise), " \
                     "actions {add_activity, add_type} (v2 urls), " \
                     "upcoming (sessions not done nor cancelled, by first day) and past (done or cancelled, latest first): " \
                     "[{id, name, url (the v2 session page /app/academy/sessions/{list id}, else the v1 project), type {id, name} or null, color, from, until (from its dated sessions, else the record), " \
                     "status, canceled, location (unique place names from dated sessions in chronological order, joined with « · »; a séance's location, else its meeting point, else the activity's training location; video URLs become « En visio »), " \
                     "registrants (registered and confirmed), capacity (max participants, else the sum of category quotas, else null = unlimited), " \
                     "workflow {state (a_lancer|in_progress|finished), phase, phase_label, next_one {title, due_date} or null, to_process} or null}]; " \
                     "only academy projects the bearer can access. this_week {total, due_dates [{id, title, kind, kind_label, due_date, overdue, session, url}] (8 at most)}: " \
                     "what the workflows expect within seven days, late ones included. " \
                     "overdue_due_dates [{id (participant recording), name, session, color, url (the session row with Encaisser open), delay}]: registrations of visible, non-cancelled sessions with an overdue payment-plan installment, oldest first; retard as in a session row. " \
                     "timeline {start (YYYY-MM), finish, previous, following (three months back and forth), month (ten first days), phases [{key, label}], " \
                     "rows [{name, url, color, class_sessions [{id, session_id, session, type, url, color, from, until, start, finish, all_day, session_from, session_to, location, " \
                     "facilitators, registrants, capacity, workflow, conflicts (sentences)}]}] (one line per activity type, else per session; dated, not cancelled, visible to the bearer), " \
                     "holidays [{from, until, label}]}.",
        "parameters" => [ { "name" => "start", "in" => "query", "required" => false, "description" => "First month of the ten-month frise, YYYY-MM; the current month when absent or unreadable.",
                            "schema" => { "type" => "string", "pattern" => "^\\d{4}-\\d{2}$" } } ]
      } },
      # v2 : l'accueil d'Administratif (lentille administratio).
      "/my/administration/home" => { "get" => {
        "summary" => "The Administratif home in the current hub, with the numbers of the v1 /administratio/overview screen. Requires administratio " \
                     "(the bearer's lens grant in this hub; 403 insufficient_scope otherwise). administration_home {context {structures [{id, name}], " \
                     "structure (the chosen one or null), fiscal_year (year, or null for all), fiscal_years [{year, closing}], admin}, " \
                     "bar {home, groups [{key, label, entries [{key, label, url, badge}]}], settings} (the section bar; urls keep exercice and structure), " \
                     "period {label, year, quarter {key, label} or null, active (fiscal_year|quarter)}, " \
                     "indicateurs {compared_year, revenues and expenses {cents, gap (% vs the same span last year, or null), series}, " \
                     "result {cents, shared_pot_cents, series}, cash_register {cents, until, series, url}}, empty, " \
                     "en_suspens {to_pay, to_collect: {title, total_cents, number, being_processed, overdue, overdue_cents, url, other, records [...]}} or null, " \
                     "to_process {total, rows [{key, label, hint, tone, number, amount_cents, url}]} or null, due_dates [{key, date, title, detail, days, url}], " \
                     "recent {revenues, expenses: {url, records [{id, label, date, detail, amount_cents, url}]}} or null. " \
                     "A session request remembers the exercice for the v1 screens, as they do.",
        "parameters" => [
          { "name" => "structure_id", "in" => "query", "required" => false, "description" => "A structure of this hub; any other id selects none.",
            "schema" => { "type" => "integer" } },
          { "name" => "fiscal_year", "in" => "query", "required" => false, "description" => "A year, or « all »; the remembered one, else the current year, when absent.",
            "schema" => { "type" => "string" } },
          { "name" => "period", "in" => "query", "required" => false, "description" => "A quarter key (YYYY-TN) inside the exercice, to read that quarter only.",
            "schema" => { "type" => "string" } }
        ]
      } },
      # v2 : les Dépenses d'Administratif (lentille administratio).
      "/my/administration/expenses" => { "get" => {
        "summary" => "The Administratif expenses list in the current hub, filtered like the v1 /administratio/expenses screen (same parameter names). " \
                     "Requires administratio (403 insufficient_scope otherwise). administration_expenses {context, bar (as /my/administration/home), " \
                     "filters {status, q, quarter, pole_id, project_id, project {key, label} or null, min_amount, max_amount (cents), receipt, without_receipt (count), active, " \
                     "options {quarters, poles (with « aucun »), allocated_projects (boolean; the list is searched at /my/administration/projects)}}, tabs [{key, label, number}] (counted in the other filters), " \
                     "columns {table, order, hidden, required, default, labels} (the person's choice), " \
                     "rows [{id, date, number, allocation, supplier {name, url} or null, species, name, category, poles [{id, name, color}], project [names], " \
                     "amount_excl_vat, vat_rate (label), multi_rate, status {key, label}, payment_date, payment_type, record {state (present|missing|internal|attendu), number, url}, " \
                     "rapprochements, accounts [{id, name, logo, background, letters}], total_incl_vat, field_values (the raw values the editable cells reopen)}] (newest first, at most plafond), total, cap, truncated, totals {amount_excl_vat, total_incl_vat} (whole filter), " \
                     "aucune, peppol_a_traiter, links}.",
        "parameters" => %w[structure_id fiscal_year status q quarter pole_id project_id amount_min amount_max receipt].map do |name|
          { "name" => name, "in" => "query", "required" => false, "schema" => { "type" => "string" } }
        end
      },
        "post" => {
          "summary" => "Create an expense from the drawer form (Nouvelle dépense, or Dupliquer once saved): the fields of /my/administration/expenses/form, " \
                       "amount_euros typed HT, or TTC with vat_included (« 12.345,67 » reads; an unreadable amount is a 422, never 0), documents[] added. " \
                       "Requires administratio. 201 depense (the fiche); 422 {error {code invalid|fiscal_year_closed, messages, fields}}."
        } },
      # Les listes cherchées des champs Client, Fournisseur et Projet (Dépenses, Recettes).
      "/my/administration/contacts" => { "get" => {
        "summary" => "Search the contacts of the current hub for a Client or Fournisseur field (v1 contact typeahead: names and e-mail, display-name order). " \
                     "Requires administratio. contacts [{key, label}], at most 20; an empty q gives the first 20.",
        "parameters" => [ { "name" => "q", "in" => "query", "required" => false, "schema" => { "type" => "string" } } ]
      },
        "post" => {
          "summary" => "Create an organisation contact on the fly from a Client or Fournisseur field (v1 « créer un fournisseur à la volée »): body {label}. " \
                       "Requires administratio, creates in the current hub only. 201 contact {key, label}; 422 {error {code invalid, messages}} for a blank label."
        } },
      "/my/administration/budget_lines" => { "get" => {
        "summary" => "« Cette dépense était-elle prévue ? »: the planned costs still open of an Academy session (Academio::SessionBudget), for an expense put on it. Requires administratio. " \
                     "budget_lines [{id (to send as allocations_attributes[].budget_line_id), label, planned_cents, real_cents, remaining_cents, supplier, supplier_contact_id}], excluding VAT; [] for any other project.",
        "parameters" => [ { "name" => "project_id", "in" => "query", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "expense_id", "in" => "query", "required" => false, "schema" => { "type" => "integer" }, "description" => "The expense being edited: its own share does not count." } ]
      } },
      "/my/administration/filters/{list}" => { "get" => {
        "summary" => "The filters REMEMBERED for the expenses or revenues list (list = expenses|revenues) in the current hub: the same memory as the v1 lists " \
                     "(browser session, per hub and per list). Requires administratio. filters {q, quarter, pole_id, project_id, receipt, min_amount, max_amount, status} " \
                     "(only those set; {} when nothing is remembered). 404 for another list name.",
        "parameters" => [ { "name" => "list", "in" => "path", "required" => true, "schema" => { "type" => "string", "enum" => %w[expenses revenues] } } ]
      },
        "put" => {
          "summary" => "Remember the filters of the expenses or revenues list (replaces the memory of that list; an empty filtres forgets it). Requires administratio. " \
                       "Only the known keys and non-empty strings are kept. Returns filtres as stored.",
          "parameters" => [ { "name" => "list", "in" => "path", "required" => true, "schema" => { "type" => "string", "enum" => %w[expenses revenues] } } ],
          "requestBody" => { "required" => true, "content" => { "application/json" => { "schema" => { "type" => "object",
                             "properties" => { "filters" => { "type" => "object", "additionalProperties" => { "type" => "string" } } } } } } }
        } },
      "/my/administration/allocation_targets" => { "get" => {
        "summary" => "« Ventiler sur »: what an expense or a revenue of the current hub can be split on. Requires administratio. allocation_targets {from_terranova, " \
                     "groups [{key (academy|design|past_activities|former_projects), label, options [{key, label, detail (first day, activities), also (another name it answers to)}]}]}. " \
                     "key goes as allocations_attributes[].project_id: a project id, or map:<id> for a map of Semisto Terranova without a project here yet (born with the piece). " \
                     "from_terranova false: the hub is not linked to Terranova, or it does not answer."
      } },
      "/my/administration/allocation_targets/{map_id}" => { "put" => {
        "summary" => "Say which design project of the current hub a map of Semisto Terranova is the accounts of, when its name does not: query project_id. " \
                     "Requires administratio. Returns allocation_targets; 404 for a map that is not one of the hub's team, or a project that is not a design project of this hub.",
        "parameters" => [ { "name" => "map_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "project_id", "in" => "query", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/administration/projects" => { "get" => {
        "summary" => "Search the projects of the current hub for a Projet field, grouped by project type then sorted by name, accents folded (v1 shared/_project_field " \
                     "group_by: :kind). Requires administratio. groups [{label, options [{key, label}]}]. Active non-template projects; ventiles=depenses|revenues: " \
                     "the projects already allocated on that side (the « Projet ventilé » filter).",
        "parameters" => %w[q allocated].map { |name| { "name" => name, "in" => "query", "required" => false, "schema" => { "type" => "string" } } }
      } },
      "/my/administration/expenses/form" => { "get" => {
        "summary" => "The expense form of the drawer (v1 administratio/expenses/_form) in the current hub. Requires administratio. form {field_values {id (null for a new one), " \
                     "name, structure_id, status, supplier, supplier_contact_id, supplier_contact (its name or null), vat_included, amount_euros (as typed, « 1234,50 »), vat_rate, billing_zone, eu_vat_rate, " \
                     "supply_nature, expense_type, category, pole_ids, payment_type, invoice_date, payment_date, reimbursed, notes (plain text) or notes_html (rich text, wins over notes), lines [{id, label, amount_euros, vat_rate}], " \
                     "allocations [{id, project_id, project (its name), amount_euros, note}], receipts [{id, name}], locked}, options {structures, statuses, rate, zones, reverse_charge_rate, " \
                     "kinds, types, payments, categories, poles} (each [{key, label}], this hub only; contacts and projects are searched at /my/administration/contacts and /projects)}. id: that expense; duplicate: its copy " \
                     "(amounts empty, today's date); neither: a new expense with the v1 defaults; from_transaction: a new expense prefilled from a movement of this hub (label, supplier, dates, " \
                     "bank transfer, paid, its amount including VAT; another hub's movement is ignored). 404 for another hub.",
        "parameters" => %w[id duplicate from_transaction].map { |name| { "name" => name, "in" => "query", "required" => false, "schema" => { "type" => "integer" } } }
      } },
      "/my/administration/expenses/{id}/field" => { "patch" => {
        "summary" => "Inline edit of ONE cell of the expenses table (v1 PATCH /administratio/expenses/:id/champ, same whitelist and gestures): field in category, status, " \
                     "payment_date, pole_ids, supplier_contact_id, invoice_date, name, amount_excl_vat, total_incl_vat, vat_rate, project_id, payment_type; value as typed " \
                     "(amounts read « 1 234,56 » and « 12.345,67 »). Requires administratio. row (the row as in the list). 422 {error {code invalid|fiscal_year_closed, " \
                     "field, messages}}; 404 for an id of another hub.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
        "requestBody" => { "required" => true, "content" => { "application/json" => { "schema" => { "type" => "object",
                           "properties" => { "field" => { "type" => "string" }, "value" => {} }, "required" => [ "field" ] } } } }
      } },
      "/my/administration/expenses/{id}/receipts/{attachment_id}" => { "delete" => {
        "summary" => "Remove ONE supporting document of an expense (kept, and logged in the piece journal). Requires administratio. expense (the drawer fiche); " \
                     "422 fiscal_year_closed in a closed fiscal year.",
        "parameters" => %w[id attachment_id].map { |name| { "name" => name, "in" => "path", "required" => true, "schema" => { "type" => "integer" } } }
      } },
      "/my/administration/expenses/{id}" => { "get" => {
        "summary" => "One expense of the current hub for the list drawer (v1 administratio/expenses/_detail). Requires administratio; 404 for another hub. " \
                     "expense {id, number, status, supplier, species, label, ttc_cents, ht_cents, vat_cents, rate, rows, invoice_date, payment_date, category, " \
                     "poles, structure, allocation [{project, amount_cents}], receipts [{id, name, url}], receipt_required, " \
                     "transactions [{id, date, account, label, amount_cents, url}], settled, accounts [{id, name, logo, background, letters}] (accounts of the reconciled movements), " \
                     "locked (closed fiscal year), deletion {possible, reason_required, refusal (reconciled|closed_fiscal_year|null)}, journal [{id, action, label, at_time, who, source, " \
                     "changes [{field, before, after}], reason, documents [{name, url}]}], links {page, edit, duplicate}}.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      },
        "patch" => {
          "summary" => "Update an expense from the drawer form: the fields of /my/administration/expenses/form (amount_euros typed HT, or TTC with vat_included), " \
                       "lines_attributes and allocations_attributes, documents[] (multipart files or direct-upload signed_ids, added). Requires administratio. " \
                       "expense (the fiche); 422 {error {code invalid|fiscal_year_closed, messages, fields}}; 404 for an id (expense, contact, structure) of another hub.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        },
        "delete" => {
          "summary" => "Delete an expense, as the v1 screen: reason required when it is numbered; 422 undeletable when reconciled or without the reason, " \
                       "422 fiscal_year_closed in a closed fiscal year. Requires administratio. 204.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                            { "name" => "reason", "in" => "query", "required" => false, "schema" => { "type" => "string" } } ]
        } },
      # v2 : les Fournisseurs d'Administratif (lentille administratio).
      "/my/administration/suppliers" => { "get" => {
        "summary" => "The Administratif suppliers directory in the current hub (one row per counterpart: a contact of the hub, or a name typed on expenses), " \
                     "filtered like the v1 /administratio/fournisseurs screen (same parameter names: q, roles[], sort_order, direction). The period is the chosen exercice " \
                     "(the structure's own fiscal year when it has one, else the calendar year; none for « all »). Requires administratio (403 insufficient_scope otherwise). " \
                     "administration_suppliers {context, bar (as /my/administration/home), filters {q, roles, sort_order, direction, active, options {roles, sorts}}, " \
                     "columns {table: suppliers, order, hidden, required, default, labels}, rows [{key, contact_id, name, role {key, label}, records, " \
                     "expenses, expenses_count, revenues, revenues_count (excl. VAT, cents), to_pay (incl. VAT), latest, member {state (en_ordre|overdue), until_date} or null, " \
                     "semos (cents) or null, vat_number, email, city, page}] (at most plafond; a few queries for the whole list, none per row), total, cap (5000), " \
                     "truncated, totals {expenses, revenues, to_pay} (whole filter), none}.",
        "parameters" => %w[structure_id fiscal_year q roles[] sort direction].map do |name|
          { "name" => name, "in" => "query", "required" => false, "schema" => { "type" => "string" } }
        end
      } },
      "/my/administration/suppliers/{id}" => { "get" => {
        "summary" => "One supplier (a contact of the current hub; 404 otherwise) for the directory drawer (v1 suppliers/drawer), on the chosen exercice and structure. " \
                     "Requires administratio. fournisseur {contact_id, name, role, first_record, last_record, figures {expenses_incl_vat, expenses_excl_vat, expenses_count, revenues_incl_vat, " \
                     "revenues_excl_vat, revenues_count (the period), to_pay, to_pay_count, to_collect (all periods), without_receipt}, billing {vat_number, email, phone, address} or null, contact {kind, organisation_name, first_name, last_name, vat_number, email, street, " \
                     "postal_code, city, country} or null, records [{type (expense|revenue), id, date, label, amount_cents, url}] (all of the period, 100 of each kind at most), records_total {expenses, revenues}, " \
                     "by_period {mode (year|quarter), year, rows [{period, year, expenses_excl_vat, expenses_vat, expenses_incl_vat, expenses_count, revenues_incl_vat, revenues_count}], total or null}, " \
                     "repartition {by_pole [{pole_id, label, color, cents, nb}], by_category [{label, cents, nb}] (6 heaviest)} (excl. VAT), " \
                     "transactions {to_reconcile, reconciled} each {total, rows [{id, date, counterpart, label, account, amount_cents, url}] (20 first)}, years [years with a piece], " \
                     "links {page, expenses, revenues, to_pay (unpaid expenses, all periods), without_receipt (expenses missing a receipt, all periods)}}.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ] +
                        %w[structure_id fiscal_year].map { |name| { "name" => name, "in" => "query", "required" => false, "schema" => { "type" => "string" } } }
      },
        "patch" => {
          "summary" => "Edit the billing record of a contact of the current hub (404 otherwise), as the v1 suppliers drawer and its vat_number / email cells: " \
                       "contact {organisation_name, first_name, last_name, vat_number, email, street, postal_code, city, country} (InvoiceBuyersController::FIELDS; " \
                       "any other key is ignored; values are stripped; same validations and VAT number normalisation as v1). Requires administratio. " \
                       "Returns fournisseur (as GET, with contact {kind, ...fields}); 422 {error {code invalid, messages, fields}}.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
          "requestBody" => { "required" => true, "content" => { "application/json" => { "schema" => { "type" => "object", "properties" => {
            "contact" => { "type" => "object", "properties" => ::Administratio::SuppliersController::CONTACT_FIELDS.to_h { |k| [ k.to_s, { "type" => "string" } ] } }
          } } } } }
        } },
      "/my/administration/suppliers/by-name" => { "get" => {
        "summary" => "A supplier known only by a name typed on expenses (v1 fournisseurs/par-nom): a name that designates a single contact of the hub returns " \
                     "that contact's record. Same body as /my/administration/suppliers/{id} (billing null for a typed name). 422 name_required without nom.",
        "parameters" => %w[name structure_id fiscal_year].map { |name| { "name" => name, "in" => "query", "required" => name == "name", "schema" => { "type" => "string" } } }
        } },
      # v2 : l'écran Mouvements d'Administratif ; les mouvements passent par /administratio/transactions.
      # v2 : les Assemblées générales et la Gouvernance ; les gestes passent par
      # /administratio/general_assemblies et /administratio/mandates.
      # v2 (C5) : les Réglages du hub, Personnes et Groupes. Les autres gestes
      # passent par /hub_settings (role, people, invitation_assignments, groups).
      "/my/hub/settings/people" => { "get" => {
        "summary" => "Hub settings, People and roles (v2 /app/hub/settings/people, v1 /hub_settings/people): hub_settings_people {hub {id, name}, " \
                     "navigation [{key, label, entries [{key, label, url}]}], people [{membership_id, user_id, name, email, role (admin|member), " \
                     "projects_access (own: « Ses projets », reads only the projects they can write; all: « Tous les projets », reads every project of the hub), only_admin, " \
                     "moi, avatar_url or null, seen, lenses [key]}], lenses [{key, label}] (financio administratio contacto conceptio academio), " \
                     "projects [{id, name, color}] (active, non-template: the « in which projects? » step; couleur = the hex of the project's pole, the dot before its name), quiet_period}. Hub ADMINS only (403 forbidden), scope projecto."
      } },
      "/my/hub/settings/groups" => { "get" => {
        "summary" => "Hub settings, Groups (v2 /app/hub/settings/groups, v1 /hub_settings/groups): hub_settings_groups {hub, navigation, groups [{id, name, " \
                     "handle, members [{user_id, name, email}], projects [{id, name}]}], people [{user_id, name, email}] (the hub's members)}. Write with " \
                     "/hub_settings/groups. Hub ADMINS only (403 forbidden), scope projecto."
      } },
      # C6 : l'organisation du hub, en lecture ; les gestes passent par
      # /hub_settings/poles, /hub_settings/tools, /hub_settings/message_categories et /meeting_types.
      "/my/hub/settings/poles" => { "get" => {
        "summary" => "Hub settings, Poles (v1 /hub_settings/poles): hub_settings_poles {hub, navigation, poles [{id, key (canonical key or null), label, active, " \
                     "rules [{id, rate, pole_rate, starting_on, retirable (false once a closed balance used it)}] (newest first)}]}. The default poles are created " \
                     "on first read, as in v1. Write with /hub_settings/poles and /hub_settings/poles/{pole_id}/contribution_rules. Hub ADMINS only (403 forbidden)."
      } },
      "/my/hub/settings/tools" => { "get" => {
        "summary" => "Hub settings, Tools (v1 /hub_settings/tools): hub_settings_tools {hub, navigation, tools [{key, name, default_name, custom_name or null, " \
                     "togglable, active, projects (live projects using it, null when not togglable), consequence or null}]}. Write with /hub_settings/tools/{kind} " \
                     "and /hub_settings/tools/{kind}/toggle. Hub ADMINS only (403 forbidden)."
      } },
      "/my/hub/settings/message-categories" => { "get" => {
        "summary" => "Hub settings, Message categories for FUTURE projects (v1 /hub_settings/message_categories): hub_settings_categories {hub, navigation, " \
                     "categories [{emoji, name}], personnalisees, origin [{emoji, name}] (the five defaults)}. Write with PUT/DELETE /hub_settings/message_categories. " \
                     "Hub ADMINS only (403 forbidden)."
      } },
      "/my/hub/settings/finance-categories" => { "get" => {
        "summary" => "Hub settings, Finance categories (v2 /app/hub/settings/finance-categories, v1 /hub_settings/finance_categories): " \
                     "hub_settings_financial_categories {hub, navigation, categories [{id, label, side (expense|revenue|both), active}] (in order), sides}. " \
                     "Write with /hub_settings/finance_categories (create, update: a rename moves the pieces). Hub ADMINS only (403 forbidden), scope projecto, " \
                     "no `administratio` lens needed (that lens opens /administratio/categories, which also orders, deletes and merges)."
      } },
      "/my/hub/settings/meeting-types" => { "get" => {
        "summary" => "Hub settings, Meeting types (v1 /hub_settings/meeting_types): hub_settings_meeting_types {hub, navigation, types [{id, name, description, " \
                     "topics_call, organizers_reminder, meetings (meetings carrying the type), page, links [{id, label, url, internal}] (in order)}]}. Write with " \
                     "/meeting_types and /meeting_types/{id}/links (move: direction up|down). Hub ADMINS only (403 forbidden)."
      } },
      "/my/hub/settings/projects" => { "get" => {
        "summary" => "Hub settings, Projects of the hub (v1 /hub_settings/projects): hub_settings_projects {hub, navigation, opened and invitation " \
                     "[{id, name, page, settings_url (the React project settings page), pole or null, access (all_access|invite_only), members [{id, name, role (admin|member)}] (humans only), nova_watch, " \
                     "suivi_temps, featured (null for the HQ), archivable (false for the HQ)}], archives [{id, name, page, pole}]}. " \
                     "Never templates. Write with /hub_settings/projects/{id} (archive, unarchive). Hub ADMINS only (403 forbidden)."
      } },
      "/my/hub/settings/templates" => { "get" => {
        "summary" => "Hub settings, Project templates (v1 /hub_settings/templates): hub_settings_templates {hub, navigation, templates and archives " \
                     "[{id, name, page, tools [name]}]}. Write with /hub_settings/templates; create a project from one with POST /projects/from_template. " \
                     "`page` is the React page of the template (/app/hub/settings/templates/{id}), read with GET /hub_settings/templates/{id} " \
                     "(template {id, name, status, tools, description_html, description_editable, description_source_html, todoset_id, lists [{id, title, todos [{id, title}]}]}; " \
                     "a project that is not a template, or a template of another hub, is a 404). PATCH /hub_settings/templates/{id} takes name and/or description; " \
                     "lists and tasks of a template are written with POST /todosets/{todoset_id}/todolists and POST /todolists/{id}/todos. " \
                     "A template never appears among the projects (lists, search, my tasks). Hub ADMINS only (403 forbidden)."
      } },
      "/my/hub/settings/list-templates" => { "get" => {
        "summary" => "Hub settings, To-do list templates (v1 /hub_settings/todolist_templates): hub_settings_list_templates {hub, navigation, " \
                     "templates [{id, name, description, tasks, rows (one task per line, optional \"| J+7\")}]}. Write with /hub_settings/todolist_templates. " \
                     "Hub ADMINS only (403 forbidden)."
      } },
      "/my/hub/settings/semos-outlets" => { "get" => {
        "summary" => "Hub settings, Semos outlets and vouchers (v1 /hub_settings/semos_outlets): hub_settings_semos_outlets {hub, navigation, " \
                     "open (Semos opened in the hub), poles [{id, label}], training_types [{id, name}], catalogue [{pole {id, label}, outlets " \
                     "[{id, pole_id, title, description, price_cents, price_label, price_text, promo_amount_cents, promo_amount_text, member_yearly_cap, " \
                     "pole_wide_cap, stock, cap_label, stock_label, available_from, available_until, active, sale (on_sale|out_of_window|off_sale), " \
                     "sale_label, training_type_id, training_type}]}], pending and closed (last 20) [{id, code, status, quantity, title, pole, member, " \
                     "created_on, amount_cents, amount_label, cancel_confirm (pending only), closed_label (closed only)}]}. Labels are formatted " \
                     "as on v1 (Semos.amount). Write with /hub_settings/semos_outlets and /hub_settings/semos_redemptions/{id}/honor|cancel. " \
                     "Hub ADMINS only (403 forbidden)."
      } },
      "/my/hub/settings/marketplace" => { "get" => {
        "summary" => "Hub settings, Marketplace (v1 /hub_settings/marketplace): hub_settings_marketplace {hub, navigation, candidates " \
                     "[{id, name, email}] (Members enrolled in the hub), moderator_ids, monthly_reward_cap, pending_rewards, pending_rewards_label " \
                     "(null when none)}. Write with PATCH /hub_settings/marketplace. Hub ADMINS only (403 forbidden)."
      } },
      "/my/hub/settings/notebooks" => { "get" => {
        "summary" => "Hub settings, Carnets (v1 /hub_settings/notebooks): hub_settings_notebooks {hub, navigation, candidates [{id, name, email}] " \
                     "(possible authors, Members enrolled in the hub), open_requests, proposals (members' proposals in the editorial circuit, with " \
                     "stage_label and workshop_url), notebooks (drafts then online, with stats_label) and declined (with decline_note); each " \
                     "{id, title, description (HTML), description_text, published, state_label, author_ids (ordered), authors_label, proposed_label, " \
                     "pdf {filename, byte_size, size_label, download_url…} or null}}. Write with /hub_settings/notebooks. Hub ADMINS only (403 forbidden)."
      } },
      "/my/hub/settings/notebook-team" => { "get" => {
        "summary" => "Hub settings, Carnets editorial team (v1 /hub_settings/carnet_team): hub_settings_notebook_team {hub, navigation, " \
                     "candidates [{id, name, email}], reviewer_ids, designer_ids}. Write with PATCH /hub_settings/notebook_team. Hub ADMINS only (403 forbidden)."
      } },
      "/my/hub/settings/notebook-requests" => { "get" => {
        "summary" => "Hub settings, Carnet topic requests (v1 /hub_settings/notebook_requests): hub_settings_notebook_requests {hub, navigation, " \
                     "open [{id, title, votes, votes_label, asked_label, description_text}] (most voted first), resolved [{id, title, state_label}], " \
                     "published_notebooks [{id, title}]}. Write with /hub_settings/notebook_requests/{id}/fulfill|close|reopen and DELETE. " \
                     "Hub ADMINS only (403 forbidden)."
      } },
      "/my/hub/settings/people/{id}/lenses" => { "post" => {
        "summary" => "Grant a lens to a person ({id} = membership_id of the current hub, 404 otherwise), as v1 hub_settings/people#grant: {lens} " \
                     "among financio, administratio, contacto, conceptio, academio (422 unknown_lens); 422 already_granted. Records an " \
                     "interface_grant_granted Event. Returns personne (as in /my/hub/settings/people), 201. Hub ADMINS only.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "lens", "in" => "query", "required" => true, "schema" => { "type" => "string" } } ]
      } },
      "/my/hub/settings/people/{id}/lenses/{lens}" => { "delete" => {
        "summary" => "Revoke a lens governed by this hub (v1 revoke_grant): 404 not_granted when there is none, 422 unknown_lens. Records an " \
                     "interface_grant_revoked Event. Returns personne. Hub ADMINS only.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "lens", "in" => "path", "required" => true, "schema" => { "type" => "string" } } ]
      } },
      "/my/hub/settings/people/{id}/avatar" => { "put" => {
        "summary" => "Set a member's avatar (v1 update_avatar): {avatar: signed_id} from POST /direct_uploads, reserved by the caller for this hub " \
                     "(422 invalid_signed_id, upload_incomplete); PNG, JPEG, WebP or GIF up to 5 MB (422 invalid_avatar with messages). Remove it with " \
                     "DELETE /hub_settings/people/{id}/avatar. Returns personne. Hub ADMINS only.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "avatar", "in" => "query", "required" => true, "schema" => { "type" => "string" } } ]
      } },
      "/my/hub/settings/people/{id}/login-link" => { "post" => {
        "summary" => "E-mail a login link to a member (v1 login_link, the password reset e-mail sent by an admin). An authentication door: only from " \
                     "the screen's session, 403 screen_only for a Bearer token. 202 {sent_a}. Hub ADMINS only.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/hub/settings/people/{id}/projects_access" => { "patch" => {
        "summary" => "Set a person's projects level in the current hub ({id} = membership_id, 404 for another hub's): {projects_access} own " \
                     "(« Ses projets »: reads only the projects they can write) or all (« Tous les projets »: also reads, read-only, every other " \
                     "project of the hub; the default). 422 unknown_projects_access. Returns personne. Hub ADMINS only.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "projects_access", "in" => "query", "required" => true, "schema" => { "type" => "string", "enum" => %w[own all] } } ]
      } },
      "/my/hub/settings/projects/{project_id}/members/{user_id}/role" => { "patch" => {
        "summary" => "Set a member's role in a project of the current hub (any project, member or not; 404 for another hub's, a template or a trashed " \
                     "project, or a person who is not a member): {role} admin (« Admin du projet »: content and settings) or member (« Membre »: content " \
                     "only; PATCH /projects/{id} answers 403 project_admins_only). 422 unknown_role; 422 last_project_admin when it would leave the " \
                     "project without a human admin. Returns projet (as in /my/hub/settings/projects). Hub ADMINS only.",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "user_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "role", "in" => "query", "required" => true, "schema" => { "type" => "string", "enum" => %w[admin member] } } ]
      } },
      # v2 : « Général », l'accueil des réglages du hub (admins du hub).
      "/my/hub/settings/overview" => { "get" => {
        "summary" => "The home of the v2 hub settings (as v1 /hub_settings): hub_settings_overview {hub, navigation (as /my/hub/settings/people), " \
                     "states {<navigation entry key> => {text, attention}}}: the state each tile shows (people count, language, welcome screen and " \
                     "Google Agenda on or off, Semos vouchers to hand over, listings to review, notebook proposals or drafts); attention is true when it " \
                     "waits for a gesture. Hub ADMINS only (403 forbidden)."
      } },
      # v2 (C7) : les réglages simples et les intégrations du hub (admins du hub).
      "/my/hub/settings/simple" => { "get" => {
        "summary" => "The simple hub settings for the v2 screens Langue, Finances, Fiscalité, Écran d'accueil and Google Agenda (as v1 /hub_settings/*): " \
                     "hub_simple_settings {hub, navigation (as /my/hub/settings/people), language {current, choices [{key, label}]}, " \
                     "finances {safety_months, hourly_rate (\"85,00\" or null)}, taxes {vat_rates (\"0, 6, 12, 21\"), mileage_rate (\"0,42\"), mileage_ceiling (the legal " \
                     "ceiling in force, or null), above_ceiling}, google_calendar {enabled, configured, missing [missing settings], account}, welcome_screen {enabled, address " \
                     "(the public address, when on), waiting [{id, name}] (members who never joined)}}. Write with PATCH /hub_settings/locale, finances, " \
                     "fiscality, google_calendar and welcome_screen. Hub ADMINS only (403 forbidden)."
      } },
      "/my/hub/settings/nova" => { "get" => {
        "summary" => "Nova for the v2 screen (as v1 /hub_settings/nova_skills and nova_skill_repos): hub_nova_settings {hub, navigation, proposals " \
                     "(knowledge Nova proposed, waiting for approval), skills (approved knowledge), templates (meeting minutes templates), each " \
                     "{id, title, usage, kind, meeting_type {id, name} or null, enabled, pending, proposed_by, proposed_on, updated_on, body_html, body_source_html " \
                     "(the source with attached files described, for the editor; null when the body holds an element the editor cannot keep, which then stays as it is)}, network_skills [{id, title, usage}] (network knowledge, read only), " \
                     "repos and network_repos [{id, url, enabled, has_token (whether an access token is stored; never the token)}], meeting_types [{id, name}], " \
                     "max_body}. Write with /hub_settings/nova_skills (create, update, toggle, approve, destroy) and /hub_settings/nova_skill_repos. " \
                     "Hub ADMINS only."
      } },
      "/my/hub/settings/nova_usage" => { "get" => {
        "summary" => "Nova's consumption for the v2 screen (as v1 Adminland nova_usage), for the CURRENT hub only: hub_nova_usage {hub, navigation, " \
                     "start_date, end_date (ISO; default the last 30 days; swapped when reversed, capped at 366 days), eur_per_usd, total and each " \
                     "row {count, input, output, cache_creation, cache_read, total_tokens, web_search (requests, not tokens), cost_eur}, by_day " \
                     "[{date, ...row}], peak_tokens, by_project, by_ping, by_model, by_task, by_user [{key, label (null when unknown), ...row}] sorted by " \
                     "cost, most expensive first}. Hub ADMINS only (403 forbidden), scope projecto.",
        "parameters" => [ { "name" => "start_date", "in" => "query", "required" => false, "schema" => { "type" => "string", "format" => "date" } },
                          { "name" => "end_date", "in" => "query", "required" => false, "schema" => { "type" => "string", "format" => "date" } } ]
      } },
      "/my/hub/settings/adminland" => { "get" => {
        "summary" => "The Adminland dashboard for the v2 screen (as v1 adminland/dashboard#index), CURRENT hub only: hub_adminland {hub, navigation, " \
                     "members_count, projects_count, admins [{id, display_name}] by name, superadmin (the person may open the hubs network)}. " \
                     "Hub ADMINS only (403 forbidden), scope projecto."
      } },
      "/my/hub/settings/api_tokens" => { "get" => {
        "summary" => "The API tokens of the hub, admin view (v1 /hub_settings/api_tokens): hub_api_tokens {hub, navigation, tokens [{id, name, owner, " \
                     "scopes, created_on, last_used (label), revoked, expired}], issue_url (where each person issues their own token)}. Never the " \
                     "token secret. Hub ADMINS only."
      } },
      "/my/hub/settings/api_tokens/{id}" => { "delete" => {
        "summary" => "Revoke an API token of the hub (ApiToken#revoke!, as v1 /hub_settings/api_tokens/{id}/revoke). A token of another hub is a 404; " \
                     "revoking a revoked token changes nothing. Returns {token} as in /my/hub/settings/api_tokens. A gesture of the screen: " \
                     "a Bearer token gets 403 screen_only. Hub ADMINS only.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/hub/settings/reassign" => {
        "get" => {
          "summary" => "Réassigner le travail de quelqu'un, the v2 screen (as v1 /hub_settings/reassignments/new): hub_reassignment {hub, navigation, " \
                       "people [{id, name}], projects [{id, name, pole}] (active, not templates), actions [{key (reassign, unassign, add), label, hint}], " \
                       "person_id, project_id, counts (with a person) {todos, cards, total, text} or null}. What the gesture would touch is counted " \
                       "before acting. Hub ADMINS only.",
          "parameters" => [ { "name" => "person_id", "in" => "query", "required" => false, "schema" => { "type" => "integer" } },
                            { "name" => "project_id", "in" => "query", "required" => false, "schema" => { "type" => "integer" } } ]
        },
        "post" => {
          "summary" => "Apply the reassignment (MassReassignment, as v1 POST /hub_settings/reassignments): {person_id, project_id (optional), " \
                       "mass_action (reassign, unassign, add), target_id (reassign, add)}. Returns hub_reassignment as the GET (counts after) " \
                       "with touched and message. 422 invalid_reassignment {message}, also when project_id is given but not found in the hub " \
                       "(another hub, archived, a template): never all projects. Hub ADMINS only."
        }
      },
      "/my/hub/settings/exports" => {
        "get" => {
          "summary" => "Réglages du hub › Données › Exports (v1 /hub_settings/exports): hub_settings_exports {hub, navigation, exports (the 20 latest) " \
                       "[{id, status (pending, running, ready, failed), label, created_at, requested_by, recordings, files, expires_at, expired, downloadable}], " \
                       "running, retention_days}. A failed export says so without its raw error. Hub ADMINS only, scope projecto."
        },
        "post" => {
          "summary" => "Start an export of the whole hub (HubExportJob: navigable HTML and attached files in a ZIP; active and archived projects, the " \
                       "trash excluded). One at a time: 422 already_running {export}. 202 {export}. Follow it with GET /my/hub/settings/exports/{id}. " \
                       "Hub ADMINS only, scope projecto. Screen session only: a Bearer token gets 403 screen_only."
        }
      },
      "/my/hub/settings/exports/{id}" => { "get" => {
        "summary" => "Follow an export of the current hub (404 for another hub's): {export} as in the list.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/hub/settings/exports/{id}/download_link" => { "post" => {
        "summary" => "A download link for a ready export: 201 {url, expires_in: 300}. The url carries a signed token naming this export and the " \
                     "caller, valid 5 minutes; it still needs the caller's authentication. 422 not_ready when the export is not ready or has expired. " \
                     "Hub ADMINS only, scope projecto. Screen session only: a Bearer token gets 403 screen_only.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/hub/settings/exports/{id}/archive" => { "get" => {
        "summary" => "The export's ZIP archive (application/zip, attachment, no-store), streamed by the server. Needs the token from " \
                     "POST /my/hub/settings/exports/{id}/download_link, for the same person and export, within 5 minutes: 403 link_invalid " \
                     "otherwise; 410 expired once the export is closed. Hub ADMINS only, scope projecto. " \
                     "Screen session only: a Bearer token gets 403 screen_only.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "token", "in" => "query", "required" => true, "schema" => { "type" => "string" } } ]
      } },
      "/my/hub/settings/trash" => { "get" => {
        "summary" => "Réglages du hub › Données › Corbeille (v1 /hub_settings/trash): hub_settings_trash {hub, navigation, projects [{id, name, " \
                     "trashed_at, kept (the purge will not take it)}], items [{id, title, type, project {id, name}, trashed_at, kept (why the " \
                     "purge keeps it) or null}], truncated, limit (200 most recent)}. Restore with POST /hub_settings/trash/projects/{id}/restore and " \
                     "POST /recordings/{id}/restore. Hub ADMINS only, scope projecto."
      } },
      "/my/hub/settings/emails" => { "get" => {
        "summary" => "Réglages du hub › Données › E-mails envoyés (v1 /hub_settings/email_deliveries): the e-mails sent to the hub's people " \
                     "(EmailDelivery.for_hub), never their content. hub_settings_emails {hub, navigation, filters {q, status, sign_in}, statuses " \
                     "[{key, label}], retention_days, page, more, emails (100 a page) [{id, sent_at, recipient, kind, sign_in, status, status_label, " \
                     "reason, error}]}. Hub ADMINS only, scope projecto.",
        "parameters" => [ { "name" => "q", "in" => "query", "required" => false, "schema" => { "type" => "string" } },
                          { "name" => "status", "in" => "query", "required" => false, "schema" => { "type" => "string", "enum" => %w[sent failed skipped] } },
                          { "name" => "kind", "in" => "query", "required" => false, "schema" => { "type" => "string", "enum" => %w[sign_in] } },
                          { "name" => "page", "in" => "query", "required" => false, "schema" => { "type" => "integer" } } ]
      } },
      "/my/administration/assemblies" => { "get" => {
        "summary" => "The general assemblies of the hub (v1 /administratio/general_assemblies), of the structure when structure_id is given: " \
                     "administration_assemblies {context, bar, next_one (the next one, today included, with jours) or null, rows (all others, newest first) " \
                     "[{id, held_on, title, notes, structure {id, name}, documents [{id, name, url}], deletion (why it cannot be deleted) or null}], none, " \
                     "structures [{id, name}], default_structure}. Create, update, add documents and delete with /administratio/general_assemblies. " \
                     "Requires administratio (403 insufficient_scope otherwise).",
        "parameters" => %w[structure_id fiscal_year].map { |name| { "name" => name, "in" => "query", "required" => false, "schema" => { "type" => "string" } } }
      } },
      "/my/administration/governance" => { "get" => {
        "summary" => "The governance of ONE structure (v1 /administratio/governance; structure_id, else the hub's default structure): administration_governance " \
                     "{context, bar, structure {id, name} (null, with ubo and registre, when the hub has no structure), admin, board {in_office, finished} [{id, full_name, " \
                     "role {key, label}, member_id (admins only, else null), starts_on, ends_on, ended_on, published_on, appointed_by_assembly_id, named_by, notes (admins only, else null), alerts [{key (to_publish|expired|expiring), label}]}], accounts [{id, title, " \
                     "step, text, overdue, url}], ubo {status (never|changed|overdue|ok), text, confirmed_on, due_date}, register {full_members, pdf, without_home " \
                     "[{id, name, url}]}, options {roles, structures, members, assemblies} (admins only, else null)}. Mandates are written with /administratio/mandates " \
                     "(hub admins). Requires administratio.",
        "parameters" => %w[structure_id fiscal_year].map { |name| { "name" => name, "in" => "query", "required" => false, "schema" => { "type" => "string" } } }
      } },
      "/my/administration/governance/ubo" => { "post" => {
        "summary" => "Record that the UBO register was confirmed (or updated) on MyMinfin, on confirmed_on (today when empty), as v1 confirm_ubo: the date " \
                     "replaces the previous one and the yearly reminder restarts. Hub admins only (403 forbidden). Returns administration_governance; " \
                     "422 {error {code ubo_bad_date}} for a date that is not YYYY-MM-DD or linked in the future; 404 for an unknown structure_id (or one of another hub, " \
                     "never the default structure instead) and when the hub has no structure.",
        "parameters" => %w[structure_id confirmed_on].map { |name| { "name" => name, "in" => "query", "required" => false, "schema" => { "type" => "string" } } }
      } },
      "/my/administration/reconciliation" => { "get" => {
        "summary" => "The shell of the Administratif reconciliation screen (v2 /app/administration/reconciliation): administration_reconciliation {context, bar} " \
                     "(as /my/administration/home). The queue, proposals, views and search are /administratio/reconciliation; the gestures are under " \
                     "/administratio/transactions/{id}. Requires administratio (403 insufficient_scope otherwise).",
        "parameters" => %w[structure_id fiscal_year].map { |name| { "name" => name, "in" => "query", "required" => false, "schema" => { "type" => "string" } } }
      } },
      "/my/administration/transactions" => { "get" => {
        "summary" => "The shell of the Administratif movements screen (the ledger): administration_transactions {context, bar, columns {table: transactions, order, " \
                     "hidden, required, default, labels}}. The rows, tabs, totals, cell, entry, ignore and restore are /administratio/transactions. " \
                     "fiscal_year (a year, or all) is remembered as on the v1 screen. Requires administratio (403 insufficient_scope otherwise).",
        "parameters" => %w[structure_id fiscal_year].map { |name| { "name" => name, "in" => "query", "required" => false, "schema" => { "type" => "string" } } }
      } },
      "/my/administration/transactions/{id}" => { "get" => {
        "summary" => "What the movements drawer shows besides the row (/administratio/transactions/{id}): mouvement {id, closed_fiscal_year (label or null), journal, " \
                     "suppression {possible, reason_required, refusal (closed_fiscal_year|cash_record|reconciled|null)}}. Requires administratio; 404 for another hub.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      # v2 : les Membres de l'ASBL ; les gestes de la fiche passent par /administratio/members/{id}/….
      "/my/administration/members" => { "get" => {
        "summary" => "The members of the hub's ASBL (v1 /administratio/members): every enrollment of the hub (of the structure when structure_id is given), sorted by " \
                     "name, filtered by membership_type (adherent|effectif) and fee_status (current|offered|pending|overdue|none), same parameter names as v1. " \
                     "Requires administratio (403 insufficient_scope otherwise). administration_members {context, bar, columns {table: members, …}, filters, " \
                     "counts {types, membership_fees}, rows [{id, member, other_addresses, email, type {key, label}, joined_on, effectif_since, " \
                     "fee {key, label, requested_on, paid_on, reminder_on}, fee_due (cents or null), account, address, address_multiligne, left_on, field_values}], " \
                     "total, totals {fee_due}, none, options {types, membership_fees, exits}, admin (hub admin), requests [{id, name, requested_on, motivation}] " \
                     "(pending « become effectif » requests of the hub; decided by admins at /administratio/full-member-requests/{id}/…), next_ag (date or null), " \
                     "sendings {campagne {until_date, number} or null once its year is over, value, invitation, invitation_pending} (how many each bulk send would reach today; null unless hub admin), " \
                     "links {new_item, promote, fee_scale}}.",
        "parameters" => %w[structure_id fiscal_year membership_type fee_status].map { |name| { "name" => name, "in" => "query", "required" => false, "schema" => { "type" => "string" } } }
      } },
      "/my/administration/members/contacts" => { "get" => {
        "summary" => "The hub contacts that can be promoted to adherent members (v1 /administratio/members/from_contacts): an e-mail, not yet a member. " \
                     "Requires administratio. administration_promotion {context, bar, admin, contacts [{id, name, email}] or null, offered_until (end date of the " \
                     "offered membership a promotion opens)}: contacts is null unless " \
                     "the user is a hub admin (only admins promote: POST /administratio/members/promote_contacts)."
      } },
      "/my/administration/members/fee-scale" => { "get" => {
        "summary" => "The membership fee rates of the hub (v1 /administratio/membership_fee_rates). Requires administratio. administration_rate_scale {context, bar, " \
                     "admin, rows [{id, type {key, label}, structure (name or null), amount_cents, from, until (null: open-ended), started}], " \
                     "options {types, structures [{key, label}], default_structure}, news_item {type, du}}. Adding or deleting a period is for hub admins " \
                     "(POST/DELETE /administratio/membership_fee_rates)."
      } },
      "/my/administration/members/{id}" => { "get" => {
        "summary" => "The member drawer (v1 /administratio/members/:id): membre {id, name, email, type, membership_fee, joined_on, effectif_since, account, account_in_silence, structure, " \
                     "registre {address, left_on, leave_reason, reason}, journal_types [{type, effective_on}] (the dated type journal, read only: a type change " \
                     "is PATCH /administratio/members/{id}/change_type, which appends a line), membership_fees [{id, from, until, amount_cents, status, paid_on}], " \
                     "a_regler {id, amount_cents, from, until, requested_on, reminder_on, possible_reminder} or null, addresses {main, secondary [{id, email, confirmed}]}}. " \
                     "Requires administratio; 404 for an enrollment of another hub.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/administration/members/{id}/field" => { "patch" => {
        "summary" => "Inline edit of ONE cell of the members table (v1 PATCH /administratio/members/:id/champ, same whitelist): field joined_on (ISO date) or " \
                     "address (a multi-line address is edited in the registry instead). Requires administratio. row (the row as in the list). " \
                     "422 {error {code invalid, field, messages}}; 404 for another hub.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
        "requestBody" => { "required" => true, "content" => { "application/json" => { "schema" => { "type" => "object",
                           "properties" => { "field" => { "type" => "string" }, "value" => { "type" => "string" } }, "required" => [ "field" ] } } } }
      } },
      "/my/administration/members/{id}/addresses" => { "post" => {
        "summary" => "Add a secondary e-mail address to the member (v1 edit_emails): it receives a confirmation link and only counts once confirmed. " \
                     "Requires administratio. 201 membre (as GET); 422 {error {code invalid, messages, fields {email}}}.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
        "requestBody" => { "required" => true, "content" => { "application/json" => { "schema" => { "type" => "object",
                           "properties" => { "email" => { "type" => "string" } }, "required" => [ "email" ] } } } }
      } },
      "/my/administration/members/{id}/addresses/{email_id}" => { "delete" => {
        "summary" => "Remove a secondary address of the member. Requires administratio. member (as GET); 404 for an address of another member.",
        "parameters" => %w[id email_id].map { |name| { "name" => name, "in" => "path", "required" => true, "schema" => { "type" => "integer" } } }
      } },
      "/my/administration/members/{id}/addresses/{email_id}/resend" => { "post" => {
        "summary" => "Send the confirmation link of an unconfirmed secondary address again. Requires administratio. member (as GET).",
        "parameters" => %w[id email_id].map { |name| { "name" => name, "in" => "path", "required" => true, "schema" => { "type" => "integer" } } }
      } },
      "/my/administration/members/{id}/addresses/{email_id}/primary" => { "patch" => {
        "summary" => "Make a confirmed secondary address the member's primary one (the former primary becomes secondary). Requires administratio. " \
                     "member (as GET); 422 {error {code not_confirmed}} for an unconfirmed address.",
        "parameters" => %w[id email_id].map { |name| { "name" => name, "in" => "path", "required" => true, "schema" => { "type" => "integer" } } }
      } },
      # v2 (A15) : le Comptoir d'Administratif, ses produits et ses ventes.
      "/my/administration/products" => {
        "get" => {
          "summary" => "The counter products of the current hub (v1 /administratio/products): administration_products {context, bar, columns {table: products, …}, " \
                       "rows [{id, name, sku, vat_rate (label), price (cents, VAT included), stock, in_stock, value (stock value at price, cents), stock_kind (label), " \
                       "active, description, field_values {name, sku, price_euros, vat_rate, stock_quantity, stock_kind, active, description}}], total, totals {stock, value}, " \
                       "options {rate, types_stock, states, default_rate}}. Requires administratio (403 insufficient_scope otherwise).",
          "parameters" => %w[structure_id fiscal_year].map { |name| { "name" => name, "in" => "query", "required" => false, "schema" => { "type" => "string" } } }
        },
        "post" => {
          "summary" => "Create a counter product: name, sku, description, price_euros (VAT included; « 1 234,56 » reads, an unreadable price is a 422, never 0), " \
                       "vat_rate (a rate configured on the hub), stock_quantity (a whole number), stock_kind (owned|consignment), active. Requires administratio. " \
                       "201 produit (the row); 422 {error {code invalid, messages, fields}}."
        }
      },
      "/my/administration/products/{id}" => {
        "patch" => {
          "summary" => "Update a counter product (same fields as the creation). Requires administratio. produit (the row); 422 invalid; 404 for another hub.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        },
        "delete" => {
          "summary" => "Delete a counter product; its sale lines keep the name, price and rate frozen at the sale. 422 blocked if the database refused. Requires administratio. 204; 404 for another hub.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        }
      },
      "/my/administration/products/{id}/field" => { "patch" => {
        "summary" => "Inline edit of ONE cell of the products table (v1 PATCH /administratio/products/:id/champ, same whitelist): field in name, sku, price_euros, vat_rate, " \
                     "stock_quantity, stock_kind, active; value as typed. Requires administratio. row (the row). 422 {error {code invalid, field, messages}}; 404 for another hub.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
        "requestBody" => { "required" => true, "content" => { "application/json" => { "schema" => { "type" => "object",
                           "properties" => { "field" => { "type" => "string" }, "value" => {} }, "required" => [ "field" ] } } } }
      } },
      "/my/administration/sales" => {
        "get" => {
          "summary" => "The counter sales of the fiscal year (v1 /administratio/sales, by sale date): administration_sales {context, bar, columns {table: sales, …}, " \
                       "rows [{id, date, articles (summary), buyer {contact, name, url}, payment_method (label), note, total (cents), frozen (the closed fiscal year message or null), " \
                       "note_multiligne, field_values {sold_at, payment_method, note}}], total, cap, truncated, totals {total}, none, options {payments}}. " \
                       "Requires administratio (403 insufficient_scope otherwise).",
          "parameters" => %w[structure_id fiscal_year].map { |name| { "name" => name, "in" => "query", "required" => false, "schema" => { "type" => "string" } } }
        },
        "post" => {
          "summary" => "Record a counter sale as on the v1 screen: items_attributes [{shop_product_id, quantity (a whole number)}] (name, price and rate are taken from the " \
                       "product), sold_at, payment_method (cash|bank_transfer|bank_card|other), purchaser (comptoir|contact), contact_id or customer_label, note. " \
                       "The model generates one revenue per VAT rate, lowers the stock and, in cash, credits the till. Requires administratio. 201 vente (the fiche); " \
                       "422 {error {code invalid|fiscal_year_closed, messages}}; 404 for a product or contact of another hub."
        }
      },
      "/my/administration/sales/form" => { "get" => {
        "summary" => "What the sale entry and correction offer: formulaire {products [{id, name, price_cents, price, rate, rate_label, stock}] (active products), rate, " \
                     "taux_defaut, payments, date (today)}. Contacts are searched at /my/administration/contacts. Requires administratio."
      } },
      "/my/administration/sales/{id}" => {
        "get" => {
          "summary" => "The fiche of a counter sale: vente {id, date, articles, payment {key, label}, purchaser, note, total_cents, rows [{id, product, price_cents, quantity, " \
                       "rate, total_cents}], allocation [{rate, ht_cents, vat_cents, ttc_cents}] (by VAT rate, HT deduced from TTC), revenues [{id, number, rate, total_cents, " \
                       "rapprochee}], closed_fiscal_year (message or null), reconciled, deletion {possible, reason_required, refusal (closed_fiscal_year|reconciled|null)}, form {sold_at, payment_method, contact_id, contact, customer_label, note, rows}}. " \
                       "Requires administratio; 404 for another hub.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        },
        "patch" => {
          "summary" => "Correct a counter sale (v1 correction): items_attributes [{id, shop_product_id, product_name, quantity, unit_price_euros (« 1 234,56 »; unreadable: 422), " \
                       "vat_rate, _destroy}], sold_at, payment_method, purchaser, contact_id or customer_label, note. Revenues, stock and till follow. 422 fiscal_year_closed in a " \
                       "closed fiscal year; 422 invalid when a reconciled revenue would change amount, rate or payment. Requires administratio. vente (the fiche).",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        },
        "delete" => {
          "summary" => "Delete a counter sale: its revenues go with a reason in the ledger journal, the stock comes back. 422 fiscal_year_closed in a closed fiscal year, " \
                       "422 undeletable when a revenue is reconciled. Requires administratio. 204; 404 for another hub.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        }
      },
      "/my/administration/sales/{id}/field" => { "patch" => {
        "summary" => "Inline edit of ONE cell of the sales table (v1 champ, same whitelist): field in sold_at (YYYY-MM-DD), payment_method, note (a multi-line note is " \
                     "corrected in the fiche). Requires administratio. row (the row). 422 {error {code invalid|fiscal_year_closed, field, messages}}; 404 for another hub.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
        "requestBody" => { "required" => true, "content" => { "application/json" => { "schema" => { "type" => "object",
                           "properties" => { "field" => { "type" => "string" }, "value" => {} }, "required" => [ "field" ] } } } }
      } },
      # v2 : les factures de vente d'Administratif (écran React) : mêmes gestes que la v1, logique du modèle inchangée.
      "/my/administration/invoices" => {
        "get" => {
          "summary" => "The sales invoices table (v1 /administratio/invoices, no pagination): administration_invoices {context, bar, columns {table: sales_invoices, order, hidden, required, default, labels}, " \
                       "rows [{id, kind (invoice|credit_note), status (draft|issued), number, reference, label, title, buyer_name, structure {id, name}, pole {id, name}, contact_id, revenue_id, issue_date, due_date, " \
                       "amount_excl_vat_cents, total_incl_vat_cents, signed_total_incl_vat_cents, sent, received, delivery_channel, delivery_status, fiscal_locked, edit_fields}], filters {status, q}, " \
                       "tabs [{key, label, number}], total, cap, truncated, totals {ht_cents, ttc_cents, issued_ttc_cents} (credit notes subtract), none}. Requires administratio.",
          "parameters" => %w[status q structure_id fiscal_year].map { |name| { "name" => name, "in" => "query", "required" => false, "schema" => { "type" => "string" } } }
        },
        "post" => {
          "summary" => "Write a new DRAFT invoice (same fields as /administratio/sales_invoices: title, structure_id, contact_id, pole_id, issue_date, due_date, buyer_reference, note, prices_include_vat, " \
                       "lines [{kind (item|section|advance), description, quantity, unit_price_euros (« 1 234,56 »; unreadable: 422 montant_illisible), vat_rate, advance_revenue_id}]; from_revenue_id pre-fills from a revenue). " \
                       "Screen only (session cookie, same origin: 403 screen_only for a token) and refused during an impersonation (403 impersonation_refused). Requires administratio. 201 sales_invoice; 422 {error {code invalid|montant_illisible, messages}}."
        }
      },
      "/my/administration/invoices/form" => { "get" => {
        "summary" => "What the invoice form offers: formulaire {structures, poles, rate, default_rate, field_values (the draft's values: title, structure_id, contact_id, contact, pole_id, dates, buyer_reference, note, prices_include_vat, rows), purchaser}. " \
                     "recette pre-fills from a revenue already in the books, duplicate from an invoice (a credit note is not duplicable). Requires administratio.",
        "parameters" => %w[revenue duplicate].map { |name| { "name" => name, "in" => "query", "required" => false, "schema" => { "type" => "integer" } } }
      } },
      "/my/administration/invoices/deposits" => { "get" => {
        "summary" => "The advances deductible for a client (v1 advances): advances [{id, name, date, total_incl_vat_cents, lines}] (non-draft revenues, with the kind advance lines ready to post). Requires administratio.",
        "parameters" => %w[contact_id invoice_id prices_include_vat].map { |name| { "name" => name, "in" => "query", "required" => false, "schema" => { "type" => "string" } } }
      } },
      "/my/administration/invoices/buyers/{id}" => { "get" => {
        "summary" => "What a client's contact card says for the invoice: purchaser {id, name, vat_number, email, street, postal_code, city, country, complete_address, address_required}. The card is corrected with PATCH /my/administration/suppliers/{id}. 404 for another hub. Requires administratio.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/administration/invoices/{id}" => {
        "get" => {
          "summary" => "The fiche of an invoice for the drawer: facture {the invoice (lines, buyer, vat_breakdown, delivery), reference, structure, pole, contact, revenue, credited_invoice, credit_notes, creditable_cents, " \
                       "issue_blocker_codes, send_blocker_codes, sent_by, direct_email, pdf_path, fiscal_locked, edit_fields, actions {update, destroy, issue, credit_note, duplicate, mark_sent, unmark_sent, deliver, refresh_delivery}, field_values, purchaser}. " \
                       "Requires administratio; 404 for another hub.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        },
        "patch" => {
          "summary" => "Correct a DRAFT (same fields as POST). An issued invoice is immutable: 422 issued_invoice_frozen, a credit note corrects it. Screen only (session cookie, same origin: 403 screen_only for a token) and refused during an impersonation (403 impersonation_refused). Requires administratio.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        },
        "delete" => {
          "summary" => "Delete a DRAFT (an issued invoice never goes: 422 issued_invoice_frozen). Screen only (session cookie, same origin: 403 screen_only for a token) and refused during an impersonation (403 impersonation_refused). Requires administratio. 204.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        }
      },
      "/my/administration/invoices/{id}/field" => { "patch" => {
        "summary" => "Inline edit of ONE cell of a DRAFT (v1 champ, same whitelist): field in title, due_date (YYYY-MM-DD). An issued invoice is frozen (422 issued_invoice_frozen). Screen only (session cookie, same origin: 403 screen_only for a token) and refused during an impersonation (403 impersonation_refused). Requires administratio. row (the row).",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
        "requestBody" => { "required" => true, "content" => { "application/json" => { "schema" => { "type" => "object",
                           "properties" => { "field" => { "type" => "string" }, "value" => {} }, "required" => [ "field" ] } } } }
      } },
      "/my/administration/invoices/{id}/issue" => { "post" => {
        "summary" => "Issue the draft: legal number (one continuous series per structure), buyer frozen, PDF, revenue (v1 issue; numbering and VAT rules unchanged). Screen only (session cookie, same origin: 403 screen_only for a token) and refused during an impersonation (403 impersonation_refused). Requires administratio. sales_invoice; 422 not_issuable {blockers, messages} or fiscal_year_closed.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/administration/invoices/{id}/send" => { "post" => {
        "summary" => "Send the issued invoice: Peppol through Recommand when the client has an enterprise number, e-mail from My Semisto for an individual. Screen only (session cookie, same origin: 403 screen_only for a token) and refused during an impersonation (403 impersonation_refused). Requires administratio. 422 not_sendable; 502 recommand_error or email_error.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/administration/invoices/{id}/mark-sent" => { "post" => {
        "summary" => "« Mark as sent »: the invoice was sent outside My Semisto (sent_on, default today, between the issue date and today). Screen only (session cookie, same origin: 403 screen_only for a token) and refused during an impersonation (403 impersonation_refused). Requires administratio. 422 invoice_not_issued, already_sent, invalid_date.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/administration/invoices/{id}/unmark-sent" => { "post" => {
        "summary" => "Undo a manual « Mark as sent ». Screen only (session cookie, same origin: 403 screen_only for a token) and refused during an impersonation (403 impersonation_refused). Requires administratio. 422 not_manual.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/administration/invoices/{id}/refresh-delivery" => { "post" => {
        "summary" => "Ask Recommand for the delivery status of a sent invoice. Screen only (session cookie, same origin: 403 screen_only for a token) and refused during an impersonation (403 impersonation_refused). Requires administratio. 502 recommand_error.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/administration/invoices/{id}/credit-note" => { "post" => {
        "summary" => "Create the credit note DRAFT of an issued invoice (the only way to correct it). Screen only (session cookie, same origin: 403 screen_only for a token) and refused during an impersonation (403 impersonation_refused). Requires administratio. 201 sales_invoice; 422 not_creditable.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/administration/invoices/{id}/duplicate" => { "post" => {
        "summary" => "A new DRAFT that takes over the client, title and lines of an invoice (not a credit note; an advance deduction does not follow). Screen only (session cookie, same origin: 403 screen_only for a token) and refused during an impersonation (403 impersonation_refused). Requires administratio. 201 sales_invoice; 422 not_duplicable.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/administration/invoice-templates" => {
        "get" => {
          "summary" => "The e-mail message of the invoices, by structure and pole: administration_invoice_templates {context, bar, structures [{id, name, template {id, subject, body, updated_at} or null, poles [{id, name, template}]}], default {subject, body}, variables}. Requires administratio."
        },
        "put" => {
          "summary" => "Write the message of a structure (structure_id) or of one of its poles (+ pole_id): subject, body (HTML, with {variables}). Screen only (session cookie, same origin: 403 screen_only for a token) and refused during an impersonation (403 impersonation_refused). Requires administratio. template; 422 invalid; 404 for another hub."
        },
        "delete" => {
          "summary" => "Back to the more general message (structure_id, pole_id): the template is deleted. Screen only (session cookie, same origin: 403 screen_only for a token) and refused during an impersonation (403 impersonation_refused). Requires administratio. 204."
        }
      },
      "/my/administration/invoice-templates/template" => { "get" => {
        "summary" => "The message of a perimeter as it goes out (its own, else inherited, else the default text) and its preview on the latest issued invoice or a sample: modele {structure_id, pole_id, own, subject, body, preview {subject, html, invoice}}. Requires administratio.",
        "parameters" => %w[structure_id pole_id].map { |name| { "name" => name, "in" => "query", "required" => name == "structure_id", "schema" => { "type" => "integer" } } }
      } },
      "/my/administration/invoice-templates/preview" => { "post" => {
        "summary" => "The preview of a message not yet saved (structure_id, pole_id, subject, body): apercu {subject, html, invoice}. Writes nothing. Requires administratio."
      } },
      # v2 (A11) : les factures d'achat Peppol à traiter (lentille administratio).
      "/my/administration/peppol" => { "get" => {
        "summary" => "The purchase invoices received by Peppol in the current hub, as the v1 /administratio/peppol-invoices screen lists them (sales invoices never). " \
                     "Requires administratio (403 insufficient_scope otherwise). administration_peppol {context, bar (as /my/administration/home), view (to_process|processed), " \
                     "counts {to_process, processed}, columns {table (peppol_a_traiter|peppol_traitees), order, hidden, required, default, labels}, " \
                     "rows (to_process: [{id, date, supplier, vat, number, subject, ttc_cents, credit_note, payment {paid, label}, pdf}]; " \
                     "processed: [{id, date, name, supplier, number, status {key, label}, by, processed_on, ttc_cents, credit_note, expense {id, name, url} or null, put_back}]), " \
                     "total, cap, truncated, totals {ttc_cents}, links}.",
        "parameters" => [ { "name" => "view", "in" => "query", "required" => false, "schema" => { "type" => "string", "enum" => %w[to_process processed] } } ]
      } },
      "/my/administration/peppol/{id}" => { "get" => {
        "summary" => "One purchase invoice of the current hub for the drawer; 404 for another hub or a sales invoice. invoice {id, name, status, date, number, subject, communication, " \
                     "fournisseur {name, vat, email, pays}, ht_cents, vat_cents, ttc_cents, vat_groups [{rate, ht_cents, vat_cents}], credit_note, received, payment, pdf {name, url} or null, " \
                     "traitement {by, le, expense} or null, gestures {create, attach, dismiss, put_back}; while pending: verrou_creation (the closed fiscal year message, or null), " \
                     "proposals [{id, name, date, gap, supplier, reference, status, ttc_cents, gap_cents, justifiee, url, lock, level {key, label}, reasons, alerts, best}] " \
                     "(BillitInvoice::ProposalsList, best first), search_query {q, results} (expenses without an invoice, by name, supplier, reference)}.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ] + [ { "name" => "q", "in" => "query", "required" => false, "schema" => { "type" => "string" } } ]
      } },
      "/my/administration/peppol/fetch" => { "post" => {
        "summary" => "Fetch the Recommand inbox now (the job does it hourly). Requires administratio. statement {fetched, errors, message, to_process}; " \
                     "422 recommand_not_configured; 502 recommand_unreachable (nothing is changed)."
      } },
      "/my/administration/peppol/{id}/create" => { "post" => {
        "summary" => "Create the expense from a pending purchase invoice, at its amounts and rates, with its PDF (v1 convert). 201 {invoice, expense {id, name, url}, message}; " \
                     "422 already_processed, fiscal_year_closed (the invoice date falls in a closed fiscal year) or invalid.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/administration/peppol/{id}/attach" => { "post" => {
        "summary" => "Attach a pending purchase invoice to an expense of the hub (v1 attach): the expense gets the PDF, and the VAT and supplier of the invoice. " \
                     "{invoice, expense, message}; 404 for an expense of another hub; 422 already_processed, expense_taken, fiscal_year_closed or invalid.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
        "requestBody" => { "required" => true, "content" => { "application/json" => { "schema" => { "type" => "object", "required" => %w[expense_id],
                           "properties" => { "expense_id" => { "type" => "integer" } } } } } }
      } },
      "/my/administration/peppol/{id}/dismiss" => { "post" => {
        "summary" => "Set a pending purchase invoice aside: already in the books otherwise; nothing is created. {invoice, message}; 422 already_processed.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/administration/peppol/{id}/restore" => { "post" => {
        "summary" => "Put an invoice set aside back in the queue. {invoice, message}; 422 already_processed when it was not set aside.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      # v2 (A21) : les exercices d'une structure (lentille administratio ; gestes réservés aux admins du hub).
      "/my/administration/fiscal-years" => { "get" => {
        "summary" => "The fiscal years of one structure of the current hub, as the v1 /administratio/fiscal-years screen lists them (created on demand, calendar years); " \
                     "structure_id of another hub falls back to the hub's default structure. Requires administratio (403 insufficient_scope otherwise). " \
                     "administration_fiscal_years {context, bar, structure {id, name}, subtitle, help, admin, fiscal_years [{id, label, period, year, state {key (closed|to_close|current), label}, " \
                     "revenues_cents, expenses_cents, result_cents}]}.",
        "parameters" => %w[structure_id fiscal_year].map { |name| { "name" => name, "in" => "query", "required" => false, "schema" => { "type" => "string" } } }
      } },
      "/my/administration/fiscal-years/{id}" => { "get" => {
        "summary" => "One fiscal year of the current hub for the drawer (404 for another hub): the list row plus structure, closing {text, effect, seal} or null, base, " \
                     "chiffres, checks [{key, blocking, level, label, help, number, elements [{label, detail, url, fiscal_year_id}], plus}] (null once closed), cloturable, " \
                     "categories, treasury, debts, receivables, records, annual_accounts {states, patrimoine, pdf {label, url}}, annex {frozen, patrimoine, texts}, " \
                     "approbation {step, overdue, text, waiver, assembly_id, waiver_granted, submitted_on, assemblies [{key, label}]}, " \
                     "gestes {close, reopen, annex, approval} (hub admins only), confirmations {close, reopen}, journal.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/administration/fiscal-years/{id}/close" => { "post" => {
        "summary" => "Close the fiscal year (freezes its figures and locks its pieces), as the v1 screen. Hub admins only (403 forbidden). {fiscal_year, message}; " \
                     "422 fiscal_year_not_closable while a blocking check stays open, already_closed.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/administration/fiscal-years/{id}/reopen" => { "post" => {
        "summary" => "Reopen a closed fiscal year with a reason (reason), kept in the piece journal. Hub admins only. {fiscal_year, message}; 422 reopen_reason_required, " \
                     "reopen_approved (the AG approved it), reopen_following_closed, not_closed.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ] + [ { "name" => "motif", "in" => "query", "required" => true, "schema" => { "type" => "string" } } ]
      } },
      "/my/administration/fiscal-years/{id}/annex" => { "patch" => {
        "summary" => "Save the annex of an open fiscal year: annexe {regles_evaluation, droits_engagements, informations, patrimoine {key: euros « 1.234,56 »}}. " \
                     "Hub admins only. {fiscal_year, message}; 422 fiscal_year_closed_annex once closed, invalid_amount {fields} for an unreadable amount (two decimals at most).",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/administration/fiscal-years/{id}/approval" => { "patch" => {
        "summary" => "Record the general assembly approval of a closed fiscal year: approbation {assembly_id (null withdraws it), waiver_granted, submitted_on}; only the keys sent change. " \
                     "Hub admins only. {fiscal_year, message}; 422 fiscal_year_approve_open for an open year, invalid (assembly of another structure or before the year end, " \
                     "filing before the assembly).",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      # v2 (F1b) : la lentille Finances en React, en lecture (scope financio).
      "/my/finances/overview" => {
        "get" => {
          "summary" => "The first screen of « Chiffres » (/app/finances, « En bref »): frame {structure_id (id or all), structure_name, structures [{id, name, empty}] " \
                       "(only when the hub has several), empty, freshness {state empty|stale|fresh|unknown, title, text}, ask_url}, title, subtitle, year, years, " \
                       "and unless the structure is empty: verdict {key ok|watch|tight|unknown, title, text, consolidated}, kpis {available, autonomy, result (negative), " \
                       "to_collect (late)} each {label, value, sub, calculation}, months {title, revenues, expenses, projected, note, ticks [{label, percent}], items " \
                       "[{letter, projected, revenues, expenses (percents of the scale), tip}]}, poles {title, columns, rows [{label, color, revenues, expenses, result, " \
                       "negative}]} or null, decide [{key late|quotes|documents|without_pole|budget, title, detail, url}] (empty for a past year), time {title, rows " \
                       "[{label, hours, share}]} or null, board_sheet_url (the one-page PDF for the board, opened with the session). Every computed amount carries " \
                       "calculation {title, open_label, lines [{op, label, value, url, hint}], more, more_text, hover_count, hover_more_text, result, note, links [{label, url}], " \
                       "click_hint} (« D'où vient ce chiffre ? »). Amounts come formatted. Requires financio; structure_id all = every structure, " \
                       "an unknown or foreign id = the hub's default structure; an unknown year reads as the current one.",
          "parameters" => [ { "name" => "structure_id", "in" => "query", "schema" => { "type" => "string" } },
                            { "name" => "year", "in" => "query", "schema" => { "type" => "integer" } } ]
        }
      },
      "/my/finances/treasury" => {
        "get" => {
          "summary" => "The Finances treasury screen (/app/finances/treasury, « Trésorerie »): frame (as /my/finances/overview), title, subtitle, and unless " \
                       "the structure is empty: accounts {title, total_label, total, calculation, items [{id, name, structure (when all structures), balance, negative, " \
                       "bar, last_movement}]}, projection {title, hint, line, months, rows [{key start|receivables|habitual|payables|planned|running|end, label, " \
                       "hint, strong, cells [{value, tone strong|zero|plus|minus, calculation}]}], threshold {label, cells [{below, text}]} (null without a threshold), " \
                       "method}, receivables and payables {title, total, calculation, empty, items [{id, name, who, due, late, amount}] (12 at most), more}, " \
                       "planned {title, add, empty, withdraw, withdraw_confirm, withdrawn, not_yours, items [{id, due, name, by, amount, mine}]}. mine = the user reported it and it " \
                       "is still planned: DELETE /financio/planned_expenses/{id} withdraws it. " \
                       "chart (SVG geometry and legend of the balance curve), moves {title, empty, more, more_url, items [{amount, positive, label}]}. Requires financio.",
          "parameters" => [ { "name" => "structure_id", "in" => "query", "schema" => { "type" => "string" } } ]
        }
      },
      "/my/finances/ledger" => {
        "get" => {
          "summary" => "The Finances ledger screen (/app/finances/ledger, « Recettes et dépenses »): frame, title, subtitle, periods {label, items [{key ytd|last_year|rolling, " \
                       "label, current}]}, and unless the structure is empty: totals [{key revenues|expenses|result, label, value, negative, sub, calculation}], " \
                       "hundred [{key, title, empty, parts [{label, share, unclassified}]}] (shares add up to 100), lines [{key, title, previous, all_records, " \
                       "all_records_url, coverage, items [{label, unclassified, url, delta, delta_tone good|bad|neutral, value, calculation, bar, previous_bar}]}] " \
                       "(10 categories at most), team {title, hint, empty, columns, not_member, rows [{name, member, paid, paid_calculation, billable, semos}]}. " \
                       "Requires financio; an unknown period reads as ytd.",
          "parameters" => [ { "name" => "structure_id", "in" => "query", "schema" => { "type" => "string" } },
                            { "name" => "period", "in" => "query", "schema" => { "type" => "string", "enum" => %w[ytd last_year rolling] } } ]
        }
      },
      "/my/finances/records" => {
        "get" => {
          "summary" => "The Finances pieces screen (/app/finances/records, « Les pièces »): every revenue or expense of the period with its document, read only, " \
                       "30 per page. frame, title, subtitle, periods, kinds [{key expenses|revenues, label, current}], filters {category {label, all, current, " \
                       "options [{value, label}]} (none = unclassified), pole {label, all, current, options} (none = without a pôle: for expenses, the " \
                       "common costs), clear}, summary, columns, empty, records [{id, date, name, who, poles, category, amount, document {label, url} or null, " \
                       "missing}], pagination {label, page, pages, text}. common=1 is read as pole=none for expenses. Requires financio.",
          "parameters" => [ { "name" => "structure_id", "in" => "query", "schema" => { "type" => "string" } },
                            { "name" => "period", "in" => "query", "schema" => { "type" => "string", "enum" => %w[ytd last_year rolling] } },
                            { "name" => "kind", "in" => "query", "schema" => { "type" => "string", "enum" => %w[expenses revenues] } },
                            { "name" => "category", "in" => "query", "schema" => { "type" => "string" } },
                            { "name" => "pole", "in" => "query", "schema" => { "type" => "string" } },
                            { "name" => "common", "in" => "query", "schema" => { "type" => "string" } },
                            { "name" => "page", "in" => "query", "schema" => { "type" => "integer" } } ]
        }
      },
      "/my/finances/poles" => {
        "get" => {
          "summary" => "The Finances pôles screen (/app/finances/poles, « Qui fait vivre quoi »): frame, title, subtitle, periods, pots {title, hint, empty, any, " \
                       "items [{kind common|pole|project, label, value, negative, closings}]} (closed statements of the period, as GET /financio/pots; shown " \
                       "even for an empty structure), and unless the structure is empty: waterfall {title, hint, height, zero, coverage [text], bars [{label, " \
                       "kind pole|outside|common|result, value, negative, bottom, height, value_bottom, calculation}]} (pixel geometry out of height), cards [{id, " \
                       "label, unlinked, unlinked_text, figures [{key revenues|direct|contribution, label, value, calculation}], hours {text, split, billable_bar, " \
                       "semos_bar, per_hour_label, per_hour, per_hour_calculation} or null}], common {title, hint, total, items [{label, value, share, url}]}. " \
                       "Requires financio.",
          "parameters" => [ { "name" => "structure_id", "in" => "query", "schema" => { "type" => "string" } },
                            { "name" => "period", "in" => "query", "schema" => { "type" => "string", "enum" => %w[ytd last_year rolling] } } ]
        }
      },
      "/my/finances/semos" => {
        "get" => {
          "summary" => "The Finances Semos screen (/app/finances/semos, « Les Semos »), for the whole hub (Semos have no structure): frame, title, subtitle, open, " \
                       "not_open (when the hub has not opened Semos), and once open: kpis [{key circulation|pot|ratio|floor, label, value, sub, good}], " \
                       "chain {ok, text}, flags {labels, cleared, rejected, note_required, to_review [{id, user, line, reason}], reviewed [{id, user, line, " \
                       "cleared, decision}]} (review with PATCH /financio/semos/flags/{id}/clear or /reject {note}), months {title, hint, columns, rows [{month, " \
                       "created, created_parts, exchanged, melted, absorbed, ratio}], total}, poles {title, empty, items [{label, color, value}]}, history " \
                       "(null without recognised history hours). Totals only, no personal balance. Requires financio.",
          "parameters" => [ { "name" => "structure_id", "in" => "query", "schema" => { "type" => "string" } } ]
        }
      },
      "/my/finances/decide" => {
        "get" => {
          "summary" => "The Finances decide screen (/app/finances/decide, « Décider ensemble »): frame, title, subtitle, signals {title, none, items [{key " \
                       "below_threshold|late_receivables|pending_quotes|missing_documents, level watch|act|follow, level_label, title, body, items [{label, days, " \
                       "amount}], moves [{label, url}]}]}, simulator (null without a safety threshold or for an empty structure) {labels, threshold_cents, " \
                       "spend_max_cents, extra_max_cents, step_cents, months [{label, end_cents}]}: the starting point of a draft computed in the browser, " \
                       "nothing is saved; actions {title, body, planned, planned_url, ask, ask_url}. Requires financio.",
          "parameters" => [ { "name" => "structure_id", "in" => "query", "schema" => { "type" => "string" } } ]
        }
      },
      "/my/finances/unit_costs" => {
        "get" => {
          "summary" => "The Finances costs and budget screen (/app/finances/costs-and-budget, « Coûts et budget »): frame, title, subtitle, no_data, trainings " \
                       "{title, hint, columns, rows [{id, name, url, totals, participants, revenue_pp, cost_pp {value, calculation}, margin_pp {value, negative, " \
                       "calculation}]}}, designs {title, hint, none, missing, columns, rows [{id, name, url, area, expenses, hours, per_m2 {value, calculation}]}}, budget " \
                       "{title, export, export_url (the CSV stays GET /financio/budget), hint, poles [{label, revenues, expenses, result, negative, lines " \
                       "[{kind revenue|expense, kind_label, category, amount}]}]}. Requires financio.",
          "parameters" => [ { "name" => "structure_id", "in" => "query", "schema" => { "type" => "string" } } ]
        }
      },
      "/my/finances/mileage" => {
        "get" => {
          "summary" => "The Finances mileage screen (/app/finances/mileage, « Nos kilomètres »), for the hub's missions (km have no structure): frame, title, " \
                       "subtitle, periods, empty (when no km on the period), and otherwise kpis [{key km|cost|co2|shared, label, value, sub, tone, calculation}], " \
                       "months {title, hint, legend [{label, color}], items [{month, label, km, per_hour, parts [{label, color, km, height}]}]}, missions " \
                       "{title, columns, no_hours, rows [{name, pole, km, trips, per_trip, hours, per_hour, per_hour_bar}]} (15 at most), drivers {title, " \
                       "rate, hint, items [{name, trips, km, amount, bar}]}, shared {title, hint, columns, items [{day, mission, cars, avoidable}]} (8 at " \
                       "most), coverage (null under 1 %). Requires financio.",
          "parameters" => [ { "name" => "structure_id", "in" => "query", "schema" => { "type" => "string" } },
                            { "name" => "period", "in" => "query", "schema" => { "type" => "string", "enum" => %w[ytd last_year rolling] } } ]
        }
      },
      "/my/finances/method" => {
        "get" => {
          "summary" => "The Finances method screen (/app/finances/method, « Comment lire ces chiffres »): frame, title, subtitle, trust (null when empty) {title, items [{value, label}]}, sources {title, items " \
                       "[{key, name, what, state fresh|stale|never, last}]}, bridge (null for an empty structure) {title, intro, note, columns, rows [{key, " \
                       "label, total, revenues, expenses}]}, agreements {title, items [{title, body}]}, shows {title, items}, accounts {title, body}, " \
                       "glossary {title, items [{term, definition}]}. Requires financio.",
          "parameters" => [ { "name" => "structure_id", "in" => "query", "schema" => { "type" => "string" } } ]
        }
      },
      "/my/finances/planned_expense_form" => {
        "get" => {
          "summary" => "What the « Signaler une dépense prévue » form offers: frame, labels, created (the confirmation text), default_structure_id, " \
                       "min_date, poles [{id, label}] (enabled), structures [{id, name}], categories (enabled expense labels). The form posts to " \
                       "POST /financio/planned_expenses. Requires financio.",
          "parameters" => [ { "name" => "structure_id", "in" => "query", "schema" => { "type" => "string" } } ]
        }
      },
      # v2 (A22) : le budget annuel d'une structure (lentille administratio).
      "/my/administration/budget" => {
        "get" => {
          "summary" => "The Administratif budget screen (/administratio/budget): the shell (context, bar) and structure {id, name}, year, years, admin, " \
                       "budget (null until created, then {id, status {key draft|approved, label}, banner {title, effect}, elapsed_percent, elapsed, indicators " \
                       "[{key, label, actual_cents, budget_cents}], sections [{key revenue|expense, label, rows [{key, row_id, direction, pole, pole_label, " \
                       "category, category_label, outside_budget, budget_cents, actual_cents, gap_cents, unfavourable, percent, budgeter_cents, " \
                       "confirmation_retrait}], total}], notes, reconciliation_help, gestures {rows, notes, prefill, approve, remove}, confirmations, " \
                       "preremplir, approval {help, assembly, assemblies [{key, label}], new_assembly, admins_only}, poles, categories}), " \
                       "vide (the two ways to create it). Requires administratio; a structure of another hub selects the hub's default structure.",
          "parameters" => [ { "name" => "structure_id", "in" => "query", "schema" => { "type" => "integer" } },
                            { "name" => "year", "in" => "query", "schema" => { "type" => "integer" } } ]
        },
        "post" => {
          "summary" => "Create the year's budget {structure_id, year, prefill}: blank, or prefilled with the previous year's actuals (on an existing draft, " \
                       "preremplir replaces its lines). {budget, message}; 404 not_found for a structure_id that is not of this hub; 422 budget_approved on an approved budget, " \
                       "already_exists {budget_id} without preremplir when the budget exists."
        }
      },
      "/my/administration/budget/{id}" => { "patch" => {
        "summary" => "Save the notes of a draft budget {notes}. {budget, message}; 422 budget_approved once approved; 404 for another hub.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/administration/budget/{id}/approval" => {
        "patch" => {
          "summary" => "Record the general assembly that approved the budget {assembly_id}: the budget freezes. Hub admins only (403 forbidden); " \
                       "422 invalid for a missing assembly or one of another structure or hub.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        },
        "delete" => {
          "summary" => "Withdraw the approval: the budget becomes an editable draft again. Hub admins only (403 forbidden).",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        }
      },
      "/my/administration/budget/{id}/lines" => { "post" => {
        "summary" => "Add a line to a draft budget {direction revenue|expense, pole_id (null: common), category (null: the rest of the pole), amount in euros " \
                     "« 1.234,56 »}. {budget, message, row_id}; 422 invalid_amount (two decimals at most), budget_approved, invalid.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/administration/budget/lines/{id}" => {
        "patch" => {
          "summary" => "Change a budget line: only the keys sent (amount, direction, pole_id, category). {budget, message, row_id}; 422 invalid_amount, " \
                       "budget_approved, invalid; 404 for another hub.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        },
        "delete" => {
          "summary" => "Remove a line of a draft budget; its actuals become unbudgeted. {budget, message}; 422 budget_approved.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        }
      },
      # v2 : les Recettes d'Administratif (lentille administratio), sur le patron des Dépenses.
      "/my/administration/revenues" => { "get" => {
        "summary" => "The Administratif revenues list in the current hub, filtered like the v1 /administratio/revenues screen (same parameter names; pole_id filters " \
                     "the revenue's single pole, « aucun » for none). Requires administratio (403 insufficient_scope otherwise). administration_revenues {context, bar, " \
                     "filters (as /my/administration/expenses), tabs [{key, label, number}] (confirmed, draft, received), columns {table: revenues, …}, " \
                     "rows [{id, date, number, allocation, pole {id, name, color} or null, amount_excl_vat, category, name, client {name, url} or null, species, " \
                     "project [names], vat_rate, multi_rate, status {key, label}, received_at, payment_method, record {state (present|missing|internal|attendu), number, url, title}, " \
                     "rapprochements, accounts, total_incl_vat, contribution (cents or null), field_values}], total, cap, truncated, totals {amount_excl_vat, total_incl_vat}, none, links}.",
        "parameters" => %w[structure_id fiscal_year status q quarter pole_id project_id amount_min amount_max receipt].map do |name|
          { "name" => name, "in" => "query", "required" => false, "schema" => { "type" => "string" } }
        end
      },
        "post" => {
          "summary" => "Create a revenue from the drawer form (Nouvelle recette, or Dupliquer once saved): the fields of /my/administration/revenues/form, " \
                       "amount_euros typed HT, or TTC with vat_included, contribution_euros (« 12.345,67 » reads; an unreadable amount is a 422, never 0), " \
                       "lines_attributes, allocations_attributes, documents[] added. Requires administratio. 201 recette (the fiche); " \
                       "422 {error {code invalid|fiscal_year_closed, messages, fields}}; 404 for a contact, structure or pole of another hub."
        } },
      "/my/administration/revenues/form" => { "get" => {
        "summary" => "The revenue form of the drawer (v1 administratio/revenues/_form) in the current hub. Requires administratio. form {field_values {id (null for a new one), " \
                     "name, structure_id, status, contact_id, contact (its name or null), category, legal_rubric (empty: follows the category), vat_included, amount_euros (as typed, « 1234,50 »), vat_rate, " \
                     "pole_id, contribution_euros, registration_income, payment_method, date, received_at, notes (plain text) or notes_html (rich text, wins over notes), lines [{id, label, amount_euros, vat_rate}], " \
                     "allocations [{id, project_id, project (its name), amount_euros, note}], receipts [{id, name}], locked, peppol}, options {structures, statuses, rate, sections, " \
                     "encaissements, categories, poles} (this hub only; contacts and projects are searched at /my/administration/contacts and /projects)}. id: that revenue; duplicate: its copy (amounts empty, today's date, draft); " \
                     "neither: a new revenue with the v1 defaults; from_transaction: a new revenue prefilled from a movement of this hub (label, dates, bank transfer, received, its amount including VAT; " \
                     "another hub's movement is ignored). 404 for another hub.",
        "parameters" => %w[id duplicate from_transaction].map { |name| { "name" => name, "in" => "query", "required" => false, "schema" => { "type" => "integer" } } }
      } },
      "/my/administration/revenues/{id}/field" => { "patch" => {
        "summary" => "Inline edit of ONE cell of the revenues table (v1 PATCH /administratio/revenues/:id/champ, same whitelist and gestures): field in category, status, " \
                     "received_at, pole_id, contact_id, date, name, amount_excl_vat, total_incl_vat, vat_rate, project_id, payment_method; value as typed. " \
                     "Requires administratio. row (the row as in the list). 422 {error {code invalid|fiscal_year_closed, field, messages}}; 404 for an id of another hub.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
        "requestBody" => { "required" => true, "content" => { "application/json" => { "schema" => { "type" => "object",
                           "properties" => { "field" => { "type" => "string" }, "value" => {} }, "required" => [ "field" ] } } } }
      } },
      "/my/administration/revenues/{id}/receipts/{attachment_id}" => { "delete" => {
        "summary" => "Remove ONE supporting document of a revenue (kept, and logged in the piece journal). Requires administratio. revenue (the drawer fiche); " \
                     "422 fiscal_year_closed in a closed fiscal year.",
        "parameters" => %w[id attachment_id].map { |name| { "name" => name, "in" => "path", "required" => true, "schema" => { "type" => "integer" } } }
      } },
      "/my/administration/revenues/{id}" => { "get" => {
        "summary" => "One revenue of the current hub for the list drawer (v1 administratio/revenues/_detail). Requires administratio; 404 for another hub. " \
                     "revenue {id, number, status, client {name, url}, species, label, ttc_cents, ht_cents, vat_cents, rate, contribution_cents, " \
                     "invoice {label, url, credit_note, sending {channel, status {key, label}}} or null (its sales invoice and how it was sent: Peppol, email…), issue_invoice (url when none), " \
                     "peppol (imported from Peppol), rows, date, collection_date, collection_mode, category, section, pole, structure, registrations, " \
                     "ventilation, receipts, receipt_required, origine_interne (why no document is expected), transactions, settled, accounts, locked, " \
                     "suppression {possible, reason_required, refusal (reconciled|closed_fiscal_year|invoiced|null)}, journal, links {page, duplicate_invoice}}.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      },
        "patch" => {
          "summary" => "Update a revenue from the drawer form: the fields of /my/administration/revenues/form, lines_attributes and allocations_attributes, " \
                       "documents[] (multipart files or direct-upload signed_ids, added). Requires administratio. revenue (the fiche); " \
                       "422 {error {code invalid|fiscal_year_closed, messages, fields}}; 404 for an id (revenue, contact, structure, pole) of another hub.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        },
        "delete" => {
          "summary" => "Delete a revenue, as the v1 screen: reason required when it is numbered; 422 undeletable when reconciled, invoiced or without the reason, " \
                       "422 fiscal_year_closed in a closed fiscal year. Requires administratio. 204.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                            { "name" => "reason", "in" => "query", "required" => false, "schema" => { "type" => "string" } } ]
        } },
      # v2 (A7) : la Caisse d'Administratif (lentille administratio).
      "/my/administration/cash" => { "get" => {
        "summary" => "The cash box (cash_register) of ONE structure of the current hub, like the v1 /administratio/cash screen: structure_id (the hub's default " \
                     "structure when absent or not in this hub), fiscal_year (a year, or all). The caisse is created on demand as in v1. Requires administratio " \
                     "(403 insufficient_scope otherwise). administration_cash_register {context, bar (as /my/administration/home), cash_register {id, name, structure_id}, " \
                     "solde {cents, entries, exits, negatif} (all dates, signed sum in cents), period {from, until} or null, " \
                     "totals {number, entries, exits, net} (the exercice), columns {table: caisse, order, hidden, required, default, labels}, " \
                     "rows [movement rows as /administratio/transactions: amount_cents signed, direction, source_kind, reconciled_document {type, id, name, url}, " \
                     "frozen, fiscal_locked, edit_fields, deletable] (newest first, at most plafond), cap, truncated, " \
                     "closings [{from, until, label}] (closed fiscal years of the structure: no movement is written there), categories, ledger_url}. " \
                     "Writes go through /administratio/transactions (cash_account_id = caisse.id): amounts read strictly (1 234,56; 12,345 is refused).",
        "parameters" => %w[structure_id fiscal_year].map do |name|
          { "name" => name, "in" => "query", "required" => false, "schema" => { "type" => "string" } }
        end
      } },
      # v2 : les Frais kilométriques d'Administratif (A12, lentille administratio).
      "/my/administration/mileage" => { "get" => {
        "summary" => "The Administratif mileage claims of the current hub as the v1 /administratio/mileage_claims table shows them: an admin of the hub sees every " \
                     "claim, a member only theirs. The period is the chosen exercice (the structure's own fiscal year when it has one, else the calendar year; " \
                     "none for « all »), a claim being placed at its creation date; the structure does not filter claims, as in v1. Requires administratio " \
                     "(403 insufficient_scope otherwise). administration_mileage {context, bar (as /my/administration/home), filters {status}, " \
                     "tabs [{key, label, number}] (counted on the exercice), columns {table: mileage_claims, order, hidden, required, default, labels}, " \
                     "rows [{id, reference, requester, period, journey, kilometers, rate_cents, amount_cents, status {key, label}, expense {id, name} or null, " \
                     "created, amount_locked, edit_fields}] (at most plafond), total, cap (5000), truncated, totals {amount, kilometers} (whole filter), admin, " \
                     "aucune, review}. The drawer and the actions (approve, reject, mark_paid, field, update) are /administratio/mileage_claims/{id}.",
        "parameters" => %w[structure_id fiscal_year status].map do |name|
          { "name" => name, "in" => "query", "required" => false, "schema" => { "type" => "string" } }
        end
      } },
      # v2 (A24) : les Réglages d'Administratif (lentille administratio).
      "/my/administration/structures" => {
        "get" => {
          "summary" => "The legal structures of the current hub, like the v1 /administratio/structures screen. Requires administratio (403 insufficient_scope " \
                       "otherwise). administration_structures {context, bar, structures [{id, name, default, enterprise_number, vat_regime {key, label}, " \
                       "address, email, phone, iban, website, terms_url, next_invoice_number, recommand_company_id, expenses, revenues, missing (what a quote " \
                       "still lacks), deletable}], regimes [{key, label}], links {invoice_messages}}."
        },
        "post" => {
          "summary" => "Add a structure (name, enterprise_number, vat_regime). Requires administratio. 201 {structure_id, message}; " \
                       "422 {error {code invalid, messages, fields}}."
        }
      },
      "/my/administration/structures/{id}" => {
        "patch" => {
          "summary" => "Update a structure of the current hub: name, enterprise_number, vat_regime, default (only one per hub), address, email, phone, iban, " \
                       "website and terms_url (http(s) only), next_invoice_number (never below an issued invoice), recommand_company_id. Requires administratio. " \
                       "{structure_id, message}; 422 {error {code invalid, messages, fields}}; 404 for another hub.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        },
        "delete" => {
          "summary" => "Delete a structure that carries nothing (no expense, revenue, sales invoice, cash account or VAT declaration): 422 undeletable " \
                       "otherwise. Requires administratio. {message}; 404 for another hub.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        }
      },
      "/my/administration/categories" => {
        "get" => {
          "summary" => "The finance categories of the current hub, like the v1 /administratio/categories screen. Requires administratio. administration_categories " \
                       "{context, bar, active and archived [{id, label, kind {key, label}, enabled, system, expenses, revenues, leading, latest}] (input order), " \
                       "hors_liste [{label, expenses, revenues, side}] (labels typed on pieces but not in the list), sides [{key, label}]}."
        },
        "post" => {
          "summary" => "Add a category, or adopt an unlisted label: label, kind (expense, revenue, both). Requires administratio. 201 {category_id, message}; " \
                       "422 {error {code invalid, messages, fields}} (a duplicate label, case ignored)."
        }
      },
      "/my/administration/categories/{id}" => {
        "patch" => {
          "summary" => "Rename a category (the pieces that carry it follow, except in a closed fiscal year), change its kind, archive or restore it " \
                       "(enabled). A label set by My Semisto itself (system) is not renamed. Requires administratio. {message} (with the moved and kept counts); " \
                       "422 {error {code invalid, messages, fields}}; 404 for another hub.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        },
        "delete" => {
          "summary" => "Delete a category. Used by pieces: replace_with (a category of this hub) receives them; when some keep the label (closed fiscal " \
                       "year) the category is archived instead. Requires administratio. {result deleted|archived, message}; 422 invalid (in use without " \
                       "replace_with, system label); 404 for another hub.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                            { "name" => "replace_with", "in" => "query", "required" => false, "schema" => { "type" => "integer" } } ]
        }
      },
      "/my/administration/categories/{id}/move" => { "patch" => {
        "summary" => "Move a category one step up or down among the categories of the same state (direction up|down, 422 otherwise). Requires administratio. " \
                     "{moved, message}.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "direction", "in" => "query", "required" => true, "schema" => { "type" => "string", "enum" => %w[up down] } } ]
      } },
      "/my/administration/categories/attach" => { "post" => {
        "summary" => "An unlisted label joins an existing category: from (the label), into (a category id of this hub, 404 otherwise). Its pieces receive the " \
                     "category, except in a closed fiscal year. Requires administratio. {message}."
      } },
      "/my/administration/coda" => {
        "get" => {
          "summary" => "The CODA import screen, like v1 /administratio/coda-imports. Requires administratio. administration_coda {context, bar, accounts " \
                       "[{id, name, iban}] (bank accounts of the hub), imports [{id, at_time, account, file, period {from, until}, result, check {state ok|gap|inconnu, " \
                       "gap_cents, ledger_cents} or null when undone, by, defait}] (the 50 latest)}."
        },
        "post" => {
          "summary" => "Import a CODA statement for good, all or nothing: cash_account_id (a bank account of this hub, 404 otherwise), content (the text of the " \
                       "file the person dropped, at most 2 MB; Latin-1 is accepted), filename. No outbound call. Requires administratio. 201 {import_id, message}; " \
                       "422 {error {code coda_refused|no_file|too_large, messages}} (unreadable file, another account, unbalanced, closed fiscal year)."
        }
      },
      "/my/administration/coda/preview" => { "post" => {
        "summary" => "Preview a CODA statement: nothing is written. Same parameters as POST /my/administration/coda. Requires administratio. preview {account {id, name}, " \
                     "iban, iban_set, period {from, until}, balances {former_cents, new_cents}, accounts {create, adopt, skip, ignored}, transactions [{date, " \
                     "amount_cents, counterpart, memo, action create|adopt|skip|ignored, label}]}; 422 as the import."
      } },
      "/my/administration/coda/{id}" => {
        "get" => {
          "summary" => "One CODA import of the current hub: the row of GET /my/administration/coda plus balances, created, blocking (created movements already " \
                       "reconciled, which block undoing), file_url, transactions [{id, date, amount_cents, counterpart, memo, created, reconciled, dismissed, url}]. " \
                       "Requires administratio. 404 for another hub.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        },
        "delete" => {
          "summary" => "Undo a CODA import: the movements it created leave the ledger (with the reason in the piece journal), recognised ones lose their " \
                       "fingerprint, the trace stays. Requires administratio. {message}; 422 coda_refused when already undone or a created movement is reconciled.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        }
      },
      "/my/administration/journal" => { "get" => {
        "summary" => "The piece journal of the current hub (read only), as /administratio/journal: type (Expense, Revenue, Transaction, MileageClaim, FiscalYear, " \
                     "VatDeclaration), intent (an action), since and until (ISO dates; an unreadable date is ignored), offset (pages of 100). Requires administratio. " \
                     "administration_journal {context, bar, filters, options {types, gestures}, chain {intacte, first_broken}, total, page {offset, " \
                     "per_page, previous, following}, events [{id, sequence, action, label, at_time, who, source, record {type, type_label, reference, id, " \
                     "url or null when deleted}, structure, changes [{field, before, after}], reason, documents [{name, url}]}] (newest first)}.",
        "parameters" => %w[type intent since until offset structure_id fiscal_year].map do |name|
          { "name" => name, "in" => "query", "required" => false, "schema" => { "type" => "string" } }
        end
      } },
      # v2 : les Subsides d'Administratif (A23, lentille administratio).
      "/my/administration/subsidies" => {
        "get" => {
          "summary" => "The subsidies of ONE structure of the current hub, as the v1 /administratio/subsidies table: structure_id (the hub's default structure " \
                       "when absent or not in this hub). Requires administratio (403 insufficient_scope otherwise). administration_subsidies {context, bar " \
                       "(as /my/administration/home), subtitle, in_progress {granted_cents, received_cents, to_receive_cents} (granted subsidies only), " \
                       "columns {table: subsidies, order, hidden, required, default, labels}, rows [{id, title, funder, reference, project {id, name}, pole, " \
                       "status {key, label}, granted_cents, received_cents, to_receive_cents, justified_cents, to_justify_cents, decided_on, report_due_on, " \
                       "report {state: done|late|soon|later, label} or null}], totals {number, granted_cents, received_cents, to_receive_cents, justified_cents, " \
                       "to_justify_cents}, options {structures, statuses, poles}, empty, help}.",
          "parameters" => [ { "name" => "structure_id", "in" => "query", "required" => false, "schema" => { "type" => "string" } },
                            { "name" => "fiscal_year", "in" => "query", "required" => false, "schema" => { "type" => "string" } } ]
        },
        "post" => {
          "summary" => "Create a subsidy as the v1 form: title, structure_id, funder_id or funder_name, reference, status (requested, granted, refused, closed), " \
                       "granted_euros (read strictly: 12,345 or abc is refused under montant_illisible, never rounded), decided_on, period_starts_on, " \
                       "period_ends_on, report_due_on, reported_on, project_id, pole_id, notes. Anything from another hub is a 404. Requires administratio. " \
                       "201 {subsidy (as GET /my/administration/subsidies/{id}), message}; 422 invalid {messages, fields}."
        }
      },
      "/my/administration/subsidies/{id}" => {
        "get" => {
          "summary" => "One subsidy for the drawer: the list row plus structure, funder_id, funder_name, project_id, pole_id, announced_cents, period_starts_on, " \
                       "period_ends_on, reported_on, notes, installments [{id, name, reference, date, amount_cents, received, subsidies_section, category}] (linked " \
                       "revenues), expenses [{id, name, reference, date, amount_cents (excl. VAT), category}] (linked expenses), candidates {installments, expenses} " \
                       "(records of the structure that can still be linked, as v1). Requires administratio; 404 outside the current hub.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        },
        "patch" => {
          "summary" => "Update a subsidy with the fields of POST /my/administration/subsidies. 200 {subsidy, message}; 422 invalid {messages, fields}.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        },
        "delete" => {
          "summary" => "Delete a subsidy as v1: its linked revenues and expenses stay, without subsidy. 200 {message}.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        }
      },
      "/my/administration/subsidies/{id}/field" => { "patch" => {
        "summary" => "Edit ONE table cell, as the v1 inline cell: field (title, reference, status, granted, decided_on, report_due_on) and value (granted " \
                     "read strictly, dates in ISO 8601). 200 {row}; 422 invalid {messages, field, fields}.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/administration/subsidies/{id}/records" => { "post" => {
        "summary" => "Link pieces to the subsidy as v1: kind (installments = revenues, expenses) and ids[]; only pieces of the subsidy's structure " \
                     "without a subsidy are linked. 200 {subsidy, message, refusal [{name, messages}]} (records that refused the link).",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/administration/subsidies/{id}/records/{kind}/{record_id}" => { "delete" => {
        "summary" => "Unlink one piece (kind: installments or expenses) from the subsidy; the piece stays in the books. 200 {subsidy, message}; " \
                     "404 when it is not linked to this subsidy. The link is analytic: it stays free in a closed fiscal year, as v1.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "kind", "in" => "path", "required" => true, "schema" => { "type" => "string", "enum" => %w[installments expenses] } },
                          { "name" => "record_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/administration/columns/{table}" => {
        "patch" => {
          "summary" => "Remember the person's columns for an Administratif table (Administratio::TableColumns): order[] (the full order) and hidden[]. " \
                       "Unknown columns are ignored, required ones cannot be hidden. Requires administratio. columns {table, order, hidden, required, default, labels}; 404 unknown table.",
          "parameters" => [ { "name" => "table", "in" => "path", "required" => true, "schema" => { "type" => "string" } } ],
          "requestBody" => { "required" => true, "content" => { "application/json" => { "schema" => { "type" => "object",
                             "properties" => { "order" => { "type" => "array", "items" => { "type" => "string" } }, "hidden" => { "type" => "array", "items" => { "type" => "string" } } } } } } }
        },
        "delete" => {
          "summary" => "Back to the default columns of an Administratif table. Requires administratio. columns {…}; 404 unknown table.",
          "parameters" => [ { "name" => "table", "in" => "path", "required" => true, "schema" => { "type" => "string" } } ]
        }
      },
      # v2 : « Ajouter une activité » de l'Academy (lentille academio).
      "/my/academy/sessions/new" => {
        "get" => {
          "summary" => "The Academy « Ajouter une activité » form in the current hub, as the v1 /academio/activities/new screen builds it. Requires academio " \
                       "(the bearer's lens grant in this hub; 403 insufficient_scope otherwise). types [{id, name, color, description, steps (workflow steps)}]; " \
                       "with type (a training type of this hub): formulaire {type_id, name, days [{date, start, finish}], venue_id, facilitator_ids, price, deposit, vat, places, " \
                       "inscription, accommodation, launch_workflow, workflow_steps} prefilled from the type's template (Academio::NewSession.for_type), " \
                       "locations [{id, name, compatible}] (compatible with the type first) and facilitators [{id, name}] (the Academy directory plus the template's trainers); " \
                       "formulaire null and both lists empty otherwise. modes_inscription [{key, label}], links {new_type}.",
          "parameters" => [ { "name" => "type", "in" => "query", "required" => false, "description" => "Training type id; unknown ids give the type picker only.",
                              "schema" => { "type" => "integer" } } ]
        },
        "post" => {
          "summary" => "Create an Academy session the way the v1 form does (Academio::NewSession): academy project, default tools, training list and prices " \
                       "from the type, one Calendar session per dated day, base price, and the type's workflow started when start_workflow and the type has steps. " \
                       "Requires academio. Body session {training_type_id, name, training_location_id, price_euros, deposit_euros, vat_rate, max_participants, " \
                       "registration_mode (open|invitee|closed), requires_accommodation, start_workflow, facilitator_ids (contacts of this hub), days [{date (YYYY-MM-DD), starts, ends (HH:MM)}]}. " \
                       "201 session {id (project), session_id (training list recording), url (the v2 session page)}; 422 invalid {messages}.",
          "requestBody" => { "required" => true, "content" => { "application/json" => { "schema" => { "type" => "object", "required" => [ "session" ],
                             "properties" => { "session" => { "type" => "object" } } } } } }
        }
      },
      # v2 : les « Types d'activité » de l'Academy (lentille academio).
      "/my/academy/types" => { "get" => {
        "summary" => "The Academy activity types catalogue in the current hub, as the v1 /academio/types screen lists it (by name). Requires academio " \
                     "(the bearer's lens grant in this hub; 403 insufficient_scope otherwise). tabs and subtabs as /my/academy/activities, " \
                     "actions {add_type} (v2 url), types [{id, name, color, name_color, description (tags stripped), digest (template summary), " \
                     "base_price {label, price_cents, deposit_cents} or null (the first default category), steps (workflow steps), " \
                     "upcoming (sessions neither done nor cancelled the bearer can open), url, url_workflow (v2), activity_url (v1)}]. " \
                     "Writes go through POST/PATCH/DELETE /academio/types."
      } },
      "/my/academy/types/new" => { "get" => {
        "summary" => "The « new activity type » form of the current hub, as the v1 /academio/types/new screen fills it. Requires academio " \
                     "(403 insufficient_scope otherwise). nom, description, notes, site_web (empty), question {text, required}, experience, " \
                     "color (the first colour of the palette no type of the hub uses yet, else the last one), colors [{hex, name}], rates [], packs [], " \
                     "trainers [], offerable_trainers [{id, name}], emails [{key, label, active}], links {catalogue, activity (v1 activity page of the " \
                     "created type, « :id » to replace, where v1 sends you after creation)}. " \
                     "Create with POST /academio/types (same fields as PATCH /academio/types/{id})."
      } },
      "/my/academy/types/{id}" => { "get" => {
        "summary" => "One activity type of the current hub, as the v1 /academio/types/{id}/edit form fills it. Requires academio; 404 for a type of another hub. " \
                     "id, name, description, notes (HTML), notes_editable (false when the notes hold something other than files), notes_source_html (the notes with their files as <action-text-attachment sgid>, sent back by PATCH /academio/types/{id}), site_web, question {text, required}, experience, color, colors [{hex, name}] (the fixed palette), " \
                     "rates [{label, price_cents, deposit_cents, places}] (the first one is the base price), packs [{name, price_cents, deposit_cents}], " \
                     "trainers (contact ids), offerable_trainers [{id, name}], emails [{key, label, active}], " \
                     "cost_model {filled, participants, margin_percent, total_cost_cents, cost_per_seat_cents, advised_price_cents, charged_price_cents, participant_threshold}, " \
                     "attached_sessions (active sessions of the hub carrying the type, detached on delete), steps, links {catalogue, workflow, activity, cost_model} (React urls). " \
                     "Write with PATCH /academio/types/{id} (default_categories and default_packs as lines « label | price | deposit | spots »).",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/academy/types/{id}/workflow" => { "get" => {
        "summary" => "The workflow of an activity type, read only, as the v1 /academio/types/{id}/workflow canvas shows it. Requires academio; 404 for a type of another hub. " \
                     "type {id, name, color, url, activity_url}, phases [{key, label, hint, steps [{id, title, moment, moment_sentence, " \
                     "actions [{id, kind, kind_label, title, message, message_editable (false when the message holds something other than files), message_source_html (the message with its files as <action-text-attachment sgid>, sent back by the step write)}]}], already_in_place [{key, label, moment, text, active, replaced}]}] (six phases, in order).",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/academy/types/{id}/costs" => { "get" => {
        "summary" => "The cost model of an activity type, as the v1 calculator of /academio/types/{id}/edit fills it. Requires academio; 404 for a type of another hub. " \
                     "type {id, name, color, url}, calculation {estimation (the inputs and results of GET /academio/types/{type_id}/cost_model: lines [{kind, label, per, quantity, unit_cents}], " \
                     "participants, margin_percent, practiced_price_incl_vat_cents, vat_rate, source, price_incl_vat_cents…), source (sentence), distribute (false), " \
                     "taux_pot_commun (null), kinds {kind: {label, unit}}}, links {catalogue, record_sheet, activity}. " \
                     "Save with PATCH /academio/types/{type_id}/cost_model (the whole model is replaced by what is sent).",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/academy/types/{id}/sessions" => { "get" => {
        "summary" => "The page of an activity type, as the v1 /academio/activities/{id} screen shows it. Requires academio; 404 for a type of another hub. " \
                     "tabs, subtabs [{key, label, url}], type {id, name, color, description (no tags), site_web, notes_html, steps}, " \
                     "cost_model {price_cents} (price incl. VAT of the cost model, null without one), links {catalogue, record_sheet, workflow, cost_model, organize}, " \
                     "upcoming and past: the sessions of this type the person can open, in the shape of GET /my/academy/activities, " \
                     "next_class_sessions [{id, title, session, url, start, all_day}] (the next five).",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      # v2 : l'onglet « Annuaire » de l'Academy (lentille academio).
      "/my/academy/directory/participants" => { "get" => {
        "summary" => "Academy « Annuaire › Participant·es » in the current hub, as the v1 /academio/participants screen reads it. Requires academio " \
                     "(403 insufficient_scope otherwise). tabs, subtabs [{key, label, url}], total, page, pages (60 per page), " \
                     "filters {q, type_id, session_id, types [{id, name}], sessions [{id, name, du}] (latest first)}, " \
                     "people [{contact {id, name, initials, organisation, row (email, else phone, else null), url (the v2 card)}, " \
                     "activities [{id, name, url}] (the two latest), more_activities, feedbacks, balance_due_cents, asbl_member, last_visit (date or null)}]: " \
                     "one line per person registered (not cancelled) in an academy session the bearer can access. Same fields as the v1 screen, nothing more.",
        "parameters" => [
          { "name" => "q", "in" => "query", "required" => false, "schema" => { "type" => "string" } },
          { "name" => "type_id", "in" => "query", "required" => false, "schema" => { "type" => "integer" } },
          { "name" => "session_id", "in" => "query", "required" => false, "schema" => { "type" => "integer" } },
          { "name" => "page", "in" => "query", "required" => false, "schema" => { "type" => "integer" } }
        ]
      } },
      "/my/academy/directory/trainers" => { "get" => {
        "summary" => "Academy « Annuaire › Formateur·rices » in the current hub, as the v1 /academio/people/trainers screen reads it. Requires academio. " \
                     "tabs, subtabs, total, page, pages, actions {add (v2 url)}, " \
                     "people [{contact (as for participants), next_one {id, name, url, from, until} or null, upcoming, past, types [{id, name, color}]}]: " \
                     "contacts named facilitator of a session the bearer can access, proposed by an activity type, or tagged academy and formateur·rice.",
        "parameters" => [ { "name" => "page", "in" => "query", "required" => false, "schema" => { "type" => "integer" } } ]
      } },
      "/my/academy/directory/venues" => { "get" => {
        "summary" => "Academy « Annuaire › Lieux »: the venues of the current hub, to decide where an activity takes place. Requires academio. " \
                     "academy_venues {tabs, subtabs, locating (true while an address is still being placed on the map), " \
                     "venues [{id, name, kind, address, town, point [lat, lng] or null, capacity, has_room, has_forest_garden, has_accommodation, has_kitchen, " \
                     "has_public_transport (true, false, or null when nobody wrote it down), room_details, forest_garden_details, accommodation_details, kitchen_details, " \
                     "public_transport_details, pricing, cover_url, photos_count, upcoming_count, past_count, next_session}], " \
                     "sessions [{id, name, starts_on, ends_on, url, people, needs_accommodation, venue_id}] (upcoming, neither cancelled nor done)}; " \
                     "sessions are those the bearer can access. Choose a venue with PATCH /projects/{id}/training {training_location_id}."
      } },
      "/my/academy/directory/venues/{id}" => { "get" => {
        "summary" => "One venue of the current hub. Requires academio. academy_venues {venue {the fields of the list, plus country, website_url, day_notes_html, booking_contact, " \
                     "old_photo_urls, photos [{id, caption, thumb_url, url}] (the cover first), compatible_type_ids, history [{id, name, starts_on, ends_on, url, upcoming, cancelled, people}]}, " \
                     "types, sessions (as in the list), attached_sessions (those a deletion would detach)}. Write with /academio/locations.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/academy/directory/venues/new" => { "get" => {
        "summary" => "What the form of a new venue needs: academy_venues {types [{id, name, color}]}. Requires academio."
      } },
      "/my/academy/directory/venues/geocode" => { "get" => {
        "summary" => "Where an address is: {point: [lat, lng]} or null when unknown (OpenStreetMap). Requires academio. 429 too_many_requests beyond 20 a minute.",
        "parameters" => [ { "name" => "address", "in" => "query", "required" => true, "schema" => { "type" => "string" } } ]
      } },
      "/my/academy/directory/network" => { "get" => {
        "summary" => "Academy « Annuaire › Réseau Academy » in the current hub, as the v1 /academio/contacts screen reads it. Requires academio. " \
                     "tabs, subtabs, total, page, pages, actions {add (v2 url)}, filters {q, tag_id, labels [{id, name}]}, " \
                     "contacts [{contact (as for participants), labels (names, academy left out), asbl_member, last_visit, comments}]: the hub's contacts tagged academy. " \
                     "With q, outside_directory {total, contacts [{id, name, initials, organisation, email, phone, labels}] (20 at most), create_url (v2)}: " \
                     "the other contacts of the hub matching q; null without q.",
        "parameters" => [
          { "name" => "q", "in" => "query", "required" => false, "schema" => { "type" => "string" } },
          { "name" => "tag_id", "in" => "query", "required" => false, "schema" => { "type" => "integer" } },
          { "name" => "page", "in" => "query", "required" => false, "schema" => { "type" => "integer" } }
        ]
      } },
      "/my/academy/directory/network/{id}/add" => { "post" => {
        "summary" => "Put a contact of the current hub into the Réseau Academy (tags it academy), as the v1 « Ajouter à Academy » button. Requires academio; " \
                     "404 for a contact of another hub. Returns contact {id, name} and message.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      # v2 : la fiche d'un contact vue depuis l'Academy (lentille academio).
      "/my/academy/contacts/{id}" => {
        "get" => {
          "summary" => "One contact's card as the Academy lens shows it, as the v1 /academio/contacts/{id} screen reads it. Requires academio " \
                       "(403 insufficient_scope otherwise); 404 for a contact outside the Academy (not tagged academy, never registered in an academy " \
                       "session the bearer can access, never facilitating one) or of another hub. tabs [{key, label, url}]; " \
                       "contact {id, name, initials, organisation, email, phone, vat, linkedin (people only, http(s) addresses only) and region (people only), " \
                       "last_visit {le (datetime or null), label} or null, stage (sentence) or null, membership_declined (sentence) or null, labels (names), " \
                       "linked {title, contacts [{id, name, url (null when that card is outside the Academy)}]}, notes_html (sanitized) or null, edit_url (v2 edit form)}; " \
                       "history {followed [{session {id, name, url}, from, until, status, status_label, feedbacks, paid_cents, remainder_cents, " \
                       "schedule [{id, amount_cents, due_date, label, state (paid|overdue|partial|upcoming), state_label}] or null, collect_url (the React session page, or the React project page without a Formation tool) or null}], " \
                       "led [{id, name, url, from, until}]} (academy sessions the bearer can access, archived included); commentable; " \
                       "comments [{id, author {id, name}, created_on, body_html}]; activity [{id, actor, action, le}] (the 20 latest events).",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        },
        "patch" => {
          "summary" => "Update a contact from the Academy, as the v1 /academio/contacts/{id}/edit form: the same fields as POST /my/academy/contacts, plus " \
                       "organisation_ids (people only, organisations of the hub; an empty list unlinks them all) and new_organisation_names (comma separated, " \
                       "created in the hub). The academy tag is always kept. Requires academio; 404 outside the Academy or for another hub. " \
                       "Save, tags, organisations and academy tag are all or nothing. 200 with contact {id, name, url} and message; " \
                       "422 invalid with messages and fields {field: [messages]}.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        }
      },
      "/my/academy/contacts/{id}/edit" => { "get" => {
        "summary" => "The edit form of a contact as the Academy lens opens it (v1 /academio/contacts/{id}/edit). Requires academio; 404 outside the Academy " \
                     "or for another hub. academy_contact_form {tabs, title, role (null), help, return_to {label, url}, contact_id, field_values {kind, organisation_name, " \
                     "first_name, last_name, email, phone, tag_list, vat_number, street, postal_code, city, country, linkedin_url, website_url, region, internship_invited, " \
                     "send_internship_invitation (false)}, notes_html, notes_editable (false when the notes hold something other than files), notes_source_html (the notes with their files " \
                     "as <action-text-attachment sgid>, sent back by PATCH /my/academy/contacts/{id}), organisations [{id, name}] and linked_organisations (ids) (people only, else empty), " \
                     "hub_labels}. Write with PATCH /my/academy/contacts/{id}.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/administration/vat-registry" => { "get" => {
        "summary" => "What a VAT number says about a company, to fill the client sheet of an invoice while typing (v1 /vat_lookup). Requires administratio " \
                     "(not contacto). vat_lookup as GET /my/academy/contacts/vat. Public data, cached for a day. 422 invalid_vat_number; " \
                     "429 rate_limited beyond 30 lookups a minute per person.",
        "parameters" => [ { "name" => "number", "in" => "query", "required" => true, "schema" => { "type" => "string" } } ]
      } },
      "/my/academy/contacts/vat" => { "get" => {
        "summary" => "What a VAT number says about a company, to fill an Academy contact form while typing (v1 /vat_lookup). Requires academio. " \
                     "vat_lookup {vat_number (normalised), found (true, false, or null when VIES cannot be reached), name, street, postal_code, city, country, " \
                     "peppol (true, false, or null when unknown), peppol_address}. Public data, cached for a day. 422 invalid_vat_number for a malformed number; 429 rate_limited beyond 30 lookups a minute per person.",
        "parameters" => [ { "name" => "number", "in" => "query", "required" => true, "schema" => { "type" => "string" } } ]
      } },
      "/my/academy/contacts/new" => { "get" => {
        "summary" => "What the Academy « Nouveau contact » form opens with, as the v1 /academio/contacts/new screen. Requires academio. " \
                     "tabs, title, role (facilitator or null), help (the v1 hint under the title), return_to {label, url}, field_values {kind, organisation_name, first_name, last_name, email, phone, " \
                     "tag_list (academy, plus formateur·rice with role=facilitator)}, hub_labels (names). q pre-fills the email, the phone, or first and last name.",
        "parameters" => [
          { "name" => "role", "in" => "query", "required" => false, "schema" => { "type" => "string", "enum" => [ "facilitator" ] } },
          { "name" => "q", "in" => "query", "required" => false, "schema" => { "type" => "string" } },
          { "name" => "kind", "in" => "query", "required" => false, "schema" => { "type" => "string", "enum" => %w[person organisation] } }
        ]
      } },
      "/my/academy/contacts" => { "post" => {
        "summary" => "Create a contact from the Academy, as the v1 Academio form: the same fields as Contacto (contact {kind, organisation_name, first_name, " \
                     "last_name, email, phone, vat_number, street, postal_code, city, country, linkedin_url, website_url, region, internship_invited, send_internship_invitation, " \
                     "notes (HTML), tag_list (comma separated)}); the academy tag is always added. Requires academio. 201 with contact {id, name, url} and message; " \
                     "422 invalid with messages and fields {field: [full messages]}.",
        "requestBody" => { "content" => { "application/json" => { "schema" => { "type" => "object", "properties" => { "contact" => { "type" => "object" } }, "required" => [ "contact" ] } } } }
      } },
      "/my/academy/contacts/{id}/bookmark" => {
        "post" => { "summary" => "Bookmark a contact (idempotent), for the caller only; listed by GET /my/bookmarks. Requires academio; 404 for a contact outside the Academy perimeter. 201 {bookmarked}.",
                    "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ] },
        "delete" => { "summary" => "Remove YOUR bookmark from a contact. Requires academio. 200 {bookmarked}.",
                      "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ] }
      },
      "/my/academy/contacts/{id}/comments" => { "post" => {
        "summary" => "Comment on an Academy contact's card, as the v1 « Commenter » (Recording#comment!, @mentions notified). Requires academio; " \
                     "404 outside the Academy perimeter (as GET). body (HTML) required, 422 invalid when empty. 201 with commentaire {id, author, created_on, body_html} and message.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
        "requestBody" => { "content" => { "application/json" => { "schema" => { "type" => "object", "properties" => { "body" => { "type" => "string" } }, "required" => [ "body" ] } } } }
      } },
      # v2 : les présences d'une session (la matrice) et son Jour J.
      "/my/academy/sessions/{id}/attendance" => { "get" => {
        "summary" => "The attendance matrix of an Academy session, as the v1 /participant_lists/{id}/attendance screen reads it (id = recording id of the " \
                     "ParticipantList; scope projecto, the list openable by the bearer, an academy activity, tool enabled in the hub; 404 otherwise; no academio grant). " \
                     "header {session, tabs, settings} (the session header and tabs, as GET /my/academy/sessions/{id} returns them), " \
                     "session {id, name, url, attendances_url, day_of_url (v2 screens), toggle_url (POST /participant_lists/{id}/attendance/toggle with " \
                     "schedule_entry_recording_id and participant_recording_id), reading (the bearer only reads the session: no toggle)}, " \
                     "class_sessions [{id (recording id), start, finish, day, all_day, hour (HH:MM, null for a whole day), location}] (dated, active, not cancelled, chronological), " \
                     "participants [{id (recording id), name, checkboxes (present|absent|unmarked, one per seance, in order)}] (every active registration, by registration date).",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/academy/sessions/{id}/day-of" => { "get" => {
        "summary" => "The day-of check-in of an Academy session, as the v1 /participant_lists/{id}/day_of screen reads it (same guard as /presences). " \
                     "session and header (as /presences), class_session (the one shown: the seance query parameter when it belongs to the session, else today's, else the next, else the last; null without class_sessions), " \
                     "class_sessions (as /presences), people [{id (recording id), name, remarks, arrived}] (registered and confirmed only, by name), " \
                     "arrives (count present at the shown seance), write_to_group (their e-mail addresses), trainers [{id, name, phone, email}]. " \
                     "Arrivals toggle through POST /participant_lists/{id}/attendance/toggle, shared with the matrix.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "class", "in" => "query", "required" => false, "description" => "Recording id of a seance of this session.", "schema" => { "type" => "integer" } } ]
      } },
      # v2 : l'onglet « Aperçu » d'une session.
      "/my/academy/sessions/{id}/overview" => { "get" => {
        "summary" => "The « Aperçu » tab of an Academy session, as the v1 /participant_lists/{id}/overview screen reads it ({id} = the ParticipantList recording). " \
                     "Same guard as the « Inscrit·es » tab: projecto, a list the person can open, academy project, tool enabled in the hub; 404 otherwise; no academio grant. " \
                     "id, project_id, reading (read only: no gesture), header {session, tabs, settings}, emails_auto {planned [{kind, label, date}], url}, " \
                     "remaining [{kind, late, count, cents, date, title, people [name], url}] (what is left for the current stage, " \
                     "read from the session itself: price, place, class_session, opening, confirm_session, confirm_registrations, stale_registrations, late_payments, attendance, program, task, closing, refunds; empty when read only), " \
                     "other_tasks (open tasks not listed above), seats {taken, capacity (null = unlimited), free}, money {paid_cents, expected_cents}, price {cents, deposit_cents} (null without a price), " \
                     "note (coordinator note), class_sessions [{id, title, location, meeting_point, canceled, logistics, start, finish (ISO 8601, null when the seance has no end), all_day, url (the v2 seance page; the v1 event page when read only)}] " \
                     "(the class_sessions the person sees, cancelled ones included, by start), add_class_session (the v2 seance page, null when read only or without a calendar), " \
                     "fiche {name, from, until, type {id, name, color}, location {id, name}, places (0 = unlimited), mode, mode_label, status, status_label, trainers [{id, name}]}, " \
                     "form {types, locations [{id, name}], statuses, modes [{key, label}], offerable_trainers [{id, name}]} (null when read only). " \
                     "Writes go through PATCH /projects/{id} (name, starts_on, ends_on) and PATCH /projects/{id}/training.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      # v2 : l'onglet « Documents » d'une session.
      "/my/academy/sessions/{id}/documents" => {
        "get" => {
          "summary" => "The « Documents » tab of an Academy session, as the v1 /participant_lists/{id}/documents screen reads it ({id} = the ParticipantList recording; " \
                       "projecto and a list the bearer can open, no academio lens; 404 otherwise). id, header {session, tabs, settings}, can_write (the bearer writes in the project), " \
                       "total, max_bytes (largest file accepted), sessions [{id (ScheduleEntry id), label}] (what a document can be attached to, chronological; empty when read only), " \
                       "groups [{key, title, dates, documents [{recording_id, name, origin (team|trainer), origin_label, bytes, uploaded_on, download_url}]}]: the general documents first " \
                       "(with those of a session no longer visible), then one group per session that has documents, chronologically; newest first in each group. " \
                       "Rename through PATCH /participant_lists/{id}/documents/{recording_id}, remove (to the project trash) through DELETE /recordings/{recording_id}.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        },
        "post" => {
          "summary" => "« Ajouter des documents » from the session's « Documents » tab: files [signed_id] from POST /direct_uploads (reserved by the bearer for this hub; " \
                       "reserve them with purpose training_document for the 200 MB cap; duplicate signed_id values count once, a file already attached elsewhere is 422 upload_already_used), " \
                       "session_id (a ScheduleEntry of this session, optional: general otherwise), name (optional: the file name otherwise). Same deposit as the v1 screen and the " \
                       "My Semisto portal (uploaded_by team). 201 {count, documents [{recording_id, name}]}. 403 read_only_project for a reader; 422 invalid_signed_id or " \
                       "upload_incomplete for a file, 422 deposit_refused {message} (no file, a session of another activity, a file over the limit).",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        }
      },
      # v2 : la sous-page « Réponses » d'une session.
      "/my/academy/sessions/{id}/answers" => { "get" => {
        "summary" => "The « Réponses » page of an Academy session, as the v1 /participant_lists/{id}/answers screen reads it ({id} = the ParticipantList recording). " \
                     "Same guard (project membership, no academio grant), read only. id, header {session, tabs, settings}, question (the activity type's free registration question, or null), " \
                     "referral_question (« Comment as-tu connu cette formation ? », asked on every form), edit_question (the v2 type page, null without the academio grant), export_url (the v1 CSV export), " \
                     "reponses [{id, name, record_sheet (the v2 registration page), date_label, reply (or null), referral (labels of the channels ticked, [] = asked but unanswered, null = never asked), question_asked (the question asked at registration when it differs, else null)}] " \
                     "for every registration not cancelled, oldest first.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      # v2 : la page d'une réunion, en lecture.
      # v2 : la page d'une réunion.
      "/my/events/new" => { "get" => {
        "summary" => "What the v2 event composer reads to create an event, as the v1 /calendar/new screen does, in the current hub. composer {hub {id, name}, hubs [{id, name}] (the bearer's hubs, to pick another one with X-Hub-Id), " \
                     "no_project (always false: every event lives in the hub agenda since the single calendar of 2026-12-15), targets [{value \"hub\", label, academy false}] (the hub agenda only), target (\"hub\"), " \
                     "poles [{value, label}] (the hub's enabled poles; the event's optional pole, empty = Transversal), pole_id (prefilled from next_from's edition, else from target_project_id's project pole, else null), " \
                     "starts and ends {date (YYYY-MM-DD), time (HH:MM)} (date at 9:00 when given, else the next hour; ends one hour later), people [{id, name}] (humans who are members of the target projects), " \
                     "facilitators [{id, name}] (the hub's Academy directory contacts, for the logistics « Animateurs »; [] when none of the targets is an Academy activity), recurrences [{value, label}] (the v1 « Répéter » menu, in order), meeting_types [{id, name}] (the hub's), meeting_types_admin}. " \
                     "The event is then created with POST /calendar/events.",
        "parameters" => [
          { "name" => "date", "in" => "query", "required" => false, "schema" => { "type" => "string", "format" => "date" } },
          { "name" => "target_project_id", "in" => "query", "required" => false, "schema" => { "type" => "string" } }
        ]
      } },
      "/my/events/{id}/edit" => { "get" => {
        "summary" => "What the v2 event composer reads to edit an event, as the v1 /schedule_entries/{id}/edit screen does ({id} = the ScheduleEntry recording), looked up in all the bearer's hubs " \
                     "(write guard visible_to; trashed, unknown or calendar tool off = 404). event {id, hub_id (pass it as X-Hub-Id to the writes), title, starts and ends {date, time} (ends null when open), all_day, " \
                     "in_series (an occurrence or a series rule: the edit and delete scopes apply), recurrence_label (of the series, read only: the update does not change the recurrence), " \
                     "series_starts and series_ends {date, time} (the series rule's own dates, null outside a series: the following and all scopes write " \
                     "them, with the person's shift applied, never the occurrence's dates), " \
                     "meeting_mode, meeting_type_id, organizer_ids, participant_ids, " \
                     "public_registrations (EventRegistrationForm#enabled: hydrates the composer checkbox), " \
                     "location (place alone; video URL stripped), video_url (recombined on save), " \
                     "project_id, can_write, projects [{value, label, pole, academy}] (an Academy seance's own session only, else []: an event no longer changes project), pole_id (the event's pole, null = Transversal), poles [{value, label}] ([] on an Academy seance, which keeps its session's pole), " \
                     "people [{id, name}] (the project's people candidates), logistics {meeting_point, day_program, accommodation_info and meals_info (sanitised HTML), packing_list (one entry per line), facilitator_ids} " \
                     "(shown by the composer on an Academy activity only), facilitators [{id, name}] (hub contacts: the Academy directory plus those already chosen; [] when neither the event's project nor any project it can move to is an Academy activity), meeting_types [{id, name}], meeting_types_admin}. " \
                     "The writes are PATCH and DELETE /recordings/{id}/schedule_entry.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/meetings/{id}" => { "get" => {
        "summary" => "A meeting page, as the v1 /schedule_entries/{id} screen reads it ({id} = the ScheduleEntry recording). Same guard (openable, 404 when the tool is off in the hub); no side effect. " \
                     "meeting {id, title, url_v1 (the v1 screen, where the gestures still live), project {id, name, url}, when_label, starts_at (ISO 8601, null when unset; Brussels calendar day gates the legacy Page fact from 2026-11-01), location, training_location ({name, address (null when blank), latitude, longitude}: the training location of the project, only when it belongs to the same hub and has coordinates; null otherwise; never geocoded), video_url (only while joinable), meeting_link_offer ({available} when the viewer may get a Google Meet link: no link yet, not cancelled, not ended; null otherwise), meet_presence (true while the « N en ligne » count is worth reading: a Google Meet link, Google connected, inside the meeting's window), notes_html, " \
                     "cancelled {reason, by} or null, meeting_mode, can_organize (organizer AND writes in the project: start, end, hold the agenda), owner_options [{id, name}] (organizers and participants of this meeting; empty unless can_organize), status (upcoming|running|ended, null outside meeting mode), type {id, name, url} or null, previous and next {id, title, date_label, url} " \
                     "(the neighbouring editions of the same type this reader can see), organizers, participants, attendees (names), " \
                     "agenda [{id, kind (point|pause), title, duration_minutes, owner, owner_id, state (current|covered|pause|pending), description_html, note_html}], " \
                     "meeting_notes [{id, author, html, updated_label}] (only those with content), actions [{id, body, assignees, state (outstanding|todo_open|todo_done|done_inline), carried, " \
                     "todo {location, url (null when this reader cannot open its project)} or null}], minutes {html, by_nova, retouched, template, edited_by, edited_at, nova_stamp, edit_stamp}, null until the meeting has ended, " \
                     "can_write, people, my_note, task_targets, minutes_gestures {source, by_hand, can_request, can_share, public_link ({link: null or {active, path}} once there are minutes to share; null otherwise)}, creator (hidden while running), recurrence_label, ended_times, type_links [{id, label, url, internal}], " \
                     "last_time (the « La dernière fois » recap: previous {id, label, url}, summary_paragraphs, minutes, total, tallies_title, tallies [{owner_id, owner, total, settled, outstanding, percent, count_label, open_label, actions}], " \
                     "outstanding [{id, body, owner, carried}], can_carry) or null, transcript ({present: false} or its state, voices and links) or null, " \
                     "comments [{id, author, created_at (ISO 8601 with milliseconds), created_label, body_html, voice_note (true when the comment carries a voice note, played on the full screen), boosts [{id, content, author, mine}], can_boost, can_edit, can_trash, " \
                     "bookmarked, notified (names)}] (what the comment's ••• menu reads; its gestures are PATCH/DELETE /recordings/{comment id}, /boost and /bookmark), can_comment, thread_separators [{label, at}], " \
                     "boosts [{id, content, author, mine}], can_boost, proposals {items [{id, title, description, author, mine, postponed_from}], can_propose, closed_notice, can_decide, can_accept, " \
                     "postpone_to, postpone_unavailable, title_max, description_max} or null outside meeting mode, " \
                     "subscription {sentence, subscribers [{id, name}], subscribed, can_subscribe, can_opt_out (false when the bearer is a participant or organizer: the meeting circle is always notified of comments), can_manage_people (false on meetings/events: notified people are the participants; change them there), candidates [{id, name, subscribed, locked (true for participants and organizers; they cannot be unsubscribed)}] (who can see the meeting; empty unless can_subscribe)}, " \
                     "event {ics_url, google_sync {state (synced|pending|failed), label, url} or null when the hub does not sync, page {id, title, url, excerpt (140 characters of plain text)} or null, can_create_page (writes in the project, no page yet; POST /recordings/{id}/page), " \
                     "registrations (only to who writes in the project, else null): {form: false, can_open} or {form: true, open, status_label, count, url}, " \
                     "logistics {meeting_point, day_program_html, accommodation_html, meals_html, packing_list, facilitators} or null outside an Academy project, " \
                     "can_cancel and can_reinstate (writes in the project; POST and DELETE /recordings/{id}/cancel, never on a series), can_resync_google (hub sync on, organizer; POST /recordings/{id}/google_sync), " \
                     "can_move (writes in the project and another project can take the event; GET /my/meetings/{id}/move_targets then PATCH /my/meetings/{id}/move), archived and can_archive (POST /recordings/{id}/archive and /restore), " \
                     "spotlighted, can_spotlight, can_unspotlight (POST and DELETE /recordings/{id}/spotlight), notified (names of who was notified)}. " \
                     "Also read by the event page /app/events/{id}. Rich text is sanitized HTML (the ActionText render).",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/meetings/{id}/move_targets" => { "get" => {
        "summary" => "The projects an event can move to (v1 « Déplacer vers… »): projects {id, name} where the bearer writes, in the hub, active, not a template, Calendrier on, never the current project. " \
                     "403 read_only_project unless the bearer writes in the event's project; 422 not_movable.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/meetings/{id}/move" => { "patch" => {
        "summary" => "Move the event to another project of the move_targets list (same tool, children follow; an occurrence leaves its series). Returns {meeting} as the page reads it. " \
                     "Param target_project_id. 403 read_only_project; 422 target_project_not_found when the project is not in move_targets (another hub, read only, archived); 422 not_movable.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/meetings/{id}/meet_presence" => { "get" => {
        "summary" => "« N en ligne » next to « Rejoindre » (v1 meet_presences#count): meet_presence {count}, the number of people in the Google Meet " \
                     "right now; null outside the meeting's window, without Google connected, or when Google does not answer (never an invented 0). " \
                     "Same guard as the meeting page.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      # v2 : l'onglet « Bilan » d'une session.
      "/my/academy/sessions/{id}/feedbacks" => {
        "get" => {
          "summary" => "The « Retours de séance » page of an Academy session, as the v1 /participant_lists/{id}/session_feedbacks screen reads it ({id} = the ParticipantList recording; " \
                       "projecto and a list the bearer can open, no academio lens; 404 otherwise). id, header {session, tabs, settings}, can_write (the bearer writes in the project " \
                       "and the session has a dated seance), notes [{value 1-5, label}], class_sessions [{id (ScheduleEntry recording), label, count_label, " \
                       "feedback [{id, rating, rating_label, recommend (true|false|null), recommend_label or null, comment or null, date_label}] (newest first)}] (dated class_sessions, in time order).",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        },
        "post" => {
          "summary" => "« Noter une séance »: composes a SessionFeedback under a dated seance of this session, as the v1 screen does. class_session_id (a ScheduleEntry recording of this " \
                       "session; another one is a 404), rating (whole number 1 to 5; 422 invalid with field rating otherwise), comment, would_recommend (true, false, or empty for not said). " \
                       "201 {return_to {id}}. 403 read_only_project for a reader.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        }
      },
      "/my/academy/sessions/{id}/tasks" => {
        "get" => {
          "summary" => "The « Tâches » tab of an Academy session, as the v1 /participant_lists/{id}/tasks screen reads it ({id} = the ParticipantList recording; " \
                       "projecto and a list the bearer can open, no academio lens; 404 otherwise). id, header {session, tabs, settings}, " \
                       "can_write (the bearer writes in the project and the hub offers the To-dos tool), can_enable (same, and the session has no To-dos tool yet), " \
                       "people [{id, name}] (the session's human members, who a task can be for; empty when read only), tool_url (/app project To-dos tab) or null, " \
                       "then the project To-dos tab matter (date, project, todoset or null), as GET /my/projects/{id}/todoset. " \
                       "Each task also says where it comes from: origin {kind (workflow|meeting), on (the day of the meeting) or null}, null when someone just added it. " \
                       "Check and add in a list through PATCH /recordings/{id} and POST /todolists/{id}/todos.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        },
        "post" => {
          "summary" => "« Ajouter une tâche » from the session's « Tâches » tab: TodoComposer.add! in the session's loose to-dos. " \
                       "Needs the To-dos tool (none: 422 tool_missing, see seed). title (required: 422 title_required), due_on (YYYY-MM-DD; unreadable: 422 invalid_due_on), assignee_ids (only the session's human members are kept). 201 {task {id, title}, absent_assignees?, warning?}. " \
                       "403 read_only_project for a reader; 422 tool_unavailable when the hub does not offer To-dos.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        }
      },
      "/my/academy/sessions/{id}/tasks/seed" => { "post" => {
        "summary" => "« Activer les tâches »: installs the To-dos tool on an Academy session that has none (Academio::SessionTasks.todoset!, idempotent). " \
                     "201 {todoset_id}. 403 read_only_project for a reader; 422 tool_unavailable when the hub does not offer To-dos.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/academy/sessions/{id}/funnel" => { "get" => {
        "summary" => "Registration funnel of an Academy session ({id} = the ParticipantList recording), same guard as the « Inscrit·es » tab. Read only. " \
                     "configured (PLAUSIBLE_API_KEY set), since (session creation, start of the range), form_tracked_since, " \
                     "registrations {total (enrolled), online (through the public form)} from My Semisto, " \
                     "page {url, paths (the semisto.org page and its translations), found_by (link: its registration button points to this session | type: TrainingType#website_url), visitors} or null, " \
                     "form {visitors} or null, sources [{name, visitors (of the form), registrations (Plausible goal « Inscription »)}], " \
                     "error (null | unavailable: Plausible did not answer). Visitors come from Plausible (stats.semisto.org), cached 15 minutes.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/academy/sessions/{id}/budget" => { "get" => {
        "summary" => "The « Budget » tab of an Academy session ({id} = the ParticipantList recording), from Academio::SessionBudget: what is planned, what is spent, where the session lands. " \
                     "Same guard as the « Bilan » tab. Read only; every amount is EXCLUDING VAT and in cents. id, project_id, header {session, tabs, settings}, writable, " \
                     "scenarios [{key (current: today's registrations | target: the calculator's target participants, only when above), count, revenue_cents, revenue_detail, planned_cents, real_cents, remaining_cents, " \
                     "final_cents (real + remaining), result_cents (revenue - final), rows [{key, kind (line: a planned cost | planned_expense: announced from Finances | expense: a real one nobody planned), label, detail, " \
                     "planned_cents, real_cents, remaining_cents, state (upcoming|partial|done|unplanned), due_on, line (the planned cost to edit, null otherwise)}]}], default_scenario, real_expenses_count, " \
                     "unit_price_incl_vat_cents (0: no price yet), break_even_count (registrations at full price that cover the costs; null: none), categories, search_suppliers (may search the contacts), price_url (null for a reader). " \
                     "Planned costs are the lines of the price calculator: write them through /projects/{project_id}/budget_lines. Nothing here enters the accounting, VAT or the closed report.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/academy/sessions/{id}/program" => { "get" => {
        "summary" => "The « Déroulement » tab of an Academy session ({id} = the ParticipantList recording), from Academio::SessionProgram: its programme, day by day. Same guard as the « Budget » tab. " \
                     "id, project_id, header {session, tabs, settings (null for a reader)}, writable, shared (participants read it in My Semisto), overview_url, " \
                     "days [{date, in_session (false: moments left on a day the session no longer covers), class_sessions [{id (recording), title, url, day_program_html (the text written in the séance, on its first day)}], " \
                     "items [{id, day, starts, ends (HH:MM or null), title, details_html, details_source, facilitator_ids (contacts), facilitators (names)}]}], facilitator_candidates [{id, name}]. " \
                     "Written through /projects/{project_id}/program_items and /projects/{project_id}/program.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/academy/sessions/{id}/finances" => { "get" => {
        "summary" => "The « Bilan » tab of an Academy session, as the v1 /participant_lists/{id}/finances screen reads it ({id} = the ParticipantList recording), from Academio::ActivityFinancialReport. " \
                     "Same guard as the « Inscrit·es » tab (project membership, no academio grant). Read only. id, header {session, tabs, settings}, anything (false: nothing moved and nothing due), " \
                     "summary {collected_cents, pending_cents, other_revenue_cents (incl. VAT), collected_excl_vat_cents, other_revenue_excl_vat_cents, vat_rate, expenses_cents, net_cents (both excl. VAT: receipts excl. VAT - expenses), expected_cents, outstanding_cents, discounts_cents}, " \
                     "contribution (null outside any rule) {kind (pole|experience), status (open|closed), closed_on, closed_by, net_cents, drift_cents, can_close, can_reopen (the model's right AND write access to the project), " \
                     "figures (what closing freezes, to send back to POST /participant_lists/{id}/finance_closing; null when closed or not applicable), " \
                     "pole {label, rate_percent, pole_rate_percent, common_pot_cents, pole_pot_cents} or experience {rule {effective_from, trainer_percent, pole_percent, project_percent} or null, " \
                     "pot_name, revenue_cents, reimbursed_cents, net_cents, trainer_cents, pole_cents, project_cents, invoice_cents, cancelled, uncovered_cents}}, " \
                     "registrations [{id, name, url (the v2 registration page), status, status_label, category, packs, expected_cents, paid_cents, last_paid_on, outstanding_cents}] (unpaid first), " \
                     "revenues [{id, name, date, amount_cents (excl. VAT, this training's share)}], expenses [{id, name, date, category, amount_cents (excl. VAT, this training's share), " \
                     "total_excl_vat_cents (the whole document when shared, else null)}], record_expense_url (null without the administratio grant).",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      # v2 : la fiche d'une inscription (v1 participants#edit).
      "/my/academy/sessions/{id}/registrations/{registration_id}" => { "get" => {
        "summary" => "One registration of an Academy session, as the v1 registration form (participants#edit) reads it ({id} = the ParticipantList recording, " \
                     "{registration_id} = a Participant recording of THIS list the person can open; 404 otherwise). Same guard as the « Inscrit·es » tab. " \
                     "registration {id, session {id, name, url}, writable (false: the person only reads the session, no gesture), " \
                     "contact {id, name, first_name, last_name, email, phone, region, organisations, contacts_url (null without the contacto grant), can_merge}, " \
                     "fields {status, participant_category_id (recording id), carpooling, departure_postal_code, departure_city, departure_country, photo_consent, internal_note_html}, " \
                     "options {statuses, carpoolings [{value, label}], categories [{id (recording id), label}]}, money {expected_cents, paid_cents}, " \
                     "payments [{id, amount_cents, kind, kind_label, status, status_label, paid_at, refunded_at, stripe, refund (stripe|manual|null)}], " \
                     "payment_choice {method (transfer|card|bancontact), method_label, type (full|deposit|installments), type_label} or null (what the public form chose), " \
                     "pending_payment {id, amount_cents, url (public pay link), cancellable, stripe {status (none|open|expired|awaiting_transfer|complete|unknown), method, method_label, instructions {iban, bic, account_holder, reference, amount_cents, hosted_url} or null}} or null, emails {journal_url, can_resend, sent [{id, kind, label, class_session, manual, sent_at}]}, " \
                     "answers {source, source_label, membership_opt_in, newsletter_opt_in, terms_accepted_at, question, answer, referral_question, referral (channel labels, null = never asked), fields [{label, value}], form_empty}}. " \
                     "Writes go through PATCH /participants/{id}, PATCH /participants/{id}/contact, POST /participants/{id}/create_payment, send_payment_link, " \
                     "resend_confirmation and refund_payment.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "registration_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      # v2 : un outil Participants posé sur un projet qui n'est pas une session Academy (v1 participant_lists#show et participants#edit).
      "/my/participant_lists/{id}" => { "get" => {
        "summary" => "The list of a Participants tool put on a project that is NOT an Academy session (the old tool, no longer installable), as the v1 /participant_lists/{id} screen reads it " \
                     "({id} = the ParticipantList recording). Same guard as that screen: projecto and a list the bearer can open (project membership, or a project open to the hub, read only), no academio lens; " \
                     "404 otherwise, for an Academy session (its own screen, GET /my/academy/sessions/{id}), a template, or a tool the hub switched off or hides. " \
                     "Same shape as GET /my/academy/sessions/{id}, plus outil {project {id, name}, title}; what belongs to a session is neutral (track empty, tabs [], settings null, " \
                     "price.modifier null, public_registration and emails_auto empty) and each line's fiche is /app/projects/{project}/participants/{id}/registrations/{registration}. " \
                     "The gestures go through the registration endpoints: POST /participant_lists/{id}/participants, PATCH /participants/{id}, POST /payments, POST /participants/{id}/remind_deposit, " \
                     "the payment plan routes. Money gestures (payments, payment links, refunds) answer 403 impersonation_refused during an impersonation.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/participant_lists/{id}/registrations/{registration_id}" => { "get" => {
        "summary" => "One registration of such a Participants tool, as the v1 registration form (participants#edit) reads it ({id} = the ParticipantList recording, {registration_id} = a Participant " \
                     "recording of THIS list the person can open; 404 otherwise, same cases as GET /my/participant_lists/{id}). Same shape as GET /my/academy/sessions/{id}/registrations/{registration_id}, " \
                     "with outil {project {id, name}, title}, session.url the project list, and emails.journal_url null (only a session has the e-mail journal).",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "registration_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      # v2 : ajouter ou modifier une séance d'une session (le composer v1 sur un projet Academy).
      "/my/academy/sessions/{id}/classes/new" => { "get" => {
        "summary" => "A new seance of an Academy session ({id} = the ParticipantList recording), as the v1 composer opens it on the project calendar. " \
                     "Same guard as the « Aperçu » tab; 404 without a calendar. Same shape as GET /my/academy/sessions/{id}/classes/{class_session_id}, with id null, " \
                     "a start one hour from now and an end one hour later.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/academy/sessions/{id}/classes/{class_session_id}" => { "get" => {
        "summary" => "One seance of an Academy session, to edit ({id} = the ParticipantList recording, {class_session_id} = the ScheduleEntry recording, " \
                     "a seance of this session the person sees, not in the trash; 404 otherwise). Same guard as the « Aperçu » tab. " \
                     "id, session_id, project_id, reading, calendar_id (the Schedule recording), header {session, tabs, settings}, return_to (the v2 « Aperçu » tab), " \
                     "links {more_options (the React event composer: recurrence, meeting mode and type, organisers and participants), record_sheet (the React event page)}, " \
                     "fields {title, start_date, start_time, end_date, end_time (server local time), all_day, meeting_point, unrolled (the day's schedule), accommodation, meal (source HTML when the editor can read it, records and opaque `bloc-garde` tokens for videos and embedded frames included, else sanitised HTML), " \
                     "deroule_editable, accommodation_editable, meal_editable (false: read only, PATCH answers 422 day_program_not_editable, accommodation_info_not_editable or meals_info_not_editable), to_take (one item per line), facilitators (contact ids)}, series (part of a series: the edit scope applies), rule (the series rule itself), " \
                     "annulation {canceled, reason, possible, restore} (null on a new seance), offerable_facilitators [{id, name}]. " \
                     "Writes go through POST /recordings/{calendar_id}/schedule_entries, PATCH and DELETE /recordings/{id}/schedule_entry, " \
                     "POST and DELETE /recordings/{id}/cancel.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "class_session_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      # v2 : l'onglet « Réglages » d'une session, et son geste « Supprimer la session ».
      "/my/academy/sessions/{id}/settings" => { "get" => {
        "summary" => "The « Réglages » tab of an Academy session, as the v1 /projects/{id}/training/edit screen reads it ({id} = the ParticipantList recording). " \
                     "Same guard as that screen: projecto, project membership (accessible projects), an active academy project that is not a template, tool enabled in the hub; " \
                     "404 otherwise; no academio grant. id, project_id, header {session, tabs, settings}, fields {name, from, until, training_type_id, training_location_id, " \
                     "academy_status, registration_mode, max_participants (0 = unlimited), requires_accommodation, share_participant_directory, documents_sent, expenses_received, " \
                     "facilitator_ids, access_contact_ids (contact ids), checklist (one item per line), coordinator_note, photo_album_url, activity_feedback}, " \
                     "types and locations [{id, name}] (the hub's referentials), statuses and modes [{key, label}], offerable_facilitators and acces_proposables [{id, name}] (as v1 offers them), " \
                     "template (the session has a type: « Appliquer le gabarit » applies), checklist_progress {done, total}, " \
                     "price {base_cents, deposit_cents, vat, other_rates, packs, edit (v2 url /app/academy/sessions/{id}/pricing)}, class_sessions_url (the v2 « Aperçu » tab), " \
                     "suppression {admin, registrants, possible, days (trash retention)}. Writes go through PATCH /projects/{id} (name, starts_on, ends_on), " \
                     "PATCH /projects/{id}/training, POST /projects/{id}/training/apply_template and PATCH /projects/{id}/training/trash.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/projects/{project_id}/training/trash" => { "patch" => {
        "summary" => "« Supprimer la session »: moves an Academy session (an academy project the bearer is a member of) to the hub's trash, restorable from the Adminland " \
                     "during the retention period. Hub admins only (403 admins_only); never a session with registrations (422 has_participants with count: cancel it instead). " \
                     "404 for a project the bearer cannot access. Returns {trashed, project_id}.",
        "parameters" => [ { "name" => "project_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      # v2 : l'onglet « Workflow » d'une session Academy.
      # v2 : le prix d'une session et ses autres tarifs.
      "/my/academy/sessions/{id}/pricing" => { "get" => {
        "summary" => "The « Prix » of an Academy session, as the « Prix » section of the v1 /projects/{id}/training/edit screen reads it ({id} = the ParticipantList recording; " \
                     "same guard as /my/academy/sessions/{id}/settings; 404 otherwise). id, project_id, header {session, tabs, settings}, " \
                     "base {id (recording id), label, price_cents, deposit_cents} or null (the base price is the session's first tariff), vat (the session's VAT rate, or null), " \
                     "libelle_defaut (the label a new base price takes), other_rates [{id, label, price_cents, deposit_cents, quota (null = unlimited), deletion (why it cannot be removed, or null)}], " \
                     "tarifs_pack [{category_id (tariff recordable id, the key of a pack's items), label, price_cents}], " \
                     "packs [{id (recording id), name, price_cents, deposit_cents, economie_cents, instead_of_cents, places, composition [{category_id, label, quantity}], " \
                     "sales, revenue_cents, selections [{id (registration pack id), name}]}] (live registrations only), participants [{id (recording id), name}], " \
                     "calculation {estimation (PriceEstimate: inputs and results, as GET /projects/{id}/training/price_estimate), source (where it comes from, as the screen says it), " \
                     "repartir (« Repartir du modèle du type » applies), shared_pot_rate (or null), kinds {kind: {label, unit}}}. Writes go through PATCH /projects/{id}/training " \
                     "(price_euros, deposit_euros, price_label, vat_rate), POST /participant_lists/{id}/participant_categories, PATCH and DELETE /participant_categories/{id}, " \
                     "POST, PATCH, DELETE /participant_lists/{id}/training_packs[/{id}] with POST and DELETE …/selections, " \
                     "and PATCH, DELETE /projects/{id}/training/price_estimate with POST …/apply.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/academy/sessions/{id}/workflow" => { "get" => {
        "summary" => "The « Workflow » tab of an Academy session, as the v1 /participant_lists/{id}/workflow screen reads it ({id} = the ParticipantList recording; " \
                     "same guard as /my/academy/sessions/{id}: projecto and a list the bearer can open, no academio lens; 404 otherwise). Like the v1 screen, reading " \
                     "syncs the session's runs with its class_sessions once the workflow is started. id, reading (the bearer only reads: no gesture), header {session, tabs, settings}, " \
                     "type {name, workflow_url (the React type workflow editor), subtitle} or null, launched_on, published_on (dates or null), " \
                     "steps [{id, moment, title, created}] (the type's steps, only before the start), checks [{key, label, ok}] (publish prerequisites), " \
                     "roles [{key, label, holder, chosen_id, default}], people [{id, name}] (hub people, empty when lecture), " \
                     "phases [{key, label, due_dates [{id, kind, kind_label, title, at_time, due_date, overdue, status, status_label, detail, shifted, remark, " \
                     "preview {topic, body_html (sanitized, example first name)} or null (emails in review), task_id (the active task's recording) or null, " \
                     "message_url (/app page of the sent email) or null, gestures {send_out (send|retry|null), shift_lines, pass, restore}}]}]. " \
                     "Gestures go through POST /participant_lists/{id}/workflow/start, /publish, PATCH /roles, POST /workflow/runs/{run_id}/deliver, /skip, /restore " \
                     "and PATCH /workflow/runs/{run_id}/shift.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/academy/sessions/{id}/emails" => { "get" => {
        "summary" => "The « E-mails » tab of an Academy session, as the v1 /participant_lists/{id}/emails screen reads it ({id} = the ParticipantList recording; " \
                     "same guard as /my/academy/sessions/{id}: projecto and a list the bearer can open, no academio lens; 404 otherwise). Read only. " \
                     "id, header {session, tabs, settings}, can_write, write_url (/app compose screen) or null, " \
                     "messages [{id, subject, status (sending|sent|failed), status_label, meta, url}] (written emails, newest first), " \
                     "catch_ups [{registration_id, name, count, missed, send_label}] (people who registered after a written email; send or dismiss with POST /participants/{id}/catch_up_messages), " \
                     "journal {kinds [{value, label}], participants [{id, name}], rows [{id, sent_at, sent_at_label, registration_id, name, url, kind, kind_label, class_session, manual}]} (newest first, unfiltered), " \
                     "matrix {kinds [{value, label, short}], rows [{registration_id, name, url, cells [{sent_at, label} or null]}]} (last send per person and kind, on the whole journal), " \
                     "upcoming {type {name, url (only with the academio grant) or null} or null, settings [{kind, label, enabled, off}], hint, " \
                     "sessions [{id, label, cells [{kind (reminder|balance|feedback), date or null, label}]}]} (dates from AcademyLifecycleEmailsJob).",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/academy/sessions/{id}/messages/new" => { "get" => {
        "summary" => "The « Écrire aux participant·es » form of an Academy session (v1 /participant_lists/{id}/messages/new). Same guard as the « E-mails » tab, " \
                     "plus writing: a bearer who only reads the project gets 403 read_only_project. `from` (query): a sent email of the same activity to start from. " \
                     "id, header, emails_url, channel (how it will leave), candidates [{registration_id, name, email or null, checked}] (live registrations; no email: not checkable), " \
                     "recipients_hint, modes [{value (bcc|visible), label, hint}], facilitators [{name, email}] (copied when cc_facilitators), subject_placeholder, body_placeholder, " \
                     "footer_hint, max_bytes, files_hint, documents [{id (recording), name, size, size_label}], reusable [{id, label}] (at most 30), " \
                     "source {id, subject, body_html, recipients_mode, reused_from, files [{id (blob), name, size, size_label}]} or null. " \
                     "Send with POST /participant_lists/{id}/messages (screen session only).",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "from", "in" => "query", "required" => false, "schema" => { "type" => "integer" } } ]
      } },
      "/my/academy/sessions/{id}/messages/{message_id}" => { "get" => {
        "summary" => "One email written to the participants of an Academy session, as it left (v1 /participant_lists/{id}/messages/{id}). Same guard as the « E-mails » tab; " \
                     "a message of another session is a 404. id, header, emails_url, can_retry (failed and the bearer can write: POST /participant_lists/{id}/messages/{id}/retry), " \
                     "subject, status, status_label, by, error, from, mode, cc [], files [{name, url}], body_html, delivered [{name, email, catch_up (label) or null}], excluded [names].",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "message_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      # v2 : l'onglet Reporting de l'Academy (lentille academio), en lecture.
      "/my/academy/reporting/finances" => { "get" => {
        "summary" => "The Academy Reporting › Finances screen (ex « Argent ») in the current hub, as the v1 /academio/finances screen computes it " \
                     "(Academio::FinancialReport, the hub's academy activities; amounts in euro cents). Requires academio " \
                     "(the bearer's lens grant in this hub; 403 insufficient_scope otherwise). tabs and subtabs [{key, label, url}] (the lens tabs and the Reporting sub-tabs). " \
                     "status {collected_cents, expected_cents (not yet due), overdue_cents, overdue_people}; " \
                     "totals {revenues_cents (paid registrations + attached revenues), registrations_cents, expenses_cents, balance_cents, expected_cents, discounts_cents (promo codes), remainder_to_collect_cents}; " \
                     "shared_pot {paid_cents, closed_balances, estime_cents, open_balances} (activities under a common pot rule); " \
                     "remainder_to_collect [{id, name, url, expected_cents, collected_cents, remainder_cents, overdue_cents, overdue_people}] (late first); " \
                     "money_moved (governs both tables), empty (nothing paid, spent nor due); " \
                     "by_type [{type {id, name, color} or null, activities, revenues_cents, expenses_cents, balance_cents}] and " \
                     "by_activity [{id, name, url, type, registrations_cents, pending_cents, other_revenues_cents, expenses_cents, balance_cents, shared_pot {cents, closing} or null, " \
                     "season, finished, shared_cents, available_cents}] (both empty while no money moved); " \
                     "seasons [{year (null: no date), label, over, default, finished and upcoming {activities, revenue_cents, expenses_cents, shared_cents, available_cents}, " \
                     "by_type [{type, ...same amounts}]}]: what each season (September to August, by first day) leaves to pay a coordinator, excl. VAT, " \
                     "after the common pot; costs of the pole attached to no activity (the coordinator's own pay) are left out; links {administration_expenses}."
      } },
      "/my/academy/reporting/occupancy" => { "get" => {
        "summary" => "The Academy Reporting › Remplissage screen in the current hub, as the v1 /academio/reporting screen computes it (Academio::FillRate): " \
                     "academy activities the bearer can access, active, not templates nor demos. Requires academio (403 insufficient_scope otherwise). " \
                     "tabs and subtabs [{key, label, url}]; totals {activities, registrants (seats taken), filling, presence} (weighted rates, 0..n fractions or null); " \
                     "groups [{type {id, name, color} or null (without type, last), activities, registrants, places, filling, " \
                     "rows [{id, name, url, from, until, dates (as v1 writes the range) or null, location, canceled, registrants, awaiting_deposit, places (declared seats, else category quotas, else 0), " \
                     "remplissage, class_sessions, presence (present / (enrolled x evaluable sessions)) or null}]}] by type name then date; links {finances}."
      } },
      "/my/academy/reporting/channels" => { "get" => {
        "summary" => "The Academy Reporting › Canaux screen in the current hub: how registrants heard about the activity (Academio::ReferralReport), over the academy " \
                     "activities the bearer can access, active or archived, not templates nor demos; cancelled registrations excluded. Requires academio (403 insufficient_scope otherwise). " \
                     "tabs and subtabs [{key, label, url}]; question; asked, answered, unanswered (registrations made since the question exists); " \
                     "channels [{key (social_media|newsletter|website|word_of_mouth|other), label, count, share (count / answered, null without answers; several choices allowed, so shares may exceed 1 in total)}]; " \
                     "others [{text, count}] (what « Autre » said, most frequent first)."
      } },
      "/my/academy/reporting/traffic_sources" => { "get" => {
        "summary" => "Where the visitors of the Academy pages come from, over the same activities as /my/academy/reporting/channels (Academio::TrafficSources, read from Plausible, " \
                     "cached 15 minutes). Requires academio (403 insufficient_scope otherwise). configured (PLAUSIBLE_API_KEY set), since (first day tracked), " \
                     "online_registrations (forms sent since then, counted by My Semisto), sources [{name (as Plausible names it, e.g. quefaire.be, Facebook, « Direct / None »), " \
                     "visitors (of the semisto.org course pages and of the registration forms), registrations (goal « Inscription »), " \
                     "campaigns [{name (utm_campaign), visitors, registrations}]}], payment_return_registrations (their source was lost on the way back from Stripe), " \
                     "error (null | unavailable: Plausible did not answer)."
      } },
      # v2 : la page d'une session Academy, onglet « Inscrit·es ».
      "/my/academy/sessions/{id}" => { "get" => {
        "summary" => "One Academy session's « Inscrit·es » page, as the v1 /participant_lists/{id} screen reads it ({id} = the ParticipantList recording). " \
                     "Same guard as that screen: projecto and a list the bearer can open (project membership, or a project open to the hub, read only); " \
                     "no academio lens needed (ISC-838); 404 otherwise, or when the session is not an academy project. " \
                     "lecture (true when the bearer only reads the session), session {project_id, name, track {key, label}, type {id, name, color, url} or null, " \
                     "from, until, location, facilitators, canceled, day_of (v2 url of today's check-in, /app/academy/sessions/{id}/day-of?class=, or null), rooms [{name, url}] (the session project's enabled chat channels as Messagerie channels, /app/messaging/channel/{recording_id}; [] when I cannot read the project or the hub hides the Chat)}, tabs [{key, label, url, account, balance_cents}] " \
                     "(the session tabs; registrants and attendance are v2 urls), settings (v2 url or null), places {taken (deposit received), capacity (null = unlimited), " \
                     "libres, awaiting_deposit}, price {base_cents, deposit_cents, vat, other_rates, packs, edit}, digest {registrations, confirmed, " \
                     "to_confirm, waiting_list, collected_cents, expected_cents, remainder_cents, partial_remainder, remainder_without_payment}, " \
                     "registrations, to_process (nothing received for days_to_process days), waiting_list, canceled: [{id, participant_id, name, record_sheet (React url), status, " \
                     "status_label, email, phone, carpool {key, label, departure} or null, photos, photo_refused (said no on the public form; false for a manual registration, never asked), rate (only when the list mixes several), " \
                     "promo {code, discount_cents, before_cents} or null, question, reply, payment {state (settled|partial|unpaid|covered|free|refund_due|" \
                     "activity_cancelled), label, waiting_days, place_released, overdue_due_date, paid_cents, due_cents, method {key (bancontact|card|transfer|sepa_debit|cash|gift_voucher|online|other), label, received_on} (how the last payment came in; the method chosen on the public form, received_on null, while nothing was received) or null}, schedule {due_dates " \
                     "[{id, label, amount_cents, due_date, paid, state, state_label, unmarkable, direct_debit {state (processing|failed|succeeded), label, reason} or null}], remainder_cents, total_cents, self_service, auto_direct_debit {payment_method} or null (the participant chose monthly installments with automatic debit), delay {overdue_cents, due_dates, since, days, follow_ups, last_follow_up, next_follow_up (null when automatic reminders are off: no e-mail, or the activity type disables them), reminder_off} or null (no overdue installment; reminders go 3 days after the due date, then weekly while unpaid)} or null}], public_registration {mode (open|invitee|closed, or past when the setting is open but the activity's last day, the end of its latest session, is before today), mode_label, link, preview (both null unless the public form is actually open: mode open, not cancelled, last day today or later)}, " \
                     "emails_auto {planned [{kind, label, date}], url}, form {rates [{id (recording), label}], statuses [{key, label}], " \
                     "payment_kinds [{key, label}], payment_methods [{key, label}] (what POST /payments takes as payment_method), plan_reminder_days {before, after}, plan_cc_email} or null when lecture. The gestures go through the existing endpoints: " \
                     "POST /participant_lists/{id}/participants, PATCH /participants/{id}, POST /payments then POST /payments/{id}/mark_paid, " \
                     "POST /participants/{id}/payment_plan/installments/{id}/mark_paid.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      # v2 : l'onglet « Tâches » de l'Academy (lentille academio).
      "/my/academy/tasks" => {
        "get" => {
          "summary" => "The Academy « Tâches » tab in the current hub, as the v1 /academio/tasks screen reads it. Requires academio " \
                       "(403 insufficient_scope otherwise). tabs [{key, label, url}], filter {mine, session_id}, " \
                       "sessions [{id, name, from, until, group (upcoming|past)}] (À venir / en cours first — pole project ahead — then past sessions by last day descending), " \
                       "destinations [{id, name}] (those the bearer can write to), people [{id, name}] (the hub's people, to assign a task), " \
                       "projects [{id, name, color, from, until, open_action {label, url} or null (session tab only; no « Ouvrir le projet »), " \
                       "date, project {id, name, hub_id, archived, read_only, tools}, todoset (the same shape as GET /my/projects/{project_id}/todoset) or null}]. " \
                       "Without a session, a project with nothing to show is left out; filter=mine keeps the tasks assigned to the bearer. " \
                       "Checking and adding in a list go through PATCH /recordings/{id} and POST /todolists/{id}/todos, with the project's hub in X-Hub-Id.",
          "parameters" => [
            { "name" => "session_id", "in" => "query", "required" => false, "description" => "One project of the list (unknown ids are ignored).", "schema" => { "type" => "integer" } },
            { "name" => "filter", "in" => "query", "required" => false, "description" => "mine: only the bearer's tasks.", "schema" => { "type" => "string", "enum" => [ "mine" ] } }
          ]
        },
        "post" => {
          "summary" => "« Ajouter une tâche » from the Academy « Tâches » tab: a loose task in the chosen project (its Tasks tool is installed when missing), " \
                       "as the v1 screen does. Requires academio and a project of the tab the bearer can write to (404 / 403 read_only_project otherwise). " \
                       "Body: project_id, title, due_on (optional), assignee_ids (optional, people of the hub). 201 {task {id, title, project_id}}.",
          "requestBody" => { "content" => { "application/json" => { "schema" => { "type" => "object", "required" => %w[project_id title],
            "properties" => { "project_id" => { "type" => "integer" }, "title" => { "type" => "string" }, "due_on" => { "type" => "string", "format" => "date" },
                              "assignee_ids" => { "type" => "array", "items" => { "type" => "integer" } } } } } } }
        }
      },
      "/my/academy/tasks/lists" => { "post" => {
        "summary" => "« Nouvelle liste » from the Academy « Tâches » tab, for a project of the tab the bearer can write to (404 / 403 read_only_project otherwise). " \
                     "A session without a Tasks tool receives it here, then the list is created (Academio::SessionTasks.todoset! then Todolist.add_to!), as v1 academio/tasks#create_list. " \
                     "Requires academio. Body: project_id, title (required, 422 title_required), description (optional rich text), track_on_hill (optional). 201 {list {id, title, project_id, todoset_id}}.",
        "requestBody" => { "content" => { "application/json" => { "schema" => { "type" => "object", "required" => %w[project_id title],
          "properties" => { "project_id" => { "type" => "integer" }, "title" => { "type" => "string" }, "description" => { "type" => "string" },
                            "track_on_hill" => { "type" => "boolean" } } } } } }
      } },
      # v2 : l'onglet « Documents » de l'Academy.
      "/my/academy/documents" => { "get" => {
        "summary" => "Where the Academy « Documents » tab reads from, as the v1 /academio/documents screen: the Docs & Files of the Academy pole's own project. " \
                     "Requires academio. tabs, project {id, name} or null, root_id (the root Vault recording, readable through GET /vaults/{id}) or null, " \
                     "trainers_folder_id (the folder shared with trainers) or null, trainers_review (its notice), " \
                     "absence {key (no_project|no_vault|no_access), title, text} or null, can_write (true when the bearer can write in that project)."
      } },
      "/my/academy/documents/trainers_folder" => { "post" => {
        "summary" => "Creates the « Espace formateur » folder of the Academy pole's Docs & Files when missing, as the v1 /academio/documents page did when " \
                     "a writer opened it; idempotent. Requires academio. 201 {trainers_folder_id} when created, 200 when it existed; " \
                     "404 when the pole has no readable vault; 403 read_only_project without write access to the project; 403 impersonation_refused during an impersonation."
      } },
      # v2 : Réglages › Lieux de l'Academy.
      "/my/academy/settings/locations" => { "get" => {
        "summary" => "The Academy « Réglages › Lieux » list in the current hub, as the v1 /academio/locations screen reads it. Requires academio. " \
                     "tabs, subtabs, locations [{id, name, address, description (plain text), type, capacity, accommodation, url (the v2 card)}], by name. " \
                     "Adding goes through POST /academio/locations."
      } },
      "/my/academy/settings/locations/{id}" => { "get" => {
        "summary" => "One training location of the current hub, as the v1 /academio/locations/{id}/edit form fills it. Requires academio " \
                     "(403 insufficient_scope otherwise); 404 for a location of another hub. tabs, subtabs, location {id, name, type, address, capacity, " \
                     "pays, accommodation, latitude, longitude (strings or null), site_web, description, gallery (urls), compatible_types (ids of the hub's types)}, " \
                     "types [{id, name, color}] (the hub's activity types, by name), attached_sessions (active sessions held there, detached on delete). " \
                     "Write with PATCH /academio/locations/{id} (photo_gallery as one url per line), delete with DELETE /academio/locations/{id}.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      # v2 : les Sondages des Outils d'équipe (la règle de l'écran v1 /team-tools/polls).
      # v2 : la TVA du trimestre d'Administratif (A13), lentille administratio.
      "/my/administration/vat" => { "get" => {
        "summary" => "The VAT quarter of Administratif, as the v1 /administratio/vat screen shows and computes it (VatReturn, amounts in cents). " \
                     "Requires administratio (403 insufficient_scope otherwise). Filters: structure_id (another hub's is ignored: the hub's default structure), " \
                     "fiscal_year (a year, or all; default the current year; a trimestre of another year brings its year), quarter (2026-T3), " \
                     "tab (expenses|revenues|shop), to_fix=1. vat {subtitle, filters {structures, structure_id, fiscal_year, fiscal_years [{year, closing}], " \
                     "trimestres [{key, label}], quarter {key, label, start, finish, due_date}}, franchise {title, help} or null, " \
                     "lock {fiscal_year, message} or null (a closed fiscal year covers the quarter), summary {revenues_excl_vat, revenues_incl_vat, expenses_excl_vat, " \
                     "expenses_incl_vat, result_excl_vat, balance, direction (to_pay|a_recuperer), balance_label, verdict}, completeness {ready, message, checks " \
                     "[{key, label, number, elements, other}]}, grids {exits, entries, out_of_scope, balances, note} or null (franchise), " \
                     "ventilation {rows [{rate, label, expenses_excl_vat, expenses_vat, revenues_excl_vat, revenues_vat}] (non_deductible included), total, empty}, " \
                     "upload {due_date, past_due_date, adjustments {rows [{id, grid (61|62), label, amount, reason}], grids [{code, label}], " \
                     "modifiables (hub admin, and the quarter outside a closed fiscal year; write through /administratio/vat-adjustments)}, declaration, intervat {ready, missing, url}} or null, " \
                     "records {tab, to_fix, tabs [{key, label, number, to_fix}], rows (each with documents [{id, name, url}] (the first " \
                     "opens), receipt_required, origine_interne (comptoir|registration|membership_fee, the « Interne » badge) and origine_interne_libelle, " \
                     "manques [{key, level, label, help, fields}], locked, fields: the cells it may correct), empty}, options (cell choices; " \
                     "autoliquidation for a piece outside Belgium, autoliquidation_belgique for a Belgian one), gestures {correct_records, submit (hub admin)}, " \
                     "links {expenses (the v2 screen), revenues, listing (the React listing screen), intervat (an API file url, with restitution=1 when the filed declaration asked for it), intervat_refund (before filing, a credit balance: the file that asks for the restitution; null otherwise), structures (the React screen)}; records.colonnes is the person's column " \
                     "choice for the table (tva_depenses or tva_recettes, written by PATCH /my/administration/columns/{table}); context and barre are the " \
                     "Administratif shell, as on the other screens.",
        "parameters" => %w[structure_id fiscal_year quarter tab to_fix].map { |n| { "name" => n, "in" => "query", "required" => false, "schema" => { "type" => "string" } } }
      } },
      "/my/administration/vat/listing" => { "get" => {
        "summary" => "The yearly listing of VAT-registered clients (v1 /administratio/vat/listing, ClientListing), for the React screen. Requires administratio " \
                     "(403 insufficient_scope otherwise). structure_id (another hub's is ignored: the hub's default structure), year (default: the past year). " \
                     "tva_listing {context, bar, year, structure {id, name}, structure_id, due_on, nihil, turnover_sum_cents, vat_sum_cents, clients [{vat_number, name, contact_id, " \
                     "turnover_cents, vat_cents, revenue_ids}], below_threshold [same], missing [{label, contact_id, turnover_cents, revenue_ids}], ready, blockers [code], " \
                     "blocages [text] (why the file is not ready), file (the XML file url, only when ready), years [int]}.",
        "parameters" => %w[structure_id year].map { |n| { "name" => n, "in" => "query", "required" => false, "schema" => { "type" => "string" } } }
      } },
      "/my/administration/vat/records/{kind}/{id}" => { "patch" => {
        "summary" => "Correct ONE field of a piece of the quarter, as a v1 TVA page cell (same whitelist, written by update!: validations, journal, " \
                     "closed fiscal year lock). kind expense|revenue. Body: champ (expense: invoice_date contrepartie vat_number category pole_ids " \
                     "expense_type vat_rate billing_zone supply_nature eu_vat_rate status; revenue: date contrepartie vat_number category pole_id " \
                     "legal_rubric vat_rate status), value, and the page filters. Returns piece, vat (the page recomputed) and message. " \
                     "422 champ_refuse (field outside the whitelist), 422 fiscal_year_closed {field, message, messages} (a closed fiscal year), 422 invalid {field, message, messages}; " \
                     "404 for a piece of another hub. Requires administratio.",
        "parameters" => [
          { "name" => "kind", "in" => "path", "required" => true, "schema" => { "type" => "string", "enum" => %w[expense revenue] } },
          { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } }
        ]
      } },
      # v2 : les Volontaires d'Administratif (A19), lentille administratio.
      "/my/administration/volunteers" => { "get" => {
        "summary" => "The yearly nominative list of volunteer allowances, as the v1 /administratio/volunteers screen (VolontariatAnnuel, BaremeVolontariat). " \
                     "Requires administratio (403 insufficient_scope otherwise). A hub admin sees every person; a member only their own mileage claims and allowances. " \
                     "structure_id (another hub's is ignored), fiscal_year (a year; all: the current year). administration_volunteers {context, bar, year, subtitle, " \
                     "bareme {car_km, car_km_from, car_km_to, hub_rate_cents, hub_rate_above, flat_rate {day_cents, an_cents, an_majore_cents (null until published), bike} or null, " \
                     "unknown_flat_rate, max_cumulated_km, running_total}, obligations [text], totals {people, km, amount_cents, flat_rate_cents, payments}, columns {table: volunteers, ...}, " \
                     "rows [{key, name, email, payments, flat_rate_cents, km, amount_cents, checks [{key (rate|plafond_annuel|running_total|km|ok), label, tone}]}], empty, csv (v1 export), " \
                     "gestes {add (hub admin)}, form {members [{id, name}], structures [{id, name}], structure_id, day_cents} or null (non-admins)}.",
        "parameters" => %w[structure_id fiscal_year].map { |n| { "name" => n, "in" => "query", "required" => false, "schema" => { "type" => "string" } } }
      } },
      "/my/administration/volunteers/person" => { "get" => {
        "summary" => "One person of that list, for the drawer: volontaire {key, name, email, year, done {km, amount_cents, flat_rate_cents, payments}, checks, " \
                     "paiements [{date, reference, regime (km|flat_rate), days, km, rate_cents, amount_cents, above, subject, special_category, flat_rate_id, retirable}]}. " \
                     "404 when the person is not in the list the viewer may see. Requires administratio.",
        "parameters" => %w[key structure_id fiscal_year].map { |n| { "name" => n, "in" => "query", "required" => n == "key", "schema" => { "type" => "string" } } }
      } },
      "/my/administration/volunteers/allowances" => { "post" => {
        "summary" => "Record a flat volunteer allowance (hub admins only, 403 forbidden): user_id (a member of this hub) or volunteer_name (and volunteer_email, " \
                     "lowercased: an external person is the same person by e-mail alone when given), " \
                     "on, days, amount_euros (« 44,02 »; unreadable amounts are refused, never rounded), special_category, purpose, structure_id. The legal ceilings " \
                     "are enforced exactly as v1 (per day x days, per year for the same person, raised for special categories, none after 2 000 km of real travel); " \
                     "its expense « prête au paiement » is created with it. 201 {flat_rate {id, key, year}, message}; 422 invalid {messages, fields}; " \
                     "422 fiscal_year_closed when its date falls in a closed fiscal year.",
        "requestBody" => { "required" => true, "content" => { "application/json" => { "schema" => { "type" => "object", "properties" =>
          %w[user_id volunteer_name volunteer_email on days amount_euros special_category purpose structure_id].to_h { |k| [ k, { "type" => "string" } ] } } } } }
      } },
      "/my/administration/volunteers/allowances/{id}" => { "delete" => {
        "summary" => "Remove a flat allowance of this hub (hub admins only, 403 forbidden; 404 for another hub) and its unpaid expense, logged with a reason. " \
                     "422 allowance_paid {messages} once its expense is paid or reconciled; 422 fiscal_year_closed in a closed fiscal year. 200 {message}.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      # v2 : l'Échéancier d'Administratif (A20), lentille administratio.
      "/my/administration/deadlines" => {
        "get" => {
          "summary" => "The administrative deadlines of ONE structure for ONE fiscal year, as the v1 /administratio/deadlines screen computes them " \
                       "(AdministrativeCalendar). Requires administratio (403 insufficient_scope otherwise). structure_id (another hub's is ignored: the hub's " \
                       "default structure), fiscal_year (a year; all or none: the remembered one, else the current year). schedule {context, bar (the " \
                       "Administratif shell), structure {id, name} or null, fiscal_year {year, label, from, until}, subtitle, no_structure (message when the hub " \
                       "has no structure, else null), franchise (VAT exemption note) or null, counts {done, to_do, overdue, without_object, progress}, " \
                       "prochaine {id, title, due_date} or null, month [{key (YYYY-MM or sans-date), label, due_dates [{id, key, period, title, detail, help, " \
                       "due_date, state (done|late|soon|todo|not_applicable), state_label, source (data|manual|null), origin, done_on, done_by, note, own " \
                       "(custom deadline), row_id (the AdministrativeDeadline row, if any), link (screen to open, v2 when rebuilt), gestures {done, without_object, " \
                       "dismiss, reopen, delete_item, edit}}]}], dismissed [{key, label, row_id}] (obligations excluded for the structure, every year)}.",
          "parameters" => %w[structure_id fiscal_year].map { |n| { "name" => n, "in" => "query", "required" => false, "schema" => { "type" => "string" } } }
        },
        "post" => {
          "summary" => "Set the state of a catalogue obligation (key, year, period, status done|not_applicable, done_on, notes; year 0 with not_applicable " \
                       "excludes it for the structure, every year; the same key/year/period updates the existing row) or add a custom deadline " \
                       "(key custom, year, title, due_on, notes; starts todo). structure_id of the current hub (404 otherwise). exercice: the year to " \
                       "recompute after an exclusion. Returns {schedule (as GET, without contexte and barre), message}; 201 when a row is created; " \
                       "422 invalid {messages, fields}. Requires administratio.",
          "requestBody" => { "required" => true, "content" => { "application/json" => { "schema" => { "type" => "object", "properties" =>
            %w[structure_id key year period status done_on notes title due_on fiscal_year].to_h { |k| [ k, { "type" => "string" } ] } } } } }
        }
      },
      "/my/administration/deadlines/{id}" => {
        "patch" => {
          "summary" => "Change a row of this hub (404 otherwise): a custom deadline done (status done, done_on), back to todo, or its title, due_on, " \
                       "notes; a catalogue row its done_on or notes. key, year and period do not change. Returns {schedule, message}; 422 invalid " \
                       "{messages, fields}. Requires administratio.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ],
          "requestBody" => { "required" => true, "content" => { "application/json" => { "schema" => { "type" => "object", "properties" =>
            %w[status done_on notes title due_on].to_h { |k| [ k, { "type" => "string" } ] } } } } }
        },
        "delete" => {
          "summary" => "Remove a row of this hub (404 otherwise): a catalogue obligation goes back to what the records say (reopened, or an " \
                       "exclusion lifted), a custom deadline is deleted. exercice: the year to recompute after lifting an exclusion. Returns " \
                       "{schedule, message}. Requires administratio.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                            { "name" => "fiscal_year", "in" => "query", "required" => false, "schema" => { "type" => "string" } } ]
        }
      },
      "/my/tools" => { "get" => {
        "summary" => "« Outils d'équipe » of the current hub (v1 /team-tools): one tile per tool any member uses without an app right. Any " \
                     "member of the hub (scope projecto). Read only. outils {title, subtitle, tools [{key (polls), title, description, href, " \
                     "badge (e.g. open polls) or null}]}."
      } },
      "/my/polls" => {
        "get" => {
          "summary" => "The polls of the current hub, as the v1 /team-tools/polls screen listed them. Any member of the hub (scope projecto). " \
                       "compte (sentence), subtitle, actions {new_item, tools}, polls [{id, title, kind (dates|questions), kind_label, opened, state_label, " \
                       "lignes_libelle, until_date (sentence while open with a deadline, or null), replies, answers_label, url (v2)}], latest created first."
        },
        "post" => {
          "summary" => "Create a poll, as the v1 form did. Any member of the hub; the bearer is its author. " + "Body: kind (dates|questions, create only), title, description, closes_on (date or empty), items [{id (to keep a row and its answers), " \
                       "date, start_time, end_time (dates) or label (questions)}] in order (a row left out is removed with its answers; items absent keeps them), " \
                       "member_ids (members of the hub to invite; others are ignored; absent keeps them). " + \
                       "201 with sondage (as GET /my/polls/{id}) and message; 422 invalid with messages; 422 items_invalid when items is not a list of objects."
        }
      },
      "/my/polls/new" => { "get" => {
        "summary" => "The new poll form. Any member of the hub. kind (dates|questions) in query; without a valid one, kind is null and sortes " \
                     "[{key, label, help}] offer the choice. form {id (null), kind, kind_label, title, description, limit_date, rows [{id, date, start, finish, label}] " \
                     "(two empty dates or one empty question), invitees (member ids), candidates [{id, label}] (members of the hub), warning (null), kinds, " \
                     "texts {example_title, rows, rows_help, add} or null, links {return_to, tools}}.",
        "parameters" => [ { "name" => "kind", "in" => "query", "required" => false, "schema" => { "type" => "string" } } ]
      } },
      "/my/polls/{id}/edit" => { "get" => {
        "summary" => "The edit form of a poll, filled (same shape as GET /my/polls/new). Author, hub admin or academio only (403 poll_managers_only); " \
                     "404 for another hub. avertissement is set once answers exist (removing a row erases its answers).",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/polls/{id}" => {
        "get" => {
          "summary" => "One poll of the current hub, as the v1 /team-tools/polls/{id} screen shows it. Any member of the hub; 404 for a poll of another hub. " \
                       "sondage {id, title, kind, kind_label, opened, state_label, description, replies, answers_label, due_date (sentence or null), " \
                       "public_link (the open answer link), i_answered (the bearer has already answered), manageable (the bearer may close, reopen, edit and delete: author, hub admin or academio), " \
                       "links {edit (v2), tools (v1 url)}, deletion {title, impact}, dates {columns [{id, day, date, hours, at_top, yes, maybe}], " \
                       "rows [{id, name, choice (yes|maybe|no per column)}]} or null, questions [{id, label, replies [{id, name, text}]}] or null, " \
                       "guests [{id, name, has_answered}]}.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        },
        "patch" => {
          "summary" => "Update a poll, as the v1 edit form. Author, hub admin or academio only (403 poll_managers_only); kind does not change. " + "Body: kind (dates|questions, create only), title, description, closes_on (date or empty), items [{id (to keep a row and its answers), " \
                       "date, start_time, end_time (dates) or label (questions)}] in order (a row left out is removed with its answers; items absent keeps them), " \
                       "member_ids (members of the hub to invite; others are ignored; absent keeps them). " + \
                       "200 with sondage and message; 422 invalid with messages; 422 items_invalid when items is not a list of objects.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        },
        "delete" => {
          "summary" => "Delete a poll with its answers, as the v1 « Supprimer ». Author, hub admin or academio only (403 poll_managers_only). Returns message.",
          "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
        }
      },
      "/my/polls/{id}/close" => { "post" => {
        "summary" => "Close a poll (it stops taking answers), as the v1 « Clôturer ». Author, hub admin or academio only (403 poll_managers_only). " \
                     "Returns sondage (as GET) and message.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/polls/{id}/reopen" => { "post" => {
        "summary" => "Reopen a poll (a past deadline is cleared), as the v1 « Rouvrir ». Author, hub admin or academio only (403 poll_managers_only). " \
                     "Returns sondage (as GET) and message.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      # v2 : « Idées » et « Réglages › Codes promo » de l'Academy (lentille academio).
      "/my/academy/ideas" => { "get" => {
        "summary" => "The Academy ideas page of the current hub. Requires academio (403 insufficient_scope otherwise). " \
                     "tabs [{key, label, url}], total (ideas kept, those set aside excluded), max_in_progress, filters {q, theme}, words (the searched words, " \
                     "highlighted by the screen), themes [{key, label, count}] (in use in the reserve), reserve_total, sorting {duplicates (groups), without_theme, set_aside}, " \
                     "in_progress, reserve (the most complete first, narrowed by q and theme) and launched (with sessions [{id, name, starts_on, url}] the caller can open): " \
                     "[{id, title, url, preview (plain text), theme (label), type, owner {id, name, first_name}, answered (out of 7), next_question, interested (answers to its interest test, null when it has none)}]. " \
                     "Writes go through /academio/ideas.",
        "parameters" => [
          { "name" => "q", "in" => "query", "required" => false, "schema" => { "type" => "string" } },
          { "name" => "theme", "in" => "query", "required" => false, "schema" => { "type" => "string", "enum" => IdeaNote::THEMES } }
        ]
      } },
      "/my/academy/ideas/sorting" => { "get" => {
        "summary" => "What the ideas notebook needs as sorting. Requires academio. tabs, themes [{key, label}], duplicates [{ideas}] (titles that say the same thing, " \
                     "the most complete first), without_theme (ideas of the reserve) and set_aside: [{id, title, url, preview, answered, stage, tags, created_at}]. " \
                     "Nothing is decided here: POST /academio/ideas/{id}/merge gathers duplicates, PATCH /academio/ideas/{id} sets theme or stage."
      } },
      "/my/academy/ideas/{id}" => { "get" => {
        "summary" => "The card of one idea of the current hub (404 for an idea of another hub). Requires academio. tabs, return_to, " \
                     "idea {id, title, stage, theme, tags, duration_days, max_participants, type, owner, answered, missing (among #{IdeaNote::QUESTIONS.join(', ')}), " \
                     "venue, period, program [{day, starts, ends, title, note}], facilitators, facilitators_note, price {price_cents, practiced, participants, break_even, net_cents}, " \
                     "audience, takeaways and notes (sanitized html), each with _editable (false when it holds something other than files) and _source_html (with its files as " \
                     "<action-text-attachment sgid>)}, sessions (created from it, that the caller can open), interest {total, open, to_notify, preferred_period} or null, calculation (as the cost model of a type), " \
                     "choices {themes, types, people, facilitators, venues [{id, name, town, suits, sessions, suggested}]}, " \
                     "session_preview (what a session created now would take from the idea and its type). Writes go through PATCH /academio/ideas/{id}.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/academy/ideas/{id}/interest" => { "get" => {
        "summary" => "The interest test of an idea of the current hub: one public question, without an account, that says when people could come and whether the price suits them. " \
                     "Requires academio. tabs, idea {id, title, period, break_even}, test (null when there is none) {question, intro, periods, price_cents, open, url (public link), total, since, " \
                     "to_notify, period_counts [{label, count, yes (those who also say yes to the price)}] (most wanted first), price_counts {yes, too_expensive, unsure}, " \
                     "comments [{id, text, first_name}]}, suggestion {question, intro, periods, price_cents}. E-mail addresses are never given. Writes go through PUT /academio/ideas/{id}/interest_test.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/academy/promo-codes" => { "get" => {
        "summary" => "The Academy promo codes in the current hub, as the v1 /academio/promo_codes screen reads them. Requires academio. " \
                     "tabs, subtabs (the Réglages sub-tabs), actions {new_item (React url)}, codes [{id, code, reduction, state (valid|inactive|upcoming|expired|exhausted), " \
                     "state_label, activities (names), label, validite (sentence or null), uses (registrations not cancelled), uses_label, edit (React url)}], " \
                     "active first, then latest created."
      } },
      "/my/academy/gift-vouchers" => { "get" => {
        "summary" => "The Academy gift vouchers of the current hub (scope academio). tabs, subtabs, public_link (the public purchase page to share), " \
                     "activity_types [{id, name}], vat_rate, types [{id, name, description, activity_type_id, activity_type, price_cents (one place, VAT incl.), duo_price_cents (both places, VAT incl., null without duo), vat_rate, duo, active, position}], " \
                     "totals {sold, amount_cents, places, used_seats}, vouchers [{id, code, type, places, used_seats, amount_cents, " \
                     "state (pending|scheduled|valid|used|expired|cancelled), state_label, purchaser, buyer_email, beneficiary, beneficiary_email, " \
                     "envoi (now|scheduled|buyer), sending_on, delivered_on, expires_on, bought_on, order_id (business order or null)}], newest first. " \
                     "Business offer: companies_link (the public business order page), discount {threshold (vouchers, null = none), percentage}, " \
                     "commandes [{id, company, vat_number, contact, contact_email, vouchers, amount_cents, discount_percent, state (ordered|invoiced|paid|cancelled), " \
                     "state_label, invoice {id, number, sent} or null, invoice_error, ordered_on, paid_on, tracked_link, logo (url or null), rows [{type, places, quantity, price_cents}]}], newest first. " \
                     "Gestures: /academio/gift_voucher_kinds, POST /academio/gift_vouchers/{id}/deliver, /resend and /cancel, PATCH /academio/gift_voucher_settings, " \
                     "POST /academio/gift_voucher_orders/{id}/invoice and /cancel."
      } },
      "/my/academy/promo-codes/new" => { "get" => {
        "summary" => "The form of a new Academy promo code, for the React screen. Requires academio (403 insufficient_scope otherwise). " \
                     "tabs, subtabs, return_to (React url of the list), uses (0), offerable_activities [{id, name}] (the active sessions of the hub), code (null). " \
                     "Writes go through POST /academio/promo_codes."
      } },
      "/my/academy/promo-codes/{id}" => { "get" => {
        "summary" => "The form of one Academy promo code of the current hub (404 for a code of another hub). Requires academio. " \
                     "As /my/academy/promo-codes/new, with code {id, code, label, kind (percent|amount|price), percentage, removed_amount (euros), target_price (euros), " \
                     "from, until (dates or empty), max_uses, active, activities [project ids], deletable (false once registrations cite it: deactivate instead)} and utilisations. " \
                     "Writes go through PATCH and DELETE /academio/promo_codes/{id}.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      # v2 : Semisto Experience de l'Academy, lentille `academio`.
      "/my/academy/experience" => { "get" => {
        "summary" => "The Semisto Experience calendar of the current hub, as the v1 /academio/experience screen reads it. Same guard: the academio lens " \
                     "(scope academio, re-read on each request); 403 insufficient_scope without it. tabs, subtabs (lens tabs, v2 url when it exists), " \
                     "panes [{key, label, url}] (React urls), year, years, " \
                     "types [{id, name}] (training types marked Experience; empty: nothing to open), locations [{id, name}], links {types (React url)}, " \
                     "second_saturdays (true when the year can still get its second Saturdays), template {date, start, finish, type_id, venue_id} (the slot form defaults), " \
                     "dates [{id, date, start, finish, state (open|deadline_passed|past|closed|assigned), state_label, theme, location, proposals (submitted, " \
                     "0 once assigned), session {name} or null, limit_date (while open or deadline passed), url}]. The gestures go through " \
                     "POST /academio/experience_slots, POST /academio/experience_slots/second_saturdays.",
        "parameters" => [ { "name" => "year", "in" => "query", "required" => false, "schema" => { "type" => "integer" },
                            "description" => "Four digits; otherwise the year of the next open date, or the current year." } ]
      } },
      "/my/academy/experience/{id}" => { "get" => {
        "summary" => "One Semisto Experience date, as the v1 /academio/experience/{id}/edit screen reads it. Same guard (academio lens); a date of another hub is 404. " \
                     "date {id, date, start, finish, state, state_label, type_id, venue_id, theme, notes, limit_date, status, closable}, types, locations, " \
                     "session {name, url} or null, retained_session {proposal_id, title, cancelled_on, cancellable, registrants, minimum, under_minimum} or null, " \
                     "proposals [{id, title, trainer, membership {key, label}, status, status_label, digest, details [{label, text}], minimum, maximum, " \
                     "price_cents, fees_cents, costs [{label, amount_cents}], remuneration, billing_name, billing_number, contact (the email only when " \
                     "the trainer shows it), phone, agreement, minimum_reglable, retenable, declinable}], deletable (no proposal yet), links {calendar}. " \
                     "The gestures go through PATCH/DELETE /academio/experience_slots/{id}, PATCH /academio/experience_proposals/{id}, " \
                     "POST /academio/experience_proposals/{id}/select, /decline and /cancel.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/academy/experience/trainers" => { "get" => {
        "summary" => "The invited Semisto Experience trainers of the current hub, as the v1 /academio/experience/trainers screen reads them. Same guard " \
                     "(academio lens; 403 insufficient_scope without it). tabs, subtabs, panes, trainers [{id, name, email (or null), " \
                     "membership {key (member|requested|none), label}, proposals (submitted or selected), proposals_label (or null), " \
                     "invitation_envoyee_le (date or null), link (the personal public link)}] sorted by name, candidates [{id, name}] (Academy directory " \
                     "people not invited yet), public_link (the public call-for-trainers page of the hub, /semisto-experience/{hub}, to share widely). The gestures go through POST /academio/experience_trainers, " \
                     "POST /academio/experience_trainers/{id}/send_invitation and /regenerate_link."
      } },
      "/my/academy/experience/convention" => { "get" => {
        "summary" => "The Semisto Experience agreement of the current hub, as the v1 /academio/experience/convention screen reads it. Same guard (academio lens). " \
                     "tabs, subtabs, panes, in_force {version, since, body_html} or null, versions [{version, date, by (publisher name or null)}], " \
                     "latest first. Publishing goes through POST /academio/experience_agreements {body}."
      } },
      "/my/academy/experience/share-rules" => { "get" => {
        "summary" => "The dated Semisto Experience share rules of the current hub, as the v1 /academio/experience/share-rules screen reads them. Same guard " \
                     "(academio lens). tabs, subtabs, panes, in_force {label, since, pot} or null (the rule in force today), " \
                     "template {since, trainer, pole, project, pot_id} (the form defaults: today, 70 / 20 / 10, the pot in force), projects [{id, name}] " \
                     "(active non-Academy projects of the hub), without_pot (the label of no pot project), history [{id, label, since, pot}], latest first. " \
                     "Publishing goes through POST /academio/experience_share_rules."
      } },
      "/my/academy/experience/messages" => { "get" => {
        "summary" => "The Semisto Experience relay threads (trainer and registrant) of the current hub, as the v1 /academio/experience/messages screen reads " \
                     "them. Same guard (academio lens; 403 insufficient_scope without it). tabs, subtabs, panes, threads [{id, registrant, session, " \
                     "trainer (or null), excerpt (the last message, 140 characters), to_answer (the last word is the registrant's), messages, " \
                     "messages_label, last_on, url}], latest first, at most 200."
      } },
      "/my/academy/experience/messages/{id}" => { "get" => {
        "summary" => "One Semisto Experience relay thread, as the v1 /academio/experience/messages/{id} screen reads it. Same guard; a thread of another " \
                     "hub is 404. tabs, subtabs, panes, thread {id, registrant, session, trainer}, messages [{id, direction (to_trainer|to_participant), de, " \
                     "coordination, subject (or null), body (plain text), attachments (or null), le}], oldest first, the last 200, " \
                     "answer {possible, refusal (the reason, or null)}, links {threads}.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/academy/experience/messages/{id}/replies" => { "post" => {
        "summary" => "Answer the registrant in place of the trainer, as the v1 reply gesture: the message goes out signed by the Semisto coordination, " \
                     "the trainer gets a blind copy. Same guard. 201 {experience_message {id}, announcement}; 422 participant_without_email, relay_closed, " \
                     "or invalid (empty body).",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "subject", "in" => "query", "required" => false, "schema" => { "type" => "string" } },
                          { "name" => "body", "in" => "query", "required" => true, "schema" => { "type" => "string" } } ]
      } },
      # v2 : la Messagerie, dans le hub courant (X-Hub-Id, sinon celui de la session).
      "/my/messaging" => { "get" => { "summary" => "The Messagerie column for the bearer in the current hub, as the v1 /messaging screen ranks it: " \
                                                   "hub, unread (channels and direct messages with unread lines, muted ones excluded, latest first), " \
                                                   "favorites (the channels and direct messages the bearer starred, read ones), qg {title, channels} or null, sections [{key, title (null: other channels), color, channels}], " \
                                                   "directs (read ones), no_channel, no_direct_message, guards_to_process, unread_threads (null without threads). " \
                                                   "A channel line: lieu canal, id (recording id of the Campfire), name, project_id, unread, mute, favorite; " \
                                                   "a direct line: lieu direct, id, name, group, participants, cover (or null), unread, mute, favorite. Requires projecto." } },
      "/my/reading-queue" => { "get" => { "summary" => "The « À lire » block of the projects home (v1 projects#index), in the current hub (X-Hub-Id, sinon the session's): " \
                                                       "what is waiting for the bearer, from the same measure as the header ball (ReadingQueue; muted channels excluded). " \
                                                       "reading_queue {hub {id, name}, total (rows waiting), conversations (at most 8: id, name, group, participants [{id, name}], cover (or null), unread, author, excerpt (90 characters of plain text, null for a file), at), " \
                                                       "other_conversations (more than shown), rooms (at most 8: id (recording id of the Campfire), project {id, name}, unread, author, excerpt, at), other_channels}. " \
                                                       "Live updates: the MessagingChannel « colonne » signal. Requires projecto." } },
      "/my/messaging/channels/{id}" => { "get" => {
        "summary" => "A channel (id = Campfire recording id, openable in the hub, not trashed, tool not disabled; 404 otherwise): " \
                     "conversation {location, id, name, project, archive, read_only; for a direct conversation also groupe, group_name, participants, cover (the group's cover image, 96 px, or null)}, messages in the main flow, oldest first " \
                     "(id, body as plain text, author, mine, created_at, replies, thread_of, root_thread_id, " \
                     "derniers_repondants [{id, name}] (the last thread repliers, under a thread root), last_answer_at, " \
                     "garde_id (the bearer's open « Gardé de côté » mark on this message, or null), " \
                     "fichiers [{id, name, type, size, kind (image|pdf|video|audio|file), url (inline), download (attachment)}] and " \
                     "voice_note {url, type, size} or null: signed blob paths that expire after 30 to 40 minutes, " \
                     "boosts [{id, content, author, mine (removable by the bearer)}], reply_to {id, author, excerpt} or null, " \
                     "editable (own plain text message in a writable conversation), destroyable (own message, or any channel line for a hub admin), " \
                     "previews [{url, title, site, description, image}], preview_hideable, body_html (the body as v1 renders it: " \
                     "rich text sanitized by ActionText or escaped plain text, links opening in a new tab, @mentions and @canal highlighted), " \
                     "corps_edition (the stored HTML, sanitized, for editing; only on messages the bearer may edit)), older, boundary_id " \
                     "(the first unread message, read before any marking). Without before: the last 30, or more to show boundary_id. " \
                     "With before (a message id of this channel): the 70 just before it. Reading marks nothing.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "before", "in" => "query", "required" => false, "schema" => { "type" => "integer" } } ]
      },
      "delete" => {
        "summary" => "Delete the channel (CampfiresController#destroy): it goes to the project's trash, restorable from there. " \
                     "Its creator or a hub admin, not on an archived project (403 forbidden); 404 when not visible. 204.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/messaging/channels/{id}/messages" => { "post" => {
        "summary" => "Post a line in the channel and mark it read: rich_body (HTML, as the v1 editor sends it) or body (plain text); " \
                     "422 body_required when both are blank. @Prénom and @canal are resolved and notified as in v1. " \
                     "reply_to_id quotes a line of THIS channel (an id from elsewhere quotes nothing). " \
                     "thread_parent_id answers in the thread of a line of THIS channel (404 otherwise; a reply's id answers its root), " \
                     "also_in_channel (default true) also shows the reply in the channel, as in v1. " \
                     "files (array of signed_id from POST /direct_uploads, reserved by the bearer for this hub; at most 20, 200 MB in all) and voice_note " \
                     "(one signed_id, audio, 25 MB at most): a channel line carries ONE file, so each further file becomes its own line, as in v1. " \
                     "A message may carry files or a voice note without text. 422 invalid_signed_id, upload_incomplete, too_many_files, too_large_total or voice_note_too_large. " \
                     "403 read_only_project when the project is archived or only readable. 201 + message.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "body", "in" => "query", "required" => false, "schema" => { "type" => "string" } },
                          { "name" => "rich_body", "in" => "query", "required" => false, "schema" => { "type" => "string" } },
                          { "name" => "reply_to_id", "in" => "query", "required" => false, "schema" => { "type" => "integer" } },
                          { "name" => "thread_parent_id", "in" => "query", "required" => false, "schema" => { "type" => "integer" } },
                          { "name" => "also_in_channel", "in" => "query", "required" => false, "schema" => { "type" => "boolean", "default" => true } },
                          { "name" => "files", "in" => "query", "required" => false, "schema" => { "type" => "array", "items" => { "type" => "string" } } },
                          { "name" => "voice_note", "in" => "query", "required" => false, "schema" => { "type" => "string" } } ]
      } },
      "/my/messaging/channels/{id}/read" => { "post" => {
        "summary" => "Mark the channel read for the bearer (as opening it in v1). 204.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/messaging/pings/{id}" => { "get" => {
        "summary" => "One of the bearer's active direct conversations in the hub (404 otherwise), same shape as a channel " \
                     "plus conversation.participants (the others). before pages back as for a channel. Reading marks nothing.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "before", "in" => "query", "required" => false, "schema" => { "type" => "integer" } } ]
      } },
      "/my/messaging/pings/{id}/messages" => { "post" => {
        "summary" => "Post a message in the direct conversation and mark it read: rich_body (HTML) or body (plain text); " \
                     "422 body_required when both are blank. @Prénom is resolved and notified as in v1. " \
                     "reply_to_id quotes a message of THIS conversation. thread_parent_id and also_in_channel as for a channel. " \
                     "files and voice_note as for a channel (a direct message carries all its files). 201 + message.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "body", "in" => "query", "required" => false, "schema" => { "type" => "string" } },
                          { "name" => "rich_body", "in" => "query", "required" => false, "schema" => { "type" => "string" } },
                          { "name" => "reply_to_id", "in" => "query", "required" => false, "schema" => { "type" => "integer" } },
                          { "name" => "thread_parent_id", "in" => "query", "required" => false, "schema" => { "type" => "integer" } },
                          { "name" => "also_in_channel", "in" => "query", "required" => false, "schema" => { "type" => "boolean", "default" => true } },
                          { "name" => "files", "in" => "query", "required" => false, "schema" => { "type" => "array", "items" => { "type" => "string" } } },
                          { "name" => "voice_note", "in" => "query", "required" => false, "schema" => { "type" => "string" } } ]
      } },
      "/my/messaging/threads" => { "get" => {
        "summary" => "The « Fils » view: the threads the bearer follows in the hub (started, answered, or mentioned in; not unfollowed), " \
                     "latest activity first, at most 50. Each: lieu (channel|direct), conversation_id, name, root_id, author {id, name}, " \
                     "auteur_court, excerpt, replies, latest, unread."
      } },
      "/my/messaging/channels/{id}/threads/{thread}" => { "get" => {
        "summary" => "A thread of the channel: conversation (as for the channel), root (a message), replies (messages, oldest first), " \
                     "suivi (the bearer follows it), concerned (the follow toggle applies: started, answered or unfollowed). " \
                     "fil is a line of THIS channel (404 otherwise); a reply opens its root's thread. Reading marks nothing.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "thread", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/messaging/channels/{id}/threads/{thread}/read" => { "post" => {
        "summary" => "Mark the thread read for the bearer (as opening its v1 panel). 204.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "thread", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/messaging/pings/{id}/threads/{thread}" => { "get" => {
        "summary" => "A thread of the direct conversation, same shape as a channel's. 404 when the bearer is not a participant.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "thread", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/messaging/pings/{id}/threads/{thread}/read" => { "post" => {
        "summary" => "Mark the thread of the direct conversation read for the bearer. 204.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "thread", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/messaging/channels/{id}/mentionables" => { "get" => {
        "summary" => "Who can be @mentioned in this channel (the v1 typeahead room): @canal first, then the project members " \
                     "and the hub groups with at least one member here. Each: nom, insert (the text to insert after @), searched, " \
                     "nombre, label, kind (person, group, channel). 404 when the channel is not visible to the bearer.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/messaging/channels/{id}/members" => { "get" => {
        "summary" => "The members of this channel: the human members of its project, sorted by name. Each: id, name, online, " \
                     "moi (the bearer). 404 when the channel is not visible to the bearer.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/messaging/pings/{id}/mentionables" => { "get" => {
        "summary" => "Who can be @mentioned in this direct conversation: its participants and the groups with one of them. " \
                     "Same shape as for a channel, without @canal. 404 when the bearer is not a participant.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/messaging/pings/{id}/read" => { "post" => {
        "summary" => "Mark the direct conversation read for the bearer. 204.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/messaging/people" => { "get" => {
        "summary" => "The people the bearer can write to in the current hub (User.pingable_by: the whole hub for an admin, " \
                     "otherwise the members of the bearer's projects, the hub admins and Nova), by name. Each: id, name, online. " \
                     "q filters by name (at most 200).",
        "parameters" => [ { "name" => "q", "in" => "query", "required" => false, "schema" => { "type" => "string" } } ]
      } },
      "/my/messaging/pings" => { "post" => {
        "summary" => "Open a direct conversation with user_ids (each must be pingable by the bearer, 403 users_not_pingable; " \
                     "none: 422 pick_someone): the existing active conversation with exactly these people is reopened, as in v1, " \
                     "otherwise a new one. Optional name names a group. 201 + conversation (location, id).",
        "parameters" => [ { "name" => "user_ids", "in" => "query", "required" => true, "schema" => { "type" => "array", "items" => { "type" => "integer" } } },
                          { "name" => "name", "in" => "query", "required" => false, "schema" => { "type" => "string" } } ]
      } },
      "/my/messaging/channels/{id}/mute" => {
        "post" => { "summary" => "Mute the channel for the bearer (#1447). 204; 404 when the channel is not visible.", "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ] },
        "delete" => { "summary" => "Unmute the channel for the bearer. 204.", "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ] }
      },
      "/my/messaging/pings/{id}/mute" => {
        "post" => { "summary" => "Mute the direct conversation for the bearer. 204; 404 when not a participant.", "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ] },
        "delete" => { "summary" => "Unmute the direct conversation for the bearer. 204.", "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ] }
      },
      "/my/messaging/channels/{id}/favorite" => {
        "post" => { "summary" => "Add the channel to the bearer's Messagerie favourites. 204; 404 when the channel is not visible; 422 archived_channel.", "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ] },
        "delete" => { "summary" => "Remove the channel from the bearer's favourites. 204.", "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ] }
      },
      "/my/messaging/pings/{id}/favorite" => {
        "post" => { "summary" => "Add the direct conversation to the bearer's Messagerie favourites. 204; 404 when not a participant.", "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ] },
        "delete" => { "summary" => "Remove the direct conversation from the bearer's favourites. 204.", "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ] }
      },
      "/my/messaging/channel_projects" => { "get" => {
        "summary" => "The projects the bearer may create a channel in (MessagingChannelsController): active, not templates, " \
                     "where the bearer is a member. offered: whether the hub offers the Chat tool. projects [{id, name}]."
      } },
      "/my/messaging/channels" => { "post" => {
        "summary" => "Create a channel (a Chat room of the project, Project#install_tool!) in one of channel_projects: " \
                     "project_id and name (at most 80 characters). 422 project_required or name_required; 403 tool_disabled. " \
                     "201 + conversation (location, id).",
        "parameters" => [ { "name" => "project_id", "in" => "query", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "name", "in" => "query", "required" => true, "schema" => { "type" => "string" } } ]
      } },
      "/my/messaging/channels/{id}/name" => { "patch" => {
        "summary" => "Rename the channel (tools#update): a project member or a hub admin, not on an archived project " \
                     "(403 forbidden); 422 name_required, or invalid when the model refused. 204.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "name", "in" => "query", "required" => true, "schema" => { "type" => "string" } } ]
      } },
      "/my/messaging/channels/{id}/search" => { "get" => {
        "summary" => "Search the channel (MessagerieController#recherche): messages holding every word of q (accents and case ignored, " \
                     "at most 8 words), optionally by de (an author id among authors), the 50 most recent. " \
                     "authors [{id, name}] (who wrote here), words (the words searched, to highlight), results [{id, excerpt (a 220-character window " \
                     "starting about a third before the first word found, with « … » at the cuts, as in v1), created_at, root_thread_id, " \
                     "in_flow (a root, or a thread reply also sent to the channel: it opens in the channel), author}], cap.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "q", "in" => "query", "required" => false, "schema" => { "type" => "string" } },
                          { "name" => "author", "in" => "query", "required" => false, "schema" => { "type" => "integer" } } ]
      } },
      "/my/messaging/pings/{id}/files" => { "get" => {
        "summary" => "« Voir tous les fichiers » of one of the bearer's direct conversations (404 otherwise): conversation, and " \
                     "fichiers [{id, name, type, size, kind, url, download, created_at, message_id, root_thread_id, in_flow, author {id, name}}], newest first.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/messaging/pings/{id}/search" => { "get" => {
        "summary" => "Search one of the bearer's direct conversations, same shape as a channel search.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } },
                          { "name" => "q", "in" => "query", "required" => false, "schema" => { "type" => "string" } },
                          { "name" => "author", "in" => "query", "required" => false, "schema" => { "type" => "integer" } } ]
      } },
      "/my/messaging/channels/{id}/typing" => { "post" => {
        "summary" => "Signal that the bearer is typing in the channel: its subscribers (not the bearer, not Nova) receive « … écrit » " \
                     "on their personal stream (v1 bar and v2 Messagerie), at most once every 3 seconds. Nothing is stored. 204.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/messaging/pings/{id}/typing" => { "post" => {
        "summary" => "Signal that the bearer is typing in the direct conversation, to its other participants. 204.",
        "parameters" => [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
      } },
      "/my/messaging/presence" => { "post" => {
        "summary" => "The heartbeat of a visible screen: records the bearer as online, and answers which of ids (at most 200) " \
                     "are online, among the members of the current hub only. 200 + online (ids).",
        "parameters" => [ { "name" => "ids", "in" => "query", "required" => false, "schema" => { "type" => "array", "items" => { "type" => "integer" } } } ]
      } },
      "/my/notifications/read" => { "post" => { "summary" => "Mark my « Pour toi » notifications read: ids (array), or without ids every has_news line (« Tout vu »)." } },
      # 2026-10-27 — les rappels personnels de « Mes tâches ».
      "/my/reminders" => {
        "get" => {
          "summary" => "The bearer's personal reminders in the hub (the ones shown in « Mes tâches », no project). " \
                       "status = open (default, dated first, soonest first) | completed (latest first) | all",
          "parameters" => [ { "name" => "status", "in" => "query", "required" => false,
                              "schema" => { "type" => "string", "enum" => %w[open completed all], "default" => "open" } } ]
        },
        "post" => { "summary" => "Create a personal reminder for the bearer: body `personal_reminder` { title (required, max 500), due_on (date, optional), notes (rich HTML details, optional; new files as <action-text-attachment signed-id> from POST /direct_uploads, 422 invalid_signed_id / upload_incomplete) }. 201." }
      },
      "/my/reminders/{id}" => {
        "get" => { "summary" => "Show one of the bearer's reminders (404 for anyone else's)" },
        "patch" => { "summary" => "Edit a reminder by present key: `personal_reminder` { title, due_on, completed (boolean: tick or untick), notes (rich HTML details: files already attached are kept by their <action-text-attachment sgid>, new ones come as signed-id, an absent file is detached; \"\" empties them) }" },
        "put" => { "summary" => "Same as PATCH." },
        "delete" => { "summary" => "Delete one of the bearer's reminders. 204." }
      },
      "/my/reminders/{id}/move" => {
        "post" => { "summary" => "File an open reminder into a to-do list: it is born there as a to-do assigned to the bearer " \
                                 "(same title, due date and details, files included, as its notes) and the reminder is deleted. Body `destination` = " \
                                 "\"list:<recording id of a Todolist or TodoGroup>\" or \"project:<project id>\" (that project's " \
                                 "loose to-dos). Offered projects: the bearer's and all-access ones with a To-dos tool, not design. " \
                                 "201 + the to-do; 422 invalid_destination otherwise." }
      },
      # 2026-11-04 — « Garder de côté » un message de la Messagerie.
      "/my/saved_messages" => {
        "get" => {
          "summary" => "The bearer's saved messages in the hub (Messagerie « Gardés de côté », private to the bearer), " \
                       "without those whose channel or conversation the bearer can no longer open (as the v1 view). " \
                       "status = open (default, latest first) | completed (latest completed first) | all",
          "parameters" => [ { "name" => "status", "in" => "query", "required" => false,
                              "schema" => { "type" => "string", "enum" => %w[open completed all], "default" => "open" } } ]
        },
        "post" => { "summary" => "Save a message for later: `kind` (campfire|ping) and `message_id` (a chat line of a visible channel, " \
                                 "or a direct message of a conversation the bearer is in). Idempotent: saving a completed one reopens it. 201." }
      },
      "/my/saved_messages/{id}" => {
        "get" => { "summary" => "Show one of the bearer's saved messages (404 for anyone else's)" },
        "patch" => { "summary" => "Mark done or reopen: `saved_message` { completed (boolean) }" },
        "put" => { "summary" => "Same as PATCH." },
        "delete" => { "summary" => "Stop saving this message (the mark is deleted). 204." }
      },
      "/my/saved_messages/{id}/task" => {
        "post" => { "summary" => "Turn a saved message into a personal reminder of « Mes tâches » (title = the message excerpt, " \
                                 "linked back to the message) and mark it done. Idempotent. 201 + { saved_message, personal_reminder }." }
      },
      # ISC-39 — les rapports de travail, miroir des écrans /reports (même visibilité).
      "/reports/overview" => { "get" => { "summary" => "Hub synthesis (v1 reports#index): total_hours and hours per readable active project, as visible to the bearer" } },
      "/reports/timesheets" => { "get" => { "summary" => "Timesheets by person and by project over a range (from, to, person_id, project_id; default last 30 days), with the billable / volunteer split and its ratio. Same query as v1 reports#timesheets, visible_to the bearer" } },
      "/reports/upcoming" => { "get" => { "summary" => "Dated open work inside the horizon (within_days, default 14)" } },
      "/reports/overdue" => { "get" => { "summary" => "Late work grouped by lateness (today, this_week, last_week, older)" } },
      "/reports/unassigned" => { "get" => { "summary" => "Open work with nobody on it" } },
      "/reports/assignments" => { "get" => { "summary" => "Someone's open work (person_id, defaults to the bearer): person {id, name, display_name, me}, " \
                                                       "items [{id, kind todo|card, title, due_on, project {id, name}, assignees [{id, name, display_name}]}]. " \
                                                       "404 person_not_found outside the hub." } },
      "/reports/people" => { "get" => { "summary" => "The people a per-person report can target (v1 reports/assignments and reports/activity selector): the human members of the hub by name, people [{id, display_name, me}]" } },
      "/reports/lineup" => { "get" => { "summary" => "The Frise (v1 reports#lineup): projects with dated work on a window of `weeks` (2..26, default 8) centred on `on`; bars {project, starts_on, ends_on, offset_percent, width_percent, milestones [{date, title, kind todo|card|event, percent}]}, visible_to the bearer" } },
      "/reports/finance" => { "get" => { "summary" => "Finance report of a year (`year`, default current), in cents excl. VAT: totals, balance, expenses without a pole, by pole and by project. Same query and same right as v1 reports#finance (any member of the hub)" } },
      "/reports/hilltop" => { "get" => { "summary" => "Hilltop View: the Hill Charts of the hub on one page, projects whose Hill Chart was updated in the last 90 days, with their tracked lists {id, title, position, color}, visible_to the bearer" } },
      "/reports/throughput" => { "get" => { "summary" => "Added vs completed per day (days 7..365, kind all|todo|card)" } },
      # ISC-438 — l'adhésion ASBL (admin du hub) : la campagne 2027 passera par ici, plus par des scripts runner.
      "/asbl/fees" => { "get" => { "summary" => "Membership fees (filters: status pending|paid, member_enrollment_id)" } },
      "/asbl/fees/{id}/mark_paid" => { "post" => { "summary" => "Mark a fee paid via MembershipFee#mark_paid! (the webhook's gesture)" } },
      "/asbl/rates" => { "get" => { "summary" => "Fee rates by membership type and validity period" } },
      "/asbl/assemblies" => { "get" => { "summary" => "General assemblies of the hub" } },
      "/asbl/full_member_requests" => { "get" => { "summary" => "Requests to become effectif (filter: status)" } },
      # 2026-10-18 — « en ordre de cotisation ? » pour Semisto Terranova (remise membre sur le plan Home).
      "/asbl/standing" => {
        "post" => {
          "summary" => "Is this e-mail address an ASBL member in good standing in the hub? Scope `asbl:standing` " \
                       "only (a dedicated scope, exercisable by a hub admin: 403 insufficient_scope otherwise).",
          "description" => "The address travels in the JSON body, never in the URL, and is filtered from the logs. " \
                           "It is matched case-insensitively against the member's address, its user account's " \
                           "and its CRM contact's in this hub. The answer carries nothing else: no name, no id. " \
                           "An unknown address, a lapsed member and a member who never paid all answer " \
                           "`{ in_good_standing: false, paid_through: null }` with 200 — the endpoint never says " \
                           "whether a person exists. `paid_through` (last day covered by a paid or offered fee) " \
                           "is only given while in good standing. 400 param_missing without `email`.",
          "requestBody" => {
            "required" => true,
            "content" => {
              "application/json" => {
                "schema" => {
                  "type" => "object",
                  "properties" => { "email" => { "type" => "string", "format" => "email" } },
                  "required" => [ "email" ]
                }
              }
            }
          },
          "responses" => {
            "200" => {
              "description" => "Standing of the address in the hub",
              "content" => {
                "application/json" => {
                  "schema" => {
                    "type" => "object",
                    "properties" => {
                      "in_good_standing" => { "type" => "boolean" },
                      "paid_through" => { "type" => %w[string null], "format" => "date" }
                    },
                    "required" => %w[in_good_standing paid_through]
                  }
                }
              }
            }
          }
        }
      },
      # ISC-436 — Academio : activités (projets academy vus par la lentille), présences, packs, référentiels.
      "/academio/activities" => { "get" => { "summary" => "Academy activities: type, location, registered count (same definition as reporting)" } },
      "/academio/activities/{id}" => { "get" => { "summary" => "Activity with its sessions (ScheduleEntry recordings) and its finances (collected, pending, other revenue, expenses, net, expected, outstanding — same report as both screens). finances.contribution is the share of the net profit going to Semisto's common pot (null when no pole rule applies: rule picked by the date of the first session): status open = estimate, closed = frozen at closing (drift_cents = how much the net moved since)." } },
      "/academio/activities/{activity_id}/closing" => {
        "post" => { "summary" => "Close the activity's financial report: freezes the net profit and its split between the common pot and the pole's pot (a loss gives 0 to the common pot). Hub admins, or academio/administratio grant holders (403 forbidden). 422 not_applicable (no pole rule), 409 already_closed. Returns finances." },
        "delete" => { "summary" => "Reopen a closed report: the contribution leaves the pots and becomes an estimate again. Hub ADMINS only (403 forbidden); 422 not_closed. Returns finances." }
      },
      "/financio/pots" => {
        "get" => { "summary" => "Semisto's common pot and each pole's pot, as the sum of closed activity reports (same figures as Finances › Qui fait vivre quoi). Optional from/to (ISO dates) bound by closing date. Scope financio." }
      },
      "/academio/attendances" => {
        "get" => { "summary" => "Attendance sheet (filters: schedule_entry_id, participant_id)" },
        "post" => { "summary" => "Set attendance: participant_id + schedule_entry_id (+ present, default true). Idempotent upsert." }
      },
      "/academio/attendances/{id}" => { "delete" => { "summary" => "Remove an attendance row" } },
      "/academio/registration_packs" => {
        "get" => { "summary" => "Packs bought by participants (filter: participant_id)" },
        "post" => { "summary" => "Add a pack to a registration (price defaults from the pack)" }
      },
      "/academio/registration_packs/{id}" => { "delete" => { "summary" => "Remove a pack from a registration" } },
      "/academio/types" => { "get" => { "summary" => "Training types of the hub" } },
      "/academio/locations" => { "get" => { "summary" => "Training locations of the hub" } },
      # ISC-437 — paiements et échéanciers : « qui n'a pas soldé » sans ouvrir un écran.
      "/payments" => {
        "get" => { "summary" => "Payments of the participants in projects you can open and edit (scope projecto; filters: status, participant_id)" },
        "post" => { "summary" => "Record a payment (participant_id, amount_cents > 0, kind deposit|balance|full), pending by default; status=paid records a payment already received in one step (Payment#mark_paid!, like the v1 « Encaisser » form), with an optional payment_method transfer|cash|bancontact|other (how it was received; 422 invalid_payment_method otherwise, or on a pending payment). 422 invalid_status for another status. A pending one is a payment link: 422 pending_payment_exists when a link is already open, 422 payment_plan_exists when the registration has a payment plan" }
      },
      "/payments/{id}" => { "get" => { "summary" => "Show a payment" } },
      "/payments/{id}/mark_paid" => { "post" => { "summary" => "Mark paid via Payment#mark_paid!, the same gesture as the Stripe webhook. 422 cancelled_payment for a cancelled link. Read under a row lock; a refunded payment is never marked paid again (no-op)" } },
      "/payments/{id}/cancel" => { "post" => { "summary" => "Cancel an open payment link (Payment#cancel!): its public page and Stripe Checkout refuse it afterwards. 422 not_pending, installment_payment (manage it from the payment plan), transfer_in_flight (a bank transfer was started through it), stripe_unreachable, checkout_in_progress (the payer opened a new Checkout session meanwhile)" } },
      "/payments/{id}/refund" => { "post" => { "summary" => "Refund in full via Payment#refund! — issued at Stripe when the payment went through it; `manual=true` records a refund made from the bank. 422 not_refundable otherwise (a Stripe refusal reads as a generic message, Stripe's own stays in the log). Screen session only: a Bearer token gets 403 screen_only." } },
      "/payments/outstanding" => { "get" => { "summary" => "Who has not settled: expected vs paid per participant (filter: participant_list_id)" } },
      "/payments/plans" => { "get" => { "summary" => "Payment plans with their installments and outstanding (filter: participant_id)" } },
      # ISC-408 — les pings : MES conversations 1:1/groupe, scopées hub ; archive irréversible.
      "/pings" => {
        "get" => { "summary" => "MY active ping conversations (hub-scoped)" },
        "post" => { "summary" => "Ping an exact set of people (user_ids[] + body) — idempotent find-or-create of the conversation" }
      },
      "/pings/{id}" => { "get" => { "summary" => "A conversation and its messages (newest first, offset), with their thread " \
                                                   "fields. `thread_parent_id` filters to the replies of ONE thread." } },
      "/pings/{id}/messages" => { "post" => { "summary" => "Reply in the conversation (body). Optional `thread_parent_id` replies " \
                                                           "in that message's thread; `also_in_channel` (default true) also shows it in the conversation." } },
      "/pings/{id}/archive" => { "post" => { "summary" => "Archive (irreversible — re-pinging starts a fresh conversation)" } },
      # ISC-439 — les commandes de pépinière (machine d'états légale, stock réservé/libéré par le modèle).
      "/nurserio/orders" => {
        "get" => { "summary" => "Nursery orders of the hub (filter: status; newest first)" },
        "post" => { "summary" => "Create an order: lines[][stock_batch_id, quantity] (+ member_id or customer_* fields)" }
      },
      "/nurserio/orders/{id}" => { "get" => { "summary" => "Order with its lines (reserved quantities included)" } },
      "/nurserio/orders/{id}/process" => { "post" => { "summary" => "new → processing: reserves stock; NON-SILENT partial reservation (unservable_lines in the response)" } },
      "/nurserio/orders/{id}/ready" => { "post" => { "summary" => "processing → ready (customer notified)" } },
      "/nurserio/orders/{id}/pickup" => { "post" => { "summary" => "ready → picked_up (reservations consumed)" } },
      "/nurserio/orders/{id}/cancel" => { "post" => { "summary" => "new/processing → cancelled (reservations released)" } },
      # #344 — les projets (buckets). Visibilité identique au web : un projet
      # invite_only dont on n'est pas membre n'est pas listé (sauf admin du hub).
      "/projects" => {
        "get" => {
          "summary" => "List the projects of the current hub (filter by q on the name, status, design_phase, design_dropped)",
          "parameters" => [
            { "name" => "q", "in" => "query", "schema" => { "type" => "string" }, "description" => "Case-insensitive match on the project name" },
            { "name" => "status", "in" => "query", "schema" => { "type" => "string", "enum" => Project::STATUSES } },
            {
              "name" => "design_phase", "in" => "query", "schema" => { "type" => "string" },
              "description" => "Comma-separated design phases (#{Project::DESIGN_PHASES.join(', ')}) — rebuilds the /conceptio/requests list " \
                               "without loading the whole hub. `reception` also matches designs with no phase (legacy imports). " \
                               "An unknown value returns 422 design_phase_unknown. Widens the door to the designs the bearer " \
                               "COORDINATES (conceptio grant), exactly like the design screens."
            },
            {
              "name" => "design_dropped", "in" => "query", "schema" => { "type" => "string", "enum" => [ "true" ] },
              "description" => "Designs dropped without follow-up (archived AND carrying a design_outcome) — the « Classées sans suite » section."
            },
            # #1170 (ISC-1076) — there is no secret project in Terranova, but the
            # DEFAULT does not move: `member` is the pre-2026-09-09 behaviour,
            # word for word. Widening is asked for, never silently granted.
            {
              "name" => "scope", "in" => "query",
              "schema" => { "type" => "string", "enum" => Api::V1::ProjectsController::PROJECT_SCOPES, "default" => "member" },
              "description" => "`member` (default) lists the projects the bearer belongs to, plus all_access ones and, for a hub admin, " \
                               "every project — the spine (`Project.accessible_to`), unchanged. `hub` lists EVERY active project of the " \
                               "hub, readable by any member since 2026-09-09 (« pas de projet secret »): trashed projects and templates " \
                               "are still excluded, and each project carries `writable` so a client can tell reading from writing. " \
                               "An unknown value returns 422 scope_unknown. Search and the home screen are NOT widened by this."
            }
          ]
        },
        "post" => {
          "summary" => "Create a project — installs the default toolkit (same as the UI picker) unless `tools[]` restricts it",
          "parameters" => [
            { "name" => "name", "in" => "query", "required" => true, "schema" => { "type" => "string" } },
            { "name" => "description", "in" => "query", "schema" => { "type" => "string" } },
            { "name" => "kind", "in" => "query", "schema" => { "type" => "string", "enum" => Project::KINDS, "default" => "circle" },
              "description" => "academy needs the academio right (403 academy_from_academy otherwise), as v1 offers it from Academy only." },
            {
              "name" => "tools", "in" => "query",
              "schema" => { "type" => "array", "items" => { "type" => "string", "enum" => Project::PICKABLE_TOOLS.keys } },
              "description" => "Omit to install the default toolkit (#{Project::DEFAULT_TOOLS.join(', ')})"
            },
            {
              "name" => "design_phase", "in" => "query", "schema" => { "type" => "string", "enum" => Project::DESIGN_PHASES },
              "description" => "kind=design only — the design's current phase. Defaults to reception. An unknown value returns 422."
            },
            {
              "name" => "design_project_type", "in" => "query",
              "schema" => { "type" => "string", "enum" => Project::DESIGN_PROJECT_TYPES },
              "description" => "kind=design only — who the design is for. Optional."
            },
            {
              "name" => "design_kind", "in" => "query", "schema" => { "type" => "string", "enum" => Project::DESIGN_KINDS },
              "description" => "kind=design only — client work or internal. Optional."
            },
            {
              "name" => "time_tracking_enabled", "in" => "query", "schema" => { "type" => "boolean" },
              "description" => "Makes the project trackable in the timesheet tray. Any member may tick it at creation, as on the " \
                               "v1 form; switching it afterwards (PATCH) stays a hub admin's gesture."
            }
          ]
        }
      },
      "/projects/{project_id}/tools" => {
        "post" => {
          "summary" => "Install a tool on an existing project (idempotent — re-installing returns the existing tool with 200)",
          "parameters" => [
            {
              "name" => "kind", "in" => "query", "required" => true,
              "schema" => { "type" => "string", "enum" => Tool::INSTALLABLE_KINDS },
              # #1025 — l'énumération reste celle du PRODUIT ; un hub peut en
              # retirer depuis /hub_settings/tools, et le refus est le même.
              # Le spec est servi à tous les hubs : annoncer ici la liste d'un
              # seul mentirait aux autres.
              "description" => "An uninstallable kind (#{Tool::UNINSTALLABLE_KINDS.join(', ')}) returns 422 tool_not_installable. " \
                               "A hub admin can also disable any kind for that hub (/hub_settings/tools); a kind disabled there " \
                               "returns the same 422 tool_not_installable, and its `installable` field lists what THAT hub allows."
            },
            { "name" => "name", "in" => "query", "schema" => { "type" => "string" }, "description" => "Defaults to the hub's name for that tool" },
            { "name" => "url", "in" => "query", "schema" => { "type" => "string" }, "description" => "Required for #{Tool::URL_KINDS.join(' and ')} (422 url_required otherwise); for designer_map, the URL of a Semisto Designer map (https://designer.semisto.org/maps/{id})" }
          ]
        }
      },
      "/projects/{id}" => {
        "get" => {
          "summary" => "Show a project of the current hub with its installed tools (and its full `design` block when kind=design). " \
                       "Since 2026-09-09 (#1170) this returns 200 for ANY active project of the hub, including one the bearer is not a " \
                       "member of, with `writable: false`. Any write on such a project's content returns 403 read_only_project. " \
                       "A project of ANOTHER hub still returns 404 — hub isolation is untouched."
        },
        "patch" => {
          "summary" => "Update name, description, color, status (active|archived only), pole_id, featured, the two design axes " \
                       "and the three design fields (next_step, received_on, area_m2). " \
                       "`design_phase` is REFUSED here (422 use_phase_transitions), see POST /projects/{id}/phase_transitions. time_tracking_enabled is hub-admins-only (403 time_tracking_admin_only otherwise). " \
                       "A project member whose role is member (« Membre ») gets 403 project_admins_only: settings belong to the project's admins and the hub admins. " \
                       "Writing `access` is a screen gesture: a bearer token gets 403 screen_only (like PATCH /my/projects/{project_id}/people/access).",
          "parameters" => [
            { "name" => "name", "in" => "query", "schema" => { "type" => "string" } },
            { "name" => "description", "in" => "query", "schema" => { "type" => "string" } },
            { "name" => "color", "in" => "query", "schema" => { "type" => "string" } },
            {
              "name" => "status", "in" => "query", "schema" => { "type" => "string", "enum" => %w[active archived] },
              "description" => "Anything else (trashed) returns 422 status_not_settable. Archiving a design does NOT drop it " \
                               "without follow-up: use POST /projects/{id}/design_outcome so it lands in « Classées sans suite »."
            },
            { "name" => "design_project_type", "in" => "query", "schema" => { "type" => "string", "enum" => Project::DESIGN_PROJECT_TYPES } },
            { "name" => "design_kind", "in" => "query", "schema" => { "type" => "string", "enum" => Project::DESIGN_KINDS } },
            {
              "name" => "design_next_step", "in" => "query", "schema" => { "type" => "string" },
              "description" => "kind=design — the next step decided in the triage meeting. The ONE field a conceptio grant holder " \
                               "who is not a member of the project may write."
            },
            {
              "name" => "design_received_on", "in" => "query", "schema" => { "type" => "string", "format" => "date" },
              "description" => "kind=design — when the request arrived. Project members only (403 coordination_read_only otherwise)."
            },
            {
              "name" => "design_area_m2", "in" => "query", "schema" => { "type" => "number" },
              "description" => "kind=design — the site area. Project members only (403 coordination_read_only otherwise)."
            },
            {
              "name" => "design_quote_euros", "in" => "query", "schema" => { "type" => "string" },
              "description" => "kind=design — the quote amount excl. VAT, entered by hand (e.g. \"4250,50\"); empty clears it and falls back to the accepted Designer offer. Project members only."
            },
            { "name" => "time_tracking_enabled", "in" => "query", "schema" => { "type" => "boolean" },
              "description" => "Hub admins only — 403 time_tracking_admin_only otherwise." },
            { "name" => "pole_id", "in" => "query", "schema" => { "type" => "integer", "nullable" => true },
              "description" => "The project's pole — an id from GET /poles (same hub; another hub's pole is 422). Empty clears it." },
            { "name" => "folder_id", "in" => "query", "schema" => { "type" => "integer", "nullable" => true },
              "description" => "The project's folder: an id from GET /folders (same hub; another hub's folder is a 404). Empty takes the project out of its folder. " \
                               "Project admins and hub admins only (403 project_admins_only otherwise)." },
            { "name" => "featured", "in" => "query", "schema" => { "type" => "boolean" },
              "description" => "Featured on the hub's home page, between the HQ band and the folders. " \
                               "Hub admins only — 403 featured_admin_only otherwise." },
            { "name" => "nova_watch", "in" => "query", "schema" => { "type" => "boolean" },
              "description" => "Nova's weekly watch: every Monday she reads the project and posts a message " \
                               "only when something is stuck. Any member who can write the project." },
            { "name" => "icon", "in" => "query", "schema" => { "type" => "string" },
              "description" => "The project's image: the signed_id of a direct upload reserved by me for this hub (POST /direct_uploads), " \
                               "PNG, JPEG, WebP or GIF, 5 MB at most. Project admins only (403 project_admins_only otherwise); " \
                               "invalid_signed_id / upload_incomplete (422) for a foreign or unfinished upload." },
            { "name" => "remove_icon", "in" => "query", "schema" => { "type" => "boolean" },
              "description" => "true removes the image (the initial badge comes back). Project admins only. Not together with icon (422 icon_conflict)." }
          ]
        }
      },
      # #1159 — LES GESTES DU TRIAGE DESIGN. Ils existaient à l'écran et nulle
      # part à l'API : poser la prochaine étape, changer la phase, mettre en
      # veille ou classer sans suite depuis Slack demandait un navigateur.
      # Toutes ces routes : scope `projecto`, 404 sur un projet non-design, d'un
      # autre hub, à la corbeille ou qu'on ne coordonne pas.
      "/projects/{project_id}/phase_transitions" => {
        "post" => {
          "summary" => "Move a design to another phase — composes a PhaseTransition recordable, records the activity event " \
                       "and applies the phase's to-do template. THE only way to change design_phase after creation.",
          "parameters" => [
            {
              "name" => "to_phase", "in" => "query", "required" => true,
              "schema" => { "type" => "string", "enum" => Project::DESIGN_PHASES },
              "description" => "Unknown phase, or the phase the design is already in: 422 invalid."
            },
            { "name" => "note", "in" => "query", "schema" => { "type" => "string" }, "description" => "Optional — why the design moves. Kept in the history." }
          ]
        }
      },
      "/projects/{project_id}/design_hold" => {
        "post" => {
          "summary" => "Put a design on hold — a flag BESIDE the phase (the design keeps the step it stopped at). Returns the project.",
          "parameters" => [
            { "name" => "reason", "in" => "query", "schema" => { "type" => "string" }, "description" => "Optional — why it sleeps." },
            { "name" => "since", "in" => "query", "schema" => { "type" => "string", "format" => "date" }, "description" => "Defaults to today." }
          ]
        },
        "delete" => { "summary" => "Wake a design up — clears both hold fields; it restarts exactly where it stopped" }
      },
      "/projects/{project_id}/design_outcome" => {
        "post" => {
          "summary" => "Drop a design request without follow-up: writes the outcome, the internal note and the date, THEN archives it " \
                       "(one transaction). It leaves the in-progress lists AND lands in « Classées sans suite » — which " \
                       "PATCH status=archived alone never did.",
          "parameters" => [
            {
              "name" => "outcome", "in" => "query", "required" => true,
              "schema" => { "type" => "string", "enum" => Project::DESIGN_OUTCOMES },
              "description" => "Only from a REQUEST phase (#{Project::DESIGN_REQUEST_PHASES.join(', ')}) and only on a design: 422 not_a_request."
            },
            { "name" => "note", "in" => "query", "schema" => { "type" => "string" }, "description" => "Optional internal note. No email is ever sent." },
            { "name" => "on", "in" => "query", "schema" => { "type" => "string", "format" => "date" }, "description" => "Closing date, defaults to today." }
          ]
        },
        "delete" => { "summary" => "Resume a dropped design — clears the outcome and restores it to the phase it never left" }
      },
      "/projects/{project_id}/holders" => {
        "post" => {
          "summary" => "Add a holder (a Contact of the hub) to a design — first one becomes primary. Project members only " \
                       "(403 coordination_read_only for a conceptio grant holder who is not a member).",
          "parameters" => [
            {
              "name" => "contact_id", "in" => "query", "required" => true, "schema" => { "type" => "integer" },
              "description" => "A contact of ANOTHER hub returns 404. An already-registered contact returns 422 already_there."
            }
          ]
        }
      },
      "/projects/{project_id}/holders/{id}" => {
        "delete" => { "summary" => "Remove a holder (`id` = the holder's id, as read in project.design.holders)" }
      },
      "/interface_grants" => {
        "get" => { "summary" => "List interface grants governed by the current hub (admin)" },
        "post" => { "summary" => "Grant a constellation interface to a MEMBER of the current hub (admin): {interface_grant {user_id, interface}}; " \
                                 "404 for a user who is not a member of the hub. Records an interface_grant_granted Event" }
      },
      "/interface_grants/{id}" => {
        "delete" => { "summary" => "Revoke an interface grant (admin)" }
      },
      "/members" => {
        "get" => {
          "summary" => "List global members, each with its secondary_emails (id, email, confirmed); `email` is the primary address, where notifications go",
          "parameters" => [
            { "name" => "email", "in" => "query", "schema" => { "type" => "string" },
              "description" => "Find THE member who owns this address — primary or confirmed secondary. Returns 0 or 1 member." }
          ]
        },
        "post" => { "summary" => "Create a global member (admin)" }
      },
      "/members/{id}" => {
        "get" => { "summary" => "Show a global member" }
      },
      "/member_enrollments" => {
        "get" => { "summary" => "List member enrollments of the current hub (admin)" },
        "post" => { "summary" => "Enroll a member in the current hub (admin)" }
      },
      "/member_enrollments/{id}" => {
        "delete" => { "summary" => "Remove a member enrollment (admin)" }
      },
      "/hubs" => {
        "get" => { "summary" => "List hubs with aggregate stats (superadmin, network scope)." },
        "post" => { "summary" => "Provision a new hub: HQ project, default poles, initial admin invited by e-mail (superadmin). 422 invalid " \
                                 "{messages, fields} naming the form fields at fault (admin_email when blank or refused)." }
      },
      # v2 : « Prendre l'identité d'un utilisateur » (v1 /network/impersonations).
      "/network/impersonations" => {
        "get" => { "summary" => "Superadmin impersonation (network scope, screen only: 403 screen_only for a Bearer token, since it lists members of every hub): open sessions [{id, superadmin {id, name}, target {id, name}, hub {id, name}, " \
                                "started_at, stale (open for more than 24 h)}], query, results (one row per person AND hub, matched on first name, " \
                                "last name or e-mail, never oneself nor a non-human account: [{user_id, name, display_name, email (null when it is " \
                                "the name), hub, role, role_label}]), truncated, results_max (50), portal_results (inactive members: member-space " \
                                "access only, no team membership in any hub: [{member_id, name, email, hubs [{id, name}], role_label}]), " \
                                "portal_truncated, and the journal of closed sessions (50 latest, " \
                                "with ended_at and the target's frozen role).",
                   "parameters" => [ { "name" => "q", "in" => "query", "required" => false, "schema" => { "type" => "string" } } ] },
        "post" => { "summary" => "Start impersonating user_id in hub_id (superadmin). Screen only: 403 screen_only for a Bearer token; it " \
                                 "switches THIS browser's session cookies, as v1 does. 422 not_self, not_human or not_member {message}; 409 " \
                                 "already_impersonating. Answers 201 {redirect, message}." }
      },
      "/network/impersonations/member_portal" => {
        "post" => { "summary" => "Open the member space (My Semisto portal) of an inactive member, member_id: one with no team membership in any hub " \
                                 "(superadmin, network scope). Screen only: 403 screen_only for a Bearer token. Issues the 5-minute portal " \
                                 "impersonation token, as the contact record does, and records my_semisto.impersonated on each linked contact. " \
                                 "422 not_self or has_team_access {message}; 404 unknown member. Answers 201 {redirect} (the portal sign-in URL)." }
      },
      # v2 : « Fusionner des personnes » (v1 /adminland/people_merges), niveau réseau.
      "/network/people_merges" => {
        "get" => { "summary" => "Search people across every hub to merge (superadmin, network scope, screen only: 403 screen_only for a Bearer token; " \
                                "403 impersonation_refused during an impersonation). Humans only, matched on first name, last name or e-mail: " \
                                "people_merges {query, results [{id, name, display_name, email, hubs [{id, name}]}], truncated, results_max (50)}.",
                   "parameters" => [ { "name" => "q", "in" => "query", "required" => false, "schema" => { "type" => "string" } } ] },
        "post" => { "summary" => "Merge two accounts: survivor_id survives, absorbed_id is absorbed. IRREVERSIBLE. Superadmin, network scope, screen " \
                                 "only (403 screen_only), refused during an impersonation (403 impersonation_refused). dry_run=true answers the " \
                                 "figures {preview, survivor, absorbed} and changes nothing; the real merge requires confirmed=true (422 " \
                                 "confirmation_required) and runs User#merge_into! as the v1 screen does. 422 same_person or merge_refused {messages}; 404 unknown person." }
      },
      "/impersonation" => {
        "delete" => { "summary" => "Stop the current impersonation and restore the superadmin's session (outside the superadmin guard: the " \
                                   "impersonated person can leave from any screen). Screen only (403 screen_only); 409 not_impersonating. " \
                                   "Answers {redirect, message}." }
      },
      "/my/current_hub" => {
        "put" => { "summary" => "Choose the hub of the screen session (v1 POST /hubs/{id}/switch): hub_id, a hub the person belongs to (404 not_a_member, nothing is " \
                                "set). The hub-scoped screens (Hub settings, Administratif, Academy) read it. Screen only: a Bearer token gets 403 screen_only " \
                                "(its hub is its token's, or X-Hub-Id). Answers {current_hub {id, name}}.",
                   "parameters" => [ { "name" => "hub_id", "in" => "query", "required" => true, "schema" => { "type" => "integer" } } ] }
      },
      "/impersonation/banner" => {
        "patch" => { "summary" => "Collapse or expand the impersonation banner (the same session state as v1). Screen only; 409 " \
                                  "not_impersonating. Answers {collapsed}." }
      },
      "/hubs/{id}" => {
        "get" => { "summary" => "Show a hub with aggregate stats (superadmin)" },
        "put" => { "summary" => "Update a hub's identity/config (superadmin)" },
        "delete" => { "summary" => "Delete a hub (superadmin). Screen only: a Bearer token, even network-scoped, gets 403 screen_only." }
      },
      # ISC-621 : les savoirs et dépôts GLOBAUX de Nova (v1 /network/nova_skills).
      "/network/nova_skills" => {
        "get" => { "summary" => "Global Nova knowledge for the v2 screen (as v1 /network/nova_skills): network_nova {skills [{id, title, usage, " \
                                "enabled, updated_on, body_html, body_source_html (the source with attached files described, for the editor; null when the body holds an element the editor cannot keep)}], " \
                                "repos [{id, url, enabled, has_token (never the token)}], max_body}. Inherited by every hub. Screen session only (403 screen_only for a Bearer token), superadmin; body_html is sanitized." },
        "post" => { "summary" => "Create a global Nova skill. Body: {nova_skill: {title, usage, enabled, body}}. 422 invalid. Screen session only " \
                                 "(403 screen_only for a Bearer token), superadmin." }
      },
      "/network/nova_skills/{id}" => {
        "patch" => { "summary" => "Update a global Nova skill (hub skills are 404). Screen session only, superadmin." },
        "delete" => { "summary" => "Delete a global Nova skill, for every hub. Screen session only, superadmin." }
      },
      "/network/nova_skill_repos" => {
        "post" => { "summary" => "Add a global skills repository. Body: {nova_skill_repo: {repo_url, access_token}}. Screen session only, superadmin." }
      },
      "/network/nova_skill_repos/{id}" => {
        "delete" => { "summary" => "Remove a global skills repository (hub ones are 404). Screen session only, superadmin." }
      },
      # Phase 7 — Planto : catalogue botanique global. Lecture ouverte (tout token
      # valide) ; écriture réservée au scope `planto`. Aucun DELETE (référentiel global).
      "/plant/genera" => {
        "get" => { "summary" => "List botanical genera (global Planto catalog)" },
        "post" => { "summary" => "Create a genus (requires the planto scope)" }
      },
      "/plant/genera/{id}" => {
        "get" => { "summary" => "Show a genus with its species ids" },
        "patch" => { "summary" => "Update a genus (requires the planto scope)" }
      },
      "/plant/species" => {
        "get" => { "summary" => "List species (filter by genus_id, q)" },
        "post" => { "summary" => "Create a species (planto scope; multipart `silhouette_illustration` attaches the botanical illustration)" }
      },
      "/plant/species/{id}" => {
        "get" => { "summary" => "Show a species with its rich botanical fields" },
        "patch" => { "summary" => "Update a species (planto scope; multipart `silhouette_illustration` attaches or replaces the illustration)" }
      },
      "/plant/varieties" => {
        "get" => { "summary" => "List varieties (filter by species_id)" },
        "post" => { "summary" => "Create a variety (requires the planto scope)" }
      },
      "/plant/varieties/{id}" => {
        "get" => { "summary" => "Show a variety" },
        "patch" => { "summary" => "Update a variety (requires the planto scope)" }
      },
      # Nurserio — catalogue de la pépinière (scope `nurserio`, hub-scopé). Écriture
      # ouverte à la sync du catalogue fournisseur ; `reserved_quantity` reste piloté
      # par la machine d'états des commandes (refusé en écriture, 422).
      "/nurserio/stock_batches" => {
        "get" => { "summary" => "List stock batches of the current hub (filter by site_id, species_id, variety_id, in_stock, limit)" },
        "post" => { "summary" => "Create a stock batch (reserved_quantity is refused — driven by orders)" }
      },
      "/nurserio/stock_batches/{id}" => {
        "get" => { "summary" => "Show a stock batch (species/variety, container, site, quantities, stage, price)" },
        "patch" => { "summary" => "Update a stock batch (quantities, price, stage — reserved_quantity is refused)" }
      },
      "/nurserio/sites" => {
        "get" => { "summary" => "List the hub's nursery sites / pickup points (read-only reference)" }
      },
      "/nurserio/containers" => {
        "get" => { "summary" => "List the hub's production containers (read-only reference)" }
      },
      # Administratio — dépenses du hub (scope `administratio`, hub-scopé). Écriture
      # ouverte à l'import automatisé des factures fournisseurs (idempotent via
      # `external_ref`). Le justificatif s'attache en multipart (champ `document`).
      "/administratio/expenses" => {
        "get" => { "summary" => "List expenses of the current hub (filter by status, from, to, external_ref, limit, offset)" },
        "post" => { "summary" => "Create an expense (receipts: multipart `document`/`documents[]`, or `documents: [signed_id]` from POST /direct_uploads; VAT/total are computed server-side)" }
      },
      "/administratio/expenses/{id}" => {
        "get" => { "summary" => "Show an expense of the current hub" },
        "patch" => { "summary" => "Update an expense (receipts ADDED: multipart `document`/`documents[]`, or `documents: [signed_id]` from POST /direct_uploads)" }
      },
      # Administratio — recettes du hub (mandat autonomie 2026-07-22). Montants en
      # cents ; lignes multi-taux via `lines_attributes` (les lignes font foi).
      "/administratio/revenues" => {
        "get" => { "summary" => "List revenues of the current hub (filter by status, q, from, to, limit, offset)" },
        "post" => { "summary" => "Create a revenue (cents amounts; multi-rate via lines_attributes; VAT/total computed server-side; receipts: `documents: [signed_id]` from POST /direct_uploads, or multipart)" }
      },
      "/administratio/revenues/{id}" => {
        "get" => { "summary" => "Show a revenue of the current hub" },
        "patch" => { "summary" => "Update a revenue (lines_attributes with _destroy to edit multi-rate lines; receipts ADDED: `documents: [signed_id]` from POST /direct_uploads, or multipart)" }
      },
      # Administratio — structures juridiques du hub (création, édition, suppression : Paths::Administratio).
      "/administratio/structures" => {
        "get" => { "summary" => "List the hub's legal structures (name, VAT regime, default) — structure_id for records" }
      },
      # Administratio — grand livre + rapprochement (mandat autonomie 2026-07-22).
      # La liste et la fiche (le tableau des Mouvements, A5) : Paths::Administratio.
      "/administratio/transactions/{id}/reconcile" => {
        "post" => { "summary" => "Reconcile with a document (document_type: Expense|Revenue|VatDeclaration, document_id) — marks the piece paid/received; a VAT filing gets the movement's date as its payment date (paying VAT settles a debt: no expense)" },
        "delete" => { "summary" => "Undo the reconciliation" }
      },
      "/administratio/transactions/{id}/ignore" => {
        "post" => { "summary" => "Set aside a movement with no piece (bank fees, internal transfer…)" }
      },
      "/administratio/transactions/{id}/restore" => {
        "post" => { "summary" => "Put an ignored movement back in the queue" }
      },
      # Administratio — notes de frais kilométriques (#372). Les gestes de
      # décision et de paiement sont décrits dans Paths::Administratio.
      "/administratio/mileage_claims" => {
        "get" => {
          "summary" => "List the mileage claims you can see — all of the hub for an admin, your own otherwise. Filters: status, year " \
                       "(calendar year of creation, as the Administratif table: a claim's period is free text). WITHOUT year, every year is " \
                       "returned: the v2 screen must send the fiscal year chosen in its bar (the v1 screen always filters by it). " \
                       "Each row adds requester_display_name, expense {id, name} (the « Dépense » column), amount_locked and edit_fields " \
                       "(the cells the token bearer may edit, as PATCH /administratio/mileage_claims/{id}/field). Paginated by limit/offset, " \
                       "or the whole filter with all=true (up to #{::Api::V1::Administratio::MileageClaimsController::CAP} rows, `capped` says " \
                       "when there are more). Also returns counts_by_status (for the year, every status) and totals {count, amount_cents, " \
                       "kilometers} over the whole filter, never over one page.",
          "parameters" => [
            { "name" => "status", "in" => "query", "schema" => { "type" => "string", "enum" => ::MileageClaim::STATUSES } },
            { "name" => "year", "in" => "query", "schema" => { "type" => "integer" },
              "description" => "Calendar year of creation. Absent: every year (the v2 screen must send the fiscal year of its bar)" },
            { "name" => "all", "in" => "query", "schema" => { "type" => "boolean" } },
            { "name" => "limit", "in" => "query", "schema" => { "type" => "integer" } },
            { "name" => "offset", "in" => "query", "schema" => { "type" => "integer" } }
          ]
        }
      },
      "/administratio/mileage_claims/{id}" => {
        "get" => { "summary" => "Show a mileage claim of the current hub, as the side panel: plus decided_by_name, decided_by_system, " \
                                "amount_locked, expense {id, name, total_incl_vat_cents, status}, and can {edit, decide, pay, delete, " \
                                "edit_fields} for the token bearer (the screen's guards)." }
      }
    }
  end

  def schemas
    core_schemas.merge(OpenapiGenerator::Paths::Semos.schemas, OpenapiGenerator::Paths::Marketplace.schemas,
                       OpenapiGenerator::Paths::Missions.schemas, OpenapiGenerator::Paths::EventRegistrations.schemas)
  end

  def core_schemas
    {
      # Une page du Playbook à écrire (`/my/playbook/chapters/{id}/pages`, `/my/playbook/pages/{id}`).
      "PlaybookPageInput" => {
        "type" => "object",
        "properties" => {
          "title" => { "type" => "string" },
          "body" => { "type" => "string", "description" => "HTML" },
          "status" => { "type" => "string", "enum" => %w[draft review published] },
          "key_page" => { "type" => "boolean" },
          "review_on" => { "type" => "string", "format" => "date", "nullable" => true },
          "author_ids" => { "type" => "array", "items" => { "type" => "integer" } }
        }
      },
      # #1063 — UNE PERSONNE, PARTOUT PAREIL. `name` est le NOM COMPLET, et le
      # reste : l'interface affiche désormais le prénom, l'API non. Les deux
      # moitiés sont exposées à côté pour qui veut composer autrement.
      "Person" => {
        "type" => "object",
        "properties" => {
          "id" => { "type" => "integer" },
          "name" => { "type" => "string", "description" => "Full name — « Prénom Nom ». Falls back to the email address when both halves are empty." },
          "first_name" => { "type" => "string", "nullable" => true },
          "last_name" => { "type" => "string", "nullable" => true }
        }
      },
      "Recording" => {
        "type" => "object",
        "properties" => {
          "id" => { "type" => "integer" },
          "recordable_type" => { "type" => "string", "enum" => Recording::RECORDABLE_TYPES },
          "title" => { "type" => "string", "nullable" => true },
          "status" => { "type" => "string", "enum" => Recording::STATUSES },
          "body" => { "type" => "string", "nullable" => true,
                      "description" => "Rich-text body as stored HTML. Only on recordables that have one " \
                                       "(Document, Message, Comment, Note, Answer, InboxForward, Draft)." },
          "bucket_id" => { "type" => "integer" },
          "parent_id" => { "type" => "integer", "nullable" => true },
          # #1062 — mis en avant sur la page du projet. L'horodatage EST l'ordre
          # d'affichage (le plus ancien d'abord), pas seulement l'état.
          "spotlighted_at" => { "type" => "string", "format" => "date-time", "nullable" => true },
          "spotlighted_by_id" => { "type" => "integer", "nullable" => true },
          # 2026-10-09 — qui a consulté un message. Sur GET /recordings/{id} seulement.
          "readers" => {
            "type" => "object",
            "description" => "Only on Message recordings, and only on GET /recordings/{id}. `seen`: everyone who opened " \
                             "the message page (author excluded), oldest first, with the first and last time they did. " \
                             "`not_seen`: project members who have not opened it yet.",
            "properties" => {
              "seen" => { "type" => "array", "items" => {
                "allOf" => [ { "$ref" => "#/components/schemas/Person" },
                             { "type" => "object", "properties" => {
                               "first_seen_at" => { "type" => "string", "format" => "date-time" },
                               "last_seen_at" => { "type" => "string", "format" => "date-time" } } } ] } },
              "not_seen" => { "type" => "array", "items" => { "$ref" => "#/components/schemas/Person" } }
            }
          },
          # Présent UNIQUEMENT sur les recordings Todo : de quoi bâtir une liste de
          # tâches sans un second appel par tâche.
          "todo" => {
            "type" => "object",
            "description" => "Only on Todo recordings.",
            "properties" => {
              "due_on" => { "type" => "string", "format" => "date", "nullable" => true },
              "completed" => { "type" => "boolean" },
              "completed_at" => { "type" => "string", "format" => "date-time", "nullable" => true },
              "assignees" => { "type" => "array", "items" => { "$ref" => "#/components/schemas/Person" } },
              # #600 — les personnes prévenues à l'ACHÈVEMENT de la tâche.
              "completion_watcher_ids" => { "type" => "array", "items" => { "type" => "integer" } },
              # #601 — récurrence. `series_id` est l'id du RECORDING de la série.
              "recurrence" => { "type" => "string", "enum" => Recurring::RECURRENCES },
              "recurrence_config" => { "type" => "object" },
              "recurrence_until" => { "type" => "string", "format" => "date", "nullable" => true },
              "recurrence_role" => { "type" => "string", "enum" => Recurring::RECURRENCE_ROLES },
              "series_id" => { "type" => "integer", "nullable" => true }
            }
          },
          # #1160 — présent UNIQUEMENT sur les recordings Quote. Les montants
          # sont CALCULÉS des lignes (jamais posés) ; le statut et les dates sont
          # le résidu des trois gestes, jamais des champs qu'on écrit.
          "quote" => {
            "type" => "object",
            "description" => "Only on Quote recordings. Read-only lifecycle: status, sent_on, accepted_on, accepted_via " \
                             "and accepted_by_name are written by quote_send / quote_accept, never by POST or PATCH.",
            "properties" => {
              "version" => { "type" => "integer" },
              "status" => { "type" => "string", "enum" => Quote::STATUSES },
              "vat_rate" => { "type" => "string" },
              "sent_on" => { "type" => "string", "format" => "date", "nullable" => true },
              "accepted_on" => { "type" => "string", "format" => "date", "nullable" => true },
              "accepted_via" => { "type" => "string", "enum" => QuoteAcceptance::VIA, "nullable" => true,
                                  "description" => "holder — the holder signed from their My Semisto page; team — the team recorded an agreement received elsewhere." },
              "accepted_by_name" => { "type" => "string", "nullable" => true },
              "valid_until" => { "type" => "string", "format" => "date", "nullable" => true },
              "subtotal_cents" => { "type" => "integer", "readOnly" => true, "description" => "Computed from the lines (legacy amounts as fallback)" },
              "vat_cents" => { "type" => "integer", "readOnly" => true },
              "total_cents" => { "type" => "integer", "readOnly" => true },
              "amounts_from_legacy" => { "type" => "boolean", "readOnly" => true, "description" => "True when the amounts come from the import rather than from lines" },
              "revenue_id" => { "type" => "integer", "nullable" => true, "description" => "The draft Administratio revenue dropped on acceptance — the proof of idempotence" },
              "sendable" => { "type" => "boolean", "readOnly" => true, "description" => "False once accepted: a signature is not asked twice (422 already_accepted)" },
              "empty" => { "type" => "boolean", "readOnly" => true, "description" => "Nothing to offer — no line and no legacy amount; the screen asks for confirmation" },
              "lines" => {
                "type" => "array",
                "description" => "The quote lines, in order. Written through POST /recordings with type=QuoteLine and parent_id = this recording.",
                "items" => {
                  "type" => "object",
                  "properties" => {
                    "description" => { "type" => "string" },
                    "quantity" => { "type" => "number" },
                    "unit" => { "type" => "string", "nullable" => true },
                    "unit_price_cents" => { "type" => "integer" },
                    "position" => { "type" => "integer" }
                  }
                }
              }
            }
          },
          # Présent UNIQUEMENT sur les recordings Question (check-ins) : le
          # rendez-vous complet, et POURQUOI il ne sonne plus (#1141).
          "question" => {
            "type" => "object",
            "description" => "Only on Question (check-in) recordings.",
            "properties" => {
              "frequency" => { "type" => "string", "enum" => Question::FREQUENCIES },
              "ask_hour" => { "type" => "integer", "description" => "Hour of day (0..23, app time zone) when the question is asked." },
              "paused" => { "type" => "boolean", "description" => "Admin pause (\"stop asking this question\"). Distinct from a personal opt-out." },
              # #1141 — `paused: false` n'a jamais suffi à expliquer un silence.
              "askable" => {
                "type" => "boolean",
                "description" => "Computed. False when the question can no longer be asked at all: paused, " \
                                 "its Check-ins tool switched off in the project or hidden hub-wide, " \
                                 "or its project archived/trashed. The scheduler asks only when this is true."
              },
              "participant_ids" => {
                "type" => "array", "items" => { "type" => "integer" },
                "description" => "Explicit selection of who is asked; empty means every human member of the project."
              }
            }
          },
          # #1139 — présent UNIQUEMENT sur les recordings Timesheet. `description`
          # est la NOTE courte de la ligne : elle s'écrit à la création (même
          # champ) et se relit ici, pour que Nova pose la même mention qu'une
          # personne au tiroir de pointage.
          "timesheet" => {
            "type" => "object",
            "description" => "Only on Timesheet recordings.",
            "properties" => {
              "user_id" => { "type" => "integer" },
              "worked_on" => { "type" => "string", "format" => "date" },
              "hours" => { "type" => "number" },
              "billable" => { "type" => "boolean" },
              # #1242 — les heures passées AU-DELÀ du forfait acheté par le
              # client. Le drapeau QUALIFIE une heure facturable, il ne l'exclut
              # pas : `billable` reste vrai, les rapports en font une ligne
              # séparée. Faux sur une heure Semos, toujours (invariant).
              "beyond_package" => { "type" => "boolean",
                                    "description" => "Billable hours logged BEYOND the client's agreed package. " \
                                                     "Requires billable: true (422 otherwise) — Semos hours can never be beyond package. " \
                                                     "Never subtracted from the billable total; reported as a separate line." },
              "description" => { "type" => "string", "nullable" => true,
                                 "maxLength" => Timesheet::NOTE_MAX,
                                 "description" => "Short note on the line (\"Semisto Day\"). " \
                                                  "Bounded to #{Timesheet::NOTE_MAX} characters on create." },
              "phase" => { "type" => "string", "nullable" => true },
              "kilometers" => { "type" => "integer" }
            }
          }
        }
      },
      "Project" => {
        "type" => "object",
        "properties" => {
          "id" => { "type" => "integer" },
          "name" => { "type" => "string" },
          "description" => { "type" => "string", "description" => "Plain text rendering of the rich-text description" },
          "kind" => { "type" => "string", "enum" => Project::KINDS },
          "status" => { "type" => "string", "enum" => Project::STATUSES },
          "access" => { "type" => "string", "enum" => Project::ACCESSES },
          "folder_id" => { "type" => "integer", "nullable" => true },
          "pole_id" => { "type" => "integer", "nullable" => true },
          "creator_id" => { "type" => "integer" },
          "time_tracking_enabled" => {
            "type" => "boolean",
            "description" => "Suivi du temps activé — condition pour pointer des heures sur ce projet ; " \
                             "modifiable par un admin du hub."
          },
          "featured" => {
            "type" => "boolean",
            "description" => "Mis en avant sur l'accueil du hub (un projet par pôle, typiquement) ; " \
                             "modifiable par un admin du hub."
          },
          "nova_watch" => {
            "type" => "boolean",
            "description" => "Veille de Nova — chaque lundi, elle relit le projet et poste un message " \
                             "seulement si quelque chose coince ; modifiable par un membre du projet."
          },
          # #1159 — LA FICHE DESIGN COMPLÈTE. Le bloc n'en rendait que trois
          # champs : un agent qui reconstitue l'écran « Demandes » devait deviner
          # depuis quand une demande attend, ce qu'on avait décidé d'en faire, si
          # elle dormait et qui la portait. Absent des autres kinds.
          "design" => {
            "type" => "object", "nullable" => true,
            "description" => "kind=design only — everything the triage screen reads.",
            "properties" => {
              "phase" => { "type" => "string", "enum" => Project::DESIGN_PHASES, "nullable" => true },
              "project_type" => { "type" => "string", "enum" => Project::DESIGN_PROJECT_TYPES, "nullable" => true },
              "kind" => { "type" => "string", "enum" => Project::DESIGN_KINDS, "nullable" => true },
              "received_on" => {
                "type" => "string", "format" => "date",
                "description" => "Never null: the entered date, falling back to the creation date (design_received_date)."
              },
              "next_step" => { "type" => "string", "nullable" => true },
              "area_m2" => { "type" => "number", "nullable" => true },
              "quote_cents" => { "type" => "integer", "nullable" => true, "description" => "The quote amount excl. VAT entered by hand (design_quote_euros); null when none." },
              "planted_on" => { "type" => "string", "format" => "date", "nullable" => true },
              "on_hold_since" => { "type" => "string", "format" => "date", "nullable" => true },
              "on_hold_reason" => { "type" => "string", "nullable" => true },
              "outcome" => { "type" => "string", "enum" => Project::DESIGN_OUTCOMES, "nullable" => true },
              "outcome_note" => { "type" => "string", "nullable" => true },
              "closed_on" => { "type" => "string", "format" => "date", "nullable" => true },
              "holders" => {
                "type" => "array",
                "description" => "Primary first. `id` is the holder's id — the one DELETE /projects/{id}/holders/{id} takes.",
                "items" => {
                  "type" => "object",
                  "properties" => {
                    "id" => { "type" => "integer" },
                    "contact_id" => { "type" => "integer" },
                    "name" => { "type" => "string", "nullable" => true },
                    "primary" => { "type" => "boolean" },
                    "position" => { "type" => "integer", "nullable" => true }
                  }
                }
              },
              "latest_quote" => {
                "type" => "object", "nullable" => true,
                "description" => "The highest-version live quote — same rule as the « Demandes » screen. `id` is its RECORDING id.",
                "properties" => {
                  "id" => { "type" => "integer" },
                  "version" => { "type" => "integer" },
                  "status" => { "type" => "string", "enum" => Quote::STATUSES },
                  "sent_on" => { "type" => "string", "format" => "date", "nullable" => true },
                  "accepted_on" => { "type" => "string", "format" => "date", "nullable" => true }
                }
              }
            }
          },
          "tools" => {
            "type" => "array",
            "description" => "Installed tools; `root_recording_id` is the parent to compose recordings under.",
            "items" => {
              "type" => "object",
              "properties" => {
                "id" => { "type" => "integer" },
                "kind" => { "type" => "string" },
                "name" => { "type" => "string", "nullable" => true },
                "root_recording_id" => { "type" => "integer", "nullable" => true },
                "settings" => {
                  "type" => "object", "additionalProperties" => true,
                  "description" => "Per-instance settings (#825). Absent keys mean the default: " \
                                   "#{Tool::SETTING_DEFAULTS.map { |k, v| "#{k} → #{v.to_json}" }.join('; ')}"
                }
              }
            }
          }
        }
      },
      "PersonalReminder" => {
        "type" => "object",
        "properties" => {
          "id" => { "type" => "integer" },
          "title" => { "type" => "string" },
          "due_on" => { "type" => "string", "format" => "date", "nullable" => true },
          "completed" => { "type" => "boolean" },
          "completed_at" => { "type" => "string", "format" => "date-time", "nullable" => true },
          "notes_html" => { "type" => "string", "nullable" => true, "description" => "The details, rendered and sanitized (null when empty)" },
          "notes_source_html" => { "type" => "string", "description" => "The details with their attached files described, for the editor" },
          "saved_message_id" => { "type" => "integer", "nullable" => true, "description" => "The saved message it was born from" },
          "created_at" => { "type" => "string", "format" => "date-time" },
          "updated_at" => { "type" => "string", "format" => "date-time" }
        }
      },
      "SavedMessage" => {
        "type" => "object",
        "properties" => {
          "id" => { "type" => "integer" },
          "kind" => { "type" => "string", "enum" => %w[campfire ping] },
          "message_id" => { "type" => "integer" },
          "channel_id" => { "type" => "integer", "nullable" => true },
          "excerpt" => { "type" => "string" },
          "author" => { "type" => "string", "nullable" => true },
          "message_created_at" => { "type" => "string", "format" => "date-time", "nullable" => true },
          "channel_name" => { "type" => "string", "nullable" => true },
          "thread_root_id" => { "type" => "integer", "nullable" => true, "description" => "The thread root when the message stayed in its thread" },
          "completed" => { "type" => "boolean" },
          "completed_at" => { "type" => "string", "format" => "date-time", "nullable" => true },
          "personal_reminder_id" => { "type" => "integer", "nullable" => true },
          "created_at" => { "type" => "string", "format" => "date-time" },
          "updated_at" => { "type" => "string", "format" => "date-time" }
        }
      },
      "InterfaceGrant" => {
        "type" => "object",
        "properties" => {
          "id" => { "type" => "integer" },
          "user_id" => { "type" => "integer" },
          "interface" => { "type" => "string", "enum" => InterfaceGrant::INTERFACES },
          "hub_id" => { "type" => "integer", "nullable" => true },
          "granted_by_id" => { "type" => "integer", "nullable" => true },
          "source_hub_id" => { "type" => "integer", "nullable" => true }
        }
      },
      "Member" => {
        "type" => "object",
        "properties" => {
          "id" => { "type" => "integer" },
          "email" => { "type" => "string" },
          "name" => { "type" => "string", "nullable" => true },
          "locale" => { "type" => "string" }
        }
      },
      "MemberEnrollment" => {
        "type" => "object",
        "properties" => {
          "id" => { "type" => "integer" },
          "member_id" => { "type" => "integer" },
          "hub_id" => { "type" => "integer" },
          # #405 — structure du hub à laquelle le membre adhère.
          "structure_id" => { "type" => "integer", "description" => "Legal structure the member belongs to" },
          "status" => { "type" => "string", "enum" => MemberEnrollment::STATUSES },
          "leave_reason" => { "type" => "string", "enum" => MemberEnrollment::LEAVE_REASONS, "nullable" => true },
          "address" => { "type" => "string", "description" => "Domicile of the member (register of members)" }
        }
      },
      "Hub" => {
        "type" => "object",
        "properties" => {
          "id" => { "type" => "integer" },
          "name" => { "type" => "string" },
          "slug" => { "type" => "string" },
          "default_locale" => { "type" => "string" },
          "country" => { "type" => "string", "nullable" => true },
          "currency" => { "type" => "string" },
          "stats" => { "$ref" => "#/components/schemas/HubStats" }
        }
      },
      "HubStats" => {
        "type" => "object",
        "description" => "Aggregate network stats only — never hub content (ISC-241).",
        "properties" => {
          "active_members" => { "type" => "integer" },
          "active_projects" => { "type" => "integer" },
          "recordings_last_30d" => { "type" => "integer" },
          "nova_tokens" => { "type" => "integer" },
          "storage_bytes" => { "type" => "integer" }
        }
      },
      # Phase 7 — schémas du catalogue Planto (global). Clés = noms de classe
      # (attendus par api_completeness_test).
      "Plant::Genus" => {
        "type" => "object",
        "properties" => {
          "id" => { "type" => "integer" },
          "latin_name" => { "type" => "string" },
          "common_name" => { "type" => "string" },
          "description" => { "type" => "string" },
          "wikipedia_url" => { "type" => "string" },
          "species_ids" => { "type" => "array", "items" => { "type" => "integer" } }
        }
      },
      "Plant::Species" => {
        "type" => "object",
        "properties" => {
          "id" => { "type" => "integer" },
          "genus_id" => { "type" => "integer", "nullable" => true },
          "latin_name" => { "type" => "string" },
          "common_names_fr" => { "type" => "string" },
          "plant_type" => { "type" => "string", "enum" => ::Plant::Species::PLANT_TYPES },
          "strate" => { "type" => "string", "nullable" => true },
          "edible_rating" => { "type" => "integer", "nullable" => true },
          "medicinal_rating" => { "type" => "integer", "nullable" => true },
          "hardiness" => { "type" => "string" },
          "variety_ids" => { "type" => "array", "items" => { "type" => "integer" } },
          "usage" => {
            "type" => "object", "readOnly" => true,
            "description" => "How many times the species is used: member palettes, design project palettes, nursery stock batches, specimens, and their total",
            "properties" => %w[palettes design_palettes stock_batches specimens total].index_with { { "type" => "integer" } }
          },
          "silhouette_illustration_attached" => { "type" => "boolean", "readOnly" => true },
          "silhouette_illustration_url" => { "type" => "string", "nullable" => true, "readOnly" => true }
        }
      },
      "Plant::Variety" => {
        "type" => "object",
        "properties" => {
          "id" => { "type" => "integer" },
          "species_id" => { "type" => "integer", "nullable" => true },
          "latin_name" => { "type" => "string" },
          "common_names_fr" => { "type" => "string" },
          "taste_rating" => { "type" => "integer", "nullable" => true },
          "maturity" => { "type" => "string" }
        }
      },
      # Nurserio — lot de stock et ses référentiels. Prix en CENTS.
      "Nursery::StockBatch" => {
        "type" => "object",
        "properties" => {
          "id" => { "type" => "integer" },
          "site_id" => { "type" => "integer" },
          "species_id" => { "type" => "integer" },
          "variety_id" => { "type" => "integer", "nullable" => true },
          "container_id" => { "type" => "integer", "nullable" => true },
          "quantity" => { "type" => "integer" },
          "available_quantity" => { "type" => "integer" },
          "reserved_quantity" => { "type" => "integer", "readOnly" => true, "description" => "Driven by the Nursery::Order state machine — refused on write (422)" },
          "price_cents" => { "type" => "integer", "nullable" => true },
          "growth_stage" => { "type" => "string", "enum" => ::Nursery::StockBatch::GROWTH_STAGES },
          "status" => { "type" => "string", "enum" => ::Nursery::StockBatch::STATUSES },
          "expected_availability_on" => { "type" => "string", "format" => "date", "nullable" => true },
          "availability_label" => { "type" => "string" },
          "display_name" => { "type" => "string", "readOnly" => true },
          "species_latin_name" => { "type" => "string", "readOnly" => true },
          "variety_latin_name" => { "type" => "string", "nullable" => true, "readOnly" => true },
          "container_name" => { "type" => "string", "nullable" => true, "readOnly" => true },
          "site_name" => { "type" => "string", "readOnly" => true }
        }
      },
      "Nursery::Site" => {
        "type" => "object",
        "properties" => {
          "id" => { "type" => "integer" },
          "name" => { "type" => "string" },
          "nursery_type" => { "type" => "string", "enum" => ::Nursery::Site::NURSERY_TYPES },
          "integration" => { "type" => "string", "enum" => ::Nursery::Site::INTEGRATIONS },
          "is_pickup_point" => { "type" => "boolean" },
          "city" => { "type" => "string" },
          "postal_code" => { "type" => "string" },
          "country" => { "type" => "string" }
        }
      },
      "Nursery::Container" => {
        "type" => "object",
        "properties" => {
          "id" => { "type" => "integer" },
          "name" => { "type" => "string" },
          "short_name" => { "type" => "string" },
          "volume_liters" => { "type" => "number", "nullable" => true },
          "display_name" => { "type" => "string", "readOnly" => true }
        }
      },
            # Administratio — recette. Montants en CENTS ; `vat_cents`/`total_incl_vat_cents`
            # sont dérivés du HT et du taux côté serveur — sauf saisie TVA comprise
            # (`vat_included`), où le TTC fait foi et la TVA s'en déduit.
            "Revenue" => {
        "type" => "object",
        "properties" => {
          "id" => { "type" => "integer" },
          "name" => { "type" => "string" },
          "category" => { "type" => "string" },
          "legal_rubric" => { "type" => "string", "enum" => Revenue::LEGAL_RUBRICS, "description" => "Rubric of the annual accounts (small ASBL model). Guessed from the category when omitted" },
          "status" => { "type" => "string", "enum" => Revenue::STATUSES },
          "payment_method" => { "type" => "string", "enum" => Revenue::PAYMENT_METHODS },
          "vat_rate" => { "type" => "string", "description" => "Hub-configured rate, exempt/intracom, or multi when lines exist" },
          "date" => { "type" => "string", "format" => "date", "nullable" => true },
          "received_at" => { "type" => "string", "format" => "date", "nullable" => true },
          "amount_excl_vat_cents" => { "type" => "integer" },
          "vat_cents" => { "type" => "integer" },
          "total_incl_vat_cents" => { "type" => "integer", "description" => "Writable: with vat_included true (implied when sent without amount_excl_vat_cents), it is kept to the cent and the VAT is deducted from it" },
          "vat_included" => { "type" => "boolean", "description" => "true: the amount was entered VAT included — total_incl_vat_cents is authoritative, amount_excl_vat_cents = round(total / (1 + rate)), vat_cents = total − amount_excl_vat_cents. Lines then take total_incl_vat_cents too" },
          "contribution_cents" => { "type" => "integer", "description" => "Part reversée au fonctionnement de l'ASBL" },
          "piece_year" => { "type" => "integer", "nullable" => true, "readOnly" => true },
          "piece_number" => { "type" => "integer", "nullable" => true, "readOnly" => true },
          "piece_reference" => { "type" => "string", "nullable" => true, "readOnly" => true,
                                 "description" => "Piece number (e.g. R-2026-0007): continuous per legal structure and year, given when the revenue leaves draft, never reused" },
          "contact_id" => { "type" => "integer", "nullable" => true },
          "pole_id" => { "type" => "integer", "nullable" => true },
          "project_id" => { "type" => "integer", "nullable" => true },
          "lines" => {
            "type" => "array",
            "items" => {
              "type" => "object",
              "properties" => {
                "id" => { "type" => "integer" },
                "label" => { "type" => "string" },
                "amount_excl_vat_cents" => { "type" => "integer" },
                "total_incl_vat_cents" => { "type" => "integer", "writeOnly" => true, "description" => "Line amount VAT included, when the piece has vat_included true" },
                "vat_rate" => { "type" => "string" },
                "vat_cents" => { "type" => "integer" }
              }
            }
          },
          "notes" => { "type" => "string" }
        }
      },
      # ISC-1569 — un lien utile d'un type de réunion.
      "MeetingTypeLink" => {
        "type" => "object",
        "properties" => {
          "id" => { "type" => "integer" },
          "label" => { "type" => "string" },
          "url" => { "type" => "string", "description" => "http(s)://… with a host, or an internal path starting with a single /" },
          "position" => { "type" => "integer" },
          "internal" => { "type" => "boolean", "description" => "true: opens in the same tab (internal path or our own host); false: new tab" }
        }
      },
      "MeetingType" => {
        "type" => "object",
        "properties" => {
          "id" => { "type" => "integer" },
          "name" => { "type" => "string" },
          "description" => { "type" => "string", "nullable" => true },
          "links" => {
            "type" => "array", "description" => "Useful links (\"Liens utiles\") shown on every meeting of this type, in display order — index AND show.",
            "items" => { "$ref" => "#/components/schemas/MeetingTypeLink" }
          },
          "total_actions" => { "type" => "integer", "description" => "show only — actions across all visible editions" },
          "settled_actions" => { "type" => "integer", "description" => "show only" },
          "editions" => {
            "type" => "array", "description" => "show only — newest first",
            "items" => {
              "type" => "object",
              "properties" => {
                "recording_id" => { "type" => "integer" },
                "schedule_entry_id" => { "type" => "integer" },
                "title" => { "type" => "string" },
                "starts_at" => { "type" => "string", "format" => "date-time" },
                "meeting_started_at" => { "type" => "string", "format" => "date-time", "nullable" => true },
                "meeting_ended_at" => { "type" => "string", "format" => "date-time", "nullable" => true },
                "actions_total" => { "type" => "integer" },
                "actions_settled" => { "type" => "integer" },
                "actions_outstanding" => { "type" => "integer" },
                "completion_percent" => { "type" => "integer" },
                "decisions" => { "type" => "array", "items" => { "type" => "string" } }
              }
            }
          },
          "decisions" => {
            "type" => "array", "description" => "show only — the decisions register, flattened, newest first",
            "items" => {
              "type" => "object",
              "properties" => {
                "recording_id" => { "type" => "integer" },
                "edition_title" => { "type" => "string" },
                "starts_at" => { "type" => "string", "format" => "date-time" },
                "decision" => { "type" => "string" }
              }
            }
          }
        }
      },
      "Structure" => {
        "type" => "object",
        "properties" => {
          "id" => { "type" => "integer" },
          "name" => { "type" => "string" },
          "enterprise_number" => { "type" => "string" },
          "vat_regime" => { "type" => "string", "enum" => %w[normal franchise] },
          "default" => { "type" => "boolean" },
          "position" => { "type" => "integer" },
          "address" => { "type" => "string", "nullable" => true },
          "email" => { "type" => "string", "nullable" => true },
          "phone" => { "type" => "string", "nullable" => true },
          "iban" => { "type" => "string", "nullable" => true },
          "website" => { "type" => "string", "nullable" => true },
          "terms_url" => { "type" => "string", "nullable" => true },
          "ubo_confirmed_on" => { "type" => "string", "format" => "date", "nullable" => true, "description" => "Last confirmation of the UBO register" },
          "next_invoice_number" => { "type" => "integer", "description" => "Number the next issued sales invoice takes (never below an issued one)" },
          "recommand_company_id" => { "type" => "string", "description" => "Recommand.eu company id (c_…) used to send this structure's invoices; empty = RECOMMAND_COMPANY_ID for the default structure" },
          "ubo_status" => { "type" => "string", "enum" => %w[never changed overdue ok], "readOnly" => true,
                            "description" => "changed: the board changed since the last confirmation; overdue: more than a year ago" }
        }
      },
      # Gouvernance (priorité 4) — un mandat au conseil d'administration.
      "VatDeclaration" => {
        "type" => "object",
        "properties" => {
          "id" => { "type" => "integer" },
          "structure_id" => { "type" => "integer" },
          "year" => { "type" => "integer" },
          "quarter" => { "type" => "integer" },
          "period" => { "type" => "string", "readOnly" => true, "description" => "e.g. 2026-T3" },
          "filed_on" => { "type" => "string", "format" => "date" },
          "paid_on" => { "type" => "string", "format" => "date", "nullable" => true },
          "grids" => { "type" => "object", "readOnly" => true, "description" => "The non-zero grids as filed, in cents (frozen)" },
          "balance_cents" => { "type" => "integer", "readOnly" => true, "description" => "Positive: due to the State (71); negative: due by the State (72)" },
          "restitution_requested" => { "type" => "boolean" },
          "notes" => { "type" => "string" },
          "due_on" => { "type" => "string", "format" => "date", "readOnly" => true },
          "late" => { "type" => "boolean", "readOnly" => true }
        }
      },
      # TVA (2026-10-22) — une régularisation d'un trimestre.
      "VatAdjustment" => {
        "type" => "object",
        "properties" => {
          "id" => { "type" => "integer" },
          "structure_id" => { "type" => "integer" },
          "year" => { "type" => "integer" },
          "quarter" => { "type" => "integer" },
          "period" => { "type" => "string", "readOnly" => true, "description" => "e.g. 2026-T3" },
          "grid" => { "type" => "string", "enum" => %w[61 62], "description" => "61: in favour of the State (adds to the balance due); 62: in favour of the declarant" },
          "amount_cents" => { "type" => "integer", "description" => "Always positive; the grid gives the direction" },
          "reason" => { "type" => "string" }
        }
      },
      # Priorité 6 — le budget annuel d'une structure et ses lignes.
      "Budget" => {
        "type" => "object",
        "properties" => {
          "id" => { "type" => "integer" },
          "structure_id" => { "type" => "integer" },
          "year" => { "type" => "integer" },
          "status" => { "type" => "string", "enum" => ::Budget::STATUSES, "readOnly" => true },
          "approved_by_assembly_id" => { "type" => "integer", "nullable" => true, "readOnly" => true },
          "notes" => { "type" => "string" },
          "revenues_cents" => { "type" => "integer", "readOnly" => true },
          "expenses_cents" => { "type" => "integer", "readOnly" => true },
          "result_cents" => { "type" => "integer", "readOnly" => true },
          "comparison" => { "type" => "object", "nullable" => true, "readOnly" => true,
                            "description" => "Show only: year_elapsed, totals, rows (line_id, kind, pole_id, pole, category, budget_cents, actual_cents, variance_cents, ratio, unfavorable, unbudgeted)" }
        }
      },
      "VolunteerAllowance" => {
        "type" => "object",
        "properties" => {
          "id" => { "type" => "integer" },
          "structure_id" => { "type" => "integer" },
          "user_id" => { "type" => "integer", "nullable" => true },
          "volunteer_name" => { "type" => "string", "nullable" => true },
          "volunteer_email" => { "type" => "string", "nullable" => true },
          "volunteer" => { "type" => "string", "readOnly" => true },
          "on" => { "type" => "string", "format" => "date" },
          "days" => { "type" => "integer" },
          "amount_cents" => { "type" => "integer" },
          "special_category" => { "type" => "boolean" },
          "purpose" => { "type" => "string", "nullable" => true },
          "expense_id" => { "type" => "integer", "nullable" => true, "readOnly" => true },
          "created_at" => { "type" => "string", "format" => "date-time" }
        }
      },
      "CodaImport" => {
        "type" => "object",
        "properties" => {
          "id" => { "type" => "integer" },
          "cash_account_id" => { "type" => "integer" },
          "filename" => { "type" => "string" },
          "account_iban" => { "type" => "string" },
          "old_balance_on" => { "type" => "string", "format" => "date", "nullable" => true },
          "old_balance_cents" => { "type" => "integer", "nullable" => true },
          "new_balance_on" => { "type" => "string", "format" => "date", "nullable" => true },
          "new_balance_cents" => { "type" => "integer", "nullable" => true },
          "created_count" => { "type" => "integer" },
          "adopted_count" => { "type" => "integer" },
          "skipped_count" => { "type" => "integer" },
          "ignored_count" => { "type" => "integer" },
          "undone_at" => { "type" => "string", "format" => "date-time", "nullable" => true },
          "created_at" => { "type" => "string", "format" => "date-time" },
          "imported_by" => { "type" => "string", "nullable" => true },
          "ledger_balance_cents" => { "type" => "integer", "nullable" => true, "description" => "Ledger balance of the account at new_balance_on" },
          "balance_gap_cents" => { "type" => "integer", "nullable" => true, "description" => "ledger − bank; 0 when the ledger matches the statement" },
          "transaction_ids" => { "type" => "array", "items" => { "type" => "integer" }, "nullable" => true, "description" => "show only" },
          "adopted_transaction_ids" => { "type" => "array", "items" => { "type" => "integer" }, "nullable" => true, "description" => "show only" }
        }
      },
      "AdministrativeDeadline" => {
        "type" => "object",
        "description" => "A state recorded on the administrative calendar (POST/PATCH responses)",
        "properties" => {
          "id" => { "type" => "integer" },
          "structure_id" => { "type" => "integer" },
          "key" => { "type" => "string", "enum" => ::AdministrativeCalendar::KEYS + [ ::AdministrativeDeadline::CUSTOM ] },
          "year" => { "type" => "integer", "description" => "0 = every year" },
          "period" => { "type" => "string" },
          "status" => { "type" => "string", "enum" => ::AdministrativeDeadline::STATUSES },
          "done_on" => { "type" => "string", "format" => "date", "nullable" => true },
          "done_by" => { "type" => "string", "nullable" => true },
          "title" => { "type" => "string" },
          "due_on" => { "type" => "string", "format" => "date", "nullable" => true },
          "notes" => { "type" => "string" }
        }
      },
      "Subsidy" => {
        "type" => "object",
        "properties" => {
          "id" => { "type" => "integer" },
          "structure_id" => { "type" => "integer" },
          "funder_id" => { "type" => "integer", "nullable" => true, "description" => "Contact of the funding body" },
          "funder_name" => { "type" => "string" },
          "title" => { "type" => "string" },
          "reference" => { "type" => "string" },
          "project_id" => { "type" => "integer", "nullable" => true },
          "pole_id" => { "type" => "integer", "nullable" => true },
          "status" => { "type" => "string", "enum" => ::Subsidy::STATUSES },
          "granted_cents" => { "type" => "integer" },
          "decided_on" => { "type" => "string", "format" => "date", "nullable" => true },
          "period_starts_on" => { "type" => "string", "format" => "date", "nullable" => true },
          "period_ends_on" => { "type" => "string", "format" => "date", "nullable" => true },
          "report_due_on" => { "type" => "string", "format" => "date", "nullable" => true },
          "reported_on" => { "type" => "string", "format" => "date", "nullable" => true },
          "notes" => { "type" => "string" },
          "received_cents" => { "type" => "integer", "readOnly" => true },
          "announced_cents" => { "type" => "integer", "readOnly" => true },
          "to_receive_cents" => { "type" => "integer", "readOnly" => true },
          "justified_cents" => { "type" => "integer", "readOnly" => true },
          "to_justify_cents" => { "type" => "integer", "readOnly" => true },
          "report_state" => { "type" => "string", "nullable" => true, "enum" => %w[done late soon later], "readOnly" => true },
          "revenue_ids" => { "type" => "array", "items" => { "type" => "integer" }, "readOnly" => true },
          "expense_ids" => { "type" => "array", "items" => { "type" => "integer" }, "readOnly" => true }
        }
      },
      "BudgetLine" => {
        "type" => "object",
        "properties" => {
          "id" => { "type" => "integer" },
          "budget_id" => { "type" => "integer" },
          "kind" => { "type" => "string", "enum" => ::BudgetLine::KINDS },
          "pole_id" => { "type" => "integer", "nullable" => true },
          "category" => { "type" => "string", "nullable" => true },
          "amount_cents" => { "type" => "integer" },
          "position" => { "type" => "integer" },
          "notes" => { "type" => "string" }
        }
      },
      "BoardMandate" => {
        "type" => "object",
        "properties" => {
          "id" => { "type" => "integer" },
          "structure_id" => { "type" => "integer" },
          "member_id" => { "type" => "integer", "nullable" => true },
          "full_name" => { "type" => "string" },
          "role" => { "type" => "string", "enum" => ::BoardMandate::ROLES },
          "starts_on" => { "type" => "string", "format" => "date" },
          "ends_on" => { "type" => "string", "format" => "date", "nullable" => true },
          "appointed_by_assembly_id" => { "type" => "integer", "nullable" => true },
          "published_on" => { "type" => "string", "format" => "date", "nullable" => true },
          "ended_on" => { "type" => "string", "format" => "date", "nullable" => true },
          "notes" => { "type" => "string" },
          "current" => { "type" => "boolean", "readOnly" => true },
          "alerts" => { "type" => "array", "items" => { "type" => "string", "enum" => %w[to_publish expired expiring] }, "readOnly" => true }
        }
      },
      "Transaction" => {
        "type" => "object",
        "properties" => {
          "id" => { "type" => "integer" },
          "date" => { "type" => "string", "format" => "date" },
          "amount_cents" => { "type" => "integer", "description" => "Signed; negative = outgoing" },
          "currency" => { "type" => "string" },
          "counterpart" => { "type" => "string" },
          "memo" => { "type" => "string", "description" => "Full bank communication (CODA)" },
          "status" => { "type" => "string", "enum" => %w[unmatched matched ignored] },
          "source" => { "type" => "string" },
          "cash_account_id" => { "type" => "integer" },
          "cash_account_name" => { "type" => "string", "nullable" => true },
          "reconciled_document_type" => { "type" => "string", "nullable" => true },
          "reconciled_document_id" => { "type" => "integer", "nullable" => true },
          "coda_import_id" => { "type" => "integer", "nullable" => true, "description" => "The CODA import that created this movement" },
          "bank_ref" => { "type" => "string", "nullable" => true, "description" => "Bank fingerprint of the movement (unique per account), set by the CODA import" }
        }
      },
      "Expense" => {
        "type" => "object",
        "properties" => {
          "id" => { "type" => "integer" },
          "name" => { "type" => "string" },
          "supplier" => { "type" => "string" },
          "supplier_contact_id" => { "type" => "integer", "nullable" => true },
          "expense_type" => { "type" => "string", "enum" => ::Expense::EXPENSE_TYPES },
          "status" => { "type" => "string", "enum" => ::Expense::STATUSES },
          "payment_type" => { "type" => "string", "enum" => ::Expense::PAYMENT_TYPES },
          "billing_zone" => { "type" => "string", "enum" => ::Expense::BILLING_ZONES },
          "vat_rate" => { "type" => "string", "description" => "Rate configured on the hub, or exempt/intracom (ISC-222), or non_deductible (VAT paid but not recoverable, e.g. till receipt without invoice: amount_excl_vat = total, nothing in grid 59)" },
          "eu_vat_rate" => { "type" => "string", "description" => "Belgian rate to self-assess (reverse charge). Piece from outside Belgium: \"\" = not yet checked (listed in the VAT checks), \"0\" = nothing to self-assess. Belgian piece (billing_zone belgium): building works invoiced without VAT under the contractor regime (« autoliquidation », grids 87/56/59) — requires vat_rate 0 or exempt; \"\" = no reverse charge" },
          "eu_vat_cents" => { "type" => "integer", "readOnly" => true },
          "supply_nature" => { "type" => "string", "enum" => ::Expense::SUPPLY_NATURES,
                               "description" => "Goods or services: a reverse-charged purchase from another EU state goes to grid 86 (goods) or 88 (services); outside the EU, always grid 87" },
          "invoice_date" => { "type" => "string", "format" => "date", "nullable" => true },
          "payment_date" => { "type" => "string", "format" => "date", "nullable" => true },
          "amount_excl_vat_cents" => { "type" => "integer" },
          "vat_cents" => { "type" => "integer", "readOnly" => true },
          "total_incl_vat_cents" => { "type" => "integer", "description" => "Writable: with vat_included true (implied when sent without amount_excl_vat_cents), it is kept to the cent and the VAT is deducted from it" },
          "vat_included" => { "type" => "boolean", "description" => "true: the amount was entered VAT included — total_incl_vat_cents is authoritative, amount_excl_vat_cents = round(total / (1 + rate)), vat_cents = total − amount_excl_vat_cents. Lines then take total_incl_vat_cents too" },
          "pole_id" => { "type" => "integer", "nullable" => true },
          "project_id" => { "type" => "integer", "nullable" => true },
          "external_ref" => { "type" => "string", "description" => "Idempotency marker for automated imports (e.g. billit:{OrderID})" },
          "notes" => { "type" => "string" },
          "piece_year" => { "type" => "integer", "nullable" => true, "readOnly" => true },
          "piece_number" => { "type" => "integer", "nullable" => true, "readOnly" => true },
          "piece_reference" => { "type" => "string", "nullable" => true, "readOnly" => true,
                                 "description" => "Piece number (e.g. D-2026-0042): continuous per legal structure and year, given when the piece enters the books (not while planned), never reused" },
          "document_attached" => { "type" => "boolean", "readOnly" => true },
          "document_filename" => { "type" => "string", "nullable" => true, "readOnly" => true }
        }
      },
      # Audit comptable 2026-10-20 — une ligne du journal des pièces (ajout seul,
      # chaînée par empreintes SHA-256 au sein du hub).
      "FinanceAuditEvent" => {
        "type" => "object",
        "properties" => {
          "id" => { "type" => "integer" },
          "sequence" => { "type" => "integer", "description" => "Position in the hub's journal, without gaps" },
          "auditable_type" => { "type" => "string", "enum" => %w[Expense Revenue Transaction MileageClaim FiscalYear VatDeclaration VatAdjustment] },
          "auditable_id" => { "type" => "integer" },
          "piece_reference" => { "type" => "string", "nullable" => true, "description" => "Piece number at the time of the gesture" },
          "structure_id" => { "type" => "integer", "nullable" => true },
          "action" => { "type" => "string", "enum" => ::FinanceAuditEvent::ACTIONS },
          "changeset" => { "type" => "object", "description" => "field => [before, after]" },
          "snapshot" => { "type" => "object", "nullable" => true, "description" => "The whole piece when deleted (lines, kept receipts)" },
          "reason" => { "type" => "string", "nullable" => true },
          "user_id" => { "type" => "integer", "nullable" => true },
          "actor_name" => { "type" => "string", "nullable" => true },
          "source" => { "type" => "string", "enum" => ::FinanceAuditEvent::SOURCES },
          "prev_hash" => { "type" => "string" },
          "entry_hash" => { "type" => "string" },
          "created_at" => { "type" => "string", "format" => "date-time" }
        }
      },
      # 2026-10-27 — une facture de vente émise dans Administratif.
      "SalesInvoice" => {
        "type" => "object",
        "properties" => {
          "id" => { "type" => "integer" },
          "kind" => { "type" => "string", "enum" => ::SalesInvoice::KINDS },
          "status" => { "type" => "string", "enum" => ::SalesInvoice::STATUSES },
          "number" => { "type" => "integer", "nullable" => true, "description" => "Legal number, taken at issue (continuous per structure)" },
          "label" => { "type" => "string" },
          "title" => { "type" => "string" },
          "structure_id" => { "type" => "integer" },
          "contact_id" => { "type" => "integer", "nullable" => true },
          "pole_id" => { "type" => "integer", "nullable" => true },
          "revenue_id" => { "type" => "integer", "nullable" => true, "description" => "The revenue it justifies (created at issue, or given; negative for a credit note)" },
          "credited_invoice_id" => { "type" => "integer", "nullable" => true, "description" => "Credit note only: the issued invoice it cancels (create it with POST …/sales_invoices/{id}/credit_note)" },
          "issue_date" => { "type" => "string", "format" => "date", "nullable" => true },
          "due_date" => { "type" => "string", "format" => "date", "nullable" => true },
          "issued_at" => { "type" => "string", "format" => "date-time", "nullable" => true },
          "buyer" => { "type" => "object", "description" => "{name, vat_number, street, postal_code, city, country, email} — live from the contact while draft, frozen once issued" },
          "buyer_reference" => { "type" => "string" },
          "note" => { "type" => "string" },
          "prices_include_vat" => { "type" => "boolean", "description" => "Writable. true: line unit prices are VAT included — the VAT-included total per rate is kept to the cent, its base = round(total / (1 + rate)), VAT = total − base, and each line's amount_excl_vat_cents is its share of that base" },
          "lines" => { "type" => "array", "items" => { "type" => "object" }, "description" => "{id, description, quantity, unit_price_cents (excl. or incl. VAT per prices_include_vat), vat_rate, amount_excl_vat_cents}" },
          "vat_breakdown" => { "type" => "array", "items" => { "type" => "object" }, "description" => "{rate, base_cents, vat_cents} per VAT rate" },
          "amount_excl_vat_cents" => { "type" => "integer" },
          "vat_cents" => { "type" => "integer" },
          "total_incl_vat_cents" => { "type" => "integer" },
          "structured_communication" => { "type" => "string", "nullable" => true, "description" => "Belgian structured payment reference" },
          "issue_blockers" => { "type" => "array", "items" => { "type" => "string" }, "description" => "Draft only — what still prevents issuing" },
          "pdf_url" => { "type" => "string", "nullable" => true },
          "sent_at" => { "type" => "string", "format" => "date-time", "nullable" => true, "description" => "When it was sent to the client through Recommand.eu" },
          "delivery_channel" => { "type" => "string", "enum" => %w[peppol email manual], "nullable" => true, "description" => "manual = sent outside My Semisto (mark_sent)" },
          "delivery_address" => { "type" => "string", "nullable" => true, "description" => "Peppol address (0208:…) or email it was sent to" },
          "delivery_status" => { "type" => "string", "enum" => ::SalesInvoice::DELIVERY_STATUSES, "nullable" => true, "description" => "As reported by Recommand (refreshed hourly)" },
          "deliveries" => { "type" => "array", "items" => { "type" => "object" }, "description" => "Recommand deliveries {channel, address, status, failure}" },
          "delivery_error" => { "type" => "string", "nullable" => true, "description" => "Last send error (validation messages from Recommand)" },
          "send_blockers" => { "type" => "array", "items" => { "type" => "string" }, "description" => "What still prevents sending" },
          "created_at" => { "type" => "string", "format" => "date-time" },
          "updated_at" => { "type" => "string", "format" => "date-time" }
        }
      },
      # 2026-10-20 — une facture de vente Billit à traiter.
      "BillitInvoice" => {
        "type" => "object",
        "properties" => {
          "id" => { "type" => "integer" },
          "billit_order_id" => { "type" => "string" },
          "order_number" => { "type" => "string", "nullable" => true },
          "kind" => { "type" => "string", "enum" => ::BillitInvoice::KINDS },
          "name" => { "type" => "string", "description" => "Label of the revenue it would become" },
          "title" => { "type" => "string", "nullable" => true },
          "counterparty" => { "type" => "string", "nullable" => true },
          "order_date" => { "type" => "string", "format" => "date", "nullable" => true },
          "paid" => { "type" => "boolean" },
          "paid_date" => { "type" => "string", "format" => "date", "nullable" => true },
          "amount_excl_vat_cents" => { "type" => "integer", "description" => "Negative for a credit note" },
          "vat_cents" => { "type" => "integer" },
          "total_incl_vat_cents" => { "type" => "integer" },
          "vat_rate" => { "type" => "string", "nullable" => true },
          "status" => { "type" => "string", "enum" => ::BillitInvoice::STATUSES },
          "revenue_id" => { "type" => "integer", "nullable" => true, "description" => "The revenue created or attached" },
          "processed_by_id" => { "type" => "integer", "nullable" => true },
          "processed_at" => { "type" => "string", "format" => "date-time", "nullable" => true },
          "document_url" => { "type" => "string", "nullable" => true, "description" => "The invoice PDF" },
          "candidates" => { "type" => "array", "description" => "show only, pending — revenues proposed for attach {id, name, date, total_incl_vat_cents, status, piece_reference}", "items" => { "type" => "object" } },
          "created_at" => { "type" => "string", "format" => "date-time" }
        }
      },
      # Audit comptable 2026-10-20 (priorité 2) — un exercice d'une structure.
      "FiscalYear" => {
        "type" => "object",
        "properties" => {
          "id" => { "type" => "integer" },
          "structure_id" => { "type" => "integer" },
          "label" => { "type" => "string", "description" => "\"2025\" for a calendar year, otherwise both dates" },
          "starts_on" => { "type" => "string", "format" => "date" },
          "ends_on" => { "type" => "string", "format" => "date" },
          "status" => { "type" => "string", "enum" => ::FiscalYear::STATUSES },
          "over" => { "type" => "boolean", "description" => "The last day has passed" },
          "closed_at" => { "type" => "string", "format" => "date-time", "nullable" => true },
          "closed_by_id" => { "type" => "integer", "nullable" => true },
          "revenues_cents" => { "type" => "integer", "description" => "Numbered revenues dated in the year (excl. VAT, or incl. VAT for a franchise structure); frozen once closed" },
          "expenses_cents" => { "type" => "integer" },
          "result_cents" => { "type" => "integer" },
          "summary" => { "type" => "object", "description" => "show only — totals, by category, treasury per account (opening/in/out/closing), debts and receivables at year end, record span; the frozen snapshot once closed (with journal_seal)" },
          "checks" => { "type" => "array", "description" => "show only, open years — pre-closing checks {key, level: blocking|warning, count, items[{type, id}]}", "items" => { "type" => "object" } },
          "closable" => { "type" => "boolean" },
          "legal" => { "type" => "object", "description" => "show only — annual accounts at the small ASBL model: revenues {cotisations, dons_legs, subsides, autres} and expenses " \
                                                             "{marchandises, services_biens_divers, remunerations, other_expenses} in cents, patrimoine {avoirs, debts}, regles_evaluation, droits_engagements, informations; frozen once closed" },
          "approval_stage" => { "type" => "string", "enum" => %w[running to_close to_approve to_file filed], "readOnly" => true,
                                "description" => "Legal life after the year: close it, have the general assembly approve the accounts (within 6 months of the end), file them at the court registry (within 30 days)" },
          "approval_late" => { "type" => "boolean", "readOnly" => true },
          "approval_due_on" => { "type" => "string", "format" => "date", "readOnly" => true },
          "approved_by_assembly_id" => { "type" => "integer", "nullable" => true },
          "discharge_granted" => { "type" => "boolean", "description" => "Discharge granted to the directors by that assembly" },
          "filed_on" => { "type" => "string", "format" => "date", "nullable" => true, "description" => "Accounts filed at the court registry" },
          "annex" => { "type" => "object", "description" => "show only — what was entered for the annex (texts and manual patrimoine items in cents); writable via PATCH while open" }
        }
      },
      # #372 — note de frais kilométriques. Le montant est dérivé (km × tarif
      # copié du hub) ; décision et paiement passent par leurs routes dédiées.
      "MileageClaim" => {
        "type" => "object",
        "properties" => {
          "id" => { "type" => "integer" },
          "reference" => { "type" => "string", "description" => "Human identifier KM-n, unique per hub", "readOnly" => true },
          "sequence_number" => { "type" => "integer", "readOnly" => true },
          # #405 — structure juridique porteuse de la note (défaut : structure par
          # défaut du hub). La dépense de remboursement en hérite.
          "structure_id" => { "type" => "integer", "description" => "Legal structure carrying the claim" },
          "user_id" => { "type" => "integer", "nullable" => true, "description" => "The requester (null for a historical requester without an account)" },
          "requester" => { "type" => "string", "readOnly" => true },
          "external_requester_name" => { "type" => "string", "nullable" => true, "description" => "Requester without an account in the hub (historical Notion claims)" },
          "external_requester_email" => { "type" => "string", "nullable" => true },
          "kilometers" => { "type" => "number", "description" => "One decimal at most" },
          "rate_cents" => { "type" => "integer", "description" => "Hub rate copied at submission time" },
          "amount_cents" => { "type" => "integer", "description" => "kilometers × rate_cents", "readOnly" => true },
          "period" => { "type" => "string", "description" => "Free text, e.g. 01-03/2026" },
          "journey" => { "type" => "string", "nullable" => true },
          "status" => { "type" => "string", "enum" => ::MileageClaim::STATUSES },
          "decision_reason" => { "type" => "string", "nullable" => true },
          "decided_by_id" => { "type" => "integer", "nullable" => true },
          "decided_at" => { "type" => "string", "format" => "date-time", "nullable" => true },
          "paid_on" => { "type" => "string", "format" => "date", "nullable" => true },
          "expense_id" => { "type" => "integer", "nullable" => true, "description" => "Reimbursement expense generated when marked paid" }
        }
      }
    }
  end
end
