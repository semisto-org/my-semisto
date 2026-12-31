require "test_helper"

# 2026-10-28 — la marketplace des membres, étape 1 : publier, lire, corriger et
# retirer une annonce ; la mention « pas encore validée » ; « Proposé par
# Semisto » (les débouchés des pôles en vente).
class MarketplaceListingsTest < ActionDispatch::IntegrationTest
  include PortalOnDedicatedHost

  setup do
    MySemisto::AuthThrottle.reset!
    @hub = hubs(:wallonie)
    @michael = members(:one_member)
    @michael.update!(name: "Michael Brasseur")
    @mohammad = members(:two_member)
    @mohammad.update!(name: "Mohammad Ali")
  end

  teardown { MySemisto::AuthThrottle.reset! }

  def sign_in_portal(member = @michael) = get("/my/auth/verify", params: { token: MySemisto::Token.login_link(member) })

  def listing!(member = @mohammad, **attrs)
    MarketplaceListing.create!({ hub: @hub, member: member, kind: "product", title: "Figuier greffé",
                                 price_semos: "1", donation_euros: "20", unit: "le figuier", stock: 5,
                                 location_kind: "pickup", location: "Beauvechain", forest_garden_pledge: true }.merge(attrs))
  end

  def form_params(**overrides)
    { marketplace_listing: { hub_id: @hub.id, kind: "product", title: "Confiture de cornouilles", description: "<p>Faite à Yvoir.</p>",
                             price_semos: "0,5", donation_euros: "", unit: "le pot", unlimited: "0", stock: "10",
                             location_kind: "pickup", location: "Yvoir", forest_garden_pledge: "1" }.merge(overrides) }
  end

  test "un membre publie une annonce : elle est en ligne, marquée « pas encore validée »" do
    sign_in_portal
    get "/my/marketplace/new"
    assert_response :success
    assert_select "[data-testid=marketplace-form]"

    assert_difference -> { MarketplaceListing.count }, 1 do
      post "/my/marketplace", params: form_params.deep_merge(marketplace_listing: { photos: [ fixture_file_upload("avatar.png", "image/png") ] })
    end
    listing = MarketplaceListing.last
    assert_redirected_to "/my/marketplace/#{listing.id}"
    assert_equal [ @hub, @michael, 50, nil, 10, "Yvoir", "published" ],
                 [ listing.hub, listing.member, listing.price_semos_cents, listing.donation_cents, listing.stock, listing.location, listing.status ]
    assert listing.photos.attached?
    assert_not listing.validated?

    follow_redirect!
    assert_select "[data-testid=marketplace-pending-notice]", text: /Pas encore validée/
    assert_select "[data-testid=marketplace-price]", text: /0,5 Semos le pot/
    assert_select "[data-testid=marketplace-details]", text: /Retrait à Yvoir/
    assert_select "[data-testid=marketplace-details]", text: /10 disponibles/
    assert_select "[data-testid=marketplace-description]", text: /Faite à Yvoir/
    assert_select "[data-testid=marketplace-owner-actions]"

    get "/my/marketplace"
    assert_select "[data-testid=marketplace-card]", 1
    assert_select "[data-testid=marketplace-status-pending]", 1
  end

  test "sans la case « jardin-forêt » ni prix, l'annonce est refusée avec la raison" do
    sign_in_portal
    assert_no_difference -> { MarketplaceListing.count } do
      post "/my/marketplace", params: form_params(forest_garden_pledge: "0", price_semos: "", donation_euros: "")
    end
    assert_response :unprocessable_entity
    assert_select "[data-testid=marketplace-errors]", text: /jardin-forêt/
    assert_select "[data-testid=marketplace-errors]", text: /Indique un prix en Semos, un don en euros, ou les deux/
  end

  test "service illimité en visio, location à la journée : les libellés suivent" do
    listing!(@mohammad, kind: "service", title: "Peer review de design", price_semos: "2", donation_euros: "", unit: "",
                         stock: nil, unlimited: true, location_kind: "online", location: "")
    listing!(@mohammad, kind: "rental", title: "Taille-haie électrique", price_semos: "3", donation_euros: "", unit: "le jour",
                         stock: 1, location: "Namur")
    sign_in_portal
    get "/my/marketplace"
    assert_select "[data-testid=marketplace-card]", 2
    assert_select "#annonce-#{MarketplaceListing.find_by(title: "Peer review de design").id}", text: /En visio.*Quantité illimitée/m
    rental = MarketplaceListing.find_by(title: "Taille-haie électrique")
    assert_nil rental.unit
    assert_select "#annonce-#{rental.id} [data-testid=marketplace-card-price]", text: "3 Semos par journée"

    get "/my/marketplace?kind=rental"
    assert_select "[data-testid=marketplace-card]", 1
  end

  test "le prix en Semos ou en don : l'un des deux suffit, les deux s'affichent ensemble" do
    listing = listing!
    sign_in_portal
    get "/my/marketplace/#{listing.id}"
    assert_select "[data-testid=marketplace-price]", text: /1 Semos le figuier\s+ou 20 € de don à Semisto/
    assert_select "[data-testid=marketplace-owner-actions]", 0
    assert_select "a[href='/directory/#{@mohammad.id}']"
  end

  test "l'auteur corrige, retire puis remet en ligne ; les autres ne peuvent ni modifier ni voir une annonce retirée" do
    listing = listing!(@michael)
    sign_in_portal
    patch "/my/marketplace/#{listing.id}", params: { marketplace_listing: { stock: "3", unlimited: "0" } }
    assert_redirected_to "/my/marketplace/#{listing.id}"
    assert_equal 3, listing.reload.stock

    patch "/my/marketplace/#{listing.id}/archive"
    assert listing.reload.archived?
    get "/my/marketplace"
    assert_select "[data-testid=marketplace-card]", 0
    get "/my/marketplace?filter=mine"
    assert_select "[data-testid=marketplace-status-archived]", 1

    sign_in_portal(@mohammad)
    get "/my/marketplace/#{listing.id}"
    assert_response :not_found
    patch "/my/marketplace/#{listing.id}", params: { marketplace_listing: { title: "Piraté" } }
    assert_response :not_found
    assert_equal "Figuier greffé", listing.reload.title

    sign_in_portal(@michael)
    patch "/my/marketplace/#{listing.id}/republish"
    assert listing.reload.published?
  end

  test "changer le titre redemande la case « jardin-forêt »" do
    listing = listing!(@michael)
    sign_in_portal
    patch "/my/marketplace/#{listing.id}", params: { marketplace_listing: { title: "Enceinte de douche", forest_garden_pledge: "0" } }
    assert_response :unprocessable_entity
    assert_equal "Figuier greffé", listing.reload.title
  end

  test "« Proposé par Semisto » montre les débouchés des pôles en vente" do
    pole = @hub.poles.create!(label: "Pépinière-école", canonical_key: "nursery")
    @hub.semos_outlets.create!(pole: pole, title: "Godet ou jeune plant", price_cents: 100, active: true)
    @hub.semos_outlets.create!(pole: pole, title: "Hors vente", price_cents: 100, active: false)
    sign_in_portal
    get "/my/marketplace"
    assert_select "[data-testid=marketplace-outlet]", 1
    assert_select "[data-testid=marketplace-semisto]", text: /Godet ou jeune plant.*1 Semos/m
    get "/my/marketplace?filter=mine"
    assert_select "[data-testid=marketplace-semisto]", 0
  end

  # 2026-11-03 (Michael) : la marketplace est l'endroit où l'on dépense ses
  # Semos auprès des pôles ; « Proposé par Semisto » est un filtre à part.
  test "le filtre « Proposé par Semisto » ne montre que les débouchés, cherchables, avec les bons" do
    listing!
    pole = @hub.poles.create!(label: "Pépinière-école", canonical_key: "nursery")
    plant = @hub.semos_outlets.create!(pole: pole, title: "Godet ou jeune plant", price_cents: 100, active: true)
    @hub.semos_outlets.create!(pole: pole, title: "Arbre fruitier greffé", price_cents: 1_000, active: true)
    sign_in_portal
    get "/my/marketplace"
    assert_select "[data-testid=marketplace-filters] a[href='/marketplace?filter=semisto']", text: "Proposé par Semisto"
    assert_select "[data-testid=marketplace-semisto-all][href='/marketplace?filter=semisto']"

    get "/my/marketplace", params: { filter: "semisto" }
    assert_select "[data-testid=marketplace-filters] a[aria-current=page]", text: "Proposé par Semisto"
    assert_select "[data-testid=marketplace-outlet]", 2
    assert_select "[data-testid=marketplace-listings]", 0
    assert_select "[data-testid=semos-redemptions]"
    assert_select "a[href$='/marketplace/semisto/#{plant.id}']"

    get "/my/marketplace", params: { filter: "semisto", q: "godet" }
    assert_select "[data-testid=marketplace-outlet]", 1
    assert_select "input[type=hidden][name=filter][value=semisto]"
  end

  test "la marketplace est dans le menu du membre" do
    sign_in_portal
    get "/my/marketplace"
    assert_select "a[href='/marketplace']", minimum: 1
  end

  test "chercher et filtrer : un mot (accents ignorés), le mode de paiement, les validées seulement" do
    fig = listing!
    jam = listing!(title: "Confiture de cornouilles", price_semos: "0,5", donation_euros: "", location: "Yvoir")
    jam.update!(description: "<p>Récoltées à la main, sucre de canne.</p>")
    listing!(@michael, kind: "rental", title: "Taille-haie électrique", price_semos: "", donation_euros: "5", location: "Ciney")
    fig.update_columns(validated_at: Time.current)

    sign_in_portal
    titles = -> { css_select("[data-testid=marketplace-listings] h3").map { _1.text.strip } }
    get "/my/marketplace", params: { q: "recoltees" }
    assert_equal [ "Confiture de cornouilles" ], titles.call, "la description compte, sans accent"
    get "/my/marketplace", params: { q: "Mohammad figuier" }
    assert_equal [ "Figuier greffé" ], titles.call, "chaque mot doit se trouver (ici le nom de l'auteur et le titre)"
    get "/my/marketplace", params: { q: "ciney" }
    assert_equal [ "Taille-haie électrique" ], titles.call
    get "/my/marketplace", params: { pay: "donation" }
    assert_equal [ "Taille-haie électrique", "Figuier greffé" ].sort, titles.call.sort
    assert_select "[data-testid=marketplace-semisto]", 0
    get "/my/marketplace", params: { validated: "1" }
    assert_equal [ "Figuier greffé" ], titles.call
    get "/my/marketplace", params: { q: "zzz" }
    assert_select "[data-testid=marketplace-empty]", text: /ne correspond/
    assert_select "[data-testid=marketplace-search-clear]"

    # Les filtres par type gardent la recherche.
    get "/my/marketplace", params: { q: "taille", kind: "rental" }
    assert_equal [ "Taille-haie électrique" ], titles.call
    assert_select "[data-testid=marketplace-filters] a[href*='q=taille']", minimum: 1
  end
end
