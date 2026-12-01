require "application_system_test_case"

# 2026-10-21 — l'édition EN LIGNE des listes Dépenses / Recettes, au navigateur :
# le clic dans une cellule éditable ouvre le contrôle (pas le panneau), Entrée ou
# un choix enregistrent, Échap annule ; au téléphone, la rangée ouvre la fiche.
class AdministratioEditionEnLigneSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @pole = @hub.poles.create!(label: "Academy", canonical_key: "academy", position: 0, enabled: true)
    @ex = @hub.expenses.create!(name: "Terreau bio 40L", supplier: "Delbard", amount_excl_vat_euros: "100",
                                vat_rate: "21", category: "Matériel", status: "processing",
                                payment_type: "bank_transfer", invoice_date: Date.current - 3, expense_type: "merchandise")
    @rev = @hub.revenues.create!(name: "Formation greffe", amount_excl_vat_euros: "300", vat_rate: "0",
                                 status: "confirmed", payment_method: "bank_transfer", date: Date.current - 2)
    sign_in_as @user
    page.driver.browser.manage.window.resize_to(1440, 900)
  end

  test "catégorie : le clic ouvre le champ, pas le panneau ; Entrée enregistre ; Échap annule" do
    visit administratio_expenses_path
    find("[data-testid=expense-cell-category]").click
    assert_no_selector "dialog.tn-drawer[open]"
    capture("administratio-edition-categorie-ouverte")
    within("[data-testid=expense-cell-category]") { find("input[name=value]").fill_in(with: "Outillage").send_keys(:enter) }
    assert_selector "[data-testid=expense-cell-category] [data-testid=cellule-enregistree]", visible: :all
    capture("administratio-edition-categorie-enregistree")
    assert_selector "[data-testid=expense-cell-category]", text: "Outillage"
    assert_equal "Outillage", @ex.reload.category
    assert_no_selector "dialog.tn-drawer[open]"

    find("[data-testid=expense-cell-category]").click
    within("[data-testid=expense-cell-category]") { find("input[name=value]").fill_in(with: "Rien").send_keys(:escape) }
    assert_selector "[data-testid=expense-cell-category]", text: "Outillage"
    assert_equal "Outillage", @ex.reload.category
  end

  test "statut : un choix dans la liste enregistre ; le reste de la rangée ouvre toujours la fiche" do
    visit administratio_expenses_path
    find("[data-testid=expense-cell-status]").click
    within("[data-testid=expense-cell-status]") { find("select[name=value]").select("Payée") }
    assert_selector "[data-testid=expense-cell-status] [data-testid=cellule-enregistree]", visible: :all
    assert_equal "paid", @ex.reload.status
    find("[data-testid=expense-row]").find("td", match: :first).click
    assert_selector "dialog.tn-drawer[open]"
  end

  test "recette : le pôle se choisit et le liseré suit" do
    visit administratio_revenues_path
    assert_no_selector "tr[data-pole-liseret]"
    find("[data-testid=revenue-cell-pole]").click
    within("[data-testid=revenue-cell-pole]") { find("select[name=value]").select("Academy") }
    assert_selector "tr[data-pole-liseret]"
    assert_equal @pole, @rev.reload.pole
    screenshot_responsive("administratio-recettes-edition-en-ligne")
  end

  test "dépense : les pôles se cochent et s'enregistrent en quittant la liste" do
    [ [ "Design Lab", "design_lab" ], [ "Nursery", "nursery" ], [ "In Situ", "in_situ" ] ].each_with_index do |(label, cle), i|
      @hub.poles.create!(label: label, canonical_key: cle, position: i + 1, enabled: true)
    end
    visit administratio_expenses_path
    find("[data-testid=expense-cell-poles]").click
    within("[data-testid=expense-cell-poles]") { find("label", text: "Academy").click }
    capture("administratio-edition-poles")
    find("h1").click # quitter la cellule
    assert_selector "[data-testid=expense-cell-poles] [data-testid=expense-pole]", text: "Academy"
    assert_equal [ @pole ], @ex.reload.poles.to_a
  end

  test "refusée par le serveur : le message sous la cellule, le champ rouvert avec la valeur refusée" do
    visit administratio_revenues_path
    find("[data-testid=revenue-cell-status]").click
    within("[data-testid=revenue-cell-status]") do
      # Une valeur que l'interface ne propose jamais : seul moyen de faire parler le serveur.
      execute_script("arguments[0].add(new Option('Inconnu', 'n_importe_quoi'))", find("select[name=value]"))
      find("select[name=value]").select("Inconnu")
    end
    assert_selector "[data-testid=revenue-cell-status] [data-testid=cellule-erreur]"
    assert_selector "[data-testid=revenue-cell-status] select.tn-cellule-controle-erreur"
    assert_equal "confirmed", @rev.reload.status
    capture("administratio-edition-erreur")
  end

  test "exercice clôturé : la catégorie est verrouillée, le clic ouvre la fiche ; une cellule vide se survole" do
    structure = @hub.structures.find_by(default: true) || @hub.structures.create!(name: "Semisto", vat_regime: "normal", default: true)
    @ex.update_columns(invoice_date: Date.new(2025, 6, 1), structure_id: structure.id)
    @hub.fiscal_years.create!(structure: structure, starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31))
        .update_columns(status: "closed")
    # La liste est bornée par l'exercice choisi (#1624), l'année en cours par
    # défaut : on se place sur 2025 pour y voir la pièce de l'exercice clos.
    visit administratio_expenses_path(exercice: 2025)
    find("[data-testid=expense-cell-category][data-verrouillee=true]").hover
    capture("administratio-edition-verrouillee")
    find("[data-testid=expense-cell-payment-date] .tn-cellule").hover
    capture("administratio-edition-survol-vide")
    find("[data-testid=expense-cell-category]").click
    assert_selector "dialog.tn-drawer[open]"
  end

  test "au téléphone, toucher une cellule éditable ouvre la fiche" do
    en_mobile do
      visit administratio_expenses_path
      find("[data-testid=expense-cell-category]").click
      assert_selector "dialog.tn-drawer[open]"
      assert_no_selector "[data-testid=expense-cell-category] input[name=value]", visible: true
    end
  end

  # 2026-11-01 (Michael) : le client se cherche et se choisit dans la cellule.
  test "recette : le client se cherche parmi les contacts et s'enregistre au choix" do
    client = @hub.contacts.create!(kind: "organisation", organisation_name: "Commune d'Yvoir")
    visit administratio_revenues_path
    find("[data-testid=revenue-cell-contact]").click
    assert_no_selector "dialog.tn-drawer[open]"
    within("[data-testid=revenue-cell-contact]") do
      find("[data-testid=contact-picker-input]").fill_in(with: "yvo")
      assert_selector "[data-testid=contact-picker-option]", text: "Commune d'Yvoir"
    end
    capture("administratio-edition-client-recherche")
    within("[data-testid=revenue-cell-contact]") { find("[data-testid=contact-picker-option]", text: "Commune d'Yvoir").click }
    assert_selector "[data-testid=revenue-cell-contact] [data-testid=cellule-enregistree]", visible: :all
    assert_selector "[data-testid=revenue-client-name]", text: "Commune d'Yvoir"
    assert_equal client, @rev.reload.contact
    assert_no_selector "dialog.tn-drawer[open]"
    capture("administratio-edition-client-enregistre")
  end

  test "dépense : le fournisseur se choisit au clavier (Entrée prend le premier résultat)" do
    fournisseur = @hub.contacts.create!(kind: "organisation", organisation_name: "Pépinière Delbard")
    visit administratio_expenses_path
    find("[data-testid=expense-cell-supplier]").click
    within("[data-testid=expense-cell-supplier]") do
      input = find("[data-testid=contact-picker-input]")
      input.fill_in(with: "Pépi")
      assert_selector "[data-testid=contact-picker-option]", text: "Pépinière Delbard"
      input.send_keys(:enter)
    end
    assert_selector "[data-testid=expense-supplier-name]", text: "Pépinière Delbard"
    assert_equal fournisseur, @ex.reload.supplier_contact
  end

  test "le libellé tronqué se lit en entier au survol" do
    @rev.update!(name: "Formation greffe de fruitiers à Yvoir, session d'automne avec visite du verger conservatoire et atelier de taille")
    visit administratio_revenues_path
    find("[data-testid=revenue-name]").hover
    assert_selector "[data-testid=infobulle]", text: "atelier de taille", visible: true
    capture("administratio-recettes-infobulle-libelle")
    # Un libellé VRAIMENT court : depuis la grille façon Airtable (#1791), la
    # colonne Libellé est étroite et « Terreau bio 40L » y est déjà tronqué,
    # donc à bon droit infobullé.
    @ex.update!(name: "Sac")
    visit administratio_expenses_path
    find("[data-testid=expense-name]").hover # libellé court : rien ne s'affiche
    assert_no_selector "[data-testid=infobulle]", visible: true
  end

  private

  def capture(nom)
    page.save_screenshot(Rails.root.join("tmp", "screenshots", "#{nom}.png").to_s)
  end
end
