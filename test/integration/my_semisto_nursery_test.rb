require "test_helper"

# P.2 — Pépinière côté portail My Semisto : catalogue par usages (cross-hub, réseau
# de pépinières), fiche plante-page, panier serveur, commande (demande de
# réservation) + « Mes commandes ». Les droits sont member-scopés : une commande
# d'un autre membre → 404 (jamais 403). Le domaine reste hub-scopé (P.1) ; le
# portail agrège tous les hubs comme AccessibleActivities.
class MySemistoNurseryTest < ActionDispatch::IntegrationTest
  include PortalOnDedicatedHost

  setup do
    MySemisto::AuthThrottle.reset!
    @member    = members(:one_member) # one@example.com (portal_enabled)
    @stranger  = members(:two_member) # two@example.com
    @wallonie  = hubs(:wallonie)
    @catalunya = hubs(:catalunya)
    @g9 = container(@wallonie, "Godet 9", "G9")
  end

  teardown { MySemisto::AuthThrottle.reset!; Nursery::FreezeSwitch.refreeze! }

  # ── Helpers de données ──────────────────────────────────────────────────────
  def sign_in_portal(member = @member)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(member) }
  end

  def species!(latin, plant_type: "shrub", edible_rating: nil, life_cycle: "perennial", **attrs)
    Plant::Species.create!(latin_name: latin, plant_type: plant_type, edible_rating: edible_rating,
                           life_cycle: life_cycle, **attrs)
  end

  def variety!(species, latin)
    Plant::Variety.create!(species: species, latin_name: latin)
  end

  def site!(hub, name, integration: "platform", nursery_type: "semisto", pickup: true, city: "Yvoir")
    Nursery::Site.create!(hub: hub, name: name, integration: integration, nursery_type: nursery_type,
                          is_pickup_point: pickup, city: city, contact_email: "pep-#{name.parameterize}@example.com")
  end

  def container(hub, name, short)
    Nursery::Container.create!(hub: hub, name: name, short_name: short)
  end

  def batch!(site:, species:, variety: nil, status: "available", qty: 10, price_euros: "8,50",
             container: @g9, expected_on: nil, label: "")
    Nursery::StockBatch.create!(
      site: site, species: species, variety: variety, container: container, status: status,
      quantity: qty, available_quantity: (status == "available" ? qty : 0),
      price_euros: price_euros, expected_availability_on: expected_on, availability_label: label
    )
  end

  def photo!(target, url: "https://static.example.org/photo.jpg", role: "fruit",
             author: "Jane Botaniste", platform: "iNaturalist", license: "CC BY-NC")
    Plant::Photo.create!(target: target, url: url, role: role, attribution_author: author,
                         source_platform: platform, license: license)
  end

  def assert_body(text)    = assert_match CGI.escapeHTML(text), response.body
  def assert_no_body(text) = assert_no_match CGI.escapeHTML(text), response.body

  # ── Auth ────────────────────────────────────────────────────────────────────
  test "an unauthenticated visitor is redirected to the portal login" do
    get "/my/nursery"
    assert_redirected_to "/my/login"
    get "/my/nursery/cart"
    assert_redirected_to "/my/login"
    get "/my/nursery/orders"
    assert_redirected_to "/my/login"
  end

  # ── Catalogue : navigation par usage + agrégation cross-hub ──────────────────
  test "the catalog groups by variety-or-species and classifies by usage, across hubs" do
    site_wal = site!(@wallonie, "Pépinière des 4 Sources")
    site_cat = site!(@catalunya, "Viver Catalunya")
    apple_tree = species!("Malus domestica", plant_type: "tree", edible_rating: 5)
    reinette = variety!(apple_tree, "Malus domestica 'Reinette'")
    cassis  = species!("Ribes nigrum", plant_type: "shrub", edible_rating: 4)
    menthe  = species!("Mentha spicata", plant_type: "herbaceous", edible_rating: 3)

    # Deux lots de la même variété (2 formats) → un seul groupe.
    batch!(site: site_wal, species: apple_tree, variety: reinette, container: @g9, price_euros: "12")
    batch!(site: site_cat, species: apple_tree, variety: reinette, container: container(@catalunya, "Conteneur 3L", "C3"), price_euros: "18")
    batch!(site: site_wal, species: cassis, price_euros: "6")
    batch!(site: site_wal, species: menthe, price_euros: "4")

    sign_in_portal
    get "/my/nursery"
    assert_response :success

    # Sections d'usage rendues, chacune un TABLEAU dense.
    assert_body I18n.t("my_semisto.nursery.categories.fruit_trees")
    assert_body I18n.t("my_semisto.nursery.categories.small_fruits")
    assert_body I18n.t("my_semisto.nursery.categories.perennials")
    assert_select "[data-testid=nursery-table]"
    # Une LIGNE par groupe (variété-sinon-espèce), la variété regroupée n'apparaît qu'une fois.
    assert_select "[data-testid=plant-row]", count: 3
    assert_equal 1, response.body.scan(CGI.escapeHTML("Malus domestica 'Reinette'")).size
    # Ligne dispo : prix « dès X € » (format le moins cher) + « N formats » agrégés cross-hub.
    assert_body "12 €"
    assert_body I18n.t("my_semisto.nursery.catalog.formats_count", count: 2)
    # Le nom pointe vers le DÉTAIL en modale (Turbo Frame), pas une navigation pleine page.
    assert_select "[data-testid=plant-row-link][data-turbo-frame=ms-nursery-modal]"
  end

  # ── Détail en MODALE (Turbo Frame) vs PAGE complète (URL directe) ────────────
  test "a plant row opens its detail as a Turbo Frame modal; the full page stays reachable" do
    site = site!(@wallonie, "Pépinière des 4 Sources")
    noisetier = species!("Corylus avellana", plant_type: "shrub", edible_rating: 4, hardiness: "-25°C")
    batch!(site: site, species: noisetier, price_euros: "9")

    sign_in_portal

    # Requête Turbo Frame → coquille modale (dialog + lot avec stepper), SANS layout.
    get "/my/nursery/plants/#{noisetier.id}", headers: { "Turbo-Frame" => "ms-nursery-modal" }
    assert_response :success
    assert_select "turbo-frame#ms-nursery-modal [data-testid=plant-fiche]"
    assert_select "[data-testid=plant-fiche-title]", text: "Corylus avellana"
    assert_select "[data-testid=plant-fiche] [data-testid=add-to-cart]" # ajout depuis la modale
    assert_select "[data-testid=plant-fiche-full]"                      # sortie vers la page
    assert_no_match(/<html/, response.body)                             # rendu hors layout (juste le frame)

    # Navigation DIRECTE (sans en-tête de frame) → PAGE complète (partageable).
    get "/my/nursery/plants/#{noisetier.id}"
    assert_response :success
    assert_select "[data-testid=plant-page]"
    assert_select "[data-testid=plant-fiche]", count: 0
  end

  # ── Badge « X au panier » de la ligne : TOTAL du groupe (tous formats) ────────
  test "the catalog shows a per-line in-cart badge reflecting the whole group across formats" do
    site1 = site!(@wallonie, "Pépinière des 4 Sources")
    site2 = site!(@catalunya, "Viver Catalunya")
    apple_tree = species!("Malus domestica", plant_type: "tree", edible_rating: 5)
    reinette = variety!(apple_tree, "Malus domestica 'Reinette'")
    b1 = batch!(site: site1, species: apple_tree, variety: reinette, container: @g9, price_euros: "12")
    b2 = batch!(site: site2, species: apple_tree, variety: reinette,
                container: container(@catalunya, "Conteneur 3L", "C3"), price_euros: "18")

    sign_in_portal
    cart = Nursery::Cart.for(@member)
    cart.set(b1, 3)
    cart.set(b2, 2) # deux formats du MÊME groupe → total attendu 5

    get "/my/nursery"
    assert_response :success
    assert_select "#nursery-line-cart-v-#{reinette.id} [data-testid=plant-row-in-cart]"
    assert_body I18n.t("my_semisto.nursery.catalog.in_cart_badge", count: 5)
  end

  test "the set stepper stream refreshes the group in-cart badge and targets both DOM scopes" do
    site = site!(@wallonie, "Pépinière des 4 Sources")
    poire = species!("Pyrus communis", plant_type: "tree", edible_rating: 4)
    b = batch!(site: site, species: poire, qty: 6, price_euros: "10")

    sign_in_portal
    patch "/my/nursery/cart/batches/#{b.id}", params: { quantity: 3 },
          headers: { "Accept" => "text/vnd.turbo-stream.html" }
    assert_response :success
    assert_equal Mime[:turbo_stream], response.media_type
    # Badge « X au panier » du groupe rafraîchi.
    assert_match "nursery-line-cart-s-#{poire.id}", response.body
    assert_match CGI.escapeHTML(I18n.t("my_semisto.nursery.catalog.in_cart_badge", count: 3)), response.body
    # Les DEUX portées du stepper sont ciblées (ligne du tableau + modale).
    assert_match "nursery-batch-control-#{b.id}", response.body
    assert_match "nursery-batch-control-modal-#{b.id}", response.body
  end

  # Site SEMISTO en intégration manuelle (ex. pépinière du réseau sans stock live) :
  # au catalogue (réseau Semisto) MAIS quantités masquées (dispo oui/non).
  test "a semisto site with manual integration hides quantities on the plant page" do
    manual = site!(@wallonie, "Pépinière Semisto (manuelle)", integration: "manual", nursery_type: "semisto")
    fig = species!("Ficus carica", plant_type: "tree", edible_rating: 4)
    batch!(site: manual, species: fig, qty: 7, price_euros: "15")

    sign_in_portal
    get "/my/nursery/plants/#{fig.id}"
    assert_response :success
    assert_body I18n.t("my_semisto.nursery.plant.quantity_hidden")
    assert_no_body I18n.t("my_semisto.nursery.plant.quantity_available", count: 7)
  end

  # ── Réseau Semisto : le catalogue membre exclut les sites NON-`semisto` ──────
  test "the catalog excludes batches from non-semisto (partner) sites" do
    semisto = site!(@wallonie, "Pépinière Yggdrasil", nursery_type: "semisto")
    partner = site!(@wallonie, "Arbuste Fruitier", integration: "manual", nursery_type: "partner")
    apple_tree = species!("Malus domestica", plant_type: "tree", edible_rating: 5)
    pear_tree = species!("Pyrus communis", plant_type: "tree", edible_rating: 4)
    batch!(site: semisto, species: apple_tree, price_euros: "12")
    batch!(site: partner, species: pear_tree, price_euros: "20") # doit être invisible au portail

    # Unité : le catalogue ne charge que le lot du site semisto.
    catalog = MySemisto::NurseryCatalog.for(@member)
    latins = catalog.groups.map { |g| g.latin_name }
    assert_includes latins, "Malus domestica"
    assert_not_includes latins, "Pyrus communis"

    sign_in_portal
    get "/my/nursery"
    assert_response :success
    assert_select "[data-testid=plant-row]", count: 1
    assert_no_body "Pyrus communis"
  end

  test "a plant whose only batch is on a partner site is 404" do
    partner = site!(@wallonie, "Arbuste Fruitier", integration: "manual", nursery_type: "partner")
    pear_tree = species!("Pyrus communis", plant_type: "tree", edible_rating: 4)
    batch!(site: partner, species: pear_tree, price_euros: "20")

    sign_in_portal
    get "/my/nursery/plants/#{pear_tree.id}"
    assert_response :not_found
  end

  # Garde AU MODÈLE (doctrine projet) : un POST direct sur un lot d'un site partenaire
  # est refusé — le contrôleur répond 404 ET Nursery::CartItem invalide l'ajout.
  test "adding a partner-site batch to the cart is refused (model guard)" do
    partner = site!(@wallonie, "Arbuste Fruitier", integration: "manual", nursery_type: "partner")
    pear_tree = species!("Pyrus communis", plant_type: "tree", edible_rating: 4)
    b = batch!(site: partner, species: pear_tree, price_euros: "20")

    sign_in_portal
    assert_no_difference -> { Nursery::CartItem.count } do
      post "/my/nursery/cart", params: { stock_batch_id: b.id }
    end
    assert_response :not_found

    # Garde modèle : même en contournant le contrôleur, l'ajout n'est pas persisté.
    item = Nursery::Cart.for(@member).add(b, 1)
    assert_not item.persisted?
    assert_includes item.errors.attribute_names, :stock_batch
  end

  # Résilience : un lot DÉJÀ au panier puis sorti du catalogue (site devenu partenaire)
  # s'affiche sans 500 — la garde d'ajout est `on: :create`, pas rétroactive.
  test "a cart holding an out-of-catalog batch still renders without error" do
    site = site!(@wallonie, "Pépinière Yggdrasil", nursery_type: "semisto")
    plum = species!("Prunus domestica", plant_type: "tree", edible_rating: 5)
    b = batch!(site: site, species: plum, qty: 5, price_euros: "10")

    sign_in_portal
    post "/my/nursery/cart", params: { stock_batch_id: b.id, quantity: 2 }
    assert_equal 1, Nursery::Cart.for(@member).cart_items.count

    # Le site bascule hors réseau Semisto → le lot quitte le catalogue.
    site.update!(nursery_type: "partner", integration: "manual")

    get "/my/nursery/cart"
    assert_response :success
    assert_select "[data-testid=cart-line]", count: 1
    assert_body "Prunus domestica"
  end

  test "a seasonal empty state greets when only production stock exists" do
    site = site!(@wallonie, "Pépinière des 4 Sources")
    poire = species!("Pyrus communis", plant_type: "tree", edible_rating: 4)
    batch!(site: site, species: poire, status: "in_production", qty: 0, expected_on: Date.new(2026, 3, 1))

    sign_in_portal
    get "/my/nursery"
    assert_response :success
    assert_select "[data-testid=nursery-seasonal]"
    assert_body I18n.t("my_semisto.nursery.status.in_production")
  end

  test "the plant page is reachable and shows Planto characteristics; unknown plant is 404" do
    site = site!(@wallonie, "Pépinière des 4 Sources")
    noisetier = species!("Corylus avellana", plant_type: "shrub", edible_rating: 4,
                         hardiness: "-25°C", exposures: %w[sun partial-shade], height_description: "3–5 m")
    batch!(site: site, species: noisetier, price_euros: "9")

    sign_in_portal
    get "/my/nursery/plants/#{noisetier.id}"
    assert_response :success
    assert_select "[data-testid=plant-title]", text: "Corylus avellana"
    assert_select "[data-testid=plant-characteristics]"
    assert_body "-25°C"
    assert_body "3–5 m"
    # Libellés botaniques en FR (vocabulaire Planto réutilisé, jamais l'anglais).
    assert_body I18n.t("planto.columns.species.hardiness") # « Rusticité »
    assert_body I18n.t("planto.values.plant_type.shrub")   # « Arbuste »
    assert_no_body "Foliage type"

    get "/my/nursery/plants/999999"
    assert_response :not_found
  end

  # ── Panier serveur : CRUD + caps ─────────────────────────────────────────────
  test "adding, updating with caps, and removing cart items" do
    site = site!(@wallonie, "Pépinière des 4 Sources")
    plum = species!("Prunus domestica", plant_type: "tree", edible_rating: 5)
    b = batch!(site: site, species: plum, qty: 5, price_euros: "10")

    sign_in_portal
    assert_difference -> { Nursery::CartItem.count }, 1 do
      post "/my/nursery/cart", params: { stock_batch_id: b.id }
    end
    item = Nursery::Cart.for(@member).cart_items.first
    assert_equal 1, item.quantity

    # Cap au stock platform : 99 demandés → capé à 5 disponibles.
    patch "/my/nursery/cart/items/#{item.id}", params: { quantity: 99 }
    assert_equal 5, item.reload.quantity

    # Page panier.
    get "/my/nursery/cart"
    assert_response :success
    assert_select "[data-testid=cart-line]", count: 1
    assert_body "50 €" # 5 × 10 €

    delete "/my/nursery/cart/items/#{item.id}"
    assert_equal 0, Nursery::Cart.for(@member).cart_items.count
  end

  # ── Steppers du catalogue : FIXER la quantité d'un lot (commande en masse) ───
  test "setting a batch quantity from the catalog creates, updates, caps and removes the line" do
    site = site!(@wallonie, "Pépinière des 4 Sources")
    poire = species!("Pyrus communis", plant_type: "tree", edible_rating: 4)
    b = batch!(site: site, species: poire, qty: 6, price_euros: "10")

    sign_in_portal
    cart = Nursery::Cart.for(@member)

    # Fixe 4 → crée la ligne à 4 (commande en masse en une fois).
    assert_difference -> { Nursery::CartItem.count }, 1 do
      patch "/my/nursery/cart/batches/#{b.id}", params: { quantity: 4 }
    end
    assert_response :redirect # fallback HTML (le stepper passe par Turbo Stream)
    assert_equal 4, cart.quantity_for(b.id)

    # Re-fixe 2 → met à jour la même ligne (pas d'incrément).
    assert_no_difference -> { Nursery::CartItem.count } do
      patch "/my/nursery/cart/batches/#{b.id}", params: { quantity: 2 }
    end
    assert_equal 2, cart.quantity_for(b.id)

    # Fixe 99 → capé au stock platform (6).
    patch "/my/nursery/cart/batches/#{b.id}", params: { quantity: 99 }
    assert_equal 6, cart.quantity_for(b.id)

    # Fixe 0 → retire la ligne.
    assert_difference -> { Nursery::CartItem.count }, -1 do
      patch "/my/nursery/cart/batches/#{b.id}", params: { quantity: 0 }
    end
    assert_equal 0, cart.quantity_for(b.id)
  end

  test "setting a quantity on a manual semisto batch does not cap (quantities hidden)" do
    manual = site!(@wallonie, "Pépinière Semisto (manuelle)", integration: "manual", nursery_type: "semisto")
    fig = species!("Ficus carica", plant_type: "tree", edible_rating: 4)
    b = batch!(site: manual, species: fig, qty: 3, price_euros: "15")

    sign_in_portal
    patch "/my/nursery/cart/batches/#{b.id}", params: { quantity: 30 }
    assert_equal 30, Nursery::Cart.for(@member).quantity_for(b.id) # pas de cap sur un site manual
  end

  test "setting a quantity on an unknown batch is a 404" do
    sign_in_portal
    patch "/my/nursery/cart/batches/999999", params: { quantity: 2 }
    assert_response :not_found
  end

  # ── Commande complète : PEP + 2 emails + panier vidé + member lié ────────────
  test "checkout creates a member-linked order with a PEP number, sends 2 emails, empties the cart" do
    site = site!(@wallonie, "Pépinière des 4 Sources")
    fram = species!("Rubus idaeus", plant_type: "shrub", edible_rating: 4)
    b = batch!(site: site, species: fram, qty: 8, price_euros: "5")

    sign_in_portal
    post "/my/nursery/cart", params: { stock_batch_id: b.id, quantity: 3 }

    assert_difference -> { Nursery::Order.count }, 1 do
      assert_enqueued_emails 2 do
        post "/my/nursery/cart/checkout", params: {
          pickup_site_id: site.id, customer_name: "Jean Test",
          customer_email: "jean@example.com", desired_pickup_on: "2026-04-15", notes: "Merci !"
        }
      end
    end

    order = Nursery::Order.last
    assert_equal @member.id, order.member_id
    assert order.is_member
    assert_equal "standard", order.price_level
    assert_equal "new", order.status
    assert_match(/\APEP-\d{4}-\d{4}\z/, order.order_number)
    assert_equal @wallonie.id, order.hub_id
    assert_equal site.id, order.pickup_site_id
    assert_equal Date.new(2026, 4, 15), order.desired_pickup_on
    assert_equal 1, order.order_lines.size
    assert_equal 1500, order.total_cents # 3 × 5 €
    assert_empty Nursery::Cart.for(@member).cart_items

    # Confirmation.
    assert_redirected_to "/my/nursery/orders/#{order.id}"
    follow_redirect!
    assert_body order.order_number
    assert_body I18n.t("my_semisto.nursery.orders.copy_sent", email: "jean@example.com")
  end

  test "checkout with an empty cart or no pickup point is rejected with FR messages (422)" do
    sign_in_portal
    # Panier vide.
    post "/my/nursery/cart/checkout", params: { pickup_site_id: "" }
    assert_response :unprocessable_entity
    assert_body I18n.t("my_semisto.nursery.checkout.errors.empty_cart")

    # Panier non vide mais aucun point de retrait.
    site = site!(@wallonie, "Pépinière des 4 Sources")
    sp = species!("Vaccinium corymbosum", plant_type: "shrub", edible_rating: 5)
    b = batch!(site: site, species: sp, price_euros: "7")
    post "/my/nursery/cart", params: { stock_batch_id: b.id }
    post "/my/nursery/cart/checkout", params: { pickup_site_id: "" }
    assert_response :unprocessable_entity
    assert_body I18n.t("my_semisto.nursery.checkout.errors.pickup_required")
    assert_equal 0, Nursery::Order.count
  end

  # ── « Mes commandes » : self-only (matrice) ──────────────────────────────────
  test "orders index and show are self-only; another member's order is 404" do
    site = site!(@wallonie, "Pépinière des 4 Sources")
    sp = species!("Corylus maxima", plant_type: "shrub", edible_rating: 4)
    b = batch!(site: site, species: sp, qty: 5, price_euros: "9")

    # Commande d'un AUTRE membre (le voisin).
    other_cart = Nursery::Cart.for(@stranger)
    other_cart.add(b, 1)
    foreign = MySemisto::NurseryCheckout.new(member: @stranger, cart: other_cart,
      params: { pickup_site_id: site.id, customer_name: "Autre", customer_email: "autre@example.com" }).call.order

    sign_in_portal(@member)
    get "/my/nursery/orders"
    assert_response :success
    assert_select "[data-testid=order-row]", count: 0 # le membre n'a aucune commande

    # La commande de l'autre membre → 404 (jamais 403).
    get "/my/nursery/orders/#{foreign.id}"
    assert_response :not_found
  end

  test "the order detail surfaces a partial-reservation notice once processed short of stock" do
    site = site!(@wallonie, "Pépinière des 4 Sources")
    sp = species!("Amelanchier lamarckii", plant_type: "shrub", edible_rating: 5)
    b = batch!(site: site, species: sp, qty: 5, price_euros: "12")

    cart = Nursery::Cart.for(@member)
    cart.add(b, 5)
    order = MySemisto::NurseryCheckout.new(member: @member, cart: cart,
      params: { pickup_site_id: site.id, customer_name: "Jean", customer_email: "jean@example.com" }).call.order

    # Le stock chute avant traitement (une autre commande a réservé) → réservation
    # partielle NON silencieuse au passage en préparation.
    b.update!(available_quantity: 2)
    result = order.process!
    assert result.partial? || result.none_reserved?

    sign_in_portal
    get "/my/nursery/orders/#{order.id}"
    assert_response :success
    assert_select "[data-testid=order-partial]"
    assert_body I18n.t("my_semisto.nursery.orders.line_unreserved")
  end

  # 2026-10-28 (Michael) : commandes en ligne désactivées, la pépinière gelée
  # ne s'affiche plus sur l'accueil, même avec une commande en cours.
  test "a frozen nursery keeps the active order off the dashboard" do
    site = site!(@wallonie, "Pépinière des 4 Sources")
    sp = species!("Sambucus nigra", plant_type: "shrub", edible_rating: 3)
    cart = Nursery::Cart.for(@member)
    cart.add(batch!(site: site, species: sp, price_euros: "6"), 1)
    MySemisto::NurseryCheckout.new(member: @member, cart: cart,
      params: { pickup_site_id: site.id, customer_name: "Jean", customer_email: "jean@example.com" }).call

    sign_in_portal
    get "/my"
    assert_response :success
    assert_select "[data-testid=nursery-active-card]", count: 0
  end

  # ── Commande active surfacée (accueil + bandeau catalogue) ───────────────────
  test "an active order surfaces on the dashboard and the catalog banner" do
    site = site!(@wallonie, "Pépinière des 4 Sources")
    sp = species!("Sambucus nigra", plant_type: "shrub", edible_rating: 3)
    b = batch!(site: site, species: sp, price_euros: "6")
    cart = Nursery::Cart.for(@member)
    cart.add(b, 1)
    order = MySemisto::NurseryCheckout.new(member: @member, cart: cart,
      params: { pickup_site_id: site.id, customer_name: "Jean", customer_email: "jean@example.com" }).call.order

    sign_in_portal
    Nursery::FreezeSwitch.unfreeze!
    get "/my"
    assert_select "[data-testid=nursery-active-card]"
    Nursery::FreezeSwitch.refreeze!
    get "/my/nursery"
    assert_select "[data-testid=nursery-active-banner]"
    assert_body order.order_number
  end

  # ── Fiche RICHE : photos externes + attribution + calendrier + note gustative ─
  test "the plant modal shows a real photo with attribution, taste stars and a compact calendar" do
    site = site!(@wallonie, "Pépinière des 4 Sources")
    apple_tree = species!("Malus domestica", plant_type: "tree", edible_rating: 5,
                       fruiting_months: %w[août septembre], harvest_months: %w[septembre octobre])
    reinette = variety!(apple_tree, "Malus domestica 'Reinette grise'")
    reinette.update!(taste_rating: 5)
    photo!(reinette, url: "https://static.example.org/reinette.jpg", author: "Jane Botaniste", platform: "iNaturalist")
    batch!(site: site, species: apple_tree, variety: reinette, price_euros: "12")

    sign_in_portal
    get "/my/nursery/plants/#{apple_tree.id}?variety_id=#{reinette.id}",
        headers: { "Turbo-Frame" => "ms-nursery-modal" }
    assert_response :success

    # Photo réelle en tête (URL externe), chargée en lazy, dans le cadre à repli.
    assert_select "[data-testid=plant-fiche-photo][src='https://static.example.org/reinette.jpg'][loading=lazy]"
    assert_select "[data-controller~='my-semisto-photo'] [data-testid=plant-fiche-photo]"
    # Attribution affichée (obligation morale/légale — photos de plateformes externes).
    assert_select "[data-testid=plant-fiche-credit]"
    assert_body "© Jane Botaniste"
    assert_body "iNaturalist"
    # Étoiles gustatives (variété notée) + bande calendrier compacte récolte/fructification.
    assert_select "[data-testid=plant-fiche-taste]"
    assert_select "[data-testid=plant-fiche-calendar]"
    assert_body I18n.t("my_semisto.nursery.plant.calendar.harvest")
    assert_body I18n.t("my_semisto.nursery.plant.calendar.fruiting")
  end

  test "the modal lead photo prefers the variety's photo, else falls back to the species'" do
    site = site!(@wallonie, "Pépinière des 4 Sources")
    species = species!("Prunus avium", plant_type: "tree", edible_rating: 5)
    photo!(species, url: "https://static.example.org/espece.jpg", role: "habit")
    cultivar = variety!(species, "Prunus avium 'Bigarreau'")
    batch!(site: site, species: species, variety: cultivar, price_euros: "14")

    sign_in_portal
    # Variété SANS photo → on retombe sur la photo de l'ESPÈCE.
    get "/my/nursery/plants/#{species.id}?variety_id=#{cultivar.id}",
        headers: { "Turbo-Frame" => "ms-nursery-modal" }
    assert_select "[data-testid=plant-fiche-photo][src='https://static.example.org/espece.jpg']"

    # Une photo de VARIÉTÉ prime désormais (jamais le mélange inter-cultivars).
    photo!(cultivar, url: "https://static.example.org/cultivar.jpg", role: "fruit")
    get "/my/nursery/plants/#{species.id}?variety_id=#{cultivar.id}",
        headers: { "Turbo-Frame" => "ms-nursery-modal" }
    assert_select "[data-testid=plant-fiche-photo][src='https://static.example.org/cultivar.jpg']"
  end

  test "the lead photo follows role relevance (fruit before general)" do
    site = site!(@wallonie, "Pépinière des 4 Sources")
    sp = species!("Ribes rubrum", plant_type: "shrub", edible_rating: 4)
    photo!(sp, url: "https://static.example.org/general.jpg", role: "general")
    photo!(sp, url: "https://static.example.org/fruit.jpg", role: "fruit")
    batch!(site: site, species: sp, price_euros: "6")

    sign_in_portal
    get "/my/nursery/plants/#{sp.id}", headers: { "Turbo-Frame" => "ms-nursery-modal" }
    assert_select "[data-testid=plant-fiche-photo][src='https://static.example.org/fruit.jpg']"
  end

  test "the modal wires the silhouette as the broken-photo fallback" do
    site = site!(@wallonie, "Pépinière des 4 Sources")
    sp = species!("Ficus carica", plant_type: "tree", edible_rating: 4)
    sp.silhouette_illustration.attach(io: StringIO.new("png-bytes"), filename: "fig.png", content_type: "image/png")
    photo!(sp, url: "https://static.example.org/fig.jpg")
    batch!(site: site, species: sp, price_euros: "15")

    sign_in_portal
    get "/my/nursery/plants/#{sp.id}", headers: { "Turbo-Frame" => "ms-nursery-modal" }
    assert_response :success
    assert_select "[data-controller~='my-semisto-photo']"
    assert_select "[data-testid=plant-fiche-photo][data-action*='my-semisto-photo#onError']"
    # La silhouette ActiveStorage est câblée comme valeur de repli.
    assert_match %r{data-my-semisto-photo-fallback-value="[^"]*(?:rails/active_storage|\.png)}, response.body
  end

  test "the full plant page renders a photo gallery with attributions and the full calendar" do
    site = site!(@wallonie, "Pépinière des 4 Sources")
    sp = species!("Corylus avellana", plant_type: "shrub", edible_rating: 4,
                  flowering_months: %w[février mars], fruiting_months: %w[septembre],
                  harvest_months: %w[septembre octobre], planting_seasons: %w[automne],
                  pruning_months: %w[février])
    photo!(sp, url: "https://static.example.org/noisetier-1.jpg", author: "Alex Photo", platform: "GBIF")
    photo!(sp, url: "https://static.example.org/noisetier-2.jpg", role: "habit", author: "Sam Field", platform: "Wikimedia")
    batch!(site: site, species: sp, price_euros: "9")

    sign_in_portal
    get "/my/nursery/plants/#{sp.id}"
    assert_response :success
    assert_select "[data-testid=plant-gallery]"
    assert_select "[data-testid=plant-gallery-item]", count: 2
    assert_body "© Alex Photo"
    assert_body "Wikimedia"
    # Calendrier complet : floraison, plantation (saison étalée), taille tous rendus.
    assert_select "[data-testid=plant-calendar]"
    assert_body I18n.t("my_semisto.nursery.plant.calendar.flowering")
    assert_body I18n.t("my_semisto.nursery.plant.calendar.planting")
    assert_body I18n.t("my_semisto.nursery.plant.calendar.pruning")
  end

  test "a plant without photos shows no gallery and no attribution line" do
    site = site!(@wallonie, "Pépinière des 4 Sources")
    sp = species!("Mentha spicata", plant_type: "herbaceous", edible_rating: 3)
    batch!(site: site, species: sp, price_euros: "4")

    sign_in_portal
    get "/my/nursery/plants/#{sp.id}"
    assert_response :success
    assert_select "[data-testid=plant-gallery]", count: 0

    get "/my/nursery/plants/#{sp.id}", headers: { "Turbo-Frame" => "ms-nursery-modal" }
    assert_select "[data-testid=plant-fiche-credit]", count: 0
  end

  test "the full page surfaces variety field notes when present" do
    site = site!(@wallonie, "Pépinière des 4 Sources")
    sp = species!("Malus domestica", plant_type: "tree", edible_rating: 5)
    rein = variety!(sp, "Malus domestica 'Reinette'")
    rein.update!(description: "Chair fine, légèrement acidulée.", additional_notes: "Excellente en conservation hivernale.")
    batch!(site: site, species: sp, variety: rein, price_euros: "12")

    sign_in_portal
    get "/my/nursery/plants/#{sp.id}?variety_id=#{rein.id}"
    assert_response :success
    assert_select "[data-testid=plant-variety-notes]"
    assert_body "Chair fine, légèrement acidulée."
    assert_body "Excellente en conservation hivernale."
  end

  # ── Nav ──────────────────────────────────────────────────────────────────────
  # Refonte, étape 1 (Michael, 2026-10-14) — la pépinière est gelée : l'entrée
  # quitte le menu, les pages restent joignables par leur adresse.
  test "the frozen Pépinière has no nav entry, but its pages still answer" do
    sign_in_portal
    get "/my"
    assert_response :success
    assert_select "nav[aria-label=?] a[href$='/nursery']", I18n.t("my_semisto.nav.aria"), count: 0
    assert_select "#nursery-badge-desktop", count: 0

    get "/my/nursery"
    assert_response :success
  end

  # ── Bloc identité (bug Michael 2026-07-11) ───────────────────────────────────
  test "the profile entry is no longer a nav item, on desktop and mobile shells" do
    sign_in_portal
    get "/my"
    assert_response :success
    # AUCUNE entrée de nav vers le profil (ni desktop ni mobile — la nav est rendue
    # deux fois via le même partial).
    assert_select "nav[aria-label=?] a[href$='/profile']",
                  I18n.t("my_semisto.nav.aria"), count: 0
  end

  # Le cadre de l'app (donc le bloc identité) n'est pas porté par l'adresse dédiée du
  # portail : on le lit sur l'adresse de l'app, sur des pages v1 qu'elle sert encore
  # (l'accueil, lui, renvoie vers l'écran React).
  test "the identity block is present on both shells and links to the profile" do
    on_app_address do
      sign_in_portal
      get "/my/nursery"
      assert_response :success
      # Deux blocs identité : un dans la sidebar desktop, un dans le panneau mobile.
      # Refonte, étape 8 : ce membre a un compte Terranova : ce sont ceux du cadre,
      # dans sa barre et dans son tiroir.
      assert_select "[data-testid=cadre-identity]", count: 2
      assert_select "[data-testid=cadre-identity][href$='/profile']", count: 2
      # Nom du membre porté par le bloc identité.
      assert_select "[data-testid=cadre-identity] .my-identity-name", text: @member.name
    end
  end

  test "the identity block carries aria-current on the profile page" do
    on_app_address do
      sign_in_portal
      get "/my/profile", params: { ancienne: 1 }
      assert_response :success
      # Actif sur /profile : aria-current=page + classe d'état.
      assert_select "[data-testid=cadre-identity][aria-current=page].is-active", count: 2
      # Ailleurs, jamais actif.
      get "/my/nursery"
      assert_select "[data-testid=cadre-identity][aria-current=page]", count: 0
    end
  end
end
