class OpenapiGenerator
  module Paths
    # 2026-11-03 — les missions des Food Forest Heroes. 2026-11-04, étape 10
    # (ISC-1611) : l'API complète, les gestes de l'écran avec ses gardes.
    # Routé dans `config/routes.rb` (namespace api/v1).
    module Missions
      def self.paths
        {
          "/missions" => {
            "get" => { "summary" => "The Food Forest Heroes volunteer missions of the token's hub, first steps first then newest, " \
                                    "as members see them in My Semisto: open, filled and completed ones; a hub admin may also " \
                                    "ask status=archived or status=proposed. duration_kind is one_off (dates) or role " \
                                    "(open-ended); hours_envelope is per month for a role, in total for a one_off. q searches " \
                                    "title, description and place (every word, accents ignored); category filters by work " \
                                    "area. limit (default 50, max 100) and offset page it. 403 not_a_member for an account " \
                                    "without a member record.",
                       "parameters" => [ query("q"), query("category", enum: Mission::CATEGORIES),
                                         query("status", enum: Mission::STATUSES),
                                         query("limit", type: "integer"), query("offset", type: "integer") ] },
            "post" => { "summary" => "A hub admin publishes a mission (same fields as PATCH /missions/{id}; status defaults to " \
                                     "open, and members following its work area are emailed). Any other member proposes an " \
                                     "idea instead (title, description, category, duration_kind): it is created as proposed " \
                                     "and the hub admins are emailed. 201 with the mission; 422 invalid with messages.",
                        "requestBody" => body(%w[title description_html status duration_kind starts_on ends_on places hours_envelope
                                                 category location_kind location first_step referent_id default_referent]) }
          },
          "/missions/{id}" => {
            "get" => { "summary" => "One mission: the list fields plus description_html, description_text, outcomes " \
                                    "(achieved_at when reached), optional impact indicators (value, target, unit), category_label, " \
                                    "the crest (écusson) and captioned photos as file blocks {filename, content_type, byte_size, " \
                                    "checksum, download_url, expires_at} (signed URL, 30 min, no token), the members' « Ça m'intéresse » " \
                                    "with their note, the team (live Heroes), past " \
                                    "Heroes (a removal reads as a handover and its reason is shown to hub admins only), the " \
                                    "monthly updates, votes_count and voted for a member's proposal. 404 for an archived " \
                                    "mission unless the bearer administers the hub. To make an A3 poster, fetch the cover " \
                                    "(photos[0]) and the crest, link a QR code to `url`, and follow the Semisto Design System." },
            "patch" => { "summary" => "Hub admins only: update a mission by present key (title, description or description_html, " \
                                      "status, duration_kind, starts_on, ends_on, places, hours_envelope, category, location_kind, " \
                                      "location, first_step, referent_id). Without a referent, a published mission gets the hub's default referent; " \
                                      "default_referent: true makes this mission's referent the hub default. outcomes [{id?, title, achieved}], indicators " \
                                      "[{id?, name, unit, target, value}] and photos [{id?, caption, image}] replace the whole " \
                                      "list: keep a row's id to keep it; a new photo's image is a signed_id from /direct_uploads. " \
                                      "422 invalid with messages.",
                         "requestBody" => body(%w[title description_html status duration_kind starts_on ends_on places hours_envelope
                                                  category location_kind location first_step referent_id default_referent]) }
          },
          "/missions/{id}/interest" => {
            "post" => { "summary" => "Raise my hand for an open mission (« Ça m'intéresse »), with an optional note. Counts " \
                                     "towards the Welcome Day quest; the mission's referent (else the hub admins) is emailed. 422 mission_not_open.", "requestBody" => body(%w[note]) },
            "delete" => { "summary" => "Lower my hand. 204." }
          },
          "/missions/{id}/updates" => {
            "post" => { "summary" => "Post the month's news of a mission (body_html, optional photo as a signed_id): a live " \
                                     "Hero, the referent or a hub admin. 403 not_a_hero otherwise.", "requestBody" => body(%w[body_html photo]) }
          },
          "/missions/{id}/vote" => {
            "post" => { "summary" => "Support (+1) a mission proposed by a member. 422 not_a_proposal." },
            "delete" => { "summary" => "Withdraw my support. 204." }
          },
          "/missions/{id}/thanks" => {
            "post" => { "summary" => "Thank a live Hero of the mission (to_member_id, note up to 280 characters). 404 not_a_hero.",
                        "requestBody" => body(%w[to_member_id note]) }
          },
          "/missions/{id}/complete" => {
            "post" => { "summary" => "Hub admins only: declare the mission accomplished; every live Hero gets a thank-you email." }
          },
          "/missions/{id}/accept" => {
            "post" => { "summary" => "Hub admins only: accept a member's proposal (it becomes open; the proposer is emailed; " \
                                     "members following its work area get an alert). Optional note.", "requestBody" => body(%w[note]) }
          },
          "/missions/{id}/decline" => {
            "post" => { "summary" => "Hub admins only: decline a proposal (archived) with a note for the proposer.",
                        "requestBody" => body(%w[note]) }
          },
          "/my/heroes" => {
            "get" => { "summary" => "My own Food Forest Heroes journey: level (graine, pousse, jeune_arbre, arbre, foret; from " \
                                    "presence and missions lived, never hours), next_level, months_present, missions_lived, " \
                                    "sown_months, badges, missions lived, thanks received and my positioning." }
          },
          "/my/heroes/positioning" => {
            "patch" => { "summary" => "Update my positioning by present key: path (#{HeroProfile::PATHS.join(", ")}), chantiers " \
                                      "(up to 3 of #{HeroProfile::CHANTIERS.join(", ")}), time (#{HeroProfile::TIMES.join(", ")}), " \
                                      "duration (#{HeroProfile::DURATIONS.join(", ")}), location, profession, attracted, " \
                                      "contributions, message, hero_alerts (email me when a mission opens in my chantiers). " \
                                      "422 too_many_chantiers.",
                         "requestBody" => body(%w[path chantiers time duration location profession attracted contributions message hero_alerts]) }
          }
        }
      end

      def self.schemas
        int = { "type" => "integer" }
        str = { "type" => "string" }
        nstr = { "type" => "string", "nullable" => true }
        num = { "type" => "number", "nullable" => true }
        date = { "type" => "string", "format" => "date", "nullable" => true }
        time = { "type" => "string", "format" => "date-time", "nullable" => true }
        person = { "type" => "object", "properties" => { "id" => int, "name" => str } }
        {
          "Mission" => {
            "type" => "object",
            "properties" => {
              "id" => int, "title" => str, "status" => { "type" => "string", "enum" => Mission::STATUSES },
              "category" => { "type" => "string", "enum" => Mission::CATEGORIES, "nullable" => true },
              "duration_kind" => { "type" => "string", "enum" => Mission::DURATION_KINDS }, "starts_on" => date, "ends_on" => date,
              "places" => int, "hours_envelope" => num,
              "location_kind" => { "type" => "string", "enum" => Mission::LOCATION_KINDS }, "location" => nstr,
              "first_step" => { "type" => "boolean" }, "referent" => person.merge("nullable" => true),
              "interested_count" => int, "published_at" => time, "completed_at" => time, "url" => str,
              "description_html" => str, "description_text" => str,
              "outcomes" => { "type" => "array", "items" => { "type" => "object", "properties" => { "id" => int, "title" => str, "achieved_at" => time } } },
              "indicators" => { "type" => "array", "items" => { "type" => "object", "properties" => {
                "id" => int, "name" => str, "unit" => nstr, "target" => num, "value" => { "type" => "number" } } } },
              "photos" => { "type" => "array", "items" => { "type" => "object", "properties" => { "id" => int, "caption" => nstr } } },
              "interests" => { "type" => "array", "items" => { "type" => "object", "properties" => {
                "member" => person, "note" => nstr, "created_at" => time } } }
            }
          }
        }
      end

      def self.body(fields)
        { "content" => { "application/json" => { "schema" => { "type" => "object",
          "properties" => fields.to_h { [ _1, {} ] } } } } }
      end

      def self.query(name, type: "string", required: false, **schema)
        { "name" => name, "in" => "query", "required" => required, "schema" => { "type" => type, **schema } }
      end
    end
  end
end
