class OpenapiGenerator
  module Paths
    # Parité interface ↔ API — domaine « projets » : les gestes d'un projet, ses
    # personnes et son dock, l'amont et le suivi d'un design, l'éditeur
    # Conception, les discussions (pings, salons, bots), le composer du
    # calendrier, les pointages et Contacto. Une entrée par route de
    # `config/routes/api_projets.rb`. Aucune clé ne recouvre une clé du tronc
    # (`OpenapiGenerator#core_paths`) : le `merge` est superficiel, une clé
    # partagée effacerait les verbes de l'autre.
    module Projets
      def self.paths
        projets.merge(personnes_et_outils).merge(design).merge(conception).merge(discussions).merge(divers)
      end

      def self.id(name = "id", type: "integer")
        { "name" => name, "in" => "path", "required" => true, "schema" => { "type" => type } }
      end

      def self.body(name, type = "string", description = nil)
        param = { "name" => name, "in" => "query", "schema" => { "type" => type } }
        param["description"] = description if description
        param
      end

      def self.projets
        pid = id("project_id")
        {
          "/projects/from_template" => {
            "post" => { "summary" => "Instantiate one of the hub's active project templates (template_id, optional name). " \
                                     "Same model call as the screen (Project.create_from_template); 201 with the new project.",
                        "parameters" => [ body("template_id", "integer"), body("name") ] }
          },
          "/projects/{project_id}/star" => {
            "patch" => { "summary" => "Star the project on my home (personal pin, ProjectMembership.etoiler!)", "parameters" => [ pid ] },
            "delete" => { "summary" => "Unstar the project", "parameters" => [ pid ] }
          },
          "/projects/{project_id}/filing" => {
            "patch" => { "summary" => "File the project into a hub folder (folder_id), or take it out (empty folder_id). " \
                                      "A folder of another hub is a 404.",
                         "parameters" => [ pid, body("folder_id", "integer") ] }
          },
          "/projects/{project_id}/trash" => {
            "post" => { "summary" => "Move the project to the hub's trash (#807). Hub ADMIN only (403 forbidden); " \
                                     "never the HQ (422 hq_protected). " \
                                     "Restorable from Adminland. 204.",
                        "parameters" => [ pid ] }
          },
          "/projects/{project_id}/merge" => {
            "post" => { "summary" => "Merge the project INTO another of the hub, then archive it (hub ADMIN, 403 forbidden). " \
                                     "Each tool's content lands in the target's tool of the same kind (a tool the target " \
                                     "lacks moves whole); chat lines, timesheets, activity, message categories, direct " \
                                     "members, linked groups and finance allocations follow. dry_run=true plays it and " \
                                     "rolls back (the inventory). 422 same_project | target_not_active | hq_protected | " \
                                     "leftovers. Returns the per-type counts moved.",
                        "parameters" => [ pid, body("target_project_id", "integer"), body("dry_run", "boolean"),
                                          body("archive", "boolean", "default true") ] }
          },
          "/projects/{project_id}/chat" => {
            "patch" => { "summary" => "Switch the project's Chat on (enabled=true: lights every room, or creates « Général ») or off (rooms are " \
                                      "kept, nothing is destroyed). A project setting: project and hub admins only (403 project_admins_only); " \
                                      "403 chat_not_offered when the hub switched the Chat off. Answers the project.",
                         "parameters" => [ pid, body("enabled", "boolean") ] }
          },
          "/projects/{project_id}/template" => {
            "post" => { "summary" => "Save a COPY of the project as a template (#809); the original is untouched. " \
                                     "422 hq_protected for the HQ. 201 with the template.",
                        "parameters" => [ pid ] }
          },
          "/projects/{project_id}/icon" => {
            "delete" => { "summary" => "Remove the project's image (ISC-596)", "parameters" => [ pid ] }
          }
        }
      end

      def self.personnes_et_outils
        pid = id("project_id")
        {
          "/projects/{project_id}/invitations" => {
            "post" => { "summary" => "Invite people to the project (hub ADMIN): user_ids[] of the hub and/or emails[] " \
                                     "(account created if needed, hub membership with `role`, invitation e-mail). " \
                                     "Same service as the screen (ProjectInvitation). Returns added ids and failed e-mails; " \
                                     "422 invitees_required when both lists are empty.",
                        "parameters" => [ pid, body("user_ids", "array"), body("emails", "array"),
                                          body("role", "string", "admin | member (default member)") ] }
          },
          "/projects/{project_id}/people/{user_id}/role" => {
            "patch" => { "summary" => "Set the HUB role (admin | member) of a project member (hub ADMIN). " \
                                      "The last-admin guard lives in the model (422 invalid). 404 not_a_member.",
                         "parameters" => [ pid, id("user_id"), body("role") ] }
          },
          "/projects/{project_id}/notifications" => {
            "patch" => { "summary" => "Mute or unmute MY notifications for this project (notify: true|false; toggles when absent)",
                         "parameters" => [ pid, body("notify", "boolean") ] }
          },
          "/projects/{project_id}/hub_groups" => {
            "post" => { "summary" => "Create a hub group from the project's People screen (hub ADMIN). " \
                                     "Linking it to the project is POST /projects/{project_id}/groups.",
                        "parameters" => [ pid, body("name") ] }
          },
          "/projects/{project_id}/tools/reorder" => {
            "patch" => { "summary" => "Rearrange the project's dock: order[] = [{id, column, position}] " \
                                      "(Project#apply_tools_layout!; only this project's tools move). Member or hub admin. 204.",
                         "parameters" => [ pid, body("order", "array") ] }
          },
          "/projects/{project_id}/tools/{id}" => {
            "patch" => { "summary" => "Configure a tool instance: enabled, name, url (external links), description, " \
                                      "settings{} (Tool#update_instance). Member or hub admin.",
                         "parameters" => [ pid, id, body("enabled", "boolean"), body("name"), body("url"),
                                           body("description"), body("settings", "object") ] },
            "delete" => { "summary" => "Remove a tool from the dock — an external link anytime, any other tool only when " \
                                       "EMPTY (422 tool_not_empty). Member or hub admin. 204.",
                          "parameters" => [ pid, id ] }
          }
        }
      end

      def self.design
        pid = id("project_id")
        nota = " Design projects only; write refusals are named (403 coordination_read_only / read_only)."
        {
          "/projects/{project_id}/follow_up" => {
            "patch" => { "summary" => "Set the actual planting date of a design (design_planted_on, ISC-534).#{nota}",
                         "parameters" => [ pid, body("design_planted_on", "string") ] }
          },
          "/projects/{project_id}/plant_records/{id}" => {
            "patch" => { "summary" => "Follow-up of a plant record: status, health_score (0..100), notes (PlantRecord#suivre!).#{nota}",
                         "parameters" => [ pid, id, body("status"), body("health_score", "integer"), body("notes") ] }
          },
          "/projects/{project_id}/interview" => {
            "patch" => { "summary" => "Answer one question of the design interview (question, value), or write its notes " \
                                      "(notes) — ISC-514. Returns answered_count / total.#{nota}",
                         "parameters" => [ pid, body("question"), body("value"), body("notes") ] }
          },
          "/projects/{project_id}/site_analysis" => {
            "patch" => { "summary" => "Write one field of the site analysis (section, field, value — string or array), " \
                                      "or water_access (boolean) — ISC-512. Returns completion_percent.#{nota}",
                         "parameters" => [ pid, body("section"), body("field"), body("value"), body("water_access", "boolean") ] }
          },
          "/projects/{project_id}/methodology/toggle" => {
            "post" => { "summary" => "Tick or untick a node of the Semisto methodology (node_key; 422 node_key_unknown) — " \
                                     "MethodologyItem.cocher!, ISC-513.#{nota}",
                        "parameters" => [ pid, body("node_key") ] }
          },
          "/projects/{project_id}/methodology_items/{id}" => {
            "patch" => { "summary" => "Write the notes of a methodology item (recording id).#{nota}",
                         "parameters" => [ pid, id, body("notes") ] }
          },
          "/projects/{project_id}/soil_samples/{id}" => {
            "patch" => { "summary" => "Record a soil sample line: result_key + value (unknown key → 404), lab_status, " \
                                      "pollutant_flag, depth_cm, location_label (SoilSample#enregistrer!, ISC-516).#{nota}",
                         "parameters" => [ pid, id, body("result_key"), body("value"), body("lab_status"),
                                           body("pollutant_flag", "boolean"), body("depth_cm", "integer"), body("location_label") ] }
          },
          "/projects/{project_id}/quotes/{id}" => {
            "patch" => { "summary" => "Edit a DRAFT quote: title, valid_until, client_comment, vat_rate (one of the hub's rates). " \
                                      "422 quote_locked once sent. Lifecycle stays on /recordings/{id}/quote_*.#{nota}",
                         "parameters" => [ pid, id, body("title"), body("valid_until"), body("client_comment"), body("vat_rate", "number") ] }
          },
          "/projects/{project_id}/quote_lines/{id}" => {
            "patch" => { "summary" => "Edit a line of a draft quote: description, quantity, unit, unit_price (euros). " \
                                      "Returns the line with the quote's recomputed totals. 422 quote_locked.#{nota}",
                         "parameters" => [ pid, id, body("description"), body("quantity", "number"), body("unit"), body("unit_price", "number") ] }
          },
          "/projects/{project_id}/holders/{holder_id}/contact" => {
            "patch" => { "summary" => "Correct the contact card of a project HOLDER without the contacto grant (#1179): " \
                                      "contact{first_name, last_name, email, phone, region, kind, organisation_name, notes, " \
                                      "linkedin_url, vat_number, tag_list, organisation_ids[]}. The contact is resolved from the holder, never from the request.#{nota}",
                         "parameters" => [ pid, id("holder_id"), body("contact", "object") ] }
          },
          "/projects/{project_id}/worksite_photos" => {
            "patch" => { "summary" => "The worksite photo album of the design's plan (Immich): album_id (link) | detach | " \
                                      "place_asset_id + x + y | unplace_asset_id | dx_m + dy_m (shift) | nothing (resync stamp). " \
                                      "502 immich_unavailable, 422 album_not_found.#{nota}",
                         "parameters" => [ pid, body("album_id"), body("detach", "boolean"), body("place_asset_id"),
                                           body("x", "number"), body("y", "number"), body("unplace_asset_id"),
                                           body("dx_m", "number"), body("dy_m", "number") ] }
          }
        }
      end

      def self.conception
        nota = " Conception editor (scope projecto). The element is resolved among the hub's design projects; " \
               "write refusals are named (403 coordination_read_only / read_only). Live canvases are refreshed."
        {
          "/conception/annotations/{id}" => {
            "patch" => { "summary" => "Resolve or reopen an annotation (resolved: boolean).#{nota}",
                         "parameters" => [ id, body("resolved", "boolean") ] }
          },
          "/conception/canvas_features/{id}" => {
            "patch" => { "summary" => "Rename / annotate a canvas feature (name, notes).#{nota}",
                         "parameters" => [ id, body("name"), body("notes") ] }
          },
          "/conception/patches/{id}" => {
            "patch" => { "summary" => "Edit a patch: name, state, color, vertices[].#{nota}",
                         "parameters" => [ id, body("name"), body("state"), body("color"), body("vertices", "array") ] }
          },
          "/conception/patches/{id}/items" => {
            "post" => { "summary" => "Add a palette line to a patch (palette_item_id: id of a PaletteItem — not its recording — of the SAME design).#{nota}",
                        "parameters" => [ id, body("palette_item_id", "integer") ] }
          },
          "/conception/patches/{id}/markers" => {
            "post" => { "summary" => "Place the missing plant markers of one patch line (palette_item_id). Returns the number placed.#{nota}",
                        "parameters" => [ id, body("palette_item_id", "integer") ] },
            "delete" => { "summary" => "Trash the plant markers of one patch line (palette_item_id). Returns the number removed.#{nota}",
                          "parameters" => [ id, body("palette_item_id", "integer") ] }
          },
          "/conception/patch_items/{id}" => {
            "patch" => { "summary" => "Set the quantity of a patch line.#{nota}", "parameters" => [ id, body("quantity", "integer") ] }
          },
          "/conception/plant_markers/{id}" => {
            "patch" => { "summary" => "Move / renumber / resize a plant marker: x, y, number, diameter_m.#{nota}",
                         "parameters" => [ id, body("x", "number"), body("y", "number"), body("number", "integer"), body("diameter_m", "number") ] }
          },
          "/conception/sketch_layers/{id}" => {
            "patch" => { "summary" => "Rename a sketch layer.#{nota}", "parameters" => [ id, body("name") ] }
          },
          "/conception/concepts/{id}/data_layers" => {
            "post" => { "summary" => "Anchor the plan geographically (lambert_x, lambert_y) and cache the regional data layers, " \
                                     "or nudge the anchor (dx_m, dy_m). 422 needs_calibration, 502 fetch_failed.#{nota}",
                        "parameters" => [ id, body("lambert_x", "number"), body("lambert_y", "number"), body("dx_m", "number"), body("dy_m", "number") ] }
          },
          "/conception/concepts/{id}/survey" => {
            "post" => { "summary" => "Import a GPS survey track (points[] = [{lat, lng, …}], optional name) onto an anchored plan. " \
                                     "422 not_anchored / too_short.#{nota}",
                        "parameters" => [ id, body("points", "array"), body("name") ] }
          },
          "/conception/concepts/{id}/isolated_plant" => {
            "post" => { "summary" => "Place an isolated plant of the palette (palette_item_id) at x, y (IsolatedPlantPlacement).#{nota}",
                        "parameters" => [ id, body("palette_item_id", "integer"), body("x", "number"), body("y", "number") ] }
          },
          "/conception/backgrounds/{id}" => {
            "patch" => { "summary" => "Edit a plan background, one gesture per call: pose{} | rotation | reset_pose | make_default | " \
                                      "move (up/down) | name.#{nota}",
                         "parameters" => [ id, body("pose", "object"), body("rotation", "number"), body("reset_pose", "boolean"),
                                           body("make_default", "boolean"), body("move"), body("name") ] },
            "delete" => { "summary" => "Delete a plan background; the next one becomes default.#{nota}", "parameters" => [ id ] }
          },
          "/conception/versions" => {
            "post" => { "summary" => "Capture a named version of a design's plan (design_id, name, note) — DesignVersion.capture!.#{nota}",
                        "parameters" => [ body("design_id", "integer"), body("name"), body("note") ] }
          },
          "/conception/versions/{id}/restore" => {
            "post" => { "summary" => "Restore a version into the plan (an automatic safety version is captured first).#{nota}",
                        "parameters" => [ id ] }
          },
          "/conception/palette_items" => {
            "post" => { "summary" => "Add a species or variety to a design's palette (design_id + species_id | variety_id) — " \
                                     "PaletteAddition. 201 when added, 200 when already there; 422 species_or_variety_required.#{nota}",
                        "parameters" => [ body("design_id", "integer"), body("species_id", "integer"), body("variety_id", "integer") ] }
          },
          "/conception/palette_items/{id}" => {
            "patch" => { "summary" => "Edit a palette sheet (PaletteItem#reviser_fiche!: quantity, unit_price_euros, " \
                                      "target_density, strata, botanical relink…).#{nota}",
                         "parameters" => [ id ] },
            "delete" => { "summary" => "Remove a palette line — refused while it is used on the plan " \
                                       "(422 palette_item_in_use with the usages).#{nota}",
                          "parameters" => [ id ] }
          },
          "/conception/designs/{design_id}/publication" => {
            "delete" => { "summary" => "Unpublish the design's active publication (an `unpublished` event is recorded).#{nota}",
                          "parameters" => [ id("design_id") ] }
          },
          "/conceptio/settings" => {
            "patch" => { "summary" => "Hub-level Conceptio settings (scope conceptio, hub ADMIN): section = layers " \
                                      "(WalOnMap layers) | quotes (quote defaults). 422 section_unknown.",
                         "parameters" => [ body("section") ] }
          }
        }
      end

      def self.discussions
        ping = id("ping_id")
        rec = id("recording_id")
        {
          "/pings/{id}/name" => {
            "patch" => { "summary" => "Rename one of MY ping conversations", "parameters" => [ id, body("name") ] }
          },
          "/pings/{id}/members" => {
            "post" => { "summary" => "Add someone to one of MY conversations (user_id must be pingable by me — " \
                                     "User.pingable_by; 403 users_not_pingable)",
                        "parameters" => [ id, body("user_id", "integer") ] }
          },
          "/pings/{id}/membership" => {
            "delete" => { "summary" => "Leave the conversation. 204.", "parameters" => [ id ] }
          },
          "/pings/{id}/cover" => {
            "patch" => { "summary" => "Set or replace the cover image of one of MY group conversations: cover = signed_id from " \
                                      "POST /direct_uploads, an image (422 not_an_image, not_a_group, invalid_signed_id)",
                         "parameters" => [ id, body("cover") ] },
            "delete" => { "summary" => "Remove the cover image of one of MY group conversations (422 not_a_group)", "parameters" => [ id ] }
          },
          "/pings/{ping_id}/messages/{id}" => {
            "patch" => { "summary" => "Edit MY message (403 forbidden otherwise): rich_body (HTML) or body (plain text)",
                         "parameters" => [ ping, id, body("body"), body("rich_body") ] },
            "delete" => { "summary" => "Delete MY message (403 forbidden otherwise). 204.", "parameters" => [ ping, id ] }
          },
          "/pings/{ping_id}/messages/{id}/boost" => {
            "post" => { "summary" => "Boost a message (content: emoji or short text, default 🙌); its author is notified",
                        "parameters" => [ ping, id, body("content") ] },
            "delete" => { "summary" => "Remove MY boost (boost_id) from a message", "parameters" => [ ping, id, body("boost_id", "integer") ] }
          },
          "/pings/{ping_id}/messages/{id}/preview" => {
            "delete" => { "summary" => "Hide the link previews of MY message, for everyone (403 forbidden otherwise). " \
                                       "The link stays in the message and an edit does not bring the preview back. 204.",
                          "parameters" => [ ping, id ] }
          },
          "/recordings/{recording_id}/lines/{id}/boost" => {
            "post" => { "summary" => "Boost a Campfire line (content, default 🙌); its author is notified. " \
                                     "403 read_only_project when the project is archived.",
                        "parameters" => [ rec, id, body("content") ] },
            "delete" => { "summary" => "Remove MY boost (boost_id) from a Campfire line. 403 read_only_project when the project is archived.",
                          "parameters" => [ rec, id, body("boost_id", "integer") ] }
          },
          "/recordings/{recording_id}/lines/{id}/preview" => {
            "delete" => { "summary" => "Hide the link previews of MY Campfire line, for everyone (403 forbidden otherwise; " \
                                       "403 read_only_project when the project is archived). 204.",
                          "parameters" => [ rec, id ] }
          },
          "/recordings/{recording_id}/chatbots" => {
            "get" => { "summary" => "The chatbots of a Campfire: {chatbots [{id, name, service, active, created_at}]}, no secrets for a Bearer " \
                                    "token. The screen (session) also gets each bot's token and webhook_url, as the v1 screen showed them to " \
                                    "whoever manages the room's bots, and campfire {id, title, href, project {id, name, href}}. " \
                                    "404 for a room in the trash or whose Chat tool is off in the hub (all chatbot routes).",
                       "parameters" => [ rec ] },
            "post" => { "summary" => "Create a chatbot (name, service). The response carries its inbound-webhook `token` and `webhook_url`, a SECRET. " \
                                     "422 invalid {messages, fields} names the failing fields (also on PATCH).",
                        "parameters" => [ rec, body("name"), body("service") ] }
          },
          "/recordings/{recording_id}/chatbots/{id}" => {
            "patch" => { "summary" => "Rename a chatbot or pause it (name, active)", "parameters" => [ rec, id, body("name"), body("active", "boolean") ] },
            "delete" => { "summary" => "Delete a chatbot. 204.", "parameters" => [ rec, id ] }
          },
          "/recordings/{recording_id}/chatbots/{id}/regenerate" => {
            "post" => { "summary" => "Regenerate the chatbot's webhook token (the old one stops working). Returns the new SECRET (token, webhook_url).",
                        "parameters" => [ rec, id ] }
          }
        }
      end

      def self.divers
        {
          "/calendar/events" => {
            "post" => { "summary" => "The hub calendar's event composer: the event lands in the hub agenda (HQ calendar, single calendar " \
                                     "since 2026-12-15; target_project_id is optional, only an Academy session keeps its own seances) and event{title, pole_id (optional, empty = Transversal), starts_at, ends_at, " \
                                     "all_day, location, notes, recurrence, participant_ids[], organizer_ids[], meeting_mode, " \
                                     "public_registrations (EventRegistrationForm#enabled)…}. " \
                                     "The project's calendar is installed if missing. 422 no_project.",
                        "parameters" => [ body("target_project_id"), body("event", "object") ] }
          },
          "/timesheets" => {
            "post" => { "summary" => "Log MY time on a project: project_id, worked_on, hours, billable (default true), " \
                                     "description, phase, kilometers, beyond_package. 422 time_tracking_disabled / project_archived.",
                        "parameters" => [ body("project_id", "integer"), body("worked_on"), body("hours", "number"),
                                          body("billable", "boolean"), body("description"), body("phase"),
                                          body("kilometers", "integer"), body("beyond_package", "boolean") ] }
          },
          "/timesheets/{id}" => {
            "get" => { "summary" => "Show MY timesheet line (recording id) for the correction screen: {timesheet: {id, project {id, name} or null, " \
                                    "worked_on, hours, nature (billable|beyond_package|volunteer), kilometers, kilometers_locked, description, " \
                                    "phase, trashable}}. Someone else's line is a 404.",
                       "parameters" => [ id ] },
            "patch" => { "summary" => "Correct MY timesheet line (recording id) — only the fields sent change; kilometres " \
                                      "already reimbursed are kept (#749). Someone else's line is a 404.",
                         "parameters" => [ id, body("worked_on"), body("hours", "number"), body("billable", "boolean"),
                                           body("description"), body("phase"), body("kilometers", "integer") ] }
          },
          "/contacto/contacts" => {
            "get" => { "summary" => "List the hub's contact cards (scope contacto), 100 per page: q searches every field " \
                                    "like the Contacto screen, email finds an exact address, kind = person|organisation.",
                       "parameters" => [ body("q"), body("email"), body("kind"), body("page", "integer") ] },
            "post" => { "summary" => "Create a contact card the way Contacto does (scope contacto): contact{kind, first_name, " \
                                     "last_name, organisation_name, email, phone, region, notes, linkedin_url, website_url (an organisation: its logo is fetched there in the background), vat_number, tag_list, " \
                                     "organisation_ids[], new_organisation_names, internship_invited}. vat_number is tidied (BE0790631657) and " \
                                     "checked (Belgian mod-97 key); an invalid one is a 422. internship_invited (person with an " \
                                     "email) opens the « Stage » section of the person's My Semisto profile; send_internship_invitation: true " \
                                     "also e-mails the person an invitation with a sign-in button",
                        "parameters" => [ body("contact", "object") ] }
          },
          "/contacto/contacts/duplicates" => {
            "get" => { "summary" => "Probable duplicate contact cards of the hub, in groups (same kind; same e-mail, same name " \
                                    "whatever case/accents/order, same phone, same VAT number or same company name without " \
                                    "its legal form), each with the suggested card to keep (a_garder) and what every card " \
                                    "carries (liens). Read-only: merge with POST /recordings/{recording_id}/merge.",
                       "parameters" => [] }
          },
          "/contacto/contacts/{id}" => {
            "get" => { "summary" => "Read a contact card (contact id): coordinates, website_url, logo_url (null until found), tags, linked organisations.",
                       "parameters" => [ id ] },
            "patch" => { "summary" => "Edit a contact card (contact id; same fields as create, tags and linked organisations included)",
                         "parameters" => [ id, body("contact", "object") ] },
            "delete" => { "summary" => "DELETE the contact card, as Contacto does (not the trash: DELETE /recordings/{id} for that). 204.",
                          "parameters" => [ id ] }
          },
          "/contacto/contacts/{id}/portal_access" => {
            "post" => { "summary" => "Open My Semisto to this contact (hub ADMIN; contact needs an e-mail — 422 email_required). " \
                                     "Sends the welcome e-mail; already_member: true when nothing changed.",
                        "parameters" => [ id ] }
          }
        }
      end
    end
  end
end
