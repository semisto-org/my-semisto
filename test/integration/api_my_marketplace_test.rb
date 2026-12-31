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
    @me = users(:two) # membre de Semisto Wallonie seulement, sans rôle d'admin
    @admin = users(:one) # admin des deux hubs, adhérent des deux
    @admin.member.update!(name: "Camille Fictive")
    @me.member.update!(name: "Léa Exemple")
    @my_jam = announcement!(member: @me.member, title: "Confiture de cornouilles", price_semos: "0,5", unit: "le pot", donation_euros: "20")
    @figuier = announcement!(title: "Figuier greffé")
    @hedge_size = announcement!(title: "Taille-haie", kind: "rental", price_semos: "3", donation_euros: nil, location_kind: "online")
    @hedge_size.update_columns(validated_at: Time.current)
    @archived = announcement!(title: "Vieux sécateur")
    @archived.update!(status: "archived")
    @removed = announcement!(title: "Cours de djembé")
    @removed.update!(status: "withdrawn", withdrawal_reason: "Sans lien avec le jardin-forêt.")
    @catalane = announcement!(hub: @catalunya, title: "Oliviers en godet", location: "Girona")
    pole = @wallonie.poles.create!(label: "Pépinière-école", canonical_key: "nursery")
    @pot = @wallonie.semos_outlets.create!(pole: pole, title: "Godet", price_cents: 100, member_yearly_cap: 30, pole_wide_cap: true)
  end

  def announcement!(member: @admin.member, hub: @wallonie, **attrs)
    MarketplaceListing.create!({ hub: hub, member: member, kind: "product", price_semos: "1", donation_euros: "20",
                                 stock: 5, location_kind: "pickup", location: "Yvoir", forest_garden_pledge: true }.merge(attrs))
  end

  def read(params = {})
    get "/api/v1/my/marketplace", params: params
    assert_response :success
    JSON.parse(response.body)["my_marketplace"]
  end

  def titles_of(body) = body["announcements"].map { _1["title"] }

  test "ma propre annonce pas encore validée est là, marquée à moi et non validée, avec le prix de la carte v1" do
    sign_in_as @me
    body = read
    mine = body["announcements"].find { _1["id"] == @my_jam.id }
    assert mine, "mon annonce en ligne, même pas encore relue"
    assert mine["mine"]
    assert_not mine["validated"]
    assert_equal "0,5 Semos le pot ou 20 € de don à Semisto", mine["price"]
    assert_equal [ "Produit", "Retrait à Yvoir", "5 disponibles", "Léa Exemple" ],
                 mine.values_at("kind_label", "location", "stock").push(mine.dig("author", "name"))
    location = body["announcements"].find { _1["id"] == @hedge_size.id }
    assert_equal [ "3 Semos par journée", "En visio", true ], location.values_at("price", "location", "validated")
  end

  test "l'annonce d'un autre : en ligne pas encore validée, visible et marquée comme en v1 ; archivée ou retirée, cachée" do
    sign_in_as @me
    body = read
    figuier = body["announcements"].find { _1["id"] == @figuier.id }
    assert figuier, "la v1 montre l'annonce en ligne d'un autre avec « Pas encore validée »"
    assert_not figuier["validated"]
    assert_not figuier["mine"]
    assert_not_includes titles_of(body), "Vieux sécateur"
    assert_not_includes titles_of(body), "Cours de djembé"
  end

  test "un hub où je n'adhère pas reste fermé ; qui adhère aux deux les voit réunis" do
    sign_in_as @me
    body = read
    assert_not_includes titles_of(body), "Oliviers en godet"
    assert_equal [ @wallonie.id ], body["hubs"].map { _1["id"] }

    sign_in_as @admin
    body = read
    assert_includes titles_of(body), "Oliviers en godet"
    assert_equal [ @catalunya.id, @wallonie.id ].sort, body["hubs"].map { _1["id"] }.sort
    assert_equal @catalunya.id, body["announcements"].find { _1["title"] == "Oliviers en godet" }["hub_id"]
  end

  test "un modérateur a le lien de modération et le nombre d'annonces des autres à relire ; un simple membre non" do
    sign_in_as @me
    assert_nil read["moderation"]

    sign_in_as @admin
    # À relire : ma confiture (Léa) ; pas le taille-haie (validé), ni les siennes.
    assert_equal({ "to_reread" => 1 }, read["moderation"])

    MarketplaceModerator.create!(hub: @wallonie, member: @me.member)
    sign_in_as @me
    assert_equal({ "to_reread" => 1 }, read["moderation"], "désigné : le figuier ; pas ma confiture, ni les oliviers d'un hub où je n'adhère pas")
  end

  test "les filtres de la v1 : type, « Proposé par Semisto », recherche" do
    sign_in_as @me
    body = read
    assert_equal [ "Godet" ], body["outlets"].map { _1["title"] }
    pot = body["outlets"].first
    assert_equal [ "1 Semos", "Pépinière-école", [ "Il t'en reste 30 cette année" ] ], pot.values_at("price", "pole", "details")

    body = read(kind: "rental")
    assert_equal [ "Taille-haie" ], titles_of(body)
    assert_empty body["outlets"], "un filtre de type cache « Proposé par Semisto », comme la v1"
    assert_equal "rental", body.dig("filters", "kind")

    body = read(filter: "semisto", kind: "rental")
    assert_empty body["announcements"]
    assert_equal [ "Godet" ], body["outlets"].map { _1["title"] }
    assert_equal [ true, nil ], body["filters"].values_at("semisto", "kind")

    body = read(q: "cornouille")
    assert_equal [ "Confiture de cornouilles" ], titles_of(body)
    assert_empty body["outlets"]
    assert_equal [ "Godet" ], read(q: "pepiniere")["outlets"].map { _1["title"] }
  end

  test "les filtres « Mode de paiement » et « Validées seulement » de la v1 : mêmes règles, et l'écho dans filtres" do
    sign_in_as @me
    body = read(pay: "semos")
    assert_equal [ "Confiture de cornouilles", "Figuier greffé", "Taille-haie" ], titles_of(body).sort
    assert_equal [ "Godet" ], body["outlets"].map { _1["title"] }, "les débouchés se paient en Semos : ils restent"
    assert_equal "semos", body.dig("filters", "pay")

    body = read(pay: "donation")
    assert_equal [ "Confiture de cornouilles", "Figuier greffé" ], titles_of(body).sort, "le taille-haie ne propose pas de don"
    assert_empty body["outlets"], "le don cache « Proposé par Semisto », comme la v1"
    assert_equal [ "donation", false ], body["filters"].values_at("pay", "validated")

    body = read(validated: "1")
    assert_equal [ "Taille-haie" ], titles_of(body), "seules les annonces relues par la modération"
    assert_equal [ "Godet" ], body["outlets"].map { _1["title"] }, "« Validées seulement » ne touche pas aux débouchés, comme la v1"
    assert_equal [ nil, true ], body["filters"].values_at("pay", "validated")
    assert_equal [ "Taille-haie" ], titles_of(read(validated: "true"))

    assert_equal [ "Taille-haie" ], titles_of(read(pay: "semos", validated: "1", q: "haie"))
    assert_empty titles_of(read(pay: "donation", validated: "1")), "le taille-haie est validé mais sans don"

    body = read(pay: "cheque", validated: "peut-être")
    assert_equal [ nil, false ], body["filters"].values_at("pay", "validated"), "une valeur inconnue est ignorée"
    assert_equal 3, titles_of(body).size

    assert_empty read(filter: "semisto", pay: "donation")["outlets"]
    assert_equal [ "Godet" ], read(filter: "semisto", pay: "semos")["outlets"].map { _1["title"] }
    assert_empty titles_of(read(filter: "mine", validated: "1")), "ma confiture n'est pas encore validée"
    assert_equal [ "Confiture de cornouilles" ], titles_of(read(filter: "mine", pay: "donation"))
  end

  test "pay et validated ne rendent jamais plus que la v1 : l'annonce d'un hub où je n'adhère pas reste hors champ" do
    sign_in_as @me
    @catalane.update_columns(validated_at: Time.current)
    assert_not_includes titles_of(read(validated: "1")), "Oliviers en godet"
    assert_not_includes titles_of(read(pay: "semos")), "Oliviers en godet"
  end

  test "401 sans session, 403 sans adhésion" do
    get "/api/v1/my/marketplace"
    assert_response :unauthorized

    without = User.create!(full_name: "Noa Inconnue", email_address: "noa@exemple.org", password: "password123noa")
    @wallonie.memberships.create!(user: without, role: "member")
    without.update_columns(member_id: nil) # un compte sans fiche membre : pas d'adhésion à l'ASBL
    sign_in_as without
    get "/api/v1/my/marketplace"
    assert_response :forbidden
    assert_equal "not_a_member", JSON.parse(response.body).dig("error", "code")
  end

  test "un jeton sans le scope projecto est refusé ; X-Hub-Id ne restreint pas la lecture" do
    token = ApiToken.create!(user: @admin, name: "planto-#{SecureRandom.hex(3)}", scopes: %w[planto])
    get "/api/v1/my/marketplace", headers: { "Authorization" => "Bearer #{token.raw_token}", "X-Hub-Id" => @wallonie.id.to_s }
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")

    full = ApiToken.create!(user: @admin, hub: @wallonie, name: "projecto-#{SecureRandom.hex(3)}", scopes: %w[projecto])
    get "/api/v1/my/marketplace", headers: { "Authorization" => "Bearer #{full.raw_token}", "X-Hub-Id" => @wallonie.id.to_s }
    assert_response :success
    assert_includes JSON.parse(response.body).dig("my_marketplace", "announcements").map { _1["title"] }, "Oliviers en godet"
  end

  test "au plus 200 annonces, et `tronque` le dit" do
    sign_in_as @me
    assert_equal false, read["truncated"]
    stub_const = MemberMarketplace::LIMIT
    MemberMarketplace.send(:remove_const, :LIMIT)
    MemberMarketplace.const_set(:LIMIT, 2)
    body = read
    assert_equal 2, body["announcements"].size
    assert body["truncated"]
  ensure
    MemberMarketplace.send(:remove_const, :LIMIT)
    MemberMarketplace.const_set(:LIMIT, stub_const || 200)
  end

  test "l'OpenAPI décrit l'écran" do
    get "/api/v1/openapi.json"
    assert JSON.parse(response.body).dig("paths", "/my/marketplace", "get")
  end
end
