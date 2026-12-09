require "test_helper"

# v2 : les règles des listes et des fiches de Dépenses et de Recettes que les pages
# v1 prouvaient en lisant leur HTML (et qui redirigent maintenant vers React), prouvées
# ici sur l'API qui nourrit l'écran : rapprochements, taux multiples, pôles, onglets,
# exercice, recherche, montants, ventilation, fiche. Les gestes d'écriture et les
# cellules sont prouvés par `api_my_administratif_*_test.rb`.
class ApiMyAdministratifPiecesReglesTest < ActionDispatch::IntegrationTest
  DEPENSES = "/api/v1/my/administratif/depenses".freeze
  RECETTES = "/api/v1/my/administratif/recettes".freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @compte = CashAccount.create!(hub: @hub, name: "Compte courant", kind: "bank")
    @expense = @hub.expenses.create!(name: "Terreau bio 40L", supplier: "Delbard", amount_excl_vat_euros: "100", vat_rate: "21",
                                     category: "Matériel", status: "processing", payment_type: "bank_transfer",
                                     invoice_date: [ Date.current - 3, Date.current.beginning_of_year ].max, expense_type: "merchandise")
  end

  def depenses(params = {}) = lire(DEPENSES, "administratif_depenses", params)
  def recettes(params = {}) = lire(RECETTES, "administratif_recettes", params)

  def lire(url, cle, params)
    get url, params: params
    assert_response :success
    JSON.parse(response.body)[cle]
  end

  def noms(liste) = liste["lignes"].map { _1["name"] }

  def rapprocher(piece, cents, memo, compte: @compte)
    tx = compte.transactions.create!(amount_cents: cents, date: Date.current, source: "manual", memo: memo, currency: "EUR")
    tx.reconcile_with!(piece)
    tx
  end

  def recette(nom, euros: 10, status: "confirmed", pole: nil, **attrs)
    @hub.revenues.create!(name: nom, amount_excl_vat_euros: euros.to_s, vat_rate: "0", status: status, payment_method: "bank_transfer",
                          date: Date.current, pole: pole, **attrs)
  end

  def depense(nom, euros: 10, status: "processing", date: Date.current, **attrs)
    @hub.expenses.create!(name: nom, amount_excl_vat_euros: euros.to_s, vat_rate: "0", status: status, payment_type: "bank_transfer",
                          invoice_date: date, **attrs)
  end

  # ── Rapprochements ─────────────────────────────────────────────────────────
  test "une pièce non rapprochée n'a ni mouvement ni compte ; un mouvement donne un compte, deux donnent le nombre" do
    ligne = depenses["lignes"].find { _1["id"] == @expense.id }
    assert_equal [ 0, [] ], [ ligne["rapprochements"], ligne["comptes"] ]

    rapprocher(@expense, -5_000, "ACOMPTE 1")
    ligne = depenses["lignes"].find { _1["id"] == @expense.id }
    assert_equal 1, ligne["rapprochements"]
    assert_equal [ "Compte courant" ], ligne["comptes"].map { _1["nom"] }

    rapprocher(@expense, -7_100, "SOLDE")
    assert_equal 2, depenses["lignes"].find { _1["id"] == @expense.id }["rapprochements"]
  end

  test "le logo du compte rapproché est celui de la banque ou de Stripe, pour les dépenses comme pour les recettes" do
    triodos = CashAccount.create!(hub: @hub, name: "Triodos", kind: "bank")
    stripe = CashAccount.create!(hub: @hub, name: "Stripe", kind: "bank")
    rapprocher(@expense, -12_100, "DELBARD", compte: triodos)
    assert_equal [ "triodos" ], depenses["lignes"].find { _1["id"] == @expense.id }["comptes"].map { _1["logo"] }

    par_stripe = recette("Inscription Stripe", euros: 50, status: "received")
    par_banque = recette("Virement commune", euros: 300, status: "received")
    sans = recette("Pas encore payée", euros: 80)
    rapprocher(par_stripe, 5_000, "ch_1", compte: stripe)
    rapprocher(par_banque, 30_000, "VIR", compte: triodos)
    liste = recettes
    par_nom = liste["lignes"].index_by { _1["name"] }
    assert_equal [ "stripe" ], par_nom["Inscription Stripe"]["comptes"].map { _1["logo"] }
    assert_equal [ "triodos" ], par_nom["Virement commune"]["comptes"].map { _1["logo"] }
    assert_equal [ 0, [] ], [ par_nom[sans.name]["rapprochements"], par_nom[sans.name]["comptes"] ]
  end

  # ── Colonnes de la liste ───────────────────────────────────────────────────
  test "la colonne TVA : un taux, ou les taux distincts croissants d'une pièce multi-taux" do
    @hub.expenses.create!(name: "Facture mixte", amount_excl_vat_euros: "0", vat_rate: "21", status: "processing", payment_type: "bank_transfer",
                          invoice_date: Date.current, expense_type: "services_and_goods",
                          lines_attributes: [ { label: "Services", amount_euros: "100", vat_rate: "21" },
                                              { label: "Biens", amount_euros: "50", vat_rate: "6" },
                                              { label: "Transport", amount_euros: "10", vat_rate: "12" } ])
    par_nom = depenses["lignes"].index_by { _1["name"] }
    assert_equal [ "21 %", false ], [ par_nom["Terreau bio 40L"]["vat_rate"], par_nom["Terreau bio 40L"]["multi_taux"] ]
    assert_equal [ "6 + 12 + 21 %", true ], [ par_nom["Facture mixte"]["vat_rate"], par_nom["Facture mixte"]["multi_taux"] ]
  end

  test "la ventilation par projet : la case est pleine pour une pièce ventilée, vide sinon, et les projets sont nommés" do
    projet = Project.create!(hub: @hub, name: "Jardin Dupont", kind: "design", creator: @user)
    @expense.allocations.create!(project: projet, amount_cents: 10_000)
    ventilee = recette("Facture design", euros: 100)
    ventilee.allocations.create!(project: projet, amount_cents: 10_000)
    recette("Don")
    d = depenses["lignes"].first
    assert_equal [ true, [ "Jardin Dupont" ] ], [ d["allocation"], d["project"] ]
    par_nom = recettes["lignes"].index_by { _1["name"] }
    assert_equal [ true, [ "Jardin Dupont" ] ], [ par_nom["Facture design"]["allocation"], par_nom["Facture design"]["project"] ]
    assert_equal false, par_nom["Don"]["allocation"]
  end

  test "les colonnes par défaut des recettes : date, pièce, ventilation, pôle, HTVA, catégorie, libellé, client" do
    assert_equal %w[date number allocation pole amount_excl_vat category name client], recettes.dig("colonnes", "ordre").first(8)
  end

  test "le liseré : une recette porte son pôle (nom, couleur), une dépense tous ses pôles dans l'ordre des pôles" do
    academy = @hub.poles.create!(label: "Academy", canonical_key: "academy", position: 0, enabled: true)
    nursery = @hub.poles.create!(label: "Pépinière-école", canonical_key: "nursery", position: 1, enabled: true)
    recette("Formation", pole: academy)
    recette("Don")
    @expense.update!(pole_ids: [ nursery.id, academy.id ])
    par_nom = recettes["lignes"].index_by { _1["name"] }
    assert_equal [ "Academy", "#b01a19" ], [ par_nom["Formation"].dig("pole", "nom"), par_nom["Formation"].dig("pole", "couleur") ]
    assert_nil par_nom["Don"]["pole"]
    assert_equal [ [ "Academy", "#b01a19" ], [ "Pépinière-école", "#ef9b0d" ] ],
                 depenses["lignes"].first["poles"].map { [ _1["nom"], _1["couleur"] ] }
  end

  # ── Filtres et onglets ─────────────────────────────────────────────────────
  test "le filtre pôle des dépenses porte sur TOUS leurs pôles et recalcule les totaux ; il se combine avec la recherche et le statut" do
    academy = @hub.poles.create!(label: "Academy", canonical_key: "academy", position: 0, enabled: true)
    nursery = @hub.poles.create!(label: "Pépinière-école", canonical_key: "nursery", position: 1, enabled: true)
    @expense.update!(pole_ids: [ academy.id, nursery.id ])
    seule = depense("Facture pépinière seule", euros: 40, pole_ids: [ nursery.id ])
    payee = depense("Autre pièce Academy", euros: 40, status: "paid", pole_ids: [ academy.id ])

    l = depenses(pole_id: academy.id)
    assert_equal [ @expense.name, payee.name ].sort, noms(l).sort
    assert_not_includes noms(l), seule.name
    assert_equal 12_100 + 4_000, l.dig("totaux", "total_incl_vat")
    assert_equal [ @expense.name, seule.name ].sort, noms(depenses(pole_id: nursery.id)).sort
    assert_equal [ @expense.name ], noms(depenses(pole_id: academy.id, q: "Terreau", status: "processing"))
  end

  test "les onglets comptent dans la recherche en cours, et un onglet vide le dit sans effacer les filtres" do
    depense("Terreau A", status: "ready_for_payment")
    depense("Terreau B", status: "paid")
    depense("Outils", status: "ready_for_payment")
    l = depenses(q: "Terreau")
    assert_equal [ 3, 1, 1, 0, 1 ], l["onglets"].map { _1["nombre"] }, "Terreau A, Terreau B et le terreau bio du setup"
    vide = depenses(q: "Terreau", status: "planned")
    assert_empty vide["lignes"]
    assert vide.dig("filtres", "actifs")
    assert_not vide["aucune"], "le hub a des dépenses : c'est le filtre qui vide la liste"
  end

  test "les onglets des recettes : « À encaisser » vient en premier et compte dans les filtres" do
    academy = @hub.poles.create!(label: "Academy", canonical_key: "academy", position: 0, enabled: true)
    nursery = @hub.poles.create!(label: "Pépinière-école", canonical_key: "nursery", position: 1, enabled: true)
    recette("Formation A", status: "confirmed", pole: academy)
    recette("Formation B", status: "received", pole: academy)
    recette("Plants", status: "confirmed", pole: nursery)
    l = recettes(pole_id: academy.id)
    assert_equal [ nil, "confirmed" ], l["onglets"].first(2).map { _1["cle"] }
    assert_equal [ 2, 1 ], l["onglets"].first(2).map { _1["nombre"] }
    assert_empty recettes(status: "draft")["lignes"]
  end

  test "le filtre montant : bornes TTC comprises, virgule décimale, bornes inversées remises dans l'ordre, borne illisible sans effet" do
    recette("Petite", euros: 50)
    recette("Moyenne", euros: 100)
    recette("Grande", euros: 500.5)
    assert_equal %w[Grande Moyenne], noms(recettes(montant_min: "100", montant_max: "500,50")).sort
    l = recettes(montant_min: "500,50", montant_max: "100")
    assert_equal %w[Grande Moyenne], noms(l).sort
    assert_equal [ 10_000, 50_050 ], [ l.dig("filtres", "montant_min"), l.dig("filtres", "montant_max") ]
    assert_equal [ "Grande" ], noms(recettes(montant_min: "200"))
    illisible = recettes(montant_min: "abc")
    assert_equal 3, illisible["total"]
    assert_nil illisible.dig("filtres", "montant_min")
    assert_not illisible.dig("filtres", "actifs"), "une borne illisible n'est pas un filtre"
  end

  test "« Sans justificatif » ne garde que les pièces sans document, et compte dans les autres filtres seulement" do
    avec = depense("Avec pièce")
    avec.documents.attach(io: StringIO.new("%PDF-1.4"), filename: "f.pdf", content_type: "application/pdf")
    depense("Sans pièce")
    l = depenses(justificatif: "manquant")
    assert_includes noms(l), "Sans pièce"
    assert_not_includes noms(l), "Avec pièce"
    assert_equal "manquant", l.dig("filtres", "justificatif")
    assert l.dig("filtres", "actifs")
    assert_equal l["total"], l.dig("filtres", "sans_justificatif")
    assert_equal depenses["filtres"]["sans_justificatif"], depenses(status: "paid")["filtres"]["sans_justificatif"], "le nombre ne bouge pas avec l'onglet"
  end

  test "le filtre projet ventilé ne propose que les projets déjà ventilés, et ne garde que leurs pièces" do
    jardin = Project.create!(hub: @hub, name: "Jardin Dupont", kind: "design", creator: @user)
    Project.create!(hub: @hub, name: "Verger école", kind: "design", creator: @user)
    sur_jardin = recette("Sur le jardin")
    sur_jardin.allocations.create!(project: jardin, amount_cents: 1_000)
    recette("Sans projet")
    assert_equal [ "Sur le jardin" ], noms(recettes(project_id: jardin.id))
    assert recettes.dig("filtres", "options", "projets_ventiles")
    get "/api/v1/my/administratif/projets", params: { ventiles: "recettes" }
    assert_equal [ "Jardin Dupont" ], JSON.parse(response.body)["groupes"].flat_map { |g| g["options"].map { _1["libelle"] } }
  end

  test "la recherche trouve une recette par son numéro de pièce, en entier ou en partie, et par le nom complet du client" do
    r = recette("Inscription Focus")
    autre = recette("Autre")
    assert_equal [ "Inscription Focus" ], noms(recettes(q: r.piece_reference))
    assert_equal [ "Inscription Focus" ], noms(recettes(q: r.piece_reference.downcase.delete_prefix("r-")))
    assert_empty noms(recettes(q: autre.piece_reference.sub("R-", "D-")))
    r.update!(contact: @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Dubois"))
    l = recettes(q: "léa dubois")
    assert_equal [ "Inscription Focus" ], noms(l)
    assert_equal "Léa DUBOIS", l["lignes"].first.dig("client", "nom")
  end

  test "la recherche des dépenses trouve un numéro de pièce" do
    ex = depense("Achat", euros: 80)
    depense("Autre", euros: 30)
    assert ex.piece_reference.start_with?("D-")
    assert_equal [ "Achat" ], noms(depenses(q: ex.piece_reference))
  end

  test "la liste montre tout le filtre sans pagination, ses totaux et son nombre de pièces" do
    105.times { |i| depense("Dépense #{i}") }
    depense("Payée", euros: 7, status: "paid")
    l = depenses
    assert_equal 107, l["total"], "106 + la dépense du setup"
    assert_not l["tronque"]
    assert_equal 107, l["lignes"].size
    assert_equal 1_057_00 + 12_100, l.dig("totaux", "total_incl_vat")
    assert_equal 1_050_00 + 12_100, depenses(status: "processing").dig("totaux", "total_incl_vat")
  end

  # ── Exercice ───────────────────────────────────────────────────────────────
  test "sans choix, l'exercice en cours borne la liste ; « tous » lève la borne ; le choix tient d'un écran à l'autre" do
    annee = Date.current.year
    depense("Facture de cette année", date: Date.new(annee, 2, 1))
    depense("Facture de l'an passé", date: Date.new(annee - 1, 11, 1))
    assert_not_includes noms(depenses), "Facture de l'an passé"
    assert_includes noms(depenses), "Facture de cette année"
    assert_equal [ "Facture de l'an passé" ], noms(depenses(exercice: annee - 1))
    assert_includes noms(depenses(exercice: "tous")), "Facture de l'an passé"
    # Le choix fait sur les recettes est celui des dépenses (même session, retenu par l'API).
    recettes(exercice: annee - 1)
    assert_equal annee - 1, depenses.dig("contexte", "exercice")
    assert_equal [ "Facture de l'an passé" ], noms(depenses)
  end

  test "le filtre trimestre ne propose que les trimestres de l'exercice" do
    annee = Date.current.year
    depense("Ancienne", date: Date.new(annee - 1, 5, 1))
    cles = depenses(exercice: annee - 1).dig("filtres", "options", "trimestres").map { _1["cle"] }
    assert_includes cles, "#{annee - 1}-T2"
    assert_not_includes cles, "#{annee}-T1"
  end

  test "un exercice clôturé se signale dans le contexte" do
    annee = Date.current.year
    structure = Structure.default_for(@hub)
    FiscalYear.ensure_for(structure, through: Date.new(annee, 12, 31))
    passe = structure.fiscal_years.find_by(starts_on: Date.new(annee - 1, 1, 1)) ||
            FiscalYear.create!(hub: @hub, structure: structure, starts_on: Date.new(annee - 1, 1, 1), ends_on: Date.new(annee - 1, 12, 31))
    passe.update_columns(status: "closed")
    exercices = depenses(exercice: annee - 1).dig("contexte", "exercices")
    assert_equal true, exercices.find { _1["annee"] == annee - 1 }["cloture"]
    assert_equal false, exercices.find { _1["annee"] == annee }["cloture"]
  end

  test "chaque rangée dit son exercice clôturé et les champs qui y restent libres (v1 : cellule verrouillée)" do
    annee = Date.current.year
    structure = Structure.default_for(@hub)
    FiscalYear.ensure_for(structure, through: Date.new(annee, 12, 31))
    ancienne = depense("Facture 2025", date: Date.new(annee - 1, 5, 1))
    ancienne_recette = @hub.revenues.create!(name: "Vente 2025", amount_excl_vat_euros: "10", vat_rate: "0", status: "confirmed",
                                              payment_method: "bank_transfer", date: Date.new(annee - 1, 5, 1))
    passe = structure.fiscal_years.find_by(starts_on: Date.new(annee - 1, 1, 1)) ||
            FiscalYear.create!(hub: @hub, structure: structure, starts_on: Date.new(annee - 1, 1, 1), ends_on: Date.new(annee - 1, 12, 31))
    passe.update_columns(status: "closed")

    assert_nil depenses(exercice: annee)["lignes"].find { _1["id"] == @expense.id }["cloture"]
    cloture = depenses(exercice: annee - 1)["lignes"].find { _1["id"] == ancienne.id }["cloture"]
    assert_equal passe.label, cloture["exercice"]
    assert_equal Expense::FISCAL_FREE_ATTRIBUTES, cloture["libres"]
    assert_includes cloture["libres"], "status"
    assert_not_includes cloture["libres"], "amount_excl_vat"

    ouverte = recette("Vente ouverte")
    assert_nil recettes(exercice: annee)["lignes"].find { _1["id"] == ouverte.id }["cloture"]
    ligne = recettes(exercice: annee - 1)["lignes"].find { _1["id"] == ancienne_recette.id }
    assert_equal [ passe.label, Revenue::FISCAL_FREE_ATTRIBUTES ], ligne["cloture"].values_at("exercice", "libres")
    assert ancienne.reload.fiscal_locked?
  end

  test "une structure sans dépense, un hub sans dépense : le contexte le dit" do
    autre = structures(:yggdrasil)
    l = depenses(structure_id: autre.id)
    assert_empty l["lignes"]
    assert_equal autre.id, l.dig("contexte", "structure", "id")
    assert_not l["aucune"]
    @hub.expenses.delete_all
    assert depenses["aucune"]
  end

  # ── La fiche ───────────────────────────────────────────────────────────────
  test "la fiche d'une dépense : mouvements, soldée ou partiellement, état vide, numéro de pièce, verrou" do
    get "#{DEPENSES}/#{@expense.id}"
    f = JSON.parse(response.body)["depense"]
    assert_empty f["mouvements"]
    assert_equal [ false, [] ], [ f["soldee"], f["comptes"] ]

    rapprocher(@expense, -5_000, "ACOMPTE 1")
    rapprocher(@expense, -3_000, "ACOMPTE 2")
    get "#{DEPENSES}/#{@expense.id}"
    f = JSON.parse(response.body)["depense"]
    assert_equal [ "ACOMPTE 1", "ACOMPTE 2" ], f["mouvements"].map { _1["libelle"] }
    assert_equal [ -5_000, -3_000 ], f["mouvements"].map { _1["montant_cents"] }
    assert_not f["soldee"], "80 € sur 121 € : partiellement rapprochée"
    assert_equal "rapprochee", f.dig("suppression", "refus")

    rapprocher(@expense, -4_100, "SOLDE")
    get "#{DEPENSES}/#{@expense.id}"
    assert JSON.parse(response.body).dig("depense", "soldee")
  end

  test "la fiche d'une dépense numérotée porte son numéro, son journal et ses conditions de suppression" do
    ex = depense("Facture numérotée", euros: 100, status: "paid")
    ex.update!(name: "Facture numérotée corrigée")
    get "#{DEPENSES}/#{ex.id}"
    f = JSON.parse(response.body)["depense"]
    assert f["numero"].start_with?("D-")
    assert f["journal"].any?, "chaque geste sur la pièce est au journal"
    assert_equal true, f.dig("suppression", "motif_requis")
    assert_equal true, f.dig("suppression", "possible")

    brouillon = depense("Planifiée", status: "planned")
    get "#{DEPENSES}/#{brouillon.id}"
    assert_equal false, JSON.parse(response.body).dig("depense", "suppression", "motif_requis")
  end

  test "la fiche : le justificatif est servi avec son type, pour la visionneuse (PDF, image, autre)" do
    @expense.documents.attach(io: StringIO.new("%PDF-1.4"), filename: "facture.pdf", content_type: "application/pdf")
    @expense.documents.attach(io: StringIO.new("x"), filename: "notes.txt", content_type: "text/plain")
    get "#{DEPENSES}/#{@expense.id}"
    pieces = JSON.parse(response.body).dig("depense", "justificatifs")
    assert_equal [ [ "facture.pdf", "application/pdf" ], [ "notes.txt", "text/plain" ] ], pieces.map { [ _1["nom"], _1["type"] ] }
    assert pieces.all? { _1["url"].start_with?("/rails/active_storage/blobs/") }
  end

  test "la fiche d'une recette : ses mouvements, sa ventilation, son lien de duplication" do
    r = recette("Formation", euros: 100)
    rapprocher(r, 10_000, "VIR FORMATION")
    projet = Project.create!(hub: @hub, name: "Jardin Dupont", kind: "design", creator: @user)
    r.allocations.create!(project: projet, amount_cents: 10_000)
    get "#{RECETTES}/#{r.id}"
    f = JSON.parse(response.body)["recette"]
    assert_equal [ "VIR FORMATION" ], f["mouvements"].map { _1["libelle"] }
    assert f["soldee"]
    assert_equal [ "Jardin Dupont" ], f["ventilation"].map { _1["projet"] }
    assert_nil f.dig("liens", "dupliquer_facture"), "une recette sans facture se duplique dans le tiroir"
  end

  test "le tiroir rouvre une pièce par son id, jamais celle d'un autre hub" do
    ailleurs = hubs(:catalunya).expenses.create!(name: "Ailleurs", amount_excl_vat_euros: "1", vat_rate: "0", status: "paid", payment_type: "bank_transfer")
    get "#{DEPENSES}/#{@expense.id}"
    assert_response :success
    get "#{DEPENSES}/#{ailleurs.id}"
    assert_response :not_found
  end
  # ── Justificatif, fournisseur, TVA, numéro ─────────────────────────────────
  test "le justificatif d'une recette : manquant, interne (avec son titre), attendu pour un brouillon ; un document le rend présent" do
    recette("Facture client")
    recette("Inscription Focus", origine_interne: "inscription")
    recette("Devis", status: "draft")
    par_nom = recettes["lignes"].index_by { _1["name"] }
    assert_equal "manquant", par_nom["Facture client"].dig("piece", "etat")
    assert_equal [ "interne", "Pièce interne : paiement d'inscription" ], [ par_nom["Inscription Focus"].dig("piece", "etat"), par_nom["Inscription Focus"].dig("piece", "titre") ]
    assert_equal "attendu", par_nom["Devis"].dig("piece", "etat")
    assert_equal 1, recettes["filtres"]["sans_justificatif"], "seule la facture client est à justifier : l'interne et le brouillon n'attendent rien"

    @expense.documents.attach(io: StringIO.new("%PDF"), filename: "facture.pdf", content_type: "application/pdf")
    @expense.documents.attach(io: StringIO.new("%PDF"), filename: "preuve.pdf", content_type: "application/pdf")
    piece = depenses["lignes"].find { _1["id"] == @expense.id }["piece"]
    assert_equal [ "present", 2 ], [ piece["etat"], piece["nombre"] ]
  end

  test "le fournisseur d'une dépense et le client d'une recette mènent à la fiche du contact, ou à la recherche par nom" do
    notion = @hub.contacts.create!(kind: "organisation", organisation_name: "Notion")
    depense("Facture", supplier: "Google")
    depense("Abonnement", supplier_contact: notion)
    recette("Vente", contact: notion)
    par_nom = depenses["lignes"].index_by { _1["name"] }
    assert_equal Rails.application.routes.url_helpers.par_nom_administratio_fournisseurs_path(nom: "Google"), par_nom["Facture"].dig("supplier", "url")
    assert_equal Rails.application.routes.url_helpers.administratio_fournisseur_path(notion), par_nom["Abonnement"].dig("supplier", "url")
    assert_equal Rails.application.routes.url_helpers.administratio_fournisseur_path(notion), recettes["lignes"].first.dig("client", "url")
  end

  test "la TVA non déductible se lit dans la colonne TVA" do
    depense("Quincaillerie", euros: 24.2, vat_rate: "non_deductible")
    assert_equal "TVA non déductible", depenses["lignes"].find { _1["name"] == "Quincaillerie" }["vat_rate"]
  end

  test "le numéro de pièce est dans la liste et dans la fiche" do
    ex = depense("Facture numérotée", euros: 100, status: "paid")
    assert_equal ex.piece_reference, depenses["lignes"].find { _1["id"] == ex.id }["number"]
    get "#{DEPENSES}/#{ex.id}"
    assert_equal ex.piece_reference, JSON.parse(response.body).dig("depense", "numero")
  end

  test "la liste ne fait pas de requête par ligne pour l'état de rapprochement" do
    rapprocher(@expense, -12_100, "VIREMENT")
    requetes = lambda do |&bloc|
      compte = 0
      abonne = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, charge|
        compte += 1 unless charge[:name].to_s.in?([ "SCHEMA", "TRANSACTION" ]) || charge[:cached]
      end
      bloc.call
      ActiveSupport::Notifications.unsubscribe(abonne)
      compte
    end
    base = requetes.call { depenses }
    8.times do |i|
      ex = depense("Pièce #{i}", euros: 10)
      rapprocher(ex, -1_000, "VIREMENT #{i}")
    end
    grandi = requetes.call { depenses }
    assert_operator grandi, :<=, base + 2, "8 pièces rapprochées de plus ne doivent pas ajouter de requête par ligne (#{base} → #{grandi})"
  end
end
