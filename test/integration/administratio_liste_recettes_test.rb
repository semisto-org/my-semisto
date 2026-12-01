require "test_helper"

# Administratif façon Stripe, PR 5a — Recettes sur le modèle de liste : filtres
# pôle (dont « Sans pôle ») et montant TTC, liseré de couleur du pôle, onglets.
class AdministratioListeRecettesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @academy = @hub.poles.create!(label: "Academy", canonical_key: "academy", position: 0, enabled: true)
    @nursery = @hub.poles.create!(label: "Pépinière-école", canonical_key: "nursery", position: 1, enabled: true)
  end

  def recette(nom, euros: 10, status: "confirmed", pole: nil)
    @hub.revenues.create!(name: nom, amount_excl_vat_euros: euros.to_s, vat_rate: "0", status: status,
                          payment_method: "bank_transfer", date: Date.current, pole: pole)
  end

  test "le filtre pôle garde les recettes du pôle, « Sans pôle » celles qui n'en ont pas" do
    recette("Formation", pole: @academy)
    recette("Plants", pole: @nursery)
    recette("Don")
    get administratio_revenues_path(pole_id: @academy.id)
    assert_select "[data-testid=revenue-row]", count: 1
    assert_select "[data-testid=revenue-row]", text: /Formation/
    get administratio_revenues_path(pole_id: "aucun")
    assert_select "[data-testid=revenue-row]", count: 1
    assert_select "[data-testid=revenue-row]", text: /Don/
    assert_select "select#pole_id option[selected][value=aucun]"
  end

  test "le filtre montant : bornes TTC comprises, virgule décimale, bornes inversées remises dans l'ordre" do
    recette("Petite", euros: 50)
    recette("Moyenne", euros: 100)
    recette("Grande", euros: 500.5)
    get administratio_revenues_path(montant_min: "100", montant_max: "500,50")
    assert_select "[data-testid=revenue-row]", count: 2
    assert_select "[data-testid=finance-montant] summary", text: /Montant : 100 € – 500,50 €/
    get administratio_revenues_path(montant_min: "500,50", montant_max: "100")
    assert_select "[data-testid=revenue-row]", count: 2
    # La pastille dit ce qui filtre VRAIMENT : bornes remises dans l'ordre, relues.
    assert_select "[data-testid=finance-montant] summary", text: /Montant : 100 € – 500,50 €/
    assert_select "input#montant_min[value=?]", "100,00"
    get administratio_revenues_path(montant_min: "200")
    assert_select "[data-testid=revenue-row]", count: 1
    assert_select "[data-testid=finance-montant] summary", text: /≥ 200 €/
    assert_select "[data-testid=finance-montant-retirer]"
  end

  test "une borne illisible n'est pas un filtre : pastille neutre, pas d'« Effacer les filtres »" do
    recette("Petite", euros: 50)
    recette("Grande", euros: 1500)
    get administratio_revenues_path(montant_min: "abc")
    assert_select "[data-testid=revenue-row]", count: 2
    assert_select "[data-testid=finance-montant] summary", text: /\A\s*Montant\s*\z/
    assert_select "[data-testid=finance-filters-reset]", false
    get administratio_revenues_path(montant_min: "1000")
    assert_select "[data-testid=finance-montant] summary", text: /≥ 1 000 €/
  end

  test "le pôle se lit au liseré de la ligne, plus dans la catégorie" do
    recette("Formation", pole: @academy)
    recette("Don")
    get administratio_revenues_path
    # Depuis l'édition en ligne (2026-10-21), le pôle a sa colonne pour se CHOISIR
    # depuis la liste ; le liseré reste la lecture d'un coup d'œil.
    assert_select "[data-testid=revenues-table] th", text: /pôle/i, count: 1
    # 2026-11-01 : liseré et fond teinté se posent sur la RANGÉE.
    assert_select "tr[data-pole-liseret]", count: 1 do |tr|
      assert_match "background-image:linear-gradient(to bottom, #b01a19 0% 100%)", tr.first["style"]
      assert_match "--tn-pole: #b01a19", tr.first["style"]
      assert_includes tr.first["class"], "tn-rangee-pole"
    end
    assert_select "tr[data-pole-liseret] .sr-only", text: "Pôle : Academy"
  end

  test "les onglets comptent dans les filtres et la ligne À encaisser vient en premier" do
    recette("Formation A", status: "confirmed", pole: @academy)
    recette("Formation B", status: "received", pole: @academy)
    recette("Plants", status: "confirmed", pole: @nursery)
    get administratio_revenues_path(pole_id: @academy.id)
    assert_select "[data-testid=status-filter-tous]", text: /Tous\s*2/
    assert_select "[data-testid=status-filter-confirmed]", text: /À encaisser\s*1/
    get administratio_revenues_path(status: "draft")
    assert_select "[data-testid=liste-vide-filtres]", false
    assert_match "Aucune recette en brouillon.", response.body
  end

  test "sur Dépenses, plusieurs pôles font un liseré segmenté et le montant filtre aussi" do
    ex = @hub.expenses.create!(name: "Achat mixte", amount_excl_vat_euros: "80", vat_rate: "0", status: "processing",
                               payment_type: "bank_transfer", invoice_date: Date.current)
    ex.poles = [ @nursery, @academy ]
    @hub.expenses.create!(name: "Sans pôle", amount_excl_vat_euros: "300", vat_rate: "0", status: "processing",
                          payment_type: "bank_transfer", invoice_date: Date.current)
    get administratio_expenses_path
    assert_select "tr[data-pole-liseret]", count: 1 do |tr|
      assert_match "#b01a19 0% 50%, #ef9b0d 50% 100%", tr.first["style"]
    end
    get administratio_expenses_path(montant_max: "100")
    assert_select "[data-testid=expense-row]", count: 1
    assert_select "[data-testid=expense-row]", text: /Achat mixte/
    get administratio_expenses_path(pole_id: "aucun")
    assert_select "[data-testid=expense-row]", count: 1
    assert_select "[data-testid=expense-row]", text: /Sans pôle/
  end

  # 2026-11-01 (Michael) : plus de pagination, les totaux en pied de tableau.
  test "la liste des recettes montre tout le filtre, totaux HTVA et TTC en pied" do
    101.times { |i| recette("Recette #{i}") }
    get administratio_revenues_path
    assert_select "[data-testid=revenue-row]", count: 101
    assert_select "[data-testid=pagination]", false
    assert_select "tfoot [data-testid=revenues-footer-label]", text: /Total\s*· 101 pièces/
    assert_select "tfoot [data-testid=revenues-footer-total_incl_vat]", text: /1\u00a0?\s?010,00/
    assert_select "tfoot [data-testid=revenues-footer-amount_excl_vat]", text: /1\u00a0?\s?010,00/
  end

  test "la recherche trouve une recette par son numéro de pièce, en entier ou en partie, et par le nom complet du client" do
    r = recette("Inscription — Focus")
    autre = recette("Autre")
    get administratio_revenues_path(q: r.piece_reference)
    assert_select "[data-testid=revenue-row]", count: 1
    assert_select "[data-testid=revenue-row]", text: /Inscription — Focus/
    get administratio_revenues_path(q: r.piece_reference.downcase.delete_prefix("r-"))
    assert_select "[data-testid=revenue-row]", text: /Inscription — Focus/
    assert_select "[data-testid=revenue-row]", count: 1
    get administratio_revenues_path(q: autre.piece_reference.sub("R-", "D-"))
    assert_select "[data-testid=revenue-row]", count: 0
    r.update!(contact: @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Dubois"))
    get administratio_revenues_path(q: "léa dubois")
    assert_select "[data-testid=revenue-row]", count: 1
    assert_select "[data-testid=revenue-row]", text: /Léa DUBOIS/ # nom civil
  end

  test "la recherche des dépenses trouve un numéro de pièce" do
    ex = @hub.expenses.create!(name: "Achat", amount_excl_vat_euros: "80", vat_rate: "0", status: "processing",
                               payment_type: "bank_transfer", invoice_date: Date.current)
    @hub.expenses.create!(name: "Autre", amount_excl_vat_euros: "30", vat_rate: "0", status: "processing",
                          payment_type: "bank_transfer", invoice_date: Date.current)
    assert ex.piece_reference.start_with?("D-")
    get administratio_expenses_path(q: ex.piece_reference)
    assert_select "[data-testid=expense-row]", count: 1
    assert_select "[data-testid=expense-row]", text: /Achat/
  end

  test "l'ordre des colonnes : date, pièce, ventilation, pôle, HTVA, catégorie, libellé, client, puis le reste" do
    recette("Formation", pole: @academy)
    get administratio_revenues_path
    # 2026-11-27 : l'icône « Ouvrir le détail » (sans `data-col`) précède les colonnes.
    entetes = css_select("[data-testid=revenues-table] thead th[data-col]").map { |th| th.text.strip }
    # La 3e colonne n'a pas de libellé visible (sr-only seulement).
    assert_equal [ "Date", "N° pièce", "Ventilation par projet", "Pôle", "Montant HTVA", "Catégorie", "Libellé", "Client" ], entetes.first(8)
    assert_select "[data-testid=revenues-table] thead th:nth-child(4) .sr-only"
    assert_select "[data-testid=revenue-row] td:nth-child(4)[data-testid=revenue-ventilation-cell]"
    assert_select "[data-testid=revenue-row] td:nth-child(6)[data-testid=revenue-ht-cell]"
  end

  # 2026-10-22 (Michael) — case pleine si la pièce est ventilée sur un projet.
  test "la case de ventilation est pleine pour une recette ventilée, vide sinon" do
    projet = Project.create!(hub: @hub, name: "Jardin Dupont", kind: "design", creator: @user)
    ventilee = recette("Facture design", euros: 100)
    ventilee.allocations.create!(project: projet, amount_cents: 10_000)
    recette("Don")
    get administratio_revenues_path
    assert_select "[data-testid=revenue-row]", text: /Facture design/ do
      assert_select "[data-testid=revenue-ventilation][data-ventilee=true][title=?]", "Ventilée : Jardin Dupont"
    end
    assert_select "[data-testid=revenue-row]", text: /Don/ do
      assert_select "[data-testid=revenue-ventilation][data-ventilee=false]"
    end
  end

  test "la case de ventilation des dépenses, en 3e colonne" do
    projet = Project.create!(hub: @hub, name: "Jardin Dupont", kind: "design", creator: @user)
    ex = @hub.expenses.create!(name: "Plants", amount_excl_vat_euros: "80", vat_rate: "0", status: "processing",
                               payment_type: "bank_transfer", invoice_date: Date.current)
    ex.allocations.create!(project: projet, amount_cents: 8_000)
    @hub.expenses.create!(name: "Outils", amount_excl_vat_euros: "30", vat_rate: "0", status: "processing",
                          payment_type: "bank_transfer", invoice_date: Date.current)
    get administratio_expenses_path
    assert_select "[data-testid=expenses-table] thead th:nth-child(4) .sr-only", text: "Ventilation par projet"
    assert_select "[data-testid=expense-row] td:nth-child(4)[data-testid=expense-ventilation-cell]", count: 2
    assert_select "[data-testid=expense-row]", text: /Plants/ do
      assert_select "[data-testid=expense-ventilation][data-ventilee=true]"
    end
    assert_select "[data-testid=expense-row]", text: /Outils/ do
      assert_select "[data-testid=expense-ventilation][data-ventilee=false]"
    end
  end
end
