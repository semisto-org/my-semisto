require "test_helper"

# 2026-11-01 (Michael) — les tableaux Recettes et Dépenses « façon Airtable » :
# colonnes masquables et réordonnables retenues par personne, chaque cellule
# éditable en ligne, fond teinté du pôle, filtre « Projet ventilé », plus de
# pagination et les totaux en pied.
class AdministratioTableauAirtableTest < ActionDispatch::IntegrationTest
  STREAM = { "Accept" => "text/vnd.turbo-stream.html, text/html" }.freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @academy = @hub.poles.create!(label: "Academy", canonical_key: "academy", position: 0, enabled: true)
    @semisto = structures(:semisto_asbl)
    @jardin = Project.create!(hub: @hub, name: "Jardin Dupont", kind: "design", creator: @user)
    @verger = Project.create!(hub: @hub, name: "Verger école", kind: "design", creator: @user)
  end

  def depense(**attrs)
    @hub.expenses.create!({ name: "Achat", amount_excl_vat_euros: "100", vat_rate: "21", status: "processing",
                            payment_type: "bank_transfer", invoice_date: Date.current, structure: @semisto }.merge(attrs))
  end

  def recette(**attrs)
    @hub.revenues.create!({ name: "Formation", amount_excl_vat_euros: "100", vat_rate: "21", status: "confirmed",
                            payment_method: "bank_transfer", date: Date.current, structure: @semisto }.merge(attrs))
  end

  def entetes(table)
    css_select("[data-testid=#{table}-table] thead th[data-col]").map { _1["data-col"] }
  end

  # ── 2026-11-27 (Michael) : l'icône de tête ouvre le détail ─────────────────
  test "chaque rangée commence par une icône qui ouvre le détail dans le panneau" do
    rev = recette
    ex = depense
    [ [ administratio_revenues_path, "revenues", administratio_revenue_path(rev) ],
      [ administratio_expenses_path(filtres: "aucun"), "expenses", administratio_expense_path(ex) ] ].each do |chemin, table, detail|
      get chemin
      tete = css_select("[data-testid=#{table}-table] tbody tr").first.children.select(&:element?).first
      assert tete.key?("data-col-tete"), "#{table} : la première cellule est l'icône de tête"
      lien = tete.at_css("a[data-turbo-frame=document_modal]")
      assert_equal detail, lien["href"]
      assert_equal "Ouvrir le détail", lien["aria-label"]
      # L'en-tête et le pied gardent l'alignement : une cellule de tête chacun.
      assert_select "[data-testid=#{table}-table] thead tr > th:first-child[data-col-tete]", 1
      assert_select "[data-testid=#{table}-table] tfoot tr > td:first-child[data-col-tete]", 1
    end
  end

  # ── Colonnes ───────────────────────────────────────────────────────────────
  test "les colonnes se réordonnent et se masquent, retenues pour la personne" do
    recette
    get administratio_revenues_path
    assert_equal Administratio::TableColumns::TABLES["revenues"][:columns], entetes("revenues")
    assert_select "style[data-table-columns-target=style]", text: /\[data-col="payment_method"\]\{display:none\}/

    ordre = %w[name date] + (Administratio::TableColumns::TABLES["revenues"][:columns] - %w[name date])
    patch administratio_table_columns_path("revenues"), params: { order: ordre, hidden: %w[category name] }, as: :json
    assert_response :no_content
    prefs = @user.reload.view_preference("administratio:columns:revenues")
    assert_equal ordre, prefs["order"]
    assert_equal %w[category], prefs["hidden"], "le libellé ne se masque pas"

    get administratio_revenues_path
    assert_equal ordre, entetes("revenues")
    assert_equal %w[name date], css_select("[data-testid=revenue-row] td[data-col]").first(2).map { _1["data-col"] }
    assert_equal %w[name date], css_select("tfoot td[data-col]").first(2).map { _1["data-col"] }
    assert_select "style[data-table-columns-target=style]", text: /\[data-col="category"\]\{display:none\}/
    assert_select "[data-testid=table-columns-count]", text: "1 masquée"

    # Dépenses : un choix à part.
    get administratio_expenses_path(filtres: "aucun")
    assert_nil @user.reload.view_preference("administratio:columns:expenses")

    delete administratio_table_columns_path("revenues"), as: :json
    assert_nil @user.reload.view_preference("administratio:columns:revenues")
  end

  test "sans JavaScript, le menu envoie les cases cochées ; une table inconnue est refusée" do
    ordre = Administratio::TableColumns::TABLES["expenses"][:columns]
    patch administratio_table_columns_path("expenses"), params: { order: ordre, visible: ordre - %w[poles] }
    assert_redirected_to administratio_expenses_path
    assert_equal %w[poles], @user.reload.view_preference("administratio:columns:expenses")["hidden"]
    patch administratio_table_columns_path("users"), params: { order: [] }, as: :json
    assert_response :not_found
  end

  test "une colonne ajoutée plus tard reprend sa place par défaut" do
    ancien = %w[total_incl_vat date number allocation pole amount_excl_vat category name client vat_rate status received_at payment_method piece]
    colonnes = Administratio::TableColumns.new("revenues", { "order" => ancien + %w[inconnue], "hidden" => [] })
    assert_equal %w[total_incl_vat date number allocation pole amount_excl_vat category name client project vat_rate status
                    received_at payment_method piece], colonnes.all
    assert_equal [], colonnes.hidden
  end

  # ── Édition en ligne des nouveaux champs ───────────────────────────────────
  test "recette : libellé, date, mode d'encaissement et taux de TVA se modifient d'ici" do
    rev = recette
    patch champ_administratio_revenue_path(rev), params: { field: "name", value: "  Stage greffe  " }, headers: STREAM
    assert_response :success
    assert_equal "Stage greffe", rev.reload.name
    patch champ_administratio_revenue_path(rev), params: { field: "name", value: "" }, headers: STREAM
    assert_response :unprocessable_entity
    patch champ_administratio_revenue_path(rev), params: { field: "date", value: "2026-09-15" }, headers: STREAM
    assert_equal Date.new(2026, 9, 15), rev.reload.date
    patch champ_administratio_revenue_path(rev), params: { field: "payment_method", value: "bank_card" }, headers: STREAM
    assert_equal "bank_card", rev.reload.payment_method
    patch champ_administratio_revenue_path(rev), params: { field: "vat_rate", value: "6" }, headers: STREAM
    rev.reload
    assert_equal "6", rev.vat_rate
    assert_equal 10_000, rev.amount_excl_vat_cents
    assert_equal 10_600, rev.total_incl_vat_cents
  end

  test "dépense : le HTVA ou le TTC saisi fait foi, une ventilation unique le suit" do
    ex = depense
    ex.allocations.create!(project: @jardin, amount_cents: 10_000)
    patch champ_administratio_expense_path(ex), params: { field: "total_incl_vat", value: "1 210,00" }, headers: STREAM
    assert_response :success
    ex.reload
    assert_equal 121_000, ex.total_incl_vat_cents
    assert_equal 100_000, ex.amount_excl_vat_cents
    assert_equal 100_000, ex.allocations.first.amount_cents
    patch champ_administratio_expense_path(ex), params: { field: "amount_excl_vat", value: "50" }, headers: STREAM
    ex.reload
    assert_equal 5_000, ex.amount_excl_vat_cents
    assert_equal 6_050, ex.total_incl_vat_cents
    assert_equal 5_000, ex.allocations.first.amount_cents
    patch champ_administratio_expense_path(ex), params: { field: "amount_excl_vat", value: "douze" }, headers: STREAM
    assert_response :unprocessable_entity
    assert_select "[data-testid=cellule-erreur]", text: /Montant HTVA : n'est pas un montant lisible/
    assert_equal 5_000, ex.reload.amount_excl_vat_cents
  end

  test "multi-taux : montants et taux sont figés dans la liste et refusés d'ici" do
    rev = @hub.revenues.create!(name: "Mixte", status: "confirmed", payment_method: "bank_transfer", date: Date.current, structure: @semisto,
                                vat_rate: "21", lines_attributes: [ { label: "A", amount_euros: "10", vat_rate: "6" }, { label: "B", amount_euros: "10", vat_rate: "21" } ])
    assert rev.multi_rate?
    get administratio_revenues_path
    assert_select "[data-testid=revenue-ht-cell][data-figee=true]"
    assert_select "[data-testid=revenue-vat-cell][data-figee=true]"
    assert_select "[data-testid=revenue-ttc-cell][data-figee=true]"
    patch champ_administratio_revenue_path(rev), params: { field: "total_incl_vat", value: "5" }, headers: STREAM
    assert_response :unprocessable_entity
  end

  test "le projet de la ventilation se choisit, se change et se retire ; plusieurs projets se gèrent depuis la fiche" do
    rev = recette
    patch champ_administratio_revenue_path(rev), params: { field: "project_id", value: @jardin.id }, headers: STREAM
    assert_response :success
    assert_equal [ [ @jardin.id, 10_000 ] ], rev.reload.allocations.map { [ _1.project_id, _1.amount_cents ] }
    patch champ_administratio_revenue_path(rev), params: { field: "project_id", value: @verger.id }, headers: STREAM
    assert_equal [ @verger.id ], rev.reload.allocations.map(&:project_id)
    patch champ_administratio_revenue_path(rev), params: { field: "project_id", value: "" }, headers: STREAM
    assert_empty rev.reload.allocations

    rev.update!(allocations_attributes: [ { project_id: @jardin.id, amount_euros: "40" }, { project_id: @verger.id, amount_euros: "60" } ])
    get administratio_revenues_path
    assert_select "[data-testid=revenue-cell-project][data-figee=true]", text: /Jardin Dupont, Verger école/
    patch champ_administratio_revenue_path(rev), params: { field: "project_id", value: @jardin.id }, headers: STREAM
    assert_response :unprocessable_entity
    assert_equal 2, rev.reload.allocations.count

    autre = Project.create!(hub: hubs(:catalunya), name: "Ailleurs", kind: "design", creator: @user)
    ex = depense
    patch champ_administratio_expense_path(ex), params: { field: "project_id", value: autre.id }, headers: STREAM
    assert_response :not_found
  end

  test "exercice clôturé : le montant est verrouillé, le projet (analytique) reste libre" do
    ex = depense(invoice_date: Date.new(2025, 6, 1))
    year = @hub.fiscal_years.create!(structure: @semisto, starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31))
    year.update_columns(status: "closed")
    get administratio_expenses_path(exercice: 2025)
    assert_select "[data-testid=expense-ttc-cell][data-verrouillee=true]"
    assert_select "[data-testid=expense-cell-name][data-verrouillee=true]"
    assert_select "[data-testid=expense-cell-project][data-controller~=cellule]"
    patch champ_administratio_expense_path(ex), params: { field: "total_incl_vat", value: "1" }, headers: STREAM
    assert_response :unprocessable_entity
    patch champ_administratio_expense_path(ex), params: { field: "project_id", value: @jardin.id }, headers: STREAM
    assert_response :success
    assert_equal [ @jardin.id ], ex.reload.allocations.map(&:project_id)
  end

  # ── Filtre « Projet ventilé » et fond du pôle ─────────────────────────────
  test "le filtre projet ventilé ne garde que les pièces ventilées sur ce projet" do
    a = recette(name: "Sur le jardin")
    a.allocations.create!(project: @jardin, amount_cents: 1_000)
    recette(name: "Sans projet")
    get administratio_revenues_path(filtres: "aucun")
    assert_select "[data-testid=finance-project-filter-select] option", text: "Jardin Dupont"
    assert_select "[data-testid=finance-project-filter-select] option", text: "Verger école", count: 0 # aucune pièce dessus
    get administratio_revenues_path(project_id: @jardin.id)
    assert_select "[data-testid=revenue-row]", count: 1
    assert_select "[data-testid=revenue-row]", text: /Sur le jardin/
    assert_select "[data-testid=finance-filters-reset]"

    e = depense(name: "Plants du verger")
    e.allocations.create!(project: @verger, amount_cents: 1_000)
    depense(name: "Autre achat")
    get administratio_expenses_path(project_id: @verger.id)
    assert_select "[data-testid=expense-row]", count: 1
    assert_select "[data-testid=expense-row]", text: /Plants du verger/
  end

  test "une pièce liée à un pôle a un fond teinté de sa couleur" do
    recette(name: "Formation Academy", pole: @academy)
    recette(name: "Don")
    get administratio_revenues_path
    assert_select "tr.tn-rangee-pole", count: 1, text: /Formation Academy/
    assert_select "tr.tn-rangee-pole[style*='--tn-pole: #b01a19']"
  end
end
