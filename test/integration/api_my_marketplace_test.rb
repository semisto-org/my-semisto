require "test_helper"

# v2, l'écran « Marketplace » des membres (GET /api/v1/my/marketplace). Ce que
# ce banc gèle, d'après `MySemisto::MarketplaceController#index` (v1) :
# - mes hubs d'adhésion réunis, rien d'un hub où je n'adhère pas ;
# - les annonces EN LIGNE : la mienne pas encore validée y est ; celle d'un
#   autre pas encore validée aussi, marquée (la v1 la montre avec « Pas encore
#   validée ») ; celle d'un autre archivée ou retirée par la modération, jamais ;
# - les libellés de prix, de lieu et de quantité de la carte v1 ;
# - « Proposé par Semisto » : les débouchés en vente, sauf sur un filtre de
#   type ; seuls sur `filter=semisto` ; la recherche les suit ;
# - le lien de modération pour qui modère (admin du hub ou désigné), pas pour
#   un simple membre ;
# - 401 sans session, 403 sans adhésion.
class ApiMyMarketplaceTest < ActionDispatch::IntegrationTest
  setup do
    @wallonie = hubs(:wallonie)
    @catalunya = hubs(:catalunya)
    @moi = users(:two) # membre de Semisto Wallonie seulement, sans rôle d'admin
    @admin = users(:one) # admin des deux hubs, adhérent des deux
    @admin.member.update!(name: "Camille Fictive")
    @moi.member.update!(name: "Léa Exemple")
    @ma_confiture = annonce!(member: @moi.member, title: "Confiture de cornouilles", price_semos: "0,5", unit: "le pot", donation_euros: "20")
    @figuier = annonce!(title: "Figuier greffé")
    @taille_haie = annonce!(title: "Taille-haie", kind: "rental", price_semos: "3", donation_euros: nil, location_kind: "online")
    @taille_haie.update_columns(validated_at: Time.current)
    @archivee = annonce!(title: "Vieux sécateur")
    @archivee.update!(status: "archived")
    @retiree = annonce!(title: "Cours de djembé")
    @retiree.update!(status: "withdrawn", withdrawal_reason: "Sans lien avec le jardin-forêt.")
    @catalane = annonce!(hub: @catalunya, title: "Oliviers en godet", location: "Girona")
    pole = @wallonie.poles.create!(label: "Pépinière-école", canonical_key: "nursery")
    @godet = @wallonie.semos_outlets.create!(pole: pole, title: "Godet", price_cents: 100, member_yearly_cap: 30, pole_wide_cap: true)
  end

  def annonce!(member: @admin.member, hub: @wallonie, **attrs)
    MarketplaceListing.create!({ hub: hub, member: member, kind: "product", price_semos: "1", donation_euros: "20",
                                 stock: 5, location_kind: "pickup", location: "Yvoir", forest_garden_pledge: true }.merge(attrs))
  end

  def lire(params = {})
    get "/api/v1/my/marketplace", params: params
    assert_response :success
    JSON.parse(response.body)["my_marketplace"]
  end

  def titres(corps) = corps["annonces"].map { _1["title"] }

  test "ma propre annonce pas encore validée est là, marquée à moi et non validée, avec le prix de la carte v1" do
    sign_in_as @moi
    corps = lire
    mienne = corps["annonces"].find { _1["id"] == @ma_confiture.id }
    assert mienne, "mon annonce en ligne, même pas encore relue"
    assert mienne["mine"]
    assert_not mienne["validated"]
    assert_equal "0,5 Semos le pot ou 20 € de don à Semisto", mienne["price"]
    assert_equal [ "Produit", "Retrait à Yvoir", "5 disponibles", "Léa Exemple" ],
                 mienne.values_at("kind_label", "location", "stock").push(mienne.dig("author", "name"))
    location = corps["annonces"].find { _1["id"] == @taille_haie.id }
    assert_equal [ "3 Semos par journée", "En visio", true ], location.values_at("price", "location", "validated")
  end

  test "l'annonce d'un autre : en ligne pas encore validée, visible et marquée comme en v1 ; archivée ou retirée, cachée" do
    sign_in_as @moi
    corps = lire
    figuier = corps["annonces"].find { _1["id"] == @figuier.id }
    assert figuier, "la v1 montre l'annonce en ligne d'un autre avec « Pas encore validée »"
    assert_not figuier["validated"]
    assert_not figuier["mine"]
    assert_not_includes titres(corps), "Vieux sécateur"
    assert_not_includes titres(corps), "Cours de djembé"
  end

  test "un hub où je n'adhère pas reste fermé ; qui adhère aux deux les voit réunis" do
    sign_in_as @moi
    corps = lire
    assert_not_includes titres(corps), "Oliviers en godet"
    assert_equal [ @wallonie.id ], corps["hubs"].map { _1["id"] }

    sign_in_as @admin
    corps = lire
    assert_includes titres(corps), "Oliviers en godet"
    assert_equal [ @catalunya.id, @wallonie.id ].sort, corps["hubs"].map { _1["id"] }.sort
    assert_equal @catalunya.id, corps["annonces"].find { _1["title"] == "Oliviers en godet" }["hub_id"]
  end

  test "un modérateur a le lien de modération et le nombre d'annonces des autres à relire ; un simple membre non" do
    sign_in_as @moi
    assert_nil lire["moderation"]

    sign_in_as @admin
    # À relire : ma confiture (Léa) ; pas le taille-haie (validé), ni les siennes.
    assert_equal({ "a_relire" => 1 }, lire["moderation"])

    MarketplaceModerator.create!(hub: @wallonie, member: @moi.member)
    sign_in_as @moi
    assert_equal({ "a_relire" => 1 }, lire["moderation"], "désigné : le figuier ; pas ma confiture, ni les oliviers d'un hub où je n'adhère pas")
  end

  test "les filtres de la v1 : type, « Proposé par Semisto », recherche" do
    sign_in_as @moi
    corps = lire
    assert_equal [ "Godet" ], corps["debouches"].map { _1["title"] }
    godet = corps["debouches"].first
    assert_equal [ "1 Semos", "Pépinière-école", [ "Il t'en reste 30 cette année" ] ], godet.values_at("price", "pole", "details")

    corps = lire(kind: "rental")
    assert_equal [ "Taille-haie" ], titres(corps)
    assert_empty corps["debouches"], "un filtre de type cache « Proposé par Semisto », comme la v1"
    assert_equal "rental", corps.dig("filtres", "kind")

    corps = lire(filter: "semisto", kind: "rental")
    assert_empty corps["annonces"]
    assert_equal [ "Godet" ], corps["debouches"].map { _1["title"] }
    assert_equal [ true, nil ], corps["filtres"].values_at("semisto", "kind")

    corps = lire(q: "cornouille")
    assert_equal [ "Confiture de cornouilles" ], titres(corps)
    assert_empty corps["debouches"]
    assert_equal [ "Godet" ], lire(q: "pepiniere")["debouches"].map { _1["title"] }
  end

  test "401 sans session, 403 sans adhésion" do
    get "/api/v1/my/marketplace"
    assert_response :unauthorized

    sans = User.create!(full_name: "Noa Inconnue", email_address: "noa@exemple.org", password: "password123noa")
    @wallonie.memberships.create!(user: sans, role: "member")
    sans.update_columns(member_id: nil) # un compte sans fiche membre : pas d'adhésion à l'ASBL
    sign_in_as sans
    get "/api/v1/my/marketplace"
    assert_response :forbidden
    assert_equal "not_a_member", JSON.parse(response.body).dig("error", "code")
  end

  test "un jeton sans le scope projecto est refusé ; X-Hub-Id ne restreint pas la lecture" do
    jeton = ApiToken.create!(user: @admin, name: "planto-#{SecureRandom.hex(3)}", scopes: %w[planto])
    get "/api/v1/my/marketplace", headers: { "Authorization" => "Bearer #{jeton.raw_token}", "X-Hub-Id" => @wallonie.id.to_s }
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")

    complet = ApiToken.create!(user: @admin, hub: @wallonie, name: "projecto-#{SecureRandom.hex(3)}", scopes: %w[projecto])
    get "/api/v1/my/marketplace", headers: { "Authorization" => "Bearer #{complet.raw_token}", "X-Hub-Id" => @wallonie.id.to_s }
    assert_response :success
    assert_includes JSON.parse(response.body).dig("my_marketplace", "annonces").map { _1["title"] }, "Oliviers en godet"
  end

  test "au plus 200 annonces, et `tronque` le dit" do
    sign_in_as @moi
    assert_equal false, lire["tronque"]
    stub_const = MarketplaceDuMembre::LIMITE
    MarketplaceDuMembre.send(:remove_const, :LIMITE)
    MarketplaceDuMembre.const_set(:LIMITE, 2)
    corps = lire
    assert_equal 2, corps["annonces"].size
    assert corps["tronque"]
  ensure
    MarketplaceDuMembre.send(:remove_const, :LIMITE)
    MarketplaceDuMembre.const_set(:LIMITE, stub_const || 200)
  end

  test "l'OpenAPI décrit l'écran" do
    get "/api/v1/openapi.json"
    assert JSON.parse(response.body).dig("paths", "/my/marketplace", "get")
  end
end
