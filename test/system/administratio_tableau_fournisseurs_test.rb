require "application_system_test_case"

# 2026-11-01 (Michael) — le répertoire des fournisseurs : la ligne s'ouvre dans
# le panneau, la fiche de facturation s'y modifie et la ligne suit.
class AdministratioTableauFournisseursSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.find_or_create_by!(user: @user, interface: "administratio", hub: @hub)
    @brico = @hub.contacts.create!(kind: "organisation", organisation_name: "Brico Namur")
    @hub.expenses.create!(name: "Piquets", supplier_contact: @brico, amount_excl_vat_euros: "100", vat_rate: "21",
                          status: "paid", payment_type: "bank_transfer", invoice_date: Date.current)
  end

  test "ouvrir un fournisseur dans le panneau et modifier sa fiche" do
    sign_in_as @user
    visit administratio_fournisseurs_path(annee: "")
    find("[data-testid=fournisseur-open]", text: "Brico Namur").click
    assert_selector "[data-testid=fournisseur-tiroir][open]", wait: ATTENTE_SERVEUR
    find("[data-testid=fournisseur-tiroir-modifier]").click
    assert_selector "[data-testid=fournisseur-edit-form]", wait: ATTENTE_SERVEUR
    js_fill "contact[email]", "compta@brico.exemple.be"
    find("[data-testid=fournisseur-edit-save]").click
    assert_selector "[data-testid=fournisseur-tiroir-saved]", wait: ATTENTE_SERVEUR
    assert_equal "compta@brico.exemple.be", @brico.reload.email
    assert_selector "[data-testid=fournisseurs-table]"
  end
end
