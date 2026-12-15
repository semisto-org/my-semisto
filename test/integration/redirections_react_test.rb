require "test_helper"
require_relative "../test_helpers/coda_test_helper"

# Les pages v1 d'Academio, de Contacto, d'Administratio et du Compte dont l'écran React existe
# redirigent vers lui (`RedirectionReact`). Ce test parcourt la liste :
#
#   · chaque ligne : la route v1, le chemin React attendu, paramètres emportés ;
#   · la table et ce test ne se perdent pas de vue (une entrée de la table sans
#     ligne ici échoue) ;
#   · les droits tiennent : sans grant, le refus de la lentille et jamais une
#     redirection ; un id inconnu ou d'un autre hub reste un 404, jamais une
#     redirection qui dirait qu'il existe ;
#   · ce qui doit rester en v1 y reste (écritures, pages que l'écran React renvoie
#     lui-même vers la v1, « nouveau » du carnet).
class RedirectionsReactTest < ActionDispatch::IntegrationTest
  include CodaTestHelper

  setup do
    @user = users(:one) # admin de Wallonie
    @hub = hubs(:wallonie)
    @other_hub = hubs(:catalunya)
    sign_in_as @user
    post switch_hub_path(@hub)
    %w[academio contacto administratio].each { |i| InterfaceGrant.create!(user: @user, interface: i, hub: @hub) }

    @type = @hub.training_types.create!(name: "Stage d'initiation")
    @lieu = @hub.training_locations.create!(name: "Naninne")
    @code_promo = @hub.promo_codes.create!(code: "FOCUS790", discount_kind: "percent", percent_off: 10)
    @idee = @hub.idea_notes.create!(title: "Atelier greffe")
    @slot = @hub.experience_slots.create!(training_type: @hub.training_types.create!(name: "Experience", experience: true),
                                          date: Date.new(2027, 2, 13), start_time: "09:30", end_time: "15:30")
    @contact = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Exemple", email: "lea@exemple.org")
    @contact.ranger_dans_academy!
    @structure = Structure.default_for(@hub)
    @import = coda_import_pour(@hub)
    @depense = @hub.expenses.create!(name: "Terreau", amount_excl_vat_euros: "10", vat_rate: "0", status: "processing",
                                     payment_type: "bank_transfer", invoice_date: Date.current)
    @recette = @hub.revenues.create!(name: "Formation", amount_excl_vat_euros: "10", vat_rate: "0", status: "confirmed",
                                     payment_method: "bank_transfer", date: Date.current)
    @pole = @hub.poles.create!(label: "Design Lab", enabled: true)
    @type_reunion = @hub.meeting_types.create!(name: "Comité")
    @dossier = @hub.folders.create!(name: "Jardins partagés")
    @modele_liste = @hub.todolist_templates.create!(name: "Plantation", creator: @user)
    @facture_peppol = @hub.billit_invoices.create!(billit_order_id: "771", direction: "cost", counterparty: "UNDO SRL BV", total_incl_vat_cents: 1399)
    @produit = @hub.shop_products.create!(name: "Pommier", price_euros: "40", vat_rate: "6", stock_quantity: 10)
    @vente = @hub.shop_sales.create!(sold_at: Date.current, payment_method: "bank_card",
                                     items_attributes: [ { shop_product_id: @produit.id, quantity: 1 } ])
    @assemblee = @hub.general_assemblies.create!(held_on: Date.current, title: "AG ordinaire")
    # Un membre sans compte, avec une cotisation à régler : les pages de geste de son tiroir (type, cotisation, registre, adresses).
    @adhesion = MemberEnrollment.enroll!(hub: @hub, email: "carla@exemple.org", name: "Carla Exemple", membership_type: "adherent")
    @adhesion.membership_fees.create!(hub: @hub, starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 12, 31),
                                      amount_cents: 2000, source: "paid_online", status: "pending")
    @exercice = @hub.fiscal_years.create!(structure: @structure, starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31))
    @fournisseur = @hub.contacts.create!(kind: "organisation", organisation_name: "Pépinière Exemple")
    @caisse = CashAccount.caisse_for(@hub)
    @mouvement = @caisse.transactions.create!(date: Date.current, amount_euros: "10", direction: "out", counterpart: "Loxam")
    @annee = Date.current.year
    @subside = @hub.subsidies.create!(structure: @structure, title: "Haies 2026", funder_name: "SPW", status: "granted", granted_cents: 5_000_00)
    @facture = @hub.sales_invoices.create!(structure: @structure, title: "Taille d'hiver",
                                           lines_attributes: [ { description: "Journée", quantity: 1, unit_price_euros: "100,00", vat_rate: "21" } ])
    @note_km = @hub.mileage_claims.create!(user: users(:two), kilometers: 40, period: "01-03/2026", structure: @structure)
    @note_km_approuvee = @hub.mileage_claims.create!(user: users(:two), kilometers: 20, period: "04-06/2026", structure: @structure)
    @note_km_approuvee.approve!(by: @user)
    @an = Date.current.year
  end

  # [clé de la table, route v1, chemin React attendu]
  def lignes
    [
      [ "academio/home#index", academio_root_path, "/app/academy" ],
      [ "academio/activities#index", academio_activities_path(debut: "2027-03"), "/app/academy?debut=2027-03" ],
      [ "academio/activities#show", academio_activity_path(@type), "/app/academy/types/#{@type.id}/sessions" ],
      [ "academio/activities#new", new_academio_activity_path(training_type_id: @type.id), "/app/academy/nouvelle?type=#{@type.id}" ],
      [ "academio/reporting#show", academio_reporting_path, "/app/academy/reporting/remplissage" ],
      [ "academio/finances#show", academio_finances_path, "/app/academy/reporting/finances" ],
      [ "academio/locations#index", academio_locations_path, "/app/academy/reglages/lieux" ],
      [ "academio/locations#edit", edit_academio_location_path(@lieu), "/app/academy/reglages/lieux/#{@lieu.id}" ],
      [ "academio/types#index", academio_types_path, "/app/academy/types" ],
      [ "academio/types#new", new_academio_type_path, "/app/academy/types/new" ],
      [ "academio/types#edit", edit_academio_type_path(@type), "/app/academy/types/#{@type.id}" ],
      [ "academio/tasks#index", academio_tasks_path(filtre: "miennes"), "/app/academy/taches?filtre=miennes" ],
      [ "academio/promo_codes#index", academio_promo_codes_path, "/app/academy/reglages/codes-promo" ],
      [ "academio/promo_codes#edit", edit_academio_promo_code_path(@code_promo), "/app/academy/reglages/codes-promo/#{@code_promo.id}" ],
      [ "academio/ideas#edit", edit_academio_idea_path(@idee), "/app/academy/idees/#{@idee.id}" ],
      [ "academio/ideas#index", academio_ideas_path(q: "serre", category: "Eau", tag: "mare"), "/app/academy/idees?category=Eau&q=serre&tag=mare" ],
      [ "academio/experience_slots#index", academio_experience_slots_path(year: 2027), "/app/academy/experience?year=2027" ],
      [ "academio/experience_slots#edit", edit_academio_experience_slot_path(@slot), "/app/academy/experience/#{@slot.id}" ],
      [ "academio/experience_trainers#index", academio_experience_trainers_path, "/app/academy/experience/formateurs" ],
      [ "academio/experience_agreements#show", academio_experience_agreement_path, "/app/academy/experience/convention" ],
      [ "academio/experience_share_rules#index", academio_experience_share_rules_path, "/app/academy/experience/repartition" ],
      [ "academio/experience_conversations#index", academio_experience_conversations_path, "/app/academy/experience/messages" ],
      [ "academio/contacts#index", academio_contacts_path(q: "lea", tag_id: 3, page: 2), "/app/academy/annuaire/reseau?page=2&q=lea&tag_id=3" ],
      [ "academio/contacts#show", academio_contact_path(@contact), "/app/academy/contacts/#{@contact.id}" ],
      [ "academio/contacts#new", new_academio_contact_path(role: "facilitator"), "/app/academy/contacts/new?role=facilitator" ],
      [ "academio/contacts#edit", edit_academio_contact_path(@contact), "/app/academy/contacts/#{@contact.id}/edit" ],
      # `step` et `new` (l'étape ouverte dans le panneau v1) ne s'emportent pas : l'éditeur React ouvre ses formulaires lui-même.
      [ "academio/workflows#show", academio_type_workflow_path(@type, step: 3, new: "before"), "/app/academy/types/#{@type.id}/workflow" ],
      [ "academio/participants#index", academio_participants_path(type_id: @type.id, session_id: 5, q: "lou"),
        "/app/academy/annuaire?q=lou&session_id=5&type_id=#{@type.id}" ],
      [ "academio/facilitators#index", academio_facilitators_path(q: "lou"), "/app/academy/annuaire/formateurs?q=lou" ],
      [ "academio/venues#index", academio_venues_path, "/app/academy/annuaire/lieux" ],
      [ "contacto/home#index", contacto_root_path, "/app/contacts" ],
      [ "contacto/contacts#index", contacto_contacts_path(q: "lea", type: "organisation", tag_id: 4, portal: "on", sort: "nom", dir: "desc", page: 2),
        "/app/contacts?acces=on&page=2&q=lea&sens=desc&tag_id=4&tri=nom&type=organisation" ],
      [ "contacto/contacts#show", contacto_contact_path(@contact), "/app/contacts/#{@contact.id}" ],
      [ "contacto/contacts#new", new_contacto_contact_path(kind: "organisation"), "/app/contacts/nouveau?kind=organisation" ],
      [ "contacto/merges#new", new_contacto_merge_path(contact_id: @contact.id, q: "lea"), "/app/contacts/fusion?contact_id=#{@contact.id}&q=lea" ],
      [ "contacto/doublons#index", contacto_doublons_path, "/app/contacts/doublons" ],
      [ "administratio/budgets#show", administratio_budget_path(structure_id: @structure.id, year: Date.current.year),
        "/app/administratif/budget?annee=#{Date.current.year}&structure_id=#{@structure.id}" ],
      [ "administratio/coda_imports#index", administratio_coda_imports_path, "/app/administratif/coda" ],
      [ "administratio/coda_imports#show", administratio_coda_import_path(@import), "/app/administratif/coda?import=#{@import.id}" ],
      [ "administratio/volunteers#index", administratio_volunteers_path(exercice: 2025), "/app/administratif/volontaires?exercice=2025" ],
      [ "administratio/structures#index", administratio_structures_path, "/app/administratif/structures" ],
      [ "administratio/finance_categories#index", administratio_finance_categories_path, "/app/administratif/categories" ],
      [ "administratio/expenses#index", administratio_expenses_path(status: "paid", q: "terreau", quarter: "2026-T4", pole_id: "aucun", exercice: 2026,
                                                                      project_id: 3, justificatif: "manquant", montant_min: "10", montant_max: "50", page: 2),
        "/app/administratif/depenses?exercice=2026&justificatif=manquant&montant_max=50&montant_min=10&pole_id=aucun&project_id=3&q=terreau&quarter=2026-T4&status=paid" ],
      [ "administratio/expenses#show", administratio_expense_path(@depense), "/app/administratif/depenses?piece=#{@depense.id}" ],
      [ "administratio/revenues#index", administratio_revenues_path(status: "received", q: "formation", filtres: "aucun"),
        "/app/administratif/recettes?filtres=aucun&q=formation&status=received" ],
      [ "administratio/revenues#show", administratio_revenue_path(@recette), "/app/administratif/recettes?piece=#{@recette.id}" ],
      [ "administratio/membership_fee_rates#index", administratio_membership_fee_rates_path, "/app/administratif/membres/bareme" ],
      [ "administratio/general_assemblies#index", administratio_general_assemblies_path(structure_id: @structure.id, exercice: 2025),
        "/app/administratif/assemblees?exercice=2025&structure_id=#{@structure.id}" ],
      [ "administratio/general_assemblies#new", new_administratio_general_assembly_path(structure_id: @structure.id),
        "/app/administratif/assemblees?piece=nouvelle&structure_id=#{@structure.id}" ],
      [ "administratio/invoice_email_templates#index", administratio_invoice_emails_path, "/app/administratif/modeles-factures" ],
      [ "administratio/invoice_email_templates#edit", administratio_edit_invoice_email_path(@structure, @pole),
        "/app/administratif/modeles-factures?pole=#{@pole.id}&structure=#{@structure.id}" ],
      [ "administratio/peppol_invoices#index", administratio_peppol_invoices_path(facture: @facture_peppol.id),
        "/app/administratif/peppol?facture=#{@facture_peppol.id}" ],
      [ "administratio/products#index", administratio_products_path(piece: @produit.id), "/app/administratif/produits?piece=#{@produit.id}" ],
      [ "administratio/sales#index", administratio_sales_path(exercice: "tous", piece: @vente.id),
        "/app/administratif/ventes?exercice=tous&piece=#{@vente.id}" ],
      [ "administratio/sales#show", administratio_sale_path(@vente), "/app/administratif/ventes?piece=#{@vente.id}" ],
      # La page d'un fournisseur : le tiroir de l'écran Fournisseurs. `annee` devient `exercice` ; vide (« toutes les années »),
      # `exercice=tous` ; absent, l'exercice retenu en session (testé à part, car il dépend des lignes qui précèdent).
      [ "administratio/suppliers#show", administratio_fournisseur_path(@fournisseur, annee: Date.current.year),
        "/app/administratif/fournisseurs?contact=#{@fournisseur.id}&exercice=#{Date.current.year}" ],
      [ "administratio/suppliers#par_nom", par_nom_administratio_fournisseurs_path(nom: " Papeterie  Exemple ", annee: 2025, structure_id: @structure.id),
        "/app/administratif/fournisseurs?exercice=2025&nom=Papeterie+Exemple&structure_id=#{@structure.id}" ],
      # La liste des Fournisseurs : `annee` devient `exercice`, `piece` devient `contact`, les rôles se croisent avec ceux du répertoire
      # (`inconnu` tombe), le tri inconnu et la page (qui n'existe plus) ne s'emportent pas.
      [ "administratio/suppliers#index", administratio_fournisseurs_path(annee: 2025, q: "pepiniere", roles: %w[client les_deux inconnu], tri: "depenses", sens: "asc",
                                                                         structure_id: @structure.id, piece: @fournisseur.id, page: 2),
        "/app/administratif/fournisseurs?contact=#{@fournisseur.id}&exercice=2025&q=pepiniere&sens=asc&structure_id=#{@structure.id}&tri=depenses&roles%5B%5D=client&roles%5B%5D=les_deux" ],
      # La caisse : la structure et l'exercice sont ceux que la garde retient.
      [ "administratio/caisse#show", administratio_caisse_path(exercice: 2026, structure_id: @structure.id),
        "/app/administratif/caisse?exercice=2026&structure_id=#{@structure.id}" ],
      # La liste des Membres : filtres de la v1 et membre ouvert (`piece`) ; `page` n'existe plus (plus de pagination).
      [ "administratio/members#index", administratio_members_path(membership_type: "effectif", fee_status: "pending", structure_id: @structure.id,
                                                                  piece: member_enrollments(:one_wallonie).id, page: 2),
        "/app/administratif/membres?fee_status=pending&membership_type=effectif&piece=#{member_enrollments(:one_wallonie).id}&structure_id=#{@structure.id}" ],
      [ "administratio/members#new", new_administratio_member_path, "/app/administratif/membres?piece=nouveau" ],
      # Les gestes d'un membre sont ceux de son tiroir ; la promotion de contacts est une page React ; le comptoir (vente,
      # produit), l'AG et le barème ouvrent le tiroir ou le formulaire de leur liste.
      [ "administratio/members#edit_type", edit_type_administratio_member_path(@adhesion), "/app/administratif/membres?geste=type&piece=#{@adhesion.id}" ],
      [ "administratio/members#edit_fee", edit_fee_administratio_member_path(@adhesion), "/app/administratif/membres?geste=payer&piece=#{@adhesion.id}" ],
      [ "administratio/members#edit_registry", edit_registry_administratio_member_path(@adhesion), "/app/administratif/membres?geste=registre&piece=#{@adhesion.id}" ],
      [ "administratio/members#edit_emails", edit_emails_administratio_member_path(@adhesion), "/app/administratif/membres?geste=adresses&piece=#{@adhesion.id}" ],
      [ "administratio/members#from_contacts", from_contacts_administratio_members_path, "/app/administratif/membres/promouvoir" ],
      [ "administratio/membership_fee_rates#new", new_administratio_membership_fee_rate_path, "/app/administratif/membres/bareme?nouvelle=1" ],
      [ "administratio/sales#new", new_administratio_sale_path, "/app/administratif/ventes?piece=nouvelle" ],
      [ "administratio/sales#edit", edit_administratio_sale_path(@vente), "/app/administratif/ventes?mode=modifier&piece=#{@vente.id}" ],
      [ "administratio/products#new", new_administratio_product_path, "/app/administratif/produits?piece=nouveau" ],
      [ "administratio/products#edit", edit_administratio_product_path(@produit), "/app/administratif/produits?piece=#{@produit.id}" ],
      [ "administratio/general_assemblies#edit", edit_administratio_general_assembly_path(@assemblee),
        "/app/administratif/assemblees?piece=#{@assemblee.id}&structure_id=#{@structure.id}" ],
      [ "administratio/fiscal_years#show", administratio_fiscal_year_path(@exercice),
        "/app/administratif/exercices?fiche=#{@exercice.id}&structure_id=#{@structure.id}" ],
      [ "administratio/fiscal_years#annex", annexe_administratio_fiscal_year_path(@exercice),
        "/app/administratif/exercices?fiche=#{@exercice.id}&mode=annexe&structure_id=#{@structure.id}" ],
      # Le reste d'Administratif : Exercices (la liste), Échéancier, Subsides, Factures de vente, Frais km. La structure est celle que
      # la garde retient, l'exercice celui de la session ; la pièce ouverte une pièce du hub.
      [ "administratio/fiscal_years#index", administratio_fiscal_years_path(structure_id: @structure.id),
        "/app/administratif/exercices?structure_id=#{@structure.id}" ],
      [ "administratio/deadlines#index", administratio_deadlines_path(structure_id: @structure.id, year: @an),
        "/app/administratif/echeancier?exercice=#{@an}&structure_id=#{@structure.id}" ],
      [ "administratio/subsidies#index", administratio_subsidies_path(piece: @subside.id),
        "/app/administratif/subsides?piece=#{@subside.id}&structure_id=#{@structure.id}" ],
      [ "administratio/subsidies#show", administratio_subsidy_path(@subside),
        "/app/administratif/subsides?piece=#{@subside.id}&structure_id=#{@structure.id}" ],
      [ "administratio/subsidies#new", new_administratio_subsidy_path(structure_id: @structure.id),
        "/app/administratif/subsides?piece=nouveau&structure_id=#{@structure.id}" ],
      [ "administratio/subsidies#edit", edit_administratio_subsidy_path(@subside),
        "/app/administratif/subsides?mode=modifier&piece=#{@subside.id}&structure_id=#{@structure.id}" ],
      [ "administratio/sales_invoices#index", administratio_sales_invoices_path(status: "draft", q: "taille", piece: @facture.id),
        "/app/administratif/factures?piece=#{@facture.id}&q=taille&status=draft" ],
      [ "administratio/sales_invoices#show", administratio_sales_invoice_path(@facture), "/app/administratif/factures?piece=#{@facture.id}" ],
      [ "administratio/sales_invoices#new", new_administratio_sales_invoice_path(revenue_id: @recette.id),
        "/app/administratif/factures?piece=nouvelle&recette=#{@recette.id}" ],
      [ "administratio/sales_invoices#edit", edit_administratio_sales_invoice_path(@facture),
        "/app/administratif/factures?mode=modifier&piece=#{@facture.id}" ],
      [ "administratio/mileage_claims#index", administratio_mileage_claims_path(status: "approved", exercice: @an, piece: @note_km_approuvee.id),
        "/app/administratif/frais-km?exercice=#{@an}&piece=#{@note_km_approuvee.id}&status=approved" ],
      [ "administratio/mileage_claims#show", administratio_mileage_claim_path(@note_km), "/app/administratif/frais-km?piece=#{@note_km.id}" ],
      [ "administratio/mileage_claims#edit", edit_administratio_mileage_claim_path(@note_km),
        "/app/administratif/frais-km?geste=corriger&piece=#{@note_km.id}" ],
      [ "administratio/mileage_claims#pay", pay_administratio_mileage_claim_path(@note_km_approuvee),
        "/app/administratif/frais-km?geste=payer&piece=#{@note_km_approuvee.id}" ],
      # La page TVA d'un trimestre : structure, exercice et trimestre sont ceux que la garde retient ; l'onglet des pièces et le filtre
      # « À corriger » sont ceux de la v1.
      [ "administratio/tva#show", administratio_tva_path(quarter: "2026-T3", exercice: 2026, structure_id: @structure.id, onglet: "recettes", a_corriger: "1"),
        "/app/administratif/tva?a_corriger=1&exercice=2026&onglet=recettes&quarter=2026-T3&structure_id=#{@structure.id}" ],
      [ "administratio/tva#listing", listing_administratio_tva_path(structure_id: @structure.id, year: 2025),
        "/app/administratif/tva/listing?annee=2025&structure_id=#{@structure.id}" ],
      # Rapprochement, Mouvements et formulaires des pièces : compte, mouvement et exercice sont ceux que la garde retient.
      [ "administratio/reconciliation#show", administratio_reconciliation_path(vue: "ecartes", q: "loxam", account: @caisse.id, direction: "out", month: "2026-03", page: 2, tx: @mouvement.id, exercice: @annee),
        "/app/administratif/rapprochement?compte=#{@caisse.id}&exercice=#{@annee}&mois=2026-03&page=2&piece=#{@mouvement.id}&q=loxam&sens=out&status=ecartes" ],
      [ "administratio/transactions#index", administratio_transactions_path(status: "ignored", q: "loxam", cash_account_id: @caisse.id, piece: @mouvement.id),
        "/app/administratif/mouvements?cash_account_id=#{@caisse.id}&exercice=#{@annee}&piece=#{@mouvement.id}&q=loxam&status=ignored" ],
      [ "administratio/transactions#show", administratio_transaction_path(@mouvement), "/app/administratif/mouvements?piece=#{@mouvement.id}" ],
      [ "administratio/transactions#new", new_administratio_transaction_path, "/app/administratif/mouvements?piece=nouveau" ],
      [ "administratio/transactions#edit", edit_administratio_transaction_path(@mouvement), "/app/administratif/mouvements?piece=#{@mouvement.id}" ],
      [ "administratio/expenses#new", new_administratio_expense_path(dupliquer: @depense.id, from_transaction: @mouvement.id,
                                                                     return_to: "/administratio/reconciliation?q=loxam&suivant=#{@mouvement.id}"),
        "/app/administratif/depenses?depuis=#{@mouvement.id}&dupliquer=#{@depense.id}&piece=nouvelle&retour=%2Fadministratif%2Frapprochement%3Fpiece%3D#{@mouvement.id}%26q%3Dloxam" ],
      [ "administratio/expenses#edit", edit_administratio_expense_path(@depense), "/app/administratif/depenses?mode=modifier&piece=#{@depense.id}" ],
      [ "administratio/revenues#new", new_administratio_revenue_path(dupliquer: @recette.id), "/app/administratif/recettes?dupliquer=#{@recette.id}&piece=nouvelle" ],
      [ "administratio/revenues#edit", edit_administratio_revenue_path(@recette), "/app/administratif/recettes?mode=modifier&piece=#{@recette.id}" ],
      [ "account#show", account_path, "/app/account" ],
      [ "account#password", password_account_path, "/app/account/password" ],
      [ "account#language", language_account_path, "/app/account/language" ],
      [ "account#preferences", preferences_account_path, "/app/account/preferences" ],
      [ "account#notifications", notifications_account_path, "/app/account/notifications" ],
      [ "account#api_tokens", api_tokens_account_path, "/app/account/api_tokens" ]
    ]
  end

  # [clé de la table, route v1, chemin React attendu] : les Réglages du hub (admins du hub).
  def lignes_reglages
    [
      [ "hub_settings/poles#index", hub_settings_poles_path, "/app/hub/reglages/poles" ],
      [ "hub_settings/message_categories#index", hub_settings_message_categories_path, "/app/hub/reglages/categories-messages" ],
      [ "hub_settings/exports#index", hub_settings_exports_path, "/app/hub/reglages/exports" ],
      [ "hub_settings/email_deliveries#index", hub_settings_email_deliveries_path(q: "lou", kind: "sign_in", status: "sent", page: 2),
        "/app/hub/reglages/emails?kind=sign_in&page=2&q=lou&status=sent" ],
      [ "hub_settings/marketplace#show", hub_settings_marketplace_path, "/app/hub/reglages/marketplace" ],
      [ "hub_settings/carnets#index", hub_settings_carnets_path, "/app/hub/reglages/notebooks" ],
      [ "hub_settings/carnet_team#show", hub_settings_carnet_team_path, "/app/hub/reglages/notebook-team" ],
      [ "hub_settings/carnet_requests#index", hub_settings_carnet_requests_path, "/app/hub/reglages/notebook-requests" ],
      [ "hub_settings/fiscality#show", hub_settings_fiscality_path, "/app/hub/settings/taxes" ],
      [ "hub_settings/finances#show", hub_settings_finances_path, "/app/hub/settings/finances" ],
      [ "hub_settings/welcome_screen#show", hub_settings_welcome_screen_path, "/app/hub/settings/welcome-screen" ],
      [ "hub_settings/google_calendar#index", hub_settings_google_calendar_path, "/app/hub/settings/google-calendar" ],
      [ "hub_settings/api_tokens#index", hub_settings_api_tokens_path, "/app/hub/settings/api-tokens" ],
      # Lot 3 : l'organisation du hub, Nova, Semos et les congés scolaires.
      [ "hub_settings/groups#index", hub_settings_groups_path, "/app/hub/reglages/groupes" ],
      [ "hub_settings/tools#index", hub_settings_tools_path, "/app/hub/reglages/outils" ],
      [ "hub_settings/projects#index", hub_settings_projects_path, "/app/hub/reglages/projets" ],
      [ "hub_settings/school_holidays#index", hub_settings_school_holidays_path, "/app/conges-scolaires" ],
      [ "hub_settings/meeting_types#index", hub_settings_meeting_types_path, "/app/hub/reglages/types-reunion" ],
      [ "hub_settings/meeting_types#show", hub_settings_meeting_type_path(@type_reunion), "/app/hub/reglages/types-reunion" ],
      [ "hub_settings/nova_skills#index", hub_settings_nova_skills_path, "/app/hub/settings/nova" ],
      [ "hub_settings/nova_skill_repos#index", hub_settings_nova_skill_repos_path, "/app/hub/settings/nova" ],
      [ "hub_settings/semos_outlets#index", hub_settings_semos_outlets_path, "/app/hub/reglages/semos-outlets" ],
      # Personnes et rôles : la liste, et l'étape « dans quels projets ? » (`?affecter=`, les membres du hub seulement).
      [ "hub_settings/people#index", hub_settings_people_path, "/app/hub/reglages/personnes" ],
      [ "hub_settings/invitation_assignments#new", new_hub_settings_invitation_assignment_path(user_ids: [ users(:two).id ]),
        "/app/hub/reglages/personnes?affecter=#{users(:two).id}" ],
      # Gestes isolés : la bibliothèque des modèles de liste.
      [ "hub_settings/todolist_templates#index", hub_settings_todolist_templates_path, "/app/hub/reglages/modeles-listes" ],
      [ "hub_settings/todolist_templates#show", hub_settings_todolist_template_path(@modele_liste), "/app/hub/reglages/modeles-listes" ]
    ]
  end

  # [clé de la table, route v1, chemin React attendu] : les pages hors Réglages du hub (gardes propres).
  def lignes_gestes
    [
      [ "meeting_types#show", meeting_type_path(@type_reunion), "/app/meetings/types/#{@type_reunion.id}" ],
      [ "folders#show", folder_path(@dossier), "/app/projets/dossiers/#{@dossier.id}?hub=#{@hub.id}" ],
      # « Nouveau projet » : le type (`kind`) devient `type`, le hub est celui de la garde. L'annuaire est la vue « Tous les projets ».
      [ "projects#new", new_project_path(kind: "design"), "/app/projets/nouveau?hub=#{@hub.id}&type=design" ],
      [ "projects#directory", projects_directory_path, "/app/projets?vue=tous" ],
      # L'accueil des projets : `/projects`. La racine (même action) ouvre l'accueil de l'app, voir le test dédié.
      [ "projects#index", projects_path, "/app/projets" ]
    ]
  end

  test "chaque page v1 des Réglages du hub redirige vers son écran React, en gardant ses filtres" do
    lignes_reglages.each do |cle, v1, react|
      get v1
      assert_redirected_to react, "#{cle} (#{v1})"
    end
  end

  test "Réglages du hub : sans être admin du hub courant, le refus reste un refus (jamais l'écran React)" do
    autre = users(:two) # membre de Wallonie ; admin de Catalunya : ce droit ne vaut pas ici
    Membership.find_or_create_by!(user: autre, hub: @other_hub) { |m| m.role = "admin" }
    sign_out
    sign_in_as autre
    post switch_hub_path(@hub)
    lignes_reglages.each do |cle, v1, _|
      get v1
      assert_redirected_to root_path, "#{cle} : un simple membre ne passe pas"
    end
  end

  test "Réglages du hub : sans connexion, la porte d'entrée" do
    sign_out
    lignes_reglages.each do |cle, v1, _|
      get v1
      assert_redirected_to new_session_path, cle
    end
  end

  test "Réglages du hub : `?ancienne=1` garde les catégories financières et la fusion de personnes en v1" do
    get hub_settings_finance_categories_path(ancienne: 1)
    assert_response :success
    get adminland_new_people_merge_path(ancienne: 1)
    assert_response :success
  end

  test "l'étape « dans quels projets ? » n'emporte que les membres du hub : un compte d'un autre hub tombe, jamais emporté" do
    etranger = User.create!(email_address: "ailleurs@exemple.org", first_name: "Ève", last_name: "Ailleurs", password: "secret-secret-1")
    @other_hub.memberships.create!(user: etranger, role: "member")
    local = users(:two)

    get new_hub_settings_invitation_assignment_path(user_ids: [ etranger.id ])
    assert_redirected_to hub_settings_people_path, "aucun membre du hub : la liste, sans étape"
    follow_redirect!
    assert_redirected_to "/app/hub/reglages/personnes"

    get new_hub_settings_invitation_assignment_path(user_ids: [ local.id, etranger.id, 0 ])
    assert_redirected_to "/app/hub/reglages/personnes?affecter=#{local.id}"

    # Des noms distincts : sans eux, `par_nom` ne départage pas deux personnes sans nom (ordre indéterminé).
    @user.update_columns(first_name: "Anne", last_name: "Dubois")
    local.update_columns(first_name: "Luc", last_name: "Martin")
    get new_hub_settings_invitation_assignment_path(user_ids: [ local.id, @user.id ])
    dans_l_ordre = User.where(id: [ @user.id, local.id ]).par_nom.map(&:id).join(",") # l'ordre de l'étape v1 : par nom
    assert_redirected_to "/app/hub/reglages/personnes?#{{ affecter: dans_l_ordre }.to_query}"

    get new_hub_settings_invitation_assignment_path
    assert_redirected_to hub_settings_people_path
  end

  test "les gestes de Personnes et rôles restent en v1 : ils écrivent, puis renvoient à l'écran React avec leur message" do
    membre = @hub.memberships.find_by!(user: users(:two))
    patch role_hub_settings_person_path(membre), params: { role: "admin" }
    assert_redirected_to hub_settings_people_path
    assert_equal "admin", membre.reload.role
    get hub_settings_people_path
    assert_redirected_to "/app/hub/reglages/personnes"
    assert flash[:notice].present?, "le message du geste survit à la redirection vers l'écran React"
  end

  test "un modèle de liste d'un autre hub, ou inconnu, reste un 404, jamais une redirection" do
    modele_etranger = @other_hub.todolist_templates.create!(name: "Ailleurs", creator: @user)
    [ hub_settings_todolist_template_path(modele_etranger), hub_settings_todolist_template_path(0) ].each do |chemin|
      get chemin
      assert_response :not_found, chemin
    end
  end

  test "la page v1 d'un type de réunion mène à la page React du type ; un type d'un autre hub ou inconnu reste un 404" do
    lignes_gestes.each do |cle, v1, react|
      get v1
      assert_redirected_to react, cle
    end
    etranger = @other_hub.meeting_types.create!(name: "Mañana")
    [ meeting_type_path(etranger), meeting_type_path(0) ].each do |chemin|
      get chemin
      assert_response :not_found, chemin
    end
  end

  test "Projets : « Nouveau projet » emporte le type, jamais le hub de la requête ; l'annuaire garde son choix « Mes projets »" do
    get new_project_path
    assert_redirected_to "/app/projets/nouveau?hub=#{@hub.id}"
    # Un hub forgé dans l'adresse n'est pas emporté : le projet naît dans le hub de la session.
    get new_project_path(hub: @other_hub.id, kind: "design")
    assert_redirected_to "/app/projets/nouveau?hub=#{@hub.id}&type=design"
    # Un type qui n'est pas un texte simple ne voyage pas.
    get "/projects/new?kind[]=design"
    assert_redirected_to "/app/projets/nouveau?hub=#{@hub.id}"
    get projects_directory_path(scope: "mine")
    assert_redirected_to "/app/projets"
  end

  test "Projets : la création lancée depuis une lentille (return_to, training_type_id) reste servie par la v1, qui sait y ramener" do
    get new_project_path(kind: "design", return_to: "conceptio")
    assert_response :success
    assert_select "input[type=hidden][name='project[kind]'][value=design]"
    activite = @other_hub.training_types.create!(name: "Poda")
    get new_project_path(kind: "academy", training_type_id: activite.id)
    assert_response :success # l'activité d'un autre hub n'est pas rattachée : `academio_web_test` le prouve sur la page servie
    assert_select "input[name='project[training_type_id]']", 0
  end

  test "Projets : /projects mène à l'accueil React des projets, sans emporter ce que la requête forge" do
    [ projects_path, projects_path(hub: @other_hub.id, vue: "tous", q: "x", racine: "1") ].each do |chemin|
      get chemin
      assert_redirected_to "/app/projets", chemin
    end
  end

  test "La racine (my.semisto.org) ouvre l'accueil de l'app, pas la page des projets" do
    [ root_path, root_path(hub: @other_hub.id, vue: "tous", q: "x") ].each do |chemin|
      get chemin
      assert_redirected_to "/app", chemin
    end
  end

  test "Projets : sans connexion, la racine garde la porte d'entrée, jamais l'écran React" do
    sign_out
    [ root_path, projects_path ].each do |chemin|
      get chemin
      assert_redirected_to new_session_path, chemin
    end
  end

  test "Projets : ?ancienne=1 garde la page v1 de l'accueil servie (sondes des lentilles, bancs de la barre permanente)" do
    [ root_path(ancienne: 1), projects_path(ancienne: 1) ].each do |chemin|
      get chemin
      assert_response :success, chemin
      assert_select "[data-testid=home-quick-nav]", 1
    end
  end

  test "Projets : en prise d'identité, l'accueil reste la page v1 (l'écran React ne s'ouvre pas au nom d'un autre)" do
    @user.update!(superadmin: true)
    cible = users(:two)
    post network_impersonations_path, params: { user_id: cible.id, hub_id: @hub.id }
    get root_path
    assert_response :success
    assert_select "[data-testid=impersonation-banner]"
  end

  test "Projets : le message d'un geste qui renvoie à la racine traverse la redirection et se lit dans l'app React" do
    html_avant = SpaController.html_path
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
    SpaController.html_path = html_avant
  end

  test "Projets : la page d'un projet ordinaire mène à son accueil React ; ?ancienne=1 garde la page v1 servie" do
    decor_projets
    get project_path(@projet)
    assert_redirected_to "/app/projets/#{@projet.id}"
    get project_path(@projet, ancienne: 1)
    assert_response :success
  end

  test "Projets : un lecteur d'un projet ouvert à tout le hub est redirigé vers l'accueil React (lecture seule)" do
    decor_projets
    @projet.update!(access: "all_access")
    lecteur = users(:two)
    Membership.find_by!(user: lecteur, hub: @hub).update!(role: "member", projects_access: "own")
    sign_out
    sign_in_as lecteur
    post switch_hub_path(@hub)
    get project_path(@projet)
    assert_redirected_to "/app/projets/#{@projet.id}"
  end

  test "Projets : la page d'un projet d'un autre hub, ou inconnu, reste un 404 sans Location" do
    ailleurs = Project.create!(hub: @other_hub, name: "Ailleurs", kind: "circle", creator: @user)
    [ project_path(ailleurs), project_path(0) ].each do |chemin|
      get chemin
      assert_response :not_found, chemin
      assert_nil response.headers["Location"], "#{chemin} : un 404 ne dit pas que le projet existe"
    end
  end

  test "Projets : un modèle et une session Academy gardent leur page v1 (l'écran React répondrait 404)" do
    modele = Project.create!(hub: @hub, name: "Modèle verger", kind: "circle", creator: @user, is_template: true)
    modele.project_memberships.create!(user: @user)
    session = Project.create!(hub: @hub, name: "Session de taille", kind: "academy", creator: @user)
    session.project_memberships.create!(user: @user)
    [ modele, session ].each do |projet|
      get project_path(projet)
      assert_response :success, projet.name
    end
  end

  test "Projets : en prise d'identité, la page d'un projet reste la page v1" do
    decor_projets
    superadmin = users(:one)
    superadmin.update!(superadmin: true)
    cible = users(:two)
    @projet.project_memberships.find_or_create_by!(user: cible)
    post network_impersonations_path, params: { user_id: cible.id, hub_id: @hub.id }
    get project_path(@projet)
    assert_response :success
  end

  test "la page v1 d'un dossier d'un autre hub, ou inconnu, reste un 404, jamais une redirection" do
    etranger = @other_hub.folders.create!(name: "Ailleurs")
    [ folder_path(etranger), folder_path(0) ].each do |chemin|
      get chemin
      assert_response :not_found, chemin
    end
  end

  test "Réglages du hub : un type de réunion d'un autre hub ou inconnu reste un 404, jamais une redirection" do
    etranger = @other_hub.meeting_types.create!(name: "Mañana")
    [ hub_settings_meeting_type_path(etranger), hub_settings_meeting_type_path(0) ].each do |chemin|
      get chemin
      assert_response :not_found, chemin
    end
  end

  test "un refus d'un formulaire v1 des Réglages traverse la redirection et se lit dans l'app React" do
    html_avant = SpaController.html_path
    SpaController.html_path = file_fixture("spa.html")
    patch hub_settings_marketplace_path, params: { monthly_reward_cap: "-1" }
    assert_redirected_to hub_settings_marketplace_path
    refus = flash[:alert]
    assert_predicate refus, :present?
    follow_redirect!
    assert_redirected_to "/app/hub/reglages/marketplace"
    follow_redirect!
    assert_response :success
    assert_equal refus, Nokogiri::HTML(response.body).at_css('meta[name="flash-alert"]')["content"]
  ensure
    SpaController.html_path = html_avant
  end

  # --- Projets et leurs outils (lot 1) ------------------------------------------

  def decor_projets
    @projet = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user)
    @projet.project_memberships.create!(user: @user)
    @coffre = @projet.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    @lien = Recording.compose!(bucket: @projet, creator: @user, parent: @coffre,
                               recordable: CloudLink.new(url: "https://exemple.test/x", service: "other"), title: "Tableur")
    @todoset = @projet.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    # Lot 2 : un élément de chaque outil dont la page v1 redirige.
    @tableau = @projet.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    @message = Recording.compose!(bucket: @projet, creator: @user, parent: @tableau, recordable: Message.new, title: "Point météo")
    @document = Recording.compose!(bucket: @projet, creator: @user, parent: @coffre, recordable: Document.new, title: "Charte")
    @document.recordable.update!(body: "<div>corps</div>")
    @fichier = fichier_dans(@projet, @coffre)
    @cartes = @projet.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording
    @colonne = @cartes.children.where(recordable_type: "CardColumn").order(:position).first
    @carte = Recording.compose!(bucket: @projet, creator: @user, parent: @colonne, recordable: Card.new, title: "Commander les plants")
    @boite = @projet.install_tool!(kind: "inbox", name: "Transferts", creator: @user).root_recording
    @transfert = Recording.compose!(bucket: @projet, creator: @user, parent: @boite, title: "Devis",
                                    recordable: InboxForward.new(from_name: "Client X", from_email: "client@exemple.org", subject: "Devis"))
    @retros = @projet.install_tool!(kind: "retrospective", name: "Rétro", creator: @user).root_recording
    @retro = Retrospective.start!(@retros, creator: @user, title: "Bilan")
    @post_it = @retro.recordable.add_note!(kind: "keep", text: "Garder la serre", creator: @user)
    # Lot 6 : une liste et une tâche du premier outil Tâches, une ligne de MES heures.
    @liste = Recording.compose!(bucket: @projet, creator: @user, parent: @todoset, recordable: Todolist.new, title: "Préparer le terrain")
    @tache = Recording.compose!(bucket: @projet, creator: @user, parent: @liste, recordable: Todo.new, title: "Bêcher")
    @pointage = Recording.compose!(bucket: @projet, creator: @user, title: "Exemple, 2 h",
                                   recordable: Timesheet.new(user: @user, worked_on: Date.current, hours: 2))
  end

  def fichier_dans(projet, coffre, notes: nil)
    upload = Upload.new
    rec = Recording.compose!(bucket: projet, creator: @user, parent: coffre, recordable: upload, title: "Plan")
    upload.file.attach(io: file_fixture("sample.txt").open, filename: "sample.txt", content_type: "text/plain")
    upload.update!(notes: notes) if notes
    rec
  end

  def lignes_projets
    base = "/app/projets/#{@projet.id}"
    [
      [ "projects#show", project_path(@projet), base ],
      [ "cloud_links#show", cloud_link_path(@lien), "#{base}/documents/lien/#{@lien.id}" ],
      [ "hill_charts#settings", hill_chart_settings_path(@todoset), "#{base}/taches/hill-chart#colline-reglages" ],
      [ "todolist_template_copies#new", new_todoset_template_copy_path(@todoset), "#{base}/taches/modeles" ],
      [ "hill_charts#history", hill_chart_history_path(@todoset), "#{base}/taches/hill-chart#colline-historique" ],
      [ "cloud_links#new", new_vault_cloud_link_path(@coffre), "#{base}/documents/liens/nouveau?dossier=#{@coffre.id}" ],
      [ "messages#show", message_path(@message), "#{base}/messages/#{@message.id}" ],
      [ "messages#new", new_message_board_message_path(@tableau), "#{base}/messages/nouveau?tableau=#{@tableau.id}" ],
      [ "documents#show", document_path(@document), "#{base}/documents/document/#{@document.id}" ],
      [ "documents#new", new_vault_document_path(@coffre), "#{base}/documents/nouveau?dossier=#{@coffre.id}" ],
      [ "uploads#show", upload_path(@fichier), "#{base}/documents/fichier/#{@fichier.id}" ],
      [ "card_columns#show", card_column_path(@colonne), "#{base}/colonnes/#{@colonne.id}" ],
      [ "cards#show", card_path(@carte), "#{base}/cartes/#{@carte.id}" ],
      [ "inbox_forwards#show", inbox_forward_path(@transfert), "#{base}/forwards/#{@transfert.id}" ],
      [ "retrospectives#new", new_retrospective_board_retrospective_path(@retros), "#{base}/retrospectives/new?board=#{@retros.id}" ],
      [ "retrospectives#show", retrospective_path(@retro), "#{base}/retrospectives/#{@retro.id}?board=#{@retros.id}" ],
      [ "retro_notes#show", retro_note_path(@post_it), "#{base}/retrospectives/#{@retro.id}?board=#{@retros.id}&step=kiss#retro_note_#{@post_it.id}" ]
    ]
  end

  # Lot 6 : les pages d'OUTIL (recording retrouvé dans le hub, `projet` est celui du recording).
  def lignes_outils
    base = "/app/projets/#{@projet.id}"
    [
      [ "todolists#show", todolist_path(@liste), "#{base}/todolists/#{@liste.id}" ],
      [ "todos#show", todo_path(@tache), "#{base}/todos/#{@tache.id}" ],
      [ "card_tables#show", card_table_path(@cartes), "#{base}/tableaux/#{@cartes.id}" ],
      [ "card_columns#new", new_card_table_card_column_path(@cartes), "#{base}/tableaux/#{@cartes.id}" ],
      [ "cards#new", new_card_column_card_path(@colonne), "#{base}/tableaux/#{@cartes.id}/cartes/nouvelle?colonne=#{@colonne.id}" ],
      [ "inboxes#show", inbox_path(@boite), "#{base}/inboxes/#{@boite.id}" ],
      [ "retrospective_boards#show", retrospective_board_path(@retros), "#{base}/retrospectives?board=#{@retros.id}" ],
      [ "hill_charts#composer", hill_chart_composer_path(@todoset), "#{base}/taches/hill-chart" ],
      # Racines d'outil, 1/3 : Messages. `tableau` est celui de la page, jamais un autre.
      [ "message_boards#show", message_board_path(@tableau), "#{base}/messages?tableau=#{@tableau.id}" ],
      [ "message_categories#index", message_board_categories_path(@tableau), "#{base}/messages/categories?tableau=#{@tableau.id}" ],
      # Racines d'outil, 2/3 : Tâches. Le premier outil Tâches du projet est celui que lit l'écran React.
      [ "todosets#show", todoset_path(@todoset), "#{base}/taches" ],
      # Racines d'outil, 3/3 : Docs. La racine du coffre et ses dossiers.
      [ "vaults#show", vault_path(@coffre), "#{base}/documents/#{@coffre.id}" ]
    ]
  end

  # Lot 6 : les pages d'un PROJET (reporting, réglages) et de MES heures (modifier).
  def lignes_pages_de_projet
    [
      [ "reporting#show", project_reporting_path(@projet), "/app/projets/#{@projet.id}/reporting" ],
      [ "projects#edit", edit_project_path(@projet), "/app/projets/#{@projet.id}/reglages" ],
      [ "timesheets#edit", edit_timesheet_path(@pointage), "/app/timesheets/#{@pointage.id}/edit" ]
    ]
  end

  def decor_evenements
    @projet_ev = Project.create!(hub: @hub, name: "Verger partagé", kind: "circle", creator: @user)
    @projet_ev.project_memberships.create!(user: @user)
    @calendrier = @projet_ev.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    @evenement = Recording.compose!(bucket: @projet_ev, creator: @user, parent: @calendrier,
                                    recordable: ScheduleEntry.new(starts_at: Time.zone.local(2027, 3, 15, 9)), title: "Atelier taille")
  end

  # « Annuler » du composer React revient au calendrier de CE projet (la page v1 y menait) : le chemin est posé
  # par la garde, jamais lu de la requête.
  def retour_calendrier(projet) = CGI.escape(calendar_path(project_ids: [ projet.id ]))

  def lignes_evenements
    [
      [ "schedule_entries#new", new_schedule_schedule_entry_path(@calendrier, date: "2027-03-15"),
        "/app/events/new?date=2027-03-15&hub=#{@hub.id}&retour=#{retour_calendrier(@projet_ev)}&target_project_id=#{@projet_ev.id}" ],
      [ "schedule_entries#edit", edit_schedule_entry_path(@evenement), "/app/events/#{@evenement.id}/edit" ]
    ]
  end

  test "les pages v1 des projets et de leurs outils (lots 1 à 5) redirigent vers leur écran React, avec l'adresse exacte" do
    decor_projets
    lignes_projets.each do |cle, v1, react|
      get v1
      assert_redirected_to react, "#{cle} (#{v1})"
    end
  end

  test "Projets : un élément d'un autre hub, ou inconnu, reste un 404 et ne révèle rien" do
    decor_projets
    ailleurs = Project.create!(hub: @other_hub, name: "Ailleurs", kind: "circle", creator: @user)
    coffre = ailleurs.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    lien = Recording.compose!(bucket: ailleurs, creator: @user, parent: coffre,
                              recordable: CloudLink.new(url: "https://exemple.test/y", service: "other"), title: "Autre")
    todoset = ailleurs.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    tableau = ailleurs.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    message = Recording.compose!(bucket: ailleurs, creator: @user, parent: tableau, recordable: Message.new, title: "Ailleurs")
    document = Recording.compose!(bucket: ailleurs, creator: @user, parent: coffre, recordable: Document.new, title: "Ailleurs")
    fichier = fichier_dans(ailleurs, coffre)
    cartes = ailleurs.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording
    colonne = cartes.children.where(recordable_type: "CardColumn").order(:position).first
    carte = Recording.compose!(bucket: ailleurs, creator: @user, parent: colonne, recordable: Card.new, title: "Ailleurs")
    boite = ailleurs.install_tool!(kind: "inbox", name: "Transferts", creator: @user).root_recording
    transfert = Recording.compose!(bucket: ailleurs, creator: @user, parent: boite, title: "Ailleurs",
                                   recordable: InboxForward.new(from_name: "X", from_email: "x@exemple.org", subject: "Ailleurs"))
    retros = ailleurs.install_tool!(kind: "retrospective", name: "Rétro", creator: @user).root_recording
    retro = Retrospective.start!(retros, creator: @user, title: "Ailleurs")
    post_it = retro.recordable.add_note!(kind: "keep", text: "Ailleurs", creator: @user)
    [ cloud_link_path(lien), hill_chart_settings_path(todoset), new_todoset_template_copy_path(todoset),
      hill_chart_history_path(todoset), message_path(message), new_message_board_message_path(tableau),
      document_path(document), new_vault_document_path(coffre), new_vault_cloud_link_path(coffre),
      upload_path(fichier), card_column_path(colonne), card_path(carte), inbox_forward_path(transfert),
      new_retrospective_board_retrospective_path(retros), retrospective_path(retro), retro_note_path(post_it),
      cloud_link_path(id: 0), hill_chart_settings_path(todoset_id: 0), new_todoset_template_copy_path(todoset_id: 0),
      hill_chart_history_path(todoset_id: 0), message_path(id: 0), new_message_board_message_path(message_board_id: 0),
      document_path(id: 0), new_vault_document_path(vault_id: 0), new_vault_cloud_link_path(vault_id: 0),
      upload_path(id: 0), card_column_path(id: 0), card_path(id: 0), inbox_forward_path(id: 0),
      new_retrospective_board_retrospective_path(retrospective_board_id: 0), retrospective_path(id: 0), retro_note_path(id: 0) ].each do |chemin|
      get chemin
      assert_response :not_found, chemin
      assert_nil response.headers["Location"], "#{chemin} : un 404 ne dit pas que l'élément existe"
    end
  end

  test "Projets : dans le MÊME hub, un membre « Ses projets » non membre d'un projet sur invitation reçoit un 404 sans Location" do
    decor_projets
    @projet.update!(access: "invite_only")
    membre = users(:two) # membre de Wallonie, ni membre de « Verger » ni admin du hub
    Membership.find_by!(user: membre, hub: @hub).update!(role: "member", projects_access: "own")
    sign_out
    sign_in_as membre
    post switch_hub_path(@hub)

    lignes_projets.each do |cle, v1, _|
      get v1
      assert_response :not_found, cle
      assert_nil response.headers["Location"], "#{cle} : un 404 ne dit pas que l'élément existe"
    end
  end

  test "Projets : le projet de l'adresse React est celui du recording, jamais celui de la requête" do
    decor_projets
    autre = Project.create!(hub: @hub, name: "Potager", kind: "circle", creator: @user)
    autre.project_memberships.create!(user: @user)

    get cloud_link_path(@lien, projet: autre.id)
    assert_redirected_to "/app/projets/#{@projet.id}/documents/lien/#{@lien.id}"
    get hill_chart_settings_path(@todoset, projet: autre.id)
    assert_redirected_to "/app/projets/#{@projet.id}/taches/hill-chart#colline-reglages"
    get new_todoset_template_copy_path(@todoset, projet: autre.id)
    assert_redirected_to "/app/projets/#{@projet.id}/taches/modeles"
    get new_vault_cloud_link_path(@coffre, projet: autre.id)
    assert_redirected_to "/app/projets/#{@projet.id}/documents/liens/nouveau?dossier=#{@coffre.id}"
    get card_path(@carte, projet: autre.id)
    assert_redirected_to "/app/projets/#{@projet.id}/cartes/#{@carte.id}"
    get message_path(@message, projet: autre.id)
    assert_redirected_to "/app/projets/#{@projet.id}/messages/#{@message.id}"
    get document_path(@document, projet: autre.id)
    assert_redirected_to "/app/projets/#{@projet.id}/documents/document/#{@document.id}"
    get new_vault_document_path(@coffre, projet: autre.id)
    assert_redirected_to "/app/projets/#{@projet.id}/documents/nouveau?dossier=#{@coffre.id}"
    get upload_path(@fichier, projet: autre.id)
    assert_redirected_to "/app/projets/#{@projet.id}/documents/fichier/#{@fichier.id}"
    get new_message_board_message_path(@tableau, projet: autre.id)
    assert_redirected_to "/app/projets/#{@projet.id}/messages/nouveau?tableau=#{@tableau.id}"
    get retrospective_path(@retro, projet: autre.id, board: 0)
    assert_redirected_to "/app/projets/#{@projet.id}/retrospectives/#{@retro.id}?board=#{@retros.id}"
  end

  test "Projets : une rétrospective garde l'étape demandée, un post-it celle de sa rétro" do
    decor_projets
    get retrospective_path(@retro, step: "aar")
    assert_redirected_to "/app/projets/#{@projet.id}/retrospectives/#{@retro.id}?board=#{@retros.id}&step=aar"
    get retrospective_path(@retro, step: [ "x" ])
    assert_redirected_to "/app/projets/#{@projet.id}/retrospectives/#{@retro.id}?board=#{@retros.id}"
    timeline = @retro.recordable.add_note!(kind: "high", text: "Belle journée", creator: @user)
    get retro_note_path(timeline, step: "kiss")
    assert_redirected_to "/app/projets/#{@projet.id}/retrospectives/#{@retro.id}?board=#{@retros.id}&step=timeline#retro_note_#{timeline.id}"
  end

  test "Projets : sans connexion, la porte d'entrée, jamais l'écran React" do
    decor_projets
    sign_out
    lignes_projets.each do |cle, v1, _|
      get v1
      assert_redirected_to new_session_path, cle
    end
  end

  test "Projets : une session Academy, ou l'outil que l'app ne lit pas, garde sa page v1 (pas de redirection vers un écran qui répondrait 404)" do
    decor_projets
    session = Project.create!(hub: @hub, name: "Session de taille", kind: "academy", creator: @user)
    session.project_memberships.create!(user: @user)
    coffre = session.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    lien = Recording.compose!(bucket: session, creator: @user, parent: coffre,
                              recordable: CloudLink.new(url: "https://exemple.test/z", service: "other"), title: "Programme")
    todoset_academy = session.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    tableau = session.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    message = Recording.compose!(bucket: session, creator: @user, parent: tableau, recordable: Message.new, title: "Infos")
    document = Recording.compose!(bucket: session, creator: @user, parent: coffre, recordable: Document.new, title: "Programme")
    document.recordable.update!(body: "<div>corps</div>")
    fichier = fichier_dans(session, coffre)
    cartes = session.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording
    colonne = cartes.children.where(recordable_type: "CardColumn").order(:position).first
    carte = Recording.compose!(bucket: session, creator: @user, parent: colonne, recordable: Card.new, title: "À faire")
    boite = session.install_tool!(kind: "inbox", name: "Transferts", creator: @user).root_recording
    transfert = Recording.compose!(bucket: session, creator: @user, parent: boite, title: "Devis",
                                   recordable: InboxForward.new(from_name: "X", from_email: "x@exemple.org", subject: "Devis"))
    retros = session.install_tool!(kind: "retrospective", name: "Rétro", creator: @user).root_recording
    retro = Retrospective.start!(retros, creator: @user, title: "Bilan")
    post_it = retro.recordable.add_note!(kind: "keep", text: "Garder", creator: @user)
    # Les pages React de tâches lisent LE premier outil Tâches du projet : un second reste en v1.
    second = @projet.install_tool!(kind: "todoset", name: "À faire aussi", creator: @user).root_recording

    [ cloud_link_path(lien), hill_chart_settings_path(todoset_academy), new_todoset_template_copy_path(todoset_academy),
      hill_chart_history_path(todoset_academy), hill_chart_settings_path(second), new_todoset_template_copy_path(second),
      hill_chart_history_path(second), message_path(message), new_message_board_message_path(tableau),
      document_path(document), new_vault_document_path(coffre), new_vault_cloud_link_path(coffre), upload_path(fichier),
      card_column_path(colonne), card_path(carte), inbox_forward_path(transfert),
      new_retrospective_board_retrospective_path(retros), retrospective_path(retro) ].each do |chemin|
      get chemin
      assert_response :success, chemin
    end
    # Un post-it n'a pas de page : en session Academy, il mène à la page v1 de sa rétro.
    get retro_note_path(post_it)
    assert_redirected_to retrospective_path(retro, step: "kiss", anchor: "retro_note_#{post_it.id}")
  end

  test "Projets : un outil éteint par le projet garde sa page v1 (l'écran React répondrait 404)" do
    decor_projets
    %w[message_board vault card_table inbox retrospective].each do |genre|
      @projet.tools.find_by!(kind: genre).update!(enabled: false)
    end
    [ message_path(@message), new_message_board_message_path(@tableau), document_path(@document),
      new_vault_document_path(@coffre), new_vault_cloud_link_path(@coffre), upload_path(@fichier),
      card_column_path(@colonne), card_path(@carte), inbox_forward_path(@transfert),
      new_retrospective_board_retrospective_path(@retros), retrospective_path(@retro) ].each do |chemin|
      get chemin
      assert_response :success, chemin
    end
  end

  test "Projets : un document que l'écran React ne lit pas (corbeille, dossier à la corbeille, page d'un événement) garde sa page v1" do
    decor_projets
    sous = Recording.compose!(bucket: @projet, creator: @user, parent: @coffre, recordable: Vault.new, title: "Archives")
    dans_dossier = Recording.compose!(bucket: @projet, creator: @user, parent: sous, recordable: Document.new, title: "Rangé")
    jete = Recording.compose!(bucket: @projet, creator: @user, parent: @coffre, recordable: Document.new, title: "Jeté")
    agenda = @projet.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    evenement = Recording.compose!(bucket: @projet, creator: @user, parent: agenda,
                                   recordable: ScheduleEntry.new(starts_at: Time.current), title: "Atelier taille")
    page = Recording.compose!(bucket: @projet, creator: @user, parent: evenement, recordable: Document.new, title: "Compte rendu")

    # Un document d'un sous-dossier se lit en React, et son composeur lit ce sous-dossier.
    get document_path(dans_dossier)
    assert_redirected_to "/app/projets/#{@projet.id}/documents/document/#{dans_dossier.id}"
    get new_vault_document_path(sous)
    assert_redirected_to "/app/projets/#{@projet.id}/documents/nouveau?dossier=#{sous.id}"

    # La page d'un événement n'est sous aucun coffre : l'écran React répondrait 404.
    get document_path(page)
    assert_response :success
    # La corbeille se lit en v1 (bandeau, restauration) : l'écran React ne lit pas ce qui y est.
    jete.update!(status: "trashed", trashed_at: Time.current)
    get document_path(jete)
    assert_response :success
    sous.update!(status: "trashed", trashed_at: Time.current)
    get document_path(dans_dossier)
    assert_response :success, "dans un dossier à la corbeille : hors de l'écran React"
    get new_vault_document_path(sous)
    assert_response :success

    # « Modifier » suit la même règle : l'éditeur React répondrait 404 pour ce que l'écran ne lit pas.
    get edit_document_path(page)
    assert_response :success
    get edit_document_path(jete)
    assert_response :success
    get edit_document_path(dans_dossier)
    assert_response :success, "dans un dossier à la corbeille : « Modifier » reste en v1"
  end

  test "Projets : le composeur de lien ouvert depuis la lentille Academio (?retour=academio) garde sa page v1" do
    decor_projets
    get new_vault_cloud_link_path(@coffre, retour: "academio")
    assert_response :success, "le formulaire ouvert depuis la lentille Academio y revient : React ne connaît pas `retour`"
    get new_vault_cloud_link_path(@coffre)
    assert_redirected_to "/app/projets/#{@projet.id}/documents/liens/nouveau?dossier=#{@coffre.id}"
  end

  test "Outils : les pages d'outil, de projet et de mes heures redirigent vers leur écran React, avec l'adresse exacte" do
    decor_projets
    (lignes_outils + lignes_pages_de_projet).each do |cle, v1, react|
      get v1
      assert_redirected_to react, "#{cle} (#{v1})"
    end
  end

  test "Outils : le filtre du tableau de cartes voyage, le tableau de la carte est celui de sa colonne, `projet` celui du recording" do
    decor_projets
    autre = Project.create!(hub: @hub, name: "Potager", kind: "circle", creator: @user)
    autre.project_memberships.create!(user: @user)
    base = "/app/projets/#{@projet.id}"
    get card_table_path(@cartes, filter: "plants", projet: autre.id)
    assert_redirected_to "#{base}/tableaux/#{@cartes.id}?filter=plants"
    get card_table_path(@cartes, filter: [ "x" ])
    assert_redirected_to "#{base}/tableaux/#{@cartes.id}"
    get new_card_column_card_path(@colonne, tableau: 0, projet: autre.id)
    assert_redirected_to "#{base}/tableaux/#{@cartes.id}/cartes/nouvelle?colonne=#{@colonne.id}"
    get todolist_path(@liste, projet: autre.id)
    assert_redirected_to "#{base}/todolists/#{@liste.id}"
    get todo_path(@tache, projet: autre.id)
    assert_redirected_to "#{base}/todos/#{@tache.id}"
    get retrospective_board_path(@retros, projet: autre.id, board: 0)
    assert_redirected_to "#{base}/retrospectives?board=#{@retros.id}"
  end

  test "Outils : ?ancienne=1, un cadre Turbo et la prise d'identité gardent la page v1 servie" do
    decor_projets
    (lignes_outils + lignes_pages_de_projet).each do |cle, v1, _|
      get v1, params: { ancienne: 1 }
      assert_response :success, "#{cle} en ?ancienne=1"
    end
    # La modale d'un composeur v1 (cadre `card_modal`) et le composeur de la colline (cadre `hill_composer`).
    get new_card_column_card_path(@colonne), headers: { "Turbo-Frame" => "card_modal" }
    assert_response :success
    get new_card_table_card_column_path(@cartes), headers: { "Turbo-Frame" => "card_modal" }
    assert_response :success
    get hill_chart_composer_path(@todoset), headers: { "Turbo-Frame" => "hill_composer" }
    assert_response :success

    cible = users(:two)
    @user.update!(superadmin: true)
    @projet.project_memberships.find_or_create_by!(user: cible)
    post network_impersonations_path, params: { user_id: cible.id, hub_id: @hub.id }
    (lignes_outils + lignes_pages_de_projet).each do |cle, v1, _|
      get v1
      assert_not_includes response.location.to_s, "/app/", "#{cle} en prise d'identité : jamais l'écran React"
    end
  end

  test "Outils : un élément d'un autre hub, ou inconnu, reste un 404 sans Location" do
    decor_projets
    ailleurs = Project.create!(hub: @other_hub, name: "Ailleurs", kind: "circle", creator: @user)
    todoset = ailleurs.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    liste = Recording.compose!(bucket: ailleurs, creator: @user, parent: todoset, recordable: Todolist.new, title: "Ailleurs")
    tache = Recording.compose!(bucket: ailleurs, creator: @user, parent: liste, recordable: Todo.new, title: "Ailleurs")
    cartes = ailleurs.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording
    colonne = cartes.children.where(recordable_type: "CardColumn").order(:position).first
    boite = ailleurs.install_tool!(kind: "inbox", name: "Transferts", creator: @user).root_recording
    retros = ailleurs.install_tool!(kind: "retrospective", name: "Rétro", creator: @user).root_recording
    pointage = Recording.compose!(bucket: ailleurs, creator: @user, title: "Ailleurs, 1 h",
                                  recordable: Timesheet.new(user: @user, worked_on: Date.current, hours: 1))
    [ todolist_path(liste), todo_path(tache), card_table_path(cartes), new_card_table_card_column_path(cartes),
      new_card_column_card_path(colonne), inbox_path(boite), retrospective_board_path(retros),
      hill_chart_composer_path(todoset), project_reporting_path(ailleurs), edit_project_path(ailleurs),
      edit_timesheet_path(pointage),
      todolist_path(id: 0), todo_path(id: 0), card_table_path(id: 0), new_card_table_card_column_path(card_table_id: 0),
      new_card_column_card_path(card_column_id: 0), inbox_path(id: 0), retrospective_board_path(id: 0),
      hill_chart_composer_path(todoset_id: 0), project_reporting_path(id: 0), edit_project_path(id: 0),
      edit_timesheet_path(id: 0) ].each do |chemin|
      get chemin
      assert_response :not_found, chemin
      assert_nil response.headers["Location"], "#{chemin} : un 404 ne dit pas que l'élément existe"
    end
  end

  test "Outils : dans le MÊME hub, un membre « Ses projets » non membre d'un projet sur invitation reçoit un 404 sans Location" do
    decor_projets
    @projet.update!(access: "invite_only")
    membre = users(:two)
    Membership.find_by!(user: membre, hub: @hub).update!(role: "member", projects_access: "own")
    sign_out
    sign_in_as membre
    post switch_hub_path(@hub)

    (lignes_outils + lignes_pages_de_projet).each do |cle, v1, _|
      get v1
      assert_response :not_found, cle
      assert_nil response.headers["Location"], "#{cle} : un 404 ne dit pas que l'élément existe"
    end
  end

  test "Outils : sans connexion, la porte d'entrée, jamais l'écran React" do
    decor_projets
    sign_out
    (lignes_outils + lignes_pages_de_projet).each do |cle, v1, _|
      get v1
      assert_redirected_to new_session_path, cle
    end
  end

  test "Outils : « Modifier mes heures » n'est pas celui d'un autre, et le retour est l'événement que la garde a résolu" do
    decor_projets
    decor_evenements
    autre = users(:two)
    @projet.project_memberships.find_or_create_by!(user: autre)
    a_lui = Recording.compose!(bucket: @projet, creator: autre, title: "Exemple, 1 h",
                               recordable: Timesheet.new(user: autre, worked_on: Date.current, hours: 1))
    get edit_timesheet_path(a_lui)
    assert_response :not_found, "la ligne d'une autre personne n'est pas modifiable ici"
    assert_nil response.headers["Location"]

    get edit_timesheet_path(@pointage, retour: @evenement.id)
    assert_redirected_to "/app/timesheets/#{@pointage.id}/edit?retour=#{@evenement.id}"
    # Un retour illisible, ou d'un autre projet que je ne vois pas, ne voyage pas : jamais la valeur de la requête.
    get edit_timesheet_path(@pointage, retour: "n'importe-quoi")
    assert_redirected_to "/app/timesheets/#{@pointage.id}/edit"
    get edit_timesheet_path(@pointage, retour: 0)
    assert_redirected_to "/app/timesheets/#{@pointage.id}/edit"
  end

  test "Outils : une session Academy, un gabarit, un outil éteint ou un second outil Tâches gardent leur page v1" do
    decor_projets
    session = Project.create!(hub: @hub, name: "Session de taille", kind: "academy", creator: @user)
    session.project_memberships.create!(user: @user)
    todoset_a = session.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    liste_a = Recording.compose!(bucket: session, creator: @user, parent: todoset_a, recordable: Todolist.new, title: "Programme")
    tache_a = Recording.compose!(bucket: session, creator: @user, parent: liste_a, recordable: Todo.new, title: "Réserver la salle")
    cartes_a = session.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording
    colonne_a = cartes_a.children.where(recordable_type: "CardColumn").order(:position).first
    boite_a = session.install_tool!(kind: "inbox", name: "Transferts", creator: @user).root_recording
    retros_a = session.install_tool!(kind: "retrospective", name: "Rétro", creator: @user).root_recording
    modele = Project.create!(hub: @hub, name: "Modèle verger", kind: "circle", creator: @user, is_template: true)
    modele.project_memberships.create!(user: @user)
    [ todolist_path(liste_a), todo_path(tache_a), card_table_path(cartes_a), new_card_table_card_column_path(cartes_a),
      new_card_column_card_path(colonne_a), inbox_path(boite_a), retrospective_board_path(retros_a),
      hill_chart_composer_path(todoset_a), project_reporting_path(session), edit_project_path(modele) ].each do |chemin|
      get chemin
      assert_response :success, chemin
    end

    # Les pages React de tâches lisent LE premier outil Tâches du projet : un second reste en v1.
    second = @projet.install_tool!(kind: "todoset", name: "À faire aussi", creator: @user).root_recording
    liste_2 = Recording.compose!(bucket: @projet, creator: @user, parent: second, recordable: Todolist.new, title: "Autre liste")
    tache_2 = Recording.compose!(bucket: @projet, creator: @user, parent: liste_2, recordable: Todo.new, title: "Autre tâche")
    [ todolist_path(liste_2), todo_path(tache_2), hill_chart_composer_path(second) ].each do |chemin|
      get chemin
      assert_response :success, chemin
    end

    # Un outil éteint par le projet n'a pas d'onglet React : sa page v1 reste servie.
    %w[card_table inbox retrospective].each do |genre|
      @projet.tools.find_by!(kind: genre).update!(enabled: false)
    end
    # Le premier outil Tâches, nommé par sa racine : `find_by!(kind:)` sans ordre peut désigner le second.
    @projet.tools.find_by!(root_recording_id: @todoset.id).update!(enabled: false)
    [ todolist_path(@liste), todo_path(@tache), card_table_path(@cartes), new_card_table_card_column_path(@cartes),
      new_card_column_card_path(@colonne), inbox_path(@boite), retrospective_board_path(@retros),
      hill_chart_composer_path(@todoset) ].each do |chemin|
      get chemin
      assert_response :success, chemin
    end
  end

  test "Outils : « Réglages du projet » ne mène à l'écran React que pour une description que l'éditeur sait garder" do
    decor_projets
    get edit_project_path(@projet)
    assert_redirected_to "/app/projets/#{@projet.id}/reglages"

    # Une vidéo ou un cadre intégré traversent l'éditeur (blocs gardés intacts) : l'écran React.
    @projet.update!(description: "<div>Voir <iframe src=\"https://exemple.test/video\"></iframe></div>")
    get edit_project_path(@projet)
    assert_redirected_to "/app/projets/#{@projet.id}/reglages"

    # Une image que l'éditeur dépouillerait (adresse relative) : la page v1 reste servie.
    @projet.update!(description: "<div>Voir <img src=\"pomme.png\"></div>")
    get edit_project_path(@projet)
    assert_response :success
    get edit_project_path(@projet, ancienne: 1)
    assert_response :success
  end

  test "Outils : un refus de la page des réglages d'un projet (pas admin) reste le refus, jamais l'écran React" do
    decor_projets
    simple = users(:two)
    Membership.find_by!(user: simple, hub: @hub).update!(role: "member")
    @projet.project_memberships.find_or_create_by!(user: simple).update!(role: "member")
    sign_out
    sign_in_as simple
    post switch_hub_path(@hub)
    get edit_project_path(@projet)
    assert_redirected_to project_path(@projet)
  end

  test "Outils : un pointage écrit par la v1 (POST) reste servi, et son retour au reporting mène à l'écran React" do
    decor_projets
    @projet.update!(time_tracking_enabled: true)
    assert_difference -> { Timesheet.count }, 1 do
      post project_timesheets_path(@projet), params: { timesheet: { worked_on: Date.current.to_s, hours: "1.5", description: "Bêchage", billable: "1" } }
    end
    assert_redirected_to project_reporting_path(@projet)
    follow_redirect!
    assert_redirected_to "/app/projets/#{@projet.id}/reporting"
  end

  test "Projets : un fichier que l'écran React ne lit pas (corbeille, dossier à la corbeille, pièce d'un document) garde sa page v1" do
    decor_projets
    sous = Recording.compose!(bucket: @projet, creator: @user, parent: @coffre, recordable: Vault.new, title: "Archives")
    dans_dossier = fichier_dans(@projet, sous)
    jete = fichier_dans(@projet, @coffre)
    piece = fichier_dans(@projet, @document)

    # Un fichier d'un sous-dossier se lit en React.
    get upload_path(dans_dossier)
    assert_redirected_to "/app/projets/#{@projet.id}/documents/fichier/#{dans_dossier.id}"
    # Une pièce attachée dans un document n'est sous aucun coffre : l'écran React répondrait 404.
    get upload_path(piece)
    assert_response :success
    # Corbeille : lue en v1 (bandeau, restauration), pas par l'écran React.
    jete.update!(status: "trashed", trashed_at: Time.current)
    get upload_path(jete)
    assert_response :success
    sous.update!(status: "trashed", trashed_at: Time.current)
    get upload_path(dans_dossier)
    assert_response :success, "dans un dossier à la corbeille : hors de l'écran React"
    # Un fichier archivé se lit en React (badge « Archivé »).
    archive = fichier_dans(@projet, @coffre)
    archive.archive!
    get upload_path(archive)
    assert_redirected_to "/app/projets/#{@projet.id}/documents/fichier/#{archive.id}"
  end

  test "Projets : ?ancienne=1 garde la page v1 d'un fichier, que l'écran React y renvoie (notes à pièce jointe, plus de 100 Mo)" do
    decor_projets
    get upload_path(@fichier)
    assert_redirected_to "/app/projets/#{@projet.id}/documents/fichier/#{@fichier.id}"
    get upload_path(@fichier, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=upload-replace-form]", 1
    assert_select "[data-testid=upload-edit-form]", 1

    # La garde passe avant : un fichier d'un autre hub ou inconnu reste un 404 avec le paramètre aussi.
    get upload_path(id: 0, ancienne: 1)
    assert_response :not_found
    ailleurs = Project.create!(hub: @other_hub, name: "Ailleurs", kind: "circle", creator: @user)
    coffre = ailleurs.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    get upload_path(fichier_dans(ailleurs, coffre), ancienne: 1)
    assert_response :not_found

    # La porte de l'app (`/ouvrir`) y mène aussi, sans boucle, et sans le paramètre elle ouvre l'écran React.
    get "/ouvrir/recording/#{@fichier.id}", params: { ancienne: 1 }
    assert_redirected_to upload_path(@fichier, ancienne: 1)
    get "/ouvrir/recording/#{@fichier.id}"
    assert_redirected_to "/app/projets/#{@projet.id}/documents/fichier/#{@fichier.id}"
  end

  test "Projets : le fichier d'un projet modèle garde sa page v1 (l'écran React répondrait 404), sans boucle par /ouvrir" do
    decor_projets
    modele = Project.create!(hub: @hub, name: "Modèle verger", kind: "circle", creator: @user, is_template: true)
    modele.project_memberships.create!(user: @user)
    coffre = modele.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    fichier = fichier_dans(modele, coffre)
    assert_nil LienV2.app_path(fichier)

    get upload_path(fichier)
    assert_response :success

    get "/ouvrir/recording/#{fichier.id}"
    assert_redirected_to upload_path(fichier)
    get "/ouvrir/recording/#{fichier.id}", params: { ancienne: 1 }
    assert_redirected_to upload_path(fichier, ancienne: 1)
  end

  test "Projets : /ouvrir/recording?ancienne=1 depuis un autre hub choisit le hub du projet et mène à la page v1 ; 404 pour un non-membre" do
    decor_projets
    assert @user.memberships.exists?(hub: @other_hub), "le décor suppose un utilisateur membre des deux hubs"
    post switch_hub_path(@other_hub)
    get "/ouvrir/recording/#{@fichier.id}", params: { ancienne: 1 }
    assert_redirected_to upload_path(@fichier, ancienne: 1)
    follow_redirect! # le hub du projet est posé dans la session : la page v1 est servie, pas un 404
    assert_response :success
    assert_select "[data-testid=upload-edit-form]", 1

    # Non-membre : le projet est sur invitation, et la personne n'est que « Ses projets » dans le hub.
    @projet.update!(access: "invite_only")
    membre = users(:two)
    Membership.find_by!(user: membre, hub: @hub).update!(role: "member", projects_access: "own")
    sign_out
    sign_in_as membre
    post switch_hub_path(@hub)
    get "/ouvrir/recording/#{@fichier.id}", params: { ancienne: 1 }
    assert_response :not_found
  end

  test "Projets : enregistrer le formulaire v1 d'un fichier ramène à l'écran React, avec son message" do
    decor_projets
    html_avant = SpaController.html_path
    SpaController.html_path = file_fixture("spa.html")
    patch upload_path(@fichier), params: { upload: { title: "Plan 2027", caption: "v2", notes: "<p>Nouvelles notes</p>" } }
    assert_redirected_to upload_path(@fichier)
    message = flash[:notice]
    assert_equal I18n.t("flash.uploads.updated"), message
    assert_equal "Plan 2027", @fichier.reload.title
    follow_redirect!
    assert_redirected_to "/app/projets/#{@projet.id}/documents/fichier/#{@fichier.id}"
    follow_redirect!
    assert_response :success
    assert_equal message, Nokogiri::HTML(response.body).at_css('meta[name="flash-notice"]')["content"]
  ensure
    SpaController.html_path = html_avant
  end

  test "chaque page v1 de la liste redirige vers son écran React, en gardant ses paramètres" do
    lignes.each do |cle, v1, react|
      get v1
      assert_redirected_to react, "#{cle} (#{v1})"
    end
  end

  test "Academy : « Nouveau code » et « Noter une idée » de la v1 ouvrent leur formulaire React" do
    get academio_promo_codes_path(nouveau: 1)
    assert_redirected_to "/app/academy/reglages/codes-promo/nouveau"
    get academio_ideas_path(nouveau: 1, q: "serre")
    assert_redirected_to "/app/academy/idees/nouvelle"
  end

  test "Academy : le code promo ou l'idée d'un autre hub reste un 404, jamais une redirection" do
    code = @other_hub.promo_codes.create!(code: "AILLEURS", discount_kind: "percent", percent_off: 10)
    idee = @other_hub.idea_notes.create!(title: "Ailleurs")
    [ edit_academio_promo_code_path(code), edit_academio_idea_path(idee) ].each do |chemin|
      get chemin
      assert_response :not_found, chemin
    end
  end

  test "Événements : « Ajouter » depuis le calendrier d'un projet et « Modifier » redirigent vers le composer React, avec l'adresse exacte" do
    decor_evenements
    lignes_evenements.each do |cle, v1, react|
      get v1
      assert_redirected_to react, "#{cle} (#{v1})"
    end
  end

  test "Événements : sans date, la redirection n'en invente pas ; une date mal formée n'est pas emportée" do
    decor_evenements
    get new_schedule_schedule_entry_path(@calendrier)
    assert_redirected_to "/app/events/new?hub=#{@hub.id}&retour=#{retour_calendrier(@projet_ev)}&target_project_id=#{@projet_ev.id}"
    get new_schedule_schedule_entry_path(@calendrier, date: "demain")
    assert_redirected_to "/app/events/new?hub=#{@hub.id}&retour=#{retour_calendrier(@projet_ev)}&target_project_id=#{@projet_ev.id}"
  end

  test "Événements : le retour d'« Annuler » est posé par la garde, un `retour` de la requête tombe" do
    decor_evenements
    get new_schedule_schedule_entry_path(@calendrier, retour: "https://exemple.org/hameconnage")
    assert_redirected_to "/app/events/new?hub=#{@hub.id}&retour=#{retour_calendrier(@projet_ev)}&target_project_id=#{@projet_ev.id}"
  end

  test "Événements : le calendrier cible est celui de l'adresse, jamais celui de la requête" do
    decor_evenements
    autre = Project.create!(hub: @hub, name: "Potager", kind: "circle", creator: @user)
    autre.project_memberships.create!(user: @user)
    get new_schedule_schedule_entry_path(@calendrier, target_project_id: autre.id)
    assert_redirected_to "/app/events/new?hub=#{@hub.id}&retour=#{retour_calendrier(@projet_ev)}&target_project_id=#{@projet_ev.id}"
  end

  test "Événements : une séance d'une activité Academy redirige aussi (l'écran React porte sa logistique)" do
    decor_evenements
    activite = Project.create!(hub: @hub, name: "Stage de taille", kind: "academy", creator: @user)
    activite.project_memberships.create!(user: @user)
    calendrier = activite.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    seance = Recording.compose!(bucket: activite, creator: @user, parent: calendrier,
                                recordable: ScheduleEntry.new(starts_at: Time.zone.local(2027, 3, 15, 9)), title: "Jour 1")
    get new_schedule_schedule_entry_path(calendrier)
    assert_redirected_to "/app/events/new?hub=#{@hub.id}&retour=#{retour_calendrier(activite)}&target_project_id=#{activite.id}"
    get edit_schedule_entry_path(seance)
    assert_redirected_to "/app/events/#{seance.id}/edit"
  end

  test "Événements : le calendrier ou l'événement d'un autre hub, ou inconnu, reste un 404 sans Location, jamais une redirection" do
    decor_evenements
    ailleurs = Project.create!(hub: @other_hub, name: "Ailleurs", kind: "circle", creator: @user)
    calendrier = ailleurs.install_tool!(kind: "schedule", name: "Calendari", creator: @user).root_recording
    evenement = Recording.compose!(bucket: ailleurs, creator: @user, parent: calendrier,
                                   recordable: ScheduleEntry.new(starts_at: Time.zone.local(2027, 3, 15, 9)), title: "Ailleurs")
    [ new_schedule_schedule_entry_path(calendrier), edit_schedule_entry_path(evenement),
      new_schedule_schedule_entry_path(schedule_id: 0), edit_schedule_entry_path(id: 0) ].each do |chemin|
      get chemin
      assert_response :not_found, chemin
      assert_nil response.headers["Location"], "#{chemin} : un 404 ne dit pas que l'élément existe"
    end
  end

  test "Événements : la modale Turbo du calendrier v1, `?ancienne=1` et un événement à la corbeille gardent leur page v1" do
    decor_evenements
    get new_schedule_schedule_entry_path(@calendrier), headers: { "Turbo-Frame" => "schedule_modal" }
    assert_response :success
    assert_select "[data-testid=schedule-composer-modal]", 1
    get edit_schedule_entry_path(@evenement), headers: { "Turbo-Frame" => "schedule_modal" }
    assert_response :success
    assert_select "[data-testid=schedule-composer-modal]", 1

    get new_schedule_schedule_entry_path(@calendrier, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=schedule-entry-new-form]", 1
    get edit_schedule_entry_path(@evenement, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=schedule-entry-edit-form]", 1

    # La garde passe avant le paramètre : un id inconnu reste un 404 avec lui aussi.
    get edit_schedule_entry_path(id: 0, ancienne: 1)
    assert_response :not_found

    # Ce que l'API de l'écran React ne lit pas (corbeille) ne redirige pas vers un écran qui répondrait 404.
    @evenement.update!(status: "trashed", trashed_at: Time.current)
    get edit_schedule_entry_path(@evenement)
    assert_not response.redirect?, "un événement à la corbeille ne mène pas à l'écran React"
  end

  test "Événements : en prise d'identité, le composer reste la page v1" do
    decor_evenements
    @user.update!(superadmin: true)
    cible = users(:two)
    @projet_ev.project_memberships.find_or_create_by!(user: cible)
    post network_impersonations_path, params: { user_id: cible.id, hub_id: @hub.id }
    get edit_schedule_entry_path(@evenement)
    assert_response :success
    assert_select "[data-testid=schedule-entry-edit-form]", 1
    get new_schedule_schedule_entry_path(@calendrier)
    assert_response :success
    assert_select "[data-testid=schedule-entry-new-form]", 1
  end

  test "Événements : sans connexion, la porte d'entrée, jamais l'écran React" do
    decor_evenements
    sign_out
    lignes_evenements.each do |cle, v1, _|
      get v1
      assert_redirected_to new_session_path, cle
    end
  end

  test "Événements : les écritures du composer restent servies par la v1 (create, update, destroy)" do
    decor_evenements
    assert_difference -> { ScheduleEntry.count }, 1 do
      post schedule_schedule_entries_path(@calendrier), params: { schedule_entry: { title: "Greffe", starts_at: "2027-03-20T10:00" } }
    end
    assert_response :redirect
    patch schedule_entry_path(@evenement), params: { schedule_entry: { title: "Atelier taille 2", starts_at: "2027-03-15T09:00" } }
    assert_equal "Atelier taille 2", @evenement.reload.title
  end

  # ── « Réglages fin » : sous-pages d'événement, réglages du hub, Réseau, Contacts, Playbook ───────────────────
  # Ce bloc est volontairement séparé des autres : la PR des écrans transverses (#319) touche la même table.

  def decor_reglages_fin
    decor_evenements
    @user.update!(superadmin: true) # la page d'édition d'un savoir global est réservée au réseau
    @formulaire = @evenement.recordable.create_registration_form!(enabled: true)
    @reunion_finie = Recording.compose!(bucket: @projet_ev, creator: @user, parent: @calendrier, title: "Comité d'automne",
                                        recordable: ScheduleEntry.new(starts_at: 3.days.ago.change(hour: 9), all_day: false,
                                                                      meeting_type: @type_reunion))
    @reunion_finie.recordable.update_columns(meeting_started_at: 3.days.ago.change(hour: 9), meeting_ended_at: 3.days.ago.change(hour: 11))
    @carnet = @hub.carnets.new(created_by: @user)
    @carnet.apply({ title: "La greffe pas à pas", description: "Tout sur la greffe en fente." },
                  pdf: fixture_file_upload("document.pdf", "application/pdf"),
                  author_ids: [ members(:two_member).id ], publish: true)
    @savoir = @hub.nova_skills.create!(title: "Tarifs", body: "<p>Un scion : 12 €.</p>")
    @savoir_global = NovaSkill.create!(hub: nil, title: "Savoir du réseau", body: "<p>Pour tous.</p>")
    @hub.ensure_hq!(@user)
    @chapitre = PlaybookChapter.compose!(hub: @hub, creator: @user, title: "Notre gouvernance")
    @page_playbook = PlaybookPage.compose!(@chapitre, creator: @user, title: "Prise de décision",
                                                       body: "<p>Par consentement.</p>", status: "published")
  end

  def lignes_reglages_fin
    ev = @evenement.id
    [
      [ "schedule_entries/registration_forms#edit", edit_schedule_entry_registration_form_path(@evenement),
        "/app/events/#{ev}/registration-form?hub=#{@hub.id}" ],
      [ "schedule_entries/registrations#index", schedule_entry_registrations_path(@evenement),
        "/app/events/#{ev}/registrations?hub=#{@hub.id}" ],
      [ "schedule_entries/next_editions#new", new_schedule_entry_next_edition_path(@reunion_finie),
        "/app/events/new?hub=#{@hub.id}&next_from=#{@reunion_finie.id}&target_project_id=#{@projet_ev.id}" ],
      [ "schedule_entries/pages#new", new_schedule_entry_page_path(@evenement), "/app/meetings/#{ev}" ],
      [ "hub_settings/dashboard#index", hub_settings_root_path, "/app/hub/settings" ],
      [ "hub_settings/trash#index", hub_settings_trash_path, "/app/hub/reglages/trash" ],
      [ "hub_settings/templates#index", hub_settings_templates_path(q: "Atelier"), "/app/hub/reglages/modeles" ],
      [ "hub_settings/templates#archived", archived_hub_settings_templates_path, "/app/hub/reglages/modeles" ],
      [ "hub_settings/reassignments#new", hub_settings_new_reassignment_path(person_id: users(:two).id, project_id: @projet_ev.id),
        "/app/hub/settings/reassign?person_id=#{users(:two).id}&project_id=#{@projet_ev.id}" ],
      [ "hub_settings/carnets#new", new_hub_settings_carnet_path, "/app/hub/reglages/notebooks" ],
      [ "hub_settings/carnets#show", hub_settings_carnet_path(@carnet), "/app/hub/reglages/notebooks" ],
      [ "hub_settings/carnets#edit", edit_hub_settings_carnet_path(@carnet), "/app/hub/reglages/notebooks" ],
      [ "hub_settings/nova_skills#new", new_hub_settings_nova_skill_path, "/app/hub/settings/nova" ],
      [ "hub_settings/nova_skills#edit", edit_hub_settings_nova_skill_path(@savoir), "/app/hub/settings/nova" ],
      [ "network/nova_skills#edit", edit_network_nova_skill_path(@savoir_global), "/app/network/nova" ],
      [ "contacto/contacts#edit", edit_contacto_contact_path(@contact), "/app/contacts/#{@contact.id}/modifier" ],
      [ "playbook_chapters#edit", edit_playbook_chapter_path(@chapitre), "/app/playbook/chapitres/#{@chapitre.id}/modifier" ],
      [ "playbook_pages#edit", edit_playbook_page_path(@page_playbook), "/app/playbook/pages/#{@page_playbook.id}/modifier" ]
    ]
  end

  # Un texte riche que l'éditeur de l'app ne sait pas garder : le formulaire v1 reste servi, sans quoi l'écran React
  # renverrait ici et ce serait une boucle.
  VIDEO_REGLAGES_FIN = %(<p>Avant</p><img src="pomme.png">).freeze

  test "Réglages fin : chaque page v1 redirige vers son écran React, avec l'adresse exacte" do
    decor_reglages_fin
    lignes_reglages_fin.each do |cle, v1, react|
      get v1
      assert_redirected_to react, "#{cle} (#{v1})"
    end
  end

  # ── Les écrans transverses du hub : Tout, Rapports, Mon activité, Boosts, Signets, Mes heures ──────────────

  def decor_transverse
    return if @projet_transverse

    @projet_transverse = Project.create!(hub: @hub, name: "Verger de Yvoir", kind: "circle", creator: @user)
    @collegue = users(:two) # membre de Wallonie
    # Un compte qui n'est membre QUE de l'autre hub, et un projet de l'autre hub : de vrais enregistrements d'ailleurs.
    @etranger = User.create!(email_address: "ailleurs-transverse@exemple.org", first_name: "Ève", last_name: "Ailleurs", password: "secret-secret-1")
    @other_hub.memberships.create!(user: @etranger, role: "member")
    @projet_etranger = Project.create!(hub: @other_hub, name: "Bosc Català", kind: "circle", creator: users(:two))
  end

  # [clé de la table, route v1, chemin React attendu]
  def lignes_transverses
    decor_transverse
    [
      [ "everything#index", everything_path, "/app/everything" ],
      [ "everything#messages", everything_messages_path(person_id: @collegue.id), "/app/everything/messages?person=#{@collegue.id}" ],
      [ "everything#tasks", everything_tasks_path(person_id: @collegue.id), "/app/everything/tasks?person=#{@collegue.id}" ],
      [ "everything#files", everything_files_path(person_id: @collegue.id), "/app/everything/files?person=#{@collegue.id}" ],
      [ "everything#comments", everything_comments_path(person_id: @collegue.id), "/app/everything/comments?person=#{@collegue.id}" ],
      [ "reports#index", reports_path, "/app/rapports" ],
      [ "reports#upcoming", upcoming_report_path, "/app/rapports/a-venir" ],
      [ "reports#overdue", overdue_report_path, "/app/rapports/retards" ],
      [ "reports#unassigned", unassigned_report_path, "/app/rapports/non-assignes" ],
      [ "reports#throughput", throughput_report_path(days: 90, kind: "card"), "/app/rapports/debit?days=90&kind=card" ],
      [ "reports#timesheets", timesheets_report_path(from: "2026-01-01", to: "2026-03-31", person_id: @collegue.id, project_id: @projet_transverse.id),
        "/app/rapports/timesheets?from=2026-01-01&person_id=#{@collegue.id}&project_id=#{@projet_transverse.id}&to=2026-03-31" ],
      [ "my_activity#index", my_activity_path(q: "Plantation"), "/app/my/activity?q=Plantation" ],
      [ "boosts#index", boosts_path, "/app/" ],
      [ "my_bookmarks#index", my_bookmarks_path, "/app/bookmarks" ],
      [ "my_timesheets#index", my_timesheets_path(from: "2026-01-01", to: "2026-03-31"), "/app/my/timesheets?from=2026-01-01&to=2026-03-31" ],
      # La recherche : un compte de deux hubs emporte le hub de la session (la v1 cherchait dans CE hub).
      [ "search#index", search_path(q: "pommiers"), "/app/recherche?hub=#{@hub.id}&q=pommiers" ]
    ]
  end

  test "chaque écran transverse du hub de la v1 redirige vers son écran React, avec ses filtres" do
    lignes_transverses.each do |cle, v1, react|
      get v1
      assert_redirected_to react, "#{cle} (#{v1})"
    end
  end

  # Mes tâches et « Ce que j'ai confié » : leur écran React (`/app/taches`) est à parité depuis la PR « Mes tâches ».
  def lignes_taches
    [
      [ "my_tasks#index", my_tasks_path, "/app/taches?groupe=projet&vue=toutes" ],
      [ "my_tasks#assigned", my_assigned_tasks_path, "/app/taches?vue=confiees" ]
    ]
  end

  test "Mes tâches et « Ce que j'ai confié » de la v1 redirigent vers l'écran React, avec le filtre et le dépli des terminées" do
    lignes_taches.each do |cle, v1, react|
      get v1
      assert_redirected_to react, "#{cle} (#{v1})"
    end
    get my_tasks_path(completed: "1", q: "  greffons  ")
    assert_redirected_to "/app/taches?q=greffons&vue=terminees"
    get my_assigned_tasks_path(completed: "1", q: "greffons")
    assert_redirected_to "/app/taches?fait=1&q=greffons&vue=confiees"
  end

  test "Réglages fin : « Créer la page » mène à la réunion ou à l'événement selon son mode, jamais selon la requête" do
    decor_reglages_fin
    get new_schedule_entry_page_path(@evenement, reunion: "false")
    assert_redirected_to "/app/meetings/#{@evenement.id}"
    @evenement.recordable.update_columns(meeting_mode: false)
    get new_schedule_entry_page_path(@evenement, reunion: "true")
    assert_redirected_to "/app/events/#{@evenement.id}"
  end

  test "Réglages fin : le hub, le calendrier cible et la personne sont ceux de la garde, jamais ceux de la requête" do
    decor_reglages_fin
    autre = Project.create!(hub: @hub, name: "Potager", kind: "circle", creator: @user)
    autre.project_memberships.create!(user: @user)
    ailleurs = Project.create!(hub: @other_hub, name: "Ailleurs", kind: "circle", creator: @user)
    etranger = User.create!(email_address: "ailleurs-reassign@exemple.org", first_name: "Ève", last_name: "Ailleurs", password: "secret-secret-1")
    @other_hub.memberships.create!(user: etranger, role: "member")

    get edit_schedule_entry_registration_form_path(@evenement, hub: @other_hub.id)
    assert_redirected_to "/app/events/#{@evenement.id}/registration-form?hub=#{@hub.id}"
    get schedule_entry_registrations_path(@evenement, hub: "x")
    assert_redirected_to "/app/events/#{@evenement.id}/registrations?hub=#{@hub.id}"
    get new_schedule_entry_next_edition_path(@reunion_finie, target_project_id: autre.id, next_from: 0, hub: @other_hub.id)
    assert_redirected_to "/app/events/new?hub=#{@hub.id}&next_from=#{@reunion_finie.id}&target_project_id=#{@projet_ev.id}"

    get hub_settings_new_reassignment_path(person_id: etranger.id, project_id: ailleurs.id)
    assert_redirected_to "/app/hub/settings/reassign"
    get hub_settings_templates_path(hub: @other_hub.id)
    assert_redirected_to "/app/hub/reglages/modeles"
  end

  test "Réglages fin : un enregistrement d'un autre hub reste un 404 sans Location, jamais une redirection" do
    decor_reglages_fin
    ailleurs = Project.create!(hub: @other_hub, name: "Ailleurs", kind: "circle", creator: @user)
    calendrier = ailleurs.install_tool!(kind: "schedule", name: "Calendari", creator: @user).root_recording
    evenement = Recording.compose!(bucket: ailleurs, creator: @user, parent: calendrier, title: "Ailleurs",
                                   recordable: ScheduleEntry.new(starts_at: 3.days.ago.change(hour: 9), all_day: false, meeting_type: @other_hub.meeting_types.create!(name: "Comitat")))
    evenement.recordable.update_columns(meeting_started_at: 3.days.ago, meeting_ended_at: 3.days.ago + 1.hour)
    carnet = @other_hub.carnets.new(created_by: @user)
    carnet.apply({ title: "Empelt", description: "Text." }, pdf: fixture_file_upload("document.pdf", "application/pdf"), author_ids: [], publish: false)
    savoir = @other_hub.nova_skills.create!(title: "Preus", body: "<p>x</p>")
    contact = @other_hub.contacts.create!(kind: "person", first_name: "Lia", last_name: "Ailleurs")
    @other_hub.ensure_hq!(@user)
    chapitre = PlaybookChapter.compose!(hub: @other_hub, creator: @user, title: "Governança")
    page = PlaybookPage.compose!(chapitre, creator: @user, title: "Decisió", body: "<p>x</p>", status: "published")

    [ edit_schedule_entry_registration_form_path(evenement), schedule_entry_registrations_path(evenement),
      new_schedule_entry_next_edition_path(evenement), new_schedule_entry_page_path(evenement),
      hub_settings_carnet_path(carnet), edit_hub_settings_carnet_path(carnet),
      edit_hub_settings_nova_skill_path(savoir), edit_network_nova_skill_path(savoir),
      edit_contacto_contact_path(contact), edit_playbook_chapter_path(chapitre), edit_playbook_page_path(page) ].each do |chemin|
      get chemin
      assert_response :not_found, chemin
      assert_nil response.headers["Location"], "#{chemin} : un 404 ne dit pas que l'élément existe"
    end
  end

  test "Réglages fin : un simple membre du hub garde son refus devant chaque page des réglages et du Playbook" do
    decor_reglages_fin
    sign_out
    sign_in_as users(:two) # membre de Wallonie, sans le droit d'administrer
    post switch_hub_path(@hub)
    lignes_reglages_fin.select { |cle, _, _| cle.start_with?("hub_settings/") }.each do |cle, v1, _|
      get v1
      assert_redirected_to root_path, "#{cle} : un simple membre ne passe pas"
    end
    # Le Playbook : un chapitre passe par la garde `require_playbook_manager` (retour au sommaire avec son message) ;
    # une page par `set_page_editable` (403, comme la v1), jamais par l'écran React.
    get edit_playbook_chapter_path(@chapitre)
    assert_redirected_to playbook_path
    assert flash[:alert].present?, "la garde dit pourquoi"
    get edit_playbook_page_path(@page_playbook)
    assert_response :forbidden
  end

  test "Réglages fin : un membre qui ne fait que LIRE le projet de l'événement : 404 sur le formulaire et le pointage, pas d'écran React pour « Créer la page » ni la prochaine édition" do
    decor_reglages_fin
    @projet_ev.update!(access: "invite_only")
    lecteur = users(:two)
    assert_not @projet_ev.writable_by?(lecteur)
    sign_out
    sign_in_as lecteur
    post switch_hub_path(@hub)
    [ edit_schedule_entry_registration_form_path(@evenement), schedule_entry_registrations_path(@evenement) ].each do |chemin|
      get chemin
      assert_response :not_found, chemin
      assert_nil response.headers["Location"], chemin
    end
    [ new_schedule_entry_next_edition_path(@reunion_finie), new_schedule_entry_page_path(@evenement) ].each do |chemin|
      get chemin
      assert_response :success, chemin
      assert_not response.location.to_s.include?("/app/"), "#{chemin} : un lecteur n'est pas envoyé vers l'écran React"
    end
  end

  test "Réglages fin : sans connexion, la porte d'entrée, jamais l'écran React" do
    decor_reglages_fin
    sign_out
    lignes_reglages_fin.each do |cle, v1, _|
      get v1
      assert_redirected_to new_session_path, cle
    end
  end

  test "Réglages fin : `?ancienne=1` garde la page v1 des sondes de lentille et du banc Lexxy" do
    decor_reglages_fin
    [ hub_settings_root_path(ancienne: 1), new_hub_settings_nova_skill_path(ancienne: 1),
      edit_hub_settings_nova_skill_path(@savoir, ancienne: 1), edit_network_nova_skill_path(@savoir_global, ancienne: 1),
      edit_contacto_contact_path(@contact, ancienne: 1), edit_playbook_chapter_path(@chapitre, ancienne: 1),
      edit_playbook_page_path(@page_playbook, ancienne: 1), new_schedule_entry_page_path(@evenement, ancienne: 1) ].each do |chemin|
      get chemin
      assert_response :success, chemin
    end
    # La garde passe avant le paramètre : un id d'un autre hub reste un 404 avec lui aussi.
    savoir = @other_hub.nova_skills.create!(title: "Preus", body: "<p>x</p>")
    get edit_hub_settings_nova_skill_path(savoir, ancienne: 1)
    assert_response :not_found
  end

  test "Réglages fin : un texte que l'éditeur de l'app ne sait pas garder laisse le formulaire v1 servi, sinon l'écran React" do
    decor_reglages_fin
    cas = {
      "la note d'un contact" => [ @contact, "notes", edit_contacto_contact_path(@contact), "/app/contacts/#{@contact.id}/modifier" ],
      "le descriptif d'un chapitre" => [ @chapitre.recordable, "description", edit_playbook_chapter_path(@chapitre), "/app/playbook/chapitres/#{@chapitre.id}/modifier" ],
      "le corps d'une page" => [ @page_playbook.recordable, "body", edit_playbook_page_path(@page_playbook), "/app/playbook/pages/#{@page_playbook.id}/modifier" ],
      "le descriptif d'un carnet" => [ @carnet, "description", edit_hub_settings_carnet_path(@carnet), "/app/hub/reglages/notebooks" ]
    }
    cas.each do |quoi, (record, nom, v1, react)|
      get v1
      assert_redirected_to react, "#{quoi} : un texte simple mène à l'écran React"
      record.update!(nom => VIDEO_REGLAGES_FIN)
      get v1
      assert_response :success, "#{quoi} : l'image d'adresse relative n'est pas gardée par l'éditeur de l'app, la page v1 reste servie"
      record.reload.update!(nom => "<p>Revenu au texte</p>")
      get v1
      assert_redirected_to react, "#{quoi} : revenu au texte, l'écran React"
    end
  end

  test "Réglages fin : la modale Turbo, la prise d'identité, la corbeille et le CSV gardent leur page v1" do
    decor_reglages_fin
    get edit_schedule_entry_registration_form_path(@evenement), headers: { "Turbo-Frame" => "modal" }
    assert_not response.redirect?, "dans un cadre Turbo, une redirection chargerait l'app dans le cadre"
    get schedule_entry_registrations_path(@evenement, format: :csv)
    assert_response :success
    assert_equal "text/csv", response.media_type, "le CSV est un fichier : jamais redirigé"

    cible = users(:two)
    @projet_ev.project_memberships.find_or_create_by!(user: cible)
    post network_impersonations_path, params: { user_id: cible.id, hub_id: @hub.id }
    get schedule_entry_registrations_path(@evenement)
    assert_not response.redirect?, "en prise d'identité, l'écran React ne s'ouvre pas au nom de quelqu'un d'autre"
    get new_schedule_entry_page_path(@evenement)
    assert_not response.redirect?
  end

  test "Réglages fin : un événement à la corbeille ne mène pas à un écran React qui répondrait 404" do
    decor_reglages_fin
    @evenement.update!(status: "trashed", trashed_at: Time.current)
    [ edit_schedule_entry_registration_form_path(@evenement), schedule_entry_registrations_path(@evenement),
      new_schedule_entry_page_path(@evenement) ].each do |chemin|
      get chemin
      assert_not response.redirect? && response.location.to_s.include?("/app/"), "#{chemin} → #{response.location}"
    end
  end

  test "Réglages fin : « Planifier la prochaine » ne part que d'une édition terminée ; sinon le message v1 reste" do
    decor_reglages_fin
    get new_schedule_entry_next_edition_path(@evenement) # sans type ni fin de réunion
    assert_redirected_to schedule_entry_path(@evenement)
    assert flash[:alert].present?
  end

  test "Réglages fin : les écritures de ces pages restent servies par la v1" do
    decor_reglages_fin
    patch schedule_entry_registration_form_path(@evenement, enabled: false)
    assert_not @formulaire.reload.enabled?
    projet = Project.create!(hub: @hub, name: "Vieux projet", kind: "circle", creator: @user)
    projet.trash!
    patch hub_settings_restore_trashed_project_path(projet)
    assert_equal "active", projet.reload.status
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

  test "Rapports : le débit n'emporte que les périodes et les types que l'écran offre ; les feuilles de temps que des dates lues" do
    get throughput_report_path(days: 45, kind: "tout-voir")
    assert_redirected_to "/app/rapports/debit"
    get throughput_report_path(days: "7", kind: "todo")
    assert_redirected_to "/app/rapports/debit?days=7&kind=todo"
    get throughput_report_path(days: [ "7" ], kind: { x: "card" })
    assert_redirected_to "/app/rapports/debit"

    get timesheets_report_path(from: "n'importe quoi", to: "2026-03-31")
    assert_redirected_to "/app/rapports/timesheets?to=2026-03-31"
    get timesheets_report_path
    assert_redirected_to "/app/rapports/timesheets"
  end

  test "Tout et Rapports : une personne ou un projet d'un autre hub, ou inconnu, ne s'emporte pas" do
    decor_transverse
    get everything_messages_path(person_id: @etranger.id)
    assert_redirected_to "/app/everything/messages"
    get everything_tasks_path(person_id: 0)
    assert_redirected_to "/app/everything/tasks"
    get everything_files_path(person_id: @etranger.id)
    assert_redirected_to "/app/everything/files"
    get everything_comments_path(person_id: @etranger.id)
    assert_redirected_to "/app/everything/comments"
    get everything_files_path(person_id: [ @collegue.id ])
    assert_redirected_to "/app/everything/files"
    get everything_comments_path(person_id: { x: 1 })
    assert_redirected_to "/app/everything/comments"

    get timesheets_report_path(person_id: @etranger.id, project_id: @projet_etranger.id)
    assert_redirected_to "/app/rapports/timesheets"
    get timesheets_report_path(person_id: @collegue.id, project_id: @projet_etranger.id)
    assert_redirected_to "/app/rapports/timesheets?person_id=#{@collegue.id}"
    get timesheets_report_path(person_id: 0, project_id: 0)
    assert_redirected_to "/app/rapports/timesheets"
  end

  test "Recherche : tous les filtres de la v1 s'emportent, dans la langue de l'écran React, bornés et nettoyés" do
    decor_transverse
    base = "/app/recherche?hub=#{@hub.id}"
    get search_path(q: "  pommiers  ", tool: "chats", sort: "most_recent", range: "all_time", person_id: @collegue.id,
                    hide_chats: "1", archived: "1", project_ids: [ @projet_transverse.id, @projet_transverse.id + 1 ])
    assert_redirected_to "/app/recherche?archives=1&hub=#{@hub.id}&outil=chats&periode=all_time&personne=#{@collegue.id}&projets=#{@projet_transverse.id}%2C#{@projet_transverse.id + 1}&q=pommiers&sans_chats=1&tri=most_recent"

    # Les valeurs par défaut ne voyagent pas ; une valeur forgée ou hors liste tombe.
    get search_path(q: "pommiers", tool: "tout-voir", sort: "best_match", range: "last_12_months", hide_chats: "0", archived: "oui",
                    person_id: "1; DROP", project_ids: [ "x", "-3", "0", { a: 1 } ])
    assert_redirected_to "#{base}&q=pommiers"
    get search_path(q: [ "a" ], person_id: [ @collegue.id ], project_ids: { a: 1 }, tool: [ "todos" ])
    assert_redirected_to base

    # Un terme de plus de 200 signes est borné, 20 projets au plus.
    get search_path(q: "p" * 500, project_ids: (1..30).to_a)
    cible = Rack::Utils.parse_nested_query(URI(response.location).query)
    assert_equal 200, cible["q"].size
    assert_equal (1..20).map(&:to_s), cible["projets"].split(",")

    # Le projet courant (Maj+Entrée) est la puce de ce projet et remplace les puces ; sans id valide il tombe.
    get search_path(q: "pommiers", scope: "current", project_id: @projet_transverse.id, project_ids: [ 999 ])
    assert_redirected_to "#{base}&projets=#{@projet_transverse.id}&q=pommiers"
    get search_path(q: "pommiers", scope: "current", project_id: "abc")
    assert_redirected_to "#{base}&q=pommiers"
  end

  test "Recherche : un compte d'un seul hub n'emporte pas de hub ; un auteur d'un autre hub voyage, l'API l'ignore ensuite" do
    decor_transverse
    seul = User.create!(email_address: "seul-recherche@exemple.org", first_name: "Sam", last_name: "Seul", password: "secret-secret-1")
    @hub.memberships.create!(user: seul, role: "member")
    sign_out
    sign_in_as seul
    post switch_hub_path(@hub)
    get search_path(q: "pommiers", person_id: @etranger.id)
    assert_redirected_to "/app/recherche?personne=#{@etranger.id}&q=pommiers"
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
    chemins = (lignes_transverses + lignes_taches).map { |_, v1, _| v1 }
    sign_out
    chemins.each do |chemin|
      get chemin
      assert_redirected_to new_session_path, chemin
    end
  end

  test "écrans transverses : sans hub choisi, le choix du hub, jamais l'écran React" do
    # Un compte sans hub courant garde la garde de la v1 (`require_hub`) : la redirection vient APRÈS elle.
    neuf = User.create!(email_address: "sans-hub-transverse@exemple.org", first_name: "Noa", last_name: "Sanshub", password: "secret-secret-1")
    chemins = (lignes_transverses + lignes_taches).map { |_, v1, _| v1 }
    sign_out
    sign_in_as neuf
    chemins.each do |chemin|
      get chemin
      assert_redirected_to hubs_path, chemin
    end
  end

  test "écrans transverses : ?ancienne=1 garde la page v1 servie (bancs et sondes qui lisent la page connectée)" do
    decor_transverse
    [ everything_path, everything_messages_path, everything_tasks_path, everything_files_path, everything_comments_path,
      everything_files_path(person_id: @collegue.id), everything_comments_path(person_id: @collegue.id),
      reports_path, upcoming_report_path, overdue_report_path, unassigned_report_path, throughput_report_path, timesheets_report_path,
      my_activity_path, boosts_path, my_bookmarks_path, my_timesheets_path, my_tasks_path, my_assigned_tasks_path,
      search_path(q: "pommiers"), search_path(q: "pommiers", tool: "chats", person_id: @collegue.id) ].each do |chemin|
      get chemin, params: { ancienne: 1 }
      assert_response :success, chemin
    end
  end

  test "écrans transverses : en prise d'identité, la page v1 reste servie (l'écran React ne s'ouvre pas au nom d'un autre)" do
    @user.update!(superadmin: true)
    post network_impersonations_path, params: { user_id: users(:two).id, hub_id: @hub.id }
    [ everything_path, everything_files_path, everything_comments_path, reports_path, my_activity_path, boosts_path, my_bookmarks_path, my_timesheets_path, my_tasks_path, my_assigned_tasks_path, search_path(q: "pommiers") ].each do |chemin|
      get chemin
      assert_response :success, chemin
      assert_select "[data-testid=impersonation-banner]"
    end
  end

  test "écrans transverses : les panneaux de la barre, les gestes et le CSV ne redirigent jamais" do
    [ my_tasks_popup_path, my_activity_tray_path, my_bookmarks_tray_path, my_timesheets_tray_path, "/my/events/tray" ].each do |chemin|
      get chemin
      assert_response :success, chemin
    end
  end

  # ── Le calendrier du hub : l'Agenda React (`/calendar`, `/calendar/new`, `/schedules/:id`, `/my/events`) ─────

  def decor_calendrier
    return if @projet_agenda

    @projet_agenda = Project.create!(hub: @hub, name: "Verger de Yvoir", kind: "circle", creator: @user)
    @projet_agenda.project_memberships.create!(user: @user)
    @calendrier_agenda = @projet_agenda.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    @pole_agenda = @hub.poles.find_or_create_by!(canonical_key: "academy") { |po| po.label = "Academy" }
    @pole_agenda.update!(enabled: true)
    @pole_propre = @hub.poles.create!(label: "Jardin des 4 Sources", enabled: true)
    @collegue_agenda = users(:two) # membre de Wallonie
    # De VRAIS enregistrements d'un autre hub : une personne qui n'est membre que de là-bas, son projet (avec calendrier) et son pôle.
    @etranger_agenda = User.create!(email_address: "ailleurs-agenda@exemple.org", first_name: "Ève", last_name: "Ailleurs", password: "secret-secret-1")
    @other_hub.memberships.create!(user: @etranger_agenda, role: "member")
    @projet_etranger_agenda = Project.create!(hub: @other_hub, name: "Bosc Català", kind: "circle", creator: @etranger_agenda, access: "all_access")
    @projet_etranger_agenda.project_memberships.create!(user: @etranger_agenda)
    Current.set(user: @etranger_agenda, hub: @other_hub) { @projet_etranger_agenda.install_tool!(kind: "schedule", name: "Calendari", creator: @etranger_agenda) }
    @pole_etranger = @other_hub.poles.create!(label: "Pol d'ailleurs", enabled: true)
  end

  # [clé de la table, route v1, chemin React attendu]
  def lignes_calendrier
    decor_calendrier
    [
      [ "calendar#index", calendar_path, "/app/agenda" ],
      [ "calendar#new_event", new_calendar_event_path(date: "2026-12-03"), "/app/events/new?date=2026-12-03&hub=#{@hub.id}" ],
      [ "schedules#show", schedule_path(@calendrier_agenda, start: "2026-07-14"), "/app/agenda?date=2026-07-14&projets=#{@projet_agenda.id}" ]
    ]
  end

  test "Calendrier : chaque page v1 redirige vers l'Agenda ou le composer React, avec l'adresse exacte" do
    lignes_calendrier.each do |cle, v1, react|
      get v1
      assert_redirected_to react, "#{cle} (#{v1})"
    end
  end

  test "Calendrier : tous les filtres de la page v1 s'emportent, dans la langue de l'Agenda" do
    decor_calendrier
    get calendar_path(month: "2026-11", scope: "mine", q: "  Taille  ", show: "events_tasks", project_ids: [ @projet_agenda.id ],
                      poles: [ @pole_agenda.id, @pole_propre.id, "none" ])
    assert_redirected_to "/app/agenda?date=2026-11-01&poles=academy%2Cpole-#{@pole_propre.id}%2Ctransversal&projets=#{@projet_agenda.id}&q=Taille&scope=moi&show=events_tasks&vue=mois"

    get calendar_path(person_id: @collegue_agenda.id, scope: "mine", starred: "1", view: "agenda")
    assert_redirected_to "/app/agenda?favoris=1&personne=#{@collegue_agenda.id}&scope=moi"
  end

  test "Calendrier : une personne, des projets et des pôles d'un autre hub ne sont jamais emportés (de vrais enregistrements)" do
    decor_calendrier
    # La personne n'est pas du hub : le filtre tombe, il ne devient pas celui d'un inconnu.
    get calendar_path(person_id: @etranger_agenda.id)
    assert_redirected_to "/app/agenda"
    # Les pôles d'ailleurs tombent ; le pôle du hub reste.
    get calendar_path(poles: [ @pole_etranger.id, @pole_agenda.id ])
    assert_redirected_to "/app/agenda?poles=academy"
    get calendar_path(poles: [ @pole_etranger.id ])
    assert_redirected_to "/app/agenda"
    # Un projet d'ailleurs ne s'emporte pas, et le filtre ne devient pas « tous les projets » : il ne retient rien.
    get calendar_path(project_ids: [ @projet_etranger_agenda.id ])
    assert_redirected_to "/app/agenda?projets=0"
    get calendar_path(project_ids: [ @projet_etranger_agenda.id, @projet_agenda.id ])
    assert_redirected_to "/app/agenda?projets=#{@projet_agenda.id}"
  end

  test "Calendrier : les paramètres sont bornés (mois, recherche, affichage, valeurs forgées)" do
    decor_calendrier
    get calendar_path(q: "x" * 400, show: "n_importe_quoi", scope: "tout")
    assert_redirected_to "/app/agenda?q=#{'x' * 100}"
    get calendar_path(view: "calendar")
    assert_redirected_to "/app/agenda?vue=mois"
    get calendar_path(month: "pas-un-mois")
    assert_redirected_to(%r{/app/agenda\?date=\d{4}-\d{2}-01&vue=mois\z})
    # Un tableau ou un hash là où l'on attend une valeur simple ne casse rien et ne s'emporte pas.
    get calendar_path(person_id: [ @collegue_agenda.id ], q: [ "a" ], starred: "1", project_ids: { a: 1 }, poles: { a: 1 })
    assert_redirected_to "/app/agenda?projets=0"
  end

  test "Calendrier : le calendrier d'un projet d'un autre hub reste un 404 sans Location, jamais une redirection" do
    decor_calendrier
    calendrier = @other_hub.projects.find_by!(name: "Bosc Català").tools.find_by!(kind: "schedule").root_recording
    get schedule_path(calendrier)
    assert_response :not_found
    assert_nil response.headers["Location"]
    get schedule_path(0)
    assert_response :not_found
  end

  test "Calendrier : sans connexion la porte d'entrée, sans hub le choix du hub, jamais l'Agenda" do
    chemins = lignes_calendrier.map { |_, v1, _| v1 }
    sign_out
    chemins.each do |chemin|
      get chemin
      assert_redirected_to new_session_path, chemin
    end
    neuf = User.create!(email_address: "sans-hub-agenda@exemple.org", first_name: "Noa", last_name: "Sanshub", password: "secret-secret-1")
    sign_in_as neuf
    chemins.each do |chemin|
      get chemin
      assert_redirected_to hubs_path, chemin
    end
  end

  test "Calendrier : sans projet où écrire, « nouvel événement » garde son refus et ne mène pas au composer" do
    decor_calendrier
    seul = User.create!(email_address: "seul-agenda@exemple.org", first_name: "Sam", last_name: "Seul", password: "secret-secret-1")
    @other_hub.memberships.create!(user: seul, role: "member")
    sign_out
    sign_in_as seul
    post switch_hub_path(@other_hub)
    Project.where(hub: @other_hub).update_all(access: "invite_only")
    get new_calendar_event_path(date: "2026-12-03")
    assert_redirected_to calendar_path
    assert flash[:alert].present?, "la garde dit pourquoi"
  end

  test "Calendrier : ?ancienne=1 et la prise d'identité gardent la page v1, la modale Turbo et le flux iCal restent servis" do
    decor_calendrier
    get calendar_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=calendar-toolbar-1]"
    get new_calendar_event_path(ancienne: 1)
    assert_response :success
    get new_calendar_event_path(date: "2026-12-03"), headers: { "Turbo-Frame" => "schedule_modal" }
    assert_response :success
    get schedule_path(@calendrier_agenda, start: "2026-07-14", ancienne: 1)
    assert_redirected_to calendar_path(project_ids: [ @projet_agenda.id ], month: "2026-07", ancienne: 1)

    jeton = @user.signed_id(purpose: :calendar_feed)
    get calendar_feed_path(token: jeton, hub_id: @hub.id)
    assert_response :success
    assert_equal "text/calendar", response.media_type

    @user.update!(superadmin: true)
    post network_impersonations_path, params: { user_id: users(:two).id, hub_id: @hub.id }
    get calendar_path
    assert_response :success
    assert_select "[data-testid=impersonation-banner]"
  end

  test "Calendrier : la création depuis la modale v1 garde la page v1 d'arrivée, sinon elle mène à l'Agenda" do
    decor_calendrier
    params = { project_id: @projet_agenda.id, event: { title: "Visite", starts_at: Time.zone.parse("2026-11-12 10:00"), all_day: "0", recurrence: "none" } }
    post calendar_events_path, params: params
    assert_redirected_to calendar_path(month: "2026-11")
    follow_redirect!
    assert_redirected_to "/app/agenda?date=2026-11-01&vue=mois"
    post calendar_events_path(ancienne: 1), params: params
    assert_redirected_to calendar_path(month: "2026-11", ancienne: 1)
  end

  # Les dernières pages v1 servies faute de parité : leur écran React existe maintenant (PR « restes »).
  def decor_restes
    @projet_restes = Project.create!(hub: @hub, name: "Verger des restes", kind: "circle", creator: @user)
    @projet_restes.project_memberships.create!(user: @user)
    @salon = @projet_restes.install_tool!(kind: "campfire", name: "Chat", creator: @user)
    @agenda = @projet_restes.install_tool!(kind: "schedule", creator: @user)
    @liste_vide = Recording.compose!(bucket: @projet_restes, creator: @user, recordable: ParticipantList.new, title: "Participants")
    # Une inscription à une session Academy (la fiche d'inscription) et une dans un outil Participants hors session.
    @session_restes = Project.create!(hub: @hub, name: "Taille d'hiver des restes", kind: "academy", creator: @user)
    @session_restes.project_memberships.create!(user: @user)
    @liste_session = @session_restes.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    @inscription = inscrire_restes!(@session_restes, @liste_session, "Ada")
    @survivant = users(:two)
    @absorbe = User.create!(email_address: "doublon@exemple.org", first_name: "Doublon", last_name: "Exemple", password: "secret-secret-1")
    @hub.memberships.create!(user: @absorbe, role: "member")
  end

  def inscrire_restes!(projet, liste, prenom, hub: @hub)
    contact = hub.contacts.create!(kind: "person", first_name: prenom, last_name: "Exemple", email: "#{prenom.downcase}-restes@exemple.org")
    Recording.compose!(bucket: projet, creator: @user, parent: liste,
                       recordable: Participant.new(contact: contact, status: "registered", source: "manual"), title: contact.display_name)
  end

  def lignes_restes
    base = "/app/projets/#{@projet_restes.id}"
    [
      [ "academio/documents#show", academio_documents_path, "/app/academy/documents" ],
      [ "participants#edit", edit_participant_path(@inscription), "/app/academy/sessions/#{@liste_session.id}/registrations/#{@inscription.id}" ],
      [ "tools#edit", edit_project_tool_path(@projet_restes, @salon), "#{base}/reglages/outils/#{@salon.id}" ],
      [ "hubs#index", hubs_path, "/app/hubs" ],
      [ "hub_settings/finance_categories#index", hub_settings_finance_categories_path, "/app/hub/reglages/categories-financieres" ],
      [ "adminland/people_merges#new", adminland_new_people_merge_path(survivor_id: @survivant.id, absorbed_id: @absorbe.id),
        "/app/hub/settings/people-merges?absorbed_id=#{@absorbe.id}&survivor_id=#{@survivant.id}" ],
      [ "participant_lists#show", participant_list_path(@liste_vide), base ]
    ]
  end

  test "les derniers restes de la v1 redirigent vers leur écran React" do
    decor_restes
    lignes_restes.each do |cle, v1, react|
      get v1
      assert_redirected_to react, "#{cle} (#{v1})"
    end
    get edit_project_tool_path(@projet_restes, @agenda)
    assert_redirected_to "/app/projets/#{@projet_restes.id}/reglages/outils/#{@agenda.id}"
  end

  test "restes : `?ancienne=1`, le cadre Turbo et la prise d'identité gardent la page v1" do
    decor_restes
    [ edit_project_tool_path(@projet_restes, @salon), hubs_path, hub_settings_finance_categories_path,
      adminland_new_people_merge_path(survivor_id: @survivant.id, absorbed_id: @absorbe.id), participant_list_path(@liste_vide) ].each do |chemin|
      get chemin, params: { ancienne: 1 }
      assert_not response.redirect?, "#{chemin} ?ancienne=1 → #{response.location}"
    end
    get edit_project_tool_path(@projet_restes, @salon), headers: { "Turbo-Frame" => "tool_edit" }
    assert_not response.redirect?, "un cadre Turbo n'est jamais redirigé"

    @user.update!(superadmin: true)
    @projet_restes.project_memberships.find_or_create_by!(user: @survivant)
    post network_impersonations_path, params: { user_id: @survivant.id, hub_id: @hub.id }
    [ hubs_path, hub_settings_finance_categories_path ].each do |chemin|
      get chemin
      assert_not response.redirect? && response.location.to_s.include?("/app/"), "#{chemin} en prise d'identité → #{response.location}"
    end
  end

  test "restes : sans droit le refus reste un refus, sans connexion la porte d'entrée" do
    decor_restes
    sign_out
    lignes_restes.each do |cle, v1, _|
      get v1
      assert_redirected_to new_session_path, cle
    end
    sign_in_as @survivant
    post switch_hub_path(@hub)
    [ hub_settings_finance_categories_path, adminland_new_people_merge_path ].each do |chemin|
      get chemin
      assert_redirected_to root_path, "#{chemin} : un simple membre ne passe pas"
    end
  end

  test "restes : un outil ou un projet d'un autre hub reste un 404, jamais une redirection" do
    decor_restes
    etranger = Project.create!(hub: @other_hub, name: "Ailleurs", kind: "circle", creator: @user)
    salon = etranger.install_tool!(kind: "campfire", name: "Chat", creator: @user)
    liste = Recording.compose!(bucket: etranger, creator: @user, recordable: ParticipantList.new, title: "Participants")
    [ edit_project_tool_path(etranger, salon), participant_list_path(liste), edit_project_tool_path(@projet_restes, 0) ].each do |chemin|
      get chemin
      assert_response :not_found, chemin
    end
  end

  test "restes : la fusion n'emporte dans l'adresse que des membres du hub" do
    decor_restes
    etranger = User.create!(email_address: "ailleurs-fusion@exemple.org", first_name: "Ève", last_name: "Ailleurs", password: "secret-secret-1")
    @other_hub.memberships.create!(user: etranger, role: "member")
    get adminland_new_people_merge_path(survivor_id: @survivant.id, absorbed_id: etranger.id)
    assert_not_includes response.location.to_s, etranger.id.to_s
  end

  test "restes : sans hub, `/hubs` garde la page v1 « Aucun hub »" do
    sign_out
    seul = User.create!(email_address: "sans-hub@exemple.org", first_name: "Sans", last_name: "Hub", password: "secret-secret-1")
    sign_in_as seul
    get hubs_path
    assert_not response.redirect? && response.location.to_s.include?("/app/"), response.location.to_s
  end

  test "fiche d'inscription : `?ancienne=1` et le cadre Turbo gardent la page v1 ; le message d'un geste traverse la redirection" do
    decor_restes
    get edit_participant_path(@inscription, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=registration-form]"
    get edit_participant_path(@inscription), headers: { "Turbo-Frame" => "fiche" }
    assert_response :success

    # Un geste v1 posté sans `?ancienne=1` finit sur la fiche, qui mène à l'écran React avec son message.
    post create_payment_participant_path(@inscription)
    assert_redirected_to edit_participant_path(@inscription)
    message = flash[:notice] || flash[:alert]
    assert_predicate message, :present?
    get edit_participant_path(@inscription)
    assert_redirected_to "/app/academy/sessions/#{@liste_session.id}/registrations/#{@inscription.id}"
    assert_equal message, flash[:notice] || flash[:alert], "le message survit à la redirection"

    # Posté depuis la page v1, le geste y revient.
    post create_payment_participant_path(@inscription, ancienne: 1)
    assert_redirected_to edit_participant_path(@inscription, ancienne: 1)
  end

  test "fiche d'inscription : en prise d'identité, la page v1 reste servie" do
    decor_restes
    @user.update!(superadmin: true)
    @session_restes.project_memberships.find_or_create_by!(user: @survivant)
    post network_impersonations_path, params: { user_id: @survivant.id, hub_id: @hub.id }
    get edit_participant_path(@inscription)
    assert_not response.redirect? && response.location.to_s.include?("/app/"), response.location.to_s
  end

  # Un ancien outil Participants posé sur un projet qui n'est pas une session Academy : sa fiche d'inscription et sa liste
  # ont leur écran React (`/app/projets/:projet/participants/:liste`), avec les exceptions habituelles.
  def decor_outil_participants
    decor_restes
    @projet_outil = Project.create!(hub: @hub, name: "Cercle des inscrits", kind: "circle", creator: @user)
    @projet_outil.project_memberships.create!(user: @user)
    @outil = @projet_outil.install_tool!(kind: "participant_list", name: "Participants", creator: @user)
    @liste_outil = @outil.root_recording
    @hors = inscrire_restes!(@projet_outil, @liste_outil, "Hugo")
    @base_outil = "/app/projets/#{@projet_outil.id}/participants/#{@liste_outil.id}"
  end

  test "fiche d'inscription : une inscription d'un outil Participants hors session mène à sa fiche React" do
    decor_outil_participants
    get edit_participant_path(@hors)
    assert_redirected_to "#{@base_outil}/inscriptions/#{@hors.id}"
    # Ni le projet ni la liste ne viennent de la requête.
    get edit_participant_path(@hors, projet: 999_999, liste: 999_999)
    assert_redirected_to "#{@base_outil}/inscriptions/#{@hors.id}"
    # Un geste v1 posté sans `?ancienne=1` finit sur la fiche, qui mène à l'écran React avec son message.
    post create_payment_participant_path(@hors)
    assert_redirected_to edit_participant_path(@hors)
    message = flash[:notice] || flash[:alert]
    get edit_participant_path(@hors)
    assert_redirected_to "#{@base_outil}/inscriptions/#{@hors.id}"
    assert_equal message, flash[:notice] || flash[:alert], "le message survit à la redirection"
  end

  test "fiche d'inscription d'un outil Participants : `?ancienne=1`, le cadre Turbo et la prise d'identité gardent la page v1" do
    decor_outil_participants
    get edit_participant_path(@hors, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=registration-form]"
    get edit_participant_path(@hors), headers: { "Turbo-Frame" => "fiche" }
    assert_response :success

    @user.update!(superadmin: true)
    @projet_outil.project_memberships.find_or_create_by!(user: @survivant)
    post network_impersonations_path, params: { user_id: @survivant.id, hub_id: @hub.id }
    get edit_participant_path(@hors)
    assert_not response.redirect? && response.location.to_s.include?("/app/"), response.location.to_s
  end

  test "fiche d'inscription d'un outil Participants : un outil éteint ou un gabarit gardent la page v1" do
    decor_outil_participants
    @outil.update!(enabled: false)
    get edit_participant_path(@hors)
    assert_response :success
    assert_select "[data-testid=registration-form]"
    get participant_list_path(@liste_outil)
    assert_not response.redirect? && response.location.to_s.include?("/app/projets/#{@projet_outil.id}/participants"), "un outil éteint garde la page v1"
    @outil.update!(enabled: true)

    @projet_outil.update_columns(is_template: true)
    get edit_participant_path(@hors)
    assert_response :success, "un gabarit n'a pas d'écran React"
  end

  test "fiche d'inscription d'un outil Participants : un autre hub reste un 404 sans Location, un projet fermé s'ouvre en lecture seule (vrais enregistrements)" do
    decor_outil_participants
    ailleurs = Project.create!(hub: @other_hub, name: "Cercle ailleurs", kind: "circle", creator: @user)
    liste = Recording.compose!(bucket: ailleurs, creator: @user, recordable: ParticipantList.new, title: "Participants")
    etrangere = inscrire_restes!(ailleurs, liste, "Zoé", hub: @other_hub)
    [ edit_participant_path(etrangere), edit_participant_path(etrangere, ancienne: 1) ].each do |chemin|
      get chemin
      assert_response :not_found, chemin
      assert_nil response.headers["Location"], "#{chemin} : un 404 ne dit pas que l'inscription existe"
    end

    # Un projet sur invitation reste ouvert en lecture seule aux autres membres du hub (#1170) : la v1 le sert, React aussi.
    @projet_outil.update!(access: "invite_only")
    sign_out
    sign_in_as @survivant
    post switch_hub_path(@hub)
    get edit_participant_path(@hors)
    assert_redirected_to "#{@base_outil}/inscriptions/#{@hors.id}"
  end

  test "fiche d'inscription : une inscription d'un autre hub, ou d'une session fermée, reste un 404 sans Location (vrais enregistrements)" do
    decor_restes
    ailleurs = Project.create!(hub: @other_hub, name: "Session ailleurs", kind: "academy", creator: @user)
    liste = ailleurs.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    etrangere = inscrire_restes!(ailleurs, liste, "Zoé", hub: @other_hub)
    [ edit_participant_path(etrangere), edit_participant_path(etrangere, ancienne: 1), edit_participant_path(0) ].each do |chemin|
      get chemin
      assert_response :not_found, chemin
      assert_nil response.headers["Location"], "#{chemin} : un 404 ne dit pas que l'inscription existe"
    end

    # Une session Academy est fermée aux non-invité·es : le refus reste un refus.
    sign_out
    sign_in_as @survivant
    post switch_hub_path(@hub)
    get edit_participant_path(@inscription)
    assert_response :not_found
    assert_nil response.headers["Location"]
  end

  test "un outil Participants qui porte des inscriptions, des tarifs ou des packs mène à son écran React (`?collect=` voyage)" do
    decor_outil_participants
    categorie = Recording.compose!(bucket: @projet_outil, creator: @user, parent: @liste_outil,
                                   recordable: ParticipantCategory.new(label: "Plein tarif", price_cents: 25000, quota: 8), title: "Plein tarif")
    assert categorie.persisted?
    base = @base_outil
    get participant_list_path(@liste_outil)
    assert_redirected_to base
    get participant_list_path(@liste_outil, collect: categorie.id)
    assert_redirected_to "#{base}?collect=#{categorie.id}"
    get participant_list_path(@liste_outil, collect: "x<script>")
    assert_redirected_to base, "`collect` ne voyage que s'il est un identifiant"
    # Le projet et la marque « avec données » ne viennent jamais de la requête.
    get participant_list_path(@liste_outil, projet: 999_999, donnees: 1)
    assert_redirected_to base
  end

  test "un outil Participants vide mène toujours à l'accueil du projet, quoi que dise la requête" do
    decor_restes
    get participant_list_path(@liste_vide, donnees: 1, projet: 999_999)
    assert_redirected_to "/app/projets/#{@projet_restes.id}"
  end

  test "un outil Participants qui porte des données garde la page v1 : `?ancienne=1`, le cadre Turbo, un gabarit, un outil éteint, la prise d'identité" do
    decor_outil_participants
    Recording.compose!(bucket: @projet_outil, creator: @user, parent: @liste_outil,
                       recordable: ParticipantCategory.new(label: "Plein tarif", price_cents: 25000, quota: 8), title: "Plein tarif")
    get participant_list_path(@liste_outil, ancienne: 1)
    assert_response :success
    get participant_list_path(@liste_outil), headers: { "Turbo-Frame" => "liste" }
    assert_response :success

    @outil.update!(enabled: false)
    get participant_list_path(@liste_outil)
    assert_response :success, "un outil éteint n'a pas d'onglet React"
    @outil.update!(enabled: true)

    @user.update!(superadmin: true)
    @projet_outil.project_memberships.find_or_create_by!(user: @survivant)
    post network_impersonations_path, params: { user_id: @survivant.id, hub_id: @hub.id }
    get participant_list_path(@liste_outil)
    assert_response :success, "en prise d'identité, la page v1 reste servie"
  end

  test "la table RedirectionReact n'a pas d'entrée sans ligne ici, ni l'inverse (sauf les fils, testés à part)" do
    decor_projets
    decor_reglages_fin
    decor_transverse
    decor_restes
    assert_equal (RedirectionReact::ENTREES.keys.reject { |cle| cle.start_with?("my_semisto/") } - [ "academio/experience_conversations#show" ]).sort, (lignes + lignes_reglages + lignes_projets + lignes_outils + lignes_pages_de_projet + lignes_gestes + lignes_evenements + lignes_transverses + lignes_reglages_fin + lignes_calendrier + lignes_taches + lignes_restes).map(&:first).sort
  end

  test "le fil d'une conversation Experience : id du hub redirigé vers son fil React" do
    relais = relais_experience!("Lou")
    get academio_experience_conversation_path(relais)
    assert_redirected_to "/app/academy/experience/messages/#{relais.id}"
    assert_equal "/app/academy/experience/messages/42", RedirectionReact.chemin("academio/experience_conversations#show", {}, id: 42)
  end

  test "le fil d'une conversation Experience d'un autre hub ou inconnu reste un 404" do
    d_ailleurs = relais_experience!("Zoé")
    d_ailleurs.update_columns(hub_id: @other_hub.id)
    [ academio_experience_conversation_path(d_ailleurs), academio_experience_conversation_path(0) ].each do |chemin|
      get chemin
      assert_response :not_found, chemin
    end
  end

  test "sans grant, la lentille refuse : jamais une redirection vers l'écran React" do
    sign_out
    sign_in_as users(:two) # membre du hub, sans aucun grant de lentille
    post switch_hub_path(@hub)
    lignes.reject { |cle, _, _| cle.start_with?("account#") }.each do |cle, v1, _|
      get v1
      assert_redirected_to root_path, "#{cle} sans grant doit renvoyer à la racine (refus), pas à l'écran React"
    end
  end

  test "sans connexion, la porte d'entrée, jamais l'écran React" do
    sign_out
    lignes.each do |cle, v1, _|
      get v1
      assert_redirected_to new_session_path, cle
    end
  end

  test "un id d'un autre hub reste un 404 et ne révèle rien" do
    type = @other_hub.training_types.create!(name: "Ailleurs")
    lieu = @other_hub.training_locations.create!(name: "Là-bas")
    autre = @other_hub.contacts.create!(kind: "person", first_name: "Zoé", email: "zoe@exemple.org")
    type_experience = @other_hub.training_types.create!(name: "Experience ailleurs", experience: true)
    creneau = @other_hub.experience_slots.create!(training_type: type_experience, date: Date.new(2027, 4, 10),
                                                  start_time: "10:00", end_time: "14:00")
    @import.update_columns(hub_id: @other_hub.id) # l'import de ce test appartient maintenant à l'autre hub
    depense_ailleurs = @other_hub.expenses.create!(name: "Ailleurs", amount_excl_vat_euros: "1", vat_rate: "0", status: "planned",
                                                   payment_type: "bank_transfer")
    recette_ailleurs = @other_hub.revenues.create!(name: "Ailleurs", amount_excl_vat_euros: "1", vat_rate: "0", status: "draft",
                                                  payment_method: "bank_transfer")
    structure_ailleurs = @other_hub.structures.create!(name: "Ailleurs ASBL")
    exercice_ailleurs = @other_hub.fiscal_years.create!(structure: structure_ailleurs, starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31))
    [ academio_activity_path(type), edit_academio_location_path(lieu), academio_contact_path(autre),
      edit_academio_contact_path(autre), academio_type_workflow_path(type), contacto_contact_path(autre), edit_academio_experience_slot_path(creneau),
      new_contacto_merge_path(contact_id: autre.id), administratio_coda_import_path(@import),
      administratio_expense_path(depense_ailleurs), administratio_revenue_path(recette_ailleurs),
      administratio_fiscal_year_path(exercice_ailleurs), annexe_administratio_fiscal_year_path(exercice_ailleurs) ].each do |chemin|
      get chemin
      assert_response :not_found, chemin
    end
  end

  test "Administratio, partie 2 : un id, une structure ou un pôle d'un autre hub ne s'emporte pas, une vente d'ailleurs est un 404" do
    ailleurs = @other_hub.structures.create!(name: "Ailleurs ASBL")
    produit_ailleurs = @other_hub.shop_products.create!(name: "Autre", price_euros: "1", vat_rate: "6")
    vente_ailleurs = @other_hub.shop_sales.create!(sold_at: Date.current, payment_method: "bank_card",
                                                   items_attributes: [ { shop_product_id: produit_ailleurs.id, quantity: 1 } ])
    facture_ailleurs = @other_hub.billit_invoices.create!(billit_order_id: "999", direction: "cost", total_incl_vat_cents: 100)
    pole_ailleurs = @other_hub.poles.create!(label: "Ailleurs", enabled: true)

    get administratio_general_assemblies_path(structure_id: ailleurs.id)
    assert_redirected_to "/app/administratif/assemblees"
    get new_administratio_general_assembly_path(structure_id: ailleurs.id)
    assert_redirected_to "/app/administratif/assemblees?piece=nouvelle"
    get administratio_peppol_invoices_path(facture: facture_ailleurs.id)
    assert_redirected_to "/app/administratif/peppol"
    get administratio_products_path(piece: produit_ailleurs.id)
    assert_redirected_to "/app/administratif/produits"
    get administratio_sales_path(piece: vente_ailleurs.id)
    assert_redirected_to "/app/administratif/ventes"
    [ administratio_sale_path(vente_ailleurs), administratio_edit_invoice_email_path(ailleurs, @pole),
      administratio_edit_invoice_email_path(@structure, pole_ailleurs) ].each do |chemin|
      get chemin
      assert_response :not_found, chemin
    end
  end

  test "Administratio, partie 2 : la vue « traitées » de Peppol et la facture déjà traitée" do
    get administratio_peppol_invoices_path(vue: "traitees")
    assert_redirected_to "/app/administratif/peppol?vue=traitees"
    get administratio_peppol_invoices_path(vue: "autre")
    assert_redirected_to "/app/administratif/peppol"
  end

  test "Administratio, partie 2 : ce que l'écran React n'offre pas encore reste servi (pas de boucle)" do
    # Échéancier : `?ancienne=1`, la page de mesure des sondes de lentilles (la page n'est plus l'écran de tous les jours,
    # mais reste une page v1 d'Administratif).
    get administratio_deadlines_path(ancienne: 1)
    assert_response :success
    # La fiche d'une vente dans le panneau (Turbo Frame) reste servie.
    get administratio_sale_path(@vente), headers: { "Turbo-Frame" => "document_modal" }
    assert_response :success
  end

  test "Comptoir, AG, barème et gestes d'un membre : les panneaux (Turbo Frame) et les formulaires refusés restent servis, jamais de boucle" do
    frame = { "Turbo-Frame" => "document_modal" }
    [ new_administratio_sale_path, edit_administratio_sale_path(@vente), new_administratio_product_path, edit_administratio_product_path(@produit),
      edit_type_administratio_member_path(@adhesion), edit_fee_administratio_member_path(@adhesion), edit_registry_administratio_member_path(@adhesion),
      edit_emails_administratio_member_path(@adhesion), from_contacts_administratio_members_path ].each do |chemin|
      get chemin, headers: frame
      assert_response :success, chemin
    end
    # Un formulaire v1 refusé se réaffiche avec son erreur (la saisie n'est pas perdue dans une redirection).
    post administratio_sales_path, params: { sale: { sold_at: Date.current, payment_method: "cash" } }
    assert_response :unprocessable_entity
    post administratio_general_assemblies_path, params: { general_assembly: { held_on: "", title: "Sans date" } }
    assert_response :unprocessable_entity
    patch update_registry_administratio_member_path(@adhesion), params: { member_enrollment: { left_on: Date.current, leave_reason: "" } }
    assert_response :unprocessable_content
  end

  test "Comptoir, AG, barème et gestes d'un membre : un enregistrement d'un autre hub est un 404 sans Location, jamais une redirection" do
    adhesion_ailleurs = member_enrollments(:one_catalunya)
    produit_ailleurs = @other_hub.shop_products.create!(name: "Autre", price_euros: "1", vat_rate: "6")
    vente_ailleurs = @other_hub.shop_sales.create!(sold_at: Date.current, payment_method: "bank_card",
                                                   items_attributes: [ { shop_product_id: produit_ailleurs.id, quantity: 1 } ])
    assemblee_ailleurs = @other_hub.general_assemblies.create!(held_on: Date.current)
    [ edit_type_administratio_member_path(adhesion_ailleurs), edit_fee_administratio_member_path(adhesion_ailleurs),
      edit_registry_administratio_member_path(adhesion_ailleurs), edit_emails_administratio_member_path(adhesion_ailleurs),
      edit_administratio_sale_path(vente_ailleurs), edit_administratio_product_path(produit_ailleurs),
      edit_administratio_general_assembly_path(assemblee_ailleurs) ].each do |chemin|
      get chemin
      assert_response :not_found, chemin
      assert_nil response.location, chemin
    end
  end

  test "Comptoir, AG et gestes d'un membre : l'adresse React ne reprend que ce que la garde a retrouvé, jamais ce que la requête forge" do
    ailleurs = @other_hub.structures.create!(name: "Ailleurs ASBL")
    adhesion_ailleurs = member_enrollments(:one_catalunya)
    # L'AG est ouverte avec SA structure, pas celle de la requête.
    get edit_administratio_general_assembly_path(@assemblee, structure_id: ailleurs.id)
    assert_redirected_to "/app/administratif/assemblees?piece=#{@assemblee.id}&structure_id=#{@structure.id}"
    # Le membre ouvert est celui de l'adresse, le geste celui de la page : ni `piece` ni `geste` de la requête.
    get edit_type_administratio_member_path(@adhesion, piece: adhesion_ailleurs.id, geste: "payer")
    assert_redirected_to "/app/administratif/membres?geste=type&piece=#{@adhesion.id}"
    # « Nouvelle vente », « Nouveau produit » et « Nouvelle période » n'emportent rien de la requête.
    get new_administratio_sale_path(piece: @vente.id, mode: "modifier", exercice: 2020)
    assert_redirected_to "/app/administratif/ventes?piece=nouvelle"
    get new_administratio_product_path(piece: @produit.id)
    assert_redirected_to "/app/administratif/produits?piece=nouveau"
    get new_administratio_membership_fee_rate_path(structure_id: ailleurs.id)
    assert_redirected_to "/app/administratif/membres/bareme?nouvelle=1"
  end

  test "Promotion de contacts, barème et adresses d'un membre : sans être admin du hub, le refus reste un refus (jamais l'écran React)" do
    Membership.find_by!(user: @user, hub: @hub).update_column(:role, "member")
    get from_contacts_administratio_members_path
    assert_redirected_to administratio_members_path
    assert flash[:alert].present?
    get new_administratio_membership_fee_rate_path
    assert_redirected_to administratio_membership_fee_rates_path
    assert flash[:alert].present?
    get edit_emails_administratio_member_path(@adhesion)
    assert_redirected_to administratio_members_path(piece: @adhesion.id)
    assert flash[:alert].present?
    # Le changement de type, la cotisation et le registre restent ouverts à la lentille : ils vont au tiroir.
    get edit_type_administratio_member_path(@adhesion)
    assert_redirected_to "/app/administratif/membres?geste=type&piece=#{@adhesion.id}"
  end

  test "Rapprochement, Mouvements et pièces : les panneaux (Turbo Frame) restent servis, jamais de boucle" do
    frame = { "Turbo-Frame" => "document_modal" }
    get administratio_transaction_path(@mouvement), headers: frame
    assert_response :success
    get edit_administratio_expense_path(@depense), headers: frame
    assert_response :success
    get edit_administratio_revenue_path(@recette), headers: frame
    assert_response :success
    get administratio_reconciliation_path(tx: @mouvement.id), headers: { "Turbo-Frame" => "reconcile_detail" }
    assert_response :success
    get reconcile_panel_administratio_transaction_path(@mouvement)
    assert_response :success
  end

  test "Rapprochement : compte, mois, sens, vue et mouvement d'un autre hub ou forgés ne s'emportent pas" do
    ailleurs = CashAccount.caisse_for(@other_hub)
    tx_ailleurs = ailleurs.transactions.create!(date: Date.current, amount_euros: "5", direction: "out", counterpart: "Ailleurs")
    get administratio_reconciliation_path(account: ailleurs.id, tx: tx_ailleurs.id, suivant: tx_ailleurs.id, month: "pas-un-mois", direction: "sideways", vue: "autre", page: "abc")
    assert_redirected_to "/app/administratif/rapprochement?exercice=#{@annee}"
    get "/administratio/reconciliation?account[]=#{@caisse.id}&tx[x]=#{@mouvement.id}&q[]=a&month[]=2026-03"
    assert_redirected_to "/app/administratif/rapprochement?exercice=#{@annee}"
    # Un mouvement déjà traité cède la place au suivant, comme la page v1.
    traite = @caisse.transactions.create!(date: Date.current, amount_euros: "11", direction: "out", status: "ignored")
    get administratio_reconciliation_path(tx: traite.id, suivant: @mouvement.id)
    assert_redirected_to "/app/administratif/rapprochement?exercice=#{@annee}&piece=#{@mouvement.id}"
  end

  test "Mouvements : compte, mouvement et onglet d'un autre hub ou hors liste ne s'emportent pas, un mouvement d'ailleurs est un 404" do
    ailleurs = CashAccount.caisse_for(@other_hub)
    tx_ailleurs = ailleurs.transactions.create!(date: Date.current, amount_euros: "5", direction: "out", counterpart: "Ailleurs")
    get administratio_transactions_path(cash_account_id: ailleurs.id, piece: tx_ailleurs.id, status: "inconnu")
    assert_redirected_to "/app/administratif/mouvements?exercice=#{@annee}"
    [ administratio_transaction_path(tx_ailleurs), edit_administratio_transaction_path(tx_ailleurs) ].each do |chemin|
      get chemin
      assert_response :not_found, chemin
    end
  end

  test "Dépenses et Recettes neuves : copie, mouvement et retour d'un autre hub ou hors de l'app ne s'emportent pas, une pièce d'ailleurs est un 404" do
    ailleurs = CashAccount.caisse_for(@other_hub)
    tx_ailleurs = ailleurs.transactions.create!(date: Date.current, amount_euros: "5", direction: "out", counterpart: "Ailleurs")
    depense_ailleurs = @other_hub.expenses.create!(name: "Ailleurs", amount_excl_vat_euros: "1", vat_rate: "0", status: "planned", payment_type: "bank_transfer")
    recette_ailleurs = @other_hub.revenues.create!(name: "Ailleurs", amount_excl_vat_euros: "1", vat_rate: "0", status: "draft", payment_method: "bank_transfer")
    get new_administratio_expense_path(from_transaction: tx_ailleurs.id, return_to: "//evil.example")
    assert_redirected_to "/app/administratif/depenses?piece=nouvelle"
    get new_administratio_revenue_path(reconcile_transaction_id: tx_ailleurs.id, return_to: "/administratio/tva?quarter=2026-T1")
    assert_redirected_to "/app/administratif/recettes?piece=nouvelle"
    get new_administratio_expense_path(reconcile_transaction_id: @mouvement.id, return_to: "/administratio/reconciliation?account=#{ailleurs.id}&month=2026-03")
    assert_redirected_to "/app/administratif/depenses?depuis=#{@mouvement.id}&piece=nouvelle&retour=%2Fadministratif%2Frapprochement%3Fmois%3D2026-03"
    get new_administratio_expense_path(dupliquer: depense_ailleurs.id)
    assert_response :not_found
    get new_administratio_revenue_path(dupliquer: recette_ailleurs.id)
    assert_response :not_found
    get edit_administratio_expense_path(depense_ailleurs)
    assert_response :not_found
    get edit_administratio_revenue_path(recette_ailleurs)
    assert_response :not_found
  end

  test "Rapprochement, Mouvements et formulaires : sans le grant administratio, le refus de la lentille et jamais une redirection" do
    InterfaceGrant.where(user: @user, interface: "administratio").destroy_all
    [ administratio_reconciliation_path, administratio_transactions_path, new_administratio_transaction_path, administratio_transaction_path(@mouvement),
      new_administratio_expense_path, edit_administratio_expense_path(@depense), new_administratio_revenue_path, edit_administratio_revenue_path(@recette) ].each do |chemin|
      get chemin
      assert_not response.redirect? && response.location.to_s.include?("/app/administratif"), chemin
    end
  end

  test "Administratio, le reste : un subside, une facture ou une note d'un autre hub reste un 404, jamais une redirection" do
    ailleurs = @other_hub.structures.create!(name: "Ailleurs ASBL")
    subside_ailleurs = @other_hub.subsidies.create!(structure: ailleurs, title: "Ailleurs", status: "granted", granted_cents: 100_00)
    facture_ailleurs = @other_hub.sales_invoices.create!(title: "Ailleurs")
    recette_ailleurs = @other_hub.revenues.create!(name: "Ailleurs", amount_excl_vat_euros: "1", vat_rate: "0", status: "draft",
                                                   payment_method: "bank_transfer")
    emise_ailleurs = @other_hub.sales_invoices.create!(title: "Ailleurs émise", structure: ailleurs,
                                                       lines_attributes: [ { description: "X", quantity: 1, unit_price_euros: "10,00", vat_rate: "21" } ])
    emise_ailleurs.update_columns(status: "issued", number: 1, issue_date: Date.current)
    note_ailleurs = @other_hub.mileage_claims.create!(user: @user, kilometers: 10, period: "2026", structure: ailleurs)
    note_ailleurs.update_columns(status: "approved")
    [ administratio_subsidy_path(subside_ailleurs), edit_administratio_subsidy_path(subside_ailleurs),
      administratio_sales_invoice_path(facture_ailleurs), edit_administratio_sales_invoice_path(facture_ailleurs),
      new_administratio_sales_invoice_path(duplicate: emise_ailleurs.id), new_administratio_sales_invoice_path(revenue_id: recette_ailleurs.id),
      administratio_mileage_claim_path(note_ailleurs), edit_administratio_mileage_claim_path(note_ailleurs),
      pay_administratio_mileage_claim_path(note_ailleurs) ].each do |chemin|
      get chemin
      assert_response :not_found, chemin
    end
  end

  test "Administratio, le reste : une pièce ou une structure d'un autre hub, un onglet inconnu ne s'emportent pas" do
    ailleurs = @other_hub.structures.create!(name: "Ailleurs ASBL")
    subside_ailleurs = @other_hub.subsidies.create!(structure: ailleurs, title: "Ailleurs", status: "granted", granted_cents: 100_00)
    facture_ailleurs = @other_hub.sales_invoices.create!(title: "Ailleurs")
    note_ailleurs = @other_hub.mileage_claims.create!(user: @user, kilometers: 10, period: "2026", structure: ailleurs)

    # Une structure d'ailleurs retombe sur celle du hub ; un subside d'ailleurs ne s'ouvre pas.
    get administratio_subsidies_path(structure_id: ailleurs.id, piece: subside_ailleurs.id)
    assert_redirected_to "/app/administratif/subsides?structure_id=#{@structure.id}"
    get administratio_fiscal_years_path(structure_id: ailleurs.id)
    assert_redirected_to "/app/administratif/exercices?structure_id=#{@structure.id}"
    get administratio_deadlines_path(structure_id: ailleurs.id, year: @an)
    assert_redirected_to "/app/administratif/echeancier?exercice=#{@an}&structure_id=#{@structure.id}"
    get new_administratio_subsidy_path(structure_id: ailleurs.id)
    assert_redirected_to "/app/administratif/subsides?piece=nouveau&structure_id=#{@structure.id}"

    # Une facture d'ailleurs ne s'ouvre pas ; un onglet inconnu tombe ; une recherche vide aussi.
    get administratio_sales_invoices_path(piece: facture_ailleurs.id, status: "paid")
    assert_redirected_to "/app/administratif/factures"
    get administratio_sales_invoices_path(status: "issued", q: "  ")
    assert_redirected_to "/app/administratif/factures?status=issued"

    # Une note d'ailleurs ne s'ouvre pas, un onglet inconnu tombe, l'exercice « tous » voyage.
    get administratio_mileage_claims_path(piece: note_ailleurs.id, status: "inconnu", exercice: "tous")
    assert_redirected_to "/app/administratif/frais-km?exercice=tous"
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
    get pay_administratio_mileage_claim_path(@note_km_approuvee)
    assert_response :redirect
    assert_no_match(/geste=payer/, response.location)
    # Un membre n'ouvre pas non plus la note d'un autre : un 404, comme avant.
    get administratio_mileage_claim_path(@hub.mileage_claims.create!(user: @user, kilometers: 5, period: "2026", structure: @structure))
    assert_response :not_found
  end

  test "Administratio, le reste : le formulaire de facture emporte la facture dupliquée ou la recette, pas les deux" do
    emise = @hub.sales_invoices.create!(title: "Atelier", structure: @structure,
                                        lines_attributes: [ { description: "X", quantity: 1, unit_price_euros: "10,00", vat_rate: "21" } ])
    emise.update_columns(status: "issued", number: 5, issue_date: Date.current)
    get new_administratio_sales_invoice_path(duplicate: emise.id)
    assert_redirected_to "/app/administratif/factures?dupliquer=#{emise.id}&piece=nouvelle"
    get new_administratio_sales_invoice_path(duplicate: emise.id, revenue_id: @recette.id)
    assert_redirected_to "/app/administratif/factures?dupliquer=#{emise.id}&piece=nouvelle"
    # Une note de crédit ne se duplique pas : 404, comme avant.
    note = emise.build_credit_note(@user)
    note.save!
    get new_administratio_sales_invoice_path(duplicate: note.id)
    assert_response :not_found
  end

  test "Administratio, le reste : ?ancienne=1 garde l'Échéancier v1 servi ; les panneaux, le PDF et les écritures ne sont jamais redirigés" do
    get administratio_deadlines_path(ancienne: 1)
    assert_response :success
    frame = { "Turbo-Frame" => "document_modal" }
    get administratio_subsidy_path(@subside), headers: frame
    assert_response :success
    get edit_administratio_subsidy_path(@subside), headers: frame
    assert_response :success
    get administratio_sales_invoice_path(@facture), headers: frame
    assert_response :success
    get edit_administratio_sales_invoice_path(@facture), headers: frame
    assert_response :success
    get administratio_mileage_claim_path(@note_km), headers: frame
    assert_response :success
    get edit_administratio_mileage_claim_path(@note_km), headers: frame
    assert_response :success
    # Le PDF d'une facture, JSON des acomptes : jamais redirigés.
    get pdf_administratio_sales_invoice_path(@facture)
    assert_response :success
    assert_equal "application/pdf", response.media_type
    get advances_administratio_sales_invoices_path(contact_id: @fournisseur.id), as: :json
    assert_response :success
    # Une écriture reste une écriture (POST, puis redirection vers la fiche, qui mène à l'écran React avec son message).
    post administratio_subsidies_path, params: { subsidy: { title: "Vergers", funder_name: "SPW", status: "requested", granted: "1 000" } }
    nouveau = @hub.subsidies.order(:id).last
    assert_equal "Vergers", nouveau.title
    assert_redirected_to administratio_subsidy_path(nouveau)
    get administratio_subsidy_path(nouveau)
    assert_redirected_to "/app/administratif/subsides?piece=#{nouveau.id}&structure_id=#{@structure.id}"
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
    assert_redirected_to "/app/academy/types/#{@type.id}?retour=activite"
    get edit_academio_type_path(@type, retour: "ailleurs")
    assert_redirected_to "/app/academy/types/#{@type.id}", "seul `retour=activite` s'emporte"
    session = Project.create!(hub: @hub, name: "Taille d'hiver", kind: "academy", creator: @user, starts_on: 10.days.from_now.to_date)
    session.project_memberships.create!(user: @user)
    get academio_tasks_path(session_id: session.id, filtre: "miennes")
    assert_redirected_to "/app/academy/taches?filtre=miennes&session_id=#{session.id}"
    get academio_tasks_path(filtre: "autre")
    assert_redirected_to "/app/academy/taches", "seul `filtre=miennes` s'emporte"
  end

  test "Academy : des notes de type que l'éditeur ne sait pas garder (image d'adresse relative) laissent la page v1 servie ; sinon la fiche React, vidéo et cadre intégré compris" do
    @type.update!(notes: "<p>Avant</p>")
    get edit_academio_type_path(@type)
    assert_redirected_to "/app/academy/types/#{@type.id}"
    {
      "une vidéo" => %(<p>Avant</p><video src="https://exemple.org/v.mp4"></video>),
      "un cadre intégré" => %(<p>Avant</p><iframe src="https://exemple.org/c"></iframe>)
    }.each do |quoi, corps|
      ActionText::RichText.where(record: @type, name: "notes").update_all(body: corps)
      get edit_academio_type_path(@type)
      assert_redirected_to "/app/academy/types/#{@type.id}", "#{quoi} : un bloc gardé intact, la fiche React"
    end
    {
      "une image d'adresse relative" => %(<p>Avant</p><img src="pomme.png">)
    }.each do |quoi, corps|
      ActionText::RichText.where(record: @type, name: "notes").update_all(body: corps)
      get edit_academio_type_path(@type, retour: "activite")
      assert_response :success, "#{quoi} : la page v1 reste servie, la fiche React ne saurait pas les garder"
      assert_select "[data-testid=training-type-form]"
    end
    ActionText::RichText.where(record: @type, name: "notes").update_all(body: "<p>Revenue au texte</p>")
    get edit_academio_type_path(@type)
    assert_redirected_to "/app/academy/types/#{@type.id}"
  end

  test "Academy : la session d'un autre hub, ou fermée à la personne, ne s'emporte pas ; le type d'un autre hub est un 404" do
    ailleurs = Project.create!(hub: @other_hub, name: "Session catalane", kind: "academy", creator: users(:two), starts_on: 10.days.from_now.to_date)
    fermee = Project.create!(hub: @hub, name: "Session fermée", kind: "academy", creator: users(:two), access: "invite_only", starts_on: 10.days.from_now.to_date)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub voit tout : on mesure la garde d'un simple membre
    [ ailleurs, fermee ].each do |projet|
      get academio_tasks_path(session_id: projet.id)
      assert_redirected_to "/app/academy/taches", "la session ##{projet.id} ne doit pas partir dans l'adresse"
    end
    type_ailleurs = @other_hub.training_types.create!(name: "Type d'ailleurs")
    get edit_academio_type_path(type_ailleurs)
    assert_response :not_found
    get edit_academio_type_path(type_ailleurs, retour: "activite")
    assert_response :not_found
  end

  test "une structure d'un autre hub ne s'emporte pas dans la redirection" do
    ailleurs = @other_hub.structures.create!(name: "Ailleurs ASBL")
    get administratio_budget_path(structure_id: ailleurs.id, year: Date.current.year)
    assert_redirected_to "/app/administratif/budget?annee=#{Date.current.year}&structure_id=#{@structure.id}"
    get administratio_volunteers_path(structure_id: ailleurs.id, exercice: 2025)
    assert_redirected_to "/app/administratif/volontaires?exercice=2025"
    get administratio_expenses_path(structure_id: ailleurs.id, q: "terreau")
    assert_redirected_to "/app/administratif/depenses?q=terreau"
    # Le listing de TVA retient la structure par défaut du hub, jamais celle d'un autre hub.
    get listing_administratio_tva_path(structure_id: ailleurs.id, year: 2025)
    assert_redirected_to "/app/administratif/tva/listing?annee=2025&structure_id=#{@structure.id}"
    get administratio_revenues_path(structure_id: @structure.id)
    assert_redirected_to "/app/administratif/recettes?structure_id=#{@structure.id}"
  end

  test "la pièce ouverte d'une liste ne s'emporte que si elle est de ce hub" do
    ailleurs = @other_hub.expenses.create!(name: "Ailleurs", amount_excl_vat_euros: "1", vat_rate: "0", status: "planned",
                                           payment_type: "bank_transfer")
    get administratio_expenses_path(piece: ailleurs.id)
    assert_redirected_to "/app/administratif/depenses"
    get administratio_expenses_path(piece: @depense.id)
    assert_redirected_to "/app/administratif/depenses?piece=#{@depense.id}"
  end

  test "Administratio : la page d'un fournisseur garde l'exercice et la structure du hub, son panneau (Turbo Frame) reste servi" do
    get administratio_fournisseur_path(@fournisseur, annee: "")
    assert_redirected_to "/app/administratif/fournisseurs?contact=#{@fournisseur.id}&exercice=tous"
    get administratio_fournisseur_path(@fournisseur, annee: 2024, structure_id: @structure.id)
    assert_redirected_to "/app/administratif/fournisseurs?contact=#{@fournisseur.id}&exercice=2024&structure_id=#{@structure.id}"
    ailleurs = @other_hub.structures.create!(name: "Ailleurs ASBL")
    get administratio_fournisseur_path(@fournisseur, annee: 2024, structure_id: ailleurs.id)
    assert_redirected_to "/app/administratif/fournisseurs?contact=#{@fournisseur.id}&exercice=2024"
    # Un nom qui désigne UN contact du hub mène à son tiroir ; un autre nom reste un nom tapé.
    get par_nom_administratio_fournisseurs_path(nom: "pépinière exemple")
    assert_redirected_to administratio_fournisseur_path(@fournisseur)
    # Le contact ou le nom d'un autre hub : 404, jamais une redirection qui dirait qu'il existe.
    contact_ailleurs = @other_hub.contacts.create!(kind: "organisation", organisation_name: "Ailleurs SRL")
    get administratio_fournisseur_path(contact_ailleurs)
    assert_response :not_found
    # Le panneau des listes v1 reste servi.
    get administratio_fournisseur_path(@fournisseur), headers: { "Turbo-Frame" => "document_modal" }
    assert_response :success
    get par_nom_administratio_fournisseurs_path(nom: "Papeterie Exemple"), headers: { "Turbo-Frame" => "document_modal" }
    assert_response :success
    # Un nom vide revient à la liste.
    get par_nom_administratio_fournisseurs_path(nom: " ")
    assert_redirected_to administratio_fournisseurs_path
  end

  test "Administratio : la liste des Fournisseurs ne s'emporte que ce que le hub connaît (structure, contact ouvert, rôles, tri)" do
    ailleurs = @other_hub.structures.create!(name: "Ailleurs ASBL")
    contact_ailleurs = @other_hub.contacts.create!(kind: "organisation", organisation_name: "Ailleurs SRL")
    get administratio_fournisseurs_path(annee: "", structure_id: ailleurs.id, piece: contact_ailleurs.id, tri: "inconnu", sens: "asc", roles: %w[inconnu])
    assert_redirected_to "/app/administratif/fournisseurs?exercice=tous"
    get administratio_fournisseurs_path(annee: 2024, piece: @fournisseur.id, tri: "recettes")
    assert_redirected_to "/app/administratif/fournisseurs?contact=#{@fournisseur.id}&exercice=2024&sens=desc&tri=recettes"
    # Sans `annee`, l'exercice choisi dans la barre (`exercice=` de la requête).
    get administratio_fournisseurs_path(exercice: 2023)
    assert_redirected_to "/app/administratif/fournisseurs?exercice=2023"
    # Le nom vide d'une page « par nom » revient à la liste, qui mène à l'écran React.
    get par_nom_administratio_fournisseurs_path(nom: " ")
    assert_redirected_to administratio_fournisseurs_path
    follow_redirect!
    assert_match %r{/app/administratif/fournisseurs\z}, response.location.to_s.sub(/\?.*/, "")
  end

  test "Administratio : la caisse retient la structure par défaut et l'exercice du hub, jamais ceux de la requête" do
    ailleurs = @other_hub.structures.create!(name: "Ailleurs ASBL")
    get administratio_caisse_path(structure_id: ailleurs.id, exercice: "tous")
    assert_redirected_to "/app/administratif/caisse?exercice=tous&structure_id=#{@structure.id}"
    autre = @hub.structures.create!(name: "Seconde ASBL", vat_regime: "franchise", position: 5)
    get administratio_caisse_path(structure_id: autre.id, exercice: 2024)
    assert_redirected_to "/app/administratif/caisse?exercice=2024&structure_id=#{autre.id}"
  end

  test "Administratio : la liste des Membres ne s'emporte que ce que le hub connaît ; ses panneaux, promotion et gestes restent servis" do
    ailleurs = @other_hub.structures.create!(name: "Ailleurs ASBL")
    adhesion_ailleurs = member_enrollments(:one_catalunya)
    assert_equal @other_hub.id, adhesion_ailleurs.hub_id
    get administratio_members_path(structure_id: ailleurs.id, piece: adhesion_ailleurs.id, membership_type: "inconnu", fee_status: "inconnue")
    assert_redirected_to "/app/administratif/membres"
    get administratio_members_path(membership_type: "adherent")
    assert_redirected_to "/app/administratif/membres?membership_type=adherent"
    # Le panneau d'un membre (Turbo Frame), la promotion de contacts et les pages de gestes restent servis.
    adhesion = member_enrollments(:one_wallonie)
    get administratio_member_path(adhesion), headers: { "Turbo-Frame" => "document_modal" }
    assert_response :success
    get administratio_member_path(adhesion)
    assert_redirected_to administratio_members_path(piece: adhesion.id)
    get from_contacts_administratio_members_path
    assert_redirected_to "/app/administratif/membres/promouvoir"
    # Un geste qui revient à la liste y arrive avec son message, jusque dans l'écran React.
    get edit_fee_administratio_member_path(adhesion) # aucune cotisation à régler : retour à la liste avec une alerte
    assert_redirected_to administratio_members_path
    follow_redirect!
    assert_redirected_to "/app/administratif/membres"
    assert flash[:alert].present?, "le message du geste traverse la redirection"
  end

  test "Administratio : la fiche et « modifier » en panneau (Turbo Frame) restent servis, « nouveau » et la page entière vont au tiroir React" do
    frame = { "Turbo-Frame" => "document_modal" }
    get administratio_expense_path(@depense), headers: frame
    assert_response :success
    get administratio_revenue_path(@recette), headers: frame
    assert_response :success
    # « Modifier » dans le panneau (Turbo Frame) reste servi ; la page entière, comme « nouveau », va au tiroir React.
    get edit_administratio_expense_path(@depense), headers: frame
    assert_response :success
    get edit_administratio_revenue_path(@recette), headers: frame
    assert_response :success
    get new_administratio_expense_path
    assert_redirected_to "/app/administratif/depenses?piece=nouvelle"
    get new_administratio_revenue_path
    assert_redirected_to "/app/administratif/recettes?piece=nouvelle"
    get edit_administratio_expense_path(@depense)
    assert_redirected_to "/app/administratif/depenses?mode=modifier&piece=#{@depense.id}"
    get edit_administratio_revenue_path(@recette)
    assert_redirected_to "/app/administratif/recettes?mode=modifier&piece=#{@recette.id}"
  end

  test "Administratio : ce que l'écran React n'offre pas encore reste servi (export, geste de dépôt)" do
    # L'export CSV des volontaires est un fichier.
    get administratio_volunteers_path(format: :csv)
    assert_response :success
    assert_equal "text/csv", response.media_type
    # Le fichier XML du listing de TVA est un fichier : jamais renvoyé vers l'écran React.
    get listing_administratio_tva_path(year: 2025, structure_id: @structure.id, format: :xml)
    assert_no_match %r{/app/}, response.location.to_s
    # Le dépôt d'un extrait CODA rend son aperçu v1 (POST).
    post administratio_coda_imports_path, params: { cash_account_id: @import.cash_account_id, content: coda_extrait }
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
    html_avant = SpaController.html_path
    SpaController.html_path = file_fixture("spa.html")
    assert_no_difference -> { @hub.idea_notes.count } do
      post academio_ideas_path, params: { idea_note: { title: "" } }
    end
    assert_redirected_to academio_ideas_path
    refus = flash[:alert]
    assert_predicate refus, :present?
    follow_redirect! # la page v1 redirige à son tour vers React
    assert_redirected_to "/app/academy/idees"
    follow_redirect!
    assert_response :success
    meta = Nokogiri::HTML(response.body).at_css('meta[name="flash-alert"]')
    assert meta, "l'écran React reçoit le refus"
    assert_equal refus, meta["content"]
  ensure
    SpaController.html_path = html_avant
  end

  test "Administratio : la page TVA ne retient que ce que le hub connaît ; ses fichiers et ses gestes restent servis, un refus la traverse" do
    ailleurs = @other_hub.structures.create!(name: "Ailleurs ASBL")
    # Une structure d'un autre hub ne s'emporte pas (la structure par défaut du hub, jamais un 404 qui dirait qu'elle existe) ;
    # un onglet ou un filtre inconnu non plus.
    get administratio_tva_path(quarter: "2026-T3", exercice: 2026, structure_id: ailleurs.id, onglet: "inconnu", a_corriger: "oui")
    assert_redirected_to "/app/administratif/tva?exercice=2026&quarter=2026-T3&structure_id=#{@structure.id}"
    get administratio_tva_path(quarter: "n'importe quoi", exercice: 2026, onglet: "shop")
    assert_match %r{\A/app/administratif/tva\?exercice=2026&onglet=shop&quarter=\d{4}-T[1-4]&structure_id=#{@structure.id}\z}, response.location.sub(%r{\Ahttps?://[^/]+}, "")
    get administratio_tva_path(quarter: "2026-T3", exercice: "tous")
    assert_redirected_to "/app/administratif/tva?exercice=tous&quarter=2026-T3&structure_id=#{@structure.id}"

    # Un geste sur un élément d'un autre hub : 404, jamais une redirection ni un effet (une régularisation d'ailleurs).
    regularisation = @other_hub.vat_adjustments.create!(structure: ailleurs, year: 2026, quarter: 3, grid: "61", amount_cents: 100, reason: "Ailleurs")
    delete destroy_regularisation_administratio_tva_path(adjustment_id: regularisation.id, quarter: "2026-T3", structure_id: @structure.id)
    assert_response :not_found
    assert VatAdjustment.exists?(regularisation.id)

    # Le fichier Intervat reste servi (ici : refusé faute d'adresse, puis le refus traverse la redirection vers l'écran React).
    html_avant = SpaController.html_path
    SpaController.html_path = file_fixture("spa.html")
    get intervat_administratio_tva_path(quarter: "2026-T3", exercice: 2026, structure_id: @structure.id)
    assert_redirected_to administratio_tva_path(quarter: "2026-T3", structure_id: @structure.id)
    refus = flash[:alert]
    assert_predicate refus, :present?
    follow_redirect!
    assert_redirected_to "/app/administratif/tva?exercice=2026&quarter=2026-T3&structure_id=#{@structure.id}"
    follow_redirect!
    assert_response :success
    assert_equal refus, Nokogiri::HTML(response.body).at_css('meta[name="flash-alert"]')&.[]("content")
  ensure
    SpaController.html_path = html_avant if html_avant
  end

  private

  # Un import CODA du hub (une ligne), pour les adresses qui portent son id.
  def coda_import_pour(hub)
    banque = hub.cash_accounts.create!(name: "Banque Exemple", kind: "bank")
    CodaImport.import!(cash_account: banque, text: coda_extrait, filename: "exemple.cod", user: @user)
  end

  def coda_extrait
    coda_text([ { date: Date.new(2026, 10, 2), amount_cents: 10_00, name: "EXEMPLE", account: "BE68539007547034", communication: "x" } ])
  end

  # Le fil relais d'un inscrit d'une session Experience du hub courant (une proposition retenue, un·e formateur·rice).
  def relais_experience!(prenom)
    @activite_experience ||= begin
      jour = 1.year.from_now.to_date
      jour += (6 - jour.wday) % 7 # un samedi, comme les dates Experience
      creneau = @hub.experience_slots.create!(training_type: @slot.training_type, date: jour, start_time: "09:30", end_time: "15:30")
      formateur = @hub.contacts.create!(kind: "person", first_name: "Jean", last_name: "Greffeur", email: "jean@exemple.org")
      accord = @hub.experience_agreements.create!(body: "Art.")
      proposition = @hub.experience_proposals.new(experience_slot: creneau, experience_trainer: ExperienceTrainer.for_contact!(hub: @hub, contact: formateur),
                                                  title: "Greffer ses fruitiers", summary: "Une journée.", min_participants: 3, max_participants: 12,
                                                  price_euros: "60", billing_name: "Jean", billing_number: "BE01")
      proposition.accept_agreement!(accord)
      proposition.save!
      proposition.select!(by: @user)
    end
    contact = @hub.contacts.create!(kind: "person", first_name: prenom, last_name: "Inscrit·e", email: "#{prenom.downcase}@exemple.org")
    liste = @activite_experience.participant_list_root(creator: @user)
    participant = Recording.compose!(bucket: @activite_experience, creator: @user, parent: liste,
                                     recordable: Participant.new(contact: contact, status: "registered"), title: contact.display_name).recordable
    ExperienceRelay.for_participant(participant)
  end

  # --- Racines d'outil, 1/3 : Messages (message_boards#show, message_categories#index) ---------------------------
  # Les lignes « adresse exacte », « ?ancienne=1 / cadre Turbo / prise d'identité », « sans connexion » et « même hub,
  # non membre » viennent de `lignes_outils` (parcourue par les tests « Outils : … »). Ici : ce qui est propre au tableau.

  test "Racines : le tri, le filtre et la catégorie voyagent, bornés par la garde ; ce qui n'est pas valable ne voyage pas" do
    decor_projets
    MessageCategory.seed_defaults!(@projet)
    annonce = MessageCategory.where(bucket: @projet).ordered.first
    base = "/app/projets/#{@projet.id}/messages"
    get message_board_path(@tableau, sort: "latest_comment", q: "météo", category: annonce.id)
    assert_redirected_to "#{base}?#{{ categorie: annonce.id, q: "météo", tableau: @tableau.id, tri: "latest_comment" }.to_query}"
    get message_board_path(@tableau, sort: "alpha")
    assert_redirected_to "#{base}?#{{ tableau: @tableau.id, tri: "alpha" }.to_query}"
    # Le tri par défaut, un tri inconnu, un filtre vide : rien ne voyage.
    [ { sort: "newest" }, { sort: "n-importe-quoi" }, { q: "   " } ].each do |params|
      get message_board_path(@tableau, **params)
      assert_redirected_to "#{base}?tableau=#{@tableau.id}", params.inspect
    end
    # Une catégorie d'un AUTRE projet n'est pas celle de ce tableau : elle ne voyage pas (le tableau React ne la connaît pas).
    autre = Project.create!(hub: @hub, name: "Potager", kind: "circle", creator: @user)
    autre.project_memberships.create!(user: @user)
    MessageCategory.seed_defaults!(autre)
    get message_board_path(@tableau, category: MessageCategory.where(bucket: autre).first.id, projet: autre.id)
    assert_redirected_to "#{base}?tableau=#{@tableau.id}"
  end

  test "Racines : un second tableau de messages est lu par l'écran React (`tableau`), l'écran des catégories est celui du tableau" do
    decor_projets
    second = @projet.install_tool!(kind: "message_board", name: "Annonces bis", creator: @user).root_recording
    get message_board_path(second)
    assert_redirected_to "/app/projets/#{@projet.id}/messages?tableau=#{second.id}"
    get message_board_categories_path(second)
    assert_redirected_to "/app/projets/#{@projet.id}/messages/categories?tableau=#{second.id}"
  end

  test "Racines : le formulaire v1 des catégories finit sur l'écran React, avec son message" do
    decor_projets
    html_avant = SpaController.html_path
    SpaController.html_path = file_fixture("spa.html")
    post message_board_categories_path(@tableau), params: { message_category: { name: "Chantier", emoji: "🛠️" } }
    assert_redirected_to message_board_categories_path(@tableau)
    assert_equal I18n.t("flash.message_categories.created"), flash[:notice]
    follow_redirect!
    assert_redirected_to "/app/projets/#{@projet.id}/messages/categories?tableau=#{@tableau.id}"
    follow_redirect!
    assert_response :success
    assert_equal I18n.t("flash.message_categories.created"), Nokogiri::HTML(response.body).at_css('meta[name="flash-notice"]')["content"]
  ensure
    SpaController.html_path = html_avant
  end

  test "Racines : Messages : un élément d'un autre hub, ou inconnu, reste un 404 sans Location (vrais enregistrements)" do
    decor_projets
    ailleurs = Project.create!(hub: @other_hub, name: "Ailleurs", kind: "circle", creator: @user)
    tableau = ailleurs.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    [ message_board_path(tableau), message_board_categories_path(tableau), message_board_path(id: 0), message_board_categories_path(message_board_id: 0),
      message_board_path(tableau, ancienne: 1), message_board_categories_path(tableau, ancienne: 1) ].each do |chemin|
      get chemin
      assert_response :not_found, chemin
      assert_nil response.headers["Location"], "#{chemin} : un 404 ne dit pas que l'élément existe"
    end
  end

  test "Racines : Messages : une session Academy, un gabarit et un outil éteint gardent leur page v1" do
    decor_projets
    session = Project.create!(hub: @hub, name: "Session de taille", kind: "academy", creator: @user)
    session.project_memberships.create!(user: @user)
    tableau_a = session.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    modele = Project.create!(hub: @hub, name: "Modèle verger", kind: "circle", creator: @user, is_template: true)
    modele.project_memberships.create!(user: @user)
    tableau_m = modele.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    [ message_board_path(tableau_a), message_board_categories_path(tableau_a), message_board_path(tableau_m), message_board_categories_path(tableau_m) ].each do |chemin|
      get chemin
      assert_response :success, chemin
    end
    @projet.tools.find_by!(kind: "message_board").update!(enabled: false)
    [ message_board_path(@tableau), message_board_categories_path(@tableau) ].each do |chemin|
      get chemin
      assert_response :success, "#{chemin} : un outil éteint n'a pas d'onglet React"
    end
  end

  test "Racines : la page v1 de Messages garde ses liens dans la v1 quand elle est demandée en ?ancienne=1" do
    decor_projets
    get message_board_path(@tableau, ancienne: 1, sort: "alpha", q: "météo")
    assert_response :success
    assert_select "[data-testid=mb-sort-latest_comment][href*=?]", "ancienne=1"
    assert_select "[data-testid=mb-filter-clear][href*=?]", "ancienne=1"
    assert_select "[data-testid=mb-cat-all][href*=?]", "ancienne=1"
    assert_select "[data-testid=mb-edit-categories][href*=?]", "ancienne=1"
    assert_select "form input[type=hidden][name=ancienne][value='1']"
  end

  # --- Racines d'outil, 2/3 : Tâches (todosets#show) ------------------------------------------------------------------
  # Les lignes « adresse exacte », « ?ancienne=1 / cadre Turbo / prise d'identité », « sans connexion » et « même hub,
  # non membre » viennent de `lignes_outils`. Ici : ce qui est propre au todoset.

  test "Racines : Tâches : le filtre voyage, nettoyé par la garde ; les états de vue de la v1 ne voyagent pas" do
    decor_projets
    base = "/app/projets/#{@projet.id}/taches"
    get todoset_path(@todoset, q: "  paillage ")
    assert_redirected_to "#{base}?q=paillage"
    get todoset_path(@todoset, q: "Hiver", completed: [ @liste.id ], display: "cards", completed_lists: "1")
    assert_redirected_to "#{base}?q=Hiver"
    [ { q: "   " }, { q: [ "x" ] }, {} ].each do |params|
      get todoset_path(@todoset, **params)
      assert_redirected_to base, params.inspect
    end
    # `projet` vient du recording, jamais de la requête.
    autre = Project.create!(hub: @hub, name: "Potager", kind: "circle", creator: @user)
    autre.project_memberships.create!(user: @user)
    get todoset_path(@todoset, projet: autre.id)
    assert_redirected_to base
  end

  test "Racines : Tâches : un second outil Tâches, une session Academy, un gabarit et un outil éteint gardent leur page v1" do
    decor_projets
    second = @projet.install_tool!(kind: "todoset", name: "Chantier", creator: @user).root_recording
    session = Project.create!(hub: @hub, name: "Session de taille", kind: "academy", creator: @user)
    session.project_memberships.create!(user: @user)
    todoset_a = session.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    modele = Project.create!(hub: @hub, name: "Modèle verger", kind: "circle", creator: @user, is_template: true)
    modele.project_memberships.create!(user: @user)
    todoset_m = modele.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    [ todoset_path(second), todoset_path(todoset_a), todoset_path(todoset_m) ].each do |chemin|
      get chemin
      assert_response :success, chemin
    end
    @projet.tools.find_by!(kind: "todoset", root_recording_id: @todoset.id).update!(enabled: false)
    get todoset_path(@todoset)
    assert_response :success, "un outil éteint n'a pas d'écran React"
  end

  test "Racines : Tâches : un todoset d'un autre hub, ou inconnu, reste un 404 sans Location (vrais enregistrements)" do
    decor_projets
    ailleurs = Project.create!(hub: @other_hub, name: "Ailleurs", kind: "circle", creator: @user)
    todoset = ailleurs.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    [ todoset_path(todoset), todoset_path(id: 0), todoset_path(todoset, ancienne: 1) ].each do |chemin|
      get chemin
      assert_response :not_found, chemin
      assert_nil response.headers["Location"], "#{chemin} : un 404 ne dit pas que l'élément existe"
    end
  end

  test "Racines : Tâches : un geste groupé de la v1 finit sur l'écran React, avec son message" do
    decor_projets
    html_avant = SpaController.html_path
    SpaController.html_path = file_fixture("spa.html")
    post bulk_todoset_todos_path(@todoset), params: { bulk_action: "archive", ids: [ @tache.id ] }
    assert_redirected_to todoset_path(@todoset)
    assert_equal "archived", @tache.reload.status
    notice = flash[:notice]
    assert notice.present?
    follow_redirect!
    assert_redirected_to "/app/projets/#{@projet.id}/taches"
    follow_redirect!
    assert_response :success
    assert_equal notice, Nokogiri::HTML(response.body).at_css('meta[name="flash-notice"]')["content"]
  ensure
    SpaController.html_path = html_avant
  end

  test "Racines : Tâches : la page v1 garde ses liens et son filtre dans la v1 quand elle est demandée en ?ancienne=1" do
    decor_projets
    get todoset_path(@todoset, ancienne: 1, q: "Bêcher")
    assert_response :success
    assert_select "form input[type=hidden][name=ancienne][value='1']"
    assert_select "[data-testid=todolist-menu-edit][href*=?]", "ancienne=1"
  end

  # --- Racines d'outil, 3/3 : Docs (vaults#show) ---------------------------------------------------------------------
  # Les lignes « adresse exacte », « ?ancienne=1 / cadre Turbo / prise d'identité », « sans connexion » et « même hub,
  # non membre » viennent de `lignes_outils`. Ici : ce qui est propre au coffre et à ses dossiers.

  test "Racines : Docs : tri, type et extension voyagent, bornés par la garde ; défaut, inconnu et forgé ne voyagent pas" do
    decor_projets
    base = "/app/projets/#{@projet.id}/documents/#{@coffre.id}"
    get vault_path(@coffre, sort: "manual", type: "uploads", file_type: "PDF")
    assert_redirected_to "#{base}?#{{ fichier: "pdf", tri: "manuel", type: "fichiers" }.to_query}"
    get vault_path(@coffre, sort: "name", type: "folders")
    assert_redirected_to "#{base}?#{{ tri: "nom", type: "dossiers" }.to_query}"
    get vault_path(@coffre, sort: "recent", type: "cloud_links")
    assert_redirected_to "#{base}?#{{ tri: "recents", type: "liens" }.to_query}"
    get vault_path(@coffre, type: "documents")
    assert_redirected_to "#{base}?type=documents"
    # Le tri par défaut, un tri ou un type inconnu, une extension qui n'en est pas, un tableau forgé : rien ne voyage.
    [ { sort: "kind" }, { sort: "n-importe-quoi" }, { type: "autre" }, { file_type: "../etc" }, { file_type: [ "pdf" ] }, { q: "plan" } ].each do |params|
      get vault_path(@coffre, **params)
      assert_redirected_to base, params.inspect
    end
  end

  test "Racines : Docs : un dossier du coffre mène à son écran React, `projet` celui du recording" do
    decor_projets
    dossier = Recording.compose!(bucket: @projet, creator: @user, parent: @coffre, recordable: Vault.new, title: "Plans")
    autre = Project.create!(hub: @hub, name: "Potager", kind: "circle", creator: @user)
    autre.project_memberships.create!(user: @user)
    get vault_path(dossier, projet: autre.id)
    assert_redirected_to "/app/projets/#{@projet.id}/documents/#{dossier.id}"
  end

  test "Racines : Docs : un dossier à la corbeille, une session Academy, un gabarit et un outil éteint gardent leur page v1" do
    decor_projets
    corbeille = Recording.compose!(bucket: @projet, creator: @user, parent: @coffre, recordable: Vault.new, title: "Vieux plans")
    corbeille.update!(status: "trashed")
    session = Project.create!(hub: @hub, name: "Session de taille", kind: "academy", creator: @user)
    session.project_memberships.create!(user: @user)
    coffre_a = session.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    modele = Project.create!(hub: @hub, name: "Modèle verger", kind: "circle", creator: @user, is_template: true)
    modele.project_memberships.create!(user: @user)
    coffre_m = modele.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    [ coffre_a, coffre_m ].each do |coffre|
      get vault_path(coffre)
      assert_response :success, coffre.bucket.name
    end
    @projet.tools.find_by!(kind: "vault").update!(enabled: false)
    get vault_path(@coffre)
    assert_response :success, "un outil éteint n'a pas d'écran React"
  end

  test "Racines : Docs : un coffre d'un autre hub, ou inconnu, reste un 404 sans Location (vrais enregistrements)" do
    decor_projets
    ailleurs = Project.create!(hub: @other_hub, name: "Ailleurs", kind: "circle", creator: @user)
    coffre = ailleurs.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    [ vault_path(coffre), vault_path(id: 0), vault_path(coffre, ancienne: 1) ].each do |chemin|
      get chemin
      assert_response :not_found, chemin
      assert_nil response.headers["Location"], "#{chemin} : un 404 ne dit pas que l'élément existe"
    end
  end

  test "Racines : Docs : « Télécharger ce dossier » reste servi et ramène à l'écran React, avec son message" do
    decor_projets
    html_avant = SpaController.html_path
    SpaController.html_path = file_fixture("spa.html")
    assert_enqueued_with(job: VaultZipJob) { get download_vault_path(@coffre) }
    assert_redirected_to vault_path(@coffre)
    notice = flash[:notice]
    assert notice.present?
    follow_redirect!
    assert_redirected_to "/app/projets/#{@projet.id}/documents/#{@coffre.id}"
    follow_redirect!
    assert_response :success
    assert_equal notice, Nokogiri::HTML(response.body).at_css('meta[name="flash-notice"]')["content"]
  ensure
    SpaController.html_path = html_avant
  end

  test "Racines : Docs : la page v1 et ses gestes gardent la v1 quand elle est demandée en ?ancienne=1" do
    decor_projets
    get vault_path(@coffre, ancienne: 1, sort: "name", q: "plan")
    assert_response :success
    assert_select "[data-testid=vault-filter][href*=?]", "ancienne=1"
    assert_select "[data-testid=vault-filter-q-clear][href*=?]", "ancienne=1"
    assert_select "[data-testid=vault-download-folder][href*=?]", "ancienne=1"
    assert_select "[data-testid=vault-folder-form] input[type=hidden][name=ancienne][value='1']"
    # Un geste de la page v1 (nouveau dossier) y revient.
    post vault_folders_path(@coffre), params: { ancienne: 1, folder: { title: "Plans" } }
    assert_redirected_to vault_path(@coffre, ancienne: 1)
    post vault_folders_path(@coffre), params: { folder: { title: "Plans 2" } }
    assert_redirected_to vault_path(@coffre)
  end
end
