require "test_helper"

# v2 : l'accueil d'Administratif (`GET /api/v1/my/administration/home`), pour
# l'écran React `/app/administration`. Les mêmes chiffres que l'écran v1
# `/administratio/overview` (mêmes services), la même garde (le grant
# `administratio` dans le hub courant), et rien d'un autre hub.
class ApiMyAdministratifAccueilTest < ActionDispatch::IntegrationTest
  URL = "/api/v1/my/administration/home".freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @asbl = structures(:semisto_asbl)
    @yggdrasil = structures(:yggdrasil)
  end

  def depense(nom, euros, status:, date: Date.current, structure: @asbl)
    @hub.expenses.create!(name: nom, amount_excl_vat_euros: euros.to_s, vat_rate: "0", status: status,
                          payment_type: "bank_transfer", invoice_date: date, structure: structure)
  end

  def recette(nom, euros, status:, date: Date.current, structure: @asbl)
    @hub.revenues.create!(name: nom, amount_excl_vat_euros: euros.to_s, vat_rate: "0", status: status,
                          payment_method: "bank_transfer", date: date, structure: structure)
  end

  def lire(params = {})
    get URL, params: params
    assert_response :success
    JSON.parse(response.body)["administratif_accueil"]
  end

  test "sans le grant administratio : 403, comme l'écran v1" do
    InterfaceGrant.where(user: @user, interface: "administratio").delete_all
    get URL
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
  end

  test "un hub sans pièce : vide, avec la barre, les structures et l'exercice en cours" do
    a = lire
    assert a["vide"]
    assert_nil a["en_suspens"]
    assert_equal [ "argent", "pieces", "comptoir", "association", "rapports" ], a.dig("barre", "groupes").map { |g| g["cle"] }
    assert_equal "Argent", a.dig("barre", "groupes", 0, "libelle")
    assert_equal({ "cle" => "overview", "libelle" => "Accueil", "url" => "/app/administration" }, a.dig("barre", "accueil"))
    mouvements = a.dig("barre", "groupes", 0, "entrees", 0)
    assert_equal [ "transactions", "Mouvements" ], mouvements.values_at("cle", "libelle")
    assert_equal "/app/administration/transactions?fiscal_year=#{Date.current.year}", mouvements["url"]
    assert_equal [ "Réglages", "Catégories", "Journal des pièces" ], a.dig("barre", "reglages").map { |e| e["libelle"] }
    assert_equal [ @asbl.name, @yggdrasil.name ], a.dig("contexte", "structures").map { |s| s["nom"] }
    assert_nil a.dig("contexte", "structure")
    assert_equal Date.current.year, a.dig("contexte", "exercice")
    assert_equal "Exercice #{Date.current.year}", a.dig("periode", "libelle")
    assert_equal "exercice", a.dig("periode", "actif")
    assert_equal "Ce trimestre", a.dig("periode", "trimestre", "libelle")
  end

  test "les indicateurs, l'argent en suspens et les pièces récentes : les chiffres de la v1" do
    depense("Facture récente", 120, status: "ready_for_payment")
    depense("Facture ancienne", 30, status: "ready_for_payment", date: 40.days.ago.to_date)
    depense("Facture à valider", 10, status: "processing")
    recette("Atelier", 500, status: "confirmed")
    a = lire
    assert_not a["vide"]
    i = a["indicateurs"]
    attendu_depenses = @hub.expenses.where(invoice_date: Date.current.all_year).sum(:total_incl_vat_cents)
    assert_equal attendu_depenses, i.dig("depenses", "cents")
    assert_equal 50_000, i.dig("recettes", "cents")
    assert_equal 50_000 - attendu_depenses, i.dig("resultat", "cents")
    assert_equal Date.current.year - 1, i["annee_comparee"]
    assert_nil i.dig("recettes", "ecart"), "sans base l'an passé, pas d'écart"

    payer = a.dig("en_suspens", "a_payer")
    assert_equal [ 16_000, 3, 1, 1, 3_000 ], payer.values_at("total_cents", "nombre", "en_traitement", "en_retard", "en_retard_cents")
    premiere = payer["pieces"].first
    assert_equal "Facture ancienne", premiere["libelle"]
    assert_equal 10, premiere["jours_de_retard"]
    # Les dépenses ont leur écran v2 : la pièce s'ouvre dans son tiroir.
    assert_equal "/app/administration/expenses?fiscal_year=#{Date.current.year}&record=#{@hub.expenses.find_by!(name: "Facture ancienne").id}", premiere["url"]
    assert_match %r{\A/app/administration/expenses\?}, a.dig("barre", "groupes", 1, "entrees").find { |e| e["cle"] == "expenses" }["url"]
    assert_equal "Paiements à faire", payer["titre"]
    assert_match "status=ready_for_payment", payer["url"]
    assert_equal 50_000, a.dig("en_suspens", "a_encaisser", "total_cents")

    assert_equal [ "Atelier" ], a.dig("recentes", "recettes", "pieces").map { |p| p["libelle"] }
    assert_equal 3, a.dig("recentes", "depenses", "pieces").size
    badge = a.dig("barre", "groupes", 1, "entrees").find { |e| e["cle"] == "expenses" }["badge"]
    assert_equal 2, badge
  end

  test "« À traiter » et échéances : les lignes de la v1, avec leur lien filtré" do
    depense("Sans justificatif", 40, status: "paid")
    a = lire
    ligne = a.dig("a_traiter", "lignes").find { |l| l["cle"] == "depenses_sans_justificatif" }
    assert_equal [ "Dépenses sans justificatif", "a_faire", 1, 4_000 ], ligne.values_at("libelle", "ton", "nombre", "montant_cents")
    # Les montants sortent en cents entiers, jamais en chaîne décimale.
    a.dig("a_traiter", "lignes").each { |l| assert_kind_of Integer, l["montant_cents"] if l["montant_cents"] }
    assert_match %r{\A/app/administration/expenses\?}, ligne["url"]
    assert_match "justificatif=manquant", ligne["url"]
    tva = a["echeances"].find { |e| e["cle"] == "tva" }
    assert_match(/\ADéclaration TVA T\d \d{4}\z/, tva["titre"])
    assert_equal @asbl.name, tva["detail"]
    assert_match %r{\A/app/administration/vat\?}, tva["url"], "la TVA a son écran v2 (A14)"
    assert_match "quarter=", tva["url"]
  end

  test "aucun lien de l'accueil ne mène à une page v1 : un exercice à clôturer et une recette à encaisser s'ouvrent en React" do
    ancien = @hub.fiscal_years.create!(structure: @asbl, starts_on: Date.new(2019, 1, 1), ends_on: Date.new(2019, 12, 31))
    encaisser = recette("Atelier", 500, status: "confirmed")
    a = lire
    cloture = a.dig("a_traiter", "lignes").find { |l| l["cle"] == "exercices_a_cloturer" }
    assert_match %r{\A/app/administration/fiscal-years\?}, cloture["url"]
    assert_match "record=#{ancien.id}", cloture["url"]
    piece = a.dig("en_suspens", "a_encaisser", "pieces").find { |p| p["id"] == encaisser.id }
    assert_match %r{\A/app/administration/revenues\?}, piece["url"]
    assert_match "record=#{encaisser.id}", piece["url"]
    urls = []
    collecter = ->(n) { n.is_a?(Hash) ? n.each { |k, v| k == "url" && v.is_a?(String) ? urls << v : collecter.(v) } : (n.is_a?(Array) && n.each { |x| collecter.(x) }) }
    collecter.(a)
    assert_not_empty urls
    assert urls.none? { |u| u.start_with?("/administratio") }, urls.grep(%r{\A/administratio}).inspect
  end

  test "une structure choisie restreint chaque chiffre ; celle d'un autre hub ne sélectionne rien" do
    recette("Asbl", 100, status: "confirmed")
    recette("Yggdrasil", 300, status: "confirmed", structure: @yggdrasil)
    a = lire(structure_id: @yggdrasil.id)
    assert_equal({ "id" => @yggdrasil.id, "nom" => @yggdrasil.name }, a.dig("contexte", "structure"))
    assert_equal "/app/administration?structure_id=#{@yggdrasil.id}", a.dig("barre", "accueil", "url")
    assert_equal 30_000, a.dig("indicateurs", "recettes", "cents")
    assert_equal 30_000, a.dig("en_suspens", "a_encaisser", "total_cents")
    assert_match "structure_id=#{@yggdrasil.id}", a.dig("barre", "groupes", 0, "entrees", 0, "url")

    ailleurs = hubs(:catalunya).structures.create!(name: "Ailleurs ASBL")
    a = lire(structure_id: ailleurs.id)
    assert_nil a.dig("contexte", "structure")
    assert_equal 40_000, a.dig("indicateurs", "recettes", "cents")
  end

  test "l'exercice : passé en paramètre, retenu en session comme en v1 ; « tous » ; le trimestre en cours" do
    passe = Date.current.year - 1
    recette("L'an passé", 200, status: "received", date: Date.new(passe, 6, 1))
    a = lire(exercice: passe)
    assert_equal passe, a.dig("contexte", "exercice")
    assert_equal 20_000, a.dig("indicateurs", "recettes", "cents")
    assert_nil a.dig("periode", "trimestre"), "le trimestre en cours n'est pas dans un exercice passé"
    assert_equal Date.new(passe, 12, 31).iso8601, a.dig("indicateurs", "caisse", "au")
    assert_includes a.dig("contexte", "exercices").map { |e| e["annee"] }, passe

    # Sans paramètre, l'exercice retenu revient (et l'écran v1 le lit de même).
    assert_equal passe, lire.dig("contexte", "exercice")
    # L'ancienne vue d'ensemble v1 redirige vers l'accueil React, la structure avec.
    get administratio_overview_path
    assert_redirected_to "/app/administration"
    get administratio_overview_path(structure_id: @yggdrasil.id)
    assert_redirected_to "/app/administration?structure_id=#{@yggdrasil.id}"
    # La barre v1 mène à l'accueil v2, la structure regardée avec.
    get administratio_deadlines_path(structure_id: @yggdrasil.id, ancienne: 1)
    assert_select "[data-testid=administratio-barre] a[href='/app/administration?structure_id=#{@yggdrasil.id}']"

    tous = lire(exercice: "tous")
    assert_nil tous.dig("contexte", "exercice")
    assert_equal "Exercice #{Date.current.year}", tous.dig("periode", "libelle")

    recette("Ce trimestre", 50, status: "received")
    t = lire(exercice: Date.current.year, periode: VatReturn::Quarter.of(Date.current).key)
    assert_equal "trimestre", t.dig("periode", "actif")
    assert_equal VatReturn::Quarter.of(Date.current).label, t.dig("periode", "libelle")
    assert_equal 5_000, t.dig("indicateurs", "recettes", "cents")
  end

  test "un jeton Bearer sans le scope administratio : 403 ; avec, il lit sans toucher la session" do
    sans = ApiToken.create!(user: @user, hub: @hub, name: "t", scopes: [ "projecto" ])
    get URL, headers: { "Authorization" => "Bearer #{sans.raw_token}" }
    assert_response :forbidden
    avec = ApiToken.create!(user: @user, hub: @hub, name: "t", scopes: [ "administratio" ])
    get URL, params: { fiscal_year: 2020 }, headers: { "Authorization" => "Bearer #{avec.raw_token}" }
    assert_response :success
    assert_equal 2020, JSON.parse(response.body).dig("administratif_accueil", "contexte", "exercice")
  end
end
