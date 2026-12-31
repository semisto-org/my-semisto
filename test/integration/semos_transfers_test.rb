require "test_helper"

# Semos (epic #826, D17 b, P33, P34, P50, ISC-1609) — « Envoyer des Semos » dans
# My Semisto : le membre choisit une personne de l'annuaire, un montant et un
# objet, coche la confirmation, et l'envoi part. Sans la case, rien ; en prise
# d'identité, rien.
class SemosTransfersTest < ActionDispatch::IntegrationTest
  include PortalOnDedicatedHost

  include ActionMailer::TestHelper

  setup do
    MySemisto::AuthThrottle.reset!
    travel_to Time.zone.local(2026, 10, 20, 12, 0)
    @hub = hubs(:wallonie)
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 10, 1)))
    SemosAccount.ensure_for!(@hub)
    @member = members(:one_member)
    @lea = members(:two_member)
    @lea.update!(visible_in_directory: true)
    @wallet = Semos::Wallet.activate!(@member, accepted_version: SemosCharter::VERSION)
    @lea_wallet = Semos::Wallet.activate!(@lea, accepted_version: SemosCharter::VERSION)
  end

  teardown do
    MySemisto::AuthThrottle.reset!
    travel_back
  end

  def sign_in_portal(member = @member) = get("/my/auth/verify", params: { token: MySemisto::Token.login_link(member) })

  def assert_body(text) = assert_match CGI.escapeHTML(text), response.body

  def send_semos(**params)
    post "/my/semos/send", params: { recipient_id: @lea.id, amount: "2", memo: "Greffe de pommiers", confirm: "1" }.merge(params)
  end

  test "Mes Semos mène à l'envoi ; la page liste les membres de l'annuaire, présélectionne depuis la fiche" do
    sign_in_portal
    get "/my/semos"
    assert_select "[data-testid=semos-transfer-link][href$='/semos/send']"

    get "/my/semos/send", params: { a: @lea.id }
    assert_response :success
    assert_select "[data-testid=semos-transfer-recipient]", 1
    assert_select "input[name=recipient_id][value='#{@lea.id}'][checked]"
    assert_body "Ton solde\u00A0: 5 Semos. Avec le découvert, tu peux envoyer jusqu'à 10 Semos."
  end

  test "sans la case de confirmation, rien ne part ; avec, c'est envoyé et la personne est prévenue" do
    sign_in_portal
    send_semos(confirm: nil)
    assert_response :unprocessable_content
    assert_body I18n.t("my_semisto.semos_transfers.confirm_required")
    assert_select "input[name=memo][value='Greffe de pommiers']" # rien n'est perdu
    assert_equal 0, SemosEntry.where(kind: "transfer").count

    assert_enqueued_emails(1) { send_semos }
    assert_redirected_to "/my/semos"
    follow_redirect!
    assert_body "C'est envoyé\u00A0: 2 Semos à Two. Un email l'a prévenu·e."
    assert_select "[data-testid=semos-line]", text: /à Two · Greffe de pommiers/
    assert_equal 700, @lea_wallet.balance_cents
  end

  test "un refus du registre s'affiche en clair, le formulaire garde la saisie" do
    sign_in_portal
    send_semos(amount: "11")
    assert_response :unprocessable_content
    assert_body "Solde insuffisant"
    assert_select "input[name=amount][value='11']"
  end

  test "sans personne à qui envoyer, la page le dit" do
    @lea.update!(visible_in_directory: false)
    sign_in_portal
    get "/my/semos/send"
    assert_select "[data-testid=semos-transfer-empty]"
  end

  test "un admin qui ouvre le portail d'un membre ne peut pas envoyer à sa place" do
    admin = users(:one)
    hub = admin.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: admin, interface: "contacto", hub: hub)
    contact = hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Martin", email: "lea@example.com", member: @member)
    sign_in_as admin
    post impersonate_contacto_contact_path(contact)
    get "/my/auth/verify", params: { token: Rack::Utils.parse_query(URI(response.location).query)["token"] }

    get "/my/semos/send"
    assert_response :success
    send_semos
    assert_body I18n.t("my_semisto.semos_transfers.impersonation_refused")
    assert_equal 0, SemosEntry.where(kind: "transfer").count
  end

  test "la fiche de l'annuaire propose d'envoyer des Semos, seulement si c'est possible" do
    sign_in_portal
    get "/my/directory/#{@lea.id}"
    assert_select "[data-testid=dir-fiche-semos][href$='/semos/send?a=#{@lea.id}']"

    @lea_wallet.freeze_wallet!
    get "/my/directory/#{@lea.id}"
    assert_select "[data-testid=dir-fiche-semos]", 0
  end

  test "le guide décrit les transferts comme en service" do
    sign_in_portal
    get "/my/semos/guide/spend"
    assert_select "[data-testid=semos-guide-paragraph] .my-semos-soon", 0
  end
end
