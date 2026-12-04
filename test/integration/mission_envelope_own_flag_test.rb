require "test_helper"

# Revue de sécurité de #206 (2026-12-04) : personne ne relit ses propres heures,
# et agrandir l'enveloppe d'une mission ne les libère pas non plus. Le référent
# (par l'écran) ou un admin du hub (par l'API v2) qui agrandit l'enveloppe
# après coup laisse ses heures retenues : quelqu'un d'autre dit ok. Une
# personne qui corrige SA ligne la voit toujours levée la nuit suivante.
class MissionEnvelopeOwnFlagTest < ActionDispatch::IntegrationTest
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

  def sheet(user, hours:, worked_on:)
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
end
