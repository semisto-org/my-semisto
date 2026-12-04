require "test_helper"

# ISC-437 — les paiements par l'API : enregistrer, marquer payé (par le geste du
# modèle), et « qui n'a pas soldé ».
class ApiPaymentsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @token = ApiToken.create!(user: @user, hub: @hub, name: "cli")
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }
    @project = Project.create!(hub: @hub, name: "Formation", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    list_tool = @project.install_tool!(kind: "participant_list", name: "Participants", creator: @user) rescue nil
    parent = list_tool ? list_tool.root_recording :
      Recording.compose!(bucket: @project, creator: @user, recordable: ParticipantList.new, title: "Participants")
    @contact = Contact.create!(hub: @hub, kind: "person", first_name: "Jeanne", last_name: "Test", email: "jeanne@exemple.org")
    category = Recording.compose!(bucket: @project, creator: @user, parent: parent,
                                  recordable: ParticipantCategory.new(label: "Plein tarif", price_cents: 30000), title: "Plein tarif")
    @participant = Recording.compose!(bucket: @project, creator: @user, parent: parent,
                                      recordable: Participant.new(contact_id: @contact.id,
                                                                  participant_category_id: category.recordable_id,
                                                                  status: "registered", source: "manual"),
                                      title: "Jeanne").recordable
  end

  test "enregistrer un paiement puis le marquer payé par le geste du modèle" do
    post "/api/v1/payments", params: { participant_id: @participant.id, amount_cents: 10000, kind: "deposit" }, headers: @auth
    assert_response :created
    payment = JSON.parse(response.body)["payment"]
    assert_equal "pending", payment["status"]

    post "/api/v1/payments/#{payment["id"]}/mark_paid", headers: @auth
    assert_response :success
    assert_equal "paid", JSON.parse(response.body)["payment"]["status"]
    assert Payment.find(payment["id"]).paid_at.present?
  end

  test "outstanding : qui n'a pas soldé, attendu vs payé" do
    Payment.create!(participant: @participant, kind: "deposit", amount_cents: 10000, status: "paid", paid_at: Time.current)
    get "/api/v1/payments/outstanding", headers: @auth
    assert_response :success
    out = JSON.parse(response.body)
    row = out["outstanding"].find { |r| r["participant_id"] == @participant.id }
    assert row, "Jeanne doit apparaître : 300 € attendus, 100 € payés"
    assert_equal 30000, row["expected_cents"]
    assert_equal 10000, row["paid_cents"]
    assert_equal 20000, row["outstanding_cents"]
  end

  test "un paiement d'un autre hub est invisible" do
    autre_projet = Project.create!(hub: hubs(:catalunya), name: "Altres", kind: "circle", creator: @user)
    parent = Recording.compose!(bucket: autre_projet, creator: @user, recordable: ParticipantList.new, title: "P")
    contact = Contact.create!(hub: hubs(:catalunya), kind: "person", first_name: "Nuria", last_name: "X", email: "nuria@exemple.org")
    participant = Recording.compose!(bucket: autre_projet, creator: @user, parent: parent,
                                     recordable: Participant.new(contact_id: contact.id, status: "registered", source: "manual"),
                                     title: "Nuria").recordable
    paiement = Payment.create!(participant: participant, kind: "full", amount_cents: 5000, status: "pending")

    get "/api/v1/payments/#{paiement.id}", headers: @auth
    assert_response :not_found
    get "/api/v1/payments", headers: @auth
    assert_no_match(/Nuria/, response.body)
  end

  # ── Rembourser (ISC-640→642) ───────────────────────────────────────────────

  FakeRefund = Struct.new(:id, :charge, :amount)
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  # L'argent ne part que depuis l'écran : la session, jamais un jeton Bearer.
  def ecran!
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  test "refund : un jeton Bearer est refusé, 403 screen_only, et rien ne part" do
    paiement = Payment.create!(participant: @participant, kind: "full", amount_cents: 12000, status: "paid", paid_at: Time.current)
    never = ->(*_a) { flunk "Stripe ne doit pas être appelé" }
    stub_singleton(Stripe::Refund, :create, never) do
      post "/api/v1/payments/#{paiement.id}/refund", params: { manual: true }, headers: @auth
    end
    assert_response :forbidden
    assert_equal "screen_only", JSON.parse(response.body).dig("error", "code")
    assert_equal "paid", paiement.reload.status
  end

  test "refund : un paiement Stripe encaissé est remboursé par le geste du modèle" do
    ecran!
    paiement = Payment.create!(participant: @participant, kind: "deposit", amount_cents: 35000, status: "paid",
                               paid_at: Time.current, stripe_payment_intent_id: "pi_api_refund")
    create = ->(params, _opts = {}) { FakeRefund.new("re_api", "ch_api", params[:amount] || 35000) }

    stub_singleton(Stripe::Refund, :create, create) do
      post "/api/v1/payments/#{paiement.id}/refund", headers: ORIGIN
    end
    assert_response :success
    body = JSON.parse(response.body)["payment"]
    assert_equal "refunded", body["status"]
    assert_equal "re_api", body["stripe_refund_id"]
    assert_equal "pi_api_refund", body["stripe_payment_intent_id"]
    assert body["refunded_at"].present?
  end

  test "refund manual=true : un paiement hors Stripe est marqué remboursé sans appel Stripe" do
    ecran!
    paiement = Payment.create!(participant: @participant, kind: "full", amount_cents: 12000, status: "paid", paid_at: Time.current)
    never = ->(*_a) { flunk "Stripe ne doit pas être appelé" }
    stub_singleton(Stripe::Refund, :create, never) do
      post "/api/v1/payments/#{paiement.id}/refund", params: { manual: true }, headers: ORIGIN
    end
    assert_response :success
    assert_equal "refunded", JSON.parse(response.body)["payment"]["status"]
  end

  test "refund : un paiement qui ne se rembourse pas répond 422 et dit pourquoi" do
    ecran!
    en_attente = Payment.create!(participant: @participant, kind: "deposit", amount_cents: 10000, status: "pending")
    post "/api/v1/payments/#{en_attente.id}/refund", headers: ORIGIN
    assert_response :unprocessable_content
    error = JSON.parse(response.body)["error"]
    assert_equal "not_refundable", error["code"]
    assert_equal I18n.t("academio.payments.errors.not_paid"), error["message"]
    assert_equal "pending", en_attente.reload.status

    hors_stripe = Payment.create!(participant: @participant, kind: "full", amount_cents: 12000, status: "paid", paid_at: Time.current)
    post "/api/v1/payments/#{hors_stripe.id}/refund", headers: ORIGIN
    assert_response :unprocessable_content
    assert_equal I18n.t("academio.payments.errors.no_stripe"), JSON.parse(response.body)["error"]["message"]
    assert_equal "paid", hors_stripe.reload.status
  end

  test "refund : le paiement d'un autre hub est introuvable" do
    ecran!
    autre_projet = Project.create!(hub: hubs(:catalunya), name: "Altres", kind: "circle", creator: @user)
    parent = Recording.compose!(bucket: autre_projet, creator: @user, recordable: ParticipantList.new, title: "P")
    contact = Contact.create!(hub: hubs(:catalunya), kind: "person", first_name: "Nuria", last_name: "X", email: "nuria2@exemple.org")
    participant = Recording.compose!(bucket: autre_projet, creator: @user, parent: parent,
                                     recordable: Participant.new(contact_id: contact.id, status: "registered", source: "manual"),
                                     title: "Nuria").recordable
    paiement = Payment.create!(participant: participant, kind: "full", amount_cents: 5000, status: "paid", paid_at: Time.current, stripe_payment_intent_id: "pi_altre")

    post "/api/v1/payments/#{paiement.id}/refund", headers: ORIGIN
    assert_response :not_found
    assert_equal "paid", paiement.reload.status
  end

  # La garde du lien en attente se lit SOUS le verrou du participant : la requête
  # `FOR UPDATE` sur la ligne du participant précède la lecture de ses paiements
  # et la création du lien. Deux appels simultanés se suivent donc.
  test "un lien en attente se crée sous le verrou du participant ; le second est refusé" do
    requetes = []
    abonnement = ActiveSupport::Notifications.subscribe("sql.active_record") { |*, charge| requetes << charge[:sql] }
    post "/api/v1/payments", params: { participant_id: @participant.id, amount_cents: 10000 }, headers: @auth
    ActiveSupport::Notifications.unsubscribe(abonnement)
    assert_response :created

    verrou = requetes.index { |q| q.match?(/FROM "participants".*FOR UPDATE/m) }
    insertion = requetes.index { |q| q.start_with?('INSERT INTO "payments"') }
    assert verrou, "le participant doit être verrouillé"
    assert insertion && verrou < insertion, "le verrou précède la création du lien"

    post "/api/v1/payments", params: { participant_id: @participant.id, amount_cents: 10000 }, headers: @auth
    assert_response :unprocessable_content
    assert_equal "pending_payment_exists", JSON.parse(response.body).dig("error", "code")
    assert_equal 1, @participant.payments.count
  end

  test "mark_paid relu sous verrou : un lien annulé entre-temps répond 422 cancelled_payment" do
    lien = Payment.create!(participant: @participant, kind: "full", amount_cents: 10000, status: "pending")
    lien.cancel!
    post "/api/v1/payments/#{lien.id}/mark_paid", headers: @auth
    assert_response :unprocessable_content
    assert_equal "cancelled_payment", JSON.parse(response.body).dig("error", "code")
    assert_nil lien.reload.paid_at
  end
end
