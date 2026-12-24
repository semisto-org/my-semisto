require "test_helper"

# v2, la coordination d'une mission des Food Forest Heroes dans l'Espace Membre
# (POST/PATCH /api/v1/my/missions, accepter ou décliner une idée, l'équipe, les
# heures et l'enveloppe). Ce que ce banc gèle, d'après la v1 (`MissionsTest`,
# `MissionProposalsTest`, `MissionTeamTest`, `MissionEnvelopeOwnFlagTest`) :
# - les admins du hub seuls créent, corrigent, tranchent, confient (404 sinon) ;
# - les gestes qui écrivent à quelqu'un ou touchent aux Semos sont ceux de
#   l'écran : un jeton Bearer reçoit 403 `screen_only` ;
# - en prise d'identité, tout geste est refusé (403 `impersonation_refused`),
#   sauf la lecture de la note d'engagement ;
# - PERSONNE NE VALIDE SES PROPRES HEURES : 403 `own_flag`, même référent ;
# - le référent agrandit l'enveloppe (jamais ne la réduit), un admin la règle.
# Personnes fictives.
class ApiMyMissionCoordinationTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    MySemisto::AuthThrottle.reset!
    travel_to Time.zone.local(2026, 10, 16, 2, 50)
    @hub = hubs(:wallonie)
    @admin_user = users(:one)    # one_member, admin de Wallonie
    @admin = @admin_user.member
    @user = users(:two)          # two_member, simple membre
    @member = @user.member
    unless @member.asbl_member?
      MemberEnrollment.create!(member: @member, hub: @hub, structure: structures(:semisto_asbl), status: "active", joined_on: 1.year.ago.to_date)
    end
    @mission = Mission.create!(hub: @hub, title: "Tenir la grainothèque", places: 1, duration_kind: "role", hours_envelope: 4)
  end

  teardown do
    travel_back
    MySemisto::AuthThrottle.reset!
  end

  def json = JSON.parse(response.body)
  def code = json.dig("error", "code")

  def call(verbe, chemin, user, params = {})
    sign_in_as user
    send(verbe, "/api/v1/my/missions#{chemin}", params: params, headers: ORIGINE.dup, as: :json)
  end

  def bearer(user)
    ApiToken.create!(user: user, hub: @hub, name: "cli-#{SecureRandom.hex(3)}", scopes: %w[projecto])
  end

  def with_token(verbe, chemin, user, params = {})
    reset!
    send(verbe, "/api/v1/my/missions#{chemin}", params: params, headers: { "Authorization" => "Bearer #{bearer(user).raw_token}" }, as: :json)
  end

  def impersonate!(superadmin, target)
    superadmin.update!(superadmin: true)
    sign_in_as superadmin
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: target.id, hub_id: @hub.id }
    assert_equal target, ImpersonationSession.order(:id).last.target_user
  end

  # ── Créer et corriger ────────────────────────────────────────────────────
  test "un admin lit le formulaire vide : hubs, membres du hub, listes à choix ; un membre : 404" do
    call(:get, "/new/form", @admin_user)
    assert_response :success
    form = json["mission_form"]
    assert_equal 1, form["mission"]["places"]
    assert_includes form["hubs"].map { _1["id"] }, @hub.id
    assert_includes form["candidates"].map { _1["id"] }, @member.id
    assert_equal Mission::CATEGORIES, form["categories"].map { _1["key"] }
    assert_not_includes form["statuses"].map { _1["key"] }, "proposed"

    call(:get, "/new/form", @user)
    assert_response :not_found
    call(:get, "/#{@mission.id}/form", @user)
    assert_response :not_found
  end

  test "un admin publie une mission avec résultats et indicateurs ; le référent par défaut se retient" do
    call(:post, "", @admin_user, mission: {
      title: "Accueillir les visites", description_html: "<p>Un mot d'accueil</p>", status: "open", category: "experience",
      duration_kind: "role", places: 2, hours_envelope: "6", location_kind: "on_site", location: "Jardins d'ici",
      first_step: true, referent_id: @member.id, hub_id: @hub.id,
      outcomes: [ { title: "Trois visites par mois", achieved: false } ],
      indicators: [ { name: "Visites", unit: "visites", target: "30", value: "0" } ]
    }, default_referent: true)
    assert_response :created
    mission = Mission.find(json.dig("member_mission", "id"))
    assert_equal [ @hub.id, "Accueillir les visites", 2, @member.id, @admin ], [ mission.hub_id, mission.title, mission.places, mission.referent_id, mission.created_by ]
    assert mission.first_step?
    assert_equal [ "Trois visites par mois" ], mission.outcomes.map(&:title)
    assert_equal [ "Visites" ], mission.indicators.map(&:name)
    assert_equal @member, Mission.default_referent_for(@hub.reload)
    assert_equal "La mission est publiée.", json["notice"]
  end

  test "un titre vide est refusé, avec le champ fautif ; un référent hors du hub aussi" do
    call(:post, "", @admin_user, mission: { title: "", places: 1 })
    assert_response :unprocessable_content
    assert_equal "invalid", code
    assert json.dig("error", "fields", "title").present?

    call(:post, "", @admin_user, mission: { title: "Bonne mission", referent_id: Member.create!(name: "Sans Hub", email: "sans-hub@exemple.org", locale: "fr").id })
    assert_response :unprocessable_content
    assert json.dig("error", "fields", "referent_id").present?
  end

  test "un membre ne publie rien ; en prise d'identité, ni créer ni corriger" do
    call(:post, "", @user, mission: { title: "Une idée" })
    assert_response :not_found
    assert_equal 1, Mission.where(hub: @hub).count

    impersonate!(@admin_user, @user)
    post "/api/v1/my/missions", params: { mission: { title: "Pas en son nom" } }, headers: ORIGINE.dup, as: :json
    assert_response :forbidden
    assert_equal "impersonation_refused", code
    patch "/api/v1/my/missions/#{@mission.id}", params: { mission: { title: "Pas en son nom" } }, headers: ORIGINE.dup, as: :json
    assert_response :forbidden
    assert_equal "Tenir la grainothèque", @mission.reload.title
  end

  test "un admin corrige une mission : les listes envoyées remplacent les listes ; une ligne garde son id" do
    garde = @mission.outcomes.create!(title: "Un inventaire par mois")
    @mission.outcomes.create!(title: "À retirer")
    call(:get, "/#{@mission.id}/form", @admin_user)
    assert_equal [ "Un inventaire par mois", "À retirer" ], json.dig("mission_form", "mission", "outcomes").map { _1["title"] }

    call(:patch, "/#{@mission.id}", @admin_user, mission: {
      title: "Tenir la grainothèque en 2027", hours_envelope: "8",
      outcomes: [ { id: garde.id, title: "Un inventaire par mois", achieved: true }, { title: "Un atelier de tri" } ]
    })
    assert_response :success
    @mission.reload
    assert_equal [ "Tenir la grainothèque en 2027", 8 ], [ @mission.title, @mission.hours_envelope ]
    assert_equal [ "Un inventaire par mois", "Un atelier de tri" ], @mission.outcomes.order(:position).map(&:title)
    assert garde.reload.achieved?
    assert_equal "La mission est à jour.", json["notice"]
  end

  test "un jeton ne crée ni ne corrige une mission : l'écran seul (enveloppe et référent restent)" do
    avant = [ @mission.hours_envelope, @mission.referent_id ]
    with_token(:patch, "/#{@mission.id}", @admin_user, mission: { hours_envelope: 99 })
    assert_response :forbidden
    assert_equal "screen_only", code
    assert_equal avant, [ @mission.reload.hours_envelope, @mission.referent_id ]

    compte = Mission.count
    with_token(:post, "", @admin_user, mission: { title: "Par jeton" })
    assert_response :forbidden
    assert_equal "screen_only", code
    assert_equal compte, Mission.count
  end

  # ── Accepter ou décliner une idée ────────────────────────────────────────
  def idee!(**attrs)
    Mission.create!({ hub: @hub, title: "Un atelier de greffe", places: 1, duration_kind: "one_off", status: "proposed",
                      created_by: @member, proposed_at: 1.day.ago }.merge(attrs))
  end

  test "un admin accepte une idée : elle devient une mission à pourvoir, sa personne est prévenue" do
    idee = idee!
    assert_enqueued_email_with MissionMailer, :proposal_accepted, args: ->(args) { args.first == idee } do
      call(:post, "/#{idee.id}/accept", @admin_user, note: "Super idée")
    end
    assert_response :success
    assert_equal [ "open", "Super idée" ], [ idee.reload.status, idee.decision_note ]
    call(:post, "/#{idee.id}/accept", @admin_user)
    assert_response :unprocessable_content
    assert_equal "not_a_proposal", code
  end

  test "un admin décline une idée avec un mot ; un membre ne tranche pas ; un jeton non plus" do
    idee = idee!
    call(:post, "/#{idee.id}/decline", @user)
    assert_response :not_found
    with_token(:post, "/#{idee.id}/decline", @admin_user)
    assert_response :forbidden
    assert_equal "screen_only", code
    assert idee.reload.proposed?

    assert_enqueued_email_with MissionMailer, :proposal_declined, args: ->(args) { args.first == idee } do
      call(:post, "/#{idee.id}/decline", @admin_user, note: "Pas cette année")
    end
    assert_response :success
    assert_equal [ "archived", "Pas cette année" ], [ idee.reload.status, idee.decision_note ]
  end

  # ── L'équipe ─────────────────────────────────────────────────────────────
  test "l'admin crée le projet, confie la mission ; la personne accepte son engagement" do
    @mission.interests.create!(member: @member, note: "Partant")
    call(:get, "/#{@mission.id}/team", @admin_user)
    assert_response :success
    assert_equal [ @member.id ], json.dig("mission_team", "candidates").first(1).map { _1["id"] }
    assert_nil json.dig("mission_team", "mission", "project")

    call(:post, "/#{@mission.id}/project", @admin_user, create: true)
    assert_response :success
    project = @mission.reload.project
    assert_equal [ "Tenir la grainothèque", @hub ], [ project.name, project.hub ]

    assert_enqueued_email_with MissionMailer, :assigned, args: ->(args) { args.first.member == @member } do
      call(:post, "/#{@mission.id}/assignments", @admin_user, member_id: @member.id)
    end
    assert_response :created
    assignment = @mission.assignments.sole
    assert assignment.pending?
    assert_equal "filled", @mission.reload.status, "une place, prise : la mission est pourvue"
    assert project.project_memberships.exists?(user: @user), "la personne entre dans le projet pour y pointer"
    assert_equal [ @member.id ], json.dig("mission_team", "team").map { _1.dig("member", "id") }

    call(:get, "/#{@mission.id}/engagement", @user)
    assert_response :success
    assert_equal "pending", json.dig("engagement", "state")
    assert_match(/3 juillet 2005/, json.dig("engagement", "note").map { _1["text"] }.join(" "))

    with_token(:post, "/#{@mission.id}/engagement", @user, engagement: true)
    assert_response :forbidden
    assert_equal "screen_only", code, "l'acceptation a valeur légale : l'écran seul"
    assert assignment.reload.pending?

    call(:post, "/#{@mission.id}/engagement", @user, engagement: false)
    assert_response :unprocessable_content
    assert_equal "engagement_required", code
    assert assignment.reload.pending?
    call(:post, "/#{@mission.id}/engagement", @user, engagement: true)
    assert_response :success
    assert assignment.reload.active?
  end

  test "retirer un appel pas encore accepté ; relier un projet existant du hub" do
    assignment = @mission.assignments.create!(member: @member, assigned_by: @admin)
    call(:delete, "/#{@mission.id}/assignments/#{assignment.id}", @admin_user)
    assert_response :success
    assert_equal 0, @mission.assignments.count

    projet = Project.create!(hub: @hub, name: "Grainothèque", kind: "circle", creator: @admin_user)
    call(:post, "/#{@mission.id}/project", @admin_user, project_id: projet.id)
    assert_response :success
    assert_equal projet, @mission.reload.project
    call(:post, "/#{@mission.id}/project", @admin_user, project_id: 0)
    assert_response :unprocessable_content
    assert_equal "project_missing", code
  end

  test "l'équipe : un membre ne confie rien (404) ; un jeton non plus ; en prise d'identité, refusé, sauf lire l'engagement" do
    call(:post, "/#{@mission.id}/assignments", @user, member_id: @admin.id)
    assert_response :not_found
    with_token(:post, "/#{@mission.id}/assignments", @admin_user, member_id: @member.id)
    assert_equal "screen_only", code
    assert_equal 0, @mission.assignments.count

    other = Hub.create!(name: "Autre hub", slug: "autre-hub-#{SecureRandom.hex(2)}")
    chez_eux = Mission.create!(hub: other, title: "Ailleurs", places: 1, duration_kind: "role")
    call(:get, "/#{chez_eux.id}/team", @admin_user)
    assert_response :not_found, "aucune fuite entre hubs"

    @mission.assignments.create!(member: @member, assigned_by: @admin)
    impersonate!(@admin_user, @user)
    get "/api/v1/my/missions/#{@mission.id}/engagement", headers: ORIGINE.dup
    assert_response :success
    post "/api/v1/my/missions/#{@mission.id}/engagement", params: { engagement: true }, headers: ORIGINE.dup, as: :json
    assert_response :forbidden
    assert_equal "impersonation_refused", code
    assert @mission.assignments.sole.pending?
  end

  # ── Les heures et l'enveloppe (Semos) ────────────────────────────────────
  def semos_flag_for(member)
    @hub.ensure_default_structure!
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 10, 1)))
    SemosAccount.ensure_for!(@hub)
    @mission.update!(project: Project.create!(hub: @hub, name: "Grainothèque", kind: "circle", creator: @admin_user, time_tracking_enabled: true))
    @mission.assignments.create!(member: member, status: "active", engagement_accepted_at: Time.zone.local(2026, 10, 1), started_on: Date.new(2026, 10, 1))
    Semos::Wallet.activate!(member, accepted_version: SemosCharter::VERSION)
    [ [ 3, Date.new(2026, 10, 2) ], [ 2, Date.new(2026, 10, 9) ] ].each do |hours, day|
      Recording.compose!(bucket: @mission.project, creator: member.user, parent: nil,
                         recordable: Timesheet.new(user: member.user, hours: hours, billable: false, worked_on: day), title: "temps")
    end
    Semos::Control.run!(on: Date.current)
    Semos::Emission.run!(on: Date.current)
    SemosFlag.sole
  end

  test "personne ne valide ses propres heures : le référent reçoit 403 own_flag, un admin dit ok" do
    @mission.update!(referent: @member)
    flag = semos_flag_for(@member)

    call(:get, "/#{@mission.id}/team", @user)
    assert_response :success
    assert_equal [ true ], json.dig("mission_team", "hours", "flags").map { _1["own"] }

    call(:post, "/#{@mission.id}/flags/#{flag.id}/clear", @user)
    assert_response :forbidden
    assert_equal "own_flag", code
    assert_equal "pending", flag.reload.status

    call(:post, "/#{@mission.id}/flags/#{flag.id}/clear", @admin_user)
    assert_response :success
    assert_equal [ "cleared", @admin_user ], [ flag.reload.status, flag.reviewed_by ]
    assert_equal I18n.t("missions.hours.cleared"), json["notice"]
  end

  test "en session du portail (sans User d'équipe), le référent voit ses propres heures marquées own, pas de bouton ok" do
    @member.update!(portal_enabled: true)
    @mission.update!(referent: @member)
    flag = semos_flag_for(@member)
    reset!
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(@member) }
    assert cookies[:my_semisto_session].present?

    get "/api/v1/my/missions/#{@mission.id}/team"
    assert_response :success, response.body
    assert_equal [ true ], json.dig("mission_team", "hours", "flags").map { _1["own"] }
    assert_equal "pending", flag.reload.status
  end

  test "un admin qui a ses propres heures retenues ne se les valide pas non plus ; un jeton, l'écran seul" do
    @mission.update!(referent: @member)
    flag = semos_flag_for(@admin)
    call(:post, "/#{@mission.id}/flags/#{flag.id}/clear", @admin_user)
    assert_response :forbidden
    assert_equal "own_flag", code

    with_token(:post, "/#{@mission.id}/flags/#{flag.id}/clear", @user)
    assert_equal "screen_only", code
    assert_equal "pending", flag.reload.status

    autre = User.create!(full_name: "Noa Voisine", email_address: "noa@exemple.org", password: "password123noa")
    @hub.memberships.create!(user: autre, role: "member")
    unless autre.member.asbl_member?
      MemberEnrollment.create!(member: autre.member, hub: @hub, structure: structures(:semisto_asbl), status: "active", joined_on: 1.year.ago.to_date)
    end
    call(:post, "/#{@mission.id}/flags/#{flag.id}/clear", autre)
    assert_response :not_found
  end

  test "l'enveloppe : le référent ne fait que l'agrandir, un admin la règle, un autre membre n'y touche pas" do
    @mission.update!(referent: @member)
    call(:patch, "/#{@mission.id}/envelope", @user, hours_envelope: "2")
    assert_response :unprocessable_content
    assert_equal "only_enlarge", code
    call(:patch, "/#{@mission.id}/envelope", @user, hours_envelope: "10,5")
    assert_response :success
    assert_equal 10.5, @mission.reload.hours_envelope

    call(:patch, "/#{@mission.id}/envelope", @admin_user, hours_envelope: "3")
    assert_response :success
    assert_equal 3, @mission.reload.hours_envelope

    @mission.update!(referent: nil)
    call(:patch, "/#{@mission.id}/envelope", @user, hours_envelope: "20")
    assert_response :not_found
    with_token(:patch, "/#{@mission.id}/envelope", @admin_user, hours_envelope: "20")
    assert_equal "screen_only", code
    assert_equal 3, @mission.reload.hours_envelope
  end

  test "l'enveloppe et les heures sont refusées en prise d'identité" do
    @mission.update!(referent: @member)
    impersonate!(@admin_user, @user)
    patch "/api/v1/my/missions/#{@mission.id}/envelope", params: { hours_envelope: "9" }, headers: ORIGINE.dup, as: :json
    assert_response :forbidden
    assert_equal "impersonation_refused", code
    assert_equal 4, @mission.reload.hours_envelope
  end
end
