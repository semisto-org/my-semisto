require "test_helper"

# v2, « Mes Semos » en lecture (GET /api/v1/my/semos/wallet et son relevé). Ce
# que ce banc gèle, d'après l'écran My Semisto (`MySemisto::SemosController`) :
# - mon portefeuille : solde, découvert, fonte à venir, relevé le plus récent
#   d'abord avec le solde après chaque ligne ;
# - jamais le portefeuille ni les mouvements d'un autre ; d'un transfert, seul
#   le nom de l'autre partie ;
# - le portefeuille est global : il s'affiche quel que soit le hub de la
#   session, comme en v1 ; sans portefeuille, un hub où les Semos sont fermés
#   ne propose rien ;
# - pas encore activé : la version de la charte et le crédit d'activation ;
# - réservé aux membres de l'association ; 401 sans session ; rien ne s'écrit.
# Personnes et montants fictifs.
class ApiMySemosTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.local(2026, 10, 20, 12, 0)
    @wallonie = hubs(:wallonie)
    @catalunya = hubs(:catalunya)
    @wallonie.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 10, 1)))
    SemosAccount.ensure_for!(@wallonie)
    @me = personne("camille.essai@exemple.org", "Camille Essai", @wallonie)
    @other_one = personne("noe.fictif@exemple.org", "Noé Fictif", @wallonie)
  end

  teardown { travel_back }

  def personne(email, name, *hubs)
    user = User.create!(email_address: email, password: "password")
    user.member.update!(name: name)
    hubs.each { |hub| Membership.create!(user: user, hub: hub, role: "member") }
    user
  end

  def activer!(user) = Semos::Wallet.activate!(user.member, accepted_version: SemosCharter::VERSION)

  def read(path = "/api/v1/my/semos/wallet", headers: {}, **params)
    get path, params: params, headers: headers
    JSON.parse(response.body)
  end

  test "mon portefeuille : solde, découvert, fonte à venir, relevé du plus récent au plus ancien" do
    activer!(@me)
    activer!(@other_one)
    Semos::Transfer.transfer!(from: @me.member, to: @other_one.member, amount: "2,5", memo: "Greffe de pommiers")
    sign_in_as @me

    body = read["my_semos"]
    assert_response :success
    assert_equal "portefeuille", body["etat"]
    assert_equal "2026-10-20", body["aujourdhui"]
    assert_nil body["activation"]
    p = body["portefeuille"]
    assert_equal [ "active", 250, -500 ], p.values_at("status", "balance_cents", "floor_cents")
    # 3 % de 2,5 Semos = 7,5 centi-Semos, arrondi par MonthEnd.amount_for.
    assert_equal({ "on" => "2026-11-01", "amount_cents" => 8 }, p["next_demurrage"])
    assert_equal [ 0, 0, 0 ], p.values_at("pending_hours_cents", "held_hours_cents", "pending_client_share_cents")
    assert_nil p["nouvelle_charte"]

    statement = read("/api/v1/my/semos/wallet/entries")["my_semos_entries"]
    assert_equal 2, statement["total"]
    assert_equal [ %w[transfer Transfert], %w[initial_grant Crédit\ d'activation] ], statement["lignes"].map { _1.values_at("kind", "label") }
    assert_equal [ -250, 500 ], statement["lignes"].map { _1["amount_cents"] }
    assert_equal [ 250, 500 ], statement["lignes"].map { _1["balance_after_cents"] }
    assert_equal "à Noé Fictif · Greffe de pommiers", statement["lignes"].first["detail"]
    assert_equal "2026-10-20", statement["lignes"].first["occurred_on"]

    page = read("/api/v1/my/semos/wallet/entries", limit: 1, offset: 1)["my_semos_entries"]
    assert_equal [ "initial_grant" ], page["lignes"].map { _1["kind"] }
    assert_equal 2, page["total"]
  end

  test "jamais le portefeuille ni les mouvements d'un autre membre" do
    third_party = personne("ines.exemple@exemple.org", "Inès Exemple", @wallonie)
    [ @me, @other_one, third_party ].each { activer!(_1) }
    Semos::Transfer.transfer!(from: @other_one.member, to: third_party.member, amount: "3", memo: "Boutures de cassis")
    Semos::Transfer.transfer!(from: @other_one.member, to: @me.member, amount: "1", memo: "Taille du verger")
    sign_in_as @me

    read
    assert_equal 600, JSON.parse(response.body)["my_semos"]["portefeuille"]["balance_cents"]
    get "/api/v1/my/semos/wallet/entries", params: { limit: 200 }
    body = response.body
    rows = JSON.parse(body)["my_semos_entries"]["lignes"]
    assert_equal [ 100, 500 ], rows.map { _1["amount_cents"] }
    assert_equal "de Noé Fictif · Taille du verger", rows.first["detail"]
    assert_not_includes body, "Boutures de cassis", "un transfert entre deux autres membres ne se voit jamais"
    assert_not_includes body, "Inès"
    # De l'autre partie : son nom seulement, ni son solde, ni son e-mail, ni ses ids.
    assert_equal %w[amount_cents balance_after_cents detail id kind label occurred_on], rows.first.keys.sort
    assert_not_includes body, "noe.fictif@exemple.org"

    # Aucun paramètre ne vise le portefeuille d'un autre.
    read("/api/v1/my/semos/wallet", member_id: @other_one.member.id, wallet_id: SemosAccount.wallet_of(@other_one.member).id)
    assert_equal 600, JSON.parse(response.body)["my_semos"]["portefeuille"]["balance_cents"]
  end

  test "un limit qui n'est pas un nombre vaut la page par défaut ; un offset négatif vaut zéro" do
    activer!(@me)
    sign_in_as @me
    page = read("/api/v1/my/semos/wallet/entries", limit: "abc", offset: "-3")["my_semos_entries"]
    assert_equal [ 50, 0, 1 ], page.values_at("limit", "offset", "total")
    assert_equal 200, read("/api/v1/my/semos/wallet/entries", limit: "5000")["my_semos_entries"]["limit"]
  end

  test "par jeton Bearer, le hub du jeton est ignoré : le portefeuille se lit où qu'il soit domicilié" do
    Membership.create!(user: @me, hub: @catalunya, role: "member")
    activer!(@me)
    token = ApiToken.create!(user: @me, hub: @catalunya, name: "essai", scopes: [ "projecto" ])
    bearer = { "Authorization" => "Bearer #{token.raw_token}" }

    body = read(headers: bearer)["my_semos"]
    assert_response :success
    assert_equal [ "portefeuille", 500 ], [ body["etat"], body["portefeuille"]["balance_cents"] ]
    assert_equal 1, read("/api/v1/my/semos/wallet/entries", headers: bearer)["my_semos_entries"]["total"]
    # L'ancien endpoint, lui, reste borné au hub du jeton.
    assert_nil read("/api/v1/my/semos", headers: bearer)["semos_wallet"]
  end

  test "un hub où les Semos sont fermés : rien à activer, pas de relevé" do
    closed = personne("lou.essai@exemple.org", "Lou Essai", @catalunya)
    sign_in_as closed

    body = read["my_semos"]
    assert_response :success
    assert_equal "pas_ouvert", body["etat"]
    assert_nil body["portefeuille"]
    assert_nil body["activation"]
    get "/api/v1/my/semos/wallet/entries"
    assert_response :not_found
    assert_equal "no_wallet", JSON.parse(response.body).dig("error", "code")
  end

  test "le portefeuille est global : il se lit depuis un hub où les Semos sont fermés, comme en v1" do
    Membership.create!(user: @me, hub: @catalunya, role: "member")
    activer!(@me)
    sign_in_as @me

    body = read(headers: { "X-Hub-Id" => @catalunya.id.to_s })["my_semos"]
    assert_equal "portefeuille", body["etat"]
    assert_equal 500, body["portefeuille"]["balance_cents"]
  end

  test "membre de deux hubs dont un seul a les Semos : l'activation vient du hub ouvert" do
    two = personne("sam.fictif@exemple.org", "Sam Fictif", @catalunya, @wallonie)
    sign_in_as two
    body = read(headers: { "X-Hub-Id" => @catalunya.id.to_s })["my_semos"]
    assert_equal "activation", body["etat"]
  end

  test "pas encore activé : la version de la charte et le crédit d'activation, jamais deux fois" do
    sign_in_as @me
    body = read["my_semos"]
    assert_equal "activation", body["etat"]
    assert_nil body["portefeuille"]
    assert_equal({ "charter_version" => SemosCharter::VERSION, "initial_credit_cents" => 500 }, body["activation"])
    get "/api/v1/my/semos/wallet/entries"
    assert_response :not_found

    # Un portefeuille clos : le crédit d'activation ne se redonne pas (Semos::Wallet.activate!).
    activer!(@me).update!(status: "closed")
    assert_nil read["my_semos"]["activation"]["initial_credit_cents"]
  end

  test "une nouvelle version de la charte attend mon accord" do
    activer!(@me)
    SemosCharterAcceptance.where(member_id: @me.member.id).delete_all
    sign_in_as @me
    assert_equal SemosCharter::VERSION, read["my_semos"]["portefeuille"]["nouvelle_charte"]
  end

  test "un portefeuille gelé le dit" do
    activer!(@me).freeze_wallet!
    sign_in_as @me
    assert_equal "frozen", read["my_semos"]["portefeuille"]["status"]
  end

  test "réservé aux membres de l'association, comme le portail" do
    # Un compte d'un hub, sans adhésion à l'ASBL.
    product = Hub.create!(name: "Hub d\'essai", slug: "hub-essai").tap(&:ensure_default_structure!)
    outside = personne("ali.produit@exemple.org", "Ali Produit", product)
    outside.member.member_enrollments.destroy_all
    assert_not outside.member.asbl_member?
    sign_in_as outside
    get "/api/v1/my/semos/wallet"
    assert_response :forbidden
    assert_equal "asbl_members_only", JSON.parse(response.body).dig("error", "code")
    get "/api/v1/my/semos/wallet/entries"
    assert_response :forbidden
  end

  test "401 sans session ; rien ne s'écrit" do
    get "/api/v1/my/semos/wallet"
    assert_response :unauthorized
    get "/api/v1/my/semos/wallet/entries"
    assert_response :unauthorized
    %i[post patch put delete].each do |verb|
      assert_raises(ActionController::RoutingError) do
        Rails.application.routes.recognize_path("/api/v1/my/semos/wallet", method: verb)
      end
    end
  end
end
