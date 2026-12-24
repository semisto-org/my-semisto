require "test_helper"

# Revue de sécurité de #206 (2026-12-04) : personne ne relit ses propres heures,
# et l'enveloppe qu'une personne agrandit ne couvre pas SES heures. Le référent
# (par l'écran) ou un admin du hub (par l'API v2) qui agrandit l'enveloppe voit
# ses heures mesurées contre l'enveloppe d'avant : une retouche cosmétique, ou
# une ligne retirée puis repointée, reste retenue ; quelqu'un d'autre dit ok.
# Agrandie par une AUTRE personne, l'enveloppe lève les signalements comme
# avant. Une ligne vraiment corrigée se lève toujours.
class MissionEnvelopeOwnFlagTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  setup do
    MySemisto::AuthThrottle.reset!
    travel_to Time.zone.local(2026, 10, 16, 2, 50)
    @hub = hubs(:wallonie)
    @hub.ensure_default_structure!
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 10, 1)))
    SemosAccount.ensure_for!(@hub)
    @project = Project.create!(hub: @hub, name: "Grainothèque", kind: "circle", creator: users(:one), time_tracking_enabled: true)
    @mission = Mission.create!(hub: @hub, title: "Tenir la grainothèque", places: 2, duration_kind: "role",
                               hours_envelope: 4, project: @project)
  end

  teardown do
    travel_back
    MySemisto::AuthThrottle.reset!
  end

  # Seules les heures des Heroes comptent pour la mission.
  def hero!(member, since: Date.new(2026, 9, 1))
    @mission.assignments.find_or_create_by!(member: member) do |a|
      a.assign_attributes(status: "active", engagement_accepted_at: since, started_on: since)
    end
  end

  def sheet(user, hours:, worked_on:)
    hero!(user.member)
    Recording.compose!(bucket: @project, creator: user, parent: nil,
                       recordable: Timesheet.new(user: user, hours: hours, billable: false, worked_on: worked_on),
                       title: "temps").recordable
  end

  # 3 h dans le temps prévu, puis 2 h au-delà : la seconde ligne est retenue.
  def own_flag_for(member)
    Semos::Wallet.activate!(member, accepted_version: SemosCharter::VERSION)
    sheet(member.user, hours: 3, worked_on: Date.new(2026, 10, 2))
    over = sheet(member.user, hours: 2, worked_on: Date.new(2026, 10, 9))
    Semos::Control.run!(on: Date.current)
    Semos::Emission.run!(on: Date.current)
    flag = SemosFlag.sole
    assert_equal [ "mission_envelope", "pending", over.id ], [ flag.kind, flag.status, flag.timesheet_id ]
    assert_equal 300, @mission.contributions.total_semos_cents
    flag
  end

  def night!
    Semos::Control.run!(on: Date.current)
    Semos::Emission.run!(on: Date.current)
  end

  def sign_in_portal(member) = get("/my/auth/verify", params: { token: MySemisto::Token.login_link(member) })

  test "le référent agrandit l'enveloppe par l'écran : ses heures restent retenues, un admin les valide" do
    referent = members(:two_member)
    @mission.update!(referent: referent)
    flag = own_flag_for(referent)

    sign_in_portal(referent)
    patch "/my/missions/#{@mission.id}/envelope", params: { hours_envelope: "10" }
    assert_equal 10, @mission.reload.hours_envelope
    night!
    assert_equal [ "pending", nil ], [ flag.reload.status, flag.reviewed_by ]
    assert_equal 300, @mission.contributions.total_semos_cents

    post "/my/missions/#{@mission.id}/flags/#{flag.id}/clear"
    assert_equal "pending", flag.reload.status

    sign_in_portal(members(:one_member)) # admin du hub
    post "/my/missions/#{@mission.id}/flags/#{flag.id}/clear"
    assert_equal [ "cleared", users(:one) ], [ flag.reload.status, flag.reviewed_by ]
    night!
    assert_equal 500, @mission.contributions.total_semos_cents
  end

  test "un admin agrandit l'enveloppe par l'API v2 : ses heures restent retenues, le référent les valide" do
    admin = members(:one_member)
    @mission.update!(referent: members(:two_member))
    flag = own_flag_for(admin)

    InterfaceGrant.find_or_create_by!(user: admin.user, interface: "financio", hub: @hub) # admin ET droit Finances
    token = ApiToken.create!(user: admin.user, hub: @hub, name: "cli", scopes: %w[projecto financio])
    patch "/api/v1/missions/#{@mission.id}", params: { hours_envelope: 10 }, headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :success
    assert_equal 10, @mission.reload.hours_envelope
    night!
    assert_equal [ "pending", nil ], [ flag.reload.status, flag.reviewed_by ]
    assert_equal 300, @mission.contributions.total_semos_cents

    patch "/api/v1/financio/semos/flags/#{flag.id}/clear", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :forbidden
    assert_equal "own_flag", JSON.parse(response.body).dig("error", "code")
    assert_equal "pending", flag.reload.status

    sign_in_portal(members(:two_member))
    post "/my/missions/#{@mission.id}/flags/#{flag.id}/clear"
    assert_equal [ "cleared", users(:two) ], [ flag.reload.status, flag.reviewed_by ]
    night!
    assert_equal 500, @mission.contributions.total_semos_cents
  end

  test "la personne qui corrige SA ligne la voit levée la nuit suivante" do
    flag = own_flag_for(members(:two_member))
    flag.timesheet.update!(hours: 1)
    night!
    assert_equal "lifted", flag.reload.status
    assert_equal 400, @mission.contributions.total_semos_cents
  end

  # Les deux chemins d'agrandissement : l'écran du référent, l'API v2 d'un admin.
  def raise_by_screen(member, hours)
    sign_in_portal(member)
    patch "/my/missions/#{@mission.id}/envelope", params: { hours_envelope: hours.to_s }
    assert_equal hours, @mission.reload.hours_envelope
  end

  def raise_by_api(user, hours)
    token = ApiToken.create!(user: user, hub: @hub, name: "cli-#{SecureRandom.hex(3)}")
    patch "/api/v1/missions/#{@mission.id}", params: { hours_envelope: hours }, headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :success
    assert_equal hours, @mission.reload.hours_envelope
  end

  # Le référent (members(:two_member)) par l'écran, l'admin (members(:one_member)) par l'API.
  ROUTES = {
    "le référent par l'écran" => [ :two_member, :one_member, :raise_by_screen ],
    "un admin par l'API v2" => [ :one_member, :two_member, :raise_by_api ]
  }.freeze

  ROUTES.each do |label, (raiser_key, other_key, how)|
    test "#{label} : agrandir puis retoucher sa ligne de 2 h à 1,99 h la laisse retenue" do
      raiser = members(raiser_key)
      @mission.update!(referent: members(:two_member))
      flag = own_flag_for(raiser)
      send(how, how == :raise_by_screen ? raiser : raiser.user, 10)
      flag.timesheet.update!(hours: 1.99)
      night!
      assert_equal "pending", flag.reload.status
      assert_equal 300, @mission.contributions.total_semos_cents
    end

    test "#{label} : agrandir, retirer la ligne retenue puis la repointer, la nouvelle est retenue" do
      raiser = members(raiser_key)
      @mission.update!(referent: members(:two_member))
      flag = own_flag_for(raiser)
      send(how, how == :raise_by_screen ? raiser : raiser.user, 10)
      flag.timesheet.recording.trash!
      again = sheet(raiser.user, hours: 2, worked_on: Date.new(2026, 10, 9))
      night!
      assert_equal "lifted", flag.reload.status
      fresh = SemosFlag.find_by!(timesheet_id: again.id)
      assert_equal [ "mission_envelope", "pending" ], [ fresh.kind, fresh.status ]
      assert_equal 300, @mission.contributions.total_semos_cents
    end

    test "#{label} : agrandir pour les heures d'une AUTRE personne les libère la nuit suivante, comme avant" do
      raiser = members(raiser_key)
      @mission.update!(referent: members(:two_member))
      flag = own_flag_for(members(other_key))
      send(how, how == :raise_by_screen ? raiser : raiser.user, 10)
      night!
      assert_equal "lifted", flag.reload.status
      assert_equal 500, @mission.contributions.total_semos_cents
    end
  end

  test "un agrandissement par quelqu'un d'autre vaut pour tous, y compris le premier qui avait agrandi" do
    referent = members(:two_member)
    @mission.update!(referent: referent)
    flag = own_flag_for(referent)
    raise_by_screen(referent, 10)
    night!
    assert_equal "pending", flag.reload.status
    assert_equal [ users(:two), 4 ], [ @mission.envelope_raised_by, @mission.envelope_before_raise ]

    raise_by_api(users(:one), 12)
    assert_equal [ users(:one), 10 ], [ @mission.reload.envelope_raised_by, @mission.envelope_before_raise ]
    night!
    assert_equal "lifted", flag.reload.status
    assert_equal 500, @mission.contributions.total_semos_cents
  end

  # C — retirer l'enveloppe (nil) est un agrandissement à l'infini.
  test "un admin retire l'enveloppe par l'API v2 : ses heures restent retenues, celles des autres partent" do
    admin = members(:one_member)
    @mission.update!(referent: members(:two_member))
    flag = own_flag_for(admin)
    token = ApiToken.create!(user: admin.user, hub: @hub, name: "cli")
    patch "/api/v1/missions/#{@mission.id}", params: { hours_envelope: nil }, headers: { "Authorization" => "Bearer #{token.raw_token}" }, as: :json
    assert_response :success
    assert_nil @mission.reload.hours_envelope
    assert_equal [ users(:one), 4 ], [ @mission.envelope_raised_by, @mission.envelope_before_raise ]
    night!
    assert_equal "pending", flag.reload.status
    assert_equal 300, @mission.contributions.total_semos_cents
  end

  test "l'enveloppe retirée par quelqu'un d'autre libère les heures retenues, comme avant" do
    flag = own_flag_for(members(:two_member))
    token = ApiToken.create!(user: users(:one), hub: @hub, name: "cli")
    patch "/api/v1/missions/#{@mission.id}", params: { hours_envelope: nil }, headers: { "Authorization" => "Bearer #{token.raw_token}" }, as: :json
    assert_response :success
    night!
    assert_equal "lifted", flag.reload.status
    assert_equal 500, @mission.contributions.total_semos_cents
  end

  # D — relier la mission à un autre projet ne lève rien.
  test "un admin relie la mission à un autre projet : la ligne retenue le reste" do
    flag = own_flag_for(members(:two_member))
    sign_in_portal(members(:one_member))
    post "/my/missions/#{@mission.id}/project", params: { create: "1" }
    assert_not_equal @project.id, @mission.reload.project_id
    night!
    assert_equal "pending", flag.reload.status
    assert_nil Semos::Emission.new(@hub, on: Date.current).send(:live_grants)[flag.timesheet_id]
  end

  # La durée changée (ponctuelle devenue un rôle) ne lève rien non plus.
  test "une mission ponctuelle devenue un rôle : la ligne retenue le reste" do
    @mission.update!(duration_kind: "one_off")
    Semos::Wallet.activate!(members(:one_member), accepted_version: SemosCharter::VERSION)
    sheet(users(:one), hours: 3, worked_on: Date.new(2026, 9, 30)) # septembre : le total compte, pas le mois
    over = sheet(users(:one), hours: 2, worked_on: Date.new(2026, 10, 9))
    night!
    flag = SemosFlag.find_by!(timesheet_id: over.id)
    assert_equal [ "mission_envelope", "pending" ], [ flag.kind, flag.status ]

    token = ApiToken.create!(user: users(:one), hub: @hub, name: "cli")
    patch "/api/v1/missions/#{@mission.id}", params: { duration_kind: "role" }, headers: { "Authorization" => "Bearer #{token.raw_token}" }, as: :json
    assert_response :success
    assert @mission.reload.role?
    night!
    assert_equal "pending", flag.reload.status
  end

  # F — pendant une prise d'identité, c'est le superadmin qui agrandit.
  test "un superadmin qui emprunte l'identité d'un admin pour agrandir : SES heures restent retenues" do
    superadmin = users(:one)
    superadmin.update!(superadmin: true)
    memberships(:two_wallonie).update!(role: "admin")
    @mission.update!(referent: members(:two_member))
    flag = own_flag_for(members(:one_member))

    sign_in_as superadmin
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: users(:two).id, hub_id: @hub.id }
    patch "/api/v1/missions/#{@mission.id}", params: { hours_envelope: 10 }, headers: { "Origin" => "http://www.example.com" }, as: :json
    assert_response :success
    assert_equal [ 10, superadmin, 4 ], [ @mission.reload.hours_envelope, @mission.envelope_raised_by, @mission.envelope_before_raise ]
    night!
    assert_equal "pending", flag.reload.status
    assert_equal 300, @mission.contributions.total_semos_cents
  end

  # L — un signalement d'avant `mission_id` retrouve sa mission par le projet.
  # Une seconde mission sans enveloppe sur le même projet ne doit pas le lever.
  test "signalement ancien : une seconde mission sans enveloppe sur le projet ne le lève pas" do
    flag = own_flag_for(members(:one_member))
    flag.update!(data: flag.data.except("mission_id", "limit", "excess")) # comme avant #206
    Mission.create!(hub: @hub, title: "Autre mission", places: 1, duration_kind: "role", project: @project)
    sign_in_portal(members(:one_member))
    post "/my/missions/#{@mission.id}/project", params: { create: "1" }
    night!
    assert_equal "pending", flag.reload.status
    assert_nil Semos::Emission.new(@hub, on: Date.current).send(:live_grants)[flag.timesheet_id]

    # une retouche cosmétique ne le lève pas non plus
    flag.timesheet.update!(hours: 1.99)
    night!
    assert_equal "pending", flag.reload.status
  end

  test "signalement ancien : seule la ligne qui quitte les lignes à créditer le lève ; sinon un ok à la main" do
    flag = own_flag_for(members(:two_member))
    flag.update!(data: flag.data.except("mission_id", "limit", "excess"))
    flag.timesheet.update!(hours: 1)
    night!
    assert_equal "pending", flag.reload.status
    flag.timesheet.update!(billable: true)
    night!
    assert_equal "lifted", flag.reload.status
  end

  # P — une mission ponctuelle devenue un rôle, puis 0,01 h de moins : la
  # réduction se mesure au dépassement constaté au signalement, pas à la
  # période d'aujourd'hui.
  [ [ "récent", false ], [ "ancien", true ] ].each do |label, legacy|
    test "signalement #{label} : ponctuelle devenue un rôle puis 0,01 h de moins, la ligne reste retenue" do
      @mission.update!(duration_kind: "one_off")
      Semos::Wallet.activate!(members(:one_member), accepted_version: SemosCharter::VERSION)
      sheet(users(:one), hours: 3, worked_on: Date.new(2026, 9, 30))
      over = sheet(users(:one), hours: 2, worked_on: Date.new(2026, 10, 9))
      night!
      flag = SemosFlag.find_by!(timesheet_id: over.id)
      assert_equal "1.0", flag.data["excess"] unless legacy
      flag.update!(data: flag.data.except("mission_id", "limit", "excess")) if legacy

      token = ApiToken.create!(user: users(:one), hub: @hub, name: "cli")
      patch "/api/v1/missions/#{@mission.id}", params: { duration_kind: "role" }, headers: { "Authorization" => "Bearer #{token.raw_token}" }, as: :json
      assert_response :success
      over.update!(hours: 1.99)
      night!
      assert_equal "pending", flag.reload.status
      assert_nil Semos::Emission.new(@hub, on: Date.current).send(:live_grants)[over.id]
    end
  end

  test "signalement récent : réduite d'au moins le dépassement, la ligne se lève" do
    flag = own_flag_for(members(:two_member))
    assert_equal "1.0", flag.data["excess"]
    flag.timesheet.update!(hours: 1.5)
    night!
    assert_equal "pending", flag.reload.status
    flag.timesheet.update!(hours: 1)
    night!
    assert_equal "lifted", flag.reload.status
  end

  # [mailer, méthode, arguments] des courriers mis en file.
  def mails
    enqueued_jobs.map { _1["arguments"] }.select { _1[0] != "MySemistoMailer" }.map { |a| [ a[0], a[1], a.dig(3, "args") ] }
  end

  def gid(user) = user.to_global_id.to_s

  test "les heures du référent au-delà de l'enveloppe vont au groupe de pilotage, pas au référent" do
    referent = members(:two_member)
    @mission.update!(referent: referent)
    InterfaceGrant.find_or_create_by!(user: users(:one), interface: "financio", hub: @hub)
    Semos::Wallet.activate!(referent, accepted_version: SemosCharter::VERSION)
    sheet(referent.user, hours: 3, worked_on: Date.new(2026, 10, 2))
    sheet(referent.user, hours: 2, worked_on: Date.new(2026, 10, 9))
    clear_enqueued_jobs
    Semos::Control.run!(on: Date.current)
    flag = SemosFlag.sole
    assert_equal [ [ "SemosMailer", "flags_to_review", gid(users(:one)), [ flag.id ] ] ],
                 mails.map { |m, k, args| [ m, k, args[0].dig("user", "_aj_globalid"), args[0]["flag_ids"] ] }
  end

  test "sans groupe de pilotage, les heures du référent vont aux admins du hub, sans lui" do
    referent = members(:two_member)
    @mission.update!(referent: referent)
    Semos::Wallet.activate!(referent, accepted_version: SemosCharter::VERSION)
    sheet(referent.user, hours: 3, worked_on: Date.new(2026, 10, 2))
    sheet(referent.user, hours: 2, worked_on: Date.new(2026, 10, 9))
    clear_enqueued_jobs
    Semos::Control.run!(on: Date.current)
    flag = SemosFlag.sole
    sent = mails.sole
    assert_equal [ "MissionMailer", "envelope_to_review" ], sent[0..1]
    assert_equal [ flag.id ], sent[2][1]
    assert_equal [ users(:one).email_address ], sent[2][2]["to"]
    mail = MissionMailer.envelope_to_review(@mission, [ flag.id ], to: [ users(:one).email_address ])
    assert_equal [ users(:one).email_address ], mail.to
  end
end
