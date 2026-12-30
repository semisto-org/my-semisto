require "application_system_test_case"

# 2026-10-27 : les factures de vente émises dans Administratif : rendu réel de l'écran React
# (`/app/administration/invoices`) + captures PR. Le formulaire (lignes, ordre, séparateurs, retrait,
# prix TVAC, client), l'émission, l'envoi et le suivi sont prouvés par `Factures.test.tsx` et
# `api_my_administratif_factures_test.rb` ; les anciennes pages v1 y mènent
# (`redirections_react_test.rb`). Le PDF reste servi par Rails.
class AdministratioSalesInvoicesSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @structure = Structure.default_for(@hub)
    @structure.update!(iban: "BE68 5390 0754 7034", address: "Domaine d'Ahinvaux 1\n5530 Yvoir", email: "info@semisto.org",
                       enterprise_number: "0790.631.657", next_invoice_number: 39)
    @client = @hub.contacts.create!(kind: "person", first_name: "Florence", last_name: "Mertens", email: "florence@exemple.org",
                                    street: "Rue des Saules 4", postal_code: "4000", city: "Liège")
    @invoice = @hub.sales_invoices.new(structure: @structure, contact: @client, title: "Conception de votre jardin-forêt : solde de 50 %")
    @invoice.lines.build(description: "Conception du jardin-forêt (solde)", quantity: 1, unit_price_euros: "1483,50", vat_rate: "21")
    @invoice.save!
  end

  test "la liste et la fiche d'un brouillon, puis la fiche de la facture émise" do
    sign_in_as @user
    visit "/app/administration/invoices"
    assert_text "Conception de votre jardin-forêt"
    screenshot_responsive("factures-4-liste")

    visit administratio_sales_invoice_path(@invoice)
    assert_current_path(/\/app\/administration\/invoices\?record=#{@invoice.id}/)
    assert_text "Conception du jardin-forêt (solde)"
    screenshot_responsive("factures-2-fiche-brouillon")

    @invoice.issue!(@user)
    visit "/app/administration/invoices?record=#{@invoice.id}"
    assert_text "Facture 39"
    screenshot_responsive("factures-3-emise")
  end
end
