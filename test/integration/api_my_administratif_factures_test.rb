require "test_helper"

# v2 : les factures de vente d'Administratif en API pour l'écran React
# (`/api/v1/my/administratif/factures`), jumelles de l'écran v1
# `/administratio/invoices`. Le tableau (onglets, recherche, totaux, notes de
# crédit retranchées, colonnes de la personne), la fiche, le brouillon, la
# cellule (brouillon seulement), les gestes d'argent (émettre, envoyer,
# « marquer comme envoyée », note de crédit, supprimer) qui ne passent que par
# l'écran et sont refusés en prise d'identité, la facture émise immuable, le
# message des factures par courriel, la garde (grant `administratio`) et
# l'isolation entre hubs. La numérotation et la TVA restent celles du modèle.
class ApiMyAdministratifFacturesTest < ActionDispatch::IntegrationTest
  FACTURES = "/api/v1/my/administratif/factures".freeze
  MODELES = "/api/v1/my/administratif/modeles-factures".freeze
  MEME_ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @asbl = structures(:semisto_asbl)
    @asbl.update!(iban: "BE68 5390 0754 7034", address: "Rue de la Forêt 1\n5530 Yvoir", next_invoice_number: 39)
    @client = @hub.contacts.create!(kind: "organisation", organisation_name: "Atelier Vert SRL", email: "compta@exemple.org",
                                    vat_number: "BE 0428.643.097", street: "Rue des Saules 4", postal_code: "4000", city: "Liège")
  end

  def json = response.parsed_body

  def ecrire(verbe, url, corps = {})
    public_send(verbe, url, params: corps, as: :json, headers: MEME_ORIGINE)
    response.parsed_body
  end

  def brouillon(titre = "Formation taille fruitière", contact: @client, hub: @hub, structure: @asbl)
    facture = hub.sales_invoices.new(structure: structure, contact: contact, title: titre)
    facture.lines.build(description: "Journée de formation", quantity: 2, unit_price_cents: 15_000, vat_rate: "21")
    facture.save!
    facture
  end

  def emise(titre = "Atelier greffe")
    facture = brouillon(titre)
    facture.issue!(@user)
    facture
  end

  test "sans le grant administratio : 403 partout, rien d'écrit" do
    facture = brouillon
    InterfaceGrant.where(user: @user, interface: "administratio").delete_all
    [ FACTURES, "#{FACTURES}/#{facture.id}", "#{FACTURES}/formulaire", MODELES ].each do |url|
      get url
      assert_response :forbidden, url
    end
    ecrire(:post, "#{FACTURES}/#{facture.id}/emettre")
    assert_response :forbidden
    ecrire(:delete, "#{FACTURES}/#{facture.id}")
    assert_response :forbidden
    assert facture.reload.draft?
    assert @hub.sales_invoices.exists?(facture.id)
  end

  test "le tableau : onglets comptés, totaux (une note de crédit se retranche), colonnes de la personne, recherche" do
    brouillon("Plan de verger")
    atelier = emise("Atelier greffe")
    note = atelier.build_credit_note(@user)
    note.save!
    note.issue!(@user)

    get FACTURES
    assert_response :success
    corps = json["administratif_factures"]
    assert_equal "sales_invoices", corps["colonnes"]["table"]
    assert_includes corps["colonnes"]["requises"], "title"
    assert_equal [ nil, "draft", "issued" ], corps["onglets"].map { _1["cle"] }
    assert_equal [ 3, 1, 2 ], corps["onglets"].map { _1["nombre"] }
    assert_equal 3, corps["total"]
    # 363 € (facture) - 363 € (note de crédit) : les émises s'annulent.
    assert_equal 0, corps["totaux"]["emis_ttc_cents"]
    assert_equal 36_300, corps["totaux"]["ttc_cents"]
    credit = corps["lignes"].find { _1["kind"] == "credit_note" }
    assert_equal(-36_300, credit["signed_total_incl_vat_cents"])
    assert corps["barre"].present?

    get FACTURES, params: { status: "draft" }
    assert_equal [ "Plan de verger" ], json["administratif_factures"]["lignes"].map { _1["title"] }
    assert_equal [ nil, "draft", "issued" ], json["administratif_factures"]["onglets"].map { _1["cle"] }

    get FACTURES, params: { q: "atelier vert" }
    assert_equal 3, json["administratif_factures"]["lignes"].size
    get FACTURES, params: { q: "introuvable" }
    assert_empty json["administratif_factures"]["lignes"]
    assert_not json["administratif_factures"]["aucune"]
  end

  # Règle portée de la v1 (`administratio_tableau_factures_test.rb`) : toutes les factures sans pagination
  # (55 lignes), le total en pied (55 x 12,10 = 665,50) et les colonnes dans l'ordre du tableau.
  test "une facture rattachée à un pôle : le tableau et la fiche nomment le pôle (son libellé)" do
    pole = @hub.poles.create!(label: "Design Labs", canonical_key: "design", position: 0, enabled: true)
    facture = brouillon
    facture.update!(pole: pole)
    get FACTURES
    assert_response :success
    ligne = json["administratif_factures"]["lignes"].find { _1["id"] == facture.id }
    assert_equal({ "id" => pole.id, "name" => "Design Labs" }, ligne["pole"])
    get "#{FACTURES}/#{facture.id}"
    assert_response :success
    assert_includes response.body, "Design Labs"
  end

  test "le tableau : 55 factures sans pagination, total en pied, colonnes dans l'ordre de la table" do
    55.times do |i|
      facture = @hub.sales_invoices.new(structure: @asbl, contact: @client, title: "Facture #{i}")
      facture.lines.build(description: "Journée", quantity: 1, unit_price_cents: 10_00, vat_rate: "21")
      facture.save!
    end
    get FACTURES
    corps = json["administratif_factures"]
    assert_equal [ 55, 55, false ], [ corps["lignes"].size, corps["total"], corps["tronque"] ]
    assert_equal 665_50, corps["totaux"]["ttc_cents"]
    assert_equal Administratio::TableColumns::TABLES["sales_invoices"][:columns], corps["colonnes"]["ordre"]
  end

  test "la fiche : lignes, client figé, gestes permis, valeurs du formulaire ; un brouillon dit ce qui bloque l'émission" do
    facture = brouillon
    get "#{FACTURES}/#{facture.id}"
    assert_response :success
    f = json["facture"]
    assert_equal "draft", f["status"]
    assert f["actions"]["update"]
    assert f["actions"]["issue"]
    assert_not f["actions"]["credit_note"]
    assert_equal "Formation taille fruitière", f["valeurs"]["title"]
    assert_equal({ "kind" => "item", "description" => "Journée de formation", "quantity" => "2", "unit_price_euros" => "150,00", "vat_rate" => "21" },
                 f["valeurs"]["lignes"].first.slice("kind", "description", "quantity", "unit_price_euros", "vat_rate"))
    assert_equal @client.id, f["acheteur"]["id"]
    assert f["acheteur"]["adresse_complete"]

    sans_client = brouillon("Sans client", contact: nil)
    get "#{FACTURES}/#{sans_client.id}"
    assert_includes json["facture"]["issue_blocker_codes"], "no_client"
    assert_not json["facture"]["actions"]["issue"]

    # Règles portées de la v1 : chaque ligne enregistrée porte son id (le formulaire le renvoie pour modifier ou
    # retirer), l'adresse n'est exigée que d'un client avec n° de TVA, un particulier s'émet sans adresse.
    get "#{FACTURES}/#{facture.id}"
    assert_equal facture.ordered_lines.map(&:id), json["facture"]["valeurs"]["lignes"].map { _1["id"] }
    sans_adresse = @hub.contacts.create!(kind: "organisation", organisation_name: "Sans Adresse SRL", vat_number: "BE 0428.643.097")
    get "#{FACTURES}/#{brouillon("Sans adresse", contact: sans_adresse).id}"
    assert_includes json["facture"]["issue_blocker_codes"], "no_address"
    particulier = @hub.contacts.create!(kind: "person", first_name: "Florence", last_name: "Exemple", email: "florence@exemple.org")
    get "#{FACTURES}/#{brouillon("Particulier", contact: particulier).id}"
    assert_not_includes json["facture"]["issue_blocker_codes"], "no_address"
  end

  test "émettre prend le numéro de la suite de la structure et crée la recette ; une émise est figée (cellule, modification, suppression)" do
    facture = brouillon
    ecrire(:post, "#{FACTURES}/#{facture.id}/emettre")
    assert_response :success
    facture.reload
    assert_equal 39, facture.number
    assert facture.issued?
    assert facture.revenue
    assert_equal 40, @asbl.reload.next_invoice_number

    get "#{FACTURES}/#{facture.id}"
    assert json["facture"]["actions"]["credit_note"]
    assert_not json["facture"]["actions"]["update"]

    ecrire(:patch, "#{FACTURES}/#{facture.id}/champ", field: "title", value: "Autre objet")
    assert_response :unprocessable_content
    assert_equal "issued_invoice_frozen", json.dig("error", "code")
    ecrire(:patch, "#{FACTURES}/#{facture.id}", title: "Autre objet")
    assert_response :unprocessable_content
    assert_equal "issued_invoice_frozen", json.dig("error", "code")
    ecrire(:delete, "#{FACTURES}/#{facture.id}")
    assert_response :unprocessable_content
    assert_equal "Formation taille fruitière", facture.reload.title
    assert @hub.sales_invoices.exists?(facture.id)
  end

  test "un brouillon sans client ne s'émet pas : refus nommé, aucun numéro pris" do
    sans_client = brouillon("Sans client", contact: nil)
    ecrire(:post, "#{FACTURES}/#{sans_client.id}/emettre")
    assert_response :unprocessable_content
    assert_equal "not_issuable", json.dig("error", "code")
    assert_includes json.dig("error", "blockers"), "no_client"
    assert_nil sans_client.reload.number
    assert_equal 39, @asbl.reload.next_invoice_number
  end

  test "écrire un brouillon (lignes, séparateur, prix TVAC) puis le corriger ; un prix illisible est refusé, jamais lu 0" do
    ecrire(:post, FACTURES, title: "Conception du jardin", structure_id: @asbl.id, contact_id: @client.id, prices_include_vat: true,
                            lines: [ { kind: "section", description: "Plantation", position: 0 },
                                     { kind: "item", description: "Plants", quantity: "3", unit_price_euros: "10,00", vat_rate: "6", position: 1 } ])
    assert_response :created
    id = json.dig("sales_invoice", "id")
    facture = @hub.sales_invoices.find(id)
    assert facture.draft?
    assert_equal 3_000, facture.total_incl_vat_cents
    assert_equal %w[section item], facture.ordered_lines.map(&:kind)

    # Prix TVAC (règle du banc v1) : trois kits à 49 € font 147,00 € TVAC, soit 121,49 € HTVA.
    ecrire(:post, FACTURES, title: "Kits de cartes", structure_id: @asbl.id, contact_id: @client.id, prices_include_vat: true,
                            lines: [ { kind: "item", description: "Kit de cartes", quantity: "3", unit_price_euros: "49", vat_rate: "21", position: 0 } ])
    assert_response :created
    kits = @hub.sales_invoices.find(json.dig("sales_invoice", "id"))
    assert kits.prices_include_vat?
    assert_equal [ 14_700, 12_149 ], [ kits.total_incl_vat_cents, kits.amount_excl_vat_cents ]

    ecrire(:post, FACTURES, title: "Prix faux", structure_id: @asbl.id, lines: [ { kind: "item", description: "X", quantity: "1", unit_price_euros: "douze", vat_rate: "21" } ])
    assert_response :unprocessable_content
    assert_equal "montant_illisible", json.dig("error", "code")

    ecrire(:patch, "#{FACTURES}/#{id}", title: "Conception corrigée")
    assert_response :success
    assert_equal "Conception corrigée", facture.reload.title
  end

  test "la cellule : l'objet et l'échéance d'un brouillon, rien d'autre ; une date illisible est refusée" do
    facture = brouillon
    ecrire(:patch, "#{FACTURES}/#{facture.id}/champ", field: "title", value: "Verger de Namur")
    assert_response :success
    assert_equal "Verger de Namur", json.dig("ligne", "title")
    ecrire(:patch, "#{FACTURES}/#{facture.id}/champ", field: "due_date", value: "2026-12-31")
    assert_response :success
    assert_equal Date.new(2026, 12, 31), facture.reload.due_date
    ecrire(:patch, "#{FACTURES}/#{facture.id}/champ", field: "due_date", value: "pas une date")
    assert_response :unprocessable_content
    assert_equal "due_date", json.dig("error", "field")
    ecrire(:patch, "#{FACTURES}/#{facture.id}/champ", field: "total_incl_vat_cents", value: "1")
    assert_response :unprocessable_content
    ecrire(:patch, "#{FACTURES}/#{facture.id}/champ", field: "title", value: "")
    assert_response :unprocessable_content
    assert_equal "Verger de Namur", facture.reload.title
  end

  test "une note de crédit corrige une émise ; elle ne se duplique pas ; seule une émise se crédite" do
    facture = emise
    ecrire(:post, "#{FACTURES}/#{facture.id}/note-de-credit")
    assert_response :created
    note = @hub.sales_invoices.find(json.dig("sales_invoice", "id"))
    assert note.credit_note?
    assert note.draft?
    assert_equal facture.id, note.credited_invoice_id

    # Liens croisés de la v1 : la note nomme la facture créditée, la facture liste ses notes, une note ne se crédite pas.
    get "#{FACTURES}/#{note.id}"
    assert_equal [ facture.id, facture.label ], json["facture"]["credited_invoice"].values_at("id", "label")
    assert_not json["facture"]["actions"]["credit_note"]
    note.issue!(@user)
    get "#{FACTURES}/#{facture.id}"
    assert_equal [ note.reload.label ], json["facture"]["credit_notes"].map { _1["label"] }
    assert json["facture"]["actions"]["credit_note"]

    ecrire(:post, "#{FACTURES}/#{note.id}/dupliquer")
    assert_response :unprocessable_content
    assert_equal "not_duplicable", json.dig("error", "code")

    ecrire(:post, "#{FACTURES}/#{brouillon.id}/note-de-credit")
    assert_response :unprocessable_content
    assert_equal "not_creditable", json.dig("error", "code")

    ecrire(:post, "#{FACTURES}/#{facture.id}/dupliquer")
    assert_response :created
    assert @hub.sales_invoices.find(json.dig("sales_invoice", "id")).draft?
  end

  test "« Marquer comme envoyée » : la date, le retrait, jamais pour un brouillon ; l'envoi par My Semisto est refusé sans coordonnées" do
    brouille = brouillon
    ecrire(:post, "#{FACTURES}/#{brouille.id}/marquer-envoyee")
    assert_response :unprocessable_content
    assert_equal "invoice_not_issued", json.dig("error", "code")

    facture = emise
    ecrire(:post, "#{FACTURES}/#{facture.id}/marquer-envoyee", sent_on: Date.current.iso8601)
    assert_response :success
    facture.reload
    assert facture.sent?
    assert_equal "manual", facture.delivery_channel
    assert_equal @user, facture.sent_by

    ecrire(:post, "#{FACTURES}/#{facture.id}/marquer-envoyee", sent_on: (Date.current + 3).iso8601)
    assert_response :unprocessable_content
    assert_equal "invalid_date", json.dig("error", "code")

    ecrire(:post, "#{FACTURES}/#{facture.id}/demarquer-envoyee")
    assert_response :success
    assert_not facture.reload.sent?
  end

  test "un particulier reçoit sa facture par courriel depuis My Semisto ; sans courriel, l'envoi est refusé en clair" do
    particulier = @hub.contacts.create!(kind: "person", first_name: "Camille", last_name: "Exemple", email: "camille@exemple.org")
    facture = brouillon("Atelier particulier", contact: particulier)
    facture.issue!(@user)
    get "#{FACTURES}/#{facture.id}"
    assert json["facture"]["direct_email"]
    assert_difference -> { ActionMailer::Base.deliveries.size }, 1 do
      ecrire(:post, "#{FACTURES}/#{facture.id}/envoyer")
    end
    assert_response :success
    assert_equal "email", facture.reload.delivery_channel

    sans_adresse = @hub.contacts.create!(kind: "person", first_name: "Noa", last_name: "Exemple")
    autre = brouillon("Sans courriel", contact: sans_adresse)
    autre.issue!(@user)
    assert_no_difference -> { ActionMailer::Base.deliveries.size } do
      ecrire(:post, "#{FACTURES}/#{autre.id}/envoyer")
    end
    assert_response :unprocessable_content
    assert_equal "not_sendable", json.dig("error", "code")
  end

  test "sans clés Recommand, l'envoi est refusé et la fiche dit pourquoi (la raison, en clair)" do
    facture = emise
    get "#{FACTURES}/#{facture.id}"
    assert_includes json["facture"]["send_blocker_codes"], "not_configured"
    assert_includes json.dig("facture", "send_blockers").join, "Recommand n'est pas configuré"
    ecrire(:post, "#{FACTURES}/#{facture.id}/envoyer")
    assert_response :unprocessable_content
    assert_equal "not_sendable", json.dig("error", "code")
  end

  test "les gestes d'argent ne passent que par l'écran : un jeton (même administratio) lit mais n'écrit pas" do
    facture = brouillon
    token = ApiToken.create!(user: @user, hub: @hub, name: "admin", scopes: %w[administratio])
    bearer = { "Authorization" => "Bearer #{token.raw_token}" }
    get FACTURES, headers: bearer
    assert_response :success
    get "#{FACTURES}/#{facture.id}", headers: bearer
    assert_response :success

    [ [ :post, FACTURES ], [ :post, "#{FACTURES}/#{facture.id}/emettre" ], [ :patch, "#{FACTURES}/#{facture.id}" ],
      [ :patch, "#{FACTURES}/#{facture.id}/champ" ], [ :delete, "#{FACTURES}/#{facture.id}" ], [ :post, "#{FACTURES}/#{facture.id}/envoyer" ],
      [ :post, "#{FACTURES}/#{facture.id}/dupliquer" ] ].each do |verbe, url|
      public_send(verbe, url, params: { title: "X", field: "title", value: "Y" }, as: :json, headers: bearer)
      assert_response :forbidden, "#{verbe} #{url}"
      assert_equal "screen_only", json.dig("error", "code")
    end
    ecrire(:put, MODELES, structure_id: @asbl.id, subject: "X", body: "<p>Y</p>")
    assert facture.reload.draft?
    assert_nil facture.number
    assert @hub.sales_invoices.exists?(facture.id)

    put MODELES, params: { structure_id: @asbl.id, subject: "X", body: "<p>Y</p>" }, as: :json, headers: bearer
    assert_response :forbidden
    assert_equal "screen_only", json.dig("error", "code")
  end

  test "pendant une prise d'identité : la lecture reste, tout geste d'argent est refusé (403 impersonation_refused)" do
    facture = brouillon
    superadmin = users(:two)
    superadmin.update!(superadmin: true)
    @hub.memberships.find_or_create_by!(user: superadmin) { |m| m.role = "admin" }
    InterfaceGrant.find_or_create_by!(user: @user, interface: "administratio", hub: @hub)
    sign_in_as superadmin
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: @user.id, hub_id: @hub.id }
    assert ImpersonationSession.order(:id).last

    get "#{FACTURES}/#{facture.id}"
    assert_response :success
    [ [ :post, "#{FACTURES}/#{facture.id}/emettre" ], [ :delete, "#{FACTURES}/#{facture.id}" ], [ :post, FACTURES ],
      [ :post, "#{FACTURES}/#{facture.id}/envoyer" ], [ :patch, "#{FACTURES}/#{facture.id}/champ" ] ].each do |verbe, url|
      public_send(verbe, url, params: { title: "X", field: "title", value: "Y" }, as: :json, headers: MEME_ORIGINE)
      assert_response :forbidden, "#{verbe} #{url}"
      assert_equal "impersonation_refused", json.dig("error", "code")
    end
    ecrire(:put, MODELES, structure_id: @asbl.id, subject: "X", body: "<p>Y</p>")
    assert_response :forbidden
    assert_equal "impersonation_refused", json.dig("error", "code")
    assert facture.reload.draft?
    assert_nil facture.number
  end

  test "isolation : une facture, un client, une structure ou un pôle d'un autre hub n'existe pas ici" do
    autre_hub = hubs(:catalunya)
    autre_structure = structures(:catalunya_default)
    autre_client = autre_hub.contacts.create!(kind: "organisation", organisation_name: "Voisin SRL")
    etrangere = brouillon("Chez le voisin", contact: autre_client, hub: autre_hub, structure: autre_structure)

    get FACTURES
    assert_not_includes json["administratif_factures"]["lignes"].map { _1["id"] }, etrangere.id
    get "#{FACTURES}/#{etrangere.id}"
    assert_response :not_found
    ecrire(:post, "#{FACTURES}/#{etrangere.id}/emettre")
    assert_response :not_found
    ecrire(:delete, "#{FACTURES}/#{etrangere.id}")
    assert_response :not_found
    get "#{FACTURES}/acheteurs/#{autre_client.id}"
    assert_response :not_found
    assert etrangere.reload.draft?

    # Un client d'un autre hub ne s'accroche pas au brouillon.
    ecrire(:post, FACTURES, title: "Piège", structure_id: @asbl.id, contact_id: autre_client.id, lines: [ { kind: "item", description: "X", quantity: "1", unit_price_euros: "1", vat_rate: "21" } ])
    assert_nil @hub.sales_invoices.find_by(title: "Piège")&.contact_id
  end

  test "le formulaire : structures, pôles, taux ; pré-rempli depuis une recette ou une facture dupliquée" do
    facture = emise
    get "#{FACTURES}/formulaire"
    assert_response :success
    f = json["formulaire"]
    assert_includes f["structures"].map { _1["cle"] }, @asbl.id.to_s
    assert_includes f["taux"].map { _1["cle"] }, "21"
    assert_equal 1, f["valeurs"]["lignes"].size

    get "#{FACTURES}/formulaire", params: { dupliquer: facture.id }
    assert_equal "Atelier greffe", json.dig("formulaire", "valeurs", "title")
    assert_equal @client.id.to_s, json.dig("formulaire", "valeurs", "contact_id")

    get "#{FACTURES}/formulaire", params: { recette: facture.revenue_id }
    assert_equal facture.revenue_id.to_s, json.dig("formulaire", "valeurs", "revenue_id")

    # La facture d'une recette existante part de ses montants (140,50 HTVA), jamais d'une recette d'un autre hub.
    recette = @hub.revenues.create!(name: "Inscription (exemple)", amount_excl_vat_cents: 14_050, vat_rate: "21", date: Date.new(2026, 10, 6),
                                    status: "received", received_at: Date.new(2026, 10, 6), contact: @client)
    get "#{FACTURES}/formulaire", params: { recette: recette.id }
    assert_equal "140,50", json.dig("formulaire", "valeurs", "lignes", 0, "unit_price_euros")
    ailleurs = hubs(:catalunya).revenues.create!(name: "Ailleurs (exemple)", amount_excl_vat_cents: 1_000, vat_rate: "21", date: Date.new(2026, 10, 6),
                                                 status: "received", received_at: Date.new(2026, 10, 6))
    get "#{FACTURES}/formulaire", params: { recette: ailleurs.id }
    assert_response :not_found
    etrangere = hubs(:catalunya).sales_invoices.create!(title: "Ailleurs (exemple)")
    get "#{FACTURES}/formulaire", params: { dupliquer: etrangere.id }
    assert_response :not_found
    note = facture.build_credit_note(@user)
    note.save!
    get "#{FACTURES}/formulaire", params: { dupliquer: note.id }
    assert_response :not_found, "une note de crédit ne se duplique pas"

    get "#{FACTURES}/acheteurs/#{@client.id}"
    assert_equal "Atelier Vert SRL", json.dig("acheteur", "nom")
    assert json.dig("acheteur", "adresse_complete")
  end

  test "émettre depuis une recette : le formulaire envoie ses lignes + from_revenue_id, une seule ligne, rattachée, au total de la recette" do
    recette = @hub.revenues.create!(name: "Atelier verger (exemple)", category: "Prestations de services", structure: @asbl, contact: @client,
                                    date: Date.new(2026, 3, 14), status: "received", vat_rate: "21", amount_excl_vat_cents: 50_000,
                                    vat_cents: 10_500, total_incl_vat_cents: 60_500, preserve_totals: true)
    ecrire(:post, FACTURES, from_revenue_id: recette.id, title: recette.name, structure_id: @asbl.id, contact_id: @client.id,
                            lines: [ { kind: "item", description: recette.name, quantity: "1", unit_price_euros: "500,00", vat_rate: "21", position: 0 } ])
    assert_response :created
    facture = @hub.sales_invoices.find(json.dig("sales_invoice", "id"))
    assert_equal recette.id, facture.revenue_id
    assert_equal 1, facture.lines.count
    assert_equal 60_500, facture.total_incl_vat_cents
    assert_equal recette.total_incl_vat_cents, facture.total_incl_vat_cents

    assert_no_difference -> { @hub.sales_invoices.count } do
      ecrire(:post, FACTURES, from_revenue_id: 0, title: "X", structure_id: @asbl.id)
    end
    assert_response :not_found
  end

  test "un refus de brouillon rend aussi `champs` (erreurs par attribut) pour que l'écran les rattache au champ fautif" do
    ecrire(:post, FACTURES, title: "Prix faux", structure_id: @asbl.id,
                            lines: [ { kind: "item", description: "X", quantity: "1", unit_price_euros: "douze", vat_rate: "21" } ])
    assert_response :unprocessable_content
    assert_equal "montant_illisible", json.dig("error", "code")
    cles = json.dig("error", "champs").keys
    assert cles.any? { |k| k.match?(/\Alines\.unit_price_(euros|cents)\z/) }, "champs : #{cles.inspect}"

    facture = brouillon
    ecrire(:patch, "#{FACTURES}/#{facture.id}", lines: [ { kind: "item", description: "Y", quantity: "1", unit_price_euros: "douze", vat_rate: "21" } ])
    assert_response :unprocessable_content
    assert json.dig("error", "champs").keys.any? { |k| k.match?(/\Alines\.unit_price_(euros|cents)\z/) }
  end

  test "issue! sur une instance périmée : un seul numéro, une seule recette (un double POST /emettre ne crée pas de trou)" do
    facture = brouillon
    perimee = SalesInvoice.find(facture.id)
    assert_difference -> { @hub.revenues.count }, 1 do
      facture.issue!(@user)
      assert_raises(SalesInvoice::NotIssuable) { perimee.issue!(@user) }
    end
    assert_equal 39, facture.reload.number
    assert_equal 40, @asbl.reload.next_invoice_number
  end

  test "deliver! deux fois depuis des instances qui ont vu le même état : un seul envoi" do
    particulier = @hub.contacts.create!(kind: "person", first_name: "Camille", last_name: "Exemple", email: "camille@exemple.org")
    facture = brouillon("Atelier particulier", contact: particulier)
    facture.issue!(@user)
    premiere = SalesInvoice.find(facture.id)
    seconde = SalesInvoice.find(facture.id)
    assert_difference -> { ActionMailer::Base.deliveries.size }, 1 do
      SalesInvoiceDelivery.new(premiere).deliver!(@user)
      assert_raises(SalesInvoiceDelivery::NotSendable) { SalesInvoiceDelivery.new(seconde).deliver!(@user) }
    end
    # « Renvoyer » voulu : l'instance a relu l'envoi, elle peut renvoyer.
    assert_difference -> { ActionMailer::Base.deliveries.size }, 1 do
      SalesInvoiceDelivery.new(SalesInvoice.find(facture.id)).deliver!(@user)
    end
  end

  test "les acomptes d'un client sont proposés avec leurs lignes prêtes à poser" do
    recette = @hub.revenues.create!(name: "Acompte conception (exemple)", category: "Prestations de services", structure: @asbl, contact: @client,
                                    date: Date.new(2026, 3, 14), status: "received", vat_rate: "21", amount_excl_vat_cents: 50_000,
                                    vat_cents: 10_500, total_incl_vat_cents: 60_500, preserve_totals: true)
    get "#{FACTURES}/acomptes", params: { contact_id: @client.id }
    assert_response :success
    assert_includes json["advances"].map { _1["id"] }, recette.id
    assert json["advances"].find { _1["id"] == recette.id }["lines"].all? { _1["kind"] == "advance" }
  end

  test "le message des factures : une ligne par structure et par pôle, écrire, aperçu, revenir au défaut" do
    pole = @hub.poles.create!(label: "Academy", canonical_key: "academy", position: 0, enabled: true)
    get MODELES
    assert_response :success
    corps = json["administratif_modeles_factures"]
    structure = corps["structures"].find { _1["id"] == @asbl.id }
    assert_nil structure["modele"]
    assert_equal [ pole.id ], structure["poles"].map { _1["id"] }
    assert corps["variables"].include?("numero")
    assert corps["defaut"]["subject"].present?

    ecrire(:put, MODELES, structure_id: @asbl.id, subject: "Facture {numero} · {structure}", body: "<p>Bonjour {client}</p>")
    assert_response :success
    assert_equal "Facture {numero} · {structure}", @hub.invoice_email_templates.find_by(structure: @asbl, pole: nil).subject

    get "#{MODELES}/modele", params: { structure_id: @asbl.id }
    assert json.dig("modele", "propre")
    assert_includes json.dig("modele", "apercu", "subject"), @asbl.name
    assert_includes json.dig("modele", "apercu", "html"), "Bonjour"

    get "#{MODELES}/modele", params: { structure_id: @asbl.id, pole_id: pole.id }
    assert_not json.dig("modele", "propre")
    assert_equal "Facture {numero} · {structure}", json.dig("modele", "subject"), "le pôle hérite du message de la structure"

    ecrire(:post, "#{MODELES}/apercu", structure_id: @asbl.id, subject: "Essai {document}", body: "<p>{type}</p>")
    assert_response :success
    assert_match(/Essai Facture/, json.dig("apercu", "subject"))

    ecrire(:put, MODELES, structure_id: @asbl.id, subject: "", body: "<p>x</p>")
    assert_response :unprocessable_content

    ecrire(:delete, MODELES, structure_id: @asbl.id)
    assert_response :no_content
    assert_nil @hub.invoice_email_templates.find_by(structure: @asbl, pole: nil)
  end

  test "le message d'une structure d'un autre hub : 404" do
    autre = structures(:catalunya_default)
    ecrire(:put, MODELES, structure_id: autre.id, subject: "X", body: "<p>Y</p>")
    assert_response :not_found
    get "#{MODELES}/modele", params: { structure_id: autre.id }
    assert_response :not_found
  end
end
