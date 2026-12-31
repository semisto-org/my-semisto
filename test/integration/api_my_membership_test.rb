require "test_helper"

# v2, « Mon adhésion » (GET /api/v1/my/membership et la demande « devenir
# effectif »), jumelle de l'écran My Semisto `MySemisto::MembershipController`.
# Ce que ce banc gèle :
# - le statut, membre depuis, effectif depuis, la cotisation en mots (la
#   dernière situation qui fait foi) et le lien pour régler celle en attente ;
# - les AG des périodes effectives seulement ;
# - la demande : enregistrée, e-mails au demandeur et aux admins, datée de la
#   prochaine AG ; jamais pour un effectif, jamais deux, jamais l'adhésion d'un autre ;
# - l'argent et la gouvernance sont des gestes de l'écran : un jeton lit sans le
#   lien de paiement et ne demande rien (403 screen_only) ; la prise d'identité
#   ne demande pas au nom de la personne ;
# - réservé aux membres de l'association, 404 sans fiche.
# Personnes fictives.
class ApiMyMembershipTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  SAME_ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @user = users(:one)
    @member = @user.member
    @hub = hubs(:wallonie)
    @member.member_enrollments.destroy_all
    @enrollment = MemberEnrollment.create!(member: @member, hub: @hub, structure: structures(:semisto_asbl), status: "active",
                                           membership_type: "adherent", joined_on: Date.new(2026, 1, 10))
    sign_in_as @user
  end

  def body = JSON.parse(response.body)
  def header_token
    token = ApiToken.create!(user: @user, name: "projecto-#{SecureRandom.hex(3)}", scopes: %w[projecto])
    { "Authorization" => "Bearer #{token.raw_token}", "X-Hub-Id" => @hub.id.to_s }
  end

  def read(headers = {})
    get "/api/v1/my/membership", headers: headers
    assert_response :success
    body["member_membership"]
  end

  def ask_for(params) = post("/api/v1/my/membership/full_member_request", params: params, headers: SAME_ORIGIN, as: :json)

  test "l'adhésion : statut, membre depuis, cotisation à régler et son lien, l'effectif à demander" do
    fee = @enrollment.membership_fees.create!(hub: @hub, starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 12, 31),
                                             amount_cents: 2000, source: "paid_online", status: "pending")
    payment = Payment.create!(payable: fee, amount_cents: 2000, kind: "full", status: "pending")

    e = read["enrollments"].sole
    assert_equal "adherent", e["type"]
    assert_equal I18n.t("my_semisto.membership.type_adherent"), e["type_label"]
    assert_equal "10 janvier 2026", e["joined_on"]
    assert_nil e["effectif_since"]
    assert_nil e["hub"], "un seul hub : il n'est pas nommé"
    assert_match "à régler", e["fee"]
    assert_includes e["pay"]["url"], "/pay/#{payment.pay_token}"
    assert_match "20,00", e["pay"]["label"]
    assert_equal({ "pending" => nil }, e["full_member_request"])
    assert_empty read["assemblies"]
    assert read["can_request"]
  end

  test "un jeton lit l'adhésion sans le lien de paiement, et ne demande pas à devenir effectif" do
    fee = @enrollment.membership_fees.create!(hub: @hub, starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 12, 31),
                                             amount_cents: 2000, source: "paid_online", status: "pending")
    Payment.create!(payable: fee, amount_cents: 2000, kind: "full", status: "pending")
    headers = header_token
    reset!
    assert_nil read(headers)["enrollments"].sole["pay"]

    assert_no_difference -> { FullMemberRequest.count } do
      post "/api/v1/my/membership/full_member_request", params: { enrollment_id: @enrollment.id }, headers: headers, as: :json
    end
    assert_response :forbidden
    assert_equal "screen_only", body.dig("error", "code")
  end

  test "devenir effectif : demande enregistrée, e-mails, avis daté de l'AG ; pas deux fois ; pas l'adhésion d'un autre" do
    @hub.general_assemblies.create!(held_on: 1.month.from_now.to_date, title: "AG d'hiver")
    @hub.memberships.find_by(role: "admin") || @hub.memberships.create!(user: users(:two), role: "admin")
    admins = @hub.memberships.where(role: "admin").count

    assert_difference -> { FullMemberRequest.pending.count }, 1 do
      assert_enqueued_emails 1 + admins do
        ask_for enrollment_id: @enrollment.id, motivation: "Je veux voter."
      end
    end
    assert_response :success
    assert_match "AG du", body["notice"]
    assert_equal "Je veux voter.", @enrollment.full_member_requests.pending.sole.motivation
    assert_match "Demande envoyée le", body.dig("member_membership", "enrollments", 0, "full_member_request", "pending")

    assert_no_difference -> { FullMemberRequest.count } do
      ask_for enrollment_id: @enrollment.id
    end
    assert_response :unprocessable_content
    assert_equal "request_pending", body.dig("error", "code")

    other = MemberEnrollment.create!(member: Member.create!(email: "autre@exemple.org", name: "Autre Personne"),
                                     hub: @hub, status: "active", joined_on: Date.current)
    ask_for enrollment_id: other.id
    assert_response :not_found

    ask_for enrollment_id: @enrollment.id, motivation: { "x" => 1 }
    assert_response :unprocessable_content
  end

  test "une motivation de plus de 2000 caractères est refusée au champ, rien n'est enregistré" do
    assert_no_difference -> { FullMemberRequest.count } do
      ask_for enrollment_id: @enrollment.id, motivation: "x" * (FullMemberRequest::MOTIVATION_MAX + 1)
    end
    assert_response :unprocessable_content
    assert_equal "invalid", body.dig("error", "code")
    assert_equal [ I18n.t("my_semisto.membership.motivation_too_long", max: 2000) ], body.dig("error", "fields", "motivation")

    ask_for enrollment_id: @enrollment.id, motivation: "x" * FullMemberRequest::MOTIVATION_MAX
    assert_response :success
  end

  test "un effectif : statut, effectif depuis, pas de demande ; les AG de ses périodes seulement" do
    covered = @hub.general_assemblies.create!(held_on: Date.new(2026, 9, 12), title: "AG couverte")
    @hub.general_assemblies.create!(held_on: Date.new(2025, 6, 14), title: "AG hors période")
    covered.documents.attach(io: StringIO.new("PV"), filename: "pv.txt", content_type: "text/plain")
    @enrollment.change_type!("effectif", effective_on: Date.new(2026, 8, 1))

    m = read
    e = m["enrollments"].sole
    assert_equal "effectif", e["type"]
    assert_equal "1 août 2026", e["effectif_since"]
    assert_nil e["full_member_request"]
    assert_equal [ "AG couverte" ], m["assemblies"].map { _1["title"] }
    assert_equal "/my/assemblies/#{covered.id}", m["assemblies"].sole["url"]
    assert_equal "1 document", m["assemblies"].sole["documents"]

    ask_for enrollment_id: @enrollment.id
    assert_response :unprocessable_content
    assert_equal "already_effectif", body.dig("error", "code")
  end

  test "réservée aux membres de l'association ; 404 sans fiche ; la prise d'identité lit sans demander" do
    target = users(:two)
    MemberEnrollment.where(member: target.member).destroy_all
    MemberEnrollment.create!(member: target.member, hub: @hub, status: "active", membership_type: "adherent", joined_on: Date.current)

    MemberEnrollment.where(member: @member).destroy_all
    get "/api/v1/my/membership"
    assert_response :forbidden
    assert_equal "not_a_member", body.dig("error", "code")

    @user.update!(superadmin: true)
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: target.id, hub_id: @hub.id }
    m = read
    assert_not m["can_request"]
    ask_for enrollment_id: target.member.member_enrollments.sole.id
    assert_response :forbidden
    assert_equal "impersonation_refused", body.dig("error", "code")
    assert_equal I18n.t("my_semisto.membership.impersonation_refused"), body.dig("error", "message")

    reset!
    without = User.create!(full_name: "Noa Inconnue", email_address: "noa@exemple.org", password: "password123noa")
    @hub.memberships.create!(user: without, role: "member")
    without.update_columns(member_id: nil)
    sign_in_as without
    get "/api/v1/my/membership"
    assert_response :not_found
  end
end
