require "application_system_test_case"

# P.2 — captures PR des écrans Pépinière (portail membre) avec données réalistes :
# catalogue par usages (≥6 espèces sur ≥3 catégories, 2 sites dont 1 partenaire
# manual), fiche plante-page, panier serveur, confirmation de commande, « Mes
# commandes ». Une commande active est présente (bandeau catalogue + carte accueil).
class MySemistoNurseryTest < ApplicationSystemTestCase
  include PortailEnBancSysteme
  setup do
    @member  = Member.create!(email: "jeanne.pepiniere@example.com", name: "Jeanne Roux", locale: "fr", portal_enabled: true)
    @member.member_enrollments.create!(hub: hubs(:wallonie)) # gate ASBL #355 (#696)
    @wallonie = hubs(:wallonie)

    @semisto = Nursery::Site.create!(hub: @wallonie, name: "Pépinière des 4 Sources", city: "Yvoir",
                                     integration: "platform", nursery_type: "semisto", is_pickup_point: true,
                                     contact_email: "pepiniere@4sources.example")
    @partner = Nursery::Site.create!(hub: @wallonie, name: "Pépinière du Val", city: "Dinant",
                                     integration: "manual", nursery_type: "partner", is_pickup_point: false,
                                     contact_email: "val@example")
    @g9 = container("Godet 9", "G9")
    @c3 = container("Conteneur 3 L", "C3")

    # ≥6 espèces sur 4 catégories d'usage.
    apple_tree = species("Malus domestica", "tree", 5, common: "Pommier")
    reinette = Plant::Variety.create!(species: apple_tree, latin_name: "Malus domestica 'Reinette grise'", common_names_fr: "Reinette grise")
    plum_tree = species("Prunus domestica", "tree", 5, common: "Prunier", hardiness: "-28°C",
                      exposures: %w[sun], height_description: "3–4 m")
    cassis = species("Ribes nigrum", "shrub", 4, common: "Cassissier")
    framb  = species("Rubus idaeus", "shrub", 4, common: "Framboisier")
    menthe = species("Mentha spicata", "herbaceous", 3, common: "Menthe verte")
    melisse = species("Melissa officinalis", "herbaceous", 3, common: "Mélisse")
    kiwi   = species("Actinidia deliciosa", "climber", 4, common: "Kiwi")

    batch(@semisto, apple_tree, variety: reinette, container: @g9, price: "12")
    batch(@partner, apple_tree, variety: reinette, container: @c3, price: "18") # site manual → dispo oui/non
    batch(@semisto, plum_tree, container: @c3, price: "22", status: "in_production", expected_on: 3.months.from_now.to_date)
    batch(@semisto, cassis, container: @g9, price: "6", qty: 24)
    batch(@semisto, framb, container: @g9, price: "5", qty: 40)
    batch(@semisto, menthe, container: @g9, price: "4", qty: 30)
    batch(@semisto, melisse, container: @g9, price: "4", qty: 18)
    batch(@semisto, kiwi, container: @c3, price: "16", qty: 8)

    # Commande active (bandeau + « Mes commandes »).
    seed = species("Sambucus nigra", "shrub", 3, common: "Sureau noir")
    b = batch(@semisto, seed, container: @g9, price: "7", qty: 10)
    cart = Nursery::Cart.for(@member)
    cart.add(b, 2)
    @active = MySemisto::NurseryCheckout.new(member: @member, cart: cart,
      params: { pickup_site_id: @semisto.id, customer_name: "Jeanne Roux", customer_email: @member.email }).call.order
  end

  def species(latin, type, edible, common: "", **attrs)
    Plant::Species.create!(latin_name: latin, plant_type: type, edible_rating: edible,
                           life_cycle: "perennial", common_names_fr: common, **attrs)
  end

  def container(name, short) = Nursery::Container.create!(hub: @wallonie, name: name, short_name: short)

  def batch(site, sp, variety: nil, container: @g9, price: "8", qty: 12, status: "available", expected_on: nil)
    Nursery::StockBatch.create!(site: site, species: sp, variety: variety, container: container, status: status,
                                quantity: qty, available_quantity: (status == "available" ? qty : 0),
                                price_euros: price, expected_availability_on: expected_on)
  end

  def sign_in_portal
    visit my_semisto_verify_path(token: MySemisto::Token.login_link(@member))
  end

  def freeze_animations
    page.execute_script(<<~JS)
      const style = document.createElement("style");
      style.innerHTML = "*, *::before, *::after { animation: none !important; transition: none !important; }";
      document.head.appendChild(style);
    JS
  end

  # PNG couleur unie minimal (encodé à la main) — sert de VRAIE image servie par
  # l'app (ActiveStorage), donc rendue de façon fiable et HORS-LIGNE par le
  # navigateur headless (contrairement à une URL externe qui casserait en test).
  def solid_png(rgb, w: 240, h: 180)
    require "zlib"
    pixel = rgb.pack("C3")
    row   = ("\x00".b + pixel * w).b
    raw   = (row * h).b
    chunk = ->(type, data) { [ data.bytesize ].pack("N") + type + data + [ Zlib.crc32(type + data) ].pack("N") }
    ihdr  = [ w, h ].pack("N2") + [ 8, 2, 0, 0, 0 ].pack("C5")
    ([ 137, 80, 78, 71, 13, 10, 26, 10 ].pack("C8") +
      chunk.call("IHDR", ihdr) + chunk.call("IDAT", Zlib::Deflate.deflate(raw)) + chunk.call("IEND", "")).b
  end

  def attach_photo(target, rgb, role:, author:, platform:, license:)
    photo = Plant::Photo.new(target: target, role: role, attribution_author: author,
                             source_platform: platform, license: license)
    # Attacher AVANT save : la validation `image_or_url_present` exige une source.
    photo.image.attach(io: StringIO.new(solid_png(rgb)), filename: "#{author.parameterize}.png", content_type: "image/png")
    photo.save!
    photo
  end

  # Attend que toutes les images (banner + galerie lazy) soient chargées avant capture.
  def wait_for_images
    Timeout.timeout(6) do
      sleep 0.1 until page.evaluate_script(
        "Array.from(document.images).every(i => i.complete && i.naturalWidth > 0)"
      )
    end
  rescue Timeout::Error
    # meilleure effort : on capture quand même
  end

  test "nursery table, plant modal, cart, confirmation and orders render and get captured" do
    sign_in_portal

    # Catalogue en TABLEAU — sections d'usage + bandeau commande active.
    visit my_semisto_nursery_path
    assert_selector "[data-testid=nursery-table]"
    # Les titres de section sont mis en majuscules par CSS → comparaison insensible.
    assert_text(/#{Regexp.escape(I18n.t('my_semisto.nursery.categories.fruit_trees'))}/i)
    assert_text(/#{Regexp.escape(I18n.t('my_semisto.nursery.categories.small_fruits'))}/i)
    assert_selector "[data-testid=nursery-active-banner]"
    freeze_animations
    screenshot_responsive "nursery-table-catalogue"

    # Commande EN MASSE depuis la LIGNE : stepper inline, SANS quitter le tableau.
    framb = find("[data-testid=plant-row]", text: "Rubus idaeus")
    framb.find("[data-testid=add-to-cart]").click
    assert_selector "[data-testid=plant-row] [data-testid=qty-stepper]" # « Ajouter » → − 1 +
    # +1 depuis la ligne → quantité 2 ; badge nav + barre panier sticky à jour (Turbo Stream).
    find("[data-testid=plant-row]", text: "Rubus idaeus").find("button[data-delta='1']").click
    assert_selector "[data-testid=plant-row] input[name=quantity][value='2']"
    assert_selector "[data-testid=nursery-cart-badge]", text: "2"
    # Badge « X au panier » sur la ligne (cue de progression — CDO).
    assert_selector "[data-testid=plant-row] [data-testid=plant-row-in-cart]"
    assert_selector "[data-testid=nursery-cart-bar]", visible: :all # barre sticky (mobile)
    freeze_animations
    screenshot_responsive "nursery-table-catalogue-panier"

    # Détail en MODALE — clic sur le nom d'une plante EN STOCK (chemin principal).
    find("[data-testid=plant-row]", text: "Ribes nigrum").find("[data-testid=plant-row-link]").click
    assert_selector "[data-testid=plant-fiche]"
    assert_selector "[data-testid=plant-fiche-title]", text: "Ribes nigrum"
    freeze_animations
    screenshot_responsive "nursery-table-fiche-modale"

    # Ajout au panier DEPUIS la modale, puis fermeture (chemin secondaire d'ajout).
    within "[data-testid=plant-fiche]" do
      first("[data-testid=add-to-cart]").click
      assert_selector "[data-testid=qty-stepper]"
    end
    find("[data-testid=plant-fiche-close]").click
    assert_no_selector "[data-testid=plant-fiche]" # dialog fermé

    # Page panier (framboisier ×2 depuis la ligne + cassis ×1 depuis la modale).
    visit my_semisto_nursery_cart_path
    assert_selector "[data-testid=cart-line]", minimum: 2
    assert_selector "[data-testid=checkout-form]"
    freeze_animations
    screenshot_responsive "nursery-table-panier"

    # Commande → page de confirmation.
    select "#{@semisto.display_name} — #{@semisto.city}", from: "pickup_site_id"
    click_button I18n.t("my_semisto.nursery.checkout.submit")
    assert_selector "[data-testid=order-detail]"
    assert_text I18n.t("my_semisto.nursery.orders.change_hint")
    freeze_animations
    screenshot_responsive "nursery-table-confirmation"

    # Mes commandes.
    visit my_semisto_nursery_orders_path
    assert_selector "[data-testid=order-row]", minimum: 1
    freeze_animations
    screenshot_responsive "nursery-table-mes-commandes"
  end

  # Fiche plante RICHE (P.2) — les données existent déjà (photos externes, silhouettes,
  # calendriers, note gustative) : on prouve l'AFFICHAGE. Photos servies par
  # ActiveStorage (rendu fiable hors-ligne) ; captures MODALE + FICHE (desktop+mobile).
  test "the rich plant modal and full page render photos, attribution, calendar and taste" do
    apple_tree  = Plant::Species.find_by!(latin_name: "Malus domestica")
    reinette = Plant::Variety.find_by!(latin_name: "Malus domestica 'Reinette grise'")
    apple_tree.update!(description: "Pilier de la forêt-jardin tempérée, généreux et rustique.",
                    flowering_months: %w[avril mai], fruiting_months: %w[août septembre],
                    harvest_months: %w[septembre octobre], planting_seasons: %w[automne],
                    pruning_months: %w[février])
    reinette.update!(taste_rating: 5, description: "Chair fine et parfumée, légèrement acidulée.",
                     additional_notes: "Se conserve tout l'hiver en cave fraîche.")
    attach_photo(reinette, [ 168, 44, 40 ], role: "fruit",  author: "Camille Verger", platform: "iNaturalist", license: "CC BY-NC")
    attach_photo(reinette, [ 206, 132, 54 ], role: "habit", author: "Léa Pomone",     platform: "Wikimedia",   license: "CC BY-SA")
    attach_photo(apple_tree,  [ 118, 148, 74 ], role: "flower", author: "Sam Fleur",      platform: "GBIF",        license: "CC0")

    sign_in_portal

    # Modale RICHE depuis la ligne « Malus domestica » (photo + attribution + étoiles + calendrier).
    visit my_semisto_nursery_path
    find("[data-testid=plant-row]", text: "Malus domestica").find("[data-testid=plant-row-link]").click
    assert_selector "[data-testid=plant-fiche]"
    assert_selector "[data-testid=plant-fiche-photo]"
    assert_selector "[data-testid=plant-fiche-credit]"
    assert_selector "[data-testid=plant-fiche-taste]"
    assert_selector "[data-testid=plant-fiche-calendar]"
    wait_for_images
    freeze_animations
    screenshot_responsive "plant-rich-modale"

    # Fiche COMPLÈTE (page) : galerie + calendrier complet + note gustative + notes variétales.
    visit my_semisto_nursery_plant_path(apple_tree.id, variety_id: reinette.id)
    assert_selector "[data-testid=plant-gallery-item]", minimum: 2
    assert_selector "[data-testid=plant-calendar]"
    assert_selector "[data-testid=plant-taste]"
    assert_selector "[data-testid=plant-variety-notes]"
    # Déclenche le lazy-load des vignettes puis attend le chargement avant la capture.
    page.execute_script("window.scrollTo(0, document.body.scrollHeight)")
    wait_for_images
    page.execute_script("window.scrollTo(0, 0)")
    freeze_animations
    screenshot_fullpage "plant-rich-fiche"
  end
end
