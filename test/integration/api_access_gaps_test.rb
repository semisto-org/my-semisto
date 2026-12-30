require "test_helper"

# Quatre portes de l'API qui ouvraient plus que l'écran (relevées pendant la
# parité MCP, 2026-10-05) : chacune répond désormais comme l'interface.
class ApiAccessGapsTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)  # admin de Wallonie
    @member = users(:two) # simple membre de Wallonie
    Membership.find_or_create_by!(user: @member, hub: @hub) { |m| m.role = "member" }.update_column(:role, "member")

    # Une session à laquelle le membre n'est PAS invité.
    @session = Project.create!(hub: @hub, name: "Greffe", kind: "academy", creator: @admin, access: "invite_only")
    @session.project_memberships.create!(user: @admin)
    list = @session.install_tool!(kind: "participant_list", name: "Participants", creator: @admin).root_recording
    contact = @hub.contacts.create!(kind: "person", first_name: "Iris", last_name: "Leduc", email: "iris@example.com")
    @participant = Recording.compose!(bucket: @session, creator: @admin, parent: list,
                                      recordable: Participant.new(contact: contact, status: "registered", source: "manual"),
                                      title: "Iris").recordable
    @payment = Payment.create!(participant: @participant, kind: "full", amount_cents: 5_000, status: "pending")
  end

  # ── /payments ─────────────────────────────────────────────────────────────

  test "paiements : un non-invité ne voit ni ne touche les paiements d'une session" do
    auth = bearer(@member, %w[projecto])

    get "/api/v1/payments", headers: auth
    assert_response :success
    assert_empty JSON.parse(response.body)["payments"]

    get "/api/v1/payments/#{@payment.id}", headers: auth
    assert_response :not_found

    post "/api/v1/payments/#{@payment.id}/mark_paid", headers: auth
    assert_response :not_found
    assert_equal "pending", @payment.reload.status

    assert_no_difference -> { Payment.count } do
      post "/api/v1/payments", params: { participant_id: @participant.id, amount_cents: 100 }, headers: auth
    end
    assert_response :not_found
  end

  test "paiements : le scope projecto est exigé" do
    grant!(@admin, :administratio, hub: @hub)
    get "/api/v1/payments", headers: bearer(@admin, %w[administratio])
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")

    get "/api/v1/payments", headers: bearer(@admin, %w[projecto])
    assert_response :success
    assert_equal [ @payment.id ], JSON.parse(response.body)["payments"].map { |p| p["id"] }
  end

  # ── /academio/attendances ──────────────────────────────────────────────────

  test "présences : un jeton academio ne vaut que pour les sessions où l'on est invité" do
    grant!(@member, :academio, hub: @hub)
    auth = bearer(@member, %w[academio])
    entry = ScheduleEntry.new(starts_at: 1.week.from_now, ends_at: 1.week.from_now + 3.hours)
    entry_rec = Recording.compose!(bucket: @session, creator: @admin, recordable: entry, title: "Séance 1")
    Attendance.create!(participant: @participant, schedule_entry: entry_rec.recordable, present: true)

    get "/api/v1/academio/attendances", headers: auth
    assert_response :success
    assert_empty JSON.parse(response.body)["attendances"]

    assert_no_difference -> { Attendance.count } do
      post "/api/v1/academio/attendances",
           params: { participant_id: @participant.id, schedule_entry_id: entry_rec.recordable_id, present: false },
           headers: auth
    end
    assert_response :not_found
  end

  # ── /administratio/mileage_claims ──────────────────────────────────────────

  test "notes kilométriques : un membre ne lit que les siennes, un admin toutes" do
    grant!(@member, :administratio, hub: @hub)
    grant!(@admin, :administratio, hub: @hub)
    mine = @hub.mileage_claims.create!(user: @member, kilometers: 40, period: "01/2026")
    other = @hub.mileage_claims.create!(user: @admin, kilometers: 80, period: "01/2026")

    member_auth = bearer(@member, %w[administratio])
    get "/api/v1/administratio/mileage_claims", headers: member_auth
    assert_response :success
    assert_equal [ mine.id ], JSON.parse(response.body)["mileage_claims"].map { |c| c["id"] }

    get "/api/v1/administratio/mileage_claims/#{other.id}", headers: member_auth
    assert_response :not_found

    get "/api/v1/administratio/mileage_claims", headers: bearer(@admin, %w[administratio])
    assert_equal [ mine.id, other.id ].sort, JSON.parse(response.body)["mileage_claims"].map { |c| c["id"] }.sort
  end

  # ── DELETE /projects/{id}/people/{user_id} ──────────────────────────────────

  test "retirer une personne : soi-même ou admin, et jamais le dernier humain" do
    project = Project.create!(hub: @hub, name: "Haie", kind: "circle", creator: @admin, access: "all_access")
    project.project_memberships.create!(user: @admin)
    project.project_memberships.create!(user: @member)
    member_auth = bearer(@member, %w[projecto])

    delete "/api/v1/projects/#{project.id}/people/#{@admin.id}", headers: member_auth
    assert_response :forbidden
    assert_equal "not_allowed", JSON.parse(response.body).dig("error", "code")
    assert project.project_memberships.exists?(user: @admin)

    delete "/api/v1/projects/#{project.id}/people/#{@member.id}", headers: member_auth
    assert_response :no_content

    delete "/api/v1/projects/#{project.id}/people/#{@admin.id}", headers: bearer(@admin, %w[projecto])
    assert_response :unprocessable_content
    assert_equal "last_member", JSON.parse(response.body).dig("error", "code")
    assert project.project_memberships.exists?(user: @admin)
  end

  private

  def bearer(user, scopes)
    { "Authorization" => "Bearer #{ApiToken.create!(user: user, hub: @hub, name: 'test', scopes: scopes).raw_token}" }
  end
end
