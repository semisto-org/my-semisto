require "test_helper"

# v2, « Envoyer des Semos » (GET /api/v1/my/semos/transfer, POST /api/v1/my/semos/transfers),
# jumeau de l'écran My Semisto `MySemisto::SemosTransfersController`. Ce que ce
# banc gèle :
# - le formulaire : solde, ce qui peut partir (découvert compris), les membres
#   de l'annuaire au portefeuille actif du même hub, jamais soi-même ;
# - l'envoi immédiat, le relevé des deux côtés, l'email au destinataire ;
# - les mêmes refus que la v1 (case non cochée, montant, objet, soi-même,
#   plancher, portefeuille gelé), sans rien écrire ;
# - un geste de l'écran : refusé à un jeton Bearer et en prise d'identité ;
# - réservé aux membres de l'association et à qui a un portefeuille.
# Personnes et montants fictifs.
class ApiMySemosTransfersTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    travel_to Time.zone.local(2026, 10, 20, 12, 0)
    @wallonie = hubs(:wallonie)
    @catalunya = hubs(:catalunya)
    [ @wallonie, @catalunya ].each do |hub|
      hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 10, 1)))
      SemosAccount.ensure_for!(hub)
    end
    @me = person("camille.essai@exemple.org", "Camille Essai", @wallonie)
    @noe = person("noe.fictif@exemple.org", "Noé Fictif", @wallonie, city: "Namur")
    activate!(@me)
    activate!(@noe)
  end

  teardown { travel_back }

  def person(email, name, *hubs, city: "", directory: true)
    user = User.create!(email_address: email, password: "password")
    user.member.update!(name: name, city: city, visible_in_directory: directory)
    hubs.each { |hub| Membership.create!(user: user, hub: hub, role: "member") }
    user
  end

  def activate!(user) = Semos::Wallet.activate!(user.member, accepted_version: SemosCharter::VERSION)
  def wallet(user) = SemosAccount.wallet_of(user.member)
  def body = JSON.parse(response.body)

  # One key per filled form, as the screen does: a fresh one unless the test replays.
  def send_semos(headers: ORIGIN, key: SecureRandom.uuid, **params)
    headers = headers.merge("Idempotency-Key" => key) if key
    post "/api/v1/my/semos/transfers", headers: headers, as: :json,
         params: { recipient_id: @noe.member.id, amount: "2", memo: "Greffe de pommiers", confirm: true }.merge(params)
  end

  test "the form: balance, what can leave with the overdraft, and the directory's active wallets of the same hub" do
    ines = person("ines.exemple@exemple.org", "Inès Exemple", @wallonie)
    activate!(ines)
    hidden = person("cache.exemple@exemple.org", "Caché Exemple", @wallonie, directory: false)
    activate!(hidden)
    elsewhere = person("ailleurs.exemple@exemple.org", "Ailleurs Exemple", @catalunya)
    activate!(elsewhere)
    frozen = person("gele.exemple@exemple.org", "Gelé Exemple", @wallonie)
    activate!(frozen).freeze_wallet!
    person("sans.portefeuille@exemple.org", "Sans Portefeuille", @wallonie)
    sign_in_as @me

    get "/api/v1/my/semos/transfer"
    assert_response :success
    d = body["my_semos_transfer"]
    assert_equal [ "active", 500, 1000, Semos::Transfer::MEMO_MAX ], d.values_at("status", "balance_cents", "spendable_cents", "memo_max")
    assert_equal [ "Inès Exemple", "Noé Fictif" ], d["recipients"].map { _1["name"] }, "the directory's active wallets of my hub, never me"
    noe = d["recipients"].last
    assert_equal [ @noe.member.id, "Namur", "NF" ], noe.values_at("id", "city", "initials")
    assert_match(/\A#\h{6}\z/, noe["color"])
    assert_nil noe["avatar_url"]
    assert_equal %w[avatar_url city color id initials name], noe.keys.sort, "nothing more than the v1 card shows"
  end

  test "sending is immediate: both statements move and the recipient gets an email" do
    sign_in_as @me
    assert_enqueued_emails 1 do
      send_semos(amount: "2,5", memo: "  Greffe   de pommiers ")
    end
    assert_response :created
    d = body["my_semos_transfer"]
    assert_equal [ 250, "Noé Fictif" ], d.values_at("amount_cents", "recipient_name")
    assert_equal I18n.t("my_semisto.semos_transfers.sent", amount: Semos.amount(250), name: "Noé Fictif"), d["message"]
    assert_equal 250, wallet(@me).balance_cents
    assert_equal 750, wallet(@noe).balance_cents
    entry = SemosEntry.find(d["entry_id"])
    assert_equal [ "transfer", "Greffe de pommiers", 250 ], [ entry.kind, entry.memo, entry.amount_cents ]
  end

  test "the overdraft is the limit: up to the floor, not a hundredth more" do
    sign_in_as @me
    send_semos(amount: "10,01")
    assert_response :unprocessable_content
    assert_equal "transfer_refused", body.dig("error", "code")
    assert_equal 500, wallet(@me).balance_cents

    send_semos(amount: "10")
    assert_response :created
    assert_equal(-500, wallet(@me).balance_cents)
  end

  test "the v1 refusals, and nothing is written" do
    sign_in_as @me
    checkboxes = {
      { confirm: false } => [ "confirm_required", I18n.t("my_semisto.semos_transfers.confirm_required") ],
      { confirm: nil } => [ "confirm_required", I18n.t("my_semisto.semos_transfers.confirm_required") ],
      { amount: "0" } => [ "transfer_refused", I18n.t("semos.transfer.errors.amount").upcase_first ],
      { amount: "-2" } => [ "transfer_refused", I18n.t("semos.transfer.errors.amount").upcase_first ],
      { amount: "1,234" } => [ "transfer_refused", I18n.t("semos.transfer.errors.amount").upcase_first ],
      { amount: "1.000,50" } => [ "transfer_refused", I18n.t("semos.transfer.errors.amount").upcase_first ],
      { memo: "   " } => [ "transfer_refused", I18n.t("semos.transfer.errors.memo").upcase_first ],
      { memo: "x" * 141 } => [ "transfer_refused", I18n.t("semos.transfer.errors.memo_too_long", max: 140).upcase_first ],
      { recipient_id: @me.member.id } => [ "transfer_refused", I18n.t("semos.transfer.errors.no_recipient").upcase_first ],
      { recipient_id: nil } => [ "transfer_refused", I18n.t("semos.transfer.errors.no_recipient").upcase_first ]
    }
    assert_no_enqueued_emails do
      assert_no_difference -> { SemosEntry.count } do
        checkboxes.each do |params, (code, message)|
          send_semos(**params)
          assert_response :unprocessable_content, params.inspect
          assert_equal [ code, message ], body["error"].values_at("code", "message"), params.inspect
        end
      end
    end
  end

  test "a recipient outside the list is refused: hidden from the directory, another hub, a frozen wallet" do
    hidden = person("cache.exemple@exemple.org", "Caché Exemple", @wallonie, directory: false)
    activate!(hidden)
    elsewhere = person("ailleurs.exemple@exemple.org", "Ailleurs Exemple", @catalunya)
    activate!(elsewhere)
    sign_in_as @me
    assert_no_difference -> { SemosEntry.count } do
      [ hidden, elsewhere ].each do |other|
        send_semos(recipient_id: other.member.id)
        assert_response :unprocessable_content
        assert_equal "transfer_refused", body.dig("error", "code")
      end
    end
  end

  test "a frozen wallet reads the form but sends nothing" do
    wallet(@me).freeze_wallet!
    sign_in_as @me
    get "/api/v1/my/semos/transfer"
    assert_equal "frozen", body.dig("my_semos_transfer", "status")
    assert_no_difference -> { SemosEntry.count } do
      send_semos
    end
    assert_response :unprocessable_content
    assert_equal "transfer_refused", body.dig("error", "code")
  end

  test "a replay of the same form pays once and answers with the first result" do
    sign_in_as @me
    key = SecureRandom.uuid
    before = wallet(@me).balance_cents
    assert_difference -> { SemosEntry.count }, 1 do
      assert_enqueued_emails 1 do
        send_semos(key: key)
        assert_response :created
        first = body["my_semos_transfer"]
        send_semos(key: key)
        assert_response :ok
        assert_equal first, body["my_semos_transfer"], "the replay gives the first entry back"
        send_semos(key: key, amount: "5", memo: "Autre chose")
        assert_equal first["entry_id"], body.dig("my_semos_transfer", "entry_id"), "the key decides, not the body"
      end
    end
    assert_equal before - 200, wallet(@me).reload.balance_cents, "2 Semos left, once"

    assert_difference -> { SemosEntry.count }, 1, "a new form is a new transfer" do
      send_semos
    end
    assert_response :created
  end

  test "a concurrent replay refused by the floor, once the first send has left, answers with the first result" do
    sign_in_as @me
    get "/api/v1/my/semos/transfer"
    spendable = body.dig("my_semos_transfer", "spendable_cents")
    amount = format("%d.%02d", spendable / 100, spendable % 100)
    key = SecureRandom.uuid
    send_semos(key: key, amount: amount)
    assert_response :created
    first = body["my_semos_transfer"]

    # The replay ran its lookup while the first send was still in flight: it
    # missed it, then met the floor. The second lookup finds the first send.
    calls = 0
    real = SemosTransferRequest.method(:previous)
    SemosTransferRequest.define_singleton_method(:previous) { |member, k| (calls += 1) == 1 ? nil : real.call(member, k) }
    begin
      assert_no_difference -> { SemosEntry.count } do
        send_semos(key: key, amount: amount)
      end
    ensure
      SemosTransferRequest.define_singleton_method(:previous, real)
    end
    assert_equal 2, calls, "missed once, then found in the rescue"
    assert_response :ok
    assert_equal first, body["my_semos_transfer"]
  end

  test "a transfer rolled back with its transaction tells nobody" do
    assert_no_enqueued_emails do
      ActiveRecord::Base.transaction do
        Semos::Transfer.transfer!(from: @me.member, to: @noe.member, amount: "1", memo: "Greffe")
        raise ActiveRecord::Rollback
      end
    end
    assert_enqueued_emails 1 do
      Semos::Transfer.transfer!(from: @me.member, to: @noe.member, amount: "1", memo: "Greffe")
    end
  end

  test "a refused transfer does not burn its key: the corrected form goes through" do
    sign_in_as @me
    key = SecureRandom.uuid
    send_semos(key: key, memo: "")
    assert_response :unprocessable_content
    assert_difference -> { SemosEntry.count }, 1 do
      send_semos(key: key)
    end
    assert_response :created
  end

  test "another member's key is their own: the same key from me still pays" do
    sign_in_as @noe
    key = SecureRandom.uuid
    send_semos(key: key, recipient_id: @me.member.id)
    assert_response :created
    sign_in_as @me
    assert_difference -> { SemosEntry.count }, 1 do
      send_semos(key: key)
    end
    assert_response :created
  end

  test "without an idempotency key, nothing leaves" do
    sign_in_as @me
    assert_no_difference -> { SemosEntry.count } do
      send_semos(key: nil)
    end
    assert_response :unprocessable_content
    assert_equal [ "idempotency_key_required", I18n.t("my_semisto.semos_transfers.idempotency_key_required") ],
                 body["error"].values_at("code", "message")
    send_semos(key: "court")
    assert_equal "idempotency_key_required", body.dig("error", "code")
  end

  test "a token without the member-space scope reads nothing" do
    token = ApiToken.create!(user: @me, hub: @wallonie, name: "essai", scopes: [ "financio" ])
    get "/api/v1/my/semos/transfer", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :forbidden
    assert_equal "insufficient_scope", body.dig("error", "code")
  end

  test "money leaves from the screen only: a Bearer token reads the form but gets 403 screen_only" do
    token = ApiToken.create!(user: @me, hub: @wallonie, name: "essai", scopes: [ "projecto" ])
    bearer = { "Authorization" => "Bearer #{token.raw_token}" }
    get "/api/v1/my/semos/transfer", headers: bearer
    assert_response :success
    assert_no_difference -> { SemosEntry.count } do
      send_semos(headers: bearer)
    end
    assert_response :forbidden
    assert_equal "screen_only", body.dig("error", "code")
  end

  test "a write from another origin is refused" do
    sign_in_as @me
    assert_no_difference -> { SemosEntry.count } do
      send_semos(headers: { "Origin" => "https://ailleurs.exemple.org" })
    end
    assert_response :forbidden
    assert_equal "cross_origin", body.dig("error", "code")
  end

  test "while impersonating, the page reads but nothing is sent in the member's name" do
    admin = person("admin.exemple@exemple.org", "Admin Exemple", @wallonie)
    admin.update!(superadmin: true)
    sign_in_as admin
    post switch_hub_path(@wallonie)
    post network_impersonations_path, params: { user_id: @me.id, hub_id: @wallonie.id }
    assert_equal @me, ImpersonationSession.order(:id).last.target_user

    get "/api/v1/my/semos/transfer"
    assert_response :success
    assert_no_difference -> { SemosEntry.count } do
      send_semos
    end
    assert_response :forbidden
    assert_equal [ "impersonation_refused", I18n.t("my_semisto.semos_transfers.impersonation_refused") ], body["error"].values_at("code", "message")
  end

  test "members of the association with a wallet only" do
    # Un compte d'un hub, sans adhésion à l'ASBL.
    product = Hub.create!(name: "Hub d\'essai", slug: "hub-essai").tap(&:ensure_default_structure!)
    outsider = person("ali.produit@exemple.org", "Ali Produit", product)
    outsider.member.member_enrollments.destroy_all
    sign_in_as outsider
    get "/api/v1/my/semos/transfer"
    assert_response :forbidden
    assert_equal "asbl_members_only", body.dig("error", "code")
    send_semos
    assert_response :forbidden

    no_wallet = person("sans.portefeuille@exemple.org", "Sans Portefeuille", @wallonie)
    sign_in_as no_wallet
    get "/api/v1/my/semos/transfer"
    assert_response :not_found
    assert_equal "no_wallet", body.dig("error", "code")
    send_semos
    assert_response :not_found
  end

  test "401 without a session" do
    get "/api/v1/my/semos/transfer"
    assert_response :unauthorized
    send_semos
    assert_response :unauthorized
  end
end
