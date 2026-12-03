require "test_helper"

# Parité interface ↔ API — domaine « reglages » (MCP, 2026-10-05).
#
# Les Paramètres du hub, Mon compte, la relecture de Nova dans Planto, le
# vocabulaire du Builder et la relance d'une transcription. Chaque test vérifie
# l'EFFET EN BASE du geste (c'est la même méthode de modèle que l'écran) et au
# moins un REFUS : admin du hub, scope, isolation hub ou 404.
class ApiPariteReglagesTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  # Hors de la période calme d'avant-rentrée (ISC-614) : l'invitation part.
  APRES = Date.new(2026, 9, 10)

  teardown { regeler_les_plantes! }

  setup do
    @hub = hubs(:wallonie)
    @autre_hub = hubs(:catalunya)
    @admin = users(:one)
    @membre = users(:two)
    @auth = bearer(@admin, @hub)
    @auth_membre = bearer(@membre, @hub)
  end

  def bearer(user, hub, scopes: nil)
    attrs = { user: user, hub: hub, name: "parite-#{SecureRandom.hex(3)}" }
    attrs[:scopes] = scopes if scopes
    { "Authorization" => "Bearer #{ApiToken.create!(**attrs).raw_token}" }
  end

  def json = JSON.parse(response.body)
  def error_code = json.dig("error", "code")

  # ── Paramètres du hub : réglages simples ────────────────────────────────────

  test "GET /hub_settings relit les réglages ; un simple membre est refusé" do
    get "/api/v1/hub_settings", headers: @auth
    assert_response :success
    assert_equal "fr", json.dig("hub_settings", "default_locale")
    assert_includes json["hub_settings"].keys, "message_categories"

    get "/api/v1/hub_settings", headers: @auth_membre
    assert_response :forbidden
    assert_equal "forbidden", error_code
  end

  test "PATCH locale : langue livrée seulement" do
    patch "/api/v1/hub_settings/locale", headers: @auth, params: { default_locale: "en" }, as: :json
    assert_response :success
    assert_equal "en", @hub.reload.default_locale

    patch "/api/v1/hub_settings/locale", headers: @auth, params: { default_locale: "xx" }, as: :json
    assert_response :unprocessable_content
    assert_equal "invalid_locale", error_code
    assert_equal "en", @hub.reload.default_locale

    patch "/api/v1/hub_settings/locale", headers: @auth_membre, params: { default_locale: "fr" }, as: :json
    assert_response :forbidden
    assert_equal "en", @hub.reload.default_locale
  end

  test "PATCH finances : seules les clés envoyées bougent" do
    patch "/api/v1/hub_settings/finances", headers: @auth,
          params: { safety_months: "6", reference_hourly_rate_euros: "85,50" }, as: :json
    assert_response :success
    assert_equal 6.0, Financio::Settings.safety_months(@hub.reload)
    assert_equal 8550, Financio::Settings.reference_hourly_rate_cents(@hub)

    patch "/api/v1/hub_settings/finances", headers: @auth, params: { safety_months: "4" }, as: :json
    assert_equal 8550, Financio::Settings.reference_hourly_rate_cents(@hub.reload), "le taux n'a pas été envoyé"

    patch "/api/v1/hub_settings/finances", headers: @auth_membre, params: { safety_months: "12" }, as: :json
    assert_response :forbidden
    assert_equal 4.0, Financio::Settings.safety_months(@hub.reload)
  end

  test "PATCH fiscality : taux de TVA et tarif kilométrique" do
    patch "/api/v1/hub_settings/fiscality", headers: @auth,
          params: { vat_rates_text: "0, 6, 21", mileage_rate_euros: "0,45" }, as: :json
    assert_response :success
    assert_equal %w[0 6 21], @hub.reload.vat_rates
    assert_equal 45, @hub.mileage_rate_cents

    patch "/api/v1/hub_settings/fiscality", headers: @auth_membre, params: { vat_rates_text: "0" }, as: :json
    assert_response :forbidden
    assert_equal %w[0 6 21], @hub.reload.vat_rates
  end

  test "PATCH google_calendar et welcome_screen : les deux interrupteurs" do
    patch "/api/v1/hub_settings/google_calendar", headers: @auth, params: { enabled: true }, as: :json
    assert_response :success
    assert GoogleCalendarSync.enabled?(@hub.reload)
    patch "/api/v1/hub_settings/google_calendar", headers: @auth, params: { enabled: false }, as: :json
    assert_not GoogleCalendarSync.enabled?(@hub.reload)

    patch "/api/v1/hub_settings/welcome_screen", headers: @auth, params: { enabled: true }, as: :json
    assert_response :success
    assert WelcomeScreen.enabled?(@hub.reload)

    patch "/api/v1/hub_settings/welcome_screen", headers: @auth_membre, params: { enabled: false }, as: :json
    assert_response :forbidden
    assert WelcomeScreen.enabled?(@hub.reload)
  end

  test "PUT/DELETE message_categories : remplacement en bloc, puis retour aux défauts" do
    put "/api/v1/hub_settings/message_categories", headers: @auth,
        params: { categories: [ { name: "Annonce", emoji: "📣" }, { name: "" }, { name: "Question" } ] }, as: :json
    assert_response :success
    assert_equal %w[Annonce Question], @hub.reload.default_message_categories.map { |c| c["name"] }

    delete "/api/v1/hub_settings/message_categories", headers: @auth
    assert_response :success
    assert_empty @hub.reload.default_message_categories

    put "/api/v1/hub_settings/message_categories", headers: @auth_membre,
        params: { categories: [ { name: "X" } ] }, as: :json
    assert_response :forbidden
    assert_empty @hub.reload.default_message_categories
  end

  # ── Outils ──────────────────────────────────────────────────────────────────

  test "outils : renommer, désactiver, réactiver ; un type inconnu est un 422 nommé" do
    kind = Tool.togglable_kinds.first

    patch "/api/v1/hub_settings/tools/#{kind}", headers: @auth, params: { name: "Notre outil" }, as: :json
    assert_response :success
    assert_equal "Notre outil", @hub.reload.tool_name_for(kind)

    patch "/api/v1/hub_settings/tools/#{kind}/toggle", headers: @auth, params: { enabled: false }, as: :json
    assert_response :success
    assert @hub.reload.tool_disabled?(kind)
    patch "/api/v1/hub_settings/tools/#{kind}/toggle", headers: @auth, params: { enabled: true }, as: :json
    assert_not @hub.reload.tool_disabled?(kind)

    patch "/api/v1/hub_settings/tools/palette_inexistante/toggle", headers: @auth, params: { enabled: false }, as: :json
    assert_response :unprocessable_content
    assert_equal "unknown_tool_kind", error_code

    get "/api/v1/hub_settings/tools", headers: @auth
    assert_response :success
    assert_equal Tool::KINDS.size, json["tools"].size

    patch "/api/v1/hub_settings/tools/#{kind}", headers: @auth_membre, params: { name: "Piraté" }, as: :json
    assert_response :forbidden
    assert_equal "Notre outil", @hub.reload.tool_name_for(kind)
  end

  # ── Personnes ───────────────────────────────────────────────────────────────

  test "inviter : le compte naît, rejoint le hub et reçoit son invitation" do
    travel_to APRES do
      assert_enqueued_emails 1 do
        assert_difference -> { User.count }, 1 do
          post "/api/v1/hub_settings/people", headers: @auth, as: :json, params: {
            invitees: [ { first_name: "Anne", last_name: "Dubois", email_address: "Anne@Example.com" } ],
            role: "member", note: "Bienvenue"
          }
        end
      end
    end
    assert_response :created
    anne = User.find_by!(email_address: "anne@example.com")
    assert_equal "Anne", anne.first_name
    assert_equal "member", @hub.memberships.find_by!(user: anne).role
    assert_equal [ anne.id ], json["invited"].map { |u| u["id"] }

    post "/api/v1/hub_settings/people", headers: @auth, as: :json, params: { invitees: [ { email_address: "" } ] }
    assert_response :unprocessable_content
    assert_equal "none_invited", error_code

    post "/api/v1/hub_settings/people", headers: @auth_membre, as: :json,
         params: { invitees: [ { email_address: "pirate@example.com" } ] }
    assert_response :forbidden
    assert_nil User.find_by(email_address: "pirate@example.com")
  end

  test "rôle et retrait d'une personne ; le dernier admin ne part pas" do
    membre = memberships(:two_wallonie)

    patch "/api/v1/hub_settings/people/#{membre.id}/role", headers: @auth, params: { role: "admin" }, as: :json
    assert_response :success
    assert_equal "admin", membre.reload.role

    patch "/api/v1/hub_settings/people/#{membre.id}/role", headers: @auth, params: { role: "chef" }, as: :json
    assert_response :unprocessable_content
    assert_equal "invalid_role", error_code
    assert_equal "admin", membre.reload.role

    membre.update_column(:role, "member")
    delete "/api/v1/hub_settings/people/#{membre.id}", headers: @auth
    assert_response :no_content
    assert_not @hub.memberships.exists?(id: membre.id)

    seul_admin = memberships(:one_wallonie)
    delete "/api/v1/hub_settings/people/#{seul_admin.id}", headers: @auth
    assert_response :unprocessable_content
    assert_equal "last_admin", error_code
    assert @hub.memberships.exists?(id: seul_admin.id)
  end

  test "une adhésion d'un autre hub est un 404" do
    ailleurs = memberships(:one_catalunya)
    patch "/api/v1/hub_settings/people/#{ailleurs.id}/role", headers: @auth, params: { role: "member" }, as: :json
    assert_response :not_found
    assert_equal "admin", ailleurs.reload.role
  end

  test "affecter des membres à des projets actifs du hub, et seulement à eux" do
    projet = Project.create!(hub: @hub, name: "Chantier sud", kind: "circle", creator: @admin)
    etranger = Project.create!(hub: @autre_hub, name: "Fuera", kind: "circle", creator: @admin)

    post "/api/v1/hub_settings/invitation_assignments", headers: @auth, as: :json,
         params: { user_ids: [ @membre.id ], project_ids: [ projet.id, etranger.id ] }
    assert_response :created
    assert projet.project_memberships.exists?(user: @membre)
    assert_not etranger.project_memberships.exists?(user: @membre)
    assert_equal [ projet.id ], json["project_ids"]

    post "/api/v1/hub_settings/invitation_assignments", headers: @auth_membre, as: :json,
         params: { user_ids: [ @membre.id ], project_ids: [ projet.id ] }
    assert_response :forbidden
  end

  test "réassignation : on voit combien, puis une demande invalide est un 422 nommé" do
    get "/api/v1/hub_settings/reassignments/preview", headers: @auth, params: { person_id: @membre.id }
    assert_response :success
    assert_equal %w[Card Todo], json["counts"].keys.sort

    post "/api/v1/hub_settings/reassignments", headers: @auth, as: :json,
         params: { person_id: @membre.id, mass_action: "unassign" }
    assert_response :success
    assert_equal 0, json["total"]

    post "/api/v1/hub_settings/reassignments", headers: @auth, as: :json,
         params: { person_id: @membre.id, mass_action: "reassign" }
    assert_response :unprocessable_content
    assert_equal "invalid_reassignment", error_code

    post "/api/v1/hub_settings/reassignments", headers: @auth_membre, as: :json,
         params: { person_id: @admin.id, mass_action: "unassign" }
    assert_response :forbidden
  end

  # ── Groupes ─────────────────────────────────────────────────────────────────

  test "groupes : créer, renommer, ajouter un lot, retirer, supprimer" do
    post "/api/v1/hub_settings/groups", headers: @auth, params: { name: "Cercle Design" }, as: :json
    assert_response :created
    groupe = @hub.groups.find_by!(name: "Cercle Design")

    patch "/api/v1/hub_settings/groups/#{groupe.id}", headers: @auth, params: { name: "Cercle Conception" }, as: :json
    assert_response :success
    assert_equal "Cercle Conception", groupe.reload.name

    post "/api/v1/hub_settings/groups/#{groupe.id}/members", headers: @auth, as: :json,
         params: { user_ids: [ @membre.id, 999_999 ] }
    assert_response :success
    assert_equal [ @membre.id ], groupe.reload.user_ids
    assert_equal [ "999999" ], json["unknown"], "pas de tout-ou-rien : l'inconnu est NOMMÉ"

    delete "/api/v1/hub_settings/groups/#{groupe.id}/members/#{@membre.id}", headers: @auth
    assert_response :no_content
    assert_empty groupe.reload.user_ids

    delete "/api/v1/hub_settings/groups/#{groupe.id}", headers: @auth
    assert_response :no_content
    assert_not Group.exists?(groupe.id)
  end

  test "groupes : un groupe d'un autre hub est un 404, un membre est refusé" do
    etranger = @autre_hub.groups.create!(name: "Grupo")
    patch "/api/v1/hub_settings/groups/#{etranger.id}", headers: @auth, params: { name: "Pris" }, as: :json
    assert_response :not_found
    assert_equal "Grupo", etranger.reload.name

    post "/api/v1/hub_settings/groups", headers: @auth_membre, params: { name: "Pirate" }, as: :json
    assert_response :forbidden
    assert_not @hub.groups.exists?(name: "Pirate")
  end

  # ── Pôles et catégories ─────────────────────────────────────────────────────

  test "pôles : ajout en bas de liste, renommage, désactivation" do
    post "/api/v1/hub_settings/poles", headers: @auth, params: { label: "Pépinière" }, as: :json
    assert_response :created
    pole = @hub.poles.find(json.dig("pole", "id"))
    assert pole.enabled

    patch "/api/v1/hub_settings/poles/#{pole.id}", headers: @auth, params: { label: "Nurserie", enabled: false }, as: :json
    assert_response :success
    assert_equal "Nurserie", pole.reload.label
    assert_not pole.enabled

    post "/api/v1/hub_settings/poles", headers: @auth_membre, params: { label: "Pirate" }, as: :json
    assert_response :forbidden
    assert_not @hub.poles.exists?(label: "Pirate")
  end

  test "catégories de saisie : ajout (both par défaut), modification, lecture" do
    post "/api/v1/hub_settings/finance_categories", headers: @auth, params: { label: "Matériel" }, as: :json
    assert_response :created
    categorie = @hub.finance_categories.find(json.dig("finance_category", "id"))
    assert_equal "both", categorie.kind

    patch "/api/v1/hub_settings/finance_categories/#{categorie.id}", headers: @auth,
          params: { kind: "expense", enabled: false }, as: :json
    assert_response :success
    assert_equal "expense", categorie.reload.kind
    assert_not categorie.enabled

    get "/api/v1/hub_settings/finance_categories", headers: @auth
    assert_includes json["finance_categories"].map { |c| c["label"] }, "Matériel"

    post "/api/v1/hub_settings/finance_categories", headers: @auth_membre, params: { label: "Pirate" }, as: :json
    assert_response :forbidden
  end

  # ── Modèles ─────────────────────────────────────────────────────────────────

  test "modèles de projet : créer, renommer, dupliquer, archiver, restaurer" do
    post "/api/v1/hub_settings/templates", headers: @auth, params: { name: "Plantation" }, as: :json
    assert_response :created
    modele = @hub.projects.find(json.dig("template", "id"))
    assert modele.is_template
    assert modele.project_memberships.exists?(user: @admin)

    patch "/api/v1/hub_settings/templates/#{modele.id}", headers: @auth, params: { name: "Plantation d'automne" }, as: :json
    assert_equal "Plantation d'automne", modele.reload.name

    assert_difference -> { @hub.projects.where(is_template: true).count }, 1 do
      post "/api/v1/hub_settings/templates/#{modele.id}/duplicate", headers: @auth
    end
    assert_response :created

    post "/api/v1/hub_settings/templates/#{modele.id}/archive", headers: @auth
    assert_equal "archived", modele.reload.status
    post "/api/v1/hub_settings/templates/#{modele.id}/restore", headers: @auth
    assert_equal "active", modele.reload.status

    projet = Project.create!(hub: @hub, name: "Pas un modèle", kind: "circle", creator: @admin)
    post "/api/v1/hub_settings/templates/#{projet.id}/archive", headers: @auth
    assert_response :not_found
    assert_equal "active", projet.reload.status
  end

  test "modèles de liste : les tâches s'écrivent en bloc, avec leurs décalages" do
    post "/api/v1/hub_settings/todolist_templates", headers: @auth, as: :json,
         params: { name: "Plantation", items: "Commander les plants | J-7\nPlanter | J\nArroser" }
    assert_response :created
    modele = @hub.todolist_templates.find(json.dig("todolist_template", "id"))
    assert_equal [ [ "Commander les plants", -7 ], [ "Planter", 0 ], [ "Arroser", nil ] ],
                 modele.items.map { |i| [ i.title, i.due_offset_days ] }

    patch "/api/v1/hub_settings/todolist_templates/#{modele.id}", headers: @auth, as: :json,
          params: { name: "Plantation v2", items: "Planter | J+1" }
    assert_response :success
    assert_equal "Plantation v2", modele.reload.name
    assert_equal [ "Planter" ], modele.items.map(&:title)

    delete "/api/v1/hub_settings/todolist_templates/#{modele.id}", headers: @auth_membre
    assert_response :forbidden
    delete "/api/v1/hub_settings/todolist_templates/#{modele.id}", headers: @auth
    assert_response :no_content
    assert_not TodolistTemplate.exists?(modele.id)
  end

  # ── Corbeille ───────────────────────────────────────────────────────────────

  test "corbeille : un projet jeté se relit et se restaure" do
    projet = Project.create!(hub: @hub, name: "Jeté", kind: "circle", creator: @admin)
    projet.trash!

    get "/api/v1/hub_settings/trash/projects", headers: @auth
    assert_response :success
    assert_includes json["projects"].map { |p| p["id"] }, projet.id

    post "/api/v1/hub_settings/trash/projects/#{projet.id}/restore", headers: @auth_membre
    assert_response :forbidden
    assert_equal "trashed", projet.reload.status

    post "/api/v1/hub_settings/trash/projects/#{projet.id}/restore", headers: @auth
    assert_response :success
    assert_equal "active", projet.reload.status
    assert_nil projet.trashed_at
  end

  # ── Nova ────────────────────────────────────────────────────────────────────

  test "mémoire d'équipe : valider par l'API un savoir proposé par Nova" do
    skill = @hub.nova_skills.create!(title: "Tarif régie", body: "80 €/h", pending: true, enabled: false)
    get "/api/v1/hub_settings/nova_skills", headers: @auth
    assert json["nova_skills"].find { |s| s["id"] == skill.id }["pending"]

    patch "/api/v1/hub_settings/nova_skills/#{skill.id}/approve", headers: @auth_membre
    assert_response :forbidden
    patch "/api/v1/hub_settings/nova_skills/#{skill.id}/approve", headers: @auth
    assert_response :success
    assert skill.reload.enabled
    assert_not json.dig("nova_skill", "pending")
  end

  test "savoirs de Nova : créer, corriger, couper, retirer ; un savoir global est intouchable" do
    post "/api/v1/hub_settings/nova_skills", headers: @auth, as: :json,
         params: { title: "Tarifs pépinière", body: "Un arbre : 25 €." }
    assert_response :created
    savoir = @hub.nova_skills.find(json.dig("nova_skill", "id"))
    assert_equal "Un arbre : 25 €.", savoir.corps

    patch "/api/v1/hub_settings/nova_skills/#{savoir.id}", headers: @auth, params: { title: "Tarifs 2026" }, as: :json
    assert_equal "Tarifs 2026", savoir.reload.title

    patch "/api/v1/hub_settings/nova_skills/#{savoir.id}/toggle", headers: @auth
    assert_not savoir.reload.enabled

    global = NovaSkill.create!(hub: nil, title: "Savoir du réseau", body: "Commun.")
    delete "/api/v1/hub_settings/nova_skills/#{global.id}", headers: @auth
    assert_response :not_found
    assert NovaSkill.exists?(global.id)

    delete "/api/v1/hub_settings/nova_skills/#{savoir.id}", headers: @auth
    assert_response :no_content
    assert_not NovaSkill.exists?(savoir.id)
  end

  test "dépôts de skills : le jeton GitHub s'écrit et ne se relit jamais" do
    post "/api/v1/hub_settings/nova_skill_repos", headers: @auth, as: :json,
         params: { repo_url: "https://github.com/semisto/skills", access_token: "ghp_secret" }
    assert_response :created
    assert_not_includes response.body, "ghp_secret"
    depot = @hub.nova_skill_repos.find(json.dig("nova_skill_repo", "id"))
    assert_equal "ghp_secret", depot.access_token
    assert json.dig("nova_skill_repo", "has_access_token")

    delete "/api/v1/hub_settings/nova_skill_repos/#{depot.id}", headers: @auth_membre
    assert_response :forbidden
    delete "/api/v1/hub_settings/nova_skill_repos/#{depot.id}", headers: @auth
    assert_response :no_content
    assert_not NovaSkillRepo.exists?(depot.id)
  end

  # ── Mon compte ──────────────────────────────────────────────────────────────

  test "mon compte : profil, langue, format d'heure — jamais l'adresse e-mail" do
    patch "/api/v1/account", headers: @auth_membre, params: { first_name: "Maïlys", timezone: "Paris" }, as: :json
    assert_response :success
    assert_equal "Maïlys", @membre.reload.first_name
    assert_equal "Paris", @membre.timezone

    patch "/api/v1/account", headers: @auth_membre, params: { email_address: "voleur@example.com" }, as: :json
    assert_response :forbidden
    assert_equal "email_not_settable", error_code
    assert_equal "two@example.com", @membre.reload.email_address

    patch "/api/v1/account/language", headers: @auth_membre, params: { locale: "en" }, as: :json
    assert_equal "en", @membre.reload.locale
    patch "/api/v1/account/language", headers: @auth_membre, params: { locale: "xx" }, as: :json
    assert_response :unprocessable_content

    patch "/api/v1/account/preferences", headers: @auth_membre, params: { time_format: "12h" }, as: :json
    assert_equal "12h", @membre.reload.time_format

    # 2026-10-28 — l'anniversaire, jour et mois (ensemble, ou rien).
    patch "/api/v1/account", headers: @auth_membre, params: { birthday_day: 29, birthday_month: 2 }, as: :json
    assert_response :success
    assert_equal({ "day" => 29, "month" => 2 }, json.dig("account", "birthday"))
    patch "/api/v1/account", headers: @auth_membre, params: { birthday_day: 31, birthday_month: 4 }, as: :json
    assert_response :unprocessable_content
    assert_equal 29, @membre.reload.birthday_day

    get "/api/v1/account", headers: @auth_membre
    assert_response :success
    assert_equal @membre.id, json.dig("account", "id")

    get "/api/v1/account"
    assert_response :unauthorized
  end

  test "mon compte : notifications partielles, interrupteurs, absence, teinte" do
    @membre.update!(event_reminders: true, muted_notification_kinds: [])

    patch "/api/v1/account/notifications", headers: @auth_membre, params: { deadline_reminders: false }, as: :json
    assert_response :success
    assert_not @membre.reload.deadline_reminders
    assert @membre.event_reminders
    assert_empty @membre.muted_notification_kinds, "une clé absente ne sourdine rien"

    patch "/api/v1/account/notifications", headers: @auth_membre, params: { notify_kinds: %w[mention] }, as: :json
    assert_equal User::MUTABLE_NOTIFICATION_KINDS - %w[mention], @membre.reload.muted_notification_kinds

    patch "/api/v1/account/daily_digest", headers: @auth_membre, params: { enabled: true }, as: :json
    assert @membre.reload.daily_digest_enabled
    patch "/api/v1/account/weekly_tasks_email", headers: @auth_membre, params: { enabled: true }, as: :json
    assert @membre.reload.weekly_tasks_email_enabled

    patch "/api/v1/account/away", headers: @auth_membre, as: :json,
          params: { away_from: "2026-10-10", away_until: "2026-10-20", away_message: "En vacances" }
    assert_equal Date.new(2026, 10, 20), @membre.reload.away_until
    delete "/api/v1/account/away", headers: @auth_membre
    assert_nil @membre.reload.away_until

    patch "/api/v1/account/background_tint", headers: @auth_membre, params: { background_tint: "mousse" }, as: :json
    assert_equal "mousse", @membre.reload.background_tint
    patch "/api/v1/account/background_tint", headers: @auth_membre, params: { background_tint: "fuchsia" }, as: :json
    assert_response :unprocessable_content
    assert_equal "mousse", @membre.reload.background_tint
  end

  # ── Planto : la relecture de Nova ───────────────────────────────────────────

  test "Planto : lire est ouvert, trancher exige le scope planto" do
    lever_le_gel_des_plantes! # la base est gelée (étape 8) ; rendue au teardown
    grant!(@admin, :planto, hub: @hub)
    planto = { "Authorization" => "Bearer #{ApiToken.create!(user: @admin, hub: nil, name: 'planto', scopes: %w[planto]).raw_token}" }
    genre = Plant::Genus.create!(latin_name: "Prunus")
    espece = Plant::Species.create!(genus: genre, latin_name: "Prunus mahaleb")
    proposition = Plant::Suggestion.create!(target: espece, field: "plant_type", value: "tree", confidence: 0.98,
                                            source: "PFAF", source_url: "https://pfaf.org/x")
    autre = Plant::Suggestion.create!(target: espece, field: "foliage_type", value: "deciduous", confidence: 0.4)

    get "/api/v1/plant/suggestions", headers: @auth_membre
    assert_response :success
    assert_equal [ proposition.id, autre.id ], json["suggestions"].map { |s| s["id"] }

    post "/api/v1/plant/suggestions/#{proposition.id}/accept", headers: @auth
    assert_response :forbidden
    assert_equal "insufficient_scope", error_code
    assert proposition.reload.pending?

    post "/api/v1/plant/suggestions/#{proposition.id}/accept", headers: planto
    assert_response :success
    assert_equal "tree", espece.reload.plant_type
    assert_equal "accepted", proposition.reload.status
    assert_equal @admin, proposition.reviewed_by

    post "/api/v1/plant/suggestions/#{proposition.id}/accept", headers: planto
    assert_response :not_found, "déjà revue : plus en attente"

    post "/api/v1/plant/suggestions/#{autre.id}/reject", headers: planto
    assert_response :success
    assert_equal "rejected", autre.reload.status
  end

  test "Planto : tout accepter au-dessus du seuil, et demander à Nova" do
    lever_le_gel_des_plantes! # la base est gelée (étape 8) ; rendue au teardown
    grant!(@admin, :planto, hub: @hub)
    planto = { "Authorization" => "Bearer #{ApiToken.create!(user: @admin, hub: nil, name: 'planto', scopes: %w[planto]).raw_token}" }
    genre = Plant::Genus.create!(latin_name: "Malus")
    espece = Plant::Species.create!(genus: genre, latin_name: "Malus sylvestris")
    sure = Plant::Suggestion.create!(target: espece, field: "plant_type", value: "tree", confidence: 0.95)
    douteuse = Plant::Suggestion.create!(target: espece, field: "foliage_type", value: "deciduous", confidence: 0.5)

    post "/api/v1/plant/suggestions/accept_confident", headers: planto
    assert_response :success
    assert_equal 1, json["accepted"]
    assert_equal "accepted", sure.reload.status
    assert douteuse.reload.pending?

    assert_enqueued_with(job: Planto::DocumentJob) do
      post "/api/v1/plant/documentations", headers: planto, params: { species_id: espece.id }, as: :json
    end
    assert_response :created
    assert Plant::Documentation.where(species: espece).in_flight.exists?

    post "/api/v1/plant/documentations", headers: @auth, params: { species_id: espece.id }, as: :json
    assert_response :forbidden
  end

  test "Planto : un lot de documentation part sur un périmètre valable, et seulement là" do
    lever_le_gel_des_plantes! # la base est gelée (étape 8) ; rendue au teardown
    grant!(@admin, :planto, hub: @hub)
    planto = { "Authorization" => "Bearer #{ApiToken.create!(user: @admin, hub: nil, name: 'planto', scopes: %w[planto]).raw_token}" }
    genre = Plant::Genus.create!(latin_name: "Sorbus")
    Plant::Species.create!(genus: genre, latin_name: "Sorbus domestica")

    assert_difference -> { Plant::DocumentationBatch.count }, 1 do
      post "/api/v1/plant/documentation_batches", headers: planto, as: :json,
           params: { scope_kind: "genus", genus_id: genre.id }
    end
    assert_response :created
    assert json["launched"]

    post "/api/v1/plant/documentation_batches", headers: planto, as: :json,
         params: { scope_kind: "criterion", field: "pas_un_critere" }
    assert_response :unprocessable_content
    assert_equal "invalid_perimeter", error_code

    post "/api/v1/plant/documentation_batches", headers: @auth, as: :json,
         params: { scope_kind: "genus", genus_id: genre.id }
    assert_response :forbidden
  end

  # ── Builder : le vocabulaire du hub produit ────────────────────────────────

  test "Builder : renommer et supprimer un tag exige le grant builder" do
    grant!(@membre, "builder", hub: @hub)
    batisseur = bearer(@membre, @hub, scopes: %w[projecto builder])
    tag = Tag.create!(hub: Hub.product!, name: "calendrier")

    patch "/api/v1/builder/tags/#{tag.id}", headers: @auth_membre, params: { name: "agenda" }, as: :json
    assert_response :forbidden
    assert_equal "calendrier", tag.reload.name

    get "/api/v1/builder/tags", headers: @auth_membre
    assert_equal tag.id, json["tags"].find { |t| t["name"] == "calendrier" }["id"]

    patch "/api/v1/builder/tags/#{tag.id}", headers: batisseur, params: { name: "  agenda   partagé " }, as: :json
    assert_response :success
    assert_equal "agenda partagé", tag.reload.name

    patch "/api/v1/builder/tags/#{tag.id}", headers: batisseur, params: { name: " " }, as: :json
    assert_response :unprocessable_content
    assert_equal "rename_failed", error_code

    crm = Tag.create!(hub: @hub, name: "client")
    delete "/api/v1/builder/tags/#{crm.id}", headers: batisseur
    assert_response :not_found, "un tag CRM d'un hub n'est pas du vocabulaire du Builder"
    assert Tag.exists?(crm.id)

    delete "/api/v1/builder/tags/#{tag.id}", headers: batisseur
    assert_response :success
    assert_not Tag.exists?(tag.id)
  end

  # ── Relance d'une transcription ─────────────────────────────────────────────

  test "relancer une transcription échouée : la même repart, un job est enfilé" do
    projet = Project.create!(hub: @hub, name: "Chantier nord", kind: "circle", creator: @admin)
    projet.project_memberships.create!(user: @admin)
    coffre = projet.install_tool!(kind: "vault", name: "Docs & Files", creator: @admin).root_recording
    audio = Recording.compose!(bucket: projet, creator: @admin, parent: coffre, recordable: Upload.new, title: "voice-note.webm")
    audio.recordable.file.attach(io: File.open(Rails.root.join("test/fixtures/files/voice-note.webm")),
                                 filename: "voice-note.webm")

    post "/api/v1/uploads/#{audio.id}/transcript/retry", headers: @auth
    assert_response :not_found
    assert_equal "transcript_not_found", error_code

    transcription = UploadTranscription.lancer!(upload: audio.recordable, by: @admin)
    transcription.mark_failed!(:whisper_failed, "sortie brute")

    post "/api/v1/uploads/#{audio.id}/transcript/retry", headers: @auth_membre
    assert_response :forbidden
    assert_equal "failed", transcription.reload.status

    assert_enqueued_with(job: UploadTranscriptionJob) do
      post "/api/v1/uploads/#{audio.id}/transcript/retry", headers: @auth
    end
    assert_response :success
    assert_equal "pending", transcription.reload.status
    assert_equal 1, audio.recordable.transcriptions.count, "la MÊME transcription repart"
  end

  # ── L'OpenAPI servi documente chaque chemin ajouté ──────────────────────────

  test "l'OpenAPI servi documente les chemins du domaine" do
    get "/api/v1/openapi", headers: @auth
    assert_response :success
    chemins = json["paths"]
    %w[/hub_settings /hub_settings/people /hub_settings/groups/{id}/members /hub_settings/tools/{kind}/toggle
       /hub_settings/trash/projects/{id}/restore /account /account/notifications /plant/suggestions/{id}/accept
       /plant/documentation_batches /builder/tags/{id} /uploads/{upload_id}/transcript/retry].each do |chemin|
      assert chemins.key?(chemin), "#{chemin} absent de l'OpenAPI servi"
    end
  end
end
