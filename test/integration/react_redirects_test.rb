require "test_helper"
require_relative "../test_helpers/coda_test_helper"

# Les pages v1 d'Academio, de Contacto, d'Administratio et du Compte dont l'écran React existe
# redirigent vers lui (`ReactRedirect`). Ce test parcourt la liste :
#
#   · chaque ligne : la route v1, le chemin React attendu, paramètres emportés ;
#   · la table et ce test ne se perdent pas de vue (une entrée de la table sans
#     ligne ici échoue) ;
#   · les droits tiennent : sans grant, le refus de la lentille et jamais une
#     redirection ; un id inconnu ou d'un autre hub reste un 404, jamais une
#     redirection qui dirait qu'il existe ;
#   · ce qui doit rester en v1 y reste (écritures, pages que l'écran React renvoie
#     lui-même vers la v1, « nouveau » du carnet).
class ReactRedirectsTest < ActionDispatch::IntegrationTest
  include CodaTestHelper

  setup do
    @user = users(:one) # admin de Wallonie
    @hub = hubs(:wallonie)
    @other_hub = hubs(:catalunya)
    sign_in_as @user
    post switch_hub_path(@hub)
    %w[academio contacto administratio].each { |i| InterfaceGrant.create!(user: @user, interface: i, hub: @hub) }

    @type = @hub.training_types.create!(name: "Stage d'initiation")
    @venue = @hub.training_locations.create!(name: "Naninne")
    @promo_code = @hub.promo_codes.create!(code: "FOCUS790", discount_kind: "percent", percent_off: 10)
    @idea = @hub.idea_notes.create!(title: "Atelier greffe")
    @slot = @hub.experience_slots.create!(training_type: @hub.training_types.create!(name: "Experience", experience: true),
                                          date: Date.new(2027, 2, 13), start_time: "09:30", end_time: "15:30")
    @contact = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Exemple", email: "lea@exemple.org")
    @contact.file_in_academy!
    @structure = Structure.default_for(@hub)
    @import = coda_import_for(@hub)
    @expense = @hub.expenses.create!(name: "Terreau", amount_excl_vat_euros: "10", vat_rate: "0", status: "processing",
                                     payment_type: "bank_transfer", invoice_date: Date.current)
    @revenue = @hub.revenues.create!(name: "Formation", amount_excl_vat_euros: "10", vat_rate: "0", status: "confirmed",
                                     payment_method: "bank_transfer", date: Date.current)
    @pole = @hub.poles.create!(label: "Design Lab", enabled: true)
    @meeting_type = @hub.meeting_types.create!(name: "Comité")
    @folder = @hub.folders.create!(name: "Jardins partagés")
    @list_template = @hub.todolist_templates.create!(name: "Plantation", creator: @user)
    @peppol_invoice = @hub.billit_invoices.create!(billit_order_id: "771", direction: "cost", counterparty: "UNDO SRL BV", total_incl_vat_cents: 1399)
    @product = @hub.shop_products.create!(name: "Pommier", price_euros: "40", vat_rate: "6", stock_quantity: 10)
    @sale = @hub.shop_sales.create!(sold_at: Date.current, payment_method: "bank_card",
                                     items_attributes: [ { shop_product_id: @product.id, quantity: 1 } ])
    @assembly = @hub.general_assemblies.create!(held_on: Date.current, title: "AG ordinaire")
    # Un membre sans compte, avec une cotisation à régler : les pages de geste de son tiroir (type, cotisation, registre, adresses).
    @membership = MemberEnrollment.enroll!(hub: @hub, email: "carla@exemple.org", name: "Carla Exemple", membership_type: "adherent")
    @membership.membership_fees.create!(hub: @hub, starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 12, 31),
                                      amount_cents: 2000, source: "paid_online", status: "pending")
    @fiscal_year = @hub.fiscal_years.create!(structure: @structure, starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31))
    @supplier = @hub.contacts.create!(kind: "organisation", organisation_name: "Pépinière Exemple")
    @cash_register = CashAccount.cash_register_for(@hub)
    @transaction = @cash_register.transactions.create!(date: Date.current, amount_euros: "10", direction: "out", counterpart: "Loxam")
    @year = Date.current.year
    @subsidy = @hub.subsidies.create!(structure: @structure, title: "Haies 2026", funder_name: "SPW", status: "granted", granted_cents: 5_000_00)
    @invoice = @hub.sales_invoices.create!(structure: @structure, title: "Taille d'hiver",
                                           lines_attributes: [ { description: "Journée", quantity: 1, unit_price_euros: "100,00", vat_rate: "21" } ])
    @note_km = @hub.mileage_claims.create!(user: users(:two), kilometers: 40, period: "01-03/2026", structure: @structure)
    @approved_mileage_note = @hub.mileage_claims.create!(user: users(:two), kilometers: 20, period: "04-06/2026", structure: @structure)
    @approved_mileage_note.approve!(by: @user)
    @an = Date.current.year
  end

  # [clé de la table, route v1, chemin React attendu]
  def rows
    [
      [ "academio/home#index", academio_root_path, "/app/academy" ],
      [ "academio/activities#index", academio_activities_path(debut: "2027-03"), "/app/academy?start=2027-03" ],
      [ "academio/activities#show", academio_activity_path(@type), "/app/academy/types/#{@type.id}/sessions" ],
      [ "academio/activities#new", new_academio_activity_path(training_type_id: @type.id), "/app/academy/sessions/new?type=#{@type.id}" ],
      [ "academio/reporting#show", academio_reporting_path, "/app/academy/reporting/occupancy" ],
      [ "academio/finances#show", academio_finances_path, "/app/academy/reporting/finances" ],
      [ "academio/locations#index", academio_locations_path, "/app/academy/directory/venues" ],
      [ "academio/locations#edit", edit_academio_location_path(@venue), "/app/academy/directory/venues/#{@venue.id}/edit" ],
      [ "academio/types#index", academio_types_path, "/app/academy/types" ],
      [ "academio/types#new", new_academio_type_path, "/app/academy/types/new" ],
      [ "academio/types#edit", edit_academio_type_path(@type), "/app/academy/types/#{@type.id}" ],
      [ "academio/tasks#index", academio_tasks_path(filtre: "miennes"), "/app/academy/tasks?filter=mine" ],
      [ "academio/promo_codes#index", academio_promo_codes_path, "/app/academy/settings/promo-codes" ],
      [ "academio/promo_codes#edit", edit_academio_promo_code_path(@promo_code), "/app/academy/settings/promo-codes/#{@promo_code.id}" ],
      [ "academio/ideas#edit", edit_academio_idea_path(@idea), "/app/academy/ideas/#{@idea.id}" ],
      [ "academio/ideas#index", academio_ideas_path(q: "serre", category: "Eau", tag: "mare"), "/app/academy/ideas?category=Eau&q=serre&tag=mare" ],
      [ "academio/experience_slots#index", academio_experience_slots_path(year: 2027), "/app/academy/experience?year=2027" ],
      [ "academio/experience_slots#edit", edit_academio_experience_slot_path(@slot), "/app/academy/experience/#{@slot.id}" ],
      [ "academio/experience_trainers#index", academio_experience_trainers_path, "/app/academy/experience/trainers" ],
      [ "academio/experience_agreements#show", academio_experience_agreement_path, "/app/academy/experience/convention" ],
      [ "academio/experience_share_rules#index", academio_experience_share_rules_path, "/app/academy/experience/share-rules" ],
      [ "academio/experience_conversations#index", academio_experience_conversations_path, "/app/academy/experience/messages" ],
      [ "academio/contacts#index", academio_contacts_path(q: "lea", tag_id: 3, page: 2), "/app/academy/directory/network?page=2&q=lea&tag_id=3" ],
      [ "academio/contacts#show", academio_contact_path(@contact), "/app/academy/contacts/#{@contact.id}" ],
      [ "academio/contacts#new", new_academio_contact_path(role: "facilitator"), "/app/academy/contacts/new?role=facilitator" ],
      [ "academio/contacts#edit", edit_academio_contact_path(@contact), "/app/academy/contacts/#{@contact.id}/edit" ],
      # `step` et `new` (l'étape ouverte dans le panneau v1) ne s'emportent pas : l'éditeur React ouvre ses formulaires lui-même.
      [ "academio/workflows#show", academio_type_workflow_path(@type, step: 3, new: "before"), "/app/academy/types/#{@type.id}/workflow" ],
      [ "academio/participants#index", academio_participants_path(type_id: @type.id, session_id: 5, q: "lou"),
        "/app/academy/directory?q=lou&session_id=5&type_id=#{@type.id}" ],
      [ "academio/facilitators#index", academio_facilitators_path(q: "lou"), "/app/academy/directory/trainers?q=lou" ],
      [ "academio/venues#index", academio_venues_path, "/app/academy/directory/venues" ],
      [ "contacto/home#index", contacto_root_path, "/app/contacts" ],
      [ "contacto/contacts#index", contacto_contacts_path(q: "lea", type: "organisation", tag_id: 4, portal: "on", sort: "nom", dir: "desc", page: 2),
        "/app/contacts?access=on&direction=desc&page=2&q=lea&sort=name&tag_id=4&type=organisation" ],
      [ "contacto/contacts#show", contacto_contact_path(@contact), "/app/contacts/#{@contact.id}" ],
      [ "contacto/contacts#new", new_contacto_contact_path(kind: "organisation"), "/app/contacts/new?kind=organisation" ],
      [ "contacto/merges#new", new_contacto_merge_path(contact_id: @contact.id, q: "lea"), "/app/contacts/merge?contact_id=#{@contact.id}&q=lea" ],
      [ "contacto/duplicates#index", contacto_doublons_path, "/app/contacts/duplicates" ],
      [ "administratio/budgets#show", administratio_budget_path(structure_id: @structure.id, year: Date.current.year),
        "/app/administration/budget?structure_id=#{@structure.id}&year=#{Date.current.year}" ],
      [ "administratio/coda_imports#index", administratio_coda_imports_path, "/app/administration/coda" ],
      [ "administratio/coda_imports#show", administratio_coda_import_path(@import), "/app/administration/coda?import=#{@import.id}" ],
      [ "administratio/volunteers#index", administratio_volunteers_path(exercice: 2025), "/app/administration/volunteers?fiscal_year=2025" ],
      [ "administratio/structures#index", administratio_structures_path, "/app/administration/structures" ],
      [ "administratio/finance_categories#index", administratio_finance_categories_path, "/app/administration/categories" ],
      [ "administratio/expenses#index", administratio_expenses_path(status: "paid", q: "terreau", quarter: "2026-T4", pole_id: "aucun", exercice: 2026,
                                                                      project_id: 3, justificatif: "manquant", montant_min: "10", montant_max: "50", page: 2),
        "/app/administration/expenses?amount_max=50&amount_min=10&fiscal_year=2026&pole_id=none&project_id=3&q=terreau&quarter=2026-T4&receipt=missing&status=paid" ],
      [ "administratio/expenses#show", administratio_expense_path(@expense), "/app/administration/expenses?record=#{@expense.id}" ],
      [ "administratio/revenues#index", administratio_revenues_path(status: "received", q: "formation", filtres: "aucun"),
        "/app/administration/revenues?filters=none&q=formation&status=received" ],
      [ "administratio/revenues#show", administratio_revenue_path(@revenue), "/app/administration/revenues?record=#{@revenue.id}" ],
      [ "administratio/membership_fee_rates#index", administratio_membership_fee_rates_path, "/app/administration/members/fee-scale" ],
      [ "administratio/general_assemblies#index", administratio_general_assemblies_path(structure_id: @structure.id, exercice: 2025),
        "/app/administration/assemblies?fiscal_year=2025&structure_id=#{@structure.id}" ],
      [ "administratio/general_assemblies#new", new_administratio_general_assembly_path(structure_id: @structure.id),
        "/app/administration/assemblies?record=new&structure_id=#{@structure.id}" ],
      [ "administratio/invoice_email_templates#index", administratio_invoice_emails_path, "/app/administration/invoice-templates" ],
      [ "administratio/invoice_email_templates#edit", administratio_edit_invoice_email_path(@structure, @pole),
        "/app/administration/invoice-templates?pole=#{@pole.id}&structure=#{@structure.id}" ],
      [ "administratio/peppol_invoices#index", administratio_peppol_invoices_path(facture: @peppol_invoice.id),
        "/app/administration/peppol?invoice=#{@peppol_invoice.id}" ],
      [ "administratio/products#index", administratio_products_path(piece: @product.id), "/app/administration/products?record=#{@product.id}" ],
      [ "administratio/sales#index", administratio_sales_path(exercice: "tous", piece: @sale.id),
        "/app/administration/sales?fiscal_year=all&record=#{@sale.id}" ],
      [ "administratio/sales#show", administratio_sale_path(@sale), "/app/administration/sales?record=#{@sale.id}" ],
      # La page d'un fournisseur : le tiroir de l'écran Fournisseurs. `year` devient `fiscal_year` ; vide (« toutes les années »),
      # `fiscal_year=tous` ; absent, l'exercice retenu en session (testé à part, car il dépend des lignes qui précèdent).
      [ "administratio/suppliers#show", administratio_supplier_path(@supplier, annee: Date.current.year),
        "/app/administration/suppliers?contact=#{@supplier.id}&fiscal_year=#{Date.current.year}" ],
      [ "administratio/suppliers#by_name", by_name_administratio_suppliers_path(nom: " Papeterie  Exemple ", annee: 2025, structure_id: @structure.id),
        "/app/administration/suppliers?fiscal_year=2025&name=Papeterie+Exemple&structure_id=#{@structure.id}" ],
      # La liste des Fournisseurs : `year` devient `fiscal_year`, `record` devient `contact`, les rôles se croisent avec ceux du répertoire
      # (`inconnu` tombe), le tri inconnu et la page (qui n'existe plus) ne s'emportent pas.
      [ "administratio/suppliers#index", administratio_suppliers_path(annee: 2025, q: "pepiniere", roles: %w[client les_deux inconnu], tri: "depenses", direction: "asc",
                                                                         structure_id: @structure.id, piece: @supplier.id, page: 2),
        "/app/administration/suppliers?contact=#{@supplier.id}&direction=asc&fiscal_year=2025&q=pepiniere&sort=expenses&structure_id=#{@structure.id}&roles%5B%5D=client&roles%5B%5D=both" ],
      # La caisse : la structure et l'exercice sont ceux que la garde retient.
      [ "administratio/cash#show", administratio_cash_register_path(exercice: 2026, structure_id: @structure.id),
        "/app/administration/cash?fiscal_year=2026&structure_id=#{@structure.id}" ],
      # La liste des Membres : filtres de la v1 et membre ouvert (`record`) ; `page` n'existe plus (plus de pagination).
      [ "administratio/members#index", administratio_members_path(membership_type: "effectif", fee_status: "pending", structure_id: @structure.id,
                                                                  piece: member_enrollments(:one_wallonie).id, page: 2),
        "/app/administration/members?fee_status=pending&membership_type=effectif&record=#{member_enrollments(:one_wallonie).id}&structure_id=#{@structure.id}" ],
      [ "administratio/members#new", new_administratio_member_path, "/app/administration/members?record=new" ],
      # Les gestes d'un membre sont ceux de son tiroir ; la promotion de contacts est une page React ; le comptoir (vente,
      # produit), l'AG et le barème ouvrent le tiroir ou le formulaire de leur liste.
      [ "administratio/members#edit_type", edit_type_administratio_member_path(@membership), "/app/administration/members?intent=type&record=#{@membership.id}" ],
      [ "administratio/members#edit_fee", edit_fee_administratio_member_path(@membership), "/app/administration/members?intent=pay&record=#{@membership.id}" ],
      [ "administratio/members#edit_registry", edit_registry_administratio_member_path(@membership), "/app/administration/members?intent=registry&record=#{@membership.id}" ],
      [ "administratio/members#edit_emails", edit_emails_administratio_member_path(@membership), "/app/administration/members?intent=addresses&record=#{@membership.id}" ],
      [ "administratio/members#from_contacts", from_contacts_administratio_members_path, "/app/administration/members/promote" ],
      [ "administratio/membership_fee_rates#new", new_administratio_membership_fee_rate_path, "/app/administration/members/fee-scale?new=1" ],
      [ "administratio/sales#new", new_administratio_sale_path, "/app/administration/sales?record=new" ],
      [ "administratio/sales#edit", edit_administratio_sale_path(@sale), "/app/administration/sales?mode=edit&record=#{@sale.id}" ],
      [ "administratio/products#new", new_administratio_product_path, "/app/administration/products?record=new" ],
      [ "administratio/products#edit", edit_administratio_product_path(@product), "/app/administration/products?record=#{@product.id}" ],
      [ "administratio/general_assemblies#edit", edit_administratio_general_assembly_path(@assembly),
        "/app/administration/assemblies?record=#{@assembly.id}&structure_id=#{@structure.id}" ],
      [ "administratio/fiscal_years#show", administratio_fiscal_year_path(@fiscal_year),
        "/app/administration/fiscal-years?record=#{@fiscal_year.id}&structure_id=#{@structure.id}" ],
      [ "administratio/fiscal_years#annex", annexe_administratio_fiscal_year_path(@fiscal_year),
        "/app/administration/fiscal-years?mode=annex&record=#{@fiscal_year.id}&structure_id=#{@structure.id}" ],
      # Le reste d'Administratif : Exercices (la liste), Échéancier, Subsides, Factures de vente, Frais km. La structure est celle que
      # la garde retient, l'exercice celui de la session ; la pièce ouverte une pièce du hub.
      [ "administratio/fiscal_years#index", administratio_fiscal_years_path(structure_id: @structure.id),
        "/app/administration/fiscal-years?structure_id=#{@structure.id}" ],
      [ "administratio/deadlines#index", administratio_deadlines_path(structure_id: @structure.id, year: @an),
        "/app/administration/deadlines?fiscal_year=#{@an}&structure_id=#{@structure.id}" ],
      [ "administratio/subsidies#index", administratio_subsidies_path(piece: @subsidy.id),
        "/app/administration/subsidies?record=#{@subsidy.id}&structure_id=#{@structure.id}" ],
      [ "administratio/subsidies#show", administratio_subsidy_path(@subsidy),
        "/app/administration/subsidies?record=#{@subsidy.id}&structure_id=#{@structure.id}" ],
      [ "administratio/subsidies#new", new_administratio_subsidy_path(structure_id: @structure.id),
        "/app/administration/subsidies?record=new&structure_id=#{@structure.id}" ],
      [ "administratio/subsidies#edit", edit_administratio_subsidy_path(@subsidy),
        "/app/administration/subsidies?mode=edit&record=#{@subsidy.id}&structure_id=#{@structure.id}" ],
      [ "administratio/sales_invoices#index", administratio_sales_invoices_path(status: "draft", q: "taille", piece: @invoice.id),
        "/app/administration/invoices?q=taille&record=#{@invoice.id}&status=draft" ],
      [ "administratio/sales_invoices#show", administratio_sales_invoice_path(@invoice), "/app/administration/invoices?record=#{@invoice.id}" ],
      [ "administratio/sales_invoices#new", new_administratio_sales_invoice_path(revenue_id: @revenue.id),
        "/app/administration/invoices?record=new&revenue=#{@revenue.id}" ],
      [ "administratio/sales_invoices#edit", edit_administratio_sales_invoice_path(@invoice),
        "/app/administration/invoices?mode=edit&record=#{@invoice.id}" ],
      [ "administratio/mileage_claims#index", administratio_mileage_claims_path(status: "approved", exercice: @an, piece: @approved_mileage_note.id),
        "/app/administration/mileage?fiscal_year=#{@an}&record=#{@approved_mileage_note.id}&status=approved" ],
      [ "administratio/mileage_claims#show", administratio_mileage_claim_path(@note_km), "/app/administration/mileage?record=#{@note_km.id}" ],
      [ "administratio/mileage_claims#edit", edit_administratio_mileage_claim_path(@note_km),
        "/app/administration/mileage?intent=correct&record=#{@note_km.id}" ],
      [ "administratio/mileage_claims#pay", pay_administratio_mileage_claim_path(@approved_mileage_note),
        "/app/administration/mileage?intent=pay&record=#{@approved_mileage_note.id}" ],
      # La page TVA d'un trimestre : structure, exercice et trimestre sont ceux que la garde retient ; l'onglet des pièces et le filtre
      # « À corriger » sont ceux de la v1.
      [ "administratio/vat#show", administratio_vat_path(quarter: "2026-T3", exercice: 2026, structure_id: @structure.id, tab: "recettes", to_fix: "1"),
        "/app/administration/vat?fiscal_year=2026&quarter=2026-T3&structure_id=#{@structure.id}&tab=revenues&to_fix=1" ],
      [ "administratio/vat#listing", listing_administratio_vat_path(structure_id: @structure.id, year: 2025),
        "/app/administration/vat/listing?structure_id=#{@structure.id}&year=2025" ],
      # Rapprochement, Mouvements et formulaires des pièces : compte, mouvement et exercice sont ceux que la garde retient.
      [ "administratio/reconciliation#show", administratio_reconciliation_path(vue: "ecartes", q: "loxam", account: @cash_register.id, direction: "out", month: "2026-03", page: 2, tx: @transaction.id, exercice: @year),
        "/app/administration/reconciliation?account=#{@cash_register.id}&direction=out&fiscal_year=#{@year}&month=2026-03&page=2&q=loxam&record=#{@transaction.id}&status=ignored" ],
      [ "administratio/transactions#index", administratio_transactions_path(status: "ignored", q: "loxam", cash_account_id: @cash_register.id, piece: @transaction.id),
        "/app/administration/transactions?cash_account_id=#{@cash_register.id}&fiscal_year=#{@year}&q=loxam&record=#{@transaction.id}&status=ignored" ],
      [ "administratio/transactions#show", administratio_transaction_path(@transaction), "/app/administration/transactions?record=#{@transaction.id}" ],
      [ "administratio/transactions#new", new_administratio_transaction_path, "/app/administration/transactions?record=new" ],
      [ "administratio/transactions#edit", edit_administratio_transaction_path(@transaction), "/app/administration/transactions?record=#{@transaction.id}" ],
      [ "administratio/expenses#new", new_administratio_expense_path(duplicate: @expense.id, from_transaction: @transaction.id,
                                                                     return_to: "/administratio/reconciliation?q=loxam&following=#{@transaction.id}"),
        "/app/administration/expenses?duplicate=#{@expense.id}&from=#{@transaction.id}&record=new&return_to=%2Fadministration%2Freconciliation%3Fq%3Dloxam%26record%3D#{@transaction.id}" ],
      [ "administratio/expenses#edit", edit_administratio_expense_path(@expense), "/app/administration/expenses?mode=edit&record=#{@expense.id}" ],
      [ "administratio/revenues#new", new_administratio_revenue_path(duplicate: @revenue.id), "/app/administration/revenues?duplicate=#{@revenue.id}&record=new" ],
      [ "administratio/revenues#edit", edit_administratio_revenue_path(@revenue), "/app/administration/revenues?mode=edit&record=#{@revenue.id}" ],
      [ "account#show", account_path, "/app/account" ],
      [ "account#password", password_account_path, "/app/account/password" ],
      [ "account#language", language_account_path, "/app/account/language" ],
      [ "account#preferences", preferences_account_path, "/app/account/preferences" ],
      [ "account#notifications", notifications_account_path, "/app/account/notifications" ],
      [ "account#api_tokens", api_tokens_account_path, "/app/account/api_tokens" ]
    ]
  end

  # [clé de la table, route v1, chemin React attendu] : les Réglages du hub (admins du hub).
  def settings_rows
    [
      [ "hub_settings/poles#index", hub_settings_poles_path, "/app/hub/settings/poles" ],
      [ "hub_settings/message_categories#index", hub_settings_message_categories_path, "/app/hub/settings/message-categories" ],
      [ "hub_settings/exports#index", hub_settings_exports_path, "/app/hub/settings/exports" ],
      [ "hub_settings/email_deliveries#index", hub_settings_email_deliveries_path(q: "lou", kind: "sign_in", status: "sent", page: 2),
        "/app/hub/settings/emails?kind=sign_in&page=2&q=lou&status=sent" ],
      [ "hub_settings/marketplace#show", hub_settings_marketplace_path, "/app/hub/settings/marketplace" ],
      [ "hub_settings/notebooks#index", hub_settings_notebooks_path, "/app/hub/settings/notebooks" ],
      [ "hub_settings/notebook_team#show", hub_settings_notebook_team_path, "/app/hub/settings/notebook-team" ],
      [ "hub_settings/notebook_requests#index", hub_settings_notebook_requests_path, "/app/hub/settings/notebook-requests" ],
      [ "hub_settings/fiscality#show", hub_settings_fiscality_path, "/app/hub/settings/taxes" ],
      [ "hub_settings/finances#show", hub_settings_finances_path, "/app/hub/settings/finances" ],
      [ "hub_settings/welcome_screen#show", hub_settings_welcome_screen_path, "/app/hub/settings/welcome-screen" ],
      [ "hub_settings/google_calendar#index", hub_settings_google_calendar_path, "/app/hub/settings/google-calendar" ],
      [ "hub_settings/api_tokens#index", hub_settings_api_tokens_path, "/app/hub/settings/api-tokens" ],
      # Lot 3 : l'organisation du hub, Nova, Semos et les congés scolaires.
      [ "hub_settings/groups#index", hub_settings_groups_path, "/app/hub/settings/groups" ],
      [ "hub_settings/tools#index", hub_settings_tools_path, "/app/hub/settings/tools" ],
      [ "hub_settings/projects#index", hub_settings_projects_path, "/app/hub/settings/projects" ],
      [ "hub_settings/school_holidays#index", hub_settings_school_holidays_path, "/app/school-holidays" ],
      [ "hub_settings/meeting_types#index", hub_settings_meeting_types_path, "/app/hub/settings/meeting-types" ],
      [ "hub_settings/meeting_types#show", hub_settings_meeting_type_path(@meeting_type), "/app/hub/settings/meeting-types" ],
      [ "hub_settings/nova_skills#index", hub_settings_nova_skills_path, "/app/hub/settings/nova" ],
      [ "hub_settings/nova_skill_repos#index", hub_settings_nova_skill_repos_path, "/app/hub/settings/nova" ],
      [ "hub_settings/semos_outlets#index", hub_settings_semos_outlets_path, "/app/hub/settings/semos-outlets" ],
      # Personnes et rôles : la liste, et l'étape « dans quels projets ? » (`?assign=`, les membres du hub seulement).
      [ "hub_settings/people#index", hub_settings_people_path, "/app/hub/settings/people" ],
      [ "hub_settings/invitation_assignments#new", new_hub_settings_invitation_assignment_path(user_ids: [ users(:two).id ]),
        "/app/hub/settings/people?assign=#{users(:two).id}" ],
      # Gestes isolés : la bibliothèque des modèles de liste.
      [ "hub_settings/todolist_templates#index", hub_settings_todolist_templates_path, "/app/hub/settings/list-templates" ],
      [ "hub_settings/todolist_templates#show", hub_settings_todolist_template_path(@list_template), "/app/hub/settings/list-templates" ]
    ]
  end

  # [clé de la table, route v1, chemin React attendu] : les pages hors Réglages du hub (gardes propres).
  def action_rows
    [
      [ "meeting_types#show", meeting_type_path(@meeting_type), "/app/meetings/types/#{@meeting_type.id}" ],
      [ "folders#show", folder_path(@folder), "/app/projects/folders/#{@folder.id}?hub=#{@hub.id}" ],
      # « Nouveau projet » : le type (`kind`) devient `type`, le hub est celui de la garde. L'annuaire est la vue « Tous les projets ».
      [ "projects#new", new_project_path(kind: "design"), "/app/projects/new?hub=#{@hub.id}&type=design" ],
      [ "projects#directory", projects_directory_path, "/app/projects?view=all" ],
      # L'accueil des projets : `/projects`. La racine (même action) ouvre l'accueil de l'app, voir le test dédié.
      [ "projects#index", projects_path, "/app/projects" ]
    ]
  end

  test "chaque page v1 des Réglages du hub redirige vers son écran React, en gardant ses filtres" do
    settings_rows.each do |key, v1, react|
      get v1
      assert_redirected_to react, "#{key} (#{v1})"
    end
  end

  test "Réglages du hub : sans être admin du hub courant, le refus reste un refus (jamais l'écran React)" do
    other = users(:two) # membre de Wallonie ; admin de Catalunya : ce droit ne vaut pas ici
    Membership.find_or_create_by!(user: other, hub: @other_hub) { |m| m.role = "admin" }
    sign_out
    sign_in_as other
    post switch_hub_path(@hub)
    settings_rows.each do |key, v1, _|
      get v1
      assert_redirected_to root_path, "#{key} : un simple membre ne passe pas"
    end
  end

  test "Réglages du hub : sans connexion, la porte d'entrée" do
    sign_out
    settings_rows.each do |key, v1, _|
      get v1
      assert_redirected_to new_session_path, key
    end
  end

  test "Réglages du hub : `?ancienne=1` garde les catégories financières et la fusion de personnes en v1" do
    get hub_settings_finance_categories_path(ancienne: 1)
    assert_response :success
    get adminland_new_people_merge_path(ancienne: 1)
    assert_response :success
  end

  test "l'étape « dans quels projets ? » n'emporte que les membres du hub : un compte d'un autre hub tombe, jamais emporté" do
    foreign = User.create!(email_address: "ailleurs@exemple.org", first_name: "Ève", last_name: "Ailleurs", password: "secret-secret-1")
    @other_hub.memberships.create!(user: foreign, role: "member")
    local = users(:two)

    get new_hub_settings_invitation_assignment_path(user_ids: [ foreign.id ])
    assert_redirected_to hub_settings_people_path, "aucun membre du hub : la liste, sans étape"
    follow_redirect!
    assert_redirected_to "/app/hub/settings/people"

    get new_hub_settings_invitation_assignment_path(user_ids: [ local.id, foreign.id, 0 ])
    assert_redirected_to "/app/hub/settings/people?assign=#{local.id}"

    # Des noms distincts : sans eux, `by_name` ne départage pas deux personnes sans nom (ordre indéterminé).
    @user.update_columns(first_name: "Anne", last_name: "Dubois")
    local.update_columns(first_name: "Luc", last_name: "Martin")
    get new_hub_settings_invitation_assignment_path(user_ids: [ local.id, @user.id ])
    in_l_order = User.where(id: [ @user.id, local.id ]).by_name.map(&:id).join(",") # l'ordre de l'étape v1 : par nom
    assert_redirected_to "/app/hub/settings/people?#{{ assign: in_l_order }.to_query}"

    get new_hub_settings_invitation_assignment_path
    assert_redirected_to hub_settings_people_path
  end

  test "les gestes de Personnes et rôles restent en v1 : ils écrivent, puis renvoient à l'écran React avec leur message" do
    member = @hub.memberships.find_by!(user: users(:two))
    patch role_hub_settings_person_path(member), params: { role: "admin" }
    assert_redirected_to hub_settings_people_path
    assert_equal "admin", member.reload.role
    get hub_settings_people_path
    assert_redirected_to "/app/hub/settings/people"
    assert flash[:notice].present?, "le message du geste survit à la redirection vers l'écran React"
  end

  test "un modèle de liste d'un autre hub, ou inconnu, reste un 404, jamais une redirection" do
    foreign_template = @other_hub.todolist_templates.create!(name: "Ailleurs", creator: @user)
    [ hub_settings_todolist_template_path(foreign_template), hub_settings_todolist_template_path(0) ].each do |path|
      get path
      assert_response :not_found, path
    end
  end

  test "la page v1 d'un type de réunion mène à la page React du type ; un type d'un autre hub ou inconnu reste un 404" do
    action_rows.each do |key, v1, react|
      get v1
      assert_redirected_to react, key
    end
    foreign = @other_hub.meeting_types.create!(name: "Mañana")
    [ meeting_type_path(foreign), meeting_type_path(0) ].each do |path|
      get path
      assert_response :not_found, path
    end
  end

  test "Projets : « Nouveau projet » emporte le type, jamais le hub de la requête ; l'annuaire garde son choix « Mes projets »" do
    get new_project_path
    assert_redirected_to "/app/projects/new?hub=#{@hub.id}"
    # Un hub forgé dans l'adresse n'est pas emporté : le projet naît dans le hub de la session.
    get new_project_path(hub: @other_hub.id, kind: "design")
    assert_redirected_to "/app/projects/new?hub=#{@hub.id}&type=design"
    # Un type qui n'est pas un texte simple ne voyage pas.
    get "/projects/new?kind[]=design"
    assert_redirected_to "/app/projects/new?hub=#{@hub.id}"
    get projects_directory_path(scope: "mine")
    assert_redirected_to "/app/projects"
  end

  test "Projets : la création lancée depuis une lentille (return_to, training_type_id) reste servie par la v1, qui sait y ramener" do
    get new_project_path(kind: "design", return_to: "conceptio")
    assert_response :success
    assert_select "input[type=hidden][name='project[kind]'][value=design]"
    activity = @other_hub.training_types.create!(name: "Poda")
    get new_project_path(kind: "academy", training_type_id: activity.id)
    assert_response :success # l'activité d'un autre hub n'est pas rattachée : `academio_web_test` le prouve sur la page servie
    assert_select "input[name='project[training_type_id]']", 0
  end

  test "Projets : /projects mène à l'accueil React des projets, sans emporter ce que la requête forge" do
    [ projects_path, projects_path(hub: @other_hub.id, vue: "tous", q: "x", racine: "1") ].each do |path|
      get path
      assert_redirected_to "/app/projects", path
    end
  end

  test "La racine (my.semisto.org) ouvre l'accueil de l'app, pas la page des projets" do
    [ root_path, root_path(hub: @other_hub.id, vue: "tous", q: "x") ].each do |path|
      get path
      assert_redirected_to "/app", path
    end
  end

  test "Projets : sans connexion, la racine garde la porte d'entrée, jamais l'écran React" do
    sign_out
    [ root_path, projects_path ].each do |path|
      get path
      assert_redirected_to new_session_path, path
    end
  end

  test "Projets : ?ancienne=1 garde la page v1 de l'accueil servie (sondes des lentilles, bancs de la barre permanente)" do
    [ root_path(ancienne: 1), projects_path(ancienne: 1) ].each do |path|
      get path
      assert_response :success, path
      assert_select "[data-testid=home-quick-nav]", 1
    end
  end

  test "Projets : en prise d'identité, l'accueil mène aussi à l'app, qui porte le bandeau" do
    @user.update!(superadmin: true)
    target = users(:two)
    post network_impersonations_path, params: { user_id: target.id, hub_id: @hub.id }
    assert_redirected_to "/app"
    [ root_path, projects_path ].each do |path|
      get path
      assert_match %r{\Ahttp://www.example.com/app}, response.location.to_s, path
    end
  end

  test "Projets : le message d'un geste qui renvoie à la racine traverse la redirection et se lit dans l'app React" do
    html_before = SpaController.html_path
    SpaController.html_path = file_fixture("spa.html")
    post folders_path, params: { folder: { name: "Clients 2026" } }
    assert_redirected_to root_path
    message = flash[:notice]
    assert_predicate message, :present?
    follow_redirect!
    assert_redirected_to "/app"
    follow_redirect!
    assert_response :success
    assert_equal message, Nokogiri::HTML(response.body).at_css('meta[name="flash-notice"]')["content"]
  ensure
    SpaController.html_path = html_before
  end

  test "Projets : la page d'un projet ordinaire mène à son accueil React ; ?ancienne=1 garde la page v1 servie" do
    project_setup
    get project_path(@project)
    assert_redirected_to "/app/projects/#{@project.id}"
    get project_path(@project, ancienne: 1)
    assert_response :success
  end

  test "Projets : un lecteur d'un projet ouvert à tout le hub est redirigé vers l'accueil React (lecture seule)" do
    project_setup
    @project.update!(access: "all_access")
    reader = users(:two)
    Membership.find_by!(user: reader, hub: @hub).update!(role: "member", projects_access: "own")
    sign_out
    sign_in_as reader
    post switch_hub_path(@hub)
    get project_path(@project)
    assert_redirected_to "/app/projects/#{@project.id}"
  end

  test "Projets : la page d'un projet d'un autre hub, ou inconnu, reste un 404 sans Location" do
    elsewhere = Project.create!(hub: @other_hub, name: "Ailleurs", kind: "circle", creator: @user)
    [ project_path(elsewhere), project_path(0) ].each do |path|
      get path
      assert_response :not_found, path
      assert_nil response.headers["Location"], "#{path} : un 404 ne dit pas que le projet existe"
    end
  end

  test "Projets : un modèle et une session Academy gardent leur page v1 (l'écran React répondrait 404)" do
    template = Project.create!(hub: @hub, name: "Modèle verger", kind: "circle", creator: @user, is_template: true)
    template.project_memberships.create!(user: @user)
    session = Project.create!(hub: @hub, name: "Session de taille", kind: "academy", creator: @user)
    session.project_memberships.create!(user: @user)
    [ template, session ].each do |project|
      get project_path(project)
      assert_response :success, project.name
    end
  end

  test "Projets : en prise d'identité, la page d'un projet mène à son écran React" do
    project_setup
    superadmin = users(:one)
    superadmin.update!(superadmin: true)
    target = users(:two)
    @project.project_memberships.find_or_create_by!(user: target)
    post network_impersonations_path, params: { user_id: target.id, hub_id: @hub.id }
    get project_path(@project)
    assert_redirected_to "/app/projects/#{@project.id}"
  end

  test "la page v1 d'un dossier d'un autre hub, ou inconnu, reste un 404, jamais une redirection" do
    foreign = @other_hub.folders.create!(name: "Ailleurs")
    [ folder_path(foreign), folder_path(0) ].each do |path|
      get path
      assert_response :not_found, path
    end
  end

  test "Réglages du hub : un type de réunion d'un autre hub ou inconnu reste un 404, jamais une redirection" do
    foreign = @other_hub.meeting_types.create!(name: "Mañana")
    [ hub_settings_meeting_type_path(foreign), hub_settings_meeting_type_path(0) ].each do |path|
      get path
      assert_response :not_found, path
    end
  end

  test "un refus d'un formulaire v1 des Réglages traverse la redirection et se lit dans l'app React" do
    html_before = SpaController.html_path
    SpaController.html_path = file_fixture("spa.html")
    patch hub_settings_marketplace_path, params: { monthly_reward_cap: "-1" }
    assert_redirected_to hub_settings_marketplace_path
    refusal = flash[:alert]
    assert_predicate refusal, :present?
    follow_redirect!
    assert_redirected_to "/app/hub/settings/marketplace"
    follow_redirect!
    assert_response :success
    assert_equal refusal, Nokogiri::HTML(response.body).at_css('meta[name="flash-alert"]')["content"]
  ensure
    SpaController.html_path = html_before
  end

  # --- Projets et leurs outils (lot 1) ------------------------------------------

  def project_setup
    @project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @vault = @project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    @link = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                               recordable: CloudLink.new(url: "https://exemple.test/x", service: "other"), title: "Tableur")
    @todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    # Lot 2 : un élément de chaque outil dont la page v1 redirige.
    @table = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    @message = Recording.compose!(bucket: @project, creator: @user, parent: @table, recordable: Message.new, title: "Point météo")
    @document = Recording.compose!(bucket: @project, creator: @user, parent: @vault, recordable: Document.new, title: "Charte")
    @document.recordable.update!(body: "<div>corps</div>")
    @file = file_in(@project, @vault)
    @cards = @project.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording
    @column = @cards.children.where(recordable_type: "CardColumn").order(:position).first
    @card = Recording.compose!(bucket: @project, creator: @user, parent: @column, recordable: Card.new, title: "Commander les plants")
    @box = @project.install_tool!(kind: "inbox", name: "Transferts", creator: @user).root_recording
    @transfer = Recording.compose!(bucket: @project, creator: @user, parent: @box, title: "Devis",
                                    recordable: InboxForward.new(from_name: "Client X", from_email: "client@exemple.org", subject: "Devis"))
    @retros = @project.install_tool!(kind: "retrospective", name: "Rétro", creator: @user).root_recording
    @retro = Retrospective.start!(@retros, creator: @user, title: "Bilan")
    @post_it = @retro.recordable.add_note!(kind: "keep", text: "Garder la serre", creator: @user)
    # Lot 6 : une liste et une tâche du premier outil Tâches, une ligne de MES heures.
    @selected_list = Recording.compose!(bucket: @project, creator: @user, parent: @todoset, recordable: Todolist.new, title: "Préparer le terrain")
    @task = Recording.compose!(bucket: @project, creator: @user, parent: @selected_list, recordable: Todo.new, title: "Bêcher")
    @clocking = Recording.compose!(bucket: @project, creator: @user, title: "Exemple, 2 h",
                                   recordable: Timesheet.new(user: @user, worked_on: Date.current, hours: 2))
  end

  def file_in(project, vault, notes: nil)
    upload = Upload.new
    rec = Recording.compose!(bucket: project, creator: @user, parent: vault, recordable: upload, title: "Plan")
    upload.file.attach(io: file_fixture("sample.txt").open, filename: "sample.txt", content_type: "text/plain")
    upload.update!(notes: notes) if notes
    rec
  end

  def project_rows
    base = "/app/projects/#{@project.id}"
    [
      [ "projects#show", project_path(@project), base ],
      [ "cloud_links#show", cloud_link_path(@link), "#{base}/documents/link/#{@link.id}" ],
      [ "hill_charts#settings", hill_chart_settings_path(@todoset), "#{base}/tasks/hill-chart#colline-reglages" ],
      [ "todolist_template_copies#new", new_todoset_template_copy_path(@todoset), "#{base}/tasks/templates" ],
      [ "hill_charts#history", hill_chart_history_path(@todoset), "#{base}/tasks/hill-chart#colline-historique" ],
      [ "cloud_links#new", new_vault_cloud_link_path(@vault), "#{base}/documents/links/new?folder=#{@vault.id}" ],
      [ "messages#show", message_path(@message), "#{base}/messages/#{@message.id}" ],
      [ "messages#new", new_message_board_message_path(@table), "#{base}/messages/new?board=#{@table.id}" ],
      [ "documents#show", document_path(@document), "#{base}/documents/document/#{@document.id}" ],
      [ "documents#new", new_vault_document_path(@vault), "#{base}/documents/new?folder=#{@vault.id}" ],
      [ "uploads#show", upload_path(@file), "#{base}/documents/file/#{@file.id}" ],
      [ "card_columns#show", card_column_path(@column), "#{base}/columns/#{@column.id}" ],
      [ "cards#show", card_path(@card), "#{base}/cards/#{@card.id}" ],
      [ "inbox_forwards#show", inbox_forward_path(@transfer), "#{base}/forwards/#{@transfer.id}" ],
      [ "retrospectives#new", new_retrospective_board_retrospective_path(@retros), "#{base}/retrospectives/new?board=#{@retros.id}" ],
      [ "retrospectives#show", retrospective_path(@retro), "#{base}/retrospectives/#{@retro.id}?board=#{@retros.id}" ],
      [ "retro_notes#show", retro_note_path(@post_it), "#{base}/retrospectives/#{@retro.id}?board=#{@retros.id}&step=kiss#retro_note_#{@post_it.id}" ]
    ]
  end

  # Lot 6 : les pages d'OUTIL (recording retrouvé dans le hub, `project` est celui du recording).
  def tool_rows
    base = "/app/projects/#{@project.id}"
    [
      [ "todolists#show", todolist_path(@selected_list), "#{base}/todolists/#{@selected_list.id}" ],
      [ "todos#show", todo_path(@task), "#{base}/todos/#{@task.id}" ],
      [ "card_tables#show", card_table_path(@cards), "#{base}/card-tables/#{@cards.id}" ],
      [ "card_columns#new", new_card_table_card_column_path(@cards), "#{base}/card-tables/#{@cards.id}" ],
      [ "cards#new", new_card_column_card_path(@column), "#{base}/card-tables/#{@cards.id}/cards/new?column=#{@column.id}" ],
      [ "inboxes#show", inbox_path(@box), "#{base}/inboxes/#{@box.id}" ],
      [ "retrospective_boards#show", retrospective_board_path(@retros), "#{base}/retrospectives?board=#{@retros.id}" ],
      [ "hill_charts#composer", hill_chart_composer_path(@todoset), "#{base}/tasks/hill-chart" ],
      # Racines d'outil, 1/3 : Messages. `table` est celui de la page, jamais un autre.
      [ "message_boards#show", message_board_path(@table), "#{base}/messages?board=#{@table.id}" ],
      [ "message_categories#index", message_board_categories_path(@table), "#{base}/messages/categories?board=#{@table.id}" ],
      # Racines d'outil, 2/3 : Tâches. Le premier outil Tâches du projet est celui que lit l'écran React.
      [ "todosets#show", todoset_path(@todoset), "#{base}/tasks" ],
      # Racines d'outil, 3/3 : Docs. La racine du coffre et ses dossiers.
      [ "vaults#show", vault_path(@vault), "#{base}/documents/#{@vault.id}" ]
    ]
  end

  # Lot 6 : les pages d'un PROJET (reporting, réglages) et de MES heures (modifier).
  def project_page_rows
    [
      [ "reporting#show", project_reporting_path(@project), "/app/projects/#{@project.id}/reporting" ],
      [ "projects#edit", edit_project_path(@project), "/app/projects/#{@project.id}/settings" ],
      [ "timesheets#edit", edit_timesheet_path(@clocking), "/app/timesheets/#{@clocking.id}/edit" ]
    ]
  end

  def event_setup
    @event_project = Project.create!(hub: @hub, name: "Verger partagé", kind: "circle", creator: @user)
    @event_project.project_memberships.create!(user: @user)
    @calendar = @event_project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    @event = Recording.compose!(bucket: @event_project, creator: @user, parent: @calendar,
                                    recordable: ScheduleEntry.new(starts_at: Time.zone.local(2027, 3, 15, 9)), title: "Atelier taille")
  end

  # « Annuler » du composer React revient au calendrier de CE projet (la page v1 y menait) : le chemin est posé
  # par la garde, jamais lu de la requête.
  def calendar_back(project) = CGI.escape(calendar_path(project_ids: [ project.id ]))

  def event_rows
    [
      [ "schedule_entries#new", new_schedule_schedule_entry_path(@calendar, date: "2027-03-15"),
        "/app/events/new?date=2027-03-15&hub=#{@hub.id}&return_to=#{calendar_back(@event_project)}&target_project_id=#{@event_project.id}" ],
      [ "schedule_entries#edit", edit_schedule_entry_path(@event), "/app/events/#{@event.id}/edit" ]
    ]
  end

  test "les pages v1 des projets et de leurs outils (lots 1 à 5) redirigent vers leur écran React, avec l'adresse exacte" do
    project_setup
    project_rows.each do |key, v1, react|
      get v1
      assert_redirected_to react, "#{key} (#{v1})"
    end
  end

  test "Projets : un élément d'un autre hub, ou inconnu, reste un 404 et ne révèle rien" do
    project_setup
    elsewhere = Project.create!(hub: @other_hub, name: "Ailleurs", kind: "circle", creator: @user)
    vault = elsewhere.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    link = Recording.compose!(bucket: elsewhere, creator: @user, parent: vault,
                              recordable: CloudLink.new(url: "https://exemple.test/y", service: "other"), title: "Autre")
    todoset = elsewhere.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    table = elsewhere.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    message = Recording.compose!(bucket: elsewhere, creator: @user, parent: table, recordable: Message.new, title: "Ailleurs")
    document = Recording.compose!(bucket: elsewhere, creator: @user, parent: vault, recordable: Document.new, title: "Ailleurs")
    file = file_in(elsewhere, vault)
    cards = elsewhere.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording
    column = cards.children.where(recordable_type: "CardColumn").order(:position).first
    card = Recording.compose!(bucket: elsewhere, creator: @user, parent: column, recordable: Card.new, title: "Ailleurs")
    box = elsewhere.install_tool!(kind: "inbox", name: "Transferts", creator: @user).root_recording
    transfer = Recording.compose!(bucket: elsewhere, creator: @user, parent: box, title: "Ailleurs",
                                   recordable: InboxForward.new(from_name: "X", from_email: "x@exemple.org", subject: "Ailleurs"))
    retros = elsewhere.install_tool!(kind: "retrospective", name: "Rétro", creator: @user).root_recording
    retro = Retrospective.start!(retros, creator: @user, title: "Ailleurs")
    post_it = retro.recordable.add_note!(kind: "keep", text: "Ailleurs", creator: @user)
    [ cloud_link_path(link), hill_chart_settings_path(todoset), new_todoset_template_copy_path(todoset),
      hill_chart_history_path(todoset), message_path(message), new_message_board_message_path(table),
      document_path(document), new_vault_document_path(vault), new_vault_cloud_link_path(vault),
      upload_path(file), card_column_path(column), card_path(card), inbox_forward_path(transfer),
      new_retrospective_board_retrospective_path(retros), retrospective_path(retro), retro_note_path(post_it),
      cloud_link_path(id: 0), hill_chart_settings_path(todoset_id: 0), new_todoset_template_copy_path(todoset_id: 0),
      hill_chart_history_path(todoset_id: 0), message_path(id: 0), new_message_board_message_path(message_board_id: 0),
      document_path(id: 0), new_vault_document_path(vault_id: 0), new_vault_cloud_link_path(vault_id: 0),
      upload_path(id: 0), card_column_path(id: 0), card_path(id: 0), inbox_forward_path(id: 0),
      new_retrospective_board_retrospective_path(retrospective_board_id: 0), retrospective_path(id: 0), retro_note_path(id: 0) ].each do |path|
      get path
      assert_response :not_found, path
      assert_nil response.headers["Location"], "#{path} : un 404 ne dit pas que l'élément existe"
    end
  end

  test "Projets : dans le MÊME hub, un membre « Ses projets » non membre d'un projet sur invitation reçoit un 404 sans Location" do
    project_setup
    @project.update!(access: "invite_only")
    member = users(:two) # membre de Wallonie, ni membre de « Verger » ni admin du hub
    Membership.find_by!(user: member, hub: @hub).update!(role: "member", projects_access: "own")
    sign_out
    sign_in_as member
    post switch_hub_path(@hub)

    project_rows.each do |key, v1, _|
      get v1
      assert_response :not_found, key
      assert_nil response.headers["Location"], "#{key} : un 404 ne dit pas que l'élément existe"
    end
  end

  test "Projets : le projet de l'adresse React est celui du recording, jamais celui de la requête" do
    project_setup
    other = Project.create!(hub: @hub, name: "Potager", kind: "circle", creator: @user)
    other.project_memberships.create!(user: @user)

    get cloud_link_path(@link, projet: other.id)
    assert_redirected_to "/app/projects/#{@project.id}/documents/link/#{@link.id}"
    get hill_chart_settings_path(@todoset, projet: other.id)
    assert_redirected_to "/app/projects/#{@project.id}/tasks/hill-chart#colline-reglages"
    get new_todoset_template_copy_path(@todoset, projet: other.id)
    assert_redirected_to "/app/projects/#{@project.id}/tasks/templates"
    get new_vault_cloud_link_path(@vault, projet: other.id)
    assert_redirected_to "/app/projects/#{@project.id}/documents/links/new?folder=#{@vault.id}"
    get card_path(@card, projet: other.id)
    assert_redirected_to "/app/projects/#{@project.id}/cards/#{@card.id}"
    get message_path(@message, projet: other.id)
    assert_redirected_to "/app/projects/#{@project.id}/messages/#{@message.id}"
    get document_path(@document, projet: other.id)
    assert_redirected_to "/app/projects/#{@project.id}/documents/document/#{@document.id}"
    get new_vault_document_path(@vault, projet: other.id)
    assert_redirected_to "/app/projects/#{@project.id}/documents/new?folder=#{@vault.id}"
    get upload_path(@file, projet: other.id)
    assert_redirected_to "/app/projects/#{@project.id}/documents/file/#{@file.id}"
    get new_message_board_message_path(@table, projet: other.id)
    assert_redirected_to "/app/projects/#{@project.id}/messages/new?board=#{@table.id}"
    get retrospective_path(@retro, projet: other.id, board: 0)
    assert_redirected_to "/app/projects/#{@project.id}/retrospectives/#{@retro.id}?board=#{@retros.id}"
  end

  test "Projets : une rétrospective garde l'étape demandée, un post-it celle de sa rétro" do
    project_setup
    get retrospective_path(@retro, step: "aar")
    assert_redirected_to "/app/projects/#{@project.id}/retrospectives/#{@retro.id}?board=#{@retros.id}&step=aar"
    get retrospective_path(@retro, step: [ "x" ])
    assert_redirected_to "/app/projects/#{@project.id}/retrospectives/#{@retro.id}?board=#{@retros.id}"
    timeline = @retro.recordable.add_note!(kind: "high", text: "Belle journée", creator: @user)
    get retro_note_path(timeline, step: "kiss")
    assert_redirected_to "/app/projects/#{@project.id}/retrospectives/#{@retro.id}?board=#{@retros.id}&step=timeline#retro_note_#{timeline.id}"
  end

  test "Projets : sans connexion, la porte d'entrée, jamais l'écran React" do
    project_setup
    sign_out
    project_rows.each do |key, v1, _|
      get v1
      assert_redirected_to new_session_path, key
    end
  end

  test "Projets : une session Academy, ou l'outil que l'app ne lit pas, garde sa page v1 (pas de redirection vers un écran qui répondrait 404)" do
    project_setup
    session = Project.create!(hub: @hub, name: "Session de taille", kind: "academy", creator: @user)
    session.project_memberships.create!(user: @user)
    vault = session.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    link = Recording.compose!(bucket: session, creator: @user, parent: vault,
                              recordable: CloudLink.new(url: "https://exemple.test/z", service: "other"), title: "Programme")
    todoset_academy = session.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    table = session.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    message = Recording.compose!(bucket: session, creator: @user, parent: table, recordable: Message.new, title: "Infos")
    document = Recording.compose!(bucket: session, creator: @user, parent: vault, recordable: Document.new, title: "Programme")
    document.recordable.update!(body: "<div>corps</div>")
    file = file_in(session, vault)
    cards = session.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording
    column = cards.children.where(recordable_type: "CardColumn").order(:position).first
    card = Recording.compose!(bucket: session, creator: @user, parent: column, recordable: Card.new, title: "À faire")
    box = session.install_tool!(kind: "inbox", name: "Transferts", creator: @user).root_recording
    transfer = Recording.compose!(bucket: session, creator: @user, parent: box, title: "Devis",
                                   recordable: InboxForward.new(from_name: "X", from_email: "x@exemple.org", subject: "Devis"))
    retros = session.install_tool!(kind: "retrospective", name: "Rétro", creator: @user).root_recording
    retro = Retrospective.start!(retros, creator: @user, title: "Bilan")
    post_it = retro.recordable.add_note!(kind: "keep", text: "Garder", creator: @user)
    # Les pages React de tâches lisent LE premier outil Tâches du projet : un second reste en v1.
    second = @project.install_tool!(kind: "todoset", name: "À faire aussi", creator: @user).root_recording

    [ cloud_link_path(link), hill_chart_settings_path(todoset_academy), new_todoset_template_copy_path(todoset_academy),
      hill_chart_history_path(todoset_academy), hill_chart_settings_path(second), new_todoset_template_copy_path(second),
      hill_chart_history_path(second), message_path(message), new_message_board_message_path(table),
      document_path(document), new_vault_document_path(vault), new_vault_cloud_link_path(vault), upload_path(file),
      card_column_path(column), card_path(card), inbox_forward_path(transfer),
      new_retrospective_board_retrospective_path(retros), retrospective_path(retro) ].each do |path|
      get path
      assert_response :success, path
    end
    # Un post-it n'a pas de page : en session Academy, il mène à la page v1 de sa rétro.
    get retro_note_path(post_it)
    assert_redirected_to retrospective_path(retro, step: "kiss", anchor: "retro_note_#{post_it.id}")
  end

  test "Projets : un outil éteint par le projet garde sa page v1 (l'écran React répondrait 404)" do
    project_setup
    %w[message_board vault card_table inbox retrospective].each do |kind|
      @project.tools.find_by!(kind: kind).update!(enabled: false)
    end
    [ message_path(@message), new_message_board_message_path(@table), document_path(@document),
      new_vault_document_path(@vault), new_vault_cloud_link_path(@vault), upload_path(@file),
      card_column_path(@column), card_path(@card), inbox_forward_path(@transfer),
      new_retrospective_board_retrospective_path(@retros), retrospective_path(@retro) ].each do |path|
      get path
      assert_response :success, path
    end
  end

  test "Projets : un document que l'écran React ne lit pas (corbeille, dossier à la corbeille, page d'un événement) garde sa page v1" do
    project_setup
    under = Recording.compose!(bucket: @project, creator: @user, parent: @vault, recordable: Vault.new, title: "Archives")
    in_folder = Recording.compose!(bucket: @project, creator: @user, parent: under, recordable: Document.new, title: "Rangé")
    discarded = Recording.compose!(bucket: @project, creator: @user, parent: @vault, recordable: Document.new, title: "Jeté")
    agenda = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    event = Recording.compose!(bucket: @project, creator: @user, parent: agenda,
                                   recordable: ScheduleEntry.new(starts_at: Time.current), title: "Atelier taille")
    page = Recording.compose!(bucket: @project, creator: @user, parent: event, recordable: Document.new, title: "Compte rendu")

    # Un document d'un sous-dossier se lit en React, et son composeur lit ce sous-dossier.
    get document_path(in_folder)
    assert_redirected_to "/app/projects/#{@project.id}/documents/document/#{in_folder.id}"
    get new_vault_document_path(under)
    assert_redirected_to "/app/projects/#{@project.id}/documents/new?folder=#{under.id}"

    # La page d'un événement n'est sous aucun coffre : l'écran React répondrait 404.
    get document_path(page)
    assert_response :success
    # La corbeille se lit en v1 (bandeau, restauration) : l'écran React ne lit pas ce qui y est.
    discarded.update!(status: "trashed", trashed_at: Time.current)
    get document_path(discarded)
    assert_response :success
    under.update!(status: "trashed", trashed_at: Time.current)
    get document_path(in_folder)
    assert_response :success, "dans un dossier à la corbeille : hors de l'écran React"
    get new_vault_document_path(under)
    assert_response :success

    # « Modifier » suit la même règle : l'éditeur React répondrait 404 pour ce que l'écran ne lit pas.
    get edit_document_path(page)
    assert_response :success
    get edit_document_path(discarded)
    assert_response :success
    get edit_document_path(in_folder)
    assert_response :success, "dans un dossier à la corbeille : « Modifier » reste en v1"
  end

  test "Projets : le composeur de lien ouvert depuis la lentille Academio (?return_to=academio) garde sa page v1" do
    project_setup
    get new_vault_cloud_link_path(@vault, retour: "academio")
    assert_response :success, "le formulaire ouvert depuis la lentille Academio y revient : React ne connaît pas `retour`"
    get new_vault_cloud_link_path(@vault)
    assert_redirected_to "/app/projects/#{@project.id}/documents/links/new?folder=#{@vault.id}"
  end

  test "Outils : les pages d'outil, de projet et de mes heures redirigent vers leur écran React, avec l'adresse exacte" do
    project_setup
    (tool_rows + project_page_rows).each do |key, v1, react|
      get v1
      assert_redirected_to react, "#{key} (#{v1})"
    end
  end

  test "Outils : le filtre du tableau de cartes voyage, le tableau de la carte est celui de sa colonne, `projet` celui du recording" do
    project_setup
    other = Project.create!(hub: @hub, name: "Potager", kind: "circle", creator: @user)
    other.project_memberships.create!(user: @user)
    base = "/app/projects/#{@project.id}"
    get card_table_path(@cards, filter: "plants", projet: other.id)
    assert_redirected_to "#{base}/card-tables/#{@cards.id}?filter=plants"
    get card_table_path(@cards, filter: [ "x" ])
    assert_redirected_to "#{base}/card-tables/#{@cards.id}"
    get new_card_column_card_path(@column, tableau: 0, projet: other.id)
    assert_redirected_to "#{base}/card-tables/#{@cards.id}/cards/new?column=#{@column.id}"
    get todolist_path(@selected_list, projet: other.id)
    assert_redirected_to "#{base}/todolists/#{@selected_list.id}"
    get todo_path(@task, projet: other.id)
    assert_redirected_to "#{base}/todos/#{@task.id}"
    get retrospective_board_path(@retros, projet: other.id, board: 0)
    assert_redirected_to "#{base}/retrospectives?board=#{@retros.id}"
  end

  test "Outils : ?ancienne=1 et un cadre Turbo gardent la page v1 servie ; la prise d'identité mène à l'écran React" do
    project_setup
    (tool_rows + project_page_rows).each do |key, v1, _|
      get v1, params: { ancienne: 1 }
      assert_response :success, "#{key} en ?ancienne=1"
    end
    # La modale d'un composeur v1 (cadre `card_modal`) et le composeur de la colline (cadre `hill_composer`).
    get new_card_column_card_path(@column), headers: { "Turbo-Frame" => "card_modal" }
    assert_response :success
    get new_card_table_card_column_path(@cards), headers: { "Turbo-Frame" => "card_modal" }
    assert_response :success
    get hill_chart_composer_path(@todoset), headers: { "Turbo-Frame" => "hill_composer" }
    assert_response :success

    target = users(:two)
    @user.update!(superadmin: true)
    @project.project_memberships.find_or_create_by!(user: target)
    post network_impersonations_path, params: { user_id: target.id, hub_id: @hub.id }
    tool_rows.each do |key, v1, react|
      get v1
      assert_redirected_to react, "#{key} en prise d'identité"
    end
  end

  test "Outils : un élément d'un autre hub, ou inconnu, reste un 404 sans Location" do
    project_setup
    elsewhere = Project.create!(hub: @other_hub, name: "Ailleurs", kind: "circle", creator: @user)
    todoset = elsewhere.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    list = Recording.compose!(bucket: elsewhere, creator: @user, parent: todoset, recordable: Todolist.new, title: "Ailleurs")
    task = Recording.compose!(bucket: elsewhere, creator: @user, parent: list, recordable: Todo.new, title: "Ailleurs")
    cards = elsewhere.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording
    column = cards.children.where(recordable_type: "CardColumn").order(:position).first
    box = elsewhere.install_tool!(kind: "inbox", name: "Transferts", creator: @user).root_recording
    retros = elsewhere.install_tool!(kind: "retrospective", name: "Rétro", creator: @user).root_recording
    clocking = Recording.compose!(bucket: elsewhere, creator: @user, title: "Ailleurs, 1 h",
                                  recordable: Timesheet.new(user: @user, worked_on: Date.current, hours: 1))
    [ todolist_path(list), todo_path(task), card_table_path(cards), new_card_table_card_column_path(cards),
      new_card_column_card_path(column), inbox_path(box), retrospective_board_path(retros),
      hill_chart_composer_path(todoset), project_reporting_path(elsewhere), edit_project_path(elsewhere),
      edit_timesheet_path(clocking),
      todolist_path(id: 0), todo_path(id: 0), card_table_path(id: 0), new_card_table_card_column_path(card_table_id: 0),
      new_card_column_card_path(card_column_id: 0), inbox_path(id: 0), retrospective_board_path(id: 0),
      hill_chart_composer_path(todoset_id: 0), project_reporting_path(id: 0), edit_project_path(id: 0),
      edit_timesheet_path(id: 0) ].each do |path|
      get path
      assert_response :not_found, path
      assert_nil response.headers["Location"], "#{path} : un 404 ne dit pas que l'élément existe"
    end
  end

  test "Outils : dans le MÊME hub, un membre « Ses projets » non membre d'un projet sur invitation reçoit un 404 sans Location" do
    project_setup
    @project.update!(access: "invite_only")
    member = users(:two)
    Membership.find_by!(user: member, hub: @hub).update!(role: "member", projects_access: "own")
    sign_out
    sign_in_as member
    post switch_hub_path(@hub)

    (tool_rows + project_page_rows).each do |key, v1, _|
      get v1
      assert_response :not_found, key
      assert_nil response.headers["Location"], "#{key} : un 404 ne dit pas que l'élément existe"
    end
  end

  test "Outils : sans connexion, la porte d'entrée, jamais l'écran React" do
    project_setup
    sign_out
    (tool_rows + project_page_rows).each do |key, v1, _|
      get v1
      assert_redirected_to new_session_path, key
    end
  end

  test "Outils : « Modifier mes heures » n'est pas celui d'un autre, et le retour est l'événement que la garde a résolu" do
    project_setup
    event_setup
    other = users(:two)
    @project.project_memberships.find_or_create_by!(user: other)
    theirs = Recording.compose!(bucket: @project, creator: other, title: "Exemple, 1 h",
                               recordable: Timesheet.new(user: other, worked_on: Date.current, hours: 1))
    get edit_timesheet_path(theirs)
    assert_response :not_found, "la ligne d'une autre personne n'est pas modifiable ici"
    assert_nil response.headers["Location"]

    get edit_timesheet_path(@clocking, retour: @event.id)
    assert_redirected_to "/app/timesheets/#{@clocking.id}/edit?return_to=#{@event.id}"
    # Un retour illisible, ou d'un autre projet que je ne vois pas, ne voyage pas : jamais la valeur de la requête.
    get edit_timesheet_path(@clocking, retour: "n'importe-quoi")
    assert_redirected_to "/app/timesheets/#{@clocking.id}/edit"
    get edit_timesheet_path(@clocking, retour: 0)
    assert_redirected_to "/app/timesheets/#{@clocking.id}/edit"
  end

  test "Outils : une session Academy, un gabarit, un outil éteint ou un second outil Tâches gardent leur page v1" do
    project_setup
    session = Project.create!(hub: @hub, name: "Session de taille", kind: "academy", creator: @user)
    session.project_memberships.create!(user: @user)
    todoset_a = session.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    a_list = Recording.compose!(bucket: session, creator: @user, parent: todoset_a, recordable: Todolist.new, title: "Programme")
    a_task = Recording.compose!(bucket: session, creator: @user, parent: a_list, recordable: Todo.new, title: "Réserver la salle")
    a_cards = session.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording
    a_column = a_cards.children.where(recordable_type: "CardColumn").order(:position).first
    a_box = session.install_tool!(kind: "inbox", name: "Transferts", creator: @user).root_recording
    retros_a = session.install_tool!(kind: "retrospective", name: "Rétro", creator: @user).root_recording
    template = Project.create!(hub: @hub, name: "Modèle verger", kind: "circle", creator: @user, is_template: true)
    template.project_memberships.create!(user: @user)
    [ todolist_path(a_list), todo_path(a_task), card_table_path(a_cards), new_card_table_card_column_path(a_cards),
      new_card_column_card_path(a_column), inbox_path(a_box), retrospective_board_path(retros_a),
      hill_chart_composer_path(todoset_a), project_reporting_path(session), edit_project_path(template) ].each do |path|
      get path
      assert_response :success, path
    end

    # Les pages React de tâches lisent LE premier outil Tâches du projet : un second reste en v1.
    second = @project.install_tool!(kind: "todoset", name: "À faire aussi", creator: @user).root_recording
    list2 = Recording.compose!(bucket: @project, creator: @user, parent: second, recordable: Todolist.new, title: "Autre liste")
    task2 = Recording.compose!(bucket: @project, creator: @user, parent: list2, recordable: Todo.new, title: "Autre tâche")
    [ todolist_path(list2), todo_path(task2), hill_chart_composer_path(second) ].each do |path|
      get path
      assert_response :success, path
    end

    # Un outil éteint par le projet n'a pas d'onglet React : sa page v1 reste servie.
    %w[card_table inbox retrospective].each do |kind|
      @project.tools.find_by!(kind: kind).update!(enabled: false)
    end
    # Le premier outil Tâches, nommé par sa racine : `find_by!(kind:)` sans ordre peut désigner le second.
    @project.tools.find_by!(root_recording_id: @todoset.id).update!(enabled: false)
    [ todolist_path(@selected_list), todo_path(@task), card_table_path(@cards), new_card_table_card_column_path(@cards),
      new_card_column_card_path(@column), inbox_path(@box), retrospective_board_path(@retros),
      hill_chart_composer_path(@todoset) ].each do |path|
      get path
      assert_response :success, path
    end
  end

  test "Outils : « Réglages du projet » ne mène à l'écran React que pour une description que l'éditeur sait garder" do
    project_setup
    get edit_project_path(@project)
    assert_redirected_to "/app/projects/#{@project.id}/settings"

    # Une vidéo ou un cadre intégré traversent l'éditeur (blocs gardés intacts) : l'écran React.
    @project.update!(description: "<div>Voir <iframe src=\"https://exemple.test/video\"></iframe></div>")
    get edit_project_path(@project)
    assert_redirected_to "/app/projects/#{@project.id}/settings"

    # Une image que l'éditeur dépouillerait (adresse relative) : la page v1 reste servie.
    @project.update!(description: "<div>Voir <img src=\"pomme.png\"></div>")
    get edit_project_path(@project)
    assert_response :success
    get edit_project_path(@project, ancienne: 1)
    assert_response :success
  end

  test "Outils : un refus de la page des réglages d'un projet (pas admin) reste le refus, jamais l'écran React" do
    project_setup
    simple = users(:two)
    Membership.find_by!(user: simple, hub: @hub).update!(role: "member")
    @project.project_memberships.find_or_create_by!(user: simple).update!(role: "member")
    sign_out
    sign_in_as simple
    post switch_hub_path(@hub)
    get edit_project_path(@project)
    assert_redirected_to project_path(@project)
  end

  test "Outils : un pointage écrit par la v1 (POST) reste servi, et son retour au reporting mène à l'écran React" do
    project_setup
    @project.update!(time_tracking_enabled: true)
    assert_difference -> { Timesheet.count }, 1 do
      post project_timesheets_path(@project), params: { timesheet: { worked_on: Date.current.to_s, hours: "1.5", description: "Bêchage", billable: "1" } }
    end
    assert_redirected_to project_reporting_path(@project)
    follow_redirect!
    assert_redirected_to "/app/projects/#{@project.id}/reporting"
  end

  test "Projets : un fichier que l'écran React ne lit pas (corbeille, dossier à la corbeille, pièce d'un document) garde sa page v1" do
    project_setup
    under = Recording.compose!(bucket: @project, creator: @user, parent: @vault, recordable: Vault.new, title: "Archives")
    in_folder = file_in(@project, under)
    discarded = file_in(@project, @vault)
    record = file_in(@project, @document)

    # Un fichier d'un sous-dossier se lit en React.
    get upload_path(in_folder)
    assert_redirected_to "/app/projects/#{@project.id}/documents/file/#{in_folder.id}"
    # Une pièce attachée dans un document n'est sous aucun coffre : l'écran React répondrait 404.
    get upload_path(record)
    assert_response :success
    # Corbeille : lue en v1 (bandeau, restauration), pas par l'écran React.
    discarded.update!(status: "trashed", trashed_at: Time.current)
    get upload_path(discarded)
    assert_response :success
    under.update!(status: "trashed", trashed_at: Time.current)
    get upload_path(in_folder)
    assert_response :success, "dans un dossier à la corbeille : hors de l'écran React"
    # Un fichier archivé se lit en React (badge « Archivé »).
    archive = file_in(@project, @vault)
    archive.archive!
    get upload_path(archive)
    assert_redirected_to "/app/projects/#{@project.id}/documents/file/#{archive.id}"
  end

  test "Projets : ?ancienne=1 garde la page v1 d'un fichier, que l'écran React y renvoie (notes à pièce jointe, plus de 100 Mo)" do
    project_setup
    get upload_path(@file)
    assert_redirected_to "/app/projects/#{@project.id}/documents/file/#{@file.id}"
    get upload_path(@file, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=upload-replace-form]", 1
    assert_select "[data-testid=upload-edit-form]", 1

    # La garde passe avant : un fichier d'un autre hub ou inconnu reste un 404 avec le paramètre aussi.
    get upload_path(id: 0, ancienne: 1)
    assert_response :not_found
    elsewhere = Project.create!(hub: @other_hub, name: "Ailleurs", kind: "circle", creator: @user)
    vault = elsewhere.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    get upload_path(file_in(elsewhere, vault), ancienne: 1)
    assert_response :not_found

    # La porte de l'app (`/ouvrir`) y mène aussi, sans boucle, et sans le paramètre elle ouvre l'écran React.
    get "/open/recording/#{@file.id}", params: { ancienne: 1 }
    assert_redirected_to upload_path(@file, ancienne: 1)
    get "/open/recording/#{@file.id}"
    assert_redirected_to "/app/projects/#{@project.id}/documents/file/#{@file.id}"
  end

  test "Projets : le fichier d'un projet modèle garde sa page v1 (l'écran React répondrait 404), sans boucle par /ouvrir" do
    project_setup
    template = Project.create!(hub: @hub, name: "Modèle verger", kind: "circle", creator: @user, is_template: true)
    template.project_memberships.create!(user: @user)
    vault = template.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    file = file_in(template, vault)
    assert_nil LinkV2.app_path(file)

    get upload_path(file)
    assert_response :success

    get "/open/recording/#{file.id}"
    assert_redirected_to upload_path(file)
    get "/open/recording/#{file.id}", params: { ancienne: 1 }
    assert_redirected_to upload_path(file, ancienne: 1)
  end

  test "Projets : /open/recording?ancienne=1 depuis un autre hub choisit le hub du projet et mène à la page v1 ; 404 pour un non-membre" do
    project_setup
    assert @user.memberships.exists?(hub: @other_hub), "le décor suppose un utilisateur membre des deux hubs"
    post switch_hub_path(@other_hub)
    get "/open/recording/#{@file.id}", params: { ancienne: 1 }
    assert_redirected_to upload_path(@file, ancienne: 1)
    follow_redirect! # le hub du projet est posé dans la session : la page v1 est servie, pas un 404
    assert_response :success
    assert_select "[data-testid=upload-edit-form]", 1

    # Non-membre : le projet est sur invitation, et la personne n'est que « Ses projets » dans le hub.
    @project.update!(access: "invite_only")
    member = users(:two)
    Membership.find_by!(user: member, hub: @hub).update!(role: "member", projects_access: "own")
    sign_out
    sign_in_as member
    post switch_hub_path(@hub)
    get "/open/recording/#{@file.id}", params: { ancienne: 1 }
    assert_response :not_found
  end

  test "Projets : enregistrer le formulaire v1 d'un fichier ramène à l'écran React, avec son message" do
    project_setup
    html_before = SpaController.html_path
    SpaController.html_path = file_fixture("spa.html")
    patch upload_path(@file), params: { upload: { title: "Plan 2027", caption: "v2", notes: "<p>Nouvelles notes</p>" } }
    assert_redirected_to upload_path(@file)
    message = flash[:notice]
    assert_equal I18n.t("flash.uploads.updated"), message
    assert_equal "Plan 2027", @file.reload.title
    follow_redirect!
    assert_redirected_to "/app/projects/#{@project.id}/documents/file/#{@file.id}"
    follow_redirect!
    assert_response :success
    assert_equal message, Nokogiri::HTML(response.body).at_css('meta[name="flash-notice"]')["content"]
  ensure
    SpaController.html_path = html_before
  end

  test "chaque page v1 de la liste redirige vers son écran React, en gardant ses paramètres" do
    rows.each do |key, v1, react|
      get v1
      assert_redirected_to react, "#{key} (#{v1})"
    end
  end

  test "Academy : « Nouveau code » et « Noter une idée » de la v1 ouvrent leur formulaire React" do
    get academio_promo_codes_path(nouveau: 1)
    assert_redirected_to "/app/academy/settings/promo-codes/new"
    get academio_ideas_path(nouveau: 1, q: "serre")
    assert_redirected_to "/app/academy/ideas/new"
  end

  test "Academy : le code promo ou l'idée d'un autre hub reste un 404, jamais une redirection" do
    code = @other_hub.promo_codes.create!(code: "AILLEURS", discount_kind: "percent", percent_off: 10)
    idea = @other_hub.idea_notes.create!(title: "Ailleurs")
    [ edit_academio_promo_code_path(code), edit_academio_idea_path(idea) ].each do |path|
      get path
      assert_response :not_found, path
    end
  end

  test "Événements : « Ajouter » depuis le calendrier d'un projet et « Modifier » redirigent vers le composer React, avec l'adresse exacte" do
    event_setup
    event_rows.each do |key, v1, react|
      get v1
      assert_redirected_to react, "#{key} (#{v1})"
    end
  end

  test "Événements : sans date, la redirection n'en invente pas ; une date mal formée n'est pas emportée" do
    event_setup
    get new_schedule_schedule_entry_path(@calendar)
    assert_redirected_to "/app/events/new?hub=#{@hub.id}&return_to=#{calendar_back(@event_project)}&target_project_id=#{@event_project.id}"
    get new_schedule_schedule_entry_path(@calendar, date: "demain")
    assert_redirected_to "/app/events/new?hub=#{@hub.id}&return_to=#{calendar_back(@event_project)}&target_project_id=#{@event_project.id}"
  end

  test "Événements : le retour d'« Annuler » est posé par la garde, un `retour` de la requête tombe" do
    event_setup
    get new_schedule_schedule_entry_path(@calendar, retour: "https://exemple.org/hameconnage")
    assert_redirected_to "/app/events/new?hub=#{@hub.id}&return_to=#{calendar_back(@event_project)}&target_project_id=#{@event_project.id}"
  end

  test "Événements : le calendrier cible est celui de l'adresse, jamais celui de la requête" do
    event_setup
    other = Project.create!(hub: @hub, name: "Potager", kind: "circle", creator: @user)
    other.project_memberships.create!(user: @user)
    get new_schedule_schedule_entry_path(@calendar, target_project_id: other.id)
    assert_redirected_to "/app/events/new?hub=#{@hub.id}&return_to=#{calendar_back(@event_project)}&target_project_id=#{@event_project.id}"
  end

  test "Événements : une séance d'une activité Academy redirige aussi (l'écran React porte sa logistique)" do
    event_setup
    activity = Project.create!(hub: @hub, name: "Stage de taille", kind: "academy", creator: @user)
    activity.project_memberships.create!(user: @user)
    calendar = activity.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    class_session = Recording.compose!(bucket: activity, creator: @user, parent: calendar,
                                recordable: ScheduleEntry.new(starts_at: Time.zone.local(2027, 3, 15, 9)), title: "Jour 1")
    get new_schedule_schedule_entry_path(calendar)
    assert_redirected_to "/app/events/new?hub=#{@hub.id}&return_to=#{calendar_back(activity)}&target_project_id=#{activity.id}"
    get edit_schedule_entry_path(class_session)
    assert_redirected_to "/app/events/#{class_session.id}/edit"
  end

  test "Événements : le calendrier ou l'événement d'un autre hub, ou inconnu, reste un 404 sans Location, jamais une redirection" do
    event_setup
    elsewhere = Project.create!(hub: @other_hub, name: "Ailleurs", kind: "circle", creator: @user)
    calendar = elsewhere.install_tool!(kind: "schedule", name: "Calendari", creator: @user).root_recording
    event = Recording.compose!(bucket: elsewhere, creator: @user, parent: calendar,
                                   recordable: ScheduleEntry.new(starts_at: Time.zone.local(2027, 3, 15, 9)), title: "Ailleurs")
    [ new_schedule_schedule_entry_path(calendar), edit_schedule_entry_path(event),
      new_schedule_schedule_entry_path(schedule_id: 0), edit_schedule_entry_path(id: 0) ].each do |path|
      get path
      assert_response :not_found, path
      assert_nil response.headers["Location"], "#{path} : un 404 ne dit pas que l'élément existe"
    end
  end

  test "Événements : la modale Turbo du calendrier v1, `?ancienne=1` et un événement à la corbeille gardent leur page v1" do
    event_setup
    get new_schedule_schedule_entry_path(@calendar), headers: { "Turbo-Frame" => "schedule_modal" }
    assert_response :success
    assert_select "[data-testid=schedule-composer-modal]", 1
    get edit_schedule_entry_path(@event), headers: { "Turbo-Frame" => "schedule_modal" }
    assert_response :success
    assert_select "[data-testid=schedule-composer-modal]", 1

    get new_schedule_schedule_entry_path(@calendar, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=schedule-entry-new-form]", 1
    get edit_schedule_entry_path(@event, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=schedule-entry-edit-form]", 1

    # La garde passe avant le paramètre : un id inconnu reste un 404 avec lui aussi.
    get edit_schedule_entry_path(id: 0, ancienne: 1)
    assert_response :not_found

    # Ce que l'API de l'écran React ne lit pas (corbeille) ne redirige pas vers un écran qui répondrait 404.
    @event.update!(status: "trashed", trashed_at: Time.current)
    get edit_schedule_entry_path(@event)
    assert_not response.redirect?, "un événement à la corbeille ne mène pas à l'écran React"
  end

  test "Événements : en prise d'identité, le composer est l'écran React" do
    event_setup
    @user.update!(superadmin: true)
    target = users(:two)
    @event_project.project_memberships.find_or_create_by!(user: target)
    post network_impersonations_path, params: { user_id: target.id, hub_id: @hub.id }
    get edit_schedule_entry_path(@event)
    assert_includes response.location.to_s, "/app/events/#{@event.id}/edit"
    get new_schedule_schedule_entry_path(@calendar)
    assert_includes response.location.to_s, "/app/events/new"
  end

  test "Événements : sans connexion, la porte d'entrée, jamais l'écran React" do
    event_setup
    sign_out
    event_rows.each do |key, v1, _|
      get v1
      assert_redirected_to new_session_path, key
    end
  end

  test "Événements : les écritures du composer restent servies par la v1 (create, update, destroy)" do
    event_setup
    assert_difference -> { ScheduleEntry.count }, 1 do
      post schedule_schedule_entries_path(@calendar), params: { schedule_entry: { title: "Greffe", starts_at: "2027-03-20T10:00" } }
    end
    assert_response :redirect
    patch schedule_entry_path(@event), params: { schedule_entry: { title: "Atelier taille 2", starts_at: "2027-03-15T09:00" } }
    assert_equal "Atelier taille 2", @event.reload.title
  end

  # ── « Réglages fin » : sous-pages d'événement, réglages du hub, Réseau, Contacts, Playbook ───────────────────
  # Ce bloc est volontairement séparé des autres : la PR des écrans transverses (#319) touche la même table.

  def late_settings_setup
    event_setup
    @user.update!(superadmin: true) # la page d'édition d'un savoir global est réservée au réseau
    @form = @event.recordable.create_registration_form!(enabled: true)
    @finished_meeting = Recording.compose!(bucket: @event_project, creator: @user, parent: @calendar, title: "Comité d'automne",
                                        recordable: ScheduleEntry.new(starts_at: 3.days.ago.change(hour: 9), all_day: false,
                                                                      meeting_type: @meeting_type))
    @finished_meeting.recordable.update_columns(meeting_started_at: 3.days.ago.change(hour: 9), meeting_ended_at: 3.days.ago.change(hour: 11))
    @notebook = @hub.notebooks.new(created_by: @user)
    @notebook.apply({ title: "La greffe pas à pas", description: "Tout sur la greffe en fente." },
                  pdf: fixture_file_upload("document.pdf", "application/pdf"),
                  author_ids: [ members(:two_member).id ], publish: true)
    @knowledge = @hub.nova_skills.create!(title: "Tarifs", body: "<p>Un scion : 12 €.</p>")
    @global_knowledge = NovaSkill.create!(hub: nil, title: "Savoir du réseau", body: "<p>Pour tous.</p>")
    @hub.ensure_hq!(@user)
    @chapter = PlaybookChapter.compose!(hub: @hub, creator: @user, title: "Notre gouvernance")
    @page_playbook = PlaybookPage.compose!(@chapter, creator: @user, title: "Prise de décision",
                                                       body: "<p>Par consentement.</p>", status: "published")
  end

  def late_settings_rows
    ev = @event.id
    [
      [ "schedule_entries/registration_forms#edit", edit_schedule_entry_registration_form_path(@event),
        "/app/events/#{ev}/registration-form?hub=#{@hub.id}" ],
      [ "schedule_entries/registrations#index", schedule_entry_registrations_path(@event),
        "/app/events/#{ev}/registrations?hub=#{@hub.id}" ],
      [ "schedule_entries/next_editions#new", new_schedule_entry_next_edition_path(@finished_meeting),
        "/app/events/new?hub=#{@hub.id}&next_from=#{@finished_meeting.id}&target_project_id=#{@event_project.id}" ],
      [ "schedule_entries/pages#new", new_schedule_entry_page_path(@event), "/app/meetings/#{ev}" ],
      [ "hub_settings/dashboard#index", hub_settings_root_path, "/app/hub/settings" ],
      [ "hub_settings/trash#index", hub_settings_trash_path, "/app/hub/settings/trash" ],
      [ "hub_settings/templates#index", hub_settings_templates_path(q: "Atelier"), "/app/hub/settings/templates" ],
      [ "hub_settings/templates#archived", archived_hub_settings_templates_path, "/app/hub/settings/templates" ],
      [ "hub_settings/reassignments#new", hub_settings_new_reassignment_path(person_id: users(:two).id, project_id: @event_project.id),
        "/app/hub/settings/reassign?person_id=#{users(:two).id}&project_id=#{@event_project.id}" ],
      [ "hub_settings/notebooks#new", new_hub_settings_notebook_path, "/app/hub/settings/notebooks" ],
      [ "hub_settings/notebooks#show", hub_settings_notebook_path(@notebook), "/app/hub/settings/notebooks" ],
      [ "hub_settings/notebooks#edit", edit_hub_settings_notebook_path(@notebook), "/app/hub/settings/notebooks" ],
      [ "hub_settings/nova_skills#new", new_hub_settings_nova_skill_path, "/app/hub/settings/nova" ],
      [ "hub_settings/nova_skills#edit", edit_hub_settings_nova_skill_path(@knowledge), "/app/hub/settings/nova" ],
      [ "network/nova_skills#edit", edit_network_nova_skill_path(@global_knowledge), "/app/network/nova" ],
      [ "contacto/contacts#edit", edit_contacto_contact_path(@contact), "/app/contacts/#{@contact.id}/edit" ],
      [ "playbook_chapters#edit", edit_playbook_chapter_path(@chapter), "/app/playbook/chapters/#{@chapter.id}/edit" ],
      [ "playbook_pages#edit", edit_playbook_page_path(@page_playbook), "/app/playbook/pages/#{@page_playbook.id}/edit" ]
    ]
  end

  # Un texte riche que l'éditeur de l'app ne sait pas garder : le formulaire v1 reste servi, sans quoi l'écran React
  # renverrait ici et ce serait une boucle.
  LATE_SETTINGS_VIDEO = %(<p>Avant</p><img src="pomme.png">).freeze

  test "Réglages fin : chaque page v1 redirige vers son écran React, avec l'adresse exacte" do
    late_settings_setup
    late_settings_rows.each do |key, v1, react|
      get v1
      assert_redirected_to react, "#{key} (#{v1})"
    end
  end

  # ── Les écrans transverses du hub : Tout, Rapports, Mon activité, Boosts, Signets, Mes heures ──────────────

  def transverse_setup
    return if @transverse_project

    @transverse_project = Project.create!(hub: @hub, name: "Verger de Yvoir", kind: "circle", creator: @user)
    @colleague = users(:two) # membre de Wallonie
    # Un compte qui n'est membre QUE de l'autre hub, et un projet de l'autre hub : de vrais enregistrements d'ailleurs.
    @stranger = User.create!(email_address: "ailleurs-transverse@exemple.org", first_name: "Ève", last_name: "Ailleurs", password: "secret-secret-1")
    @other_hub.memberships.create!(user: @stranger, role: "member")
    @foreign_project = Project.create!(hub: @other_hub, name: "Bosc Català", kind: "circle", creator: users(:two))
  end

  # [clé de la table, route v1, chemin React attendu]
  def transverse_rows
    transverse_setup
    [
      [ "everything#index", everything_path, "/app/everything" ],
      [ "everything#messages", everything_messages_path(person_id: @colleague.id), "/app/everything/messages?person=#{@colleague.id}" ],
      [ "everything#tasks", everything_tasks_path(person_id: @colleague.id), "/app/everything/tasks?person=#{@colleague.id}" ],
      [ "everything#files", everything_files_path(person_id: @colleague.id), "/app/everything/files?person=#{@colleague.id}" ],
      [ "everything#comments", everything_comments_path(person_id: @colleague.id), "/app/everything/comments?person=#{@colleague.id}" ],
      [ "reports#index", reports_path, "/app/finances/timesheets" ],
      [ "reports#upcoming", upcoming_report_path, "/app/tasks/upcoming" ],
      [ "reports#overdue", overdue_report_path, "/app/tasks/overdue" ],
      [ "reports#unassigned", unassigned_report_path, "/app/tasks/unassigned" ],
      [ "reports#throughput", throughput_report_path(days: 90, kind: "card"), "/app/tasks" ],
      [ "reports#timesheets", timesheets_report_path(from: "2026-01-01", to: "2026-03-31", person_id: @colleague.id, project_id: @transverse_project.id),
        "/app/finances/timesheets?from=2026-01-01&person_id=#{@colleague.id}&project_id=#{@transverse_project.id}&to=2026-03-31" ],
      [ "my_activity#index", my_activity_path(q: "Plantation"), "/app/my/activity?q=Plantation" ],
      [ "boosts#index", boosts_path, "/app/" ],
      [ "my_bookmarks#index", my_bookmarks_path, "/app/bookmarks" ],
      [ "my_timesheets#index", my_timesheets_path(from: "2026-01-01", to: "2026-03-31"), "/app/my/timesheets?from=2026-01-01&to=2026-03-31" ],
      # La recherche : un compte de deux hubs emporte le hub de la session (la v1 cherchait dans CE hub).
      [ "search#index", search_path(q: "pommiers"), "/app/search?hub=#{@hub.id}&q=pommiers" ]
    ]
  end

  test "chaque écran transverse du hub de la v1 redirige vers son écran React, avec ses filtres" do
    transverse_rows.each do |key, v1, react|
      get v1
      assert_redirected_to react, "#{key} (#{v1})"
    end
  end

  # Mes tâches et « Ce que j'ai confié » : leur écran React (`/app/my/tasks`) est à parité depuis la PR « Mes tâches ».
  def task_rows
    [
      [ "my_tasks#index", my_tasks_path, "/app/my/tasks?group=project&view=all" ],
      [ "my_tasks#assigned", my_assigned_tasks_path, "/app/my/tasks?view=delegated" ]
    ]
  end

  test "Mes tâches et « Ce que j'ai confié » de la v1 redirigent vers l'écran React, avec le filtre et le dépli des terminées" do
    task_rows.each do |key, v1, react|
      get v1
      assert_redirected_to react, "#{key} (#{v1})"
    end
    get my_tasks_path(completed: "1", q: "  greffons  ")
    assert_redirected_to "/app/my/tasks?q=greffons&view=completed"
    get my_assigned_tasks_path(completed: "1", q: "greffons")
    assert_redirected_to "/app/my/tasks?done=1&q=greffons&view=delegated"
  end

  test "Réglages fin : « Créer la page » mène à la réunion ou à l'événement selon son mode, jamais selon la requête" do
    late_settings_setup
    get new_schedule_entry_page_path(@event, reunion: "false")
    assert_redirected_to "/app/meetings/#{@event.id}"
    @event.recordable.update_columns(meeting_mode: false)
    get new_schedule_entry_page_path(@event, reunion: "true")
    assert_redirected_to "/app/events/#{@event.id}"
  end

  test "Réglages fin : le hub, le calendrier cible et la personne sont ceux de la garde, jamais ceux de la requête" do
    late_settings_setup
    other = Project.create!(hub: @hub, name: "Potager", kind: "circle", creator: @user)
    other.project_memberships.create!(user: @user)
    elsewhere = Project.create!(hub: @other_hub, name: "Ailleurs", kind: "circle", creator: @user)
    foreign = User.create!(email_address: "ailleurs-reassign@exemple.org", first_name: "Ève", last_name: "Ailleurs", password: "secret-secret-1")
    @other_hub.memberships.create!(user: foreign, role: "member")

    get edit_schedule_entry_registration_form_path(@event, hub: @other_hub.id)
    assert_redirected_to "/app/events/#{@event.id}/registration-form?hub=#{@hub.id}"
    get schedule_entry_registrations_path(@event, hub: "x")
    assert_redirected_to "/app/events/#{@event.id}/registrations?hub=#{@hub.id}"
    get new_schedule_entry_next_edition_path(@finished_meeting, target_project_id: other.id, next_from: 0, hub: @other_hub.id)
    assert_redirected_to "/app/events/new?hub=#{@hub.id}&next_from=#{@finished_meeting.id}&target_project_id=#{@event_project.id}"

    get hub_settings_new_reassignment_path(person_id: foreign.id, project_id: elsewhere.id)
    assert_redirected_to "/app/hub/settings/reassign"
    get hub_settings_templates_path(hub: @other_hub.id)
    assert_redirected_to "/app/hub/settings/templates"
  end

  test "Réglages fin : un enregistrement d'un autre hub reste un 404 sans Location, jamais une redirection" do
    late_settings_setup
    elsewhere = Project.create!(hub: @other_hub, name: "Ailleurs", kind: "circle", creator: @user)
    calendar = elsewhere.install_tool!(kind: "schedule", name: "Calendari", creator: @user).root_recording
    event = Recording.compose!(bucket: elsewhere, creator: @user, parent: calendar, title: "Ailleurs",
                                   recordable: ScheduleEntry.new(starts_at: 3.days.ago.change(hour: 9), all_day: false, meeting_type: @other_hub.meeting_types.create!(name: "Comitat")))
    event.recordable.update_columns(meeting_started_at: 3.days.ago, meeting_ended_at: 3.days.ago + 1.hour)
    notebook = @other_hub.notebooks.new(created_by: @user)
    notebook.apply({ title: "Empelt", description: "Text." }, pdf: fixture_file_upload("document.pdf", "application/pdf"), author_ids: [], publish: false)
    know = @other_hub.nova_skills.create!(title: "Preus", body: "<p>x</p>")
    contact = @other_hub.contacts.create!(kind: "person", first_name: "Lia", last_name: "Ailleurs")
    @other_hub.ensure_hq!(@user)
    chapter = PlaybookChapter.compose!(hub: @other_hub, creator: @user, title: "Governança")
    page = PlaybookPage.compose!(chapter, creator: @user, title: "Decisió", body: "<p>x</p>", status: "published")

    [ edit_schedule_entry_registration_form_path(event), schedule_entry_registrations_path(event),
      new_schedule_entry_next_edition_path(event), new_schedule_entry_page_path(event),
      hub_settings_notebook_path(notebook), edit_hub_settings_notebook_path(notebook),
      edit_hub_settings_nova_skill_path(know), edit_network_nova_skill_path(know),
      edit_contacto_contact_path(contact), edit_playbook_chapter_path(chapter), edit_playbook_page_path(page) ].each do |path|
      get path
      assert_response :not_found, path
      assert_nil response.headers["Location"], "#{path} : un 404 ne dit pas que l'élément existe"
    end
  end

  test "Réglages fin : un simple membre du hub garde son refus devant chaque page des réglages et du Playbook" do
    late_settings_setup
    sign_out
    sign_in_as users(:two) # membre de Wallonie, sans le droit d'administrer
    post switch_hub_path(@hub)
    late_settings_rows.select { |key, _, _| key.start_with?("hub_settings/") }.each do |key, v1, _|
      get v1
      assert_redirected_to root_path, "#{key} : un simple membre ne passe pas"
    end
    # Le Playbook : un chapitre passe par la garde `require_playbook_manager` (retour au sommaire avec son message) ;
    # une page par `set_page_editable` (403, comme la v1), jamais par l'écran React.
    get edit_playbook_chapter_path(@chapter)
    assert_redirected_to playbook_path
    assert flash[:alert].present?, "la garde dit pourquoi"
    get edit_playbook_page_path(@page_playbook)
    assert_response :forbidden
  end

  test "Réglages fin : un membre qui ne fait que LIRE le projet de l'événement : 404 sur le formulaire et le pointage, pas d'écran React pour « Créer la page » ni la prochaine édition" do
    late_settings_setup
    @event_project.update!(access: "invite_only")
    reader = users(:two)
    assert_not @event_project.writable_by?(reader)
    sign_out
    sign_in_as reader
    post switch_hub_path(@hub)
    [ edit_schedule_entry_registration_form_path(@event), schedule_entry_registrations_path(@event) ].each do |path|
      get path
      assert_response :not_found, path
      assert_nil response.headers["Location"], path
    end
    [ new_schedule_entry_next_edition_path(@finished_meeting), new_schedule_entry_page_path(@event) ].each do |path|
      get path
      assert_response :success, path
      assert_not response.location.to_s.include?("/app/"), "#{path} : un lecteur n'est pas envoyé vers l'écran React"
    end
  end

  test "Réglages fin : sans connexion, la porte d'entrée, jamais l'écran React" do
    late_settings_setup
    sign_out
    late_settings_rows.each do |key, v1, _|
      get v1
      assert_redirected_to new_session_path, key
    end
  end

  test "Réglages fin : `?ancienne=1` garde la page v1 des sondes de lentille et du banc Lexxy" do
    late_settings_setup
    [ hub_settings_root_path(ancienne: 1), new_hub_settings_nova_skill_path(ancienne: 1),
      edit_hub_settings_nova_skill_path(@knowledge, ancienne: 1), edit_network_nova_skill_path(@global_knowledge, ancienne: 1),
      edit_contacto_contact_path(@contact, ancienne: 1), edit_playbook_chapter_path(@chapter, ancienne: 1),
      edit_playbook_page_path(@page_playbook, ancienne: 1), new_schedule_entry_page_path(@event, ancienne: 1) ].each do |path|
      get path
      assert_response :success, path
    end
    # La garde passe avant le paramètre : un id d'un autre hub reste un 404 avec lui aussi.
    know = @other_hub.nova_skills.create!(title: "Preus", body: "<p>x</p>")
    get edit_hub_settings_nova_skill_path(know, ancienne: 1)
    assert_response :not_found
  end

  test "Réglages fin : un texte que l'éditeur de l'app ne sait pas garder laisse le formulaire v1 servi, sinon l'écran React" do
    late_settings_setup
    item = {
      "la note d'un contact" => [ @contact, "notes", edit_contacto_contact_path(@contact), "/app/contacts/#{@contact.id}/edit" ],
      "le descriptif d'un chapitre" => [ @chapter.recordable, "description", edit_playbook_chapter_path(@chapter), "/app/playbook/chapters/#{@chapter.id}/edit" ],
      "le corps d'une page" => [ @page_playbook.recordable, "body", edit_playbook_page_path(@page_playbook), "/app/playbook/pages/#{@page_playbook.id}/edit" ],
      "le descriptif d'un carnet" => [ @notebook, "description", edit_hub_settings_notebook_path(@notebook), "/app/hub/settings/notebooks" ]
    }
    item.each do |what, (record, name, v1, react)|
      get v1
      assert_redirected_to react, "#{what} : un texte simple mène à l'écran React"
      record.update!(name => LATE_SETTINGS_VIDEO)
      get v1
      assert_response :success, "#{what} : l'image d'adresse relative n'est pas gardée par l'éditeur de l'app, la page v1 reste servie"
      record.reload.update!(name => "<p>Revenu au texte</p>")
      get v1
      assert_redirected_to react, "#{what} : revenu au texte, l'écran React"
    end
  end

  test "Réglages fin : la modale Turbo, la corbeille et le CSV gardent leur page v1 ; la prise d'identité mène à l'écran React" do
    late_settings_setup
    get edit_schedule_entry_registration_form_path(@event), headers: { "Turbo-Frame" => "modal" }
    assert_not response.redirect?, "dans un cadre Turbo, une redirection chargerait l'app dans le cadre"
    get schedule_entry_registrations_path(@event, format: :csv)
    assert_response :success
    assert_equal "text/csv", response.media_type, "le CSV est un fichier : jamais redirigé"

    target = users(:two)
    @event_project.project_memberships.find_or_create_by!(user: target)
    post network_impersonations_path, params: { user_id: target.id, hub_id: @hub.id }
    get schedule_entry_registrations_path(@event)
    assert_includes response.location.to_s, "/app/events/#{@event.id}", "en prise d'identité"
  end

  test "Réglages fin : un événement à la corbeille ne mène pas à un écran React qui répondrait 404" do
    late_settings_setup
    @event.update!(status: "trashed", trashed_at: Time.current)
    [ edit_schedule_entry_registration_form_path(@event), schedule_entry_registrations_path(@event),
      new_schedule_entry_page_path(@event) ].each do |path|
      get path
      assert_not response.redirect? && response.location.to_s.include?("/app/"), "#{path} → #{response.location}"
    end
  end

  test "Réglages fin : « Planifier la prochaine » ne part que d'une édition terminée ; sinon le message v1 reste" do
    late_settings_setup
    get new_schedule_entry_next_edition_path(@event) # sans type ni fin de réunion
    assert_redirected_to schedule_entry_path(@event)
    assert flash[:alert].present?
  end

  test "Réglages fin : les écritures de ces pages restent servies par la v1" do
    late_settings_setup
    patch schedule_entry_registration_form_path(@event, enabled: false)
    assert_not @form.reload.enabled?
    project = Project.create!(hub: @hub, name: "Vieux projet", kind: "circle", creator: @user)
    project.trash!
    patch hub_settings_restore_trashed_project_path(project)
    assert_equal "active", project.reload.status
    post hub_settings_reassignments_path(person_id: @user.id, mass_action: "unassign")
    assert_redirected_to hub_settings_root_path
  end

  test "Mes heures : un preset connu s'emporte, un preset inconnu ou une date illisible tombent, le CSV reste servi" do
    get my_timesheets_path(preset: "quarter")
    assert_redirected_to "/app/my/timesheets?preset=quarter"
    get my_timesheets_path(preset: "decennie", from: "pas-une-date", to: "42")
    assert_redirected_to "/app/my/timesheets"
    get my_timesheets_path(preset: [ "month" ], from: [ "2026-01-01" ])
    assert_redirected_to "/app/my/timesheets"

    get my_timesheets_path(format: :csv, preset: "month")
    assert_response :success
    assert_equal "text/csv", response.media_type
  end

  test "Rapports : le débit mène aux tâches du collectif ; les feuilles de temps que des dates lues" do
    get throughput_report_path(days: 45, kind: "tout-voir")
    assert_redirected_to "/app/tasks"
    get throughput_report_path(days: "7", kind: "todo")
    assert_redirected_to "/app/tasks"
    get throughput_report_path(days: [ "7" ], kind: { x: "card" })
    assert_redirected_to "/app/tasks"

    get timesheets_report_path(from: "n'importe quoi", to: "2026-03-31")
    assert_redirected_to "/app/finances/timesheets?to=2026-03-31"
    get timesheets_report_path
    assert_redirected_to "/app/finances/timesheets"
  end

  test "Tout et Rapports : une personne ou un projet d'un autre hub, ou inconnu, ne s'emporte pas" do
    transverse_setup
    get everything_messages_path(person_id: @stranger.id)
    assert_redirected_to "/app/everything/messages"
    get everything_tasks_path(person_id: 0)
    assert_redirected_to "/app/everything/tasks"
    get everything_files_path(person_id: @stranger.id)
    assert_redirected_to "/app/everything/files"
    get everything_comments_path(person_id: @stranger.id)
    assert_redirected_to "/app/everything/comments"
    get everything_files_path(person_id: [ @colleague.id ])
    assert_redirected_to "/app/everything/files"
    get everything_comments_path(person_id: { x: 1 })
    assert_redirected_to "/app/everything/comments"

    get timesheets_report_path(person_id: @stranger.id, project_id: @foreign_project.id)
    assert_redirected_to "/app/finances/timesheets"
    get timesheets_report_path(person_id: @colleague.id, project_id: @foreign_project.id)
    assert_redirected_to "/app/finances/timesheets?person_id=#{@colleague.id}"
    get timesheets_report_path(person_id: 0, project_id: 0)
    assert_redirected_to "/app/finances/timesheets"
  end

  test "Recherche : tous les filtres de la v1 s'emportent, dans la langue de l'écran React, bornés et nettoyés" do
    transverse_setup
    base = "/app/search?hub=#{@hub.id}"
    get search_path(q: "  pommiers  ", tool: "chats", sort: "most_recent", range: "all_time", person_id: @colleague.id,
                    hide_chats: "1", archived: "1", project_ids: [ @transverse_project.id, @transverse_project.id + 1 ])
    assert_redirected_to "/app/search?archived=1&hub=#{@hub.id}&period=all_time&person=#{@colleague.id}&projects=#{@transverse_project.id}%2C#{@transverse_project.id + 1}&q=pommiers&sort=most_recent&tool=chats&without_chats=1"

    # Les valeurs par défaut ne voyagent pas ; une valeur forgée ou hors liste tombe.
    get search_path(q: "pommiers", tool: "tout-voir", sort: "best_match", range: "last_12_months", hide_chats: "0", archived: "oui",
                    person_id: "1; DROP", project_ids: [ "x", "-3", "0", { a: 1 } ])
    assert_redirected_to "#{base}&q=pommiers"
    get search_path(q: [ "a" ], person_id: [ @colleague.id ], project_ids: { a: 1 }, tool: [ "todos" ])
    assert_redirected_to base

    # Un terme de plus de 200 signes est borné, 20 projets au plus.
    get search_path(q: "p" * 500, project_ids: (1..30).to_a)
    target = Rack::Utils.parse_nested_query(URI(response.location).query)
    assert_equal 200, target["q"].size
    assert_equal (1..20).map(&:to_s), target["projects"].split(",")

    # Le projet courant (Maj+Entrée) est la puce de ce projet et remplace les puces ; sans id valide il tombe.
    get search_path(q: "pommiers", scope: "current", project_id: @transverse_project.id, project_ids: [ 999 ])
    assert_redirected_to "#{base}&projects=#{@transverse_project.id}&q=pommiers"
    get search_path(q: "pommiers", scope: "current", project_id: "abc")
    assert_redirected_to "#{base}&q=pommiers"
  end

  test "Recherche : un compte d'un seul hub n'emporte pas de hub ; un auteur d'un autre hub voyage, l'API l'ignore ensuite" do
    transverse_setup
    single = User.create!(email_address: "seul-recherche@exemple.org", first_name: "Sam", last_name: "Seul", password: "secret-secret-1")
    @hub.memberships.create!(user: single, role: "member")
    sign_out
    sign_in_as single
    post switch_hub_path(@hub)
    get search_path(q: "pommiers", person_id: @stranger.id)
    assert_redirected_to "/app/search?person=#{@stranger.id}&q=pommiers"
  end

  test "Recherche : le panneau de saut (mode=jump) et le cadre Turbo restent servis, sans redirection" do
    get search_path(q: "pommiers", mode: "jump")
    assert_response :success
    assert_select "[data-testid=jump-to-panel]"
    get search_path(q: "pommiers"), headers: { "Turbo-Frame" => "modale" }
    assert_response :success
  end

  test "Mon activité : le filtre s'emporte nettoyé, un filtre vide ou forgé tombe" do
    get my_activity_path(q: "  Chantier  ")
    assert_redirected_to "/app/my/activity?q=Chantier"
    get my_activity_path(q: "   ")
    assert_redirected_to "/app/my/activity"
    get my_activity_path(q: [ "a" ])
    assert_redirected_to "/app/my/activity"
  end

  test "écrans transverses : sans connexion, la porte d'entrée, jamais l'écran React" do
    paths = (transverse_rows + task_rows).map { |_, v1, _| v1 }
    sign_out
    paths.each do |path|
      get path
      assert_redirected_to new_session_path, path
    end
  end

  test "écrans transverses : sans hub choisi, le choix du hub, jamais l'écran React" do
    # Un compte sans hub courant garde la garde de la v1 (`require_hub`) : la redirection vient APRÈS elle.
    new = User.create!(email_address: "sans-hub-transverse@exemple.org", first_name: "Noa", last_name: "Sanshub", password: "secret-secret-1")
    paths = (transverse_rows + task_rows).map { |_, v1, _| v1 }
    sign_out
    sign_in_as new
    paths.each do |path|
      get path
      assert_redirected_to hubs_path, path
    end
  end

  test "écrans transverses : ?ancienne=1 garde la page v1 servie (bancs et sondes qui lisent la page connectée)" do
    transverse_setup
    [ everything_path, everything_messages_path, everything_tasks_path, everything_files_path, everything_comments_path,
      everything_files_path(person_id: @colleague.id), everything_comments_path(person_id: @colleague.id),
      reports_path, upcoming_report_path, overdue_report_path, unassigned_report_path, throughput_report_path, timesheets_report_path,
      my_activity_path, boosts_path, my_bookmarks_path, my_timesheets_path, my_tasks_path, my_assigned_tasks_path,
      search_path(q: "pommiers"), search_path(q: "pommiers", tool: "chats", person_id: @colleague.id) ].each do |path|
      get path, params: { ancienne: 1 }
      assert_response :success, path
    end
  end

  test "écrans transverses : en prise d'identité, l'écran React s'ouvre, avec le bandeau de l'app" do
    @user.update!(superadmin: true)
    post network_impersonations_path, params: { user_id: users(:two).id, hub_id: @hub.id }
    [ everything_path, everything_files_path, everything_comments_path, reports_path, my_activity_path, boosts_path, my_bookmarks_path, my_timesheets_path, my_tasks_path, my_assigned_tasks_path, search_path(q: "pommiers") ].each do |path|
      get path
      assert_includes response.location.to_s, "/app/", path
    end
  end

  test "écrans transverses : les panneaux de la barre, les gestes et le CSV ne redirigent jamais" do
    [ my_tasks_popup_path, my_activity_tray_path, my_bookmarks_tray_path, my_timesheets_tray_path, "/my/events/tray" ].each do |path|
      get path
      assert_response :success, path
    end
  end

  # ── Le calendrier du hub : l'Agenda React (`/calendar`, `/calendar/new`, `/schedules/:id`, `/my/events`) ─────

  def calendar_setup
    return if @agenda_project

    @agenda_project = Project.create!(hub: @hub, name: "Verger de Yvoir", kind: "circle", creator: @user)
    @agenda_project.project_memberships.create!(user: @user)
    @agenda_calendar = @agenda_project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    @pole_agenda = @hub.poles.find_or_create_by!(canonical_key: "academy") { |po| po.label = "Academy" }
    @pole_agenda.update!(enabled: true)
    @own_pole = @hub.poles.create!(label: "Jardin des 4 Sources", enabled: true)
    @agenda_colleague = users(:two) # membre de Wallonie
    # De VRAIS enregistrements d'un autre hub : une personne qui n'est membre que de là-bas, son projet (avec calendrier) et son pôle.
    @agenda_stranger = User.create!(email_address: "ailleurs-agenda@exemple.org", first_name: "Ève", last_name: "Ailleurs", password: "secret-secret-1")
    @other_hub.memberships.create!(user: @agenda_stranger, role: "member")
    @foreign_agenda_project = Project.create!(hub: @other_hub, name: "Bosc Català", kind: "circle", creator: @agenda_stranger, access: "all_access")
    @foreign_agenda_project.project_memberships.create!(user: @agenda_stranger)
    Current.set(user: @agenda_stranger, hub: @other_hub) { @foreign_agenda_project.install_tool!(kind: "schedule", name: "Calendari", creator: @agenda_stranger) }
    @foreign_pole = @other_hub.poles.create!(label: "Pol d'ailleurs", enabled: true)
  end

  # [clé de la table, route v1, chemin React attendu]
  def calendar_rows
    calendar_setup
    [
      [ "calendar#index", calendar_path, "/app/agenda" ],
      [ "calendar#new_event", new_calendar_event_path(date: "2026-12-03"), "/app/events/new?date=2026-12-03&hub=#{@hub.id}" ],
      [ "schedules#show", schedule_path(@agenda_calendar, start: "2026-07-14"), "/app/agenda?date=2026-07-14&projects=#{@agenda_project.id}" ]
    ]
  end

  test "Calendrier : chaque page v1 redirige vers l'Agenda ou le composer React, avec l'adresse exacte" do
    calendar_rows.each do |key, v1, react|
      get v1
      assert_redirected_to react, "#{key} (#{v1})"
    end
  end

  test "Calendrier : tous les filtres de la page v1 s'emportent, dans la langue de l'Agenda" do
    calendar_setup
    get calendar_path(month: "2026-11", scope: "mine", q: "  Taille  ", show: "events_tasks", project_ids: [ @agenda_project.id ],
                      poles: [ @pole_agenda.id, @own_pole.id, "none" ])
    assert_redirected_to "/app/agenda?date=2026-11-01&poles=academy%2Cpole-#{@own_pole.id}%2Ctransversal&projects=#{@agenda_project.id}&q=Taille&scope=mine&show=events_tasks&view=month"

    get calendar_path(person_id: @agenda_colleague.id, scope: "mine", starred: "1", view: "agenda")
    assert_redirected_to "/app/agenda?favorites=1&person=#{@agenda_colleague.id}&scope=mine"
  end

  test "Calendrier : une personne, des projets et des pôles d'un autre hub ne sont jamais emportés (de vrais enregistrements)" do
    calendar_setup
    # La personne n'est pas du hub : le filtre tombe, il ne devient pas celui d'un inconnu.
    get calendar_path(person_id: @agenda_stranger.id)
    assert_redirected_to "/app/agenda"
    # Les pôles d'ailleurs tombent ; le pôle du hub reste.
    get calendar_path(poles: [ @foreign_pole.id, @pole_agenda.id ])
    assert_redirected_to "/app/agenda?poles=academy"
    get calendar_path(poles: [ @foreign_pole.id ])
    assert_redirected_to "/app/agenda"
    # Un projet d'ailleurs ne s'emporte pas, et le filtre ne devient pas « tous les projets » : il ne retient rien.
    get calendar_path(project_ids: [ @foreign_agenda_project.id ])
    assert_redirected_to "/app/agenda?projects=0"
    get calendar_path(project_ids: [ @foreign_agenda_project.id, @agenda_project.id ])
    assert_redirected_to "/app/agenda?projects=#{@agenda_project.id}"
  end

  test "Calendrier : les paramètres sont bornés (mois, recherche, affichage, valeurs forgées)" do
    calendar_setup
    get calendar_path(q: "x" * 400, show: "n_importe_quoi", scope: "tout")
    assert_redirected_to "/app/agenda?q=#{'x' * 100}"
    get calendar_path(view: "calendar")
    assert_redirected_to "/app/agenda?view=month"
    get calendar_path(month: "pas-un-mois")
    assert_redirected_to(%r{/app/agenda\?date=\d{4}-\d{2}-01&view=month\z})
    # Un tableau ou un hash là où l'on attend une valeur simple ne casse rien et ne s'emporte pas.
    get calendar_path(person_id: [ @agenda_colleague.id ], q: [ "a" ], starred: "1", project_ids: { a: 1 }, poles: { a: 1 })
    assert_redirected_to "/app/agenda?projects=0"
  end

  test "Calendrier : le calendrier d'un projet d'un autre hub reste un 404 sans Location, jamais une redirection" do
    calendar_setup
    calendar = @other_hub.projects.find_by!(name: "Bosc Català").tools.find_by!(kind: "schedule").root_recording
    get schedule_path(calendar)
    assert_response :not_found
    assert_nil response.headers["Location"]
    get schedule_path(0)
    assert_response :not_found
  end

  test "Calendrier : sans connexion la porte d'entrée, sans hub le choix du hub, jamais l'Agenda" do
    paths = calendar_rows.map { |_, v1, _| v1 }
    sign_out
    paths.each do |path|
      get path
      assert_redirected_to new_session_path, path
    end
    new = User.create!(email_address: "sans-hub-agenda@exemple.org", first_name: "Noa", last_name: "Sanshub", password: "secret-secret-1")
    sign_in_as new
    paths.each do |path|
      get path
      assert_redirected_to hubs_path, path
    end
  end

  test "Calendrier : sans projet où écrire, « nouvel événement » garde son refus et ne mène pas au composer" do
    calendar_setup
    single = User.create!(email_address: "seul-agenda@exemple.org", first_name: "Sam", last_name: "Seul", password: "secret-secret-1")
    @other_hub.memberships.create!(user: single, role: "member")
    sign_out
    sign_in_as single
    post switch_hub_path(@other_hub)
    Project.where(hub: @other_hub).update_all(access: "invite_only")
    get new_calendar_event_path(date: "2026-12-03")
    assert_redirected_to calendar_path
    assert flash[:alert].present?, "la garde dit pourquoi"
  end

  test "Calendrier : ?ancienne=1 garde la page v1, la modale Turbo et le flux iCal restent servis, la prise d'identité mène à l'Agenda" do
    calendar_setup
    get calendar_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=calendar-toolbar-1]"
    get new_calendar_event_path(ancienne: 1)
    assert_response :success
    get new_calendar_event_path(date: "2026-12-03"), headers: { "Turbo-Frame" => "schedule_modal" }
    assert_response :success
    get schedule_path(@agenda_calendar, start: "2026-07-14", ancienne: 1)
    assert_redirected_to calendar_path(project_ids: [ @agenda_project.id ], month: "2026-07", ancienne: 1)

    token = @user.signed_id(purpose: :calendar_feed)
    get calendar_feed_path(token: token, hub_id: @hub.id)
    assert_response :success
    assert_equal "text/calendar", response.media_type

    @user.update!(superadmin: true)
    post network_impersonations_path, params: { user_id: users(:two).id, hub_id: @hub.id }
    get calendar_path
    assert_includes response.location.to_s, "/app/agenda"
  end

  test "Calendrier : la création depuis la modale v1 garde la page v1 d'arrivée, sinon elle mène à l'Agenda" do
    calendar_setup
    params = { project_id: @agenda_project.id, event: { title: "Visite", starts_at: Time.zone.parse("2026-11-12 10:00"), all_day: "0", recurrence: "none" } }
    post calendar_events_path, params: params
    assert_redirected_to calendar_path(month: "2026-11")
    follow_redirect!
    assert_redirected_to "/app/agenda?date=2026-11-01&view=month"
    post calendar_events_path(ancienne: 1), params: params
    assert_redirected_to calendar_path(month: "2026-11", ancienne: 1)
  end

  # Les dernières pages v1 servies faute de parité : leur écran React existe maintenant (PR « restes »).
  def leftover_setup
    @leftover_project = Project.create!(hub: @hub, name: "Verger des restes", kind: "circle", creator: @user)
    @leftover_project.project_memberships.create!(user: @user)
    @channel = @leftover_project.install_tool!(kind: "campfire", name: "Chat", creator: @user)
    @agenda = @leftover_project.install_tool!(kind: "schedule", creator: @user)
    @empty_list = Recording.compose!(bucket: @leftover_project, creator: @user, recordable: ParticipantList.new, title: "Participants")
    # Une inscription à une session Academy (la fiche d'inscription) et une dans un outil Participants hors session.
    @leftover_session = Project.create!(hub: @hub, name: "Taille d'hiver des restes", kind: "academy", creator: @user)
    @leftover_session.project_memberships.create!(user: @user)
    @session_list = @leftover_session.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    @registration = register_leftovers!(@leftover_session, @session_list, "Ada")
    @survivor = users(:two)
    @absorbed = User.create!(email_address: "doublon@exemple.org", first_name: "Doublon", last_name: "Exemple", password: "secret-secret-1")
    @hub.memberships.create!(user: @absorbed, role: "member")
  end

  def register_leftovers!(project, list, first_name, hub: @hub)
    contact = hub.contacts.create!(kind: "person", first_name: first_name, last_name: "Exemple", email: "#{first_name.downcase}-restes@exemple.org")
    Recording.compose!(bucket: project, creator: @user, parent: list,
                       recordable: Participant.new(contact: contact, status: "registered", source: "manual"), title: contact.display_name)
  end

  def leftover_rows
    base = "/app/projects/#{@leftover_project.id}"
    [
      [ "academio/documents#show", academio_documents_path, "/app/academy/documents" ],
      [ "participants#edit", edit_participant_path(@registration), "/app/academy/sessions/#{@session_list.id}/registrations/#{@registration.id}" ],
      [ "tools#edit", edit_project_tool_path(@leftover_project, @channel), "#{base}/settings/tools/#{@channel.id}" ],
      [ "hubs#index", hubs_path, "/app/hubs" ],
      [ "hub_settings/finance_categories#index", hub_settings_finance_categories_path, "/app/hub/settings/finance-categories" ],
      [ "adminland/people_merges#new", adminland_new_people_merge_path(survivor_id: @survivor.id, absorbed_id: @absorbed.id),
        "/app/hub/settings/people-merges?absorbed_id=#{@absorbed.id}&survivor_id=#{@survivor.id}" ],
      [ "participant_lists#show", participant_list_path(@empty_list), base ]
    ]
  end

  test "les derniers restes de la v1 redirigent vers leur écran React" do
    leftover_setup
    leftover_rows.each do |key, v1, react|
      get v1
      assert_redirected_to react, "#{key} (#{v1})"
    end
    get edit_project_tool_path(@leftover_project, @agenda)
    assert_redirected_to "/app/projects/#{@leftover_project.id}/settings/tools/#{@agenda.id}"
  end

  test "restes : `?ancienne=1` et le cadre Turbo gardent la page v1 ; la prise d'identité mène à l'écran React" do
    leftover_setup
    [ edit_project_tool_path(@leftover_project, @channel), hubs_path, hub_settings_finance_categories_path,
      adminland_new_people_merge_path(survivor_id: @survivor.id, absorbed_id: @absorbed.id), participant_list_path(@empty_list) ].each do |path|
      get path, params: { ancienne: 1 }
      assert_not response.redirect?, "#{path} ?ancienne=1 → #{response.location}"
    end
    get edit_project_tool_path(@leftover_project, @channel), headers: { "Turbo-Frame" => "tool_edit" }
    assert_not response.redirect?, "un cadre Turbo n'est jamais redirigé"

    @user.update!(superadmin: true)
    @leftover_project.project_memberships.find_or_create_by!(user: @survivor)
    post network_impersonations_path, params: { user_id: @survivor.id, hub_id: @hub.id }
    get hubs_path
    assert_redirected_to "/app/hubs"
  end

  test "restes : sans droit le refus reste un refus, sans connexion la porte d'entrée" do
    leftover_setup
    sign_out
    leftover_rows.each do |key, v1, _|
      get v1
      assert_redirected_to new_session_path, key
    end
    sign_in_as @survivor
    post switch_hub_path(@hub)
    [ hub_settings_finance_categories_path, adminland_new_people_merge_path ].each do |path|
      get path
      assert_redirected_to root_path, "#{path} : un simple membre ne passe pas"
    end
  end

  test "restes : un outil ou un projet d'un autre hub reste un 404, jamais une redirection" do
    leftover_setup
    foreign = Project.create!(hub: @other_hub, name: "Ailleurs", kind: "circle", creator: @user)
    channel = foreign.install_tool!(kind: "campfire", name: "Chat", creator: @user)
    list = Recording.compose!(bucket: foreign, creator: @user, recordable: ParticipantList.new, title: "Participants")
    [ edit_project_tool_path(foreign, channel), participant_list_path(list), edit_project_tool_path(@leftover_project, 0) ].each do |path|
      get path
      assert_response :not_found, path
    end
  end

  test "restes : la fusion n'emporte dans l'adresse que des membres du hub" do
    leftover_setup
    foreign = User.create!(email_address: "ailleurs-fusion@exemple.org", first_name: "Ève", last_name: "Ailleurs", password: "secret-secret-1")
    @other_hub.memberships.create!(user: foreign, role: "member")
    get adminland_new_people_merge_path(survivor_id: @survivor.id, absorbed_id: foreign.id)
    assert_not_includes response.location.to_s, foreign.id.to_s
  end

  test "restes : sans hub, `/hubs` garde la page v1 « Aucun hub »" do
    sign_out
    single = User.create!(email_address: "sans-hub@exemple.org", first_name: "Sans", last_name: "Hub", password: "secret-secret-1")
    sign_in_as single
    get hubs_path
    assert_not response.redirect? && response.location.to_s.include?("/app/"), response.location.to_s
  end

  test "fiche d'inscription : `?ancienne=1` et le cadre Turbo gardent la page v1 ; le message d'un geste traverse la redirection" do
    leftover_setup
    get edit_participant_path(@registration, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=registration-form]"
    get edit_participant_path(@registration), headers: { "Turbo-Frame" => "fiche" }
    assert_response :success

    # Un geste v1 posté sans `?ancienne=1` finit sur la fiche, qui mène à l'écran React avec son message.
    post create_payment_participant_path(@registration)
    assert_redirected_to edit_participant_path(@registration)
    message = flash[:notice] || flash[:alert]
    assert_predicate message, :present?
    get edit_participant_path(@registration)
    assert_redirected_to "/app/academy/sessions/#{@session_list.id}/registrations/#{@registration.id}"
    assert_equal message, flash[:notice] || flash[:alert], "le message survit à la redirection"

    # Posté depuis la page v1, le geste y revient.
    post create_payment_participant_path(@registration, ancienne: 1)
    assert_redirected_to edit_participant_path(@registration, ancienne: 1)
  end

  test "fiche d'inscription : en prise d'identité, l'écran React s'ouvre" do
    leftover_setup
    @user.update!(superadmin: true)
    @leftover_session.project_memberships.find_or_create_by!(user: @survivor)
    post network_impersonations_path, params: { user_id: @survivor.id, hub_id: @hub.id }
    get edit_participant_path(@registration)
    assert_includes response.location.to_s, "/app/academy/"
  end

  # Un ancien outil Participants posé sur un projet qui n'est pas une session Academy : sa fiche d'inscription et sa liste
  # ont leur écran React (`/app/projects/:projet/participants/:liste`), avec les exceptions habituelles.
  def participant_tool_setup
    leftover_setup
    @tool_project = Project.create!(hub: @hub, name: "Cercle des inscrits", kind: "circle", creator: @user)
    @tool_project.project_memberships.create!(user: @user)
    @tool = @tool_project.install_tool!(kind: "participant_list", name: "Participants", creator: @user)
    @tool_list = @tool.root_recording
    @outside = register_leftovers!(@tool_project, @tool_list, "Hugo")
    @tool_base = "/app/projects/#{@tool_project.id}/participants/#{@tool_list.id}"
  end

  test "fiche d'inscription : une inscription d'un outil Participants hors session mène à sa fiche React" do
    participant_tool_setup
    get edit_participant_path(@outside)
    assert_redirected_to "#{@tool_base}/registrations/#{@outside.id}"
    # Ni le projet ni la liste ne viennent de la requête.
    get edit_participant_path(@outside, projet: 999_999, liste: 999_999)
    assert_redirected_to "#{@tool_base}/registrations/#{@outside.id}"
    # Un geste v1 posté sans `?ancienne=1` finit sur la fiche, qui mène à l'écran React avec son message.
    post create_payment_participant_path(@outside)
    assert_redirected_to edit_participant_path(@outside)
    message = flash[:notice] || flash[:alert]
    get edit_participant_path(@outside)
    assert_redirected_to "#{@tool_base}/registrations/#{@outside.id}"
    assert_equal message, flash[:notice] || flash[:alert], "le message survit à la redirection"
  end

  test "fiche d'inscription d'un outil Participants : `?ancienne=1` et le cadre Turbo gardent la page v1 ; la prise d'identité mène à l'écran React" do
    participant_tool_setup
    get edit_participant_path(@outside, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=registration-form]"
    get edit_participant_path(@outside), headers: { "Turbo-Frame" => "fiche" }
    assert_response :success

    @user.update!(superadmin: true)
    @tool_project.project_memberships.find_or_create_by!(user: @survivor)
    post network_impersonations_path, params: { user_id: @survivor.id, hub_id: @hub.id }
    get edit_participant_path(@outside)
    assert_includes response.location.to_s, "/app/projects/#{@tool_project.id}/participants/"
  end

  test "fiche d'inscription d'un outil Participants : un outil éteint ou un gabarit gardent la page v1" do
    participant_tool_setup
    @tool.update!(enabled: false)
    get edit_participant_path(@outside)
    assert_response :success
    assert_select "[data-testid=registration-form]"
    get participant_list_path(@tool_list)
    assert_not response.redirect? && response.location.to_s.include?("/app/projects/#{@tool_project.id}/participants"), "un outil éteint garde la page v1"
    @tool.update!(enabled: true)

    @tool_project.update_columns(is_template: true)
    get edit_participant_path(@outside)
    assert_response :success, "un gabarit n'a pas d'écran React"
  end

  test "fiche d'inscription d'un outil Participants : un autre hub reste un 404 sans Location, un projet fermé s'ouvre en lecture seule (vrais enregistrements)" do
    participant_tool_setup
    elsewhere = Project.create!(hub: @other_hub, name: "Cercle ailleurs", kind: "circle", creator: @user)
    list = Recording.compose!(bucket: elsewhere, creator: @user, recordable: ParticipantList.new, title: "Participants")
    foreign = register_leftovers!(elsewhere, list, "Zoé", hub: @other_hub)
    [ edit_participant_path(foreign), edit_participant_path(foreign, ancienne: 1) ].each do |path|
      get path
      assert_response :not_found, path
      assert_nil response.headers["Location"], "#{path} : un 404 ne dit pas que l'inscription existe"
    end

    # Un projet sur invitation reste ouvert en lecture seule aux autres membres du hub (#1170) : la v1 le sert, React aussi.
    @tool_project.update!(access: "invite_only")
    sign_out
    sign_in_as @survivor
    post switch_hub_path(@hub)
    get edit_participant_path(@outside)
    assert_redirected_to "#{@tool_base}/registrations/#{@outside.id}"
  end

  test "fiche d'inscription : une inscription d'un autre hub, ou d'une session fermée, reste un 404 sans Location (vrais enregistrements)" do
    leftover_setup
    elsewhere = Project.create!(hub: @other_hub, name: "Session ailleurs", kind: "academy", creator: @user)
    list = elsewhere.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    foreign = register_leftovers!(elsewhere, list, "Zoé", hub: @other_hub)
    [ edit_participant_path(foreign), edit_participant_path(foreign, ancienne: 1), edit_participant_path(0) ].each do |path|
      get path
      assert_response :not_found, path
      assert_nil response.headers["Location"], "#{path} : un 404 ne dit pas que l'inscription existe"
    end

    # Une session Academy est fermée aux non-invité·es : le refus reste un refus.
    sign_out
    sign_in_as @survivor
    post switch_hub_path(@hub)
    get edit_participant_path(@registration)
    assert_response :not_found
    assert_nil response.headers["Location"]
  end

  test "un outil Participants qui porte des inscriptions, des tarifs ou des packs mène à son écran React (`?collect=` voyage)" do
    participant_tool_setup
    category = Recording.compose!(bucket: @tool_project, creator: @user, parent: @tool_list,
                                   recordable: ParticipantCategory.new(label: "Plein tarif", price_cents: 25000, quota: 8), title: "Plein tarif")
    assert category.persisted?
    base = @tool_base
    get participant_list_path(@tool_list)
    assert_redirected_to base
    get participant_list_path(@tool_list, collect: category.id)
    assert_redirected_to "#{base}?collect=#{category.id}"
    get participant_list_path(@tool_list, collect: "x<script>")
    assert_redirected_to base, "`collect` ne voyage que s'il est un identifiant"
    # Le projet et la marque « avec données » ne viennent jamais de la requête.
    get participant_list_path(@tool_list, projet: 999_999, data: 1)
    assert_redirected_to base
  end

  test "un outil Participants vide mène toujours à l'accueil du projet, quoi que dise la requête" do
    leftover_setup
    get participant_list_path(@empty_list, data: 1, projet: 999_999)
    assert_redirected_to "/app/projects/#{@leftover_project.id}"
  end

  test "un outil Participants qui porte des données garde la page v1 : `?ancienne=1`, le cadre Turbo, un gabarit, un outil éteint ; la prise d'identité mène à l'écran React" do
    participant_tool_setup
    Recording.compose!(bucket: @tool_project, creator: @user, parent: @tool_list,
                       recordable: ParticipantCategory.new(label: "Plein tarif", price_cents: 25000, quota: 8), title: "Plein tarif")
    get participant_list_path(@tool_list, ancienne: 1)
    assert_response :success
    get participant_list_path(@tool_list), headers: { "Turbo-Frame" => "liste" }
    assert_response :success

    @tool.update!(enabled: false)
    get participant_list_path(@tool_list)
    assert_response :success, "un outil éteint n'a pas d'onglet React"
    @tool.update!(enabled: true)

    @user.update!(superadmin: true)
    @tool_project.project_memberships.find_or_create_by!(user: @survivor)
    post network_impersonations_path, params: { user_id: @survivor.id, hub_id: @hub.id }
    get participant_list_path(@tool_list)
    assert_includes response.location.to_s, "/app/projects/#{@tool_project.id}/participants/", "en prise d'identité"
  end

  test "la table RedirectionReact n'a pas d'entrée sans ligne ici, ni l'inverse (sauf les fils, testés à part)" do
    project_setup
    late_settings_setup
    transverse_setup
    leftover_setup
    assert_equal (ReactRedirect::ENTRIES.keys.reject { |key| key.start_with?("my_semisto/") } - [ "academio/experience_conversations#show" ]).sort, (rows + settings_rows + project_rows + tool_rows + project_page_rows + action_rows + event_rows + transverse_rows + late_settings_rows + calendar_rows + task_rows + leftover_rows).map(&:first).sort
  end

  test "le fil d'une conversation Experience : id du hub redirigé vers son fil React" do
    relay = experience_relay!("Lou")
    get academio_experience_conversation_path(relay)
    assert_redirected_to "/app/academy/experience/messages/#{relay.id}"
    assert_equal "/app/academy/experience/messages/42", ReactRedirect.path("academio/experience_conversations#show", {}, id: 42)
  end

  test "le fil d'une conversation Experience d'un autre hub ou inconnu reste un 404" do
    elsewhere = experience_relay!("Zoé")
    elsewhere.update_columns(hub_id: @other_hub.id)
    [ academio_experience_conversation_path(elsewhere), academio_experience_conversation_path(0) ].each do |path|
      get path
      assert_response :not_found, path
    end
  end

  test "sans grant, la lentille refuse : jamais une redirection vers l'écran React" do
    sign_out
    sign_in_as users(:two) # membre du hub, sans aucun grant de lentille
    post switch_hub_path(@hub)
    rows.reject { |key, _, _| key.start_with?("account#") }.each do |key, v1, _|
      get v1
      assert_redirected_to root_path, "#{key} sans grant doit renvoyer à la racine (refus), pas à l'écran React"
    end
  end

  test "sans connexion, la porte d'entrée, jamais l'écran React" do
    sign_out
    rows.each do |key, v1, _|
      get v1
      assert_redirected_to new_session_path, key
    end
  end

  test "un id d'un autre hub reste un 404 et ne révèle rien" do
    type = @other_hub.training_types.create!(name: "Ailleurs")
    venue = @other_hub.training_locations.create!(name: "Là-bas")
    other = @other_hub.contacts.create!(kind: "person", first_name: "Zoé", email: "zoe@exemple.org")
    type_experience = @other_hub.training_types.create!(name: "Experience ailleurs", experience: true)
    slot = @other_hub.experience_slots.create!(training_type: type_experience, date: Date.new(2027, 4, 10),
                                                  start_time: "10:00", end_time: "14:00")
    @import.update_columns(hub_id: @other_hub.id) # l'import de ce test appartient maintenant à l'autre hub
    expense_elsewhere = @other_hub.expenses.create!(name: "Ailleurs", amount_excl_vat_euros: "1", vat_rate: "0", status: "planned",
                                                   payment_type: "bank_transfer")
    revenue_elsewhere = @other_hub.revenues.create!(name: "Ailleurs", amount_excl_vat_euros: "1", vat_rate: "0", status: "draft",
                                                  payment_method: "bank_transfer")
    structure_elsewhere = @other_hub.structures.create!(name: "Ailleurs ASBL")
    fiscal_year_elsewhere = @other_hub.fiscal_years.create!(structure: structure_elsewhere, starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31))
    [ academio_activity_path(type), edit_academio_location_path(venue), academio_contact_path(other),
      edit_academio_contact_path(other), academio_type_workflow_path(type), contacto_contact_path(other), edit_academio_experience_slot_path(slot),
      new_contacto_merge_path(contact_id: other.id), administratio_coda_import_path(@import),
      administratio_expense_path(expense_elsewhere), administratio_revenue_path(revenue_elsewhere),
      administratio_fiscal_year_path(fiscal_year_elsewhere), annexe_administratio_fiscal_year_path(fiscal_year_elsewhere) ].each do |path|
      get path
      assert_response :not_found, path
    end
  end

  test "Administratio, partie 2 : un id, une structure ou un pôle d'un autre hub ne s'emporte pas, une vente d'ailleurs est un 404" do
    elsewhere = @other_hub.structures.create!(name: "Ailleurs ASBL")
    product_elsewhere = @other_hub.shop_products.create!(name: "Autre", price_euros: "1", vat_rate: "6")
    sale_elsewhere = @other_hub.shop_sales.create!(sold_at: Date.current, payment_method: "bank_card",
                                                   items_attributes: [ { shop_product_id: product_elsewhere.id, quantity: 1 } ])
    invoice_elsewhere = @other_hub.billit_invoices.create!(billit_order_id: "999", direction: "cost", total_incl_vat_cents: 100)
    pole_elsewhere = @other_hub.poles.create!(label: "Ailleurs", enabled: true)

    get administratio_general_assemblies_path(structure_id: elsewhere.id)
    assert_redirected_to "/app/administration/assemblies"
    get new_administratio_general_assembly_path(structure_id: elsewhere.id)
    assert_redirected_to "/app/administration/assemblies?record=new"
    get administratio_peppol_invoices_path(facture: invoice_elsewhere.id)
    assert_redirected_to "/app/administration/peppol"
    get administratio_products_path(piece: product_elsewhere.id)
    assert_redirected_to "/app/administration/products"
    get administratio_sales_path(piece: sale_elsewhere.id)
    assert_redirected_to "/app/administration/sales"
    [ administratio_sale_path(sale_elsewhere), administratio_edit_invoice_email_path(elsewhere, @pole),
      administratio_edit_invoice_email_path(@structure, pole_elsewhere) ].each do |path|
      get path
      assert_response :not_found, path
    end
  end

  test "Administratio, partie 2 : la vue « traitées » de Peppol et la facture déjà traitée" do
    get administratio_peppol_invoices_path(vue: "traitees")
    assert_redirected_to "/app/administration/peppol?view=processed"
    get administratio_peppol_invoices_path(vue: "autre")
    assert_redirected_to "/app/administration/peppol"
  end

  test "Administratio, partie 2 : ce que l'écran React n'offre pas encore reste servi (pas de boucle)" do
    # Échéancier : `?ancienne=1`, la page de mesure des sondes de lentilles (la page n'est plus l'écran de tous les jours,
    # mais reste une page v1 d'Administratif).
    get administratio_deadlines_path(ancienne: 1)
    assert_response :success
    # La fiche d'une vente dans le panneau (Turbo Frame) reste servie.
    get administratio_sale_path(@sale), headers: { "Turbo-Frame" => "document_modal" }
    assert_response :success
  end

  test "Comptoir, AG, barème et gestes d'un membre : les panneaux (Turbo Frame) et les formulaires refusés restent servis, jamais de boucle" do
    frame = { "Turbo-Frame" => "document_modal" }
    [ new_administratio_sale_path, edit_administratio_sale_path(@sale), new_administratio_product_path, edit_administratio_product_path(@product),
      edit_type_administratio_member_path(@membership), edit_fee_administratio_member_path(@membership), edit_registry_administratio_member_path(@membership),
      edit_emails_administratio_member_path(@membership), from_contacts_administratio_members_path ].each do |path|
      get path, headers: frame
      assert_response :success, path
    end
    # Un formulaire v1 refusé se réaffiche avec son erreur (la saisie n'est pas perdue dans une redirection).
    post administratio_sales_path, params: { sale: { sold_at: Date.current, payment_method: "cash" } }
    assert_response :unprocessable_entity
    post administratio_general_assemblies_path, params: { general_assembly: { held_on: "", title: "Sans date" } }
    assert_response :unprocessable_entity
    patch update_registry_administratio_member_path(@membership), params: { member_enrollment: { left_on: Date.current, leave_reason: "" } }
    assert_response :unprocessable_content
  end

  test "Comptoir, AG, barème et gestes d'un membre : un enregistrement d'un autre hub est un 404 sans Location, jamais une redirection" do
    membership_elsewhere = member_enrollments(:one_catalunya)
    product_elsewhere = @other_hub.shop_products.create!(name: "Autre", price_euros: "1", vat_rate: "6")
    sale_elsewhere = @other_hub.shop_sales.create!(sold_at: Date.current, payment_method: "bank_card",
                                                   items_attributes: [ { shop_product_id: product_elsewhere.id, quantity: 1 } ])
    assembly_elsewhere = @other_hub.general_assemblies.create!(held_on: Date.current)
    [ edit_type_administratio_member_path(membership_elsewhere), edit_fee_administratio_member_path(membership_elsewhere),
      edit_registry_administratio_member_path(membership_elsewhere), edit_emails_administratio_member_path(membership_elsewhere),
      edit_administratio_sale_path(sale_elsewhere), edit_administratio_product_path(product_elsewhere),
      edit_administratio_general_assembly_path(assembly_elsewhere) ].each do |path|
      get path
      assert_response :not_found, path
      assert_nil response.location, path
    end
  end

  test "Comptoir, AG et gestes d'un membre : l'adresse React ne reprend que ce que la garde a retrouvé, jamais ce que la requête forge" do
    elsewhere = @other_hub.structures.create!(name: "Ailleurs ASBL")
    membership_elsewhere = member_enrollments(:one_catalunya)
    # L'AG est ouverte avec SA structure, pas celle de la requête.
    get edit_administratio_general_assembly_path(@assembly, structure_id: elsewhere.id)
    assert_redirected_to "/app/administration/assemblies?record=#{@assembly.id}&structure_id=#{@structure.id}"
    # Le membre ouvert est celui de l'adresse, le geste celui de la page : ni `record` ni `gesture` de la requête.
    get edit_type_administratio_member_path(@membership, piece: membership_elsewhere.id, geste: "payer")
    assert_redirected_to "/app/administration/members?intent=type&record=#{@membership.id}"
    # « Nouvelle vente », « Nouveau produit » et « Nouvelle période » n'emportent rien de la requête.
    get new_administratio_sale_path(piece: @sale.id, mode: "modifier", exercice: 2020)
    assert_redirected_to "/app/administration/sales?record=new"
    get new_administratio_product_path(piece: @product.id)
    assert_redirected_to "/app/administration/products?record=new"
    get new_administratio_membership_fee_rate_path(structure_id: elsewhere.id)
    assert_redirected_to "/app/administration/members/fee-scale?new=1"
  end

  test "Promotion de contacts, barème et adresses d'un membre : sans être admin du hub, le refus reste un refus (jamais l'écran React)" do
    Membership.find_by!(user: @user, hub: @hub).update_column(:role, "member")
    get from_contacts_administratio_members_path
    assert_redirected_to administratio_members_path
    assert flash[:alert].present?
    get new_administratio_membership_fee_rate_path
    assert_redirected_to administratio_membership_fee_rates_path
    assert flash[:alert].present?
    get edit_emails_administratio_member_path(@membership)
    assert_redirected_to administratio_members_path(piece: @membership.id)
    assert flash[:alert].present?
    # Le changement de type, la cotisation et le registre restent ouverts à la lentille : ils vont au tiroir.
    get edit_type_administratio_member_path(@membership)
    assert_redirected_to "/app/administration/members?intent=type&record=#{@membership.id}"
  end

  test "Rapprochement, Mouvements et pièces : les panneaux (Turbo Frame) restent servis, jamais de boucle" do
    frame = { "Turbo-Frame" => "document_modal" }
    get administratio_transaction_path(@transaction), headers: frame
    assert_response :success
    get edit_administratio_expense_path(@expense), headers: frame
    assert_response :success
    get edit_administratio_revenue_path(@revenue), headers: frame
    assert_response :success
    get administratio_reconciliation_path(tx: @transaction.id), headers: { "Turbo-Frame" => "reconcile_detail" }
    assert_response :success
    get reconcile_panel_administratio_transaction_path(@transaction)
    assert_response :success
  end

  test "Rapprochement : compte, mois, sens, vue et mouvement d'un autre hub ou forgés ne s'emportent pas" do
    elsewhere = CashAccount.cash_register_for(@other_hub)
    tx_elsewhere = elsewhere.transactions.create!(date: Date.current, amount_euros: "5", direction: "out", counterpart: "Ailleurs")
    get administratio_reconciliation_path(account: elsewhere.id, tx: tx_elsewhere.id, following: tx_elsewhere.id, month: "pas-un-mois", direction: "sideways", vue: "autre", page: "abc")
    assert_redirected_to "/app/administration/reconciliation?fiscal_year=#{@year}"
    get "/administratio/reconciliation?account[]=#{@cash_register.id}&tx[x]=#{@transaction.id}&q[]=a&month[]=2026-03"
    assert_redirected_to "/app/administration/reconciliation?fiscal_year=#{@year}"
    # Un mouvement déjà traité cède la place au suivant, comme la page v1.
    processed = @cash_register.transactions.create!(date: Date.current, amount_euros: "11", direction: "out", status: "ignored")
    get administratio_reconciliation_path(tx: processed.id, following: @transaction.id)
    assert_redirected_to "/app/administration/reconciliation?fiscal_year=#{@year}&record=#{@transaction.id}"
  end

  test "Mouvements : compte, mouvement et onglet d'un autre hub ou hors liste ne s'emportent pas, un mouvement d'ailleurs est un 404" do
    elsewhere = CashAccount.cash_register_for(@other_hub)
    tx_elsewhere = elsewhere.transactions.create!(date: Date.current, amount_euros: "5", direction: "out", counterpart: "Ailleurs")
    get administratio_transactions_path(cash_account_id: elsewhere.id, piece: tx_elsewhere.id, status: "inconnu")
    assert_redirected_to "/app/administration/transactions?fiscal_year=#{@year}"
    [ administratio_transaction_path(tx_elsewhere), edit_administratio_transaction_path(tx_elsewhere) ].each do |path|
      get path
      assert_response :not_found, path
    end
  end

  test "Dépenses et Recettes neuves : copie, mouvement et retour d'un autre hub ou hors de l'app ne s'emportent pas, une pièce d'ailleurs est un 404" do
    elsewhere = CashAccount.cash_register_for(@other_hub)
    tx_elsewhere = elsewhere.transactions.create!(date: Date.current, amount_euros: "5", direction: "out", counterpart: "Ailleurs")
    expense_elsewhere = @other_hub.expenses.create!(name: "Ailleurs", amount_excl_vat_euros: "1", vat_rate: "0", status: "planned", payment_type: "bank_transfer")
    revenue_elsewhere = @other_hub.revenues.create!(name: "Ailleurs", amount_excl_vat_euros: "1", vat_rate: "0", status: "draft", payment_method: "bank_transfer")
    get new_administratio_expense_path(from_transaction: tx_elsewhere.id, return_to: "//evil.example")
    assert_redirected_to "/app/administration/expenses?record=new"
    get new_administratio_revenue_path(reconcile_transaction_id: tx_elsewhere.id, return_to: "/administratio/vat?quarter=2026-T1")
    assert_redirected_to "/app/administration/revenues?record=new"
    get new_administratio_expense_path(reconcile_transaction_id: @transaction.id, return_to: "/administratio/reconciliation?account=#{elsewhere.id}&month=2026-03")
    assert_redirected_to "/app/administration/expenses?from=#{@transaction.id}&record=new&return_to=%2Fadministration%2Freconciliation%3Fmonth%3D2026-03"
    get new_administratio_expense_path(duplicate: expense_elsewhere.id)
    assert_response :not_found
    get new_administratio_revenue_path(duplicate: revenue_elsewhere.id)
    assert_response :not_found
    get edit_administratio_expense_path(expense_elsewhere)
    assert_response :not_found
    get edit_administratio_revenue_path(revenue_elsewhere)
    assert_response :not_found
  end

  test "Rapprochement, Mouvements et formulaires : sans le grant administratio, le refus de la lentille et jamais une redirection" do
    InterfaceGrant.where(user: @user, interface: "administratio").destroy_all
    [ administratio_reconciliation_path, administratio_transactions_path, new_administratio_transaction_path, administratio_transaction_path(@transaction),
      new_administratio_expense_path, edit_administratio_expense_path(@expense), new_administratio_revenue_path, edit_administratio_revenue_path(@revenue) ].each do |path|
      get path
      assert_not response.redirect? && response.location.to_s.include?("/app/administration"), path
    end
  end

  test "Administratio, le reste : un subside, une facture ou une note d'un autre hub reste un 404, jamais une redirection" do
    elsewhere = @other_hub.structures.create!(name: "Ailleurs ASBL")
    subsidy_elsewhere = @other_hub.subsidies.create!(structure: elsewhere, title: "Ailleurs", status: "granted", granted_cents: 100_00)
    invoice_elsewhere = @other_hub.sales_invoices.create!(title: "Ailleurs")
    revenue_elsewhere = @other_hub.revenues.create!(name: "Ailleurs", amount_excl_vat_euros: "1", vat_rate: "0", status: "draft",
                                                   payment_method: "bank_transfer")
    issued_elsewhere = @other_hub.sales_invoices.create!(title: "Ailleurs émise", structure: elsewhere,
                                                       lines_attributes: [ { description: "X", quantity: 1, unit_price_euros: "10,00", vat_rate: "21" } ])
    issued_elsewhere.update_columns(status: "issued", number: 1, issue_date: Date.current)
    note_elsewhere = @other_hub.mileage_claims.create!(user: @user, kilometers: 10, period: "2026", structure: elsewhere)
    note_elsewhere.update_columns(status: "approved")
    [ administratio_subsidy_path(subsidy_elsewhere), edit_administratio_subsidy_path(subsidy_elsewhere),
      administratio_sales_invoice_path(invoice_elsewhere), edit_administratio_sales_invoice_path(invoice_elsewhere),
      new_administratio_sales_invoice_path(duplicate: issued_elsewhere.id), new_administratio_sales_invoice_path(revenue_id: revenue_elsewhere.id),
      administratio_mileage_claim_path(note_elsewhere), edit_administratio_mileage_claim_path(note_elsewhere),
      pay_administratio_mileage_claim_path(note_elsewhere) ].each do |path|
      get path
      assert_response :not_found, path
    end
  end

  test "Administratio, le reste : une pièce ou une structure d'un autre hub, un onglet inconnu ne s'emportent pas" do
    elsewhere = @other_hub.structures.create!(name: "Ailleurs ASBL")
    subsidy_elsewhere = @other_hub.subsidies.create!(structure: elsewhere, title: "Ailleurs", status: "granted", granted_cents: 100_00)
    invoice_elsewhere = @other_hub.sales_invoices.create!(title: "Ailleurs")
    note_elsewhere = @other_hub.mileage_claims.create!(user: @user, kilometers: 10, period: "2026", structure: elsewhere)

    # Une structure d'ailleurs retombe sur celle du hub ; un subside d'ailleurs ne s'ouvre pas.
    get administratio_subsidies_path(structure_id: elsewhere.id, piece: subsidy_elsewhere.id)
    assert_redirected_to "/app/administration/subsidies?structure_id=#{@structure.id}"
    get administratio_fiscal_years_path(structure_id: elsewhere.id)
    assert_redirected_to "/app/administration/fiscal-years?structure_id=#{@structure.id}"
    get administratio_deadlines_path(structure_id: elsewhere.id, year: @an)
    assert_redirected_to "/app/administration/deadlines?fiscal_year=#{@an}&structure_id=#{@structure.id}"
    get new_administratio_subsidy_path(structure_id: elsewhere.id)
    assert_redirected_to "/app/administration/subsidies?record=new&structure_id=#{@structure.id}"

    # Une facture d'ailleurs ne s'ouvre pas ; un onglet inconnu tombe ; une recherche vide aussi.
    get administratio_sales_invoices_path(piece: invoice_elsewhere.id, status: "paid")
    assert_redirected_to "/app/administration/invoices"
    get administratio_sales_invoices_path(status: "issued", q: "  ")
    assert_redirected_to "/app/administration/invoices?status=issued"

    # Une note d'ailleurs ne s'ouvre pas, un onglet inconnu tombe, l'exercice « tous » voyage.
    get administratio_mileage_claims_path(piece: note_elsewhere.id, status: "inconnu", exercice: "tous")
    assert_redirected_to "/app/administration/mileage?fiscal_year=all"
  end

  test "Administratio, le reste : « Marquer payée » d'une note qui n'est pas approuvée revient à la note, jamais au geste" do
    get pay_administratio_mileage_claim_path(@note_km)
    assert_redirected_to administratio_mileage_claim_path(@note_km)
    assert flash[:alert].present?
  end

  test "Administratio, le reste : « Marquer payée » est réservé aux admins du hub (le refus reste un refus)" do
    sign_out
    sign_in_as users(:two)
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: users(:two), interface: "administratio", hub: @hub)
    get pay_administratio_mileage_claim_path(@approved_mileage_note)
    assert_response :redirect
    assert_no_match(/geste=payer/, response.location)
    # Un membre n'ouvre pas non plus la note d'un autre : un 404, comme avant.
    get administratio_mileage_claim_path(@hub.mileage_claims.create!(user: @user, kilometers: 5, period: "2026", structure: @structure))
    assert_response :not_found
  end

  test "Administratio, le reste : le formulaire de facture emporte la facture dupliquée ou la recette, pas les deux" do
    issued = @hub.sales_invoices.create!(title: "Atelier", structure: @structure,
                                        lines_attributes: [ { description: "X", quantity: 1, unit_price_euros: "10,00", vat_rate: "21" } ])
    issued.update_columns(status: "issued", number: 5, issue_date: Date.current)
    get new_administratio_sales_invoice_path(duplicate: issued.id)
    assert_redirected_to "/app/administration/invoices?duplicate=#{issued.id}&record=new"
    get new_administratio_sales_invoice_path(duplicate: issued.id, revenue_id: @revenue.id)
    assert_redirected_to "/app/administration/invoices?duplicate=#{issued.id}&record=new"
    # Une note de crédit ne se duplique pas : 404, comme avant.
    note = issued.build_credit_note(@user)
    note.save!
    get new_administratio_sales_invoice_path(duplicate: note.id)
    assert_response :not_found
  end

  test "Administratio, le reste : ?ancienne=1 garde l'Échéancier v1 servi ; les panneaux, le PDF et les écritures ne sont jamais redirigés" do
    get administratio_deadlines_path(ancienne: 1)
    assert_response :success
    frame = { "Turbo-Frame" => "document_modal" }
    get administratio_subsidy_path(@subsidy), headers: frame
    assert_response :success
    get edit_administratio_subsidy_path(@subsidy), headers: frame
    assert_response :success
    get administratio_sales_invoice_path(@invoice), headers: frame
    assert_response :success
    get edit_administratio_sales_invoice_path(@invoice), headers: frame
    assert_response :success
    get administratio_mileage_claim_path(@note_km), headers: frame
    assert_response :success
    get edit_administratio_mileage_claim_path(@note_km), headers: frame
    assert_response :success
    # Le PDF d'une facture, JSON des acomptes : jamais redirigés.
    get pdf_administratio_sales_invoice_path(@invoice)
    assert_response :success
    assert_equal "application/pdf", response.media_type
    get advances_administratio_sales_invoices_path(contact_id: @supplier.id), as: :json
    assert_response :success
    # Une écriture reste une écriture (POST, puis redirection vers la fiche, qui mène à l'écran React avec son message).
    post administratio_subsidies_path, params: { subsidy: { title: "Vergers", funder_name: "SPW", status: "requested", granted: "1 000" } }
    new = @hub.subsidies.order(:id).last
    assert_equal "Vergers", new.title
    assert_redirected_to administratio_subsidy_path(new)
    get administratio_subsidy_path(new)
    assert_redirected_to "/app/administration/subsidies?record=#{new.id}&structure_id=#{@structure.id}"
    assert flash[:notice].present?, "le message du geste survit à la redirection vers l'écran React"
  end

  test "ce que l'écran React renvoie lui-même vers la v1 reste servi (pas de boucle)" do
    # « Modifier » un contact : l'écran React le porte quand les notes tiennent dans son éditeur (bloc « Réglages fin ») ;
    # `?ancienne=1` garde la page v1, que mesurent les sondes de la lentille.
    get edit_contacto_contact_path(@contact, ancienne: 1)
    assert_response :success
    # Les Documents d'Academy (le coffre du pôle) redirigent aussi ; `?ancienne=1` garde la page v1 que mesurent les sondes
    # de la lentille (voir `academio_documents_web_test`).
    get academio_documents_path(ancienne: 1)
    assert_response :success
  end

  test "Academy : le gabarit d'un type et ses tâches mènent à React, `retour`, la session et le filtre s'emportent" do
    get edit_academio_type_path(@type, retour: "activite")
    assert_redirected_to "/app/academy/types/#{@type.id}?return_to=activity"
    get edit_academio_type_path(@type, retour: "ailleurs")
    assert_redirected_to "/app/academy/types/#{@type.id}", "seul `retour=activite` s'emporte"
    session = Project.create!(hub: @hub, name: "Taille d'hiver", kind: "academy", creator: @user, starts_on: 10.days.from_now.to_date)
    session.project_memberships.create!(user: @user)
    get academio_tasks_path(session_id: session.id, filtre: "miennes")
    assert_redirected_to "/app/academy/tasks?filter=mine&session_id=#{session.id}"
    get academio_tasks_path(filtre: "autre")
    assert_redirected_to "/app/academy/tasks", "seul `filtre=miennes` s'emporte"
  end

  test "Academy : des notes de type que l'éditeur ne sait pas garder (image d'adresse relative) laissent la page v1 servie ; sinon la fiche React, vidéo et cadre intégré compris" do
    @type.update!(notes: "<p>Avant</p>")
    get edit_academio_type_path(@type)
    assert_redirected_to "/app/academy/types/#{@type.id}"
    {
      "une vidéo" => %(<p>Avant</p><video src="https://exemple.org/v.mp4"></video>),
      "un cadre intégré" => %(<p>Avant</p><iframe src="https://exemple.org/c"></iframe>)
    }.each do |what, body|
      ActionText::RichText.where(record: @type, name: "notes").update_all(body: body)
      get edit_academio_type_path(@type)
      assert_redirected_to "/app/academy/types/#{@type.id}", "#{what} : un bloc gardé intact, la fiche React"
    end
    {
      "une image d'adresse relative" => %(<p>Avant</p><img src="pomme.png">)
    }.each do |what, body|
      ActionText::RichText.where(record: @type, name: "notes").update_all(body: body)
      get edit_academio_type_path(@type, retour: "activite")
      assert_response :success, "#{what} : la page v1 reste servie, la fiche React ne saurait pas les garder"
      assert_select "[data-testid=training-type-form]"
    end
    ActionText::RichText.where(record: @type, name: "notes").update_all(body: "<p>Revenue au texte</p>")
    get edit_academio_type_path(@type)
    assert_redirected_to "/app/academy/types/#{@type.id}"
  end

  test "Academy : la session d'un autre hub, ou fermée à la personne, ne s'emporte pas ; le type d'un autre hub est un 404" do
    elsewhere = Project.create!(hub: @other_hub, name: "Session catalane", kind: "academy", creator: users(:two), starts_on: 10.days.from_now.to_date)
    closed = Project.create!(hub: @hub, name: "Session fermée", kind: "academy", creator: users(:two), access: "invite_only", starts_on: 10.days.from_now.to_date)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub voit tout : on mesure la garde d'un simple membre
    [ elsewhere, closed ].each do |project|
      get academio_tasks_path(session_id: project.id)
      assert_redirected_to "/app/academy/tasks", "la session ##{project.id} ne doit pas partir dans l'adresse"
    end
    type_elsewhere = @other_hub.training_types.create!(name: "Type d'ailleurs")
    get edit_academio_type_path(type_elsewhere)
    assert_response :not_found
    get edit_academio_type_path(type_elsewhere, retour: "activite")
    assert_response :not_found
  end

  test "une structure d'un autre hub ne s'emporte pas dans la redirection" do
    elsewhere = @other_hub.structures.create!(name: "Ailleurs ASBL")
    get administratio_budget_path(structure_id: elsewhere.id, year: Date.current.year)
    assert_redirected_to "/app/administration/budget?structure_id=#{@structure.id}&year=#{Date.current.year}"
    get administratio_volunteers_path(structure_id: elsewhere.id, exercice: 2025)
    assert_redirected_to "/app/administration/volunteers?fiscal_year=2025"
    get administratio_expenses_path(structure_id: elsewhere.id, q: "terreau")
    assert_redirected_to "/app/administration/expenses?q=terreau"
    # Le listing de TVA retient la structure par défaut du hub, jamais celle d'un autre hub.
    get listing_administratio_vat_path(structure_id: elsewhere.id, year: 2025)
    assert_redirected_to "/app/administration/vat/listing?structure_id=#{@structure.id}&year=2025"
    get administratio_revenues_path(structure_id: @structure.id)
    assert_redirected_to "/app/administration/revenues?structure_id=#{@structure.id}"
  end

  test "la pièce ouverte d'une liste ne s'emporte que si elle est de ce hub" do
    elsewhere = @other_hub.expenses.create!(name: "Ailleurs", amount_excl_vat_euros: "1", vat_rate: "0", status: "planned",
                                           payment_type: "bank_transfer")
    get administratio_expenses_path(piece: elsewhere.id)
    assert_redirected_to "/app/administration/expenses"
    get administratio_expenses_path(piece: @expense.id)
    assert_redirected_to "/app/administration/expenses?record=#{@expense.id}"
  end

  test "Administratio : la page d'un fournisseur garde l'exercice et la structure du hub, son panneau (Turbo Frame) reste servi" do
    get administratio_supplier_path(@supplier, annee: "")
    assert_redirected_to "/app/administration/suppliers?contact=#{@supplier.id}&fiscal_year=all"
    get administratio_supplier_path(@supplier, annee: 2024, structure_id: @structure.id)
    assert_redirected_to "/app/administration/suppliers?contact=#{@supplier.id}&fiscal_year=2024&structure_id=#{@structure.id}"
    elsewhere = @other_hub.structures.create!(name: "Ailleurs ASBL")
    get administratio_supplier_path(@supplier, annee: 2024, structure_id: elsewhere.id)
    assert_redirected_to "/app/administration/suppliers?contact=#{@supplier.id}&fiscal_year=2024"
    # Un nom qui désigne UN contact du hub mène à son tiroir ; un autre nom reste un nom tapé.
    get by_name_administratio_suppliers_path(nom: "pépinière exemple")
    assert_redirected_to administratio_supplier_path(@supplier)
    # Le contact ou le nom d'un autre hub : 404, jamais une redirection qui dirait qu'il existe.
    contact_elsewhere = @other_hub.contacts.create!(kind: "organisation", organisation_name: "Ailleurs SRL")
    get administratio_supplier_path(contact_elsewhere)
    assert_response :not_found
    # Le panneau des listes v1 reste servi.
    get administratio_supplier_path(@supplier), headers: { "Turbo-Frame" => "document_modal" }
    assert_response :success
    get by_name_administratio_suppliers_path(nom: "Papeterie Exemple"), headers: { "Turbo-Frame" => "document_modal" }
    assert_response :success
    # Un nom vide revient à la liste.
    get by_name_administratio_suppliers_path(nom: " ")
    assert_redirected_to administratio_suppliers_path
  end

  test "Administratio : la liste des Fournisseurs ne s'emporte que ce que le hub connaît (structure, contact ouvert, rôles, tri)" do
    elsewhere = @other_hub.structures.create!(name: "Ailleurs ASBL")
    contact_elsewhere = @other_hub.contacts.create!(kind: "organisation", organisation_name: "Ailleurs SRL")
    get administratio_suppliers_path(annee: "", structure_id: elsewhere.id, piece: contact_elsewhere.id, tri: "inconnu", direction: "asc", roles: %w[inconnu])
    assert_redirected_to "/app/administration/suppliers?fiscal_year=all"
    get administratio_suppliers_path(annee: 2024, piece: @supplier.id, tri: "recettes")
    assert_redirected_to "/app/administration/suppliers?contact=#{@supplier.id}&direction=desc&fiscal_year=2024&sort=revenues"
    # Sans `year`, l'exercice choisi dans la barre (`fiscal_year=` de la requête).
    get administratio_suppliers_path(exercice: 2023)
    assert_redirected_to "/app/administration/suppliers?fiscal_year=2023"
    # Le nom vide d'une page « par nom » revient à la liste, qui mène à l'écran React.
    get by_name_administratio_suppliers_path(nom: " ")
    assert_redirected_to administratio_suppliers_path
    follow_redirect!
    assert_match %r{/app/administration/suppliers\z}, response.location.to_s.sub(/\?.*/, "")
  end

  test "Administratio : la caisse retient la structure par défaut et l'exercice du hub, jamais ceux de la requête" do
    elsewhere = @other_hub.structures.create!(name: "Ailleurs ASBL")
    get administratio_cash_register_path(structure_id: elsewhere.id, exercice: "tous")
    assert_redirected_to "/app/administration/cash?fiscal_year=all&structure_id=#{@structure.id}"
    other = @hub.structures.create!(name: "Seconde ASBL", vat_regime: "franchise", position: 5)
    get administratio_cash_register_path(structure_id: other.id, exercice: 2024)
    assert_redirected_to "/app/administration/cash?fiscal_year=2024&structure_id=#{other.id}"
  end

  test "Administratio : la liste des Membres ne s'emporte que ce que le hub connaît ; ses panneaux, promotion et gestes restent servis" do
    elsewhere = @other_hub.structures.create!(name: "Ailleurs ASBL")
    membership_elsewhere = member_enrollments(:one_catalunya)
    assert_equal @other_hub.id, membership_elsewhere.hub_id
    get administratio_members_path(structure_id: elsewhere.id, piece: membership_elsewhere.id, membership_type: "inconnu", fee_status: "inconnue")
    assert_redirected_to "/app/administration/members"
    get administratio_members_path(membership_type: "adherent")
    assert_redirected_to "/app/administration/members?membership_type=adherent"
    # Le panneau d'un membre (Turbo Frame), la promotion de contacts et les pages de gestes restent servis.
    membership = member_enrollments(:one_wallonie)
    get administratio_member_path(membership), headers: { "Turbo-Frame" => "document_modal" }
    assert_response :success
    get administratio_member_path(membership)
    assert_redirected_to administratio_members_path(piece: membership.id)
    get from_contacts_administratio_members_path
    assert_redirected_to "/app/administration/members/promote"
    # Un geste qui revient à la liste y arrive avec son message, jusque dans l'écran React.
    get edit_fee_administratio_member_path(membership) # aucune cotisation à régler : retour à la liste avec une alerte
    assert_redirected_to administratio_members_path
    follow_redirect!
    assert_redirected_to "/app/administration/members"
    assert flash[:alert].present?, "le message du geste traverse la redirection"
  end

  test "Administratio : la fiche et « modifier » en panneau (Turbo Frame) restent servis, « nouveau » et la page entière vont au tiroir React" do
    frame = { "Turbo-Frame" => "document_modal" }
    get administratio_expense_path(@expense), headers: frame
    assert_response :success
    get administratio_revenue_path(@revenue), headers: frame
    assert_response :success
    # « Modifier » dans le panneau (Turbo Frame) reste servi ; la page entière, comme « nouveau », va au tiroir React.
    get edit_administratio_expense_path(@expense), headers: frame
    assert_response :success
    get edit_administratio_revenue_path(@revenue), headers: frame
    assert_response :success
    get new_administratio_expense_path
    assert_redirected_to "/app/administration/expenses?record=new"
    get new_administratio_revenue_path
    assert_redirected_to "/app/administration/revenues?record=new"
    get edit_administratio_expense_path(@expense)
    assert_redirected_to "/app/administration/expenses?mode=edit&record=#{@expense.id}"
    get edit_administratio_revenue_path(@revenue)
    assert_redirected_to "/app/administration/revenues?mode=edit&record=#{@revenue.id}"
  end

  test "Administratio : ce que l'écran React n'offre pas encore reste servi (export, geste de dépôt)" do
    # L'export CSV des volontaires est un fichier.
    get administratio_volunteers_path(format: :csv)
    assert_response :success
    assert_equal "text/csv", response.media_type
    # Le fichier XML du listing de TVA est un fichier : jamais renvoyé vers l'écran React.
    get listing_administratio_vat_path(year: 2025, structure_id: @structure.id, format: :xml)
    assert_no_match %r{/app/}, response.location.to_s
    # Le dépôt d'un extrait CODA rend son aperçu v1 (POST).
    post administratio_coda_imports_path, params: { cash_account_id: @import.cash_account_id, content: coda_excerpt }
    assert_response :success
  end

  test "une écriture v1 continue de répondre comme avant (pas de redirection vers React)" do
    assert_difference -> { @hub.training_locations.count }, 1 do
      post academio_locations_path, params: { training_location: { name: "Nouveau lieu" } }
    end
    assert_redirected_to academio_locations_path # la v1 rebondit ensuite vers React
    patch language_account_path, params: { user: { locale: "xx" } }
    assert_response :unprocessable_entity # l'échec rend toujours le formulaire v1
  end

  test "un jeton API créé par un envoi v1 ne se perd pas dans la redirection" do
    post api_tokens_account_path, params: { api_token: { name: "Mon script", scopes: %w[projecto] } }
    assert_redirected_to api_tokens_account_path
    follow_redirect!
    assert_response :success # le secret du flash s'y lit une fois
    get api_tokens_account_path
    assert_redirected_to "/app/account/api_tokens"
  end

  test "un autre flash que le secret d'un jeton ne retient pas la page des jetons" do
    post api_tokens_account_path, params: { api_token: { name: "Sans droit", scopes: [] } } # refus : alert, pas de secret
    assert_redirected_to api_tokens_account_path
    follow_redirect!
    assert_redirected_to "/app/account/api_tokens"
  end

  test "le refus d'un formulaire v1 gardé traverse la redirection et se lit dans l'app React" do
    html_before = SpaController.html_path
    SpaController.html_path = file_fixture("spa.html")
    assert_no_difference -> { @hub.idea_notes.count } do
      post academio_ideas_path, params: { idea_note: { title: "" } }
    end
    assert_redirected_to academio_ideas_path
    refusal = flash[:alert]
    assert_predicate refusal, :present?
    follow_redirect! # la page v1 redirige à son tour vers React
    assert_redirected_to "/app/academy/ideas"
    follow_redirect!
    assert_response :success
    meta = Nokogiri::HTML(response.body).at_css('meta[name="flash-alert"]')
    assert meta, "l'écran React reçoit le refus"
    assert_equal refusal, meta["content"]
  ensure
    SpaController.html_path = html_before
  end

  test "Administratio : la page TVA ne retient que ce que le hub connaît ; ses fichiers et ses gestes restent servis, un refus la traverse" do
    elsewhere = @other_hub.structures.create!(name: "Ailleurs ASBL")
    # Une structure d'un autre hub ne s'emporte pas (la structure par défaut du hub, jamais un 404 qui dirait qu'elle existe) ;
    # un onglet ou un filtre inconnu non plus.
    get administratio_vat_path(quarter: "2026-T3", exercice: 2026, structure_id: elsewhere.id, tab: "inconnu", to_fix: "oui")
    assert_redirected_to "/app/administration/vat?fiscal_year=2026&quarter=2026-T3&structure_id=#{@structure.id}"
    get administratio_vat_path(quarter: "n'importe quoi", exercice: 2026, tab: "shop")
    assert_match %r{\A/app/administration/vat\?fiscal_year=2026&quarter=\d{4}-T[1-4]&structure_id=#{@structure.id}&tab=shop\z}, response.location.sub(%r{\Ahttps?://[^/]+}, "")
    get administratio_vat_path(quarter: "2026-T3", exercice: "tous")
    assert_redirected_to "/app/administration/vat?fiscal_year=all&quarter=2026-T3&structure_id=#{@structure.id}"

    # Un geste sur un élément d'un autre hub : 404, jamais une redirection ni un effet (une régularisation d'ailleurs).
    adjustment = @other_hub.vat_adjustments.create!(structure: elsewhere, year: 2026, quarter: 3, grid: "61", amount_cents: 100, reason: "Ailleurs")
    delete destroy_adjustment_administratio_vat_path(adjustment_id: adjustment.id, quarter: "2026-T3", structure_id: @structure.id)
    assert_response :not_found
    assert VatAdjustment.exists?(adjustment.id)

    # Le fichier Intervat reste servi (ici : refusé faute d'adresse, puis le refus traverse la redirection vers l'écran React).
    html_before = SpaController.html_path
    SpaController.html_path = file_fixture("spa.html")
    get intervat_administratio_vat_path(quarter: "2026-T3", exercice: 2026, structure_id: @structure.id)
    assert_redirected_to administratio_vat_path(quarter: "2026-T3", structure_id: @structure.id)
    refusal = flash[:alert]
    assert_predicate refusal, :present?
    follow_redirect!
    assert_redirected_to "/app/administration/vat?fiscal_year=2026&quarter=2026-T3&structure_id=#{@structure.id}"
    follow_redirect!
    assert_response :success
    assert_equal refusal, Nokogiri::HTML(response.body).at_css('meta[name="flash-alert"]')&.[]("content")
  ensure
    SpaController.html_path = html_before if html_before
  end

  private

  # Un import CODA du hub (une ligne), pour les adresses qui portent son id.
  def coda_import_for(hub)
    bank = hub.cash_accounts.create!(name: "Banque Exemple", kind: "bank")
    CodaImport.import!(cash_account: bank, text: coda_excerpt, filename: "exemple.cod", user: @user)
  end

  def coda_excerpt
    coda_text([ { date: Date.new(2026, 10, 2), amount_cents: 10_00, name: "EXEMPLE", account: "BE68539007547034", communication: "x" } ])
  end

  # Le fil relais d'un inscrit d'une session Experience du hub courant (une proposition retenue, un·e formateur·rice).
  def experience_relay!(first_name)
    @experience_activity ||= begin
      day = 1.year.from_now.to_date
      day += (6 - day.wday) % 7 # un samedi, comme les dates Experience
      slot = @hub.experience_slots.create!(training_type: @slot.training_type, date: day, start_time: "09:30", end_time: "15:30")
      trainer = @hub.contacts.create!(kind: "person", first_name: "Jean", last_name: "Greffeur", email: "jean@exemple.org")
      agreement = @hub.experience_agreements.create!(body: "Art.")
      proposal = @hub.experience_proposals.new(experience_slot: slot, experience_trainer: ExperienceTrainer.for_contact!(hub: @hub, contact: trainer),
                                                  title: "Greffer ses fruitiers", summary: "Une journée.", min_participants: 3, max_participants: 12,
                                                  price_euros: "60", billing_name: "Jean", billing_number: "BE01")
      proposal.accept_agreement!(agreement)
      proposal.save!
      proposal.select!(by: @user)
    end
    contact = @hub.contacts.create!(kind: "person", first_name: first_name, last_name: "Inscrit·e", email: "#{first_name.downcase}@exemple.org")
    list = @experience_activity.participant_list_root(creator: @user)
    participant = Recording.compose!(bucket: @experience_activity, creator: @user, parent: list,
                                     recordable: Participant.new(contact: contact, status: "registered"), title: contact.display_name).recordable
    ExperienceRelay.for_participant(participant)
  end

  # --- Racines d'outil, 1/3 : Messages (message_boards#show, message_categories#index) ---------------------------
  # Les lignes « adresse exacte », « ?ancienne=1 / cadre Turbo / prise d'identité », « sans connexion » et « même hub,
  # non membre » viennent de `tool_rows` (parcourue par les tests « Outils : … »). Ici : ce qui est propre au tableau.

  test "Racines : le tri, le filtre et la catégorie voyagent, bornés par la garde ; ce qui n'est pas valable ne voyage pas" do
    project_setup
    MessageCategory.seed_defaults!(@project)
    announcement = MessageCategory.where(bucket: @project).ordered.first
    base = "/app/projects/#{@project.id}/messages"
    get message_board_path(@table, sort: "latest_comment", q: "météo", category: announcement.id)
    assert_redirected_to "#{base}?#{{ category: announcement.id, q: "météo", board: @table.id, sort: "latest_comment" }.to_query}"
    get message_board_path(@table, sort: "alpha")
    assert_redirected_to "#{base}?#{{ board: @table.id, sort: "alpha" }.to_query}"
    # Le tri par défaut, un tri inconnu, un filtre vide : rien ne voyage.
    [ { sort: "newest" }, { sort: "n-importe-quoi" }, { q: "   " } ].each do |params|
      get message_board_path(@table, **params)
      assert_redirected_to "#{base}?board=#{@table.id}", params.inspect
    end
    # Une catégorie d'un AUTRE projet n'est pas celle de ce tableau : elle ne voyage pas (le tableau React ne la connaît pas).
    other = Project.create!(hub: @hub, name: "Potager", kind: "circle", creator: @user)
    other.project_memberships.create!(user: @user)
    MessageCategory.seed_defaults!(other)
    get message_board_path(@table, category: MessageCategory.where(bucket: other).first.id, projet: other.id)
    assert_redirected_to "#{base}?board=#{@table.id}"
  end

  test "Racines : un second tableau de messages est lu par l'écran React (`tableau`), l'écran des catégories est celui du tableau" do
    project_setup
    second = @project.install_tool!(kind: "message_board", name: "Annonces bis", creator: @user).root_recording
    get message_board_path(second)
    assert_redirected_to "/app/projects/#{@project.id}/messages?board=#{second.id}"
    get message_board_categories_path(second)
    assert_redirected_to "/app/projects/#{@project.id}/messages/categories?board=#{second.id}"
  end

  test "Racines : le formulaire v1 des catégories finit sur l'écran React, avec son message" do
    project_setup
    html_before = SpaController.html_path
    SpaController.html_path = file_fixture("spa.html")
    post message_board_categories_path(@table), params: { message_category: { name: "Chantier", emoji: "🛠️" } }
    assert_redirected_to message_board_categories_path(@table)
    assert_equal I18n.t("flash.message_categories.created"), flash[:notice]
    follow_redirect!
    assert_redirected_to "/app/projects/#{@project.id}/messages/categories?board=#{@table.id}"
    follow_redirect!
    assert_response :success
    assert_equal I18n.t("flash.message_categories.created"), Nokogiri::HTML(response.body).at_css('meta[name="flash-notice"]')["content"]
  ensure
    SpaController.html_path = html_before
  end

  test "Racines : Messages : un élément d'un autre hub, ou inconnu, reste un 404 sans Location (vrais enregistrements)" do
    project_setup
    elsewhere = Project.create!(hub: @other_hub, name: "Ailleurs", kind: "circle", creator: @user)
    table = elsewhere.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    [ message_board_path(table), message_board_categories_path(table), message_board_path(id: 0), message_board_categories_path(message_board_id: 0),
      message_board_path(table, ancienne: 1), message_board_categories_path(table, ancienne: 1) ].each do |path|
      get path
      assert_response :not_found, path
      assert_nil response.headers["Location"], "#{path} : un 404 ne dit pas que l'élément existe"
    end
  end

  test "Racines : Messages : une session Academy, un gabarit et un outil éteint gardent leur page v1" do
    project_setup
    session = Project.create!(hub: @hub, name: "Session de taille", kind: "academy", creator: @user)
    session.project_memberships.create!(user: @user)
    a_table = session.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    template = Project.create!(hub: @hub, name: "Modèle verger", kind: "circle", creator: @user, is_template: true)
    template.project_memberships.create!(user: @user)
    m_table = template.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    [ message_board_path(a_table), message_board_categories_path(a_table), message_board_path(m_table), message_board_categories_path(m_table) ].each do |path|
      get path
      assert_response :success, path
    end
    @project.tools.find_by!(kind: "message_board").update!(enabled: false)
    [ message_board_path(@table), message_board_categories_path(@table) ].each do |path|
      get path
      assert_response :success, "#{path} : un outil éteint n'a pas d'onglet React"
    end
  end

  test "Racines : la page v1 de Messages garde ses liens dans la v1 quand elle est demandée en ?ancienne=1" do
    project_setup
    get message_board_path(@table, ancienne: 1, sort: "alpha", q: "météo")
    assert_response :success
    assert_select "[data-testid=mb-sort-latest_comment][href*=?]", "ancienne=1"
    assert_select "[data-testid=mb-filter-clear][href*=?]", "ancienne=1"
    assert_select "[data-testid=mb-cat-all][href*=?]", "ancienne=1"
    assert_select "[data-testid=mb-edit-categories][href*=?]", "ancienne=1"
    assert_select "form input[type=hidden][name=ancienne][value='1']"
  end

  # --- Racines d'outil, 2/3 : Tâches (todosets#show) ------------------------------------------------------------------
  # Les lignes « adresse exacte », « ?ancienne=1 / cadre Turbo / prise d'identité », « sans connexion » et « même hub,
  # non membre » viennent de `tool_rows`. Ici : ce qui est propre au todoset.

  test "Racines : Tâches : le filtre voyage, nettoyé par la garde ; les états de vue de la v1 ne voyagent pas" do
    project_setup
    base = "/app/projects/#{@project.id}/tasks"
    get todoset_path(@todoset, q: "  paillage ")
    assert_redirected_to "#{base}?q=paillage"
    get todoset_path(@todoset, q: "Hiver", completed: [ @selected_list.id ], display: "cards", completed_lists: "1")
    assert_redirected_to "#{base}?q=Hiver"
    [ { q: "   " }, { q: [ "x" ] }, {} ].each do |params|
      get todoset_path(@todoset, **params)
      assert_redirected_to base, params.inspect
    end
    # `project` vient du recording, jamais de la requête.
    other = Project.create!(hub: @hub, name: "Potager", kind: "circle", creator: @user)
    other.project_memberships.create!(user: @user)
    get todoset_path(@todoset, projet: other.id)
    assert_redirected_to base
  end

  test "Racines : Tâches : un second outil Tâches, une session Academy, un gabarit et un outil éteint gardent leur page v1" do
    project_setup
    second = @project.install_tool!(kind: "todoset", name: "Chantier", creator: @user).root_recording
    session = Project.create!(hub: @hub, name: "Session de taille", kind: "academy", creator: @user)
    session.project_memberships.create!(user: @user)
    todoset_a = session.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    template = Project.create!(hub: @hub, name: "Modèle verger", kind: "circle", creator: @user, is_template: true)
    template.project_memberships.create!(user: @user)
    todoset_m = template.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    [ todoset_path(second), todoset_path(todoset_a), todoset_path(todoset_m) ].each do |path|
      get path
      assert_response :success, path
    end
    @project.tools.find_by!(kind: "todoset", root_recording_id: @todoset.id).update!(enabled: false)
    get todoset_path(@todoset)
    assert_response :success, "un outil éteint n'a pas d'écran React"
  end

  test "Racines : Tâches : un todoset d'un autre hub, ou inconnu, reste un 404 sans Location (vrais enregistrements)" do
    project_setup
    elsewhere = Project.create!(hub: @other_hub, name: "Ailleurs", kind: "circle", creator: @user)
    todoset = elsewhere.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    [ todoset_path(todoset), todoset_path(id: 0), todoset_path(todoset, ancienne: 1) ].each do |path|
      get path
      assert_response :not_found, path
      assert_nil response.headers["Location"], "#{path} : un 404 ne dit pas que l'élément existe"
    end
  end

  test "Racines : Tâches : un geste groupé de la v1 finit sur l'écran React, avec son message" do
    project_setup
    html_before = SpaController.html_path
    SpaController.html_path = file_fixture("spa.html")
    post bulk_todoset_todos_path(@todoset), params: { bulk_action: "archive", ids: [ @task.id ] }
    assert_redirected_to todoset_path(@todoset)
    assert_equal "archived", @task.reload.status
    notice = flash[:notice]
    assert notice.present?
    follow_redirect!
    assert_redirected_to "/app/projects/#{@project.id}/tasks"
    follow_redirect!
    assert_response :success
    assert_equal notice, Nokogiri::HTML(response.body).at_css('meta[name="flash-notice"]')["content"]
  ensure
    SpaController.html_path = html_before
  end

  test "Racines : Tâches : la page v1 garde ses liens et son filtre dans la v1 quand elle est demandée en ?ancienne=1" do
    project_setup
    get todoset_path(@todoset, ancienne: 1, q: "Bêcher")
    assert_response :success
    assert_select "form input[type=hidden][name=ancienne][value='1']"
    assert_select "[data-testid=todolist-menu-edit][href*=?]", "ancienne=1"
  end

  # --- Racines d'outil, 3/3 : Docs (vaults#show) ---------------------------------------------------------------------
  # Les lignes « adresse exacte », « ?ancienne=1 / cadre Turbo / prise d'identité », « sans connexion » et « même hub,
  # non membre » viennent de `tool_rows`. Ici : ce qui est propre au coffre et à ses dossiers.

  test "Racines : Docs : tri, type et extension voyagent, bornés par la garde ; défaut, inconnu et forgé ne voyagent pas" do
    project_setup
    base = "/app/projects/#{@project.id}/documents/#{@vault.id}"
    get vault_path(@vault, sort: "manual", type: "uploads", file_type: "PDF")
    assert_redirected_to "#{base}?#{{ extension: "pdf", sort: "manual", type: "files" }.to_query}"
    get vault_path(@vault, sort: "name", type: "folders")
    assert_redirected_to "#{base}?#{{ sort: "name", type: "folders" }.to_query}"
    get vault_path(@vault, sort: "recent", type: "cloud_links")
    assert_redirected_to "#{base}?#{{ sort: "recent", type: "links" }.to_query}"
    get vault_path(@vault, type: "documents")
    assert_redirected_to "#{base}?type=documents"
    # Le tri par défaut, un tri ou un type inconnu, une extension qui n'en est pas, un tableau forgé : rien ne voyage.
    [ { sort: "kind" }, { sort: "n-importe-quoi" }, { type: "autre" }, { file_type: "../etc" }, { file_type: [ "pdf" ] }, { q: "plan" } ].each do |params|
      get vault_path(@vault, **params)
      assert_redirected_to base, params.inspect
    end
  end

  test "Racines : Docs : un dossier du coffre mène à son écran React, `projet` celui du recording" do
    project_setup
    folder = Recording.compose!(bucket: @project, creator: @user, parent: @vault, recordable: Vault.new, title: "Plans")
    other = Project.create!(hub: @hub, name: "Potager", kind: "circle", creator: @user)
    other.project_memberships.create!(user: @user)
    get vault_path(folder, projet: other.id)
    assert_redirected_to "/app/projects/#{@project.id}/documents/#{folder.id}"
  end

  test "Racines : Docs : un dossier à la corbeille, une session Academy, un gabarit et un outil éteint gardent leur page v1" do
    project_setup
    trash = Recording.compose!(bucket: @project, creator: @user, parent: @vault, recordable: Vault.new, title: "Vieux plans")
    trash.update!(status: "trashed")
    session = Project.create!(hub: @hub, name: "Session de taille", kind: "academy", creator: @user)
    session.project_memberships.create!(user: @user)
    a_vault = session.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    template = Project.create!(hub: @hub, name: "Modèle verger", kind: "circle", creator: @user, is_template: true)
    template.project_memberships.create!(user: @user)
    m_vault = template.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    [ a_vault, m_vault ].each do |vault|
      get vault_path(vault)
      assert_response :success, vault.bucket.name
    end
    @project.tools.find_by!(kind: "vault").update!(enabled: false)
    get vault_path(@vault)
    assert_response :success, "un outil éteint n'a pas d'écran React"
  end

  test "Racines : Docs : un coffre d'un autre hub, ou inconnu, reste un 404 sans Location (vrais enregistrements)" do
    project_setup
    elsewhere = Project.create!(hub: @other_hub, name: "Ailleurs", kind: "circle", creator: @user)
    vault = elsewhere.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    [ vault_path(vault), vault_path(id: 0), vault_path(vault, ancienne: 1) ].each do |path|
      get path
      assert_response :not_found, path
      assert_nil response.headers["Location"], "#{path} : un 404 ne dit pas que l'élément existe"
    end
  end

  test "Racines : Docs : « Télécharger ce dossier » reste servi et ramène à l'écran React, avec son message" do
    project_setup
    html_before = SpaController.html_path
    SpaController.html_path = file_fixture("spa.html")
    assert_enqueued_with(job: VaultZipJob) { get download_vault_path(@vault) }
    assert_redirected_to vault_path(@vault)
    notice = flash[:notice]
    assert notice.present?
    follow_redirect!
    assert_redirected_to "/app/projects/#{@project.id}/documents/#{@vault.id}"
    follow_redirect!
    assert_response :success
    assert_equal notice, Nokogiri::HTML(response.body).at_css('meta[name="flash-notice"]')["content"]
  ensure
    SpaController.html_path = html_before
  end

  test "Racines : Docs : la page v1 et ses gestes gardent la v1 quand elle est demandée en ?ancienne=1" do
    project_setup
    get vault_path(@vault, ancienne: 1, sort: "name", q: "plan")
    assert_response :success
    assert_select "[data-testid=vault-filter][href*=?]", "ancienne=1"
    assert_select "[data-testid=vault-filter-q-clear][href*=?]", "ancienne=1"
    assert_select "[data-testid=vault-download-folder][href*=?]", "ancienne=1"
    assert_select "[data-testid=vault-folder-form] input[type=hidden][name=ancienne][value='1']"
    # Un geste de la page v1 (nouveau dossier) y revient.
    post vault_folders_path(@vault), params: { ancienne: 1, folder: { title: "Plans" } }
    assert_redirected_to vault_path(@vault, ancienne: 1)
    post vault_folders_path(@vault), params: { folder: { title: "Plans 2" } }
    assert_redirected_to vault_path(@vault)
  end
end
