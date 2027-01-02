class OpenapiGenerator
  module Paths
    # Parité interface ↔ API — domaine « academy ».
    #
    # Deux familles, deux gardes (celles de l'écran) : les référentiels du hub
    # sous `/academio/*` exigent le scope `academio` ; les gestes de l'outil
    # « Formation » d'un projet exigent `projecto` et l'appartenance au projet
    # (403 `read_only_project` pour qui ne fait que le lire).
    module Academy
      def self.paths
        referentials.merge(training_tool).merge(participants).merge(training_settings)
      end

      def self.param(name, location: "query", type: "string", required: false, description: nil, **schema)
        p = { "name" => name, "in" => location, "required" => required, "schema" => { "type" => type, **schema.transform_keys(&:to_s) } }
        p["description"] = description if description
        p
      end

      def self.id_param(name = "id", description = nil) = param(name, location: "path", type: "integer", required: true, description: description)

      RECORDING_ID = "Recording id (not the recordable id), as everywhere the spine carries access.".freeze

      # ── Référentiels du hub (scope `academio`) ─────────────────────────────
      def self.step_fields
        [ param("title"), param("phase", enum: WorkflowStep::PHASES), param("anchor", enum: WorkflowStep::ANCHORS),
          param("offset_days", type: "integer", description: "Days from the anchor; negative = before."),
          param("at_time", description: "HH:MM, for day anchors."),
          param("actions", type: "array", items: { "type" => "object" }, description: "Tasks, emails and events the step creates.") ]
      end

      # 2026-11-04 — les entrées du calcul du prix (session et modèle de coûts du type).
      def self.price_estimate_fields
        [
          param("participants", type: "integer", description: "Target number of participants: fixed costs are spread over it."),
          param("margin_percent", type: "number", description: "Target margin, share of the price excl. VAT left once costs are paid (0-95, default 30)."),
          param("practiced_price_euros", type: "number", description: "Optional price incl. VAT actually charged (or practiced_price_incl_vat_cents); empty = follow the recommended price. Break-even, net, actual margin and apply then use it; the recommended price is still returned."),
          { "name" => "lines", "in" => "query", "schema" => { "type" => "array", "items" => { "type" => "object", "properties" => {
              "kind" => { "type" => "string", "enum" => PriceEstimate::KINDS },
              "label" => { "type" => "string" },
              "per" => { "type" => "string", "enum" => PriceEstimate::PER, "description" => "session = fixed cost, participant = cost per participant." },
              "quantity" => { "type" => "number", "description" => "Days, km, nights…" },
              "unit_euros" => { "type" => "number", "description" => "Unit amount excl. VAT, in euros (or unit_cents)." },
              "unit_cents" => { "type" => "integer" } } } },
            "description" => "Cost lines. A line without label and of kind other is dropped." }
        ]
      end

      def self.referentials
        poll_fields = [ param("kind", enum: Poll::KINDS, description: "dates or questions; fixed at creation."),
                        param("title"), param("description"),
                        param("closes_on", format: "date", description: "Optional; the poll closes the day after."),
                        param("items", type: "array", items: { "type" => "object" },
                              description: "Ordered rows: {id?, date, start_time HH:MM?, end_time HH:MM?} for dates, {id?, label} for questions."),
                        param("member_ids", type: "array", items: { "type" => "integer" }, description: "Members of the hub to remind.") ]
        promo_fields = [ param("code", description: "Letters, digits, - and _; stored upper-case, unique in the hub."),
                         param("label", description: "Internal note."),
                         param("discount_kind", enum: PromoCode::KINDS),
                         param("percent_off", type: "integer", description: "1-100, for discount_kind percent."),
                         param("amount_euros", type: "number", description: "Amount taken off (amount) or final price (price)."),
                         param("starts_on", format: "date"), param("ends_on", format: "date"),
                         param("max_uses", type: "integer", description: "Empty = unlimited."),
                         param("active", type: "boolean"),
                         { "name" => "activity_ids[]", "in" => "query", "schema" => { "type" => "array", "items" => { "type" => "integer" } },
                           "description" => "Academy activities (project ids) the code applies to." } ]
        gift_kind_fields = [ param("name"), param("description", description: "Shown on the public purchase page."),
                             param("training_type_id", type: "integer", description: "The activity type a voucher place is valid for (any session of it)."),
                             param("price_euros", type: "number", description: "Price of ONE place, VAT included."),
                             param("vat_rate", description: "VAT rate of the sale (single-purpose voucher: VAT due at sale)."),
                             param("duo", type: "boolean", description: "Also sold for two places."),
                             param("duo_price_euros", type: "number", description: "Price of the duo (both places together), VAT included. Required when duo is true."),
                             param("active", type: "boolean", description: "false hides it from the purchase page."),
                             param("position", type: "integer") ]
        slot_fields = [ param("training_type_id", type: "integer", description: "Activity type flagged experience (e.g. « Semisto Experience »)."),
                        param("training_location_id", type: "integer"),
                        param("date", format: "date"), param("start_time", description: "HH:MM"), param("end_time", description: "HH:MM"),
                        param("theme", description: "Seasonal theme suggested to trainers."), param("notes"),
                        param("proposals_deadline", format: "date", description: "Last day to propose; default 3 months before the date."),
                        param("status", enum: ExperienceSlot::STATUSES) ]
        type_fields = [
          param("name"), param("description"), param("color", enum: TrainingType::COLORS),
          param("website_url"),
          param("notes", description: "Internal team notes about this activity type (HTML, rich text). Never shown publicly."),
          param("registration_question", description: "Free question asked on the public registration form of every session of this type. Empty = none."),
          param("registration_question_required", type: "boolean", description: "Whether the free question must be answered."),
          param("experience", type: "boolean", description: "Semisto Experience type: its dates are opened to trainers' proposals."),
          param("default_categories", description: "Text block, one tariff per line (same format as the template screen)."),
          param("default_packs", description: "Text block, one pack per line (same format as the template screen)."),
          param("trainer_ids[]", type: "array", items: { "type" => "integer" }, description: "Default trainers: contact ids of the hub (copied into the training facilitators by the template)."),
          param("email_settings", type: "object", description: "Per lifecycle email kind (#{TrainingType::EMAIL_KINDS.join(', ')}): true/false. Keys not sent are kept.")
        ]
        location_fields = [
          param("name"), param("address"), param("description"), param("capacity", type: "integer"),
          param("has_accommodation", type: "boolean"), param("latitude", type: "number"), param("longitude", type: "number"),
          param("location_type"), param("country"), param("website_url"),
          param("photo_gallery", description: "One URL per line."),
          *%w[has_room has_forest_garden has_kitchen has_public_transport].map { |f| param(f, type: "boolean", description: "Empty = not known yet.") },
          *%w[room_details forest_garden_details accommodation_details kitchen_details public_transport_details].map { |f| param(f) },
          param("pricing", description: "One tariff per line, « Petite salle : 140 € »."), param("booking_contact"),
          param("photos", type: "array", items: { "type" => "object" },
                          description: "The WHOLE ordered list, cover first: [{id | image (signed_id reserved with purpose venue_photo), caption}]. A photo left out is removed. 422 invalid_signed_id | not_an_image | too_large | too_many_photos (#{TrainingLocationPhoto::MAX_PER_VENUE})."),
          param("compatible_training_type_ids[]", type: "array", items: { "type" => "integer" })
        ]
        idea_fields = [ param("title"), param("notes", description: "HTML (rich text); supersedes the legacy plain-text content"),
                        param("content"), param("category"),
                        param("tags", description: "« a, b, c » or an array of strings."),
                        param("stage", description: "#{IdeaNote::STAGES.join(', ')}. At most #{IdeaNote::MAX_IN_PROGRESS} ideas in progress (422 otherwise)."),
                        param("theme", description: "#{IdeaNote::THEMES.join(', ')}, or empty."),
                        param("training_location_id", type: "integer", description: "Where."), param("period", description: "When, in words."),
                        param("audience", description: "For whom, and why. HTML (rich text)."), param("takeaways", description: "What people take away. HTML (rich text)."),
                        param("program", type: "array", items: { "type" => "object" }, description: "The WHOLE programme: [{day (1 for the first), starts, ends (HH:MM), title, note}]."),
                        param("duration_days", type: "integer"),
                        param("facilitator_ids[]", type: "array", items: { "type" => "integer" }, description: "Contact ids of the hub."), param("facilitators_note"),
                        param("price_estimate", type: "object", description: "The price calculation: {participants, margin_percent, practiced_price_euros, lines [{kind, label, per, quantity, unit_euros}]}. Empty = removed."),
                        param("owner_id", type: "integer", description: "Member who carries the idea."), param("training_type_id", type: "integer"),
                        param("max_participants", type: "integer") ]
        {
          "/academio/types" => {
            "post" => { "summary" => "Create a training type of the hub (scope academio). Same fields as the template screen; 422 invalid on a duplicate name or a colour outside the palette.",
                        "parameters" => type_fields }
          },
          "/academio/types/{id}" => {
            "patch" => { "summary" => "Update a training type (name, colour, template: checklist, tasks, default tariffs and packs, trainers, lifecycle emails). Only the keys sent are written.",
                         "parameters" => [ id_param ] + type_fields },
            "delete" => { "summary" => "Delete a training type. Activities carrying it are DETACHED (they lose their type), never deleted.",
                          "parameters" => [ id_param ] }
          },
          "/academio/types/{type_id}/cost_model" => {
            "get" => { "summary" => "Cost model of a training type (scope academio): the usual costs of one session, which pre-fill the price calculator of every session of this type. Same shape and results as GET /projects/{project_id}/training/price_estimate.",
                       "parameters" => [ id_param("type_id") ] },
            "patch" => { "summary" => "Save the cost model of a training type — TrainingType#save_cost_model!. The whole model is replaced by what is sent.",
                         "parameters" => [ id_param("type_id") ] + price_estimate_fields }
          },
          "/academio/types/{type_id}/workflow" => {
            "get" => { "summary" => "Workflow of a training type: its steps in six phases (#{WorkflowStep::PHASES.join(', ')}), each with a moment " \
                                    "(anchor #{WorkflowStep::ANCHORS.join('|')}, offset_days negative = before, at_time HH:MM) and the actions it creates " \
                                    "(kind #{WorkflowAction::KINDS.join('|')}). Emails cite variables {#{WorkflowAction::VARIABLES.join('}, {')}}; unknown_variables lists typos.",
                       "parameters" => [ id_param("type_id") ] }
          },
          "/academio/types/{type_id}/workflow/seed" => {
            "post" => { "summary" => "Fill an EMPTY workflow with the recommended one (define the essentials, publish, practical info, team details, end of day, expenses, close). Never overwrites existing steps.",
                        "parameters" => [ id_param("type_id") ] }
          },
          "/academio/types/{type_id}/workflow/copy" => {
            "post" => { "summary" => "Copy the workflow of another training type of the hub into an EMPTY workflow (emails included).",
                        "parameters" => [ id_param("type_id"), param("from", type: "integer", required: true, description: "Source training type id.") ] }
          },
          "/academio/types/{type_id}/workflow/steps" => {
            "post" => { "summary" => "Add a step. actions: [{kind, title, assignee_role (#{WorkflowAction::ROLES.join('|')}), due_offset_days, " \
                                     "auto_check (#{WorkflowAction::AUTO_CHECKS.join('|')}), recipients [#{WorkflowAction::RECIPIENTS.join('|')}], subject, body (HTML), " \
                                     "send_mode (auto|review), catch_up, duration_minutes}]. 422 invalid (an email needs subject and recipients).",
                        "parameters" => [ id_param("type_id") ] + step_fields +
                                        [ param("insert_after_id", type: "integer", description: "Place the new step right after this step of the same type and phase (the « + » between two cards). 422 invalid_insert_after if it is not a step of this type; omitted: end of the phase.") ] }
          },
          "/academio/types/{type_id}/workflow/steps/{id}" => {
            "patch" => { "summary" => "Update a step (only the keys sent are written). In actions, send id to change an action, _destroy: true to remove it, no id to add one.",
                         "parameters" => [ id_param("type_id"), id_param ] + step_fields },
            "delete" => { "summary" => "Delete a step with its actions.", "parameters" => [ id_param("type_id"), id_param ] }
          },
          "/academio/types/{type_id}/workflow/steps/{id}/move" => {
            "patch" => { "summary" => "Move a step one place up or down within its phase (as the v1 panel's arrows). At the edge of its phase nothing moves. " \
                                      "Returns the whole workflow. 422 invalid_direction.",
                         "parameters" => [ id_param("type_id"), id_param,
                                           param("direction", required: true, description: "up | down") ] }
          },
          "/academio/types/{type_id}/workflow/roles" => {
            "patch" => { "summary" => "Who holds each workflow role by default in the sessions of this type: roles {#{WorkflowAction::ROLES.join(', ')}} => user id " \
                                      "(members of the hub; unknown roles and users are dropped, an empty value falls back to the default rule). Replaces the whole map. " \
                                      "Each session can still change it. Returns roles.",
                         "parameters" => [ id_param("type_id") ] }
          },
          "/academio/locations" => {
            "post" => { "summary" => "Create a training location of the hub (scope academio).", "parameters" => location_fields }
          },
          "/academio/locations/{id}/photos" => {
            "post" => { "summary" => "Add one photo to a training location, after the others (scope academio). Same refusals as `photos`.",
                        "parameters" => [ id_param, param("image", required: true, description: "signed_id reserved with purpose venue_photo"), param("caption") ] }
          },
          "/academio/locations/{id}" => {
            "patch" => { "summary" => "Update a training location (address, capacity, accommodation, coordinates, compatible types, gallery…).",
                         "parameters" => [ id_param ] + location_fields },
            "delete" => { "summary" => "Delete a training location. Activities held there are DETACHED, never deleted.",
                          "parameters" => [ id_param ] }
          },
          "/academio/holidays" => {
            "get" => { "summary" => "Days without training of the hub: the stored days (with their ids) and the PERIODS they form (consecutive days sharing a label, with the id of their first day)." },
            "post" => { "summary" => "Add a PERIOD of days without training: one row per day from starts_on to ends_on (empty = a single day). Idempotent — days already set are skipped. 422 invalid_range.",
                        "parameters" => [ param("starts_on", required: true, format: "date"), param("ends_on", format: "date"), param("label") ] }
          },
          "/academio/holidays/{id}" => {
            "delete" => { "summary" => "Remove the WHOLE period this day belongs to (consecutive days sharing its label), as the screen does. Returns deleted_count.",
                          "parameters" => [ id_param ] }
          },
          "/academio/promo_codes" => {
            "get" => { "summary" => "Promo codes of the hub's public registrations (scope academio): discount, activities it applies to, validity, uses." },
            "post" => { "summary" => "Create a promo code. discount_kind: percent (percent_off), amount (amount_euros taken off) or price (amount_euros = final price, e.g. 980 → 790). Dates and max_uses are optional. 422 invalid on a duplicate code.",
                        "parameters" => promo_fields }
          },
          "/academio/promo_codes/{id}" => {
            "patch" => { "summary" => "Update a promo code (only the keys sent are written). Deactivate with active=false.",
                         "parameters" => [ id_param ] + promo_fields },
            "delete" => { "summary" => "Delete a promo code never used. 409 promo_code_in_use once a registration carries it: deactivate it instead.",
                          "parameters" => [ id_param ] }
          },
          "/academio/gift_voucher_kinds" => {
            "post" => { "summary" => "Create a gift voucher kind (scope academio): one place (or two, duo) at any session of a training type, sold on the public page /gift-vouchers/{hub slug}. 422 invalid (training type of another hub, price missing).",
                        "parameters" => gift_kind_fields }
          },
          "/academio/gift_voucher_kinds/{id}" => {
            "patch" => { "summary" => "Update a gift voucher kind (only the keys sent are written). Already sold vouchers keep their price.",
                         "parameters" => [ id_param ] + gift_kind_fields },
            "delete" => { "summary" => "Delete a gift voucher kind never sold. 409 gift_voucher_kind_in_use once a voucher was bought: set active=false instead.",
                          "parameters" => [ id_param ] }
          },
          "/academio/gift_vouchers/{id}/deliver" => {
            "post" => { "summary" => "Send now a paid gift voucher whose delivery was scheduled. It is valid one year from today. 409 gift_voucher_not_paid otherwise.",
                        "parameters" => [ id_param ] }
          },
          "/academio/gift_vouchers/{id}/resend" => {
            "post" => { "summary" => "Send a delivered, still valid gift voucher again: the e-mail with its PDF to its holder, and the copy to the buyer. Same code, same expiry date. 409 gift_voucher_not_resendable otherwise (not delivered, used, expired, cancelled, or part of a business order).",
                        "parameters" => [ id_param ] }
          },
          "/academio/gift_voucher_settings" => {
            "patch" => { "summary" => "Volume discount of business gift voucher orders (scope academio): discount_percent % off every voucher from discount_threshold vouchers ordered. Empty threshold or 0 % = no discount. Frozen on each order when it is placed.",
                         "parameters" => [ param("discount_threshold", type: "integer", description: "Number of vouchers from which the discount applies (2 to #{GiftVoucherOrder::MAX_VOUCHERS}); empty = none."),
                                           param("discount_percent", type: "integer", description: "Discount in percent (0 to 50).") ] }
          },
          "/academio/gift_voucher_orders/{id}/invoice" => {
            "post" => { "summary" => "Issue (again) the invoice of a business gift voucher order and send it (Peppol or email): use it after fixing what blocked it (erreur_facture). Idempotent. 409 gift_voucher_order_cancelled for a cancelled order.",
                        "parameters" => [ id_param ] }
          },
          "/academio/gift_voucher_orders/{id}/cancel" => {
            "post" => { "summary" => "Cancel an unpaid business order: its vouchers are cancelled, a draft invoice is deleted. An issued invoice stays and is credited in Administratif. 409 gift_voucher_order_paid once paid.",
                        "parameters" => [ id_param ] }
          },
          "/academio/gift_vouchers/{id}/cancel" => {
            "post" => { "summary" => "Cancel a gift voucher: its code stops working, a pending payment is cancelled. 409 gift_voucher_used once a place was used. A Stripe refund stays a gesture of Administratif.",
                        "parameters" => [ id_param ] }
          },
          "/academio/polls" => {
            "get" => { "summary" => "Polls of the Academy (scope academio), newest first: kind dates (Doodle-like yes/maybe/no per date) or questions (free text), status, closes_on, public_url anyone can answer with a name, responses_count." },
            "post" => { "summary" => "Create a poll. items is the ordered list of dates ({date, start_time, end_time} for kind dates) or questions ({label} for kind questions); blank rows are ignored and at least one is required (422 invalid). member_ids are hub members who get a reminder on their My Semisto home until they answer.",
                        "parameters" => poll_fields }
          },
          "/academio/polls/{id}" => {
            "get" => { "summary" => "A poll with its items, every response (name, member_id, answers per item: choice yes/maybe/no or text), the tally per date, the leading dates (best_item_ids) and the invited members with answered true/false.",
                       "parameters" => [ id_param ] },
            "patch" => { "summary" => "Update a poll (only the keys sent are written; kind never changes). items replaces the list: keep a row by sending its id, a row left out is removed with its answers. member_ids replaces the invited members.",
                         "parameters" => [ id_param ] + poll_fields.reject { |f| f["name"] == "kind" } },
            "delete" => { "summary" => "Delete a poll with its responses; its public link stops working.",
                          "parameters" => [ id_param ] }
          },
          "/academio/polls/{id}/close" => {
            "post" => { "summary" => "Close a poll: it stops taking answers, responses stay readable.", "parameters" => [ id_param ] }
          },
          "/academio/polls/{id}/reopen" => {
            "post" => { "summary" => "Reopen a closed poll (a past closes_on is cleared).", "parameters" => [ id_param ] }
          },
          "/academio/experience_slots" => {
            "get" => { "summary" => "Semisto Experience dates open to trainers' proposals (scope academio), chronological. state: open, deadline_passed, past or closed.",
                       "parameters" => [ param("year", type: "integer", description: "Only the dates of this year.") ] },
            "post" => { "summary" => "Open a Semisto Experience date. training_type_id must be a type flagged experience. proposals_deadline defaults to 3 months before the date.",
                        "parameters" => slot_fields }
          },
          "/academio/experience_slots/second_saturdays" => {
            "post" => { "summary" => "Open every second Saturday of the year that has no Semisto Experience date yet and is still at least 3 months ahead (time for proposals). Type, location and hours default to the first experience type, the Jardins d'ici location and 09:30-15:30. Returns the dates created.",
                        "parameters" => [ param("year", type: "integer", description: "Defaults to the current year.") ] + slot_fields.select { |f| %w[training_type_id training_location_id start_time end_time].include?(f["name"]) } }
          },
          "/academio/experience_slots/{id}" => {
            "patch" => { "summary" => "Update a Semisto Experience date (only the keys sent are written). Close it with status=closed.",
                         "parameters" => [ id_param ] + slot_fields },
            "delete" => { "summary" => "Delete a Semisto Experience date.", "parameters" => [ id_param ] }
          },
          "/academio/experience_trainers" => {
            "get" => { "summary" => "Semisto Experience trainers invited in the hub, with their personal link (where they propose) and ASBL membership.",
                       "parameters" => [] },
            "post" => { "summary" => "Invite a trainer: contact_id of a hub contact, or first_name/last_name/email of a new person (an existing email reuses its contact). The contact is filed in the Academy directory.",
                        "parameters" => [ param("contact_id", type: "integer"), param("first_name"), param("last_name"), param("email") ] }
          },
          "/academio/experience_trainers/{id}/send_invitation" => {
            "post" => { "summary" => "Email the trainer their personal link. 422 trainer_without_email.", "parameters" => [ id_param ] }
          },
          "/academio/experience_trainers/{id}/regenerate_link" => {
            "post" => { "summary" => "Give the trainer a new personal link; the old one stops working.", "parameters" => [ id_param ] }
          },
          "/academio/experience_agreements" => {
            "get" => { "summary" => "Versions of the Semisto Experience agreement, newest (in force) first.", "parameters" => [] },
            "post" => { "summary" => "Publish a new version of the agreement (rich text, HTML body). Proposals already sent keep theirs.",
                        "parameters" => [ param("body", required: true) ] }
          },
          "/academio/experience_share_rules" => {
            "get" => { "summary" => "Dated split of a Semisto Experience session's net profit (trainer / Academy pot / project pot), newest first. The session's date picks the split in force; nothing goes to the common pot.", "parameters" => [] },
            "post" => { "summary" => "Publish a new split from a date. The three percentages must add up to 100; pot_project_id is the project whose pot receives the project share.",
                        "parameters" => [ param("effective_from", required: true, format: "date"), param("trainer_percent", type: "integer", required: true),
                                          param("pole_percent", type: "integer", required: true), param("project_percent", type: "integer", required: true),
                                          param("pot_project_id", type: "integer") ] }
          },
          "/academio/experience_proposals" => {
            "get" => { "summary" => "Trainers' proposals on Semisto Experience dates. status: submitted, selected, declined or withdrawn.",
                       "parameters" => [ param("experience_slot_id", type: "integer"), param("status", enum: ExperienceProposal::STATUSES) ] }
          },
          "/academio/experience_proposals/{id}/select" => {
            "post" => { "summary" => "Select this proposal: creates the session (academy project with its séance and price), assigns the date and declines the other proposals; each trainer is emailed. A declined proposal can still be selected. 409 proposal_not_submitted (withdrawn or already selected) or proposal_slot_taken. ASBL membership is shown (trainer.asbl_member) but does not block.",
                        "parameters" => [ id_param ] }
          },
          "/academio/experience_proposals/{id}/decline" => {
            "post" => { "summary" => "Decline this proposal; the trainer is emailed. 409 proposal_not_submitted.", "parameters" => [ id_param ] }
          },
          "/academio/experience_proposals/{id}" => {
            "patch" => { "summary" => "Set the minimum number of participants (fixed by Semisto since agreement v2; defaults to #{ExperienceProposal::DEFAULT_MIN_PARTICIPANTS}). The price is fixed at #{ExperienceProposal::FIXED_PRICE_CENTS / 100} € incl. VAT.",
                         "parameters" => [ id_param, param("min_participants", type: "integer") ] }
          },
          "/academio/experience_proposals/{id}/cancel" => {
            "post" => { "summary" => "Cancel the selected session (coordination's decision, agreement v2 art. 7; nothing is cancelled automatically, a below-minimum alert is emailed 7 days before). Registrations are cancelled, Stripe payments refunded, everyone emailed. Returns refunded, manual (paid outside Stripe) and failed payment ids. 409 proposal_not_cancellable.",
                        "parameters" => [ id_param ] }
          },
          "/academio/ideas" => {
            "get" => { "summary" => "The hub's notebook of activity ideas (scope academio), most recently updated first. Optional full-text search and filters, as on the screen.",
                       "parameters" => [ param("q", description: "Words searched in title, notes, category and tags (accent- and case-insensitive; every word must match)."),
                                         param("category", description: "Exact category (case-insensitive)."),
                                         param("tag", description: "Exact tag.") ] },
            "post" => { "summary" => "Note an activity idea.", "parameters" => idea_fields }
          },
          "/academio/ideas/{id}" => {
            "patch" => { "summary" => "Update an idea.", "parameters" => [ id_param ] + idea_fields },
            "delete" => { "summary" => "Delete an idea.", "parameters" => [ id_param ] }
          },
          "/academio/ideas/{id}/start" => {
            "post" => { "summary" => "Put an idea in progress; the caller carries it unless someone already does. 422 when #{IdeaNote::MAX_IN_PROGRESS} are already in progress and instead_of is not given.",
                        "parameters" => [ id_param, param("instead_of", type: "integer", description: "Idea in progress that goes back to the reserve.") ] }
          },
          "/academio/ideas/{id}/merge" => {
            "post" => { "summary" => "Gather duplicates in this idea: it takes their notes, tags, sessions and the answers it does not have, then they are DELETED. 422 nothing_to_merge.",
                        "parameters" => [ id_param, param("idea_ids[]", type: "array", items: { "type" => "integer" }, description: "The ideas gathered in this one.") ] }
          },
          "/academio/ideas/{id}/sessions" => {
            "post" => { "summary" => "Create a SESSION from an idea: the template of its type, then its own venue, facilitators, seats, price, programme and public text. The idea stays, as launched. Returns session {id, session_id, url}. 422 invalid (messages) without a type or with a day without a date.",
                        "parameters" => [ id_param, param("days", type: "array", items: { "type" => "object" }, description: "[{date (YYYY-MM-DD), starts, ends (HH:MM)}]"),
                                          param("training_type_id", type: "integer", description: "Defaults to the idea's type."),
                                          param("start_workflow", type: "boolean", description: "Launch the workflow of the type (default true)."),
                                          param("announce", type: "boolean", description: "Warn by e-mail, once, whoever answered the interest test, when the session is published or confirmed with registrations open (default false).") ] }
          },
          "/academio/ideas/{id}/interest_test" => {
            "put" => { "summary" => "Open the interest test of an idea (a public question behind a random link), correct it, close or reopen it. Only the keys sent are written; the first time, the others come from the idea. Returns interest_test. 422 without a period, or when the price changes once someone answered.",
                       "parameters" => [ id_param, param("question"), param("intro"), param("periods[]", type: "array", items: { "type" => "string" }, description: "1 to #{InterestTest::MAX_PERIODS} periods, in plain words."),
                                         param("price_cents", type: "integer", description: "VAT included; empty = no question about the price."), param("open", type: "boolean") ] }
          },
          "/academio/ideas/{id}/promote" => {
            "post" => { "summary" => "Promote an idea: it BECOMES a catalogue activity (an activity type, see /academio/types; its notes are the idea's) and leaves the notebook — IdeaNote#promote!, the screen's gesture. Sessions are then organised from that activity. Returns the activity type. 422 if the name is already taken in the catalogue.",
                        "parameters" => [ id_param,
                                          { "name" => "name", "in" => "query", "schema" => { "type" => "string" },
                                            "description" => "Activity name; defaults to the idea's title" } ] }
          }
        }
      end

      # ── L'outil « Formation » d'un projet (scope `projecto`) ───────────────
      def self.training_tool
        list = id_param("participant_list_id", "Recording id of the ParticipantList (the « Formation » tool root).")
        tariff = [ param("label"), param("price_euros", type: "number"), param("deposit_euros", type: "number"),
                   param("quota", type: "integer", description: "Empty = unlimited.") ]
        pack = [ param("name"), param("price_euros", type: "number"), param("deposit_euros", type: "number") ]
        {
          "/participant_lists/{participant_list_id}/participant_categories" => {
            "post" => { "summary" => "Add a tariff (price AND deposit, in euros) to a training — ParticipantCategory.add_to!, as the screen.",
                        "parameters" => [ list ] + tariff }
          },
          "/participant_categories/{id}" => {
            "patch" => { "summary" => "Correct a tariff. Only the keys sent are written: fixing the label never wipes the deposit (#975). A key sent empty clears it (price/deposit → 0, quota → unlimited).",
                         "parameters" => [ id_param("id", RECORDING_ID) ] + tariff },
            "delete" => { "summary" => "Remove an « other tariff »: it goes to the project's trash (restorable), like the screen. " \
                                       "422 tariff_not_removable {reason (base|registrations|packs), count, message} when it is the base price, " \
                                       "or still carries registrations or an active pack. Returns {trashed, recording_id, message}.",
                          "parameters" => [ id_param("id", RECORDING_ID) ] }
          },
          "/participant_lists/{participant_list_id}/participants" => {
            "post" => { "summary" => "Register someone by hand: the person is found in the hub by email (case-insensitive) or created, then registered and traced « registered » — Participant.register_manually!. 422 participant_already_registered on a duplicate.",
                        "parameters" => [ list, param("first_name"), param("last_name"), param("email"),
                                          param("participant_category_id", type: "integer", description: "Recording id of the tariff."),
                                          param("status", enum: Participant::STATUSES) ] }
          },
          "/participant_lists/{participant_list_id}/messages" => {
            "get" => { "summary" => "Emails written to the session's participants (sent from formations@semisto.org), newest first, plus `catch_ups`: live registrations that missed earlier emails (registered after a send).",
                       "parameters" => [ list ] },
            "post" => { "summary" => "Write to the participants — Academio::TrainingMessages.compose!. One email, like from Gmail: `recipients_mode` bcc (To: formations@, everyone Bcc) or visible (To: everyone). Sent from formations@ via the Gmail API when its token is set (it lands in its Sent folder), otherwise by the app with formations@ in copy; reply-to formations@. No template: the body, then a footer with the My Semisto activity link and the login address. 422 invalid (no_recipient…). Screen session only: a Bearer token gets 403 screen_only. 429 too_many past 20 emails an hour.",
                        "parameters" => [ list, param("subject", required: true), param("body", required: true, description: "HTML."),
                                          param("recipients_mode", enum: TrainingMessage::RECIPIENTS_MODES),
                                          param("participant_ids", type: "array", items: { "type" => "integer" },
                                                description: "Participant recording ids to write to (default: every live registration)."),
                                          param("cc_facilitators", type: "boolean", description: "Copy the session's facilitators (default true)."),
                                          param("files", type: "array", items: { "type" => "string" }, description: "signed_id from POST /direct_uploads."),
                                          param("document_ids", type: "array", items: { "type" => "integer" }, description: "Recording ids of this session's documents to attach."),
                                          param("source_message_id", type: "integer", description: "The email this one was reused from (same activity)."),
                                          param("carried_file_ids", type: "array", items: { "type" => "integer" },
                                                description: "Blob ids of the source email's attachments to send again (ignored without source_message_id).") ] }
          },
          "/participant_lists/{participant_list_id}/messages/{id}" => {
            "get" => { "summary" => "One written email: body, files, channel, and its recipients (delivered, catch-up, or left out at sending).",
                       "parameters" => [ list, id_param("id", "Message id.") ] }
          },
          "/participant_lists/{participant_list_id}/messages/{id}/retry" => {
            "post" => { "summary" => "Send again an email whose delivery failed. 422 not_failed. Screen session only: a Bearer token gets 403 screen_only.",
                        "parameters" => [ list, id_param("id", "Message id.") ] }
          },
          "/participant_lists/{participant_list_id}/training_packs" => {
            "post" => { "summary" => "Add a pack (price and deposit in euros) to a training (TrainingPack.add_to!), with its composition when `items` is sent (a Duo = { base tariff id => 2 }). 422 items_invalid when `items` is not such an object, and no pack is created.",
                        "parameters" => [ list ] + pack +
                                        [ param("items", type: "object", description: "{ \"<participant_category_id>\": quantity }") ] }
          },
          "/participant_lists/{participant_list_id}/training_packs/{id}" => {
            "patch" => { "summary" => "Correct a pack and its composition: TrainingPack#update_from!. Only the keys sent are written. `items` = { participant_category_id => quantity } (tariff recordable id; whole quantity, 0 removes it). 422 items_invalid when `items` is not such an object.",
                         "parameters" => [ list, id_param("id", RECORDING_ID) ] + pack +
                                         [ param("items", type: "object", description: "{ \"<participant_category_id>\": quantity }") ] },
            "delete" => { "summary" => "Remove a pack: it goes to the project's trash, like the screen. Returns {trashed, recording_id}.",
                          "parameters" => [ list, id_param("id", RECORDING_ID) ] }
          },
          "/participant_lists/{participant_list_id}/training_packs/{id}/selections" => {
            "post" => { "summary" => "A participant takes the pack (the screen's « Ajouter au participant »): a registration pack at the pack's price. " \
                                     "participant_id = recording id of a live registration of this session (404 otherwise). 422 invalid when already taken.",
                        "parameters" => [ list, id_param("id", RECORDING_ID), param("participant_id", type: "integer", required: true, description: "Participant recording id.") ] }
          },
          "/participant_lists/{participant_list_id}/training_packs/{id}/selections/{registration_pack_id}" => {
            "delete" => { "summary" => "Remove a participant's selection of the pack. Returns {removed}.",
                          "parameters" => [ list, id_param("id", RECORDING_ID), id_param("registration_pack_id", "Registration pack id.") ] }
          },
          "/participant_lists/{participant_list_id}/documents/{id}" => {
            "patch" => { "summary" => "Rename a training document: its name (read by the My Semisto portal) AND its recording title move together — TrainingDocument#rename!. 422 name_required. Uploading files is not part of the JSON API; removing is DELETE /recordings/{id}.",
                         "parameters" => [ list, id_param("id", RECORDING_ID), param("name", required: true) ] }
          },
          "/participant_lists/{participant_list_id}/workflow" => {
            "get" => { "summary" => "The session's workflow (from its activity type), dated from its séances: `started_at`, `published_at`, publish `checks` (trainers, location, dates, prices), who holds each role, and every run (one per action and occurrence: first day, each module, each day…) with its status (planned, done, review, blocked, suspended, skipped, missed, failed).",
                       "parameters" => [ list ] }
          },
          "/participant_lists/{participant_list_id}/workflow/start" => {
            "post" => { "summary" => "Start the workflow: nothing runs before. Tasks, events and emails then happen at their time (job every 15 minutes); an email whose date had already passed at start never goes. 422 no_steps.",
                        "parameters" => [ list ] }
          },
          "/participant_lists/{participant_list_id}/workflow/publish" => {
            "post" => { "summary" => "Publish the session (opens registrations) once trainers, location, dates and prices are set. 422 prerequisites_missing (`missing`).",
                        "parameters" => [ list ] }
          },
          "/participant_lists/{participant_list_id}/workflow/roles" => {
            "patch" => { "summary" => "Who holds each role in this session: `roles` = { role => user_id } (hub members; omitted = the activity type's choice, then coordination, then the session's creator).",
                         "parameters" => [ list, param("roles", type: "object", description: "{ \"coordination\": user_id, \"trainers\": …, \"communication\": …, \"administration\": … }") ] }
          },
          "/participant_lists/{participant_list_id}/workflow/runs/{run_id}/deliver" => {
            "post" => { "summary" => "Send an email awaiting review (or retry a failed one). 422 refused.", "parameters" => [ list, id_param("run_id", "Workflow run id.") ] }
          },
          "/participant_lists/{participant_list_id}/workflow/runs/{run_id}/skip" => {
            "post" => { "summary" => "Skip a run for this session (it stays skipped when the type changes). 422 refused.", "parameters" => [ list, id_param("run_id", "Workflow run id.") ] }
          },
          "/participant_lists/{participant_list_id}/workflow/runs/{run_id}/restore" => {
            "post" => { "summary" => "Bring back a skipped run. 422 refused.", "parameters" => [ list, id_param("run_id", "Workflow run id.") ] }
          },
          "/participant_lists/{participant_list_id}/workflow/runs/{run_id}/shift" => {
            "patch" => { "summary" => "Move a run that has not happened yet by `days` (negative = earlier) for this session only. 422 invalid_days, refused.",
                         "parameters" => [ list, id_param("run_id", "Workflow run id."), param("days", type: "integer", required: true) ] }
          },
          "/participant_lists/{participant_list_id}/attendance/toggle" => {
            "post" => { "summary" => "One cell of the attendance matrix: new → present, otherwise present ⇄ absent — Attendance.toggle!. Both ids are recording ids of THIS activity. (POST /academio/attendances sets an explicit state, behind the academio grant.)",
                        "parameters" => [ list, param("schedule_entry_recording_id", type: "integer", required: true),
                                          param("participant_recording_id", type: "integer", required: true) ] }
          },
          "/participant_lists/{participant_list_id}/finance_closing" => {
            "post" => { "summary" => "Close the training's finances: freezes the contribution (common pot and pole pot, or the Semisto Experience shares) as the v1 « Bilan » tab does, PoleContribution#close!. " \
                                     "Hub admins, or academio / administratio grant holders (403 forbidden otherwise). `figures` is the object the person confirmed, as GET /my/academy/sessions/{id}/finances serves it " \
                                     "under contribution.figures: 409 figures_changed (with the current figures) when the finances moved since, nothing frozen; 422 figures_required without it. " \
                                     "409 already_closed (a replay or a concurrent closing never closes twice: unique per project); 422 not_applicable outside any contribution rule. " \
                                     "Screen session only: a Bearer token gets 403 screen_only (the academio lens keeps its own closing API). 201 {closed: true}.",
                        "parameters" => [ list, param("figures", type: "object", required: true, description: "Amounts in cents, as served in contribution.figures.") ] },
            "delete" => { "summary" => "Reopen the training's finances (hub admins only, 403 forbidden otherwise): the amounts become an estimate again and leave the pots, PoleContribution#reopen!. 409 not_closed (also for a concurrent second reopening). Screen session only: 403 screen_only for a Bearer token. 200 {closed: false}.",
                          "parameters" => [ list ] }
          }
        }
      end

      # ── Une inscription (scope `projecto`) ─────────────────────────────────
      def self.participants
        participant = id_param("id", RECORDING_ID)
        {
          "/participants/{id}" => {
            "patch" => { "summary" => "Edit a registration (status, carpooling, departure, photo consent, internal note; tariff when participant_category_id is sent — empty detaches it).",
                         "parameters" => [ participant, param("status", enum: Participant::STATUSES),
                                           param("carpooling", enum: Participant::CARPOOLINGS),
                                           param("departure_city"), param("departure_postal_code"), param("departure_country"),
                                           param("photo_consent", type: "boolean"), param("internal_note"),
                                           param("participant_category_id", type: "integer", description: "Recording id of the tariff.") ] }
          },
          "/participants/{participant_id}/contact" => {
            "patch" => { "summary" => "Correct the coordinates of the registration's contact (first/last name, email, phone, region), traced in the contact's history — Contact#update_coordinates. 422 invalid (with duplicate_contact_id when the email belongs to another contact of the hub).",
                         "parameters" => [ id_param("participant_id", RECORDING_ID) ] +
                                         ContactAttributesWritable::COORDINATE_FIELDS.map { |f| param(f.to_s) } }
          },
          "/participants/{id}/catch_up_messages" => {
            "post" => { "summary" => "Catch-up: send this registration, to them alone, the written emails sent before they registered (footer names their login address) — Academio::TrainingMessages.catch_up!. `dismiss=true` stops proposing them instead. 502 send_failed (generic message, the detail stays in the log) when the mail could not leave. Screen session only: a Bearer token gets 403 screen_only.",
                        "parameters" => [ participant, param("dismiss", type: "boolean") ] }
          },
          "/participants/{participant_id}/payment_plan" => {
            "post" => { "summary" => "Set (or replace) the payment plan: PaymentPlan.define!. Send `installments` (array of {amount_cents or amount_euros, due_on, label}, in order), or the legacy deposit/balance pair. Each unpaid installment gets a pending payment (pay link, bank reconciliation); pending payments of the registration are replaced. Reminder emails go 7 days before and 3 days after each due date, cc formations@semisto.org. amount_euros is read like every typed amount (MontantSaisi: « 120,50 », « 1 234,56 »; two decimals at most), amount_cents must be a whole positive number, due_on an ISO date; a row left entirely blank is skipped. 422 invalid_payment_plan, with `field` = `installments.<0-based row>.amount|due_on` when one row does not read (unreadable, zero or negative, over 2 147 483 647 cents, bad date): nothing is saved. Read it with GET /payments/plans.",
                        "parameters" => [ id_param("participant_id", RECORDING_ID),
                                          param("installments", type: "array", items: { "type" => "object" },
                                                description: "[{ amount_cents | amount_euros, due_on (date), label }] in due order."),
                                          param("deposit_euros", type: "number"), param("deposit_due_on", format: "date"),
                                          param("balance_euros", type: "number"), param("balance_due_on", format: "date") ] },
            "delete" => { "summary" => "Remove the payment plan and its pending payments (paid ones stay paid) — PaymentPlan#remove!. 404 no_payment_plan.",
                          "parameters" => [ id_param("participant_id", RECORDING_ID) ] }
          },
          "/participants/{participant_id}/payment_plan/deliver" => {
            "post" => { "summary" => "Email the agreed payment plan to the participant (cc formations@semisto.org), logged in the training's email journal — PaymentPlan#deliver_to_participant!. 404 no_payment_plan; 422 no_email.",
                        "parameters" => [ id_param("participant_id", RECORDING_ID) ] }
          },
          "/participants/{participant_id}/payment_plan/installments/{id}/mark_paid" => {
            "post" => { "summary" => "Mark an installment paid (money received outside Terranova): its pending payment is cashed in for what remains due — PaymentInstallment#mark_paid!. 422 already_paid.",
                        "parameters" => [ id_param("participant_id", RECORDING_ID), id_param("id", "Installment id.") ] }
          },
          "/participants/{participant_id}/payment_plan/installments/{id}/unmark_paid" => {
            "post" => { "summary" => "Undo a manual « mark paid » (never a Stripe or bank-reconciled payment) — PaymentInstallment#unmark_paid!. 422 not_unmarkable.",
                        "parameters" => [ id_param("participant_id", RECORDING_ID), id_param("id", "Installment id.") ] }
          },
          "/participants/{id}/create_payment" => {
            "post" => { "summary" => "Create a pending payment for the amount still due (expected − paid), Participant#create_balance_payment!. 422 nothing_due; 422 pending_payment_exists when a payment link is already open, 422 payment_plan_exists when the registration has a payment plan (its installments carry their own links).",
                        "parameters" => [ participant ] }
          },
          "/participants/{id}/send_payment_link" => {
            "post" => { "summary" => "Email the contact the payment link of the latest pending payment, logged in the training's email journal — Participant#send_payment_link!. 422 no_pending_payment (nothing payable, or no email).",
                        "parameters" => [ participant ] }
          },
          "/participants/{id}/remind_deposit" => {
            "post" => { "summary" => "Send the deposit reminder now — Participant#remind_deposit!. 422 nothing_to_remind; 409 deposit_reminder_already_today (once per day).",
                        "parameters" => [ participant ] }
          },
          "/participants/{id}/resend_confirmation" => {
            "post" => { "summary" => "Resend the registration confirmation as is, logged as a manual send — Participant#resend_confirmation!. 422 no_email.",
                        "parameters" => [ participant ] }
          },
          "/participants/{id}/refund_payment" => {
            "post" => { "summary" => "Refund a PAID payment of this registration, in full, as the v1 registration form does: Payment#refund! (issued at Stripe when the payment went through Stripe, " \
                                     "or manual=true to record a refund already made from the bank). amount_cents is the amount the person confirmed: 409 amount_changed (with the payment's amount_cents) " \
                                     "when the payment no longer carries it; 422 amount_required without it. Replayed on an already refunded payment: 200 with already_refunded true, nothing done twice. " \
                                     "422 not_refundable (not paid, not via Stripe without manual, Stripe refused: a generic message, Stripe's own stays in the log) with message. 404 for a payment of another registration. " \
                                     "Screen session only: money leaves from the screen, a Bearer token gets 403 screen_only. " \
                                     "200 with payment {id, amount_cents, kind, kind_label, status, status_label, paid_at, refunded_at, stripe, refund}, already_refunded, money {expected_cents, paid_cents}.",
                        "parameters" => [ participant, param("payment_id", type: "integer", required: true),
                                          param("amount_cents", type: "integer", required: true, description: "The payment's full amount, as confirmed on screen."),
                                          param("manual", type: "boolean") ] }
          }
        }
      end

      # ── Les réglages de la formation (scope `projecto`, membres du projet) ─
      def self.training_settings
        project = id_param("project_id", "Id of an academy project the bearer is a member of.")
        {
          "/projects/{project_id}/training" => {
            "patch" => { "summary" => "Training settings of an academy project (type & location, status, prices, seats, registration mode, flags, facilitators, My Semisto access, checklist, album, debrief) — same fields as the « Réglages de la formation » screen. A blank type/location detaches it; a referential of another hub is refused (422).",
                         "parameters" => [ project,
                                           param("training_type_id", type: "integer"), param("training_location_id", type: "integer"),
                                           param("academy_status"),
                                           param("price_euros", type: "number", description: "Base price of the training — written on its FIRST tariff (created if missing), the one the public form bills."),
                                           param("deposit_euros", type: "number", description: "Deposit of the base price (first tariff)."),
                                           param("price_label", description: "Label of the base price on the public form (first tariff)."),
                                           param("vat_rate", type: "number"), param("max_participants", type: "integer"),
                                           param("registration_mode"), param("requires_accommodation", type: "boolean"),
                                           param("share_participant_directory", type: "boolean"),
                                           param("checklist", description: "One item per line; items already done stay done."),
                                           param("coordinator_note"), param("activity_feedback"), param("photo_album_url"),
                                           param("documents_sent", type: "boolean"), param("expenses_received", type: "boolean"),
                                           param("facilitator_ids[]", type: "array", items: { "type" => "integer" }, description: "Facilitators: contact ids of the hub (the Academy directory), not user ids."),
                                           param("access_contact_ids[]", type: "array", items: { "type" => "integer" }) ] }
          },
          "/projects/{project_id}/training/price_estimate" => {
            "get" => { "summary" => "Price calculator of the session (PriceEstimate): its own estimate, else the cost model of its training type (lodging nights taken from the séances), else blank preset lines. " \
                                    "Returns the inputs (lines, participants, margin_percent, source session|type|blank) AND the results, same figures as the screen: fixed_cents, variable_cents, cost_per_participant_cents, " \
                                    "total_cost_cents (fixed + per participant × participants), price_excl_vat_cents, price_incl_vat_cents (recommended, rounded to 5 €), practiced_price_incl_vat_cents (optional), selected_price_incl_vat_cents/selected_price_excl_vat_cents (practiced if set, else recommended), break_even_participants (at the selected price; null = never at this price), net_cents, actual_margin_percent. Amounts are excl. VAT.",
                       "parameters" => [ project ] },
            "patch" => { "summary" => "Save the price calculator of the session — Project#save_price_estimate!. The whole estimate is replaced by what is sent.",
                         "parameters" => [ project ] + price_estimate_fields },
            "delete" => { "summary" => "Forget the session's own estimate: it falls back to the cost model of its training type.",
                          "parameters" => [ project ] }
          },
          "/projects/{project_id}/training/price_estimate/apply" => {
            "post" => { "summary" => "Apply the calculated price: the rounded price incl. VAT becomes the base price of the session (its first tariff) and the session VAT rate becomes the estimate's — Project#apply_price_estimate!. 422 price_estimate_incomplete when the estimate gives no price (no cost or no target participants).",
                        "parameters" => [ project ] }
          },
          "/projects/{project_id}/budget_lines" => {
            "post" => { "summary" => "Add a planned cost to the session's budget: a line of its price calculator, with an optional category, supplier and date. A session that still follows its type's cost model gets its own copy. 201 budget_line; 422 invalid {messages, fields}; 403 read_only_project.",
                        "parameters" => [ project ] + budget_line_fields }
          },
          "/projects/{project_id}/budget_lines/{id}" => {
            "patch" => { "summary" => "Correct a planned cost: only the fields sent change. 422 invalid {messages, fields}; 404 when the line is gone.",
                         "parameters" => [ project, line_id ] + budget_line_fields },
            "delete" => { "summary" => "Remove a planned cost. The real expenses that pointed at it stay in Administratif and become unplanned. 204.",
                          "parameters" => [ project, line_id ] }
          },
          "/projects/{project_id}/program_items" => {
            "post" => { "summary" => "Add a moment to the programme of an Academy session. day and title are required. 201 program_item; 422 invalid {messages, fields}; 403 read_only_project.",
                        "parameters" => [ project ] + program_item_fields }
          },
          "/projects/{project_id}/program_items/{id}" => {
            "patch" => { "summary" => "Correct a moment of the programme: only the fields sent change. 422 invalid {messages, fields}.",
                         "parameters" => [ project, id_param ] + program_item_fields },
            "delete" => { "summary" => "Remove a moment from the programme. 204.", "parameters" => [ project, id_param ] }
          },
          "/projects/{project_id}/program" => {
            "patch" => { "summary" => "Show the programme to the participants in My Semisto, or hide it. Returns program {shared}.",
                         "parameters" => [ project, param("shared", type: "boolean", required: true) ] }
          },
          "/projects/{project_id}/program/move_day" => {
            "post" => { "summary" => "Move every moment of one day to another, when the dates of the session changed. Returns moved (how many).",
                        "parameters" => [ project, param("from", required: true, description: "YYYY-MM-DD"), param("to", required: true, description: "YYYY-MM-DD") ] }
          },
          "/projects/{project_id}/training/apply_template" => {
            "post" => { "summary" => "Pre-fill the training from its type's template (facilitators, default tariffs and packs) — Project#apply_template!, additive and idempotent. `applied` says whether anything changed.",
                        "parameters" => [ project ] }
          }
        }
      end

      def self.line_id = id_param("id").merge("schema" => { "type" => "string" }, "description" => "Id of the line, as GET /my/academy/sessions/{id}/budget gives it.")

      def self.budget_line_fields
        [ param("label"), param("per", enum: PriceEstimate::PER), param("quantity", description: "Decimal comma accepted."),
          param("unit_euros", description: "Euros excluding VAT, per unit; more than 0."), param("category"), param("supplier", description: "Free text."),
          param("supplier_contact_id", type: "integer", description: "Contact of the hub (administratio only, ignored otherwise)."),
          param("due_on", description: "YYYY-MM-DD; the forecast treasury counts the cost at that date.") ]
      end

      def self.program_item_fields
        [ param("day", description: "YYYY-MM-DD."), param("starts", description: "HH:MM; empty for the whole day."), param("ends", description: "HH:MM, after starts."),
          param("title"), param("details", description: "HTML."),
          param("facilitator_ids[]", type: "array", items: { "type" => "integer" }, description: "Contact ids of the hub.") ]
      end

      private_class_method :line_id, :budget_line_fields, :program_item_fields, :param, :id_param, :referentials, :training_tool, :participants, :training_settings
    end
  end
end
