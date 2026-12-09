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

  # ── Colonnes ───────────────────────────────────────────────────────────────
  test "les colonnes se réordonnent et se masquent, retenues pour la personne" do
    recette
    ordre = %w[name date] + (Administratio::TableColumns::TABLES["revenues"][:columns] - %w[name date])
    patch administratio_table_columns_path("revenues"), params: { order: ordre, hidden: %w[category name] }, as: :json
    assert_response :no_content
    prefs = @user.reload.view_preference("administratio:columns:revenues")
    assert_equal ordre, prefs["order"]
    assert_equal %w[category], prefs["hidden"], "le libellé ne se masque pas"

    # Dépenses : un choix à part.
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
    patch champ_administratio_expense_path(ex), params: { field: "total_incl_vat", value: "1" }, headers: STREAM
    assert_response :unprocessable_entity
    patch champ_administratio_expense_path(ex), params: { field: "project_id", value: @jardin.id }, headers: STREAM
    assert_response :success
    assert_equal [ @jardin.id ], ex.reload.allocations.map(&:project_id)
  end

end
