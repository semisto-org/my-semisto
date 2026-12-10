require "test_helper"

# v2 : la TVA du trimestre d'Administratif (`/api/v1/my/administratif/tva`),
# pour l'écran React `/app/administratif/tva`. Les chiffres sont ceux de la v1,
# au cent (`VatReturn`) ; la garde est celle de la v1 (lentille administratio
# dans le hub) ; les filtres structure, exercice et trimestre passent par l'URL ;
# une pièce d'un exercice clôturé ne se corrige pas.
class ApiMyAdministratifTvaTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)
    @membre = users(:two)
    @structure = structures(:semisto_asbl)
    [ @admin, @membre ].each { |u| InterfaceGrant.create!(user: u, interface: "administratio", hub: @hub) }
    @academy = @hub.poles.create!(label: "Academy", canonical_key: "academy", position: 0, enabled: true)
  end

  def connecter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def lire(params = {})
    get "/api/v1/my/administratif/tva", params: { trimestre: "2026-T3", structure_id: @structure.id }.merge(params)
    assert_response :success
    JSON.parse(response.body)["tva"]
  end

  def corriger(piece, champ, valeur, sorte: (piece.is_a?(Expense) ? "depense" : "recette"), **ctx)
    patch "/api/v1/my/administratif/tva/pieces/#{sorte}/#{piece.id}",
          params: { champ: champ, valeur: valeur, trimestre: "2026-T3", structure_id: @structure.id, **ctx },
          as: :json, headers: { "Origin" => "http://www.example.com" }
  end

  def depense(**attrs)
    @hub.expenses.create!({ name: "Hébergement", amount_excl_vat_euros: "100", vat_rate: "21", status: "paid",
                            payment_type: "bank_transfer", invoice_date: Date.new(2026, 8, 3), structure: @structure }.merge(attrs))
  end

  def recette(**attrs)
    @hub.revenues.create!({ name: "Formation", amount_excl_vat_euros: "200", vat_rate: "21", status: "received",
                            payment_method: "bank_transfer", date: Date.new(2026, 8, 10), structure: @structure }.merge(attrs))
  end

  def vat = VatReturn.new(@hub, VatReturn::Quarter.new(2026, 3), structure: @structure)

  test "sans la lentille administratio, rien" do
    InterfaceGrant.where(user: @membre).destroy_all
    connecter(@membre)
    get "/api/v1/my/administratif/tva"
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
  end

  test "la synthèse, les grilles et la ventilation sont celles de la v1, au cent, non déductible compris" do
    depense(name: "Matériel", amount_excl_vat_euros: "123,45", vat_rate: "21")
    depense(name: "Ticket de caisse", amount_excl_vat_euros: "17,99", vat_rate: "non_deductible")
    depense(name: "Google", billing_zone: "intra_eu", supply_nature: "services", eu_vat_rate: "21", vat_rate: "0", amount_excl_vat_euros: "10")
    recette(amount_excl_vat_euros: "200,01", vat_rate: "6")
    recette(name: "Cotisation", vat_rate: "0", legal_rubric: "cotisations", amount_excl_vat_euros: "50")
    connecter(@admin)
    t = lire
    v = vat

    s = t["synthese"]
    assert_equal [ v.revenues_ht_total, v.revenues_ttc_total, v.expenses_ht_total, v.expenses_ttc_total, v.balance ],
                 s.values_at("recettes_ht", "recettes_ttc", "depenses_ht", "depenses_ttc", "solde")
    assert_equal v.revenues_ht_total - v.expenses_ht_total, s["resultat_ht"]
    assert_equal (v.balance.positive? ? "a_payer" : "a_recuperer"), s["sens"]

    grilles = (t["grilles"]["sorties"] + t["grilles"]["entrees"] + t["grilles"]["soldes"]).to_h { |g| [ g["code"], g["montant"] ] }
    grilles.each { |code, montant| assert_equal v.public_send(:"grid_#{code}"), montant, "grille #{code}" }
    assert_equal %w[00 01 02 03 44 54], t["grilles"]["sorties"].map { |g| g["code"] }, "61, 64 et 49 n'y sont que non nulles"
    assert_equal %w[81 82 86 88 87 55 56 59], t["grilles"]["entrees"].map { |g| g["code"] }
    assert_equal 20_001, grilles["01"] # la base HT à 6 %
    assert_equal 1200, grilles["54"] # 6 % de 200,01, arrondi au cent
    assert_equal v.out_of_scope_total, t["grilles"]["hors_champ"]["montant"]
    assert_equal 5000, t["grilles"]["hors_champ"]["montant"]

    lignes = t["ventilation"]["lignes"].index_by { |l| l["taux"] }
    nd = lignes.fetch("non_deductible")
    assert_equal [ "TVA non déductible", 1799, 0 ], nd.values_at("libelle", "depenses_ht", "depenses_tva")
    assert_equal v.rate_breakdown.map { |r| r[:rate] }, t["ventilation"]["lignes"].map { |l| l["taux"] }
    assert_equal [ v.expenses_ht_total, v.expenses.sum(&:vat_cents), v.revenues_ht_total, v.grid_54 ],
                 t["ventilation"]["total"].values_at("depenses_ht", "depenses_tva", "recettes_ht", "recettes_tva")
    assert_not_includes response.body, "—", "jamais de tiret cadratin"
  end

  test "complétude et pièces du trimestre : onglets, manques, filtre « À corriger », champs de la cellule" do
    etrangere = depense(name: "Google Workspace", billing_zone: "intra_eu", supplier: "Google Ireland")
    ok = depense(name: "Complète")
    ok.documents.attach(io: StringIO.new("%PDF-1.4"), filename: "f.pdf", content_type: "application/pdf")
    depense(name: "Hors trimestre", invoice_date: Date.new(2026, 4, 2))
    recette(name: "Brouillon", status: "draft")
    recette(name: "Caragana", category: "Shop")
    connecter(@membre)

    t = lire
    assert_equal false, t["completude"]["prete"]
    assert_equal vat.completeness_checks.map { |c| c[:key].to_s }, t["completude"]["controles"].map { |c| c["cle"] }
    assert_equal [ 2, 1, 1 ], t["pieces"]["onglets"].map { |o| o["nombre"] }
    assert_equal [ 1, 1, 0 ], t["pieces"]["onglets"].map { |o| o["a_corriger"] }

    g = t["pieces"]["lignes"].find { |p| p["id"] == etrangere.id }
    assert_equal %w[missing_document reverse_charge supplier_vat_number], g["manques"].map { |m| m["cle"] }
    assert_equal [ "bloque", "bloque", "a_verifier" ], g["manques"].map { |m| m["niveau"] }
    assert_equal %w[eu_vat_rate], g["manques"].find { |m| m["cle"] == "reverse_charge" }["champs"]
    assert_equal Administratio::TvaPiecesEcriture::CHAMPS["expense"], g["champs"]
    assert_equal [ "depense", "Google Ireland", false ], g.values_at("sorte", "contrepartie", "verrouillee")
    belge = t["pieces"]["lignes"].find { |p| p["id"] == ok.id }
    assert_not_includes belge["champs"], "supply_nature", "la nature ne compte que pour une pièce étrangère"
    doc = ok.documents.attachments.first
    assert_equal [ { "id" => doc.id, "nom" => "f.pdf",
                     "url" => Rails.application.routes.url_helpers.rails_blob_path(doc, disposition: "inline", only_path: true) } ], belge["documents"]
    assert_equal [ [], true, nil ], g.values_at("documents", "justificatif_requis", "origine_interne")

    t = lire(a_corriger: "1")
    assert_equal [ etrangere.id ], t["pieces"]["lignes"].map { |p| p["id"] }
    t = lire(onglet: "shop")
    assert_equal [ "shop", "Caragana" ], t["pieces"]["lignes"].first.values_at("sorte", "libelle")
    assert_equal false, t["gestes"]["deposer"], "un membre corrige, seul un admin inscrit le dépôt"
  end

  test "la cellule Pièce : une recette interne porte son origine (badge « Interne »), sans justificatif requis" do
    recette(name: "Inscription", origine_interne: "inscription")
    connecter(@membre)
    p = lire(onglet: "recettes")["pieces"]["lignes"].first
    assert_equal [ [], false, "inscription" ], p.values_at("documents", "justificatif_requis", "origine_interne")
    assert_equal I18n.t("administratio.liste.justificatif.interne_titre.inscription"), p["origine_interne_libelle"]
  end

  test "autoliquidation : vide se dit « à vérifier » hors Belgique, « aucune » pour une pièce belge, comme la cellule v1" do
    connecter(@membre)
    o = lire["options"]
    assert_equal [ "", I18n.t("administratio.tva.pieces.autoliquidation_vide") ], o["autoliquidation"].first.values_at("valeur", "libelle")
    assert_equal [ "", "Aucune" ], o["autoliquidation_belgique"].first.values_at("valeur", "libelle")
    assert_equal o["autoliquidation"].drop(1), o["autoliquidation_belgique"].drop(1)
  end

  test "dépôt : les régularisations 61 et 62 du trimestre, avec leurs ids ; modifiables par un admin seulement" do
    a = @hub.vat_adjustments.create!(structure: @structure, year: 2026, quarter: 3, grid: "61", amount_cents: 2950, reason: "Écart du T2")
    b = @hub.vat_adjustments.create!(structure: @structure, year: 2026, quarter: 3, grid: "62", amount_cents: 1000, reason: "Trop déclaré")
    @hub.vat_adjustments.create!(structure: @structure, year: 2026, quarter: 2, grid: "61", amount_cents: 500, reason: "Autre trimestre")
    connecter(@admin)
    r = lire["depot"]["regularisations"]
    assert_equal [ [ a.id, "61", 2950, "Écart du T2" ], [ b.id, "62", 1000, "Trop déclaré" ] ],
                 r["lignes"].map { |l| l.values_at("id", "grille", "montant", "motif") }
    assert_equal %w[61 62], r["grilles"].map { |g| g["code"] }
    assert_equal true, r["modifiables"]
    assert_equal vat.grid_61, 2950
    connecter(@membre)
    assert_equal false, lire["depot"]["regularisations"]["modifiables"]
  end

  test "l'écran v2 : la coquille d'Administratif, les colonnes du tableau des pièces (par personne), et la barre mène ici" do
    connecter(@membre)
    t = lire
    assert_equal @structure.id, t.dig("contexte", "structure", "id")
    assert_equal 2026, t.dig("contexte", "exercice")
    tva = t["barre"]["groupes"].flat_map { |g| g["entrees"] }.find { |e| e["cle"] == "tva" }
    assert_match %r{\A/app/administratif/tva\?}, tva["url"]
    assert_equal [ "tva_depenses", Administratio::TableColumns::TABLES.dig("tva_depenses", :columns), %w[repere name] ],
                 t["pieces"]["colonnes"].values_at("table", "ordre", "requises")
    assert_equal "Fournisseur", t["pieces"]["colonnes"]["libelles"]["contrepartie"]
    r = lire(onglet: "shop")["pieces"]["colonnes"]
    assert_equal [ "tva_recettes", "Client" ], [ r["table"], r["libelles"]["contrepartie"] ]

    patch "/api/v1/my/administratif/colonnes/tva_depenses", params: { order: %w[name repere], hidden: %w[numero repere] },
                                                            as: :json, headers: { "Origin" => "http://www.example.com" }
    assert_response :success
    c = lire["pieces"]["colonnes"]
    assert_equal "name", c["ordre"].first
    assert_equal %w[numero], c["masquees"], "une colonne requise ne se masque pas"
    assert_equal "/app/administratif/depenses?exercice=2026&quarter=2026-T3&structure_id=#{@structure.id}", lire["liens"]["depenses"]
  end

  test "Intervat : un crédit offre le fichier qui demande la restitution ; après le dépôt, le retéléchargement reprend la restitution demandée" do
    depense(amount_excl_vat_euros: "100", vat_rate: "21") # TVA déductible : solde en faveur du hub
    connecter(@admin)
    base = "/api/v1/administratio/vat/intervat?quarter=2026-T3&structure_id=#{@structure.id}"
    avec = "/api/v1/administratio/vat/intervat?quarter=2026-T3&restitution=1&structure_id=#{@structure.id}"
    l = lire["liens"]
    assert_equal [ base, avec ], l.values_at("intervat", "intervat_restitution")

    VatDeclaration.file!(vat, filed_on: Date.new(2026, 10, 20), restitution: true, user: @admin)
    assert_equal [ avec, nil ], lire["liens"].values_at("intervat", "intervat_restitution")

    VatDeclaration.where(hub: @hub).destroy_all
    recette(amount_excl_vat_euros: "1000", vat_rate: "21") # solde à payer : pas de restitution
    assert_equal [ base, nil ], lire["liens"].values_at("intervat", "intervat_restitution")
    VatDeclaration.file!(vat, filed_on: Date.new(2026, 10, 20), user: @admin)
    assert_equal base, lire["liens"]["intervat"], "un dépôt sans restitution retélécharge sans elle"
  end

  test "filtres : la structure d'un autre hub ne sélectionne rien, l'exercice borne les trimestres, un trimestre emmène son exercice" do
    depense(invoice_date: Date.new(2025, 2, 1))
    connecter(@admin)
    t = lire(structure_id: structures(:catalunya_default).id)
    assert_equal Structure.default_for(@hub).id, t["filtres"]["structure_id"]

    t = lire(exercice: 2025, trimestre: nil)
    assert_equal 2025, t["filtres"]["exercice"]
    assert t["filtres"]["trimestres"].all? { |q| q["cle"].start_with?("2025-") }
    assert_equal "2025-T4", t["filtres"]["trimestre"]["cle"]
    assert_equal "2026-01-25", t["filtres"]["trimestre"]["echeance"]

    t = lire(exercice: 2025, trimestre: "2026-T3")
    assert_equal [ 2026, "2026-T3" ], [ t["filtres"]["exercice"], t["filtres"]["trimestre"]["cle"] ]
    t = lire(exercice: "tous")
    assert_nil t["filtres"]["exercice"]
    assert_includes t["filtres"]["trimestres"].map { |q| q["cle"] }, "2025-T1"
    assert_includes t["filtres"]["exercices"].map { |e| e["annee"] }, 2025
    assert_equal true, t["gestes"]["deposer"]
  end

  test "une structure en franchise : pas de grilles ni de dépôt, la ventilation reste" do
    depense(structure: structures(:yggdrasil))
    connecter(@admin)
    t = lire(structure_id: structures(:yggdrasil).id)
    assert_nil t["grilles"]
    assert_nil t["depot"]
    assert_match "franchise", t["franchise"]["titre"]
    assert_equal 1, t["ventilation"]["lignes"].size
  end

  test "corriger une pièce : la liste blanche v1, la page recalculée dans la réponse" do
    ex = depense(name: "Technologue", vat_rate: "0", supplier: "Technologue SARL")
    connecter(@membre)
    corriger(ex, "eu_vat_rate", "21")
    assert_response :success
    body = JSON.parse(response.body)
    assert_equal 2100, ex.reload.eu_vat_cents
    assert_equal [ "21", "Enregistré." ], [ body["piece"]["autoliquidation"], body["message"] ]
    grilles = (body["tva"]["grilles"]["entrees"]).to_h { |g| [ g["code"], g["montant"] ] }
    assert_equal [ 10_000, 2100 ], grilles.values_at("87", "56")

    corriger(ex, "contrepartie", "Technologue SA")
    assert_equal "Technologue SA", ex.reload.supplier
    corriger(ex, "vat_number", "BE123")
    assert_response :unprocessable_content
    assert_equal [ "invalid", "vat_number" ], JSON.parse(response.body)["error"].values_at("code", "champ")

    corriger(ex, "amount_excl_vat", "1")
    assert_response :unprocessable_content
    assert_equal "champ_refuse", JSON.parse(response.body).dig("error", "code")
    assert_equal 10_000, ex.reload.amount_excl_vat_cents

    rev = recette
    corriger(rev, "pole_id", @academy.id)
    assert_response :success
    assert_equal @academy.id, rev.reload.pole_id
  end

  test "exercice clôturé : la page le dit, ses pièces sont figées et la correction est refusée" do
    ex = depense
    year = @hub.fiscal_years.create!(structure: @structure, starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 12, 31))
    year.update_columns(status: "closed")
    connecter(@admin)
    t = lire
    assert_equal "2026", t["verrou"]["exercice"]
    assert_match "clôturé", t["verrou"]["message"]
    ligne = t["pieces"]["lignes"].first
    assert_equal [ true, %w[vat_number pole_ids status] ], ligne.values_at("verrouillee", "champs"), "le verrou laisse libres le statut, les pôles et le n° TVA du contact"
    assert_equal true, t["filtres"]["exercices"].find { |e| e["annee"] == 2026 }["cloture"]
    assert_equal false, t["depot"]["regularisations"]["modifiables"], "un admin ne régularise pas un trimestre d'un exercice clôturé"

    corriger(ex, "vat_rate", "6")
    assert_response :unprocessable_content
    erreur = JSON.parse(response.body)["error"]
    assert_equal [ "fiscal_year_closed", "vat_rate" ], erreur.values_at("code", "champ")
    assert_match "clôturé", erreur["message"]
    assert_equal "21", ex.reload.vat_rate
    corriger(ex, "status", "processing")
    assert_response :success
    assert_equal "processing", ex.reload.status
  end

  test "rien d'un autre hub : une pièce d'ailleurs est introuvable" do
    autre = hubs(:catalunya).expenses.create!(name: "Ailleurs", amount_excl_vat_euros: "10", vat_rate: "21", status: "paid",
                                              payment_type: "bank_transfer", invoice_date: Date.new(2026, 8, 3),
                                              structure: structures(:catalunya_default))
    connecter(@admin)
    corriger(autre, "status", "processing")
    assert_response :not_found
    assert_equal "paid", autre.reload.status
  end

  test "les routes sont publiées dans l'OpenAPI" do
    connecter(@admin)
    get "/api/v1/openapi.json"
    paths = JSON.parse(response.body)["paths"]
    assert paths.dig("/my/administratif/tva", "get")
    assert paths.dig("/my/administratif/tva/pieces/{sorte}/{id}", "patch")
  end
end
