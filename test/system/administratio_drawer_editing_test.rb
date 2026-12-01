require "application_system_test_case"

# 2026-11-01 (Michael) — modifier une dépense ou une recette DANS le panneau
# latéral, sans quitter le tableau : la fiche s'ouvre, « Modifier » y ouvre le
# formulaire, l'enregistrement redessine la rangée et ramène la fiche à jour.
class AdministratioDrawerEditingSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @expense = @hub.expenses.create!(name: "Terreau bio 40L", supplier: "Delbard", amount_excl_vat_euros: "100",
                                     vat_rate: "21", category: "Matériel", status: "processing",
                                     payment_type: "bank_transfer", invoice_date: Date.current - 3,
                                     expense_type: "merchandise")
    @expense.documents.attach(io: File.open(file_fixture("facture.png")), filename: "facture.png", content_type: "image/png")
    @hub.expenses.create!(name: "Sécateurs", supplier: "Wolf", amount_excl_vat_euros: "40", vat_rate: "21",
                          status: "paid", payment_type: "bank_transfer", invoice_date: Date.current - 5)
    @revenue = @hub.revenues.create!(name: "Formation taille", amount_excl_vat_euros: "250", vat_rate: "0",
                                     status: "confirmed", payment_method: "bank_transfer", date: Date.current - 2)
  end

  test "une dépense se modifie dans le panneau et la rangée suit" do
    sign_in_as @user
    visit administratio_expenses_path(filtres: "aucun")
    find("[data-testid=expense-row]", text: "Terreau bio 40L").find("[data-testid=expense-open]").click
    within("[data-testid=expense-detail-modal]") { click_on I18n.t("ui.modifier") }

    assert_selector "[data-testid=expense-edit-drawer]"
    assert_selector "[data-testid=expense-row]", count: 2 # le tableau est toujours là
    assert_selector "[data-testid=expense-edit-justificatif]"
    screenshot_responsive("drawer-edition-1-depense-formulaire")
    # Plus bas : plusieurs taux, ventilation, justificatifs ; la barre reste collée.
    execute_script("document.querySelector('[data-testid=expense-edit-drawer]').scrollTop = 1100")
    find("[data-testid=expense-lines] summary").click
    screenshot_responsive("drawer-edition-1b-depense-formulaire-bas")

    within "[data-testid=expense-edit-drawer]" do
      fill_in "expense[name]", with: "Terreau bio 50L"
      click_on I18n.t("administratio.expenses.save")
    end

    assert_selector "[data-testid=expense-detail-modal] [data-testid=drawer-saved]"
    assert_selector "[data-testid=expense-detail-name]", text: "Terreau bio 50L"
    rangee = find("[data-testid=expense-row][aria-current=true]")
    assert_includes rangee.text, "Terreau bio 50L"
    assert_equal "Terreau bio 50L", @expense.reload.name
    assert_current_path(/piece=#{@expense.id}/)
    screenshot_responsive("drawer-edition-2-depense-enregistree")

    # « Fiche » revient de l'édition sans enregistrer ; × referme.
    within("[data-testid=expense-detail-modal]") { click_on I18n.t("ui.modifier") }
    within("[data-testid=expense-edit-drawer]") { click_on I18n.t("ui.annuler") }
    assert_selector "[data-testid=expense-detail-modal]"
    find("[data-testid=modal-close]").click
    assert_no_selector "dialog.tn-drawer[open]"
  end

  test "un refus reste dans le panneau, une recette se modifie depuis le crayon" do
    sign_in_as @user
    visit administratio_revenues_path(filtres: "aucun")
    assert_selector "[data-testid=revenue-row]", text: "Formation taille"
    # Le crayon n'apparaît qu'au survol (opacité) : un clic programmé suffit ici.
    js_click("[data-testid=revenue-row] [data-testid=edit-revenue]", visible: :all)

    within "[data-testid=revenue-edit-drawer]" do
      fill_in "revenue[name]", with: ""
      click_on I18n.t("administratio.revenues.save")
    end
    # Le navigateur bloque l'envoi (champ requis) ou le serveur refuse : on reste dans le panneau.
    assert_selector "[data-testid=revenue-edit-drawer]"

    within "[data-testid=revenue-edit-drawer]" do
      fill_in "revenue[name]", with: "Formation taille douce"
      click_on I18n.t("administratio.revenues.save")
    end
    assert_selector "[data-testid=revenue-detail-modal] [data-testid=drawer-saved]"
    assert_selector "[data-testid=revenue-row][aria-current=true]", text: "Formation taille douce"
    screenshot_responsive("drawer-edition-3-recette-enregistree")
  end
end
