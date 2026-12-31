require "test_helper"

# v2 : les factures de vente d'Administratif en API pour l'écran React
# (`/api/v1/my/administration/invoices`), jumelles de l'écran v1
# `/administratio/invoices`. Le tableau (onglets, recherche, totaux, notes de
# crédit retranchées, colonnes de la personne), la fiche, le brouillon, la
# cellule (brouillon seulement), les gestes d'argent (émettre, envoyer,
# « marquer comme envoyée », note de crédit, supprimer) qui ne passent que par
# l'écran et sont refusés en prise d'identité, la facture émise immuable, le
# message des factures par courriel, la garde (grant `administratio`) et
# l'isolation entre hubs. La numérotation et la TVA restent celles du modèle.
class ApiMyAdministrationInvoicesTest < ActionDispatch::IntegrationTest
  INVOICES = "/api/v1/my/administration/invoices".freeze
  TEMPLATES = "/api/v1/my/administration/invoice-templates".freeze
  SAME_ORIGIN = { "Origin" => "http://www.example.com" }.freeze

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

  def write(verb, url, body = {})
    public_send(verb, url, params: body, as: :json, headers: SAME_ORIGIN)
    response.parsed_body
  end

  def draft_invoice(title = "Formation taille fruitière", contact: @client, hub: @hub, structure: @asbl)
    invoice = hub.sales_invoices.new(structure: structure, contact: contact, title: title)
    invoice.lines.build(description: "Journée de formation", quantity: 2, unit_price_cents: 15_000, vat_rate: "21")
    invoice.save!
    invoice
  end

  def issued(title = "Atelier greffe")
    invoice = draft_invoice(title)
    invoice.issue!(@user)
    invoice
  end

  test "sans le grant administratio : 403 partout, rien d'écrit" do
    invoice = draft_invoice
    InterfaceGrant.where(user: @user, interface: "administratio").delete_all
    [ INVOICES, "#{INVOICES}/#{invoice.id}", "#{INVOICES}/form", TEMPLATES ].each do |url|
      get url
      assert_response :forbidden, url
    end
    write(:post, "#{INVOICES}/#{invoice.id}/issue")
    assert_response :forbidden
    write(:delete, "#{INVOICES}/#{invoice.id}")
    assert_response :forbidden
    assert invoice.reload.draft?
    assert @hub.sales_invoices.exists?(invoice.id)
  end

  test "le tableau : onglets comptés, totaux (une note de crédit se retranche), colonnes de la personne, recherche" do
    draft_invoice("Plan de verger")
    workshop = issued("Atelier greffe")
    note = workshop.build_credit_note(@user)
    note.save!
    note.issue!(@user)

    get INVOICES
    assert_response :success
    body = json["administration_invoices"]
    assert_equal "sales_invoices", body["columns"]["table"]
    assert_includes body["columns"]["required"], "title"
    assert_equal [ nil, "draft", "issued" ], body["tabs"].map { _1["key"] }
    assert_equal [ 3, 1, 2 ], body["tabs"].map { _1["number"] }
    assert_equal 3, body["total"]
    # 363 € (facture) - 363 € (note de crédit) : les émises s'annulent.
    assert_equal 0, body["totals"]["issued_ttc_cents"]
    assert_equal 36_300, body["totals"]["ttc_cents"]
    credit = body["rows"].find { _1["kind"] == "credit_note" }
    assert_equal(-36_300, credit["signed_total_incl_vat_cents"])
    assert body["bar"].present?

    get INVOICES, params: { status: "draft" }
    assert_equal [ "Plan de verger" ], json["administration_invoices"]["rows"].map { _1["title"] }
    assert_equal [ nil, "draft", "issued" ], json["administration_invoices"]["tabs"].map { _1["key"] }

    get INVOICES, params: { q: "atelier vert" }
    assert_equal 3, json["administration_invoices"]["rows"].size
    get INVOICES, params: { q: "introuvable" }
    assert_empty json["administration_invoices"]["rows"]
    assert_not json["administration_invoices"]["none"]
  end

  # Règle portée de la v1 (`administratio_invoice_table_test.rb`) : toutes les factures sans pagination
  # (55 lignes), le total en pied (55 x 12,10 = 665,50) et les colonnes dans l'ordre du tableau.
  test "une facture rattachée à un pôle : le tableau et la fiche nomment le pôle (son libellé)" do
    pole = @hub.poles.create!(label: "Design Labs", canonical_key: "design", position: 0, enabled: true)
    invoice = draft_invoice
    invoice.update!(pole: pole)
    get INVOICES
    assert_response :success
    row = json["administration_invoices"]["rows"].find { _1["id"] == invoice.id }
    assert_equal({ "id" => pole.id, "name" => "Design Labs" }, row["pole"])
    get "#{INVOICES}/#{invoice.id}"
    assert_response :success
    assert_includes response.body, "Design Labs"
  end

  test "le tableau : 55 factures sans pagination, total en pied, colonnes dans l'ordre de la table" do
    55.times do |i|
      invoice = @hub.sales_invoices.new(structure: @asbl, contact: @client, title: "Facture #{i}")
      invoice.lines.build(description: "Journée", quantity: 1, unit_price_cents: 10_00, vat_rate: "21")
      invoice.save!
    end
    get INVOICES
    body = json["administration_invoices"]
    assert_equal [ 55, 55, false ], [ body["rows"].size, body["total"], body["truncated"] ]
    assert_equal 665_50, body["totals"]["ttc_cents"]
    assert_equal Administratio::TableColumns::TABLES["sales_invoices"][:columns], body["columns"]["order"]
  end

  test "la fiche : lignes, client figé, gestes permis, valeurs du formulaire ; un brouillon dit ce qui bloque l'émission" do
    invoice = draft_invoice
    get "#{INVOICES}/#{invoice.id}"
    assert_response :success
    f = json["invoice"]
    assert_equal "draft", f["status"]
    assert f["actions"]["update"]
    assert f["actions"]["issue"]
    assert_not f["actions"]["credit_note"]
    assert_equal "Formation taille fruitière", f["field_values"]["title"]
    assert_equal({ "kind" => "item", "description" => "Journée de formation", "quantity" => "2", "unit_price_euros" => "150,00", "vat_rate" => "21" },
                 f["field_values"]["rows"].first.slice("kind", "description", "quantity", "unit_price_euros", "vat_rate"))
    assert_equal @client.id, f["purchaser"]["id"]
    assert f["purchaser"]["complete_address"]

    without_client = draft_invoice("Sans client", contact: nil)
    get "#{INVOICES}/#{without_client.id}"
    assert_includes json["invoice"]["issue_blocker_codes"], "no_client"
    assert_not json["invoice"]["actions"]["issue"]

    # Règles portées de la v1 : chaque ligne enregistrée porte son id (le formulaire le renvoie pour modifier ou
    # retirer), l'adresse n'est exigée que d'un client avec n° de TVA, un particulier s'émet sans adresse.
    get "#{INVOICES}/#{invoice.id}"
    assert_equal invoice.ordered_lines.map(&:id), json["invoice"]["field_values"]["rows"].map { _1["id"] }
    without_address = @hub.contacts.create!(kind: "organisation", organisation_name: "Sans Adresse SRL", vat_number: "BE 0428.643.097")
    get "#{INVOICES}/#{draft_invoice("Sans adresse", contact: without_address).id}"
    assert_includes json["invoice"]["issue_blocker_codes"], "no_address"
    particular = @hub.contacts.create!(kind: "person", first_name: "Florence", last_name: "Exemple", email: "florence@exemple.org")
    get "#{INVOICES}/#{draft_invoice("Particulier", contact: particular).id}"
    assert_not_includes json["invoice"]["issue_blocker_codes"], "no_address"
  end

  test "émettre prend le numéro de la suite de la structure et crée la recette ; une émise est figée (cellule, modification, suppression)" do
    invoice = draft_invoice
    write(:post, "#{INVOICES}/#{invoice.id}/issue")
    assert_response :success
    invoice.reload
    assert_equal 39, invoice.number
    assert invoice.issued?
    assert invoice.revenue
    assert_equal 40, @asbl.reload.next_invoice_number

    get "#{INVOICES}/#{invoice.id}"
    assert json["invoice"]["actions"]["credit_note"]
    assert_not json["invoice"]["actions"]["update"]

    write(:patch, "#{INVOICES}/#{invoice.id}/field", field: "title", value: "Autre objet")
    assert_response :unprocessable_content
    assert_equal "issued_invoice_frozen", json.dig("error", "code")
    write(:patch, "#{INVOICES}/#{invoice.id}", title: "Autre objet")
    assert_response :unprocessable_content
    assert_equal "issued_invoice_frozen", json.dig("error", "code")
    write(:delete, "#{INVOICES}/#{invoice.id}")
    assert_response :unprocessable_content
    assert_equal "Formation taille fruitière", invoice.reload.title
    assert @hub.sales_invoices.exists?(invoice.id)
  end

  test "un brouillon sans client ne s'émet pas : refus nommé, aucun numéro pris" do
    without_client = draft_invoice("Sans client", contact: nil)
    write(:post, "#{INVOICES}/#{without_client.id}/issue")
    assert_response :unprocessable_content
    assert_equal "not_issuable", json.dig("error", "code")
    assert_includes json.dig("error", "blockers"), "no_client"
    assert_nil without_client.reload.number
    assert_equal 39, @asbl.reload.next_invoice_number
  end

  test "écrire un brouillon (lignes, séparateur, prix TVAC) puis le corriger ; un prix illisible est refusé, jamais lu 0" do
    write(:post, INVOICES, title: "Conception du jardin", structure_id: @asbl.id, contact_id: @client.id, prices_include_vat: true,
                            lines: [ { kind: "section", description: "Plantation", position: 0 },
                                     { kind: "item", description: "Plants", quantity: "3", unit_price_euros: "10,00", vat_rate: "6", position: 1 } ])
    assert_response :created
    id = json.dig("sales_invoice", "id")
    invoice = @hub.sales_invoices.find(id)
    assert invoice.draft?
    assert_equal 3_000, invoice.total_incl_vat_cents
    assert_equal %w[section item], invoice.ordered_lines.map(&:kind)

    # Prix TVAC (règle du banc v1) : trois kits à 49 € font 147,00 € TVAC, soit 121,49 € HTVA.
    write(:post, INVOICES, title: "Kits de cartes", structure_id: @asbl.id, contact_id: @client.id, prices_include_vat: true,
                            lines: [ { kind: "item", description: "Kit de cartes", quantity: "3", unit_price_euros: "49", vat_rate: "21", position: 0 } ])
    assert_response :created
    kits = @hub.sales_invoices.find(json.dig("sales_invoice", "id"))
    assert kits.prices_include_vat?
    assert_equal [ 14_700, 12_149 ], [ kits.total_incl_vat_cents, kits.amount_excl_vat_cents ]

    write(:post, INVOICES, title: "Prix faux", structure_id: @asbl.id, lines: [ { kind: "item", description: "X", quantity: "1", unit_price_euros: "douze", vat_rate: "21" } ])
    assert_response :unprocessable_content
    assert_equal "montant_illisible", json.dig("error", "code")

    write(:patch, "#{INVOICES}/#{id}", title: "Conception corrigée")
    assert_response :success
    assert_equal "Conception corrigée", invoice.reload.title
  end

  test "la cellule : l'objet et l'échéance d'un brouillon, rien d'autre ; une date illisible est refusée" do
    invoice = draft_invoice
    write(:patch, "#{INVOICES}/#{invoice.id}/field", field: "title", value: "Verger de Namur")
    assert_response :success
    assert_equal "Verger de Namur", json.dig("row", "title")
    write(:patch, "#{INVOICES}/#{invoice.id}/field", field: "due_date", value: "2026-12-31")
    assert_response :success
    assert_equal Date.new(2026, 12, 31), invoice.reload.due_date
    write(:patch, "#{INVOICES}/#{invoice.id}/field", field: "due_date", value: "pas une date")
    assert_response :unprocessable_content
    assert_equal "due_date", json.dig("error", "field")
    write(:patch, "#{INVOICES}/#{invoice.id}/field", field: "total_incl_vat_cents", value: "1")
    assert_response :unprocessable_content
    write(:patch, "#{INVOICES}/#{invoice.id}/field", field: "title", value: "")
    assert_response :unprocessable_content
    assert_equal "Verger de Namur", invoice.reload.title
  end

  test "une note de crédit corrige une émise ; elle ne se duplique pas ; seule une émise se crédite" do
    invoice = issued
    write(:post, "#{INVOICES}/#{invoice.id}/credit-note")
    assert_response :created
    note = @hub.sales_invoices.find(json.dig("sales_invoice", "id"))
    assert note.credit_note?
    assert note.draft?
    assert_equal invoice.id, note.credited_invoice_id

    # Liens croisés de la v1 : la note nomme la facture créditée, la facture liste ses notes, une note ne se crédite pas.
    get "#{INVOICES}/#{note.id}"
    assert_equal [ invoice.id, invoice.label ], json["invoice"]["credited_invoice"].values_at("id", "label")
    assert_not json["invoice"]["actions"]["credit_note"]
    note.issue!(@user)
    get "#{INVOICES}/#{invoice.id}"
    assert_equal [ note.reload.label ], json["invoice"]["credit_notes"].map { _1["label"] }
    assert json["invoice"]["actions"]["credit_note"]

    write(:post, "#{INVOICES}/#{note.id}/duplicate")
    assert_response :unprocessable_content
    assert_equal "not_duplicable", json.dig("error", "code")

    write(:post, "#{INVOICES}/#{draft_invoice.id}/credit-note")
    assert_response :unprocessable_content
    assert_equal "not_creditable", json.dig("error", "code")

    write(:post, "#{INVOICES}/#{invoice.id}/duplicate")
    assert_response :created
    assert @hub.sales_invoices.find(json.dig("sales_invoice", "id")).draft?
  end

  test "« Marquer comme envoyée » : la date, le retrait, jamais pour un brouillon ; l'envoi par My Semisto est refusé sans coordonnées" do
    scrambled = draft_invoice
    write(:post, "#{INVOICES}/#{scrambled.id}/mark-sent")
    assert_response :unprocessable_content
    assert_equal "invoice_not_issued", json.dig("error", "code")

    invoice = issued
    write(:post, "#{INVOICES}/#{invoice.id}/mark-sent", sent_on: Date.current.iso8601)
    assert_response :success
    invoice.reload
    assert invoice.sent?
    assert_equal "manual", invoice.delivery_channel
    assert_equal @user, invoice.sent_by

    write(:post, "#{INVOICES}/#{invoice.id}/mark-sent", sent_on: (Date.current + 3).iso8601)
    assert_response :unprocessable_content
    assert_equal "invalid_date", json.dig("error", "code")

    write(:post, "#{INVOICES}/#{invoice.id}/unmark-sent")
    assert_response :success
    assert_not invoice.reload.sent?
  end

  test "un particulier reçoit sa facture par courriel depuis My Semisto ; sans courriel, l'envoi est refusé en clair" do
    particular = @hub.contacts.create!(kind: "person", first_name: "Camille", last_name: "Exemple", email: "camille@exemple.org")
    invoice = draft_invoice("Atelier particulier", contact: particular)
    invoice.issue!(@user)
    get "#{INVOICES}/#{invoice.id}"
    assert json["invoice"]["direct_email"]
    assert_difference -> { ActionMailer::Base.deliveries.size }, 1 do
      write(:post, "#{INVOICES}/#{invoice.id}/send")
    end
    assert_response :success
    assert_equal "email", invoice.reload.delivery_channel

    without_address = @hub.contacts.create!(kind: "person", first_name: "Noa", last_name: "Exemple")
    other = draft_invoice("Sans courriel", contact: without_address)
    other.issue!(@user)
    assert_no_difference -> { ActionMailer::Base.deliveries.size } do
      write(:post, "#{INVOICES}/#{other.id}/send")
    end
    assert_response :unprocessable_content
    assert_equal "not_sendable", json.dig("error", "code")
  end

  test "sans clés Recommand, l'envoi est refusé et la fiche dit pourquoi (la raison, en clair)" do
    invoice = issued
    get "#{INVOICES}/#{invoice.id}"
    assert_includes json["invoice"]["send_blocker_codes"], "not_configured"
    assert_includes json.dig("invoice", "send_blockers").join, "Recommand n'est pas configuré"
    write(:post, "#{INVOICES}/#{invoice.id}/send")
    assert_response :unprocessable_content
    assert_equal "not_sendable", json.dig("error", "code")
  end

  test "les gestes d'argent ne passent que par l'écran : un jeton (même administratio) lit mais n'écrit pas" do
    invoice = draft_invoice
    token = ApiToken.create!(user: @user, hub: @hub, name: "admin", scopes: %w[administratio])
    bearer = { "Authorization" => "Bearer #{token.raw_token}" }
    get INVOICES, headers: bearer
    assert_response :success
    get "#{INVOICES}/#{invoice.id}", headers: bearer
    assert_response :success

    [ [ :post, INVOICES ], [ :post, "#{INVOICES}/#{invoice.id}/issue" ], [ :patch, "#{INVOICES}/#{invoice.id}" ],
      [ :patch, "#{INVOICES}/#{invoice.id}/field" ], [ :delete, "#{INVOICES}/#{invoice.id}" ], [ :post, "#{INVOICES}/#{invoice.id}/send" ],
      [ :post, "#{INVOICES}/#{invoice.id}/duplicate" ] ].each do |verb, url|
      public_send(verb, url, params: { title: "X", field: "title", value: "Y" }, as: :json, headers: bearer)
      assert_response :forbidden, "#{verb} #{url}"
      assert_equal "screen_only", json.dig("error", "code")
    end
    write(:put, TEMPLATES, structure_id: @asbl.id, subject: "X", body: "<p>Y</p>")
    assert invoice.reload.draft?
    assert_nil invoice.number
    assert @hub.sales_invoices.exists?(invoice.id)

    put TEMPLATES, params: { structure_id: @asbl.id, subject: "X", body: "<p>Y</p>" }, as: :json, headers: bearer
    assert_response :forbidden
    assert_equal "screen_only", json.dig("error", "code")
  end

  test "pendant une prise d'identité : la lecture reste, tout geste d'argent est refusé (403 impersonation_refused)" do
    invoice = draft_invoice
    superadmin = users(:two)
    superadmin.update!(superadmin: true)
    @hub.memberships.find_or_create_by!(user: superadmin) { |m| m.role = "admin" }
    InterfaceGrant.find_or_create_by!(user: @user, interface: "administratio", hub: @hub)
    sign_in_as superadmin
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: @user.id, hub_id: @hub.id }
    assert ImpersonationSession.order(:id).last

    get "#{INVOICES}/#{invoice.id}"
    assert_response :success
    [ [ :post, "#{INVOICES}/#{invoice.id}/issue" ], [ :delete, "#{INVOICES}/#{invoice.id}" ], [ :post, INVOICES ],
      [ :post, "#{INVOICES}/#{invoice.id}/send" ], [ :patch, "#{INVOICES}/#{invoice.id}/field" ] ].each do |verb, url|
      public_send(verb, url, params: { title: "X", field: "title", value: "Y" }, as: :json, headers: SAME_ORIGIN)
      assert_response :forbidden, "#{verb} #{url}"
      assert_equal "impersonation_refused", json.dig("error", "code")
    end
    write(:put, TEMPLATES, structure_id: @asbl.id, subject: "X", body: "<p>Y</p>")
    assert_response :forbidden
    assert_equal "impersonation_refused", json.dig("error", "code")
    assert invoice.reload.draft?
    assert_nil invoice.number
  end

  test "isolation : une facture, un client, une structure ou un pôle d'un autre hub n'existe pas ici" do
    other_hub = hubs(:catalunya)
    other_structure = structures(:catalunya_default)
    other_client = other_hub.contacts.create!(kind: "organisation", organisation_name: "Voisin SRL")
    foreign = draft_invoice("Chez le voisin", contact: other_client, hub: other_hub, structure: other_structure)

    get INVOICES
    assert_not_includes json["administration_invoices"]["rows"].map { _1["id"] }, foreign.id
    get "#{INVOICES}/#{foreign.id}"
    assert_response :not_found
    write(:post, "#{INVOICES}/#{foreign.id}/issue")
    assert_response :not_found
    write(:delete, "#{INVOICES}/#{foreign.id}")
    assert_response :not_found
    get "#{INVOICES}/buyers/#{other_client.id}"
    assert_response :not_found
    assert foreign.reload.draft?

    # Un client d'un autre hub ne s'accroche pas au brouillon.
    write(:post, INVOICES, title: "Piège", structure_id: @asbl.id, contact_id: other_client.id, lines: [ { kind: "item", description: "X", quantity: "1", unit_price_euros: "1", vat_rate: "21" } ])
    assert_nil @hub.sales_invoices.find_by(title: "Piège")&.contact_id
  end

  test "le formulaire : structures, pôles, taux ; pré-rempli depuis une recette ou une facture dupliquée" do
    invoice = issued
    get "#{INVOICES}/form"
    assert_response :success
    f = json["form"]
    assert_includes f["structures"].map { _1["key"] }, @asbl.id.to_s
    assert_includes f["rate"].map { _1["key"] }, "21"
    assert_equal 1, f["field_values"]["rows"].size

    get "#{INVOICES}/form", params: { duplicate: invoice.id }
    assert_equal "Atelier greffe", json.dig("form", "field_values", "title")
    assert_equal @client.id.to_s, json.dig("form", "field_values", "contact_id")

    get "#{INVOICES}/form", params: { revenue: invoice.revenue_id }
    assert_equal invoice.revenue_id.to_s, json.dig("form", "field_values", "revenue_id")

    # La facture d'une recette existante part de ses montants (140,50 HTVA), jamais d'une recette d'un autre hub.
    revenue = @hub.revenues.create!(name: "Inscription (exemple)", amount_excl_vat_cents: 14_050, vat_rate: "21", date: Date.new(2026, 10, 6),
                                    status: "received", received_at: Date.new(2026, 10, 6), contact: @client)
    get "#{INVOICES}/form", params: { revenue: revenue.id }
    assert_equal "140,50", json.dig("form", "field_values", "rows", 0, "unit_price_euros")
    elsewhere = hubs(:catalunya).revenues.create!(name: "Ailleurs (exemple)", amount_excl_vat_cents: 1_000, vat_rate: "21", date: Date.new(2026, 10, 6),
                                                 status: "received", received_at: Date.new(2026, 10, 6))
    get "#{INVOICES}/form", params: { revenue: elsewhere.id }
    assert_response :not_found
    foreign = hubs(:catalunya).sales_invoices.create!(title: "Ailleurs (exemple)")
    get "#{INVOICES}/form", params: { duplicate: foreign.id }
    assert_response :not_found
    note = invoice.build_credit_note(@user)
    note.save!
    get "#{INVOICES}/form", params: { duplicate: note.id }
    assert_response :not_found, "une note de crédit ne se duplique pas"

    get "#{INVOICES}/buyers/#{@client.id}"
    assert_equal "Atelier Vert SRL", json.dig("purchaser", "name")
    assert json.dig("purchaser", "complete_address")
  end

  test "émettre depuis une recette : le formulaire envoie ses lignes + from_revenue_id, une seule ligne, rattachée, au total de la recette" do
    revenue = @hub.revenues.create!(name: "Atelier verger (exemple)", category: "Prestations de services", structure: @asbl, contact: @client,
                                    date: Date.new(2026, 3, 14), status: "received", vat_rate: "21", amount_excl_vat_cents: 50_000,
                                    vat_cents: 10_500, total_incl_vat_cents: 60_500, preserve_totals: true)
    write(:post, INVOICES, from_revenue_id: revenue.id, title: revenue.name, structure_id: @asbl.id, contact_id: @client.id,
                            lines: [ { kind: "item", description: revenue.name, quantity: "1", unit_price_euros: "500,00", vat_rate: "21", position: 0 } ])
    assert_response :created
    invoice = @hub.sales_invoices.find(json.dig("sales_invoice", "id"))
    assert_equal revenue.id, invoice.revenue_id
    assert_equal 1, invoice.lines.count
    assert_equal 60_500, invoice.total_incl_vat_cents
    assert_equal revenue.total_incl_vat_cents, invoice.total_incl_vat_cents

    assert_no_difference -> { @hub.sales_invoices.count } do
      write(:post, INVOICES, from_revenue_id: 0, title: "X", structure_id: @asbl.id)
    end
    assert_response :not_found
  end

  test "un refus de brouillon rend aussi `champs` (erreurs par attribut) pour que l'écran les rattache au champ fautif" do
    write(:post, INVOICES, title: "Prix faux", structure_id: @asbl.id,
                            lines: [ { kind: "item", description: "X", quantity: "1", unit_price_euros: "douze", vat_rate: "21" } ])
    assert_response :unprocessable_content
    assert_equal "montant_illisible", json.dig("error", "code")
    keys = json.dig("error", "fields").keys
    assert keys.any? { |k| k.match?(/\Alines\.unit_price_(euros|cents)\z/) }, "champs : #{keys.inspect}"

    invoice = draft_invoice
    write(:patch, "#{INVOICES}/#{invoice.id}", lines: [ { kind: "item", description: "Y", quantity: "1", unit_price_euros: "douze", vat_rate: "21" } ])
    assert_response :unprocessable_content
    assert json.dig("error", "fields").keys.any? { |k| k.match?(/\Alines\.unit_price_(euros|cents)\z/) }
  end

  test "issue! sur une instance périmée : un seul numéro, une seule recette (un double POST /emettre ne crée pas de trou)" do
    invoice = draft_invoice
    expired = SalesInvoice.find(invoice.id)
    assert_difference -> { @hub.revenues.count }, 1 do
      invoice.issue!(@user)
      assert_raises(SalesInvoice::NotIssuable) { expired.issue!(@user) }
    end
    assert_equal 39, invoice.reload.number
    assert_equal 40, @asbl.reload.next_invoice_number
  end

  test "deliver! deux fois depuis des instances qui ont vu le même état : un seul envoi" do
    particular = @hub.contacts.create!(kind: "person", first_name: "Camille", last_name: "Exemple", email: "camille@exemple.org")
    invoice = draft_invoice("Atelier particulier", contact: particular)
    invoice.issue!(@user)
    first = SalesInvoice.find(invoice.id)
    second = SalesInvoice.find(invoice.id)
    assert_difference -> { ActionMailer::Base.deliveries.size }, 1 do
      SalesInvoiceDelivery.new(first).deliver!(@user)
      assert_raises(SalesInvoiceDelivery::NotSendable) { SalesInvoiceDelivery.new(second).deliver!(@user) }
    end
    # « Renvoyer » voulu : l'instance a relu l'envoi, elle peut renvoyer.
    assert_difference -> { ActionMailer::Base.deliveries.size }, 1 do
      SalesInvoiceDelivery.new(SalesInvoice.find(invoice.id)).deliver!(@user)
    end
  end

  test "les acomptes d'un client sont proposés avec leurs lignes prêtes à poser" do
    revenue = @hub.revenues.create!(name: "Acompte conception (exemple)", category: "Prestations de services", structure: @asbl, contact: @client,
                                    date: Date.new(2026, 3, 14), status: "received", vat_rate: "21", amount_excl_vat_cents: 50_000,
                                    vat_cents: 10_500, total_incl_vat_cents: 60_500, preserve_totals: true)
    get "#{INVOICES}/deposits", params: { contact_id: @client.id }
    assert_response :success
    assert_includes json["advances"].map { _1["id"] }, revenue.id
    assert json["advances"].find { _1["id"] == revenue.id }["lines"].all? { _1["kind"] == "advance" }
  end

  test "le message des factures : une ligne par structure et par pôle, écrire, aperçu, revenir au défaut" do
    pole = @hub.poles.create!(label: "Academy", canonical_key: "academy", position: 0, enabled: true)
    get TEMPLATES
    assert_response :success
    body = json["administration_invoice_templates"]
    structure = body["structures"].find { _1["id"] == @asbl.id }
    assert_nil structure["template"]
    assert_equal [ pole.id ], structure["poles"].map { _1["id"] }
    assert body["variables"].include?("numero")
    assert body["default"]["subject"].present?

    write(:put, TEMPLATES, structure_id: @asbl.id, subject: "Facture {numero} · {structure}", body: "<p>Bonjour {client}</p>")
    assert_response :success
    assert_equal "Facture {numero} · {structure}", @hub.invoice_email_templates.find_by(structure: @asbl, pole: nil).subject

    get "#{TEMPLATES}/template", params: { structure_id: @asbl.id }
    assert json.dig("template", "own")
    assert_includes json.dig("template", "preview", "subject"), @asbl.name
    assert_includes json.dig("template", "preview", "html"), "Bonjour"

    get "#{TEMPLATES}/template", params: { structure_id: @asbl.id, pole_id: pole.id }
    assert_not json.dig("template", "own")
    assert_equal "Facture {numero} · {structure}", json.dig("template", "subject"), "le pôle hérite du message de la structure"

    write(:post, "#{TEMPLATES}/preview", structure_id: @asbl.id, subject: "Essai {document}", body: "<p>{type}</p>")
    assert_response :success
    assert_match(/Essai Facture/, json.dig("preview", "subject"))

    write(:put, TEMPLATES, structure_id: @asbl.id, subject: "", body: "<p>x</p>")
    assert_response :unprocessable_content

    write(:delete, TEMPLATES, structure_id: @asbl.id)
    assert_response :no_content
    assert_nil @hub.invoice_email_templates.find_by(structure: @asbl, pole: nil)
  end

  test "le message d'une structure d'un autre hub : 404" do
    other = structures(:catalunya_default)
    write(:put, TEMPLATES, structure_id: other.id, subject: "X", body: "<p>Y</p>")
    assert_response :not_found
    get "#{TEMPLATES}/template", params: { structure_id: other.id }
    assert_response :not_found
  end
end
