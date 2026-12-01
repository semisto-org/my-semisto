require "test_helper"

# Administratif façon Stripe, PR 2 — l'accueil : « À traiter », échéances, période,
# écart à l'an passé et badges de la barre. Chaque chiffre respecte la structure.
class AdministratioAccueilTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @yggdrasil = structures(:yggdrasil)
  end

  def depense(nom, euros, status:, date: Date.current, structure: structures(:semisto_asbl))
    @hub.expenses.create!(name: nom, amount_excl_vat_euros: euros.to_s, vat_rate: "0", status: status,
                          payment_type: "bank_transfer", invoice_date: date, structure: structure)
  end

  test "sans rien en attente, l'accueil dit que tout est à jour" do
    # Justifiée : une pièce sans justificatif serait elle-même « à traiter » (2026-10-21).
    depense("Achat réglé", 50, status: "paid").documents.attach(io: StringIO.new("%PDF"), filename: "f.pdf", content_type: "application/pdf")
    get administratio_overview_path
    assert_response :success
    assert_select "[data-testid=accueil-a-traiter-vide]", text: I18n.t("administratio.accueil.a_traiter.vide")
  end

  def recette(nom, euros, status:, date: Date.current, structure: structures(:semisto_asbl), contact: nil)
    @hub.revenues.create!(name: nom, amount_excl_vat_euros: euros.to_s, vat_rate: "0", status: status,
                          payment_method: "bank_transfer", date: date, structure: structure, contact: contact)
  end

  # 2026-11-01 — « en arrivant, je vois en un coup d'œil les paiements à faire
  # et les recettes en attente de paiement ».
  test "les paiements à faire : total, nombre, retard en tête, et la barre garde son badge" do
    depense("Facture récente", 120, status: "ready_for_payment")
    depense("Facture ancienne", 30, status: "ready_for_payment", date: 40.days.ago.to_date)
    depense("Facture à valider", 10, status: "processing")
    depense("Déjà réglée", 999, status: "paid")
    get administratio_overview_path
    assert_select "[data-testid=outstanding-payables]" do
      assert_select "[data-testid=outstanding-payables-total]", text: /160,00/
      assert_select "[data-testid=outstanding-payables-count]", text: "3 pièces"
      assert_select "[data-testid=outstanding-payables-processing]", text: "dont 1 en traitement"
      assert_select "[data-testid=outstanding-payables-overdue]", text: /1 en retard \(30,00/
      items = css_select("[data-testid=outstanding-payables-item]")
      assert_equal 3, items.size
      # Le retard d'abord : la facture de 40 jours (échue depuis 10 jours).
      assert_match "Facture ancienne", items.first.text
      assert_match "En retard de 10 jours", items.first.text
      assert_equal "document_modal", items.first["data-turbo-frame"]
      assert_equal administratio_expense_path(@hub.expenses.find_by!(name: "Facture ancienne")), items.first["href"]
      assert_select "[data-testid=outstanding-processing]", count: 1
    end
    assert_no_match "Déjà réglée", css_select("[data-testid=accueil-outstanding]").text
    # Elles ne doublonnent plus dans « À traiter ».
    assert_select "[data-testid=accueil-ligne-depenses_ready_for_payment]", false
    assert_select "turbo-frame#document_modal"
    assert_select "[data-testid=administratio-badge-expenses]", text: "2"
  end

  test "une facture de l'an passé encore à payer reste visible quel que soit l'exercice" do
    depense("Vieille facture", 75, status: "ready_for_payment", date: Date.new(Date.current.year - 1, 3, 1))
    get administratio_overview_path
    assert_select "[data-testid=outstanding-payables-item]", text: /Vieille facture/
  end

  test "les recettes en attente suivent l'échéance de la facture émise" do
    client = @hub.contacts.create!(kind: "person", first_name: "Jeanne", last_name: "Client")
    a_temps = recette("Plantation école", 500, status: "confirmed", date: 40.days.ago.to_date, contact: client)
    facture = @hub.sales_invoices.create!(structure: structures(:semisto_asbl), title: "Plantation école")
    facture.update_columns(status: "issued", revenue_id: a_temps.id, issue_date: 40.days.ago.to_date, due_date: 5.days.from_now.to_date)
    recette("Atelier", 80, status: "confirmed", date: 35.days.ago.to_date)
    recette("Encaissée", 999, status: "received")
    get administratio_overview_path
    assert_select "[data-testid=outstanding-receivables]" do
      assert_select "[data-testid=outstanding-receivables-total]", text: /580,00/
      assert_select "[data-testid=outstanding-receivables-overdue]", text: /1 en retard \(80,00/
      items = css_select("[data-testid=outstanding-receivables-item]")
      assert_match "Atelier", items.first.text
      assert_match "En retard de 5 jours", items.first.text
      assert_match client.display_name, items.last.text
      assert_match "Échéance", items.last.text
      assert_equal administratio_revenue_path(a_temps), items.last["href"]
    end
  end

  test "rien en suspens : les deux blocs le disent" do
    get administratio_overview_path
    # Sans aucune pièce l'accueil montre son état vide ; une recette encaissée suffit à l'ouvrir.
    recette("Encaissée", 10, status: "received")
    get administratio_overview_path
    assert_select "[data-testid=outstanding-payables-empty]", text: I18n.t("administratio.accueil.outstanding.payables.empty")
    assert_select "[data-testid=outstanding-receivables-empty]"
  end

  test "l'argent en suspens d'une autre structure disparaît quand on filtre" do
    depense("Facture Semisto", 100, status: "ready_for_payment")
    get administratio_overview_path(structure_id: @yggdrasil.id)
    assert_select "[data-testid=outstanding-payables-item]", false
    assert_no_match(/100,00/, response.body)
  end

  test "au-delà de six pièces, un lien mène à la liste" do
    7.times { |i| depense("Facture #{i}", 10, status: "ready_for_payment") }
    get administratio_overview_path
    assert_select "[data-testid=outstanding-payables-item]", count: 6
    assert_select "[data-testid=outstanding-payables-more][href=?]", administratio_expenses_path(status: "ready_for_payment"), text: "Et 1 autre pièce"
  end

  test "la période trimestre restreint les indicateurs et l'écart compare à l'an passé" do
    travel_to Date.new(2026, 10, 15) do
      depense("Ce trimestre", 100, status: "paid", date: Date.new(2026, 10, 2))
      depense("Plus tôt", 40, status: "paid", date: Date.new(2026, 3, 2))
      depense("L'an passé", 50, status: "paid", date: Date.new(2025, 10, 3))

      get administratio_overview_path
      assert_select "[data-testid=kpi-expenses]", text: /140,00/
      assert_select "[data-testid=overview-kpis]", text: /\+180 % vs 2025 à date/

      get administratio_overview_path(period: "2026-T4")
      assert_select "[data-testid=kpi-expenses]", text: /100,00/
      assert_select "[data-testid=accueil-periode] a[aria-current=page]", text: "Ce trimestre"
      assert_select "[data-testid=overview-kpis]", text: /\+100 % vs 2025 à date/
    end
  end

  test "la prochaine déclaration TVA s'annonce, en orange à moins d'une semaine" do
    travel_to Date.new(2026, 10, 20) do
      depense("Achat", 10, status: "paid")
      get administratio_overview_path
      assert_select "[data-testid=accueil-echeance-tva]" do |e|
        assert_match "Déclaration TVA T3 2026", e.text
        assert_match "Dans 5 j", e.text
        assert_equal administratio_tva_path(quarter: "2026-T3", structure_id: structures(:semisto_asbl).id), e.first["href"]
      end
      # Yggdrasil est en franchise : aucune déclaration à annoncer.
      get administratio_overview_path(structure_id: @yggdrasil.id)
      assert_select "[data-testid=accueil-echeance-tva]", false
    end
  end

  # Priorité 5 : un déclarant trimestriel dépose et paie le 25 (depuis 2025).
  test "passé le 25, la TVA annoncée est celle du trimestre en cours" do
    travel_to Date.new(2026, 10, 26) do
      depense("Achat", 10, status: "paid")
      get administratio_overview_path
      assert_select "[data-testid=accueil-echeance-tva]", text: /Déclaration TVA T4 2026/
    end
  end

  test "une déclaration déposée ne s'annonce plus : la suivante prend sa place" do
    travel_to Date.new(2026, 10, 20) do
      depense("Achat", 10, status: "paid")
      structure = structures(:semisto_asbl)
      VatDeclaration.file!(VatReturn.new(structure.hub, VatReturn::Quarter.new(2026, 3), structure: structure), filed_on: Date.current)
      get administratio_overview_path
      assert_select "[data-testid=accueil-echeance-tva]", text: /Déclaration TVA T4 2026/
    end
  end

  test "l'écart ignore les pièces datées après aujourd'hui, et une hausse des dépenses est en rouge" do
    travel_to Date.new(2026, 10, 15) do
      depense("Cette année", 100, status: "paid", date: Date.new(2026, 3, 2))
      depense("Planifiée en décembre", 900, status: "planned", date: Date.new(2026, 12, 2))
      depense("L'an passé", 50, status: "paid", date: Date.new(2025, 3, 3))
      get administratio_overview_path
      assert_select "[data-testid=kpi-expenses]", text: /1 000,00/
      assert_select "p.text-danger-600", text: /\+100 % vs 2025 à date/
    end
  end

  test "un exercice terminé encore ouvert demande sa clôture, et la ligne mène au plus ancien" do
    semisto = structures(:semisto_asbl)
    y2024 = @hub.fiscal_years.create!(structure: semisto, starts_on: Date.new(2024, 1, 1), ends_on: Date.new(2024, 12, 31))
    @hub.fiscal_years.create!(structure: semisto, starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31))
    @hub.fiscal_years.create!(structure: semisto, starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 12, 31))
    depense("Achat", 10, status: "paid")
    travel_to Date.new(2026, 10, 20) do
      get administratio_overview_path
      assert_select "[data-testid=accueil-ligne-exercices_a_cloturer]" do |ligne|
        assert_equal administratio_fiscal_year_path(y2024), ligne.first["href"]
        assert_match "Exercices à clôturer", ligne.text
        assert_match "Le plus ancien : 2024 · #{semisto.name}", ligne.text
      end
      # Yggdrasil n'a aucun exercice à clôturer : la ligne disparaît.
      get administratio_overview_path(structure_id: @yggdrasil.id)
      assert_select "[data-testid=accueil-ligne-exercices_a_cloturer]", false
    end
  end
end
