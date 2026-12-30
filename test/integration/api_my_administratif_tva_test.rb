require "test_helper"

# v2 : la TVA du trimestre d'Administratif (`/api/v1/my/administration/vat`),
# pour l'écran React `/app/administration/vat`. Les chiffres sont ceux de la v1,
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
    get "/api/v1/my/administration/vat", params: { trimestre: "2026-T3", structure_id: @structure.id }.merge(params)
    assert_response :success
    JSON.parse(response.body)["tva"]
  end

  def corriger(piece, champ, valeur, sorte: (piece.is_a?(Expense) ? "expense" : "revenue"), **ctx)
    patch "/api/v1/my/administration/vat/records/#{sorte}/#{piece.id}",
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
    get "/api/v1/my/administration/vat"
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
    assert_match %r{\A/app/administration/vat\?}, tva["url"]
    assert_equal [ "tva_depenses", Administratio::TableColumns::TABLES.dig("tva_depenses", :columns), %w[repere name] ],
                 t["pieces"]["colonnes"].values_at("table", "ordre", "requises")
    assert_equal "Fournisseur", t["pieces"]["colonnes"]["libelles"]["contrepartie"]
    r = lire(onglet: "shop")["pieces"]["colonnes"]
    assert_equal [ "tva_recettes", "Client" ], [ r["table"], r["libelles"]["contrepartie"] ]

    patch "/api/v1/my/administration/columns/tva_depenses", params: { order: %w[name repere], hidden: %w[numero repere] },
                                                            as: :json, headers: { "Origin" => "http://www.example.com" }
    assert_response :success
    c = lire["pieces"]["colonnes"]
    assert_equal "name", c["ordre"].first
    assert_equal %w[numero], c["masquees"], "une colonne requise ne se masque pas"
    assert_equal "/app/administration/expenses?exercice=2026&quarter=2026-T3&structure_id=#{@structure.id}", lire["liens"]["depenses"]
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

  # ── Ce que la page v1 `administratio/tva#show` montrait, lu ici depuis que la page redirige vers l'écran React.
  # Chaque test dit la règle de l'ancien test de lecture qu'il porte.

  # AdministratioTvaFilingTest « l'écran propose le fichier, inscrit le dépôt puis le paiement » (lectures de la page).
  test "dépôt : avant l'inscription l'échéance et le fichier, après le solde figé, le paiement, le retard et l'écart des pièces changées depuis" do
    @structure.update!(address: "Rue du Bocage 12\n5530 Yvoir")
    recette(name: "Formation", amount_excl_vat_euros: "1000")
    connecter(@admin)

    d = lire["depot"]
    assert_nil d["declaration"], "v1 : data-filed=false"
    assert_equal [ "2026-10-25", Date.new(2026, 10, 25) < Date.current ], d.values_at("echeance", "echeance_passee"), "v1 : « 25 octobre 2026 »"
    assert_equal [ true, [], "/api/v1/administratio/vat/intervat?quarter=2026-T3&structure_id=#{@structure.id}" ], d["intervat"].values_at("pret", "manques", "url")

    VatDeclaration.file!(vat, filed_on: Date.new(2026, 10, 20), notes: "Accusé 123", user: @admin)
    declaration = lire["depot"]["declaration"]
    assert_equal [ 21_000, "2026-10-20", "Accusé 123", "2026-10-25", false, true, false, nil, [] ],
                 declaration.values_at("balance_cents", "filed_on", "notes", "due_on", "en_retard", "a_payer", "payee", "paid_on", "ecarts"), "v1 : data-filed=true, sans écart"

    @hub.vat_declarations.sole.update!(paid_on: Date.new(2026, 10, 22))
    recette(name: "Oubliée", amount_excl_vat_euros: "100", date: Date.new(2026, 9, 1))
    declaration = lire["depot"]["declaration"]
    assert_equal [ true, "2026-10-22" ], declaration.values_at("payee", "paid_on"), "v1 : tva-paid « 22 octobre 2026 »"
    ecart = declaration["ecarts"].find { |e| e["code"] == "03" }
    assert_equal [ 100_000, 110_000, I18n.t("administratio.tva.grids.g03") ], ecart.values_at("depose", "calcule", "libelle"), "v1 : tva-drift « 1 000,00 € → 1 100,00 € »"

    @hub.vat_declarations.destroy_all
    VatDeclaration.file!(vat, filed_on: Date.new(2026, 10, 30), user: @admin)
    assert_equal true, lire["depot"]["declaration"]["en_retard"], "déposée après l'échéance"
  end

  # AdministratioTvaFilingTest « un fichier impossible renvoie à l'écran avec ce qui manque » (le texte de la page).
  test "dépôt : un fichier impossible dit ce qui manque, sans offrir le téléchargement" do
    connecter(@admin)
    d = lire["depot"]["intervat"]
    assert_equal false, d["pret"], "sans adresse à code postal"
    assert_match "doit finir par une ligne", d["manques"].sole
    @structure.update!(address: "Rue du Bocage 12\n5530 Yvoir", enterprise_number: "")
    d = lire["depot"]["intervat"]
    assert_equal false, d["pret"]
    assert_match "numéro d'entreprise", d["manques"].sole
    assert_equal "/app/administration/structures", lire["liens"]["structures"]
  end

  # AdministratioTvaFilingTest « l'écran ajoute une régularisation, la montre dans les grilles et la retire ».
  test "régularisation : la ligne (grille, montant, motif), la grille 61 et le solde qui la portent" do
    adj = @hub.vat_adjustments.create!(structure: @structure, year: 2026, quarter: 3, grid: "61", amount_cents: 2_950, reason: "Écart du T2 2026")
    connecter(@admin)
    t = lire
    ligne = t["depot"]["regularisations"]["lignes"].sole
    assert_equal [ adj.id, "61", 2_950, "Écart du T2 2026" ], ligne.values_at("id", "grille", "montant", "motif"), "v1 : tva-regularisation « 29,50 … Écart du T2 2026 »"
    assert_equal 2_950, t["grilles"]["sorties"].find { |g| g["code"] == "61" }["montant"], "v1 : tva-grid-61"
    assert_equal vat.balance, t["synthese"]["solde"]
    adj.destroy!
    assert_nil lire["grilles"]["sorties"].find { |g| g["code"] == "61" }, "la grille 61 n'apparaît que non nulle"
    assert_empty lire["depot"]["regularisations"]["lignes"]
  end

  # AdministratioTvaFilingTest « exercice clôturé : la régularisation n'entre plus et ne sort plus ».
  test "exercice clôturé : la régularisation reste listée, sans geste (ni formulaire ni retrait), pour un admin même" do
    @hub.vat_adjustments.create!(structure: @structure, year: 2026, quarter: 3, grid: "61", amount_cents: 2_950, reason: "Écart du T2 2026")
    @hub.fiscal_years.create!(structure: @structure, starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 12, 31)).update_columns(status: "closed")
    connecter(@admin)
    r = lire["depot"]["regularisations"]
    assert_equal [ "Écart du T2 2026" ], r["lignes"].map { |l| l["motif"] }, "v1 : tva-regularisation visible"
    assert_equal false, r["modifiables"], "v1 : ni tva-regularisation-form ni bouton Retirer"
  end

  # AdministratioClientListingTest « la page du listing mène à l'écran React » (le lien de la page TVA).
  test "les liens de la page : les dépenses et les recettes du trimestre et le listing annuel sont à un lien de React" do
    connecter(@membre)
    l = lire["liens"]
    base = "exercice=2026&quarter=2026-T3&structure_id=#{@structure.id}"
    assert_equal [ "/app/administration/expenses?#{base}", "/app/administration/revenues?#{base}",
                   "/app/administration/vat/listing?annee=2026&structure_id=#{@structure.id}" ], l.values_at("depenses", "recettes", "listing")
  end

  # AdministratioTvaPiecesTest « les trois onglets listent les pièces du trimestre, et ce qui manque à chacune ».
  test "pièces : une recette brouillon ou à 0 % porte son manque, la vente shop a son onglet, les contacts sont proposés" do
    @hub.contacts.create!(kind: "organisation", organisation_name: "Google Ireland")
    depense(name: "Hors trimestre", invoice_date: Date.new(2026, 4, 2))
    recette(name: "Brouillon", status: "draft")
    recette(name: "Zéro", vat_rate: "0", legal_rubric: "autres")
    recette(name: "Caragana", category: "Shop")
    connecter(@membre)

    t = lire(onglet: "recettes")
    assert_equal %w[Brouillon Zéro], t["pieces"]["lignes"].map { |p| p["libelle"] }.sort, "la vente shop n'est pas dans les recettes, la dépense hors trimestre n'est nulle part"
    assert_includes t["pieces"]["lignes"].find { |p| p["libelle"] == "Brouillon" }["manques"].map { |m| m["cle"] }, "draft"
    zero = t["pieces"]["lignes"].find { |p| p["libelle"] == "Zéro" }
    assert_equal [ [ "zero_rate", "a_verifier" ] ], zero["manques"].map { |m| m.values_at("cle", "niveau") }
    assert_equal [ "shop" ], lire(onglet: "shop")["pieces"]["lignes"].map { |p| p["sorte"] }
    assert_includes t["options"]["contacts"], "Google Ireland", "v1 : datalist#tva-contacts"
    assert_equal [ 0, 2, 1 ], t["pieces"]["onglets"].map { |o| o["nombre"] }
    vide = lire(onglet: "shop", a_corriger: "1")["pieces"]
    assert_equal [ [], I18n.t("administratio.tva.pieces.vide_a_corriger") ], vide.values_at("lignes", "vide")
  end

  # AdministratioTvaPiecesTest « autoliquidation, zone, nature et taux se corrigent, la rangée et les grilles reviennent recalculées ».
  test "corriger la zone, la nature et le taux : les grilles d'autoliquidation reviennent recalculées dans la réponse" do
    ex = depense(name: "Anthropic", billing_zone: "extra_eu", vat_rate: "0", supplier: "Anthropic")
    connecter(@membre)
    corriger(ex, "eu_vat_rate", "21")
    grilles = ->(corps) { corps["tva"]["grilles"]["entrees"].to_h { |g| [ g["code"], g["montant"] ] } }
    corps = JSON.parse(response.body)
    assert_equal [ 10_000, 2_100 ], grilles.(corps).values_at("87", "56"), "v1 : tva-grid-87 « 100,00 », tva-grid-56 « 21,00 »"
    corriger(ex, "billing_zone", "intra_eu")
    corriger(ex, "supply_nature", "goods")
    assert_equal %w[intra_eu goods], [ ex.reload.billing_zone, ex.supply_nature ]
    corps = JSON.parse(response.body)
    assert_equal 10_000, grilles.(corps)["86"], "v1 : tva-grid-86 « 100,00 »"
    assert_equal "goods", corps["piece"]["nature"]

    be = depense(name: "Imprimerie")
    corriger(be, "vat_rate", "6")
    assert_equal 600, be.reload.vat_cents
    corriger(be, "expense_type", "merchandise")
    corriger(be, "invoice_date", "2026-09-30")
    assert_equal [ "merchandise", Date.new(2026, 9, 30) ], [ be.reload.expense_type, be.invoice_date ]
    assert be.journal_events.any? { |e| e.action == "updated" }
  end

  # AdministratioTvaPiecesTest « recette : rubrique, taux, pôle, date, statut » et « contrepartie », « n° TVA ».
  test "corriger une recette (rubrique, taux, pôle, date, statut), la contrepartie et le n° de TVA, comme la v1" do
    rev = recette(vat_rate: "0", legal_rubric: "autres")
    connecter(@membre)
    { "legal_rubric" => "subsides", "vat_rate" => "exempt", "pole_id" => @academy.id, "date" => "2026-07-01", "status" => "confirmed" }.each do |champ, valeur|
      corriger(rev, champ, valeur)
      assert_response :success, champ
    end
    assert_equal [ "subsides", "exempt", @academy.id, Date.new(2026, 7, 1), "confirmed" ], rev.reload.attributes.values_at("legal_rubric", "vat_rate", "pole_id", "date", "status")

    google = @hub.contacts.create!(kind: "organisation", organisation_name: "Google Ireland")
    ex = depense
    corriger(ex, "contrepartie", "  google ireland ")
    assert_equal [ google, "Google Ireland" ], [ ex.reload.supplier_contact, ex.supplier ]
    corriger(ex, "contrepartie", "Boulangerie du coin")
    assert_equal [ nil, "Boulangerie du coin" ], [ ex.reload.supplier_contact, ex.supplier ]
    rev2 = recette
    assert_difference -> { @hub.contacts.count }, 1 do
      corriger(rev2, "contrepartie", "Commune d'Yvoir")
    end
    assert_equal "Commune d'Yvoir", rev2.reload.contact.organisation_name
    corriger(rev2, "contrepartie", "")
    assert_nil rev2.reload.contact

    infomaniak = depense(supplier: "Infomaniak", billing_zone: "intra_eu", eu_vat_rate: "21")
    corriger(infomaniak, "vat_number", "che-103.167.648")
    assert_response :success
    contact = infomaniak.reload.supplier_contact
    assert_equal [ "Infomaniak", "CHE103167648" ], [ contact.organisation_name, contact.vat_number ]
    corriger(infomaniak, "vat_number", "12")
    assert_response :unprocessable_content
    assert_equal "CHE103167648", contact.reload.vat_number
    sans_contrepartie = recette(vat_rate: "intracom")
    corriger(sans_contrepartie, "vat_number", "FR12345678901")
    assert_response :unprocessable_content
    assert_match "contrepartie", JSON.parse(response.body).dig("error", "message")
  end

  # Le tableau de bord de l'ancien banc système (« le dashboard TVA rend KPIs, contrôles, grilles et ventilation »,
  # « le dashboard TVA d'une structure en franchise masque les grilles », « TVA non déductible » sur la page TVA).
  test "tableau de bord : mêmes montants que l'ancien banc, le verdict, le compte à payer, la ventilation non déductible" do
    q = VatReturn::Quarter.new(2026, 3)
    jour = q.range.begin + 15
    recette(name: "Formation jardin-forêt", amount_excl_vat_euros: "1000", vat_rate: "21", date: jour)
    recette(name: "Cursus exempté", amount_excl_vat_euros: "500", vat_rate: "exempt", status: "confirmed", date: jour)
    depense(name: "Terreau bio", supplier: "Delbard", amount_excl_vat_euros: "300", vat_rate: "21", expense_type: "merchandise", invoice_date: jour)
    depense(name: "Godets NL", supplier: "PotsEU", amount_excl_vat_euros: "100", vat_rate: "intracom", expense_type: "merchandise", billing_zone: "intra_eu", invoice_date: jour)
    connecter(@admin)
    t = lire
    g = (t["grilles"]["sorties"] + t["grilles"]["entrees"]).to_h { |x| [ x["code"], x["montant"] ] }
    assert_equal [ 100_000, 50_000, 21_000 ], g.values_at("03", "00", "54")
    assert_equal [ 40_000, 0, 0 ], g.values_at("81", "86", "55"), "terreau + godets intracom en 81 ; rien d'autoliquidé sans taux"
    # Un ticket de caisse en TVA non déductible : sa ligne de ventilation porte tout le coût, la grille 59 ne bouge pas.
    depense(name: "Ticket de caisse", amount_excl_vat_euros: "24,20", vat_rate: "non_deductible", invoice_date: jour)
    apres = lire
    assert_equal [ 2_420, 0 ], apres["ventilation"]["lignes"].find { |l| l["taux"] == "non_deductible" }.values_at("depenses_ht", "depenses_tva")
    assert_equal g["59"], apres["grilles"]["entrees"].find { |x| x["code"] == "59" }["montant"], "rien du ticket non déductible en grille 59"
    assert_equal false, t["completude"]["prete"], "justificatifs manquants et pièce étrangère sans taux"
    assert_equal [ true, false ], [ t["completude"]["controles"].any?, t["depot"].nil? ]
    assert_match(/TVA à (payer|récupérer)/, t["synthese"]["verdict"]["texte"])
    if t["synthese"]["sens"] == "a_payer"
      assert_equal I18n.t("administratio.tva.callout_pay_account"), t["synthese"]["verdict"]["compte"]
    else
      assert_nil t["synthese"]["verdict"]["compte"]
    end
    t = lire(trimestre: "2026-T2")
    assert_equal "2026-T2", t["filtres"]["trimestre"]["cle"], "changer de trimestre relit la page de ce trimestre"
  end

  test "les routes sont publiées dans l'OpenAPI" do
    connecter(@admin)
    get "/api/v1/openapi.json"
    paths = JSON.parse(response.body)["paths"]
    assert paths.dig("/my/administration/vat", "get")
    assert paths.dig("/my/administration/vat/records/{sorte}/{id}", "patch")
  end
end
