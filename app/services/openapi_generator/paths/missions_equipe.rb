class OpenapiGenerator
  module Paths
    # v2 : la coordination d'une mission des Food Forest Heroes dans l'Espace
    # Membre (créer, corriger, trancher une idée, l'équipe, les heures). Routé
    # dans `config/routes.rb` (namespace api/v1), contrôleurs
    # `MyMissionAdminController` et `MyMissionTeamController`.
    module MissionsEquipe
      ID = [ { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ].freeze
      SCREEN = " Needs the screen session (403 screen_only for a Bearer token). 403 impersonation_refused while impersonating."
      ADMIN = " Hub admins only (404 otherwise). Same origin for a session. 403 impersonation_refused while impersonating."

      def self.body(fields)
        { "content" => { "application/json" => { "schema" => { "type" => "object", "properties" => fields.to_h { [ _1, {} ] } } } } }
      end

      def self.paths
        {
          "/my/missions/hero-month" => {
            "get" => { "summary" => "Vote for the Hero of the month (v1 /my/missions/hero-du-mois): hero_month {hub, hubs, title, intro, open (the 1st to the 7th), can_vote, rules, " \
                                    "candidates [{id, name, initials, avatar_url, you, voted}] (those who sowed last month, only while open), winners (from the 8th), rules, no_candidates, winner_hint, no_winner, next_vote}. " \
                                    "hub_id picks one of MY hubs (else the first by name); 404 without any. Nobody sees who another voted for. Readable while impersonating.",
                       "parameters" => [ { "name" => "hub_id", "in" => "query", "required" => false, "schema" => { "type" => "integer" } } ] },
            "post" => { "summary" => "Cast, or change, my one vote (v1 HeroesTogetherController#vote_hero_month). Body {hub_id, candidate_id}. 422 vote_closed (outside the 1st to the 7th, " \
                                     "or not someone who sowed last month), 422 vote_self (never for oneself). 404 for a hub that is not mine. Same origin for a session. " \
                                     "403 impersonation_refused while impersonating. Returns hero_month and notice.",
                        "requestBody" => body(%w[hub_id candidate_id]) }
          },
          "/my/missions/welcome" => { "get" => {
            "summary" => "The Welcome Day quest, for hub admins (v1 /my/missions/welcome; 404 for anyone else): welcome_day {q, title, intro, search, met_button, badge_name, " \
                         "members [{id, name, initials, avatar_url, complete, can_meet, steps [{key profile|interest|met, label, done}]}]} " \
                         "for the association members of my admin hubs (max 300), those who started without finishing first. q searches the name (accents ignored). Readable while impersonating.",
            "parameters" => [ { "name" => "q", "in" => "query", "required" => false, "schema" => { "type" => "string" } } ]
          } },
          "/my/missions/welcome/{member_id}/met" => { "post" => {
            "summary" => "Tick « A rencontré l'équipe » for a member (v1 WelcomeQuestController#met); the Semeur badge falls when the two other steps are done, once. " \
                         "Hub admins only (404 otherwise, or for a member outside my hubs). Needs the screen session (403 screen_only for a Bearer token). Same origin for a session. " \
                         "403 impersonation_refused while impersonating. Optional q keeps the search. Returns welcome_day and notice.",
            "parameters" => [ { "name" => "member_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
          } },
          "/my/missions/new/form" => { "get" => {
            "summary" => "The new-mission form (v1 /my/missions/new), hub admins only (404 otherwise): mission_form {mission (defaults: places 1, the hub's " \
                         "default referent), hubs [{id, name}] (the hubs I administer), candidates [{id, name, hub_id}] (referents: the hub's members), " \
                         "default_referents {hub_id => person or null}, statuses, categories, duration_kinds, location_kinds [{key, label}], limits}."
          } },
          "/my/missions/{id}/form" => { "get" => {
            "summary" => "The edit form of a mission (v1 /my/missions/{id}/edit), hub admins only (404 otherwise). Same mission_form as /my/missions/new/form, " \
                         "with the mission's values: description_html, outcomes [{id, title, achieved}], indicators [{id, name, unit, target, value}], photos [{id, caption, url}].",
            "parameters" => ID
          } },
          "/my/missions" => { "post" => {
            "summary" => "Publish a mission (v1 MissionsController#create)." + ADMIN + " Body {mission {title, description_html, status, category, duration_kind, " \
                         "starts_on, ends_on, places, hours_envelope, location_kind, location, first_step, referent_id, hub_id (one I administer, else the first), " \
                         "outcomes [{id?, title, achieved}], indicators [{id?, name, unit, target, value}], photos [{id?, caption, image (a signed_id of /direct_uploads)}]}, " \
                         "default_referent}. A list sent replaces the whole list (a row keeps its id to stay). 201 with member_mission and notice; " \
                         "422 invalid with message and fields {attribute => message}. Needs the screen session (403 screen_only for a Bearer token).",
            "requestBody" => body(%w[mission default_referent])
          } },
          "/my/missions/{id}" => { "patch" => {
            "summary" => "Correct a mission (v1 MissionsController#update)." + ADMIN + " Same body as POST /my/missions. Needs the screen session (403 screen_only for a Bearer token). Returns member_mission and notice; 422 invalid.",
            "parameters" => ID, "requestBody" => body(%w[mission default_referent])
          } },
          "/my/missions/{id}/accept" => { "post" => {
            "summary" => "Accept a proposed idea (v1 MissionProposalsController#accept): it becomes an open mission and its author is emailed, with an optional note (2000 chars)." \
                         + ADMIN + " Needs the screen session (403 screen_only for a Bearer token). 422 not_a_proposal once decided. Returns member_mission and notice.",
            "parameters" => ID, "requestBody" => body(%w[note])
          } },
          "/my/missions/{id}/decline" => { "post" => {
            "summary" => "Decline a proposed idea (v1 MissionProposalsController#decline): it is archived with a word for its author, who is emailed." \
                         + ADMIN + " Needs the screen session (403 screen_only for a Bearer token). 422 not_a_proposal once decided. Returns member_mission and notice.",
            "parameters" => ID, "requestBody" => body(%w[note])
          } },
          "/my/missions/{id}/team" => { "get" => {
            "summary" => "What the management screen of a mission reads (hub admin or the mission's referent, 404 otherwise): mission_team {mission {id, title, role, project}, " \
                         "admin, can_review, places, free_places, team [{id, status, member}], and for an admin candidates [person] (those who raised their hand first) and " \
                         "projects [{id, name}], and for an admin or referent hours {envelope, envelope_label, only_enlarge, flags [{id, who, line, own, own_text}]}}.",
            "parameters" => ID
          } },
          "/my/missions/{id}/assignments" => { "post" => {
            "summary" => "Entrust the mission to a member (v1 MissionTeamController#assign): the person gets an email, joins the project to log hours, and the mission becomes " \
                         "filled when the last place is taken. Body {member_id}. 422 member_required or invalid." + ADMIN + " Needs the screen session (403 screen_only for a Bearer token)." \
                         " 201 with member_mission, mission_team and notice.",
            "parameters" => ID, "requestBody" => body(%w[member_id])
          } },
          "/my/missions/{id}/assignments/{assignment_id}" => { "delete" => {
            "summary" => "Withdraw a call not yet accepted (v1 MissionTeamController#unassign); no trace is kept. 404 for an accepted Hero (the leaving of a Hero stays in v1)." + ADMIN,
            "parameters" => ID + [ { "name" => "assignment_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
          } },
          "/my/missions/{id}/engagement" => {
            "get" => {
              "summary" => "The organisation note of a mission entrusted to ME (v1 /my/missions/{id}/engagement; law of 3 July 2005): engagement {mission, title, intro, " \
                           "note_title, note [{title, text}], tick, state pending|active, accepted}. 404 without a live assignment. Readable while impersonating.",
              "parameters" => ID
            },
            "post" => {
              "summary" => "Accept my engagement (v1 MissionTeamController#accept): body {engagement: true}, else 422 engagement_required. I become a Hero and join the mission's project." \
                           " Legally binding (law of 3 July 2005): needs the screen session (403 screen_only for a Bearer token). Same origin for a session. 403 impersonation_refused while impersonating. Returns member_mission, mission_team and notice.",
              "parameters" => ID, "requestBody" => body(%w[engagement])
            }
          },
          "/my/missions/{id}/project" => { "post" => {
            "summary" => "Link a project of the hub to the mission, or create it in one click (v1 MissionTeamController#link_project): body {project_id} or {create: true}. " \
                         "The live Heroes are invited to the project (people without an account by email). 422 project_missing." + ADMIN + " Needs the screen session (403 screen_only for a Bearer token).",
            "parameters" => ID, "requestBody" => body(%w[project_id create])
          } },
          "/my/missions/{id}/flags/{flag_id}/clear" => { "post" => {
            "summary" => "Say ok to hours beyond the planned time (v1 MissionTeamController#clear_flag): a held mission_envelope line of this mission, for the referent or a hub admin. " \
                         "Nobody reviews their own hours: 403 own_flag when the line is the reader's own (even as referent, hub admin or while impersonating). 404 otherwise." + SCREEN,
            "parameters" => ID + [ { "name" => "flag_id", "in" => "path", "required" => true, "schema" => { "type" => "integer" } } ]
          } },
          "/my/missions/{id}/envelope" => { "patch" => {
            "summary" => "Set the planned hours of a mission (v1 MissionTeamController#envelope), body {hours_envelope}: a hub admin sets it freely, the referent may only enlarge " \
                         "(422 only_enlarge). 404 for anyone else. The one who enlarges does not clear their own held hours (SemosFlag)." + SCREEN,
            "parameters" => ID, "requestBody" => body(%w[hours_envelope])
          } }
        }
      end
    end
  end
end
