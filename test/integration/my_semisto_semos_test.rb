require "test_helper"

# Semos phase 3 (epic #826, ISC-212, ISC-1601) — « Mes Semos » dans My Semisto :
# la charte à accepter pour activer, puis le solde et l'historique. Tant qu'aucun
# hub n'a de règle, rien ne change pour le membre (carte d'attente, entrée
# « bientôt »).
class MySemistoSemosTest < ActionDispatch::IntegrationTest
  include PortailSurHoteDedie

  setup do
    MySemisto::AuthThrottle.reset!
    @member = members(:one_member)
    @hub = hubs(:wallonie)
  end

  teardown { MySemisto::AuthThrottle.reset! }

  def sign_in_portal(member = @member)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(member) }
  end

  def open_semos!
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 1, 1)))
  end

  def assert_body(text) = assert_match CGI.escapeHTML(text), response.body

  # Le cadre de l'app (son pied, le solde, l'entrée « Mes Semos ») n'est pas porté par
  # l'adresse dédiée, et l'accueil comme « Mes Semos » renvoient vers l'app React : la
  # règle du cadre se lit sur la page v1 que l'adresse de l'app sert encore avec
  # `?ancienne=1`, celle de la personne en prise d'identité (avec son cadre).
  def lire_dans_le_cadre(path, member = @member)
    sur_l_adresse_de_l_app do
      get "/my/auth/verify", params: { token: MySemisto::Token.generate_impersonation_token(member) }
      get path, params: { ancienne: 1 }
      assert_response :success
    end
  end

  test "sans règle, l'accueil garde la carte d'attente et l'entrée reste « bientôt »" do
    lire_dans_le_cadre("/my")
    assert_body I18n.t("my_semisto.wallet.balance")
    # Le cadre ne propose « Mes Semos » qu'une fois les Semos ouverts.
    assert_select "a.my-nav-item[href='/my/semos']", 0
    assert_select "[data-testid=cadre-semos]", 0
    assert_select "[data-testid=semos-wallet-card]", 0

    sign_in_portal
    get "/my/semos"
    assert_response :success
    assert_select "[data-testid=semos-not-open]"
  end

  # 2026-10-28 (Michael) — « Mes Semos » quitte la liste de la barre : le
  # portefeuille vit dans le pied, au-dessus de la photo de profil.
  test "Semos ouverts : le portefeuille s'allume dans le pied et la carte invite à activer" do
    open_semos!
    lire_dans_le_cadre("/my")
    assert_select "a.my-nav-item[href='/my/semos']", 0
    assert_select "[data-testid=cadre-pied] a[data-testid=cadre-semos][href='/my/semos'][aria-label=?]",
                  I18n.t("cadre.semos.activer")
    assert_select "[data-testid=cadre-semos-solde]", 0
    assert_select "[data-testid=semos-wallet-card]", text: /#{I18n.t("my_semisto.dashboard_wallet.activate")}/
  end

  test "activer : lire la charte, cocher, valider — le portefeuille s'ouvre avec 5 Semos" do
    open_semos!
    sign_in_portal
    get "/my/semos"
    assert_select "[data-testid=semos-charter] li", 12
    assert_select "input[type=checkbox][required][data-testid=semos-accept-checkbox]"
    assert_body I18n.t("my_semisto.semos.initial_credit_hint", amount: "5")

    post "/my/semos/activation", params: { charter_version: SemosCharter::VERSION, charter_read: "1" }
    assert_redirected_to "/my/semos"
    follow_redirect!
    assert_body I18n.t("my_semisto.semos.activated")
    assert_select "[data-testid=semos-balance]", text: /5 Semos/
    assert_select "[data-testid=semos-line]", 1
    assert_body I18n.t("semos.entries.kinds.initial_grant")
    assert_equal 1, SemosCharterAcceptance.where(member: @member).count

    lire_dans_le_cadre("/my")
    assert_select "[data-testid=semos-wallet-card]", text: /5 Semos/
    assert_select "[data-testid=cadre-pied] [data-testid=cadre-semos]" do
      assert_select "[data-testid=cadre-semos-solde]", text: "5"
    end
  end

  test "le solde du pied suit le portefeuille et précède la photo de profil" do
    open_semos!
    wallet = Semos::Wallet.activate!(@member, accepted_version: SemosCharter::VERSION)
    lire_dans_le_cadre("/my/semos")
    footer = css_select("[data-testid=cadre] [data-testid=cadre-pied]").first
    semos = footer.at_css("[data-testid=cadre-semos]")
    assert_equal "page", semos["aria-current"]
    assert_equal I18n.t("cadre.semos.aide", amount: Semos.amount(wallet.balance_cents)), semos["data-cadre-libelle"]
    links = footer.css("a").map { |a| a["data-testid"] }
    assert_operator links.index("cadre-semos"), :<, links.index("cadre-identity")
  end

  test "une version de charte périmée est refusée, sans rien ouvrir" do
    open_semos!
    sign_in_portal
    post "/my/semos/activation", params: { charter_version: SemosCharter::VERSION + 1 }
    assert_redirected_to "/my/semos"
    follow_redirect!
    assert_body I18n.t("semos.wallet.errors.charter_not_accepted").upcase_first
    assert_nil SemosAccount.wallet_of(@member)
  end

  test "relire la charte dit la version acceptée et sa date" do
    open_semos!
    Semos::Wallet.activate!(@member, accepted_version: SemosCharter::VERSION)
    sign_in_portal
    get "/my/semos/charter"
    assert_response :success
    assert_select "[data-testid=semos-charter] li", 12
    assert_select "[data-testid=semos-acceptance]", text: /version #{SemosCharter::VERSION}/
  end

  test "un admin qui ouvre le portail d'un membre ne peut pas accepter la charte à sa place" do
    open_semos!
    admin = users(:one)
    hub = admin.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: admin, interface: "contacto", hub: hub)
    contact = hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Martin",
                                   email: "lea@example.com", member: @member)
    sign_in_as admin
    post impersonate_contacto_contact_path(contact)
    token = Rack::Utils.parse_query(URI(response.location).query)["token"]
    get "/my/auth/verify", params: { token: token }

    get "/my/semos"
    assert_response :success
    post "/my/semos/activation", params: { charter_version: SemosCharter::VERSION }
    assert_redirected_to "/my/semos"
    follow_redirect!
    assert_body I18n.t("my_semisto.semos.impersonation_refused")
    assert_nil SemosAccount.wallet_of(@member)
  end

  test "un porteur de jardin qui n'est pas membre de l'ASBL n'a pas de Semos" do
    open_semos!
    outsider = Member.create!(email: "porteur-semos@example.com", name: "Porteur", locale: "fr")
    sign_in_portal(outsider)
    get "/my/semos"
    assert_response :redirect
  end

  test "les heures « Semos » du pointage s'annoncent pour la nuit, puis entrent dans l'historique" do
    open_semos!
    Semos::Wallet.activate!(@member, accepted_version: SemosCharter::VERSION)
    @hub.ensure_default_structure!
    project = Project.create!(hub: @hub, name: "Verger partagé", kind: "circle", creator: users(:one), time_tracking_enabled: true)
    Recording.compose!(bucket: project, creator: users(:one), parent: nil, title: "temps",
                       recordable: Timesheet.new(user: users(:one), hours: 3, billable: false, worked_on: Date.yesterday))
    sign_in_portal

    get "/my/semos"
    assert_select "[data-testid=semos-pending]", text: /#{Regexp.escape(I18n.t("my_semisto.semos.pending_tonight", amount: "3"))}/

    SemosEmissionJob.perform_now
    get "/my/semos"
    assert_select "[data-testid=semos-pending]", 0
    assert_select "[data-testid=semos-balance]", text: /8 Semos/
    assert_select "[data-testid=semos-line]", text: /Verger partagé/
    assert_body I18n.t("semos.entries.kinds.volunteer_grant")
  end

  test "la part offerte sur une facture de design s'annonce pour la nuit, puis entre dans l'historique" do
    open_semos!
    Semos::Wallet.activate!(@member, accepted_version: SemosCharter::VERSION)
    @hub.ensure_default_structure!
    design = Project.create!(hub: @hub, name: "Jardin de Léa", kind: "design", creator: users(:one), access: "all_access")
    contact = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Martin", email: "lea@example.com", member: @member)
    ProjectHolder.create!(project: design, contact: contact, primary: true)
    Revenue.create!(hub: @hub, structure: Structure.default_for(@hub), name: "Acompte", project: design, status: "received",
                    date: Date.yesterday, received_at: Date.yesterday, vat_rate: "21", amount_excl_vat_cents: 240_000)
    sign_in_portal

    get "/my/semos"
    assert_select "[data-testid=semos-pending-client-share]", text: /#{Regexp.escape(I18n.t("my_semisto.semos.pending_client_share", amount: "3"))}/

    SemosInvoicesJob.perform_now
    get "/my/semos"
    assert_select "[data-testid=semos-pending-client-share]", 0
    assert_select "[data-testid=semos-balance]", text: /8 Semos/
    assert_select "[data-testid=semos-line]", text: /Jardin de Léa/
    assert_body I18n.t("semos.entries.kinds.client_share")
  end
end
