class OpenapiGenerator
  module Paths
    # Parité interface ↔ API — domaine « reunions ». Les gestes de l'écran des
    # événements/réunions qui n'avaient pas d'équivalent par jeton (routes :
    # `config/routes/api_reunions.rb`), plus trois chemins déjà montés que le
    # littéral central ne décrivait pas (point courant, transcript, voix).
    module Reunions
      ID = { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } }.freeze
      RECORDING_ID = { "name" => "recording_id", "in" => "path", "required" => true,
                       "schema" => { "type" => "integer" } }.freeze
      MEETING_ACTION_ID = { "name" => "meeting_action_id", "in" => "path", "required" => true,
                            "schema" => { "type" => "integer" } }.freeze
      AGENDA_ITEM_ID = { "name" => "agenda_item_id", "in" => "path", "required" => true,
                         "schema" => { "type" => "integer" } }.freeze
      RECURRING_SCOPE = { "name" => "recurring_scope", "in" => "query", "required" => false,
                          "schema" => { "type" => "string", "enum" => %w[this following all], "default" => "this" } }.freeze

      def self.paths
        {
          # ── Le composer riche d'un événement ──────────────────────────────────
          "/recordings/{recording_id}/schedule_entries" => {
            "post" => {
              "summary" => "Compose an event under a calendar (recording_id = the Schedule recording) with the full " \
                           "composer of the screen: body `schedule_entry` { title, starts_at, ends_at (ISO 8601), all_day, " \
                           "location, notes, minutes, meeting_mode (default true), meeting_type_id (an existing type of the hub), " \
                           "public_registrations (opens/closes EventRegistrationForm#enabled; creates the form when checked), " \
                           "recurrence (none|daily|weekly|monthly|yearly…), recurrence_until, " \
                           "interval, monthday, weekdays[], participant_ids[], organizer_ids[], facilitator_ids[] (contact ids), " \
                           "meeting_point, day_program, accommodation_info, meals_info, packing_list }. Participants and organizers " \
                           "are filtered to humans of the hub; new organizers are notified and subscribed; a series " \
                           "materializes its occurrences in a job. 201 with the recording.",
              "parameters" => [ RECORDING_ID ]
            }
          },
          "/recordings/{id}/schedule_entry" => {
            "patch" => {
              "summary" => "Edit an event like the screen's form, honouring the RECURRING SCOPE (recurring_scope = " \
                           "this | following | all; 'this' detaches an occurrence from its series). Body " \
                           "`schedule_entry` { same keys as creation } — PARTIAL: only the keys present change, absent " \
                           "ones keep their current value (for following/all, the series' value). " \
                           "target_project_id (root) moves the event — a whole series for following/all — to another " \
                           "writable project (404 otherwise). Participants are notified. Errors: 403 organizers_only " \
                           "(meeting_mode toggled by a non-organizer), 422 meeting_running, 422 not_a_meeting, " \
                           "422 meeting_state (cancelled event).",
              "parameters" => [ ID, RECURRING_SCOPE ]
            },
            "put" => {
              "summary" => "Same as PATCH.",
              "parameters" => [ ID, RECURRING_SCOPE ]
            },
            "delete" => {
              "summary" => "Trash an event honouring the recurring scope: this (the occurrence), following (cuts the " \
                           "series the day before and trashes later occurrences), all (the series and every " \
                           "occurrence). Past occurrences are kept for 'following'. 204.",
              "parameters" => [ ID, RECURRING_SCOPE ]
            }
          },

          # ── La correction du lot d'heures (ISC-1449) ─────────────────────────
          "/recordings/{recording_id}/timesheets" => {
            "patch" => {
              "summary" => "CORRECT the meeting's group hours (same body and guards as POST): people already logged are " \
                           "updated (hours, note, kilometers, nature), new people are added, people left out of `people` " \
                           "have their line trashed (reversible). A participant without group rights corrects their own line only, " \
                           "never touching anyone else's. 200 { updated, created, trashed } as counts. " \
                           "403 not_organizer; 422 time_tracking_disabled / meeting_state / invalid.",
              "parameters" => [ RECORDING_ID ]
            },
            "put" => { "summary" => "Same as PATCH.", "parameters" => [ RECORDING_ID ] }
          },

          # ── Le point courant (T3) ─────────────────────────────────────────────
          "/recordings/{recording_id}/current_agenda_item" => {
            "patch" => {
              "summary" => "Set the current agenda item (agenda_item_id) of a running meeting. ORGANIZERS only " \
                           "(403 organizers_only); 409 meeting_wrong_state outside a running meeting; 422 not_a_meeting.",
              "parameters" => [ RECORDING_ID ]
            },
            "put" => { "summary" => "Same as PATCH.", "parameters" => [ RECORDING_ID ] },
            "delete" => {
              "summary" => "Release the current agenda item. ORGANIZERS only.",
              "parameters" => [ RECORDING_ID ]
            }
          },
          "/recordings/{recording_id}/current_agenda_item/finish" => {
            "post" => {
              "summary" => "'Finish this item': the current item is marked covered and the cursor moves to the next " \
                           "UNCOVERED item of the agenda (released at the end; a pause just advances). ORGANIZERS only " \
                           "(403 organizers_only); 409 meeting_wrong_state when no item is current or the meeting is " \
                           "not running; 422 not_a_meeting.",
              "parameters" => [ RECORDING_ID ]
            }
          },

          # ── Le relevé d'actions : la modale de détail, la liste neuve ─────────
          "/recordings/{recording_id}/meeting_actions/{id}/description" => {
            "patch" => {
              "summary" => "Write the description (HTML, `description`) of the action's Todo — stored in the Todo's " \
                           "notes under the origin paragraph (the link back to the meeting), which is always kept. " \
                           "422 no_todo when the action has no Todo.",
              "parameters" => [ RECORDING_ID, ID ]
            }
          },
          "/recordings/{recording_id}/meeting_actions/{id}/subtasks" => {
            "post" => {
              "summary" => "Add a subtask (`title`) to the action's Todo — a child Todo composed by the spine. " \
                           "201 with the subtask; 422 title_missing; 422 no_todo.",
              "parameters" => [ RECORDING_ID, ID ]
            }
          },
          "/recordings/{recording_id}/meeting_actions/{id}/subtasks/{subtask_id}" => {
            "patch" => {
              "summary" => "Toggle a subtask of the action's Todo (complete ⇄ reopen, through Todo#complete!/reopen!). " \
                           "subtask_id = the subtask's recording id; 404 when it is not a child of THIS Todo; 422 no_todo.",
              "parameters" => [ RECORDING_ID, ID,
                                { "name" => "subtask_id", "in" => "path", "required" => true,
                                  "schema" => { "type" => "integer" } } ]
            }
          },
          "/recordings/{recording_id}/meeting_actions/{id}/new_todolist" => {
            "post" => {
              "summary" => "Create a NEW to-do list (`name`) in a project (`project_id`) and file the action's Todo in " \
                           "it, in one transaction (assignee_id?, due_on? when the Todo is not born yet). The project " \
                           "MUST be writable by the bearer (403 project_off_limits) and have the To-dos tool " \
                           "(422 no_todolist); 422 name_missing. 201 with todo_recording_id and todolist_recording_id.",
              "parameters" => [ RECORDING_ID, ID ]
            }
          },

          # ── Les décisions de la réunion (Michael, 2026-12-17) ─────────────────
          "/recordings/{recording_id}/meeting_decisions" => {
            "get" => { "summary" => "Decisions recorded during a meeting (ScheduleEntry recording), ordered by position. " \
                                    "They belong to the EVENT, not to an agenda point.",
                       "parameters" => [ RECORDING_ID ] },
            "post" => { "summary" => "Record a decision: `subject` (required, ≤200), `outcome` (what was decided, ≤2000). " \
                                     "Anyone who can write to the event's project (403 read_only_project otherwise); " \
                                     "422 invalid when the subject is missing. Decisions feed Nova's minutes and the " \
                                     "meeting type's decisions register. 201 with the decision.",
                        "parameters" => [ RECORDING_ID ] }
          },
          # ── Les slides d'un point (Michael, 2026-12-17) ────────────────────────
          "/recordings/{recording_id}/agenda_items/{agenda_item_id}/slides" => {
            "get" => { "summary" => "The slides attached to an agenda point (`slides`: kind pdf|images, label, count, files with " \
                                    "inline URLs, current_index shared by the whole meeting, moved_by, projector), or null.",
                       "parameters" => [ RECORDING_ID, AGENDA_ITEM_ID ] },
            "put" => { "summary" => "Attach or replace the slides of a point: `signed_ids` (from POST /direct_uploads; one PDF, " \
                                    "or up to 80 PNG/JPEG/WebP/GIF images in order) and `page_count` (pages of the PDF). " \
                                    "Anyone who can write to the event's project (403 read_only_project). 422 invalid on a " \
                                    "break or a wrong file type.",
                       "parameters" => [ RECORDING_ID, AGENDA_ITEM_ID ] },
            "delete" => { "summary" => "Remove the slides of a point. 204.", "parameters" => [ RECORDING_ID, AGENDA_ITEM_ID ] }
          },
          "/recordings/{recording_id}/agenda_items/{agenda_item_id}/slides/position" => {
            "patch" => { "summary" => "Move the SHARED current slide (`index`, from 0, clamped). Every open meeting page and the " \
                                      "projected screen follow. Same access as attaching.",
                         "parameters" => [ RECORDING_ID, AGENDA_ITEM_ID ] }
          },
          "/recordings/{recording_id}/agenda_items/{agenda_item_id}/slides/projection" => {
            "put" => { "summary" => "Say that I project these slides (shown as « X projette » to everyone).",
                       "parameters" => [ RECORDING_ID, AGENDA_ITEM_ID ] },
            "delete" => { "summary" => "Stop projecting.", "parameters" => [ RECORDING_ID, AGENDA_ITEM_ID ] }
          },
          "/recordings/{recording_id}/meeting_decisions/{id}" => {
            "patch" => { "summary" => "Edit a decision (`subject`, `outcome`, `owner_id`, `pole_id`, `superseded_by_id`: the decision " \
                                      "that replaced it, in any meeting you see). `dismissed: true` takes a line that is no " \
                                      "decision out of the register. POST accepts the same, plus `minutes_line`: the line of the " \
                                      "minutes it is recorded from. Same access as recording one.",
                         "parameters" => [ RECORDING_ID, ID ] },
            "delete" => { "summary" => "Delete a decision. Same access as recording one. 204.",
                          "parameters" => [ RECORDING_ID, ID ] }
          },

          # ── « La dernière fois » ──────────────────────────────────────────────
          "/recordings/{recording_id}/last_time/carry_all" => {
            "post" => {
              "summary" => "Carry EVERY still-outstanding, not-yet-carried action of all earlier visible editions " \
                           "into this one. Idempotent (a replay carries nothing more). 404 when there is no " \
                           "previous edition. 201 with the carried actions.",
              "parameters" => [ RECORDING_ID ]
            }
          },

          "/recordings/{recording_id}/last_time/settle/{meeting_action_id}" => {
            "post" => { "summary" => "Mark a task of an earlier edition as done (completes its todo). 403 not_previous_edition, " \
                                     "409 already_settled.", "parameters" => [ RECORDING_ID, MEETING_ACTION_ID ] },
            "delete" => { "summary" => "Undo: the task is open again.", "parameters" => [ RECORDING_ID, MEETING_ACTION_ID ] }
          },
          "/recordings/{recording_id}/last_time/abandon/{meeting_action_id}" => {
            "post" => { "summary" => "Drop a task of an earlier edition: nobody will do it. Its todo goes to the trash. " \
                                     "403 not_previous_edition, 409 already_settled.",
                        "parameters" => [ RECORDING_ID, MEETING_ACTION_ID ] },
            "delete" => { "summary" => "Undo: the task is open again, its todo restored.",
                          "parameters" => [ RECORDING_ID, MEETING_ACTION_ID ] }
          },

          # ── Le registre des décisions ─────────────────────────────────────────
          "/decisions" => {
            "get" => {
              "summary" => "The collective's register of decisions, across every meeting the bearer sees, newest first: " \
                           "recorded ones (id) and the lines only written in the minutes (id null, text in minutes_line), " \
                           "each once. With pole, owner, meeting, meeting type, superseded_by. Edit through " \
                           "/recordings/{recording_id}/meeting_decisions.",
              "parameters" => [ { "name" => "q", "in" => "query", "required" => false, "schema" => { "type" => "string" } } ]
            }
          },

          # ── Le compte rendu écrit à la main ───────────────────────────────────
          # Ce chemin EXISTE au littéral central (`post`) et la fusion des
          # modules est un `merge` plat : l'entrée entière est donc redonnée
          # ici, `post` compris, sinon il disparaîtrait du spec.
          "/recordings/{recording_id}/minutes" => {
            "post" => { "summary" => "Ask Nova to write the meeting minutes (async job; 202 queued). Organizers, " \
                                     "designated participants and hub admins (403 organizers_only otherwise); the meeting must be ended (409 meeting_wrong_state); a " \
                                     "hand-written or hand-edited minutes is protected (409 minutes_by_hand) unless " \
                                     "force=true." },
            "patch" => {
              "summary" => "Write the minutes BY HAND (`minutes`, HTML; empty string clears them). Open to anyone " \
                           "who sees the event. Forgets Nova's recap summary (it described the old text). " \
                           "400 param_missing without the key; 422 not_a_meeting.",
              "parameters" => [ RECORDING_ID ]
            },
            "put" => { "summary" => "Same as PATCH.", "parameters" => [ RECORDING_ID ] }
          },

          # ── La page riche ─────────────────────────────────────────────────────
          "/recordings/{recording_id}/page" => {
            "post" => {
              "summary" => "Create the event's rich PAGE — a Document child of the event's recording (title?, body? " \
                           "HTML; default title 'Page — <event title>'). One page per event: if it exists it is " \
                           "returned (200) instead of doubled; 201 on creation. Then read/edit it via /recordings/{id}.",
              "parameters" => [ RECORDING_ID ]
            }
          },

          # ── Le résumé de Nova ─────────────────────────────────────────────────
          "/recordings/{recording_id}/recap_summary" => {
            "post" => {
              "summary" => "Ask Nova to REGENERATE the recap summary the next edition's 'last time' will tell " \
                           "(async job; 202 queued). ORGANIZERS only (403 organizers_only); 409 no_minutes.",
              "parameters" => [ RECORDING_ID ]
            },
            "patch" => {
              "summary" => "Write the minutes' summary (~150 words, plain text, paragraphs separated by a blank line; " \
                           "shown in the Agenda panel, at the top of the event page and on the meeting type page). " \
                           "Body `summary` (empty = clear it). Without `source`, a person's correction: it is signed " \
                           "and never overwritten by Nova or the daily routine. With `source: \"routine\"`, the daily " \
                           "routine's write: 409 summary_by_hand when a person corrected it, 422 summary_missing. " \
                           "403 read_only_project; 409 no_minutes; 422 summary_too_long (over 1500 characters).",
              "parameters" => [ RECORDING_ID ]
            }
          },
          "/recap_summaries" => {
            "get" => {
              "summary" => "The minutes AWAITING their summary, for the daily routine: written or changed since " \
                           "`since` (ISO date or time, default yesterday 00:00 Brussels) and before `before` (optional), " \
                           "with no summary or a summary older than the minutes, never one a person corrected. Each " \
                           "row: recording_id, title, starts_at, project, meeting_type, minutes_updated_at, " \
                           "minutes_text (plain text to summarise), current_summary, url. Bounded to what the token " \
                           "holder can see. 400 invalid_date.",
              "parameters" => [
                { "name" => "since", "in" => "query", "required" => false, "schema" => { "type" => "string" } },
                { "name" => "before", "in" => "query", "required" => false, "schema" => { "type" => "string" } }
              ]
            }
          },

          # ── Le transcript (T7) ────────────────────────────────────────────────
          "/recordings/{recording_id}/transcript" => {
            "get" => {
              "summary" => "The meeting's transcript: status, source, speakers (voices and who they are), lines. " \
                           "404 transcript_not_found; 422 not_a_meeting.",
              "parameters" => [ RECORDING_ID ]
            },
            "post" => {
              "summary" => "Upload an already-made transcript as JSON lines [{speaker, text}] (`lines`). " \
                           "422 invalid_transcript; 409 transcript_processing. Audio goes through `transcript/audio`.",
              "parameters" => [ RECORDING_ID ]
            }
          },
          "/recordings/{recording_id}/transcript/voices" => {
            "patch" => {
              "summary" => "Attribute voices: `voices` { <speaker_id> => 'user:12' | 'contact:7' | null }. " \
                           "404 speaker_not_found; 422 not_a_participant.",
              "parameters" => [ RECORDING_ID ]
            }
          },
          "/recordings/{recording_id}/transcript/contact" => {
            "post" => {
              "summary" => "Attribute a voice (`speaker_id`) to an OUTSIDE person created on the fly (`full_name`, " \
                           "`email?`) — the contact is found or created in the transcript's hub. 404 " \
                           "transcript_not_found / speaker_not_found; 422 name_missing; 422 not_a_participant.",
              "parameters" => [ RECORDING_ID ]
            }
          },
          "/recordings/{recording_id}/transcript/attribution" => {
            "get" => {
              "summary" => "What the 'attribute voices' screen reads in one call: the transcript, the people who can " \
                           "receive a voice (`people`: hub humans carrying the event, `attended` first-class), the " \
                           "outside people already met (`contacts`) and several telling excerpts per voice (`excerpts`). " \
                           "404 transcript_not_found; 422 not_a_meeting.",
              "parameters" => [ RECORDING_ID ]
            }
          },
          "/recordings/{recording_id}/transcript/audio" => {
            "get" => {
              "summary" => "The recording, for listening line by line: redirects to a short-lived service URL. " \
                           "404 transcript_not_found / no_audio.",
              "parameters" => [ RECORDING_ID ]
            },
            "post" => {
              "summary" => "Upload the recording (multipart, field `audio`); the server transcribes it (job). 201. " \
                           "422 audio_missing; 409 transcript_processing.",
              "parameters" => [ RECORDING_ID ]
            }
          },
          "/recordings/{recording_id}/transcript/download" => {
            "get" => {
              "summary" => "The transcript as a JSON file [{speaker, speaker_name, text}] with the attributed names. " \
                           "404 transcript_not_found.",
              "parameters" => [ RECORDING_ID ]
            }
          },
          "/recordings/{recording_id}/transcript/retry" => {
            "post" => {
              "summary" => "Relaunch the server transcription of the recorded audio (status back to pending, job " \
                           "queued; 202). 422 no_audio when the transcript was uploaded without a recording; " \
                           "404 transcript_not_found.",
              "parameters" => [ RECORDING_ID ]
            }
          }
        }
      end
    end
  end
end
