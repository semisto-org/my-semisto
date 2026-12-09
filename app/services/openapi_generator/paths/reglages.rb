class OpenapiGenerator
  module Paths
    # Parité interface ↔ API — domaine « reglages ». Paramètres du hub (admins),
    # Mon compte, relecture de Nova dans Planto, vocabulaire du Builder, relance
    # d'une transcription. Chaque chemin est routé dans `config/routes/api_reglages.rb`.
    module Reglages
      ADMIN = "Hub ADMINS only (403 forbidden), scope `projecto`.".freeze

      def self.query(name, type: "string", required: false, **schema)
        { "name" => name, "in" => "query", "required" => required, "schema" => { "type" => type, **schema } }
      end

      def self.paths
        hub_settings.merge(account).merge(planto).merge(builder).merge(uploads)
      end

      def self.hub_settings
        {
          "/hub_settings" => {
            "get" => { "summary" => "The hub's simple settings in one read: default_locale, VAT rates, mileage rate, " \
                                    "Finances settings, Google Calendar sync switch (enabled vs configured), welcome " \
                                    "screen switch, message categories. #{ADMIN}" }
          },
          "/hub_settings/locale" => {
            "patch" => { "summary" => "Set the hub's default locale (the language of members without a personal " \
                                      "preference, and of newly invited accounts). Body: {default_locale}. 422 " \
                                      "invalid_locale outside the shipped locales. #{ADMIN}" }
          },
          "/hub_settings/finances" => {
            "patch" => { "summary" => "Finances lens settings. Body: {safety_months (0.5 to 24, in steps of 0.5), " \
                                      "reference_hourly_rate_euros (an amount in euros, 1 to 1000, read like any typed amount: " \
                                      "\"85,50\", \"1 000\")}. Only the keys sent are touched; an empty value resets the default " \
                                      "(the rate becomes unset). Anything unreadable, zero, negative or out of bounds is refused, " \
                                      "nothing written: 422 invalid_safety_months or invalid_hourly_rate with messages. #{ADMIN}" }
          },
          "/hub_settings/fiscality" => {
            "patch" => { "summary" => "Hub fiscality: {vat_rates_text: \"0, 6, 12, 21\", mileage_rate_euros: \"0,42\"}. " \
                                      "422 invalid (with messages) on a malformed rate, on a comma between two digits " \
                                      "(\"5,5\": decimals take a point), or when a removed rate is still carried by documents " \
                                      "of the hub (expenses, revenues and their lines, sales invoice lines, shop products): the message names " \
                                      "the rate and the count. #{ADMIN}" }
          },
          "/hub_settings/google_calendar" => {
            "patch" => { "summary" => "Turn the hub's Google Calendar event sync on or off. Body: {enabled: true|false}. " \
                                      "Turned on but not configured, nothing is pushed (see google_calendar_configured). #{ADMIN}" }
          },
          "/hub_settings/welcome_screen" => {
            "patch" => { "summary" => "Turn the hub's PUBLIC welcome screen on or off. Body: {enabled: true|false}. #{ADMIN}" }
          },
          "/hub_settings/message_categories" => {
            "put" => { "summary" => "Replace, as a whole and in order, the message categories future projects get. " \
                                    "Body: {categories: [{name, emoji}]}; rows without a name are dropped. Existing " \
                                    "projects keep theirs. #{ADMIN}" },
            "delete" => { "summary" => "Reset the message categories to the five defaults. #{ADMIN}" }
          },
          "/hub_settings/tools" => {
            "get" => { "summary" => "Every tool kind: its hub name (and default name), whether it can be toggled, whether " \
                                    "it is enabled in this hub, and how many live projects use it. #{ADMIN}" }
          },
          "/hub_settings/tools/{kind}" => {
            "patch" => { "summary" => "Rename a tool kind for FUTURE projects. Body: {name}; an empty name restores the " \
                                      "default. 422 unknown_tool_kind. #{ADMIN}" }
          },
          "/hub_settings/tools/{kind}/toggle" => {
            "patch" => { "summary" => "Enable or disable a tool kind in this hub, effective everywhere at once — nothing is " \
                                      "deleted. Body: {enabled: true|false}. 422 unknown_tool_kind for an unknown or " \
                                      "non-togglable kind. #{ADMIN}" }
          },
          "/hub_settings/people" => {
            "get" => { "summary" => "Hub members with their membership_id, role and the interface grants governed from " \
                                    "this hub. #{ADMIN}" },
            "post" => { "summary" => "Invite people to the hub. Body: {invitees: [{first_name, last_name, email_address}], " \
                                     "role: admin|member (default member), note}. New accounts are created in the hub's " \
                                     "default locale and get the invitation e-mail; existing accounts are just added. " \
                                     "422 none_invited, 422 invalid_role. Follow with /hub_settings/invitation_assignments. " \
                                     "#{ADMIN}" }
          },
          "/hub_settings/people/{id}" => {
            "delete" => { "summary" => "Remove a person ({id} = membership_id) from the hub and from all its projects; their " \
                                       "content stays. 422 last_admin for the last admin. #{ADMIN}" }
          },
          "/hub_settings/people/{id}/role" => {
            "patch" => { "summary" => "Change a member's role ({id} = membership_id). Body: {role: admin|member}; 422 " \
                                      "invalid_role; 422 last_admin when the hub's only admin would become a member. #{ADMIN}" }
          },
          "/hub_settings/people/{id}/avatar" => {
            "delete" => { "summary" => "Remove a member's avatar (back to initials). Set one with PUT /my/hub/reglages/personnes/{id}/avatar. " \
                                       "#{ADMIN}" }
          },
          "/hub_settings/invitation_assignments" => {
            "post" => { "summary" => "Put hub members into projects. Body: {user_ids: [], project_ids: []} — users are " \
                                     "bounded to the hub's members, projects to its ACTIVE projects (forged ids are " \
                                     "ignored); idempotent. 422 users_not_in_hub. #{ADMIN}" }
          },
          "/hub_settings/reassignments/preview" => {
            "get" => {
              "summary" => "How many to-dos and cards are assigned to a person (optionally in one project) — " \
                           "read before reassigning. #{ADMIN}",
              "parameters" => [ query("person_id", type: "integer", required: true), query("project_id", type: "integer") ]
            }
          },
          "/hub_settings/reassignments" => {
            "post" => { "summary" => "Reassign someone's work in bulk. Body: {person_id, mass_action: reassign|unassign|add, " \
                                     "target_id (reassign/add), project_id (optional, an active project; else the whole " \
                                     "hub)}. Returns the rows touched per type. 422 invalid_reassignment. #{ADMIN}" }
          },
          "/hub_settings/groups" => {
            "get" => { "summary" => "The hub's groups with members and linked projects. #{ADMIN}" },
            "post" => { "summary" => "Create a group. Body: {name} (unique in the hub). #{ADMIN}" }
          },
          "/hub_settings/groups/{id}" => {
            "patch" => { "summary" => "Rename a group (members and project links are kept). #{ADMIN}" },
            "delete" => { "summary" => "Delete a group. 422 group_protected (with the message) when a linked project would " \
                                       "be left without any human member. #{ADMIN}" }
          },
          "/hub_settings/groups/{id}/members" => {
            "post" => { "summary" => "Add a BATCH of hub members to a group. Body: {user_ids: []}. Not all-or-nothing: ids " \
                                     "that are not hub members come back in `unknown`. Idempotent. #{ADMIN}" }
          },
          "/hub_settings/groups/{id}/members/{user_id}" => {
            "delete" => { "summary" => "Take someone out of a group; projects they only had through it close for them. 422 " \
                                       "member_protected when a linked project would be left without any human. #{ADMIN}" }
          },
          "/hub_settings/poles" => {
            "post" => { "summary" => "Add a pôle at the end of the list, enabled. Body: {label}. Read with GET /poles. #{ADMIN}" }
          },
          "/hub_settings/poles/{id}" => {
            "patch" => { "summary" => "Rename or enable/disable a pôle. Body: {label, enabled}. #{ADMIN}" }
          },
          "/hub_settings/poles/{pole_id}/contribution_rules" => {
            "post" => { "summary" => "Set a new contribution rule for a pôle: {rate_percent (0-100, share of an activity's net " \
                                     "profit to the common pot), effective_from (date; the rule governs activities whose first " \
                                     "session falls on or after it)}. A rule is never edited: post a new one at a new date. " \
                                     "422 invalid. #{ADMIN}" }
          },
          "/hub_settings/poles/{pole_id}/contribution_rules/{id}" => {
            "delete" => { "summary" => "Remove a contribution rule. 422 rule_in_use once a closed report used it. #{ADMIN}" }
          },
          "/hub_settings/finance_categories" => {
            "get" => { "summary" => "The hub's expense/revenue categories, in order. #{ADMIN}" },
            "post" => { "summary" => "Add a category at the end, enabled. Body: {label, kind: expense|revenue|both " \
                                     "(default both)}. #{ADMIN}" }
          },
          "/hub_settings/finance_categories/{id}" => {
            "patch" => { "summary" => "Update a category: {label, kind, enabled}. A rename moves the pieces carrying the old label " \
                                      "(closed fiscal years keep it). Deletion lives at /administratio/categories. " \
                                      "#{ADMIN}" }
          },
          "/hub_settings/notebooks" => {
            "get" => { "summary" => "Carnets of the hub: PDF documents written by Semisto members, read and downloaded by " \
                                    "every association member in the My Semisto online reader (no download) once published. Drafts " \
                                    "first, then newest published. Each carries description (HTML, rich text), authors [{id, name}] " \
                                    "(Members), published, published_at, reading stats (reads = reader openings, readers_count, " \
                                    "last_read_at) and pdf {filename, byte_size, download_url (signed, 30 min)…}. #{ADMIN}" },
            "post" => { "summary" => "Create a carnet. Body: {title, description (HTML), pdf (signed_id from POST /direct_uploads, " \
                                     "application/pdf, 100 MB max), author_ids (ordered Member ids enrolled in the hub; others " \
                                     "are ignored), published (true = online now; default draft)}. 422 invalid (messages, fields)." \
                                     " The pdf signed_id must come from a direct upload reserved by the caller for this hub: anything else is 422 invalid_signed_id (field pdf), nothing attached. #{ADMIN}" }
          },
          "/hub_settings/notebooks/{id}" => {
            "get" => { "summary" => "One carnet, with readers [{member_id, name, opens, last_read_at}] (who opened " \
                                    "it in the reader, most recent first). #{ADMIN}" },
            "patch" => { "summary" => "Update a carnet: only the keys sent are written; pdf replaces the file, author_ids " \
                                      "replaces the ordered list, published=false takes it back offline. 422 invalid (messages, fields)." \
                                      " The pdf signed_id must come from a direct upload reserved by the caller for this hub: anything else is 422 invalid_signed_id (field pdf), nothing attached. #{ADMIN}" },
            "delete" => { "summary" => "Delete a carnet and its PDF. #{ADMIN}" }
          },
          "/hub_settings/notebooks/{id}/publish" => {
            "patch" => { "summary" => "Put a carnet online: members see it in My Semisto. 422 invalid (messages) when the model refuses, e.g. a proposal without its PDF. #{ADMIN}" }
          },
          "/hub_settings/notebooks/{id}/unpublish" => {
            "patch" => { "summary" => "Take a carnet offline (back to draft). #{ADMIN}" }
          },
          "/hub_settings/notebooks/{id}/decline" => {
            "patch" => { "summary" => "Decline a member's carnet proposal (proposed_by set): body {decline_note} (optional, " \
                                      "emailed to the member). 422 wrong_stage once online. #{ADMIN}" }
          },
          "/hub_settings/notebooks/{id}/step" => {
            "patch" => { "summary" => "Move a member's proposal along the editorial circuit (stage: topic_proposed → " \
                                      "topic_approved → manuscript_submitted ⇄ changes_requested → in_design → published). Body " \
                                      "{step: approve_topic | request_changes | approve_manuscript (with optional note, emailed to " \
                                      "the author) | publish_design (with pdf = signed_id of the formatted PDF)}. Each step emails " \
                                      "who acts next. 422 wrong_stage / unknown_step." \
                                      " The pdf signed_id must come from a direct upload reserved by the caller for this hub: anything else is 422 invalid_signed_id (field pdf), nothing attached. #{ADMIN}" }
          },
          "/hub_settings/notebook_team" => {
            "get" => { "summary" => "The carnets editorial team: reviewers [{id, name}] (validate topics and manuscripts) and " \
                                    "designers (format and publish). Members of the hub. #{ADMIN}" },
            "patch" => { "summary" => "Set the editorial team: {reviewer_ids, designer_ids} (Member ids; each list sent " \
                                      "replaces that role). #{ADMIN}" }
          },
          "/hub_settings/notebook_requests" => {
            "get" => { "summary" => "Topics members ask a carnet about (posted and upvoted in My Semisto). Open ones first, most " \
                                    "voted first, then resolved. Each: title, description (HTML), status (open, fulfilled, " \
                                    "closed), votes, requested_by {id, name}, carnet {id, title} (the carnet that fulfils it). #{ADMIN}" }
          },
          "/hub_settings/notebook_requests/{id}" => {
            "get" => { "summary" => "One topic request, with voters [{member_id, name, voted_at}]. #{ADMIN}" },
            "delete" => { "summary" => "Delete a topic request and its votes. #{ADMIN}" }
          },
          "/hub_settings/notebook_requests/{id}/fulfill" => {
            "patch" => { "summary" => "Mark a request fulfilled by an online carnet of the hub: body {carnet_id}. 422 if the " \
                                      "carnet is not online in this hub. #{ADMIN}" }
          },
          "/hub_settings/notebook_requests/{id}/close" => {
            "patch" => { "summary" => "Close a request without a carnet. #{ADMIN}" }
          },
          "/hub_settings/notebook_requests/{id}/reopen" => {
            "patch" => { "summary" => "Reopen a fulfilled or closed request. #{ADMIN}" }
          },
          "/hub_settings/semos_outlets" => {
            "get" => { "summary" => "Semos outlets of the hub's poles (what members can buy in Semos), with price_cents " \
                                    "(centi-Semos), yearly cap per member (pole_wide_cap = shared by the pole's outlets " \
                                    "that share it), stock (null = unlimited), sale window, on_sale. #{ADMIN}" },
            "post" => { "summary" => "Create an outlet. Body: {pole_id, title, description, price_cents, member_yearly_cap, " \
                                     "pole_wide_cap, stock, available_from, available_until, active, training_type_id, promo_amount_cents}. " \
                                     "Amounts may instead come as typed text, as on the screen: price (Semos, « 1,5 ») and promo_amount " \
                                     "(euros, « 12,50 »); an empty text clears it, a non-number is 422 invalid with field. A model refusal " \
                                     "is 422 invalid with messages and fields (attribute names). " \
                                     "With training_type_id and promo_amount_cents (euro cents), each unit bought creates a " \
                                     "single-use promo code valid for any session of that activity type. Buying stays in My " \
                                     "Semisto (member session, explicit confirmation). #{ADMIN}" }
          },
          "/hub_settings/semos_outlets/{id}" => {
            "patch" => { "summary" => "Update an outlet (same fields but pole_id). An outlet is taken off sale " \
                                      "(active=false), never deleted. #{ADMIN}" }
          },
          "/hub_settings/semos_outlets/seed_ratified" => {
            "post" => { "summary" => "Create the outlets ratified on 2026-09-20 that are missing, OFF SALE, for the " \
                                     "nursery and academy poles. Returns the created ones. #{ADMIN}" }
          },
          "/hub_settings/semos_redemptions" => {
            "get" => { "summary" => "Semos vouchers of the hub, newest first (status=pending|honored|cancelled). #{ADMIN}",
                       "parameters" => [ query("status", enum: SemosRedemption::STATUSES) ] }
          },
          "/hub_settings/semos_redemptions/{id}/honor" => {
            "patch" => { "summary" => "Mark a pending voucher as handed over. 422 not_pending otherwise. #{ADMIN}" }
          },
          "/hub_settings/semos_redemptions/{id}/cancel" => {
            "patch" => { "summary" => "Cancel a pending voucher: the purchase is reversed in the ledger (Semos back to the " \
                                      "member) and the stock restored. 422 not_pending otherwise. #{ADMIN}" }
          },
          "/hub_settings/marketplace" => {
            "get" => { "summary" => "The members' marketplace settings of the hub: moderators [{id, name}] (Members who review " \
                                    "listings in My Semisto; hub admins moderate too), monthly_reward_cap (rewards of 0.1 Semos per " \
                                    "validated listing, per member and per month; 0 stops them) and pending_rewards (waiting for the " \
                                    "common pot). #{ADMIN}" },
            "patch" => { "summary" => "Set the marketplace settings: {moderator_ids (Member ids enrolled in the hub, others ignored; " \
                                      "the list sent replaces the moderators), monthly_reward_cap (whole number, 0 or more)}. Atomic: " \
                                      "422 invalid with field monthly_reward_cap leaves everything unchanged. #{ADMIN}" }
          },
          "/hub_settings/projects/{id}" => {
            "patch" => { "summary" => "One-gesture settings of an active project of the hub (never a template), as v1 /hub_settings/projects: " \
                                      "body {access (all_access|invite_only), time_tracking_enabled, featured, nova_watch}, flat or under project. " \
                                      "422 nothing_to_update, 422 hq_protected for featured on the HQ. #{ADMIN}" }
          },
          "/hub_settings/projects/{id}/archive" => {
            "post" => { "summary" => "Archive an active project of the hub. 422 hq_protected / builder_protected. #{ADMIN}" }
          },
          "/hub_settings/projects/{id}/unarchive" => {
            "post" => { "summary" => "Bring an archived project of the hub back to active. #{ADMIN}" }
          },
          "/hub_settings/templates" => {
            "get" => { "summary" => "Project templates of the hub (status=active|archived, default active). #{ADMIN}",
                       "parameters" => [ query("status", enum: %w[active archived]) ] },
            "post" => { "summary" => "Create an empty project template. Body: {name} (default name when blank). To create " \
                                     "a project FROM a template, use POST /projects. #{ADMIN}" }
          },
          "/hub_settings/templates/{id}" => {
            "patch" => { "summary" => "Rename a template. Body: {name}. #{ADMIN}" },
            "delete" => { "summary" => "Move a template to the hub trash (restorable from there), as the v1 screen. 204. #{ADMIN}" }
          },
          "/hub_settings/templates/{id}/duplicate" => {
            "post" => { "summary" => "Duplicate a template (tools and content are re-cloned; the copy is a template). #{ADMIN}" }
          },
          "/hub_settings/templates/{id}/archive" => {
            "post" => { "summary" => "Archive a template. #{ADMIN}" }
          },
          "/hub_settings/templates/{id}/restore" => {
            "post" => { "summary" => "Bring a template back to active. #{ADMIN}" }
          },
          "/hub_settings/todolist_templates" => {
            "get" => { "summary" => "To-do list templates with their items; `lines` is the editable text form " \
                                    "(\"Title | J+7\"). #{ADMIN}" },
            "post" => { "summary" => "Create a to-do list template. Body: {name, description, items: \"one line per task, " \
                                     "optional | J±n due offset\"}. #{ADMIN}" }
          },
          "/hub_settings/todolist_templates/{id}" => {
            "patch" => { "summary" => "Update name/description; `items` (text, one task per line) REPLACES the tasks. #{ADMIN}" },
            "delete" => { "summary" => "Delete a to-do list template (lists already dropped into projects stay). #{ADMIN}" }
          },
          "/hub_settings/school_holidays" => {
            "get" => { "summary" => "The school holidays of the hub, as the /hub_settings/school_holidays screen reads them, in PERIODS (consecutive " \
                                    "days sharing a label): a_venir [{id (its first day, to delete it), du, au, libelle (or null), jours, jours_libelle}] " \
                                    "nearest first, passees (same shape) latest first, resume (« 3 périodes · 29 jours », or null), liens {parametres}. #{ADMIN}" },
            "post" => { "summary" => "Add a period: {starts_on, ends_on (blank: one day), label}; one row per day, days already set are kept. " \
                                     "201 {created_count}; 422 invalid_range (no start, or end before start). #{ADMIN}" }
          },
          "/hub_settings/school_holidays/{id}" => {
            "delete" => { "summary" => "Delete the WHOLE period that day belongs to. {deleted_count}. #{ADMIN}" }
          },
          "/hub_settings/email_deliveries" => {
            "get" => { "summary" => "Log of e-mails sent to people of the hub (members, accounts, contacts), newest first, " \
                                    "#{EmailDelivery::PER_PAGE} per page (`page`, `more`): recipient, kind (Mailer#action) " \
                                    "and its French label, status sent|failed|skipped, reason (skipped: no_portal_access, " \
                                    "no_account, rate_limited), SMTP error, message_id. Never the content. Filters: q " \
                                    "(address contains), status, kind=sign_in (login link, login code, password, " \
                                    "invitation). Kept #{EmailDelivery::RETENTION.in_days.to_i} days. #{ADMIN}" }
          },
          "/hub_settings/trash/projects" => {
            "get" => { "summary" => "Trashed PROJECTS of the hub, newest first (purgeable=false when they carry accounting). " \
                                    "Trashed content is restored with POST /recordings/{id}/restore. #{ADMIN}" }
          },
          "/hub_settings/trash/projects/{id}/restore" => {
            "post" => { "summary" => "Restore a trashed project (back to active, out of the purge queue). #{ADMIN}" }
          },
          "/hub_settings/nova_skills" => {
            "get" => { "summary" => "Nova's knowledge entries and minutes templates of the hub, plus the global ones " \
                                    "(global=true, read-only). #{ADMIN}" },
            "post" => { "summary" => "Create a Nova skill. Body: {title, usage, kind: savoir|minutes_template, " \
                                     "meeting_type_id (minutes templates only), enabled, body}. 422 invalid (body too " \
                                     "long, inconsistent template). #{ADMIN}" }
          },
          "/hub_settings/nova_skills/{id}" => {
            "patch" => { "summary" => "Update a Nova skill of this hub (global ones are 404). #{ADMIN}" },
            "delete" => { "summary" => "Delete a Nova skill of this hub. #{ADMIN}" }
          },
          "/hub_settings/nova_skills/{id}/toggle" => {
            "patch" => { "summary" => "Switch a Nova skill on/off (the opposite of its current state). #{ADMIN}" }
          },
          "/hub_settings/nova_skill_repos" => {
            "get" => { "summary" => "GitHub repositories Nova loads skills from (this hub's and the global ones). The " \
                                    "access token is never returned (has_access_token). #{ADMIN}" },
            "post" => { "summary" => "Add a skills repository. Body: {repo_url, access_token}. #{ADMIN}" }
          },
          "/hub_settings/nova_skill_repos/{id}" => {
            "delete" => { "summary" => "Remove one of this hub's skills repositories (global ones are 404). #{ADMIN}" }
          }
        }
      end

      def self.account
        self_only = "Always the token bearer's own account. Scope `projecto`."
        screen = "My own account, from the screen session only (403 screen_only for a Bearer token), never while " \
                 "impersonating (403 impersonation_refused)."
        {
          "/account" => {
            "get" => { "summary" => "The bearer's account settings: name, timezone, birthday (day and month, no year), locale, " \
                                    "time format, background tint, away period (with its v1 sentence in away.text), notification preferences, " \
                                    "notifications_silenced, avatar_url (or null). Also `choices` for the v2 « Mon compte » screen, each " \
                                    "[{key, label}]: locales, time_formats (with preview), timezones, months, notification_scopes, " \
                                    "notification_kinds, days (Monday first, 0 = Sunday). And `timesheet_ratio` (#747, read only; null outside a hub): " \
                                    "my billed/volunteer hours in the current hub from January 1st to today: from, to, share (whole percent, " \
                                    "null when there are no hours), total_hours, within_package_hours, beyond_package_hours, volunteer_hours, " \
                                    "billable_hours, value_cents and valued_hours (both null when no hour has a rate). #{self_only}" },
            "patch" => { "summary" => "Update first_name, last_name, timezone, birthday_day + birthday_month (both or neither; " \
                                      "null clears; 29 February is shown on the 28th in non-leap years). The e-mail address is NOT settable by token " \
                                      "(403 email_not_settable); neither are the password and the avatar upload. #{self_only}" }
          },
          "/account/language" => {
            "patch" => { "summary" => "Set the bearer's interface language. Body: {locale}. 422 invalid. #{self_only}" }
          },
          "/account/preferences" => {
            "patch" => { "summary" => "Set the time format. Body: {time_format: 24h|12h}. #{self_only}" }
          },
          "/account/notifications" => {
            "patch" => { "summary" => "Notification preferences — only the keys sent are touched: boost_notifications, " \
                                      "web_push_enabled, notification_scope (all|mentions_only), event_reminders, " \
                                      "deadline_reminders, daily_digest_enabled, quiet_hours_enabled/start/end, " \
                                      "quiet_hours_days (working days, 0 = Sunday), notify_kinds (kinds to KEEP; the " \
                                      "others are muted). #{self_only}" }
          },
          "/account/daily_digest" => {
            "patch" => { "summary" => "Turn the daily summary e-mail on/off. Body: {enabled}. #{self_only}" }
          },
          "/account/weekly_tasks_email" => {
            "patch" => { "summary" => "Turn the Monday tasks e-mail on/off. Body: {enabled}. #{self_only}" }
          },
          "/account/away" => {
            "patch" => { "summary" => "Set an away period. Body: {away_from, away_until, away_message}. #{self_only}" },
            "delete" => { "summary" => "Clear the away period. #{self_only}" }
          },
          "/account/background_tint" => {
            "patch" => { "summary" => "Set the personal background tint (one of background_tints from GET /account); " \
                                      "\"\" or null resets it. 422 invalid outside the palette. #{self_only}" }
          },
          "/account/push" => {
            "get" => { "summary" => "Web Push on this device, server side: {push: {configured (VAPID keys and gem), vapid_public_key or null, " \
                                    "devices (my subscriptions), web_push_enabled}}. #{screen}" }
          },
          "/account/push_subscriptions" => {
            "post" => { "summary" => "Store (idempotent) the browser's Web Push subscription: {subscription: {endpoint, keys: {p256dh, auth}}}. " \
                                     "An endpoint already held by someone else moves to me. 201 {push}. #{screen}" },
            "delete" => { "summary" => "Remove this browser's subscription: {endpoint}. Only mine; answers {push}. #{screen}" }
          },
          "/account/push_subscriptions/test" => {
            "post" => { "summary" => "Send a test notification to all my devices. 422 not_configured (no VAPID keys) or no_device " \
                                     "(nothing subscribed). Answers {push: {…, sent: true}}. #{screen}" }
          },
          "/account/avatar" => {
            "delete" => { "summary" => "Remove the bearer's avatar (back to initials). #{self_only}" },
            "post" => { "summary" => "Set the avatar from a direct upload: {avatar: signed_id} reserved by me for this hub " \
                                     "(PNG, JPEG, WebP or GIF, 5 MB). 422 invalid_avatar with messages. #{screen}" }
          },
          "/account/password" => {
            "patch" => { "summary" => "Change the password: {current_password, password, password_confirmation}. 422 " \
                                      "current_password_invalid or invalid (field, messages); 429 rate_limited after 10 tries " \
                                      "in 3 minutes. The current session stays open; every OTHER session of mine is closed. #{screen}" }
          },
          "/account/email" => {
            "patch" => { "summary" => "Change the main e-mail address: {email_address, current_password}. Answers {email, " \
                                      "secondary_emails}. 422 current_password_invalid or invalid (field, messages); shares the " \
                                      "password's 429. #{screen}" }
          },
          "/account/emails" => {
            "post" => { "summary" => "Add a secondary address {email} and send its confirmation link. Answers {email, " \
                                     "secondary_emails}. #{screen}" }
          },
          "/account/emails/{id}" => {
            "delete" => { "summary" => "Remove one of my secondary addresses. #{screen}" }
          },
          "/account/emails/{id}/resend" => {
            "post" => { "summary" => "Send the confirmation link again (nothing if already confirmed). #{screen}" }
          },
          "/account/emails/{id}/primary" => {
            "post" => { "summary" => "Make a CONFIRMED secondary address the main one (422 not_confirmed otherwise). #{screen}" }
          },
          "/account/api_tokens" => {
            "get" => { "summary" => "My personal API tokens (name, scopes, revoked, last_used), the scopes I can grant, and " \
                                    "those out of my reach. Screen session only (403 screen_only)." },
            "post" => { "summary" => "Issue a token: {name, scopes}. Scopes are cut to what I hold (422 no_scope if none is " \
                                     "left). The secret is in raw_token, shown this once only (Cache-Control: no-store). #{screen}" }
          },
          "/account/api_tokens/{id}" => {
            "delete" => { "summary" => "Revoke one of my tokens. #{screen}" }
          }
        }
      end

      def self.planto
        write = "Scope `planto` to write (global catalogue, no hub)."
        {
          "/plant/suggestions" => {
            "get" => {
              "summary" => "Nova's PENDING proposals on the botanical catalogue, most confident first, with source and " \
                           "excerpt. Readable with any token.",
              "parameters" => [ query("field", enum: ::Plant::Suggestion::FIELDS), query("kind", enum: ::Plant::Suggestion::KINDS),
                                query("page", type: "integer"), query("per_page", type: "integer") ]
            }
          },
          "/plant/suggestions/{id}/accept" => {
            "post" => { "summary" => "Accept a proposal: the value is written into the record and logged in the reviewer's " \
                                     "name. 404 when not pending, 422 invalid when the record refuses the value. #{write}" }
          },
          "/plant/suggestions/{id}/reject" => {
            "post" => { "summary" => "Reject a proposal (the record is untouched). #{write}" }
          },
          "/plant/suggestions/accept_confident" => {
            "post" => { "summary" => "Accept every pending proposal above the confidence threshold, within the optional " \
                                     "field/kind filter; each goes through the same accept. Returns {accepted, refused}. " \
                                     "#{write}" }
          },
          "/plant/documentations" => {
            "post" => { "summary" => "Ask Nova to document one species. Body: {species_id}. One documentation in flight per " \
                                     "species: asking again returns queued=false. #{write}" }
          },
          "/plant/documentation_batches" => {
            "post" => { "summary" => "Ask Nova to document a batch. Body: {scope_kind: criterion + field | genus + genus_id | " \
                                     "selection + ids[] (25 max)}. 200 records max, none documented in the last 30 days. " \
                                     "422 invalid_perimeter; launched=false when there is nothing to do. #{write}" }
          }
        }
      end

      def self.builder
        {
          "/builder/tags/{id}" => {
            "patch" => { "summary" => "Rename a tag of the product vocabulary (id from GET /builder/tags). Body: {name}. 422 " \
                                      "rename_failed (blank or taken). Scope `builder`." },
            "delete" => { "summary" => "Delete a tag: requests only LOSE the word (detached = how many). Scope `builder`." }
          }
        }
      end

      def self.uploads
        {
          "/uploads/{upload_id}/transcript/retry" => {
            "post" => { "summary" => "Restart a FAILED file transcription: the same transcription resumes at its first " \
                                     "missing slice (POST /uploads/{upload_id}/transcript starts a NEW one). 404 " \
                                     "transcript_not_found, 409 transcript_processing, 403 read_only_project." }
          }
        }
      end
    end
  end
end
