require "test_helper"

# v2 : la fiche d'une inscription (`GET /api/v1/my/academy/sessions/:id/registrations/:registration_id`)
# et le remboursement depuis la fiche (`POST /api/v1/participants/:id/refund_payment`),
# jumeaux de l'écran v1 `participants#edit`. Rembourser, c'est de l'argent : le
# montant entier du paiement, confirmé, jamais deux fois, jamais Stripe en vrai ici.
class ApiAcademyRegistrationTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze
  FakeRefund = Struct.new(:id, :charge, :amount)

  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    sign_in_as @me
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Concevoir sa forêt comestible", kind: "academy", academy_status: "planned",
                               registration_mode: "closed", creator: @me, access: "invite_only")
    @project.project_memberships.create!(user: @me)
    @list = @project.tools.find_by(kind: "participant_list")&.root_recording ||
            @project.install_tool!(kind: "participant_list", name: "Formation", creator: @me).root_recording
    @category = Recording.compose!(bucket: @project, creator: @me, parent: @list,
                                   recordable: ParticipantCategory.new(label: "Participation", price_cents: 30_000, deposit_cents: 10_000), title: "Participation")
    contact = @hub.contacts.create!(kind: "person", first_name: "Nina", last_name: "Exemple", email: "nina@exemple.org", phone: "0400 00 00 00")
    @rec = Recording.compose!(bucket: @project, creator: @me, parent: @list,
                              recordable: Participant.new(contact: contact, status: "registered", source: "form", participant_category_id: @category.recordable_id,
                                                          carpooling: "seeking", departure_city: "Namur", photo_consent: true,
                                                          form_data: { "diet" => "Végétarien" }, registration_question: "Ton terrain ?", registration_answer: "Un verger"),
                              title: "Nina")
    @participant = @rec.recordable
    @participant.update!(internal_note: "<div>À rappeler <strong>lundi</strong></div>")
  end

  def show_path(rec = @rec, list = @list) = "/api/v1/my/academy/sessions/#{list.id}/registrations/#{rec.id}"
  def refund(payment, **params) = post("/api/v1/participants/#{@rec.id}/refund_payment", headers: ORIGIN, params: { payment_id: payment.id, **params }, as: :json)
  def body = JSON.parse(response.body)

  test "the form reads like v1: contact, fields, options, payments with their refund, pending link, emails and answers" do
    stripe = @participant.payments.create!(amount_cents: 10_000, kind: "deposit", status: "paid", paid_at: Time.current, stripe_payment_intent_id: "pi_x")
    bank = @participant.payments.create!(amount_cents: 5_000, kind: "balance", status: "paid", paid_at: Time.current)
    pending = @participant.payments.create!(amount_cents: 15_000, kind: "balance", status: "pending")

    get show_path
    assert_response :success
    r = body["registration"]
    assert_equal @rec.id, r["id"]
    assert_equal({ "id" => @list.id, "name" => @project.name, "url" => "/app/academy/sessions/#{@list.id}" }, r["session"])
    assert r["writable"]
    assert_equal [ "Nina", "Exemple", "nina@exemple.org", "0400 00 00 00" ], r["contact"].values_at("first_name", "last_name", "email", "phone")
    assert_equal @category.id, r.dig("fields", "participant_category_id"), "the tariff is named by its RECORDING id, as PATCH /participants/{id} takes it"
    assert_equal [ "registered", "seeking", "Namur", true ], r["fields"].values_at("status", "carpooling", "departure_city", "photo_consent")
    assert_includes r.dig("fields", "internal_note_html"), "<strong>lundi</strong>"
    assert_equal Participant::STATUSES, r.dig("options", "statuses").map { |s| s["value"] }
    assert_equal [ { "id" => @category.id, "label" => "Participation" } ], r.dig("options", "categories")
    assert_equal [ [ stripe.id, "stripe" ], [ bank.id, "manual" ], [ pending.id, nil ] ], r["payments"].map { |p| [ p["id"], p["refund"] ] }
    assert_equal pending.id, r.dig("pending_payment", "id")
    assert_match %r{/pay/#{pending.reload.pay_token}\z}, r.dig("pending_payment", "url")
    assert r.dig("emails", "can_resend")
    assert_equal [ "Formulaire public", true, "Ton terrain ?", "Un verger" ],
                 [ r.dig("answers", "source_label"), r.dig("answers", "form_empty") == false, r.dig("answers", "question"), r.dig("answers", "answer") ]
    assert_includes r.dig("answers", "fields").map { |f| f["value"] }, "Végétarien"
  end

  test "the session's row now opens the v2 form" do
    get "/api/v1/my/academy/sessions/#{@list.id}"
    row = body.dig("academy_session", "inscriptions").find { |l| l["id"] == @rec.id }
    assert_equal "/app/academy/sessions/#{@list.id}/registrations/#{@rec.id}", row["fiche"]
  end

  test "a registration of another session, or of another hub, is a 404" do
    other = Project.create!(hub: @hub, name: "Autre session", kind: "academy", creator: @me)
    other.project_memberships.create!(user: @me)
    other_list = other.tools.find_by(kind: "participant_list")&.root_recording ||
                 other.install_tool!(kind: "participant_list", name: "Formation", creator: @me).root_recording
    get show_path(@rec, other_list)
    assert_response :not_found

    other_hub = Hub.where.not(id: @hub.id).first
    far = Project.create!(hub: other_hub, name: "Ailleurs", kind: "academy", creator: @me)
    far_list = far.tools.find_by(kind: "participant_list")&.root_recording ||
               far.install_tool!(kind: "participant_list", name: "Formation", creator: @me).root_recording
    contact = other_hub.contacts.create!(kind: "person", first_name: "Zoé", email: "zoe@exemple.org")
    far_rec = Recording.compose!(bucket: far, creator: @me, parent: far_list, recordable: Participant.new(contact: contact, status: "registered"), title: "Zoé")
    get show_path(far_rec, far_list)
    assert_response :not_found
  end

  test "Stripe refund: the full confirmed amount, once; a replay does nothing twice" do
    payment = @participant.payments.create!(amount_cents: 10_000, kind: "deposit", status: "paid", paid_at: Time.current, stripe_payment_intent_id: "pi_api")
    calls = 0
    create = ->(*_a) { calls += 1; FakeRefund.new("re_api", "ch_api", 10_000) }
    stub_singleton(Stripe::Refund, :create, create) do
      refund(payment, amount_cents: 10_000)
      assert_response :success
      assert_equal [ "refunded", false ], [ body.dig("payment", "status"), body["already_refunded"] ]
      assert_equal 0, body.dig("money", "paid_cents")

      refund(payment, amount_cents: 10_000)
      assert_response :success
      assert body["already_refunded"]
    end
    assert_equal 1, calls, "Stripe is asked once"
    assert_equal "re_api", payment.reload.stripe_refund_id
  end

  test "manual refund of a bank payment never calls Stripe; without manual it is refused" do
    payment = @participant.payments.create!(amount_cents: 5_000, kind: "balance", status: "paid", paid_at: Time.current)
    never = ->(*_a) { flunk "Stripe must not be called" }
    stub_singleton(Stripe::Refund, :create, never) do
      refund(payment, amount_cents: 5_000)
      assert_response :unprocessable_content
      assert_equal "not_refundable", body.dig("error", "code")
      assert_equal I18n.t("academio.payments.errors.no_stripe"), body.dig("error", "message")
      assert payment.reload.paid?

      refund(payment, amount_cents: 5_000, manual: true)
      assert_response :success
    end
    assert payment.reload.refunded?
  end

  test "never more than what was paid: the amount must be the payment's own, a pending payment is not refunded" do
    payment = @participant.payments.create!(amount_cents: 5_000, kind: "balance", status: "paid", paid_at: Time.current)
    [ [ { amount_cents: 6_000, manual: true }, :conflict, "amount_changed" ],
      [ { amount_cents: 4_999, manual: true }, :conflict, "amount_changed" ],
      [ { manual: true }, :unprocessable_content, "amount_required" ],
      [ { amount_cents: "50,00", manual: true }, :unprocessable_content, "amount_required" ],
      [ { amount_cents: -5_000, manual: true }, :unprocessable_content, "amount_required" ] ].each do |params, status, code|
      refund(payment, **params)
      assert_response status, params.inspect
      assert_equal code, body.dig("error", "code"), params.inspect
    end
    assert payment.reload.paid?, "nothing refunded"

    pending = @participant.payments.create!(amount_cents: 15_000, kind: "balance", status: "pending")
    refund(pending, amount_cents: 15_000, manual: true)
    assert_response :unprocessable_content
    assert_equal I18n.t("academio.payments.errors.not_paid"), body.dig("error", "message")
    assert_equal "pending", pending.reload.status
  end

  test "a payment of another registration is out of reach" do
    contact = @hub.contacts.create!(kind: "person", first_name: "Léo", email: "leo@exemple.org")
    other = Recording.compose!(bucket: @project, creator: @me, parent: @list, recordable: Participant.new(contact: contact, status: "registered"), title: "Léo")
    payment = other.recordable.payments.create!(amount_cents: 5_000, kind: "balance", status: "paid", paid_at: Time.current)
    refund(payment, amount_cents: 5_000, manual: true)
    assert_response :not_found
    assert payment.reload.paid?
  end

  test "a hub member outside the session (not a member of the project) opens nothing and refunds nothing" do
    payment = @participant.payments.create!(amount_cents: 5_000, kind: "balance", status: "paid", paid_at: Time.current)
    sign_in_as users(:two)
    post switch_hub_path(@hub)
    get show_path
    assert_response :not_found
    refund(payment, amount_cents: 5_000, manual: true)
    assert_response :not_found
    assert payment.reload.paid?
  end

  test "money leaves only from the screen: a Bearer token gets 403 screen_only" do
    payment = @participant.payments.create!(amount_cents: 5_000, kind: "balance", status: "paid", paid_at: Time.current)
    token = ApiToken.create!(user: @me, hub: @hub, name: "cli")
    post "/api/v1/participants/#{@rec.id}/refund_payment", headers: { "Authorization" => "Bearer #{token.raw_token}" },
                                                             params: { payment_id: payment.id, amount_cents: 5_000, manual: true }, as: :json
    assert_response :forbidden
    assert_equal "screen_only", body.dig("error", "code")
    assert payment.reload.paid?
  end

  test "a Stripe refusal reads as a generic French message; Stripe's own words stay in the log" do
    payment = @participant.payments.create!(amount_cents: 10_000, kind: "deposit", status: "paid", paid_at: Time.current, stripe_payment_intent_id: "pi_refus")
    refuse = ->(*_a, **_k) { raise Stripe::InvalidRequestError.new("Charge ch_123 for card ending 4242 has been disputed", "charge") }
    stub_singleton(Stripe::Refund, :create, refuse) { refund(payment, amount_cents: 10_000) }
    assert_response :unprocessable_content
    assert_equal [ "not_refundable", I18n.t("academio.payments.errors.stripe") ], body["error"].values_at("code", "message")
    assert_no_match(/4242|ch_123/, response.body)
    assert payment.reload.paid?
  end

  test "an archived tariff stays in the options, marked inactive, so saving does not detach it" do
    @category.archive!
    get show_path
    r = body["registration"]
    assert_equal @category.id, r.dig("fields", "participant_category_id")
    assert_equal [ { "id" => @category.id, "label" => "Participation (inactif)" } ], r.dig("options", "categories")

    patch "/api/v1/participants/#{@rec.id}", headers: ORIGIN, params: { participant_category_id: @category.id }, as: :json
    assert_response :success
    assert_equal @category.recordable, @participant.reload.participant_category
  end
end
