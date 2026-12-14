require "test_helper"

# Bug Michael 2026-07-10 — sur le HOST DÉDIÉ (my.semisto.org), les helpers de
# routes nommés renvoyaient le préfixe /my : cartes plantes, panier, callout
# commande et POST de formulaires tombaient dans le catch-all → accueil.
# Ce test verrouille le régime host dédié : (1) AUCUN href/action "/my/…" ne
# fuit dans les pages du portail ; (2) le parcours pépinière fonctionne à la
# racine ; (3) un lien profond /my/… est préservé (redirigé vers la racine).
class MySemistoDedicatedHostTest < ActionDispatch::IntegrationTest
  DEDICATED_HOST = "my.semisto.example".freeze

  setup do
    MySemisto::AuthThrottle.reset!
    @previous_host = ENV["MY_SEMISTO_HOST"]
    ENV["MY_SEMISTO_HOST"] = DEDICATED_HOST
    host! DEDICATED_HOST
    @member   = members(:one_member)
    @wallonie = hubs(:wallonie)
  end

  teardown do
    @previous_host.nil? ? ENV.delete("MY_SEMISTO_HOST") : ENV["MY_SEMISTO_HOST"] = @previous_host
    MySemisto::AuthThrottle.reset!
  end

  def sign_in_portal(member = @member)
    get "/auth/verify", params: { token: MySemisto::Token.login_link(member) }
  end

  # Une espèce et une palette, pour que les pages de la base rendent des liens
  # réels (une page vide ne prouverait rien sur les préfixes).
  def database_fixture!
    species = Plant::Species.create!(latin_name: "Amelanchier alnifolia", plant_type: "shrub",
                                     edible_parts: [ "fruit" ], harvest_months: %w[jun jul])
    palette = @member.plant_palettes.create!(name: "Lisière nord")
    palette.add_species(species, added_by: @member)
    species
  end

  def nursery_fixture!
    site = Nursery::Site.create!(hub: @wallonie, name: "Pép. hôte", integration: "platform",
                                 nursery_type: "semisto", is_pickup_point: true, city: "Yvoir",
                                 contact_email: "pep-hote@example.com")
    container = Nursery::Container.create!(hub: @wallonie, name: "Godet 9", short_name: "G9")
    species = Plant::Species.create!(latin_name: "Corylus avellana", plant_type: "shrub", life_cycle: "perennial")
    Nursery::StockBatch.create!(hub: @wallonie, site: site, container: container, species: species,
                                status: "available", quantity: 10, available_quantity: 10, price_cents: 850)
    species
  end

  def assert_no_prefixed_leak(page_label)
    assert_response :success, "#{page_label} doit répondre 200 sur le host dédié"
    %w[href="/my/ href="/my" action="/my/ action="/my"].each do |leak|
      assert_not_includes response.body, leak,
        "#{page_label} : un chemin préfixé /my fuit sur le host dédié (#{leak})"
    end
  end

  test "aucune page du portail ne fuit de chemin /my sur le host dédié" do
    nursery_fixture!
    sign_in_portal

    database_fixture!

    { "accueil" => "/", "annuaire" => "/directory", "academy" => "/academy",
      "profil" => "/profile", "catalogue" => "/nursery", "panier" => "/nursery/cart",
      "commandes" => "/nursery/orders",
      # Base de données botanique (ISC-320→326) : mêmes règles, mêmes gardes.
      "base de données" => "/database", "palettes" => "/database/palettes" }.each do |label, path|
      get path
      assert_no_prefixed_leak(label)
    end
  end

  test "le bloc identité pointe vers /profile sans préfixe /my sur le host dédié" do
    sign_in_portal
    get root_path(ancienne: 1)
    assert_response :success
    # Le lien du bloc identité est host-aware : /profile (jamais /my/profile).
    assert_select "[data-testid=my-identity][href='/profile']"
    assert_select "[data-testid=my-identity][href='/my/profile']", count: 0
  end

  test "le parcours pépinière fonctionne à la racine du host dédié" do
    species = nursery_fixture!
    sign_in_portal

    get "/nursery"
    assert_response :success
    assert_includes response.body, "href=\"/nursery/plants/#{species.id}\"",
      "la carte plante doit pointer vers la fiche à la racine"

    get "/nursery/plants/#{species.id}"
    assert_response :success, "la fiche plante doit s'ouvrir (pas de renvoi accueil)"

    batch = Nursery::StockBatch.last
    post "/nursery/cart", params: { stock_batch_id: batch.id, quantity: 2 }
    follow_redirect! if response.redirect?
    get "/nursery/cart"
    assert_response :success
    assert_includes response.body, "Corylus avellana", "le panier contient l'ajout"
  end

  test "un lien profond /my/… sur le host dédié est préservé, pas renvoyé à l'accueil" do
    species = nursery_fixture!
    sign_in_portal

    get "/my/nursery/plants/#{species.id}?variety_id="
    assert_redirected_to "/nursery/plants/#{species.id}?variety_id="
    assert_response :moved_permanently

    get "/my"
    assert_redirected_to "/"
  end
end
