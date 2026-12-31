require "test_helper"

# 2026-10-27 — l'écran des factures de vente : écrire un brouillon, le voir avec
# son aperçu PDF, l'émettre (numéro, recette), et ne plus pouvoir y toucher.
class AdministratioSalesInvoicesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @structure = structures(:semisto_asbl)
    @structure.update!(iban: "BE68 5390 0754 7034", address: "Rue de la Forêt 1\n5530 Yvoir", next_invoice_number: 39)
    @client = @hub.contacts.create!(kind: "organisation", organisation_name: "Atelier Vert SRL", email: "compta@ateliervert.exemple.be",
                                    vat_number: "BE 0428.643.097", street: "Rue des Saules 4", postal_code: "4000", city: "Liège")
  end

  def create_draft
    post administratio_sales_invoices_path, params: { sales_invoice: {
      title: "Formation taille fruitière", structure_id: @structure.id, contact_id: @client.id,
      lines_attributes: { "0" => { description: "Journée de formation", quantity: "2", unit_price_euros: "150,00", vat_rate: "21" } }
    } }
    @hub.sales_invoices.order(:id).last
  end

  # Le formulaire, la fiche (aperçu, bouton d'émission), la liste et le formulaire d'une facture émise sont
  # l'écran React : les pages v1 y mènent. Le PDF, lui, reste servi par Rails (jamais redirigé).
  test "écrire un brouillon, le voir, l'émettre" do
    get new_administratio_sales_invoice_path
    assert_redirected_to "/app/administration/invoices?record=new"

    invoice = create_draft
    assert_redirected_to administratio_sales_invoice_path(invoice)
    assert_equal 36_300, invoice.total_incl_vat_cents

    get administratio_sales_invoice_path(invoice)
    assert_redirected_to "/app/administration/invoices?record=#{invoice.id}"
    get edit_administratio_sales_invoice_path(invoice)
    assert_redirected_to "/app/administration/invoices?mode=edit&record=#{invoice.id}"

    get pdf_administratio_sales_invoice_path(invoice)
    assert_equal "application/pdf", response.media_type

    post issue_administratio_sales_invoice_path(invoice)
    assert_redirected_to administratio_sales_invoice_path(invoice)
    invoice.reload
    assert_equal 39, invoice.number
    assert invoice.revenue
    assert invoice.pdf.attached?, "le fichier de l'émission est conservé (le lien de téléchargement)"

    get edit_administratio_sales_invoice_path(invoice)
    assert_redirected_to administratio_sales_invoice_path(invoice)
    delete administratio_sales_invoice_path(invoice)
    assert SalesInvoice.exists?(invoice.id)

    get administratio_sales_invoices_path
    assert_redirected_to "/app/administration/invoices"
  end

  # 2026-11-03 : l'ordre choisi dans le formulaire (position) et les séparateurs.
  test "le formulaire enregistre l'ordre des lignes et les séparateurs, puis les remontre dans cet ordre" do
    invoice = create_draft
    first = invoice.lines.first
    patch administratio_sales_invoice_path(invoice), params: { sales_invoice: { lines_attributes: {
      "0" => { id: first.id, position: "2" },
      "1" => { kind: "section", description: "Plantation d'automne", position: "0" },
      "2" => { description: "Plants", quantity: "3", unit_price_euros: "10", vat_rate: "6", position: "1" }
    } } }
    assert_redirected_to administratio_sales_invoice_path(invoice)
    assert_equal [ "Plantation d'automne", "Plants", "Journée de formation" ], invoice.reload.lines.map(&:description)
    assert_equal 30_000 + 3_000, invoice.amount_excl_vat_cents
    # Ce que le formulaire remontre, dans cet ordre (l'écran React lit `field_values.lignes` de l'API).
    assert_equal %w[section item item], invoice.ordered_lines.map(&:kind)
    assert_equal [ "Plantation d'automne", "Plants", "Journée de formation" ], invoice.ordered_lines.map(&:description)
  end

  # 2026-11-27 : « retirer » une ligne enregistrée coche son _destroy, ce qui
  # exige que l'id soit DANS la rangée (le JS l'y cherche), pas après elle.
  test "chaque ligne enregistrée porte son id dans sa rangée, et _destroy la supprime" do
    invoice = create_draft
    invoice.lines.create!(description: "Plants", quantity: 3, unit_price_euros: "10", vat_rate: "6", position: 1)
    kept, gone = invoice.lines.reload.to_a

    # Le formulaire (React) lit l'id de chaque ligne dans `field_values.lignes` de l'API (`api_my_administration_invoices_test.rb`,
    # « la fiche ») et le renvoie avec `_destroy` : c'est ce que ce PATCH rejoue.
    patch administratio_sales_invoice_path(invoice), params: { sales_invoice: { lines_attributes: {
      "0" => { id: kept.id, _destroy: "0", position: "0" },
      "1" => { id: gone.id, _destroy: "1", position: "2" }
    } } }
    assert_redirected_to administratio_sales_invoice_path(invoice)
    assert_equal [ "Journée de formation" ], invoice.reload.lines.map(&:description)
    assert_equal 30_000, invoice.amount_excl_vat_cents
  end

  test "une adresse incomplète bloque l'émission, et le dit" do
    @client.update!(street: "")
    invoice = create_draft
    assert_includes invoice.issue_blocker_entries.map(&:first), "no_address"
    post issue_administratio_sales_invoice_path(invoice)
    assert_nil invoice.reload.number
  end

  test "la facture d'une recette existante part de ses montants" do
    revenue = @hub.revenues.create!(name: "Inscription — Journée pour les pros", amount_excl_vat_cents: 14_050, vat_rate: "21",
                                    date: Date.new(2026, 10, 6), status: "received", received_at: Date.new(2026, 10, 6), contact: @client)
    # Le formulaire pré-rempli (140,50) est l'écran React, qui lit l'API (« le formulaire ») : la page v1 y mène.
    get new_administratio_sales_invoice_path(revenue_id: revenue.id)
    assert_redirected_to "/app/administration/invoices?record=new&revenue=#{revenue.id}"
    assert_equal 14_050, @hub.sales_invoices.new.prefill_from(revenue).lines.first.unit_price_cents
  end

  test "la facture d'une recette d'un autre hub reste introuvable, rien n'est emporté" do
    elsewhere = hubs(:catalunya).revenues.create!(name: "Ailleurs (exemple)", amount_excl_vat_cents: 1_000, vat_rate: "21",
                                                 date: Date.new(2026, 10, 6), status: "received", received_at: Date.new(2026, 10, 6))
    get new_administratio_sales_invoice_path(revenue_id: elsewhere.id)
    assert_response :not_found
  end

  test "une facture d'un autre hub reste introuvable" do
    other = hubs(:catalunya).sales_invoices.create!(title: "Ailleurs")
    get administratio_sales_invoice_path(other)
    assert_response :not_found
  end

  test "la fiche d'une recette propose d'émettre sa facture, puis y mène" do
    revenue = @hub.revenues.create!(name: "Vente de plants", amount_excl_vat_cents: 10_000, vat_rate: "6",
                                    date: Date.new(2026, 10, 6), status: "confirmed", contact: @client)
    get administratio_revenue_path(revenue), headers: { "Turbo-Frame" => "document_modal" }
    assert_select "[data-testid=revenue-detail-issue-invoice]"

    invoice = @hub.sales_invoices.new.prefill_from(revenue)
    invoice.save!
    invoice.issue!(@user)
    get administratio_revenue_path(revenue), headers: { "Turbo-Frame" => "document_modal" }
    assert_select "[data-testid=revenue-detail-invoice] a", text: /Facture 39/
  end

  test "le prochain numéro se règle dans Réglages, sans jamais redescendre sous une facture émise" do
    patch administratio_structure_path(@structure), params: { structure: { next_invoice_number: 120 } }
    assert_equal 120, @structure.reload.next_invoice_number

    create_draft.issue!(@user)
    @structure.reload.next_invoice_number = 100
    refute @structure.valid?
  end

  def bearer(scopes = %w[administratio])
    token = ApiToken.create!(user: @user, hub: @hub, name: "factures-#{SecureRandom.hex(3)}", scopes: scopes)
    { "Authorization" => "Bearer #{token.raw_token}", "Content-Type" => "application/json" }
  end

  test "l'API écrit un brouillon, l'émet, puis refuse d'y toucher" do
    headers = bearer
    post "/api/v1/administratio/sales_invoices", headers: headers, params: {
      title: "Formation taille", contact_id: @client.id, structure_id: @structure.id,
      lines: [ { description: "Journée", quantity: "1", unit_price_cents: 30_000, vat_rate: "21" } ]
    }.to_json
    assert_response :created
    id = response.parsed_body.dig("sales_invoice", "id")
    assert_equal 36_300, response.parsed_body.dig("sales_invoice", "total_incl_vat_cents")

    patch "/api/v1/administratio/sales_invoices/#{id}", headers: headers, params: {
      lines: [ { kind: "section", description: "Taille", position: -1 } ]
    }.to_json
    assert_response :success
    lines = response.parsed_body.dig("sales_invoice", "lines")
    assert_equal [ [ "section", "Taille" ], [ "item", "Journée" ] ], lines.map { _1.values_at("kind", "description") }
    assert_equal 36_300, response.parsed_body.dig("sales_invoice", "total_incl_vat_cents")

    post "/api/v1/administratio/sales_invoices/#{id}/issue", headers: headers
    assert_response :success
    assert_equal 39, response.parsed_body.dig("sales_invoice", "number")
    assert response.parsed_body.dig("sales_invoice", "pdf_url")

    patch "/api/v1/administratio/sales_invoices/#{id}", headers: headers, params: { title: "Autre" }.to_json
    assert_response :unprocessable_content
    assert_equal "issued_invoice_frozen", response.parsed_body.dig("error", "code")
  end

  # ── Phase 2 : l'envoi par Recommand.eu ────────────────────────────────────
  class RecommandStub
    attr_reader :calls

    def initialize(responses) = (@responses = responses; @calls = [])

    def call(verb, uri, _headers, body)
      @calls << { path: uri.path, body: body && JSON.parse(body) }
      code, payload = @responses.fetch("#{verb.to_s.upcase} #{uri.path}") { [ 404, { "success" => false } ] }
      [ code, JSON.generate(payload) ]
    end
  end

  def with_recommand(responses)
    saved = ENV.to_h.slice("RECOMMAND_API_KEY", "RECOMMAND_API_SECRET", "RECOMMAND_COMPANY_ID")
    ENV.update("RECOMMAND_API_KEY" => "key_x", "RECOMMAND_API_SECRET" => "secret_y", "RECOMMAND_COMPANY_ID" => "c_42")
    not_on_peppol = { "POST /api/v1/verify" => [ 200, { "success" => true, "isValid" => false } ] }
    SalesInvoiceDelivery.default_http = stub = RecommandStub.new(not_on_peppol.merge(responses))
    yield stub
  ensure
    SalesInvoiceDelivery.default_http = nil
    %w[RECOMMAND_API_KEY RECOMMAND_API_SECRET RECOMMAND_COMPANY_ID].each { ENV.delete(_1) }
    ENV.update(saved)
  end

  SENT = { "success" => true, "id" => "doc_7", "deliveryStatus" => "pending",
           "deliveries" => [ { "channel" => "email", "address" => "compta@ateliervert.exemple.be", "status" => "pending" } ] }.freeze

  test "une facture émise s'envoie au client depuis sa fiche, puis montre son suivi" do
    invoice = create_draft.issue!(@user)
    with_recommand("POST /api/v1/c_42/send" => [ 200, SENT ],
                   "GET /api/v1/documents/doc_7" => [ 200, { "success" => true, "document" => { "deliveryStatus" => "delivered", "deliveries" => [] } } ]) do |stub|
      assert_empty SalesInvoiceDelivery.new(invoice).blockers, "le bouton « Envoyer » est actif (send_blockers vide)"

      post deliver_administratio_sales_invoice_path(invoice)
      assert_redirected_to administratio_sales_invoice_path(invoice)
      assert_equal "Facture envoyée par email à compta@ateliervert.exemple.be.", flash[:notice]
      assert_nil stub.calls.find { _1[:path].end_with?("/send") }[:body]["recipient"]

      invoice.reload
      assert invoice.sent?
      assert_equal [ "email", "pending" ], [ invoice.delivery_channel, invoice.delivery_status ]

      post refresh_delivery_administratio_sales_invoice_path(invoice)
      assert_equal "delivered", invoice.reload.delivery_status
    end
  end

  # 2026-11-03 — Michael : « parfois je n'ai pas l'adresse du client ». Un
  # particulier s'émet sans adresse et reçoit sa facture par un email de My
  # Semisto, sans Recommand (qui exige l'adresse même pour un email).
  test "un particulier sans adresse : la facture s'émet et part par email depuis My Semisto" do
    @client = @hub.contacts.create!(kind: "person", first_name: "Florence", last_name: "Mertens", email: "florence@example.be")
    invoice = create_draft
    assert_not_includes invoice.issue_blocker_entries.map(&:first), "no_address"
    post issue_administratio_sales_invoice_path(invoice)
    assert invoice.reload.issued?

    ActionMailer::Base.deliveries.clear
    assert_empty SalesInvoiceDelivery.new(invoice).blockers
    post deliver_administratio_sales_invoice_path(invoice)
    assert_equal "Facture envoyée par email à florence@example.be.", flash[:notice]
    mail = ActionMailer::Base.deliveries.last
    assert_equal [ "florence@example.be" ], mail.to
    assert_equal [ invoice.pdf_filename ], mail.attachments.map(&:filename)
    assert_equal [ "email", "delivered" ], [ invoice.reload.delivery_channel, invoice.delivery_status ]
  end

  test "sans clés Recommand, le bouton est grisé et la raison dite" do
    invoice = create_draft.issue!(@user)
    assert_match(/Recommand n'est pas configuré/, SalesInvoiceDelivery.new(invoice).blockers.join)

    post deliver_administratio_sales_invoice_path(invoice)
    assert_match(/Impossible d'envoyer/, flash[:alert])
  end

  test "un refus de Recommand s'affiche avec ses messages" do
    invoice = create_draft.issue!(@user)
    with_recommand("POST /api/v1/c_42/send" => [ 400, { "success" => false, "errors" => { "document.lines.0.name" => [ "trop long" ] } } ]) do
      post deliver_administratio_sales_invoice_path(invoice)
      assert_match(/document.lines.0.name : trop long/, flash[:alert])
      assert_match(/trop long/, invoice.reload.delivery_error)
    end
  end

  test "l'API envoie une facture émise et dit pourquoi elle ne peut pas" do
    headers = bearer
    invoice = create_draft
    post "/api/v1/administratio/sales_invoices/#{invoice.id}/deliver", headers: headers
    assert_response :unprocessable_content
    assert_equal "not_sendable", response.parsed_body.dig("error", "code")

    invoice.issue!(@user)
    with_recommand("POST /api/v1/c_42/send" => [ 200, SENT ]) do
      post "/api/v1/administratio/sales_invoices/#{invoice.id}/deliver", headers: headers
      assert_response :success
      body = response.parsed_body["sales_invoice"]
      assert_equal "email", body["delivery_channel"]
      assert_equal "pending", body["delivery_status"]
      assert_equal [], body["send_blockers"]
    end
  end

  test "l'identifiant Recommand d'une structure se règle dans Réglages" do
    patch administratio_structure_path(@structure), params: { structure: { recommand_company_id: "c_semisto" } }
    assert_equal "c_semisto", @structure.reload.recommand_company_id
  end

  # ── 2026-10-28 : le client vu depuis le formulaire, modifiable en modale ──
  test "le formulaire montre ce que la fiche du client dit pour la facture" do
    @client.update!(vat_number: "")
    get administratio_invoice_buyer_path(@client)
    assert_response :success
    assert_select "turbo-frame#sales-invoice-buyer"
    assert_select "[data-testid=sales-invoice-buyer-vat][data-ok=false]", text: /pas de n° de TVA/
    assert_select "[data-testid=sales-invoice-buyer-address][data-ok=true]", text: /Rue des Saules 4, 4000 Liège/
    assert_select "[data-testid=sales-invoice-buyer-email][data-ok=true]", text: /compta@ateliervert.exemple.be/
    assert_select "[data-testid=sales-invoice-buyer-edit][data-turbo-frame=buyer_modal]"
  end

  test "sans n° de TVA, l'adresse manquante est facultative ; avec, elle est exigée" do
    person = @hub.contacts.create!(kind: "person", first_name: "Florence", last_name: "Mertens", email: "florence@example.be")
    get administratio_invoice_buyer_path(person)
    assert_select "[data-testid=sales-invoice-buyer-address][data-ok=true]", text: /facultative pour un particulier/

    @client.update!(street: "")
    get administratio_invoice_buyer_path(@client)
    assert_select "[data-testid=sales-invoice-buyer-address][data-ok=false]", text: /nécessaire pour émettre/
  end

  test "la fiche du client se complète dans la modale, et le résumé suit" do
    get edit_administratio_invoice_buyer_path(@client)
    assert_select "turbo-frame#buyer_modal dialog [data-testid=buyer-modal-form]"

    patch administratio_invoice_buyer_path(@client), as: :turbo_stream,
          params: { contact: { vat_number: "BE0428.643.097", street: "Rue Neuve 1" } }
    assert_response :success
    assert_equal "BE0428643097", @client.reload.vat_number.gsub(/[\s.]/, "")
    assert_equal "Rue Neuve 1", @client.street
    assert_includes response.body, %(target="sales-invoice-buyer")
    assert_includes response.body, %(target="buyer_modal")
  end

  test "un n° de TVA faux reste dans la modale, avec l'erreur" do
    patch administratio_invoice_buyer_path(@client), params: { contact: { vat_number: "BE0123456789" } }
    assert_response :unprocessable_content
    assert_select "[data-testid=buyer-modal-form]"
  end

  test "le contact d'un autre hub reste introuvable" do
    other = hubs(:wallonie).then { Hub.where.not(id: _1.id).first }
    skip "un seul hub en fixtures" unless other
    stranger = other.contacts.create!(kind: "person", first_name: "Hors", last_name: "Hub")
    get edit_administratio_invoice_buyer_path(stranger)
    assert_response :not_found
  end

  test "une facture émise se crédite depuis sa fiche : brouillon, émission, liens croisés" do
    invoice = create_draft
    post issue_administratio_sales_invoice_path(invoice)

    post credit_note_administratio_sales_invoice_path(invoice)
    note = @hub.sales_invoices.order(:id).last
    assert note.credit_note?
    assert_redirected_to edit_administratio_sales_invoice_path(note)
    get edit_administratio_sales_invoice_path(note)
    assert_redirected_to "/app/administration/invoices?mode=edit&record=#{note.id}"
    assert_match(/Facture 39/, note.credited_invoice.label)

    post issue_administratio_sales_invoice_path(note)
    assert_equal 40, note.reload.number
    # Les liens croisés (la note nomme sa facture, la facture liste ses notes) sont lus par l'écran React
    # dans la fiche de l'API : `api_my_administration_invoices_test.rb`, « une note de crédit corrige une émise ».
    assert_equal [ note ], invoice.reload.credit_notes.to_a
    assert_match(/Note de crédit 40/, note.label)
  end

  test "l'API crée une note de crédit d'une facture émise, pas d'un brouillon" do
    headers = bearer
    invoice = create_draft
    post "/api/v1/administratio/sales_invoices/#{invoice.id}/credit_note", headers: headers
    assert_response :unprocessable_content
    invoice.issue!(@user)
    post "/api/v1/administratio/sales_invoices/#{invoice.id}/credit_note", headers: headers
    assert_response :created
    assert_equal invoice.id, response.parsed_body.dig("sales_invoice", "credited_invoice_id")
  end

  # 2026-11-27 (Michael) — « refaire une facture quasi identique » : dupliquer.
  test "une facture émise se duplique en brouillon neuf : client, objet et lignes repris, ni numéro ni recette" do
    invoice = create_draft
    invoice.update!(buyer_reference: "BC-77", note: "Merci !", pole: @hub.poles.first)
    invoice.lines.create!(kind: "section", description: "Option", position: 5)
    post issue_administratio_sales_invoice_path(invoice)
    invoice.reload
    # Le bouton « Dupliquer » et le formulaire repris sont l'écran React (`?dupliquer=`), qui lit l'API
    # (« le formulaire » : titre, client et lignes repris) ; la page v1 y mène.
    get new_administratio_sales_invoice_path(duplicate: invoice.id)
    assert_redirected_to "/app/administration/invoices?duplicate=#{invoice.id}&record=new"

    post administratio_sales_invoices_path, params: { sales_invoice: {
      title: "Formation taille fruitière (2e session)", structure_id: @structure.id, contact_id: @client.id,
      lines_attributes: { "0" => { description: "Journée de formation", quantity: "2", unit_price_euros: "150,00", vat_rate: "21" } }
    } }
    copy = @hub.sales_invoices.order(:id).last
    assert_not_equal invoice.id, copy.id
    assert copy.draft?
    assert_nil copy.number
    assert_nil copy.revenue_id
  end

  test "le modèle : la copie reprend tout ce qui se répète et rien de ce qui est propre à l'original" do
    invoice = create_draft
    invoice.update!(buyer_reference: "BC-77", note: "Merci !", prices_include_vat: true)
    invoice.lines.create!(kind: "section", description: "Option", position: 5)
    invoice.issue!(@user)
    copy = invoice.reload.duplicata(@user)

    assert copy.new_record?
    assert_equal [ "invoice", "draft" ], [ copy.kind, copy.status ]
    assert_equal [ @client, @structure, "Formation taille fruitière", "BC-77", "Merci !", true ],
                 [ copy.contact, copy.structure, copy.title, copy.buyer_reference, copy.note, copy.prices_include_vat ]
    assert_equal invoice.lines.map { [ _1.kind, _1.description, _1.quantity, _1.unit_price_cents, _1.vat_rate ] },
                 copy.lines.map { [ _1.kind, _1.description, _1.quantity, _1.unit_price_cents, _1.vat_rate ] }
    assert_nil copy.number
    assert_nil copy.issue_date
    assert_nil copy.due_date
    assert_nil copy.revenue
    assert_equal @user, copy.created_by
    copy.save!
    assert_equal invoice.total_incl_vat_cents, copy.total_incl_vat_cents
  end

  test "une note de crédit ne se duplique pas" do
    invoice = create_draft
    invoice.issue!(@user)
    note = invoice.build_credit_note(@user)
    note.save!
    get new_administratio_sales_invoice_path(duplicate: note.id)
    assert_response :not_found
  end

  test "la fiche d'une recette qui porte une facture propose de dupliquer la facture" do
    revenue = @hub.revenues.create!(name: "Vente de plants", amount_excl_vat_cents: 10_000, vat_rate: "6",
                                    date: Date.new(2026, 10, 6), status: "confirmed", contact: @client)
    get administratio_revenue_path(revenue), headers: { "Turbo-Frame" => "document_modal" }
    assert_select "[data-testid=revenue-detail-duplicate]"
    assert_select "[data-testid=revenue-detail-duplicate-invoice]", count: 0

    invoice = @hub.sales_invoices.new.prefill_from(revenue)
    invoice.save!
    invoice.issue!(@user)
    get administratio_revenue_path(revenue), headers: { "Turbo-Frame" => "document_modal" }
    assert_select "[data-testid=revenue-detail-duplicate-invoice][href=?]", new_administratio_sales_invoice_path(duplicate: invoice.id)
    assert_select "[data-testid=revenue-detail-duplicate]", count: 0
  end

  test "une facture d'un autre hub ne se duplique pas" do
    other = hubs(:catalunya).sales_invoices.create!(title: "Ailleurs")
    get new_administratio_sales_invoice_path(duplicate: other.id)
    assert_response :not_found
  end

  test "l'API duplique une facture en brouillon, pas une note de crédit" do
    headers = bearer
    invoice = create_draft
    invoice.issue!(@user)
    post "/api/v1/administratio/sales_invoices/#{invoice.id}/duplicate", headers: headers
    assert_response :created
    body = response.parsed_body["sales_invoice"]
    assert_equal [ "draft", nil, "Formation taille fruitière" ], [ body["status"], body["number"], body["title"] ]
    assert_equal 1, body["lines"].size

    note = invoice.build_credit_note(@user)
    note.save!
    post "/api/v1/administratio/sales_invoices/#{note.id}/duplicate", headers: headers
    assert_response :unprocessable_content
  end

  # 2026-11-27 (Michael, facture 6) — « je l'ai envoyée par email au client par
  # ailleurs » : la facture se note envoyée, à une date, sans que rien ne parte.
  test "une facture émise se marque envoyée hors My Semisto, avec sa date, et la mention se retire" do
    invoice = create_draft.issue!(@user, on: Date.current - 5)
    ActionMailer::Base.deliveries.clear

    post mark_sent_administratio_sales_invoice_path(invoice), params: { sent_on: (Date.current - 2).iso8601 }
    assert_redirected_to administratio_sales_invoice_path(invoice)
    invoice.reload
    assert invoice.sent?
    assert_equal "manual", invoice.delivery_channel
    assert_equal Date.current - 2, invoice.sent_at.to_date
    assert_nil invoice.delivery_status
    assert_equal @user, invoice.sent_by
    assert_empty ActionMailer::Base.deliveries, "rien ne part"
    # La mention « envoyée hors My Semisto » est lue par l'écran React (`delivery_channel: manual`).

    # Une date dans le futur ou avant l'émission est refusée.
    post mark_sent_administratio_sales_invoice_path(invoice), params: { sent_on: (Date.current + 1).iso8601 }
    assert_match(/Date d'envoi invalide/, flash[:alert])
    post mark_sent_administratio_sales_invoice_path(invoice), params: { sent_on: (Date.current - 6).iso8601 }
    assert_match(/Date d'envoi invalide/, flash[:alert])
    assert_equal Date.current - 2, invoice.reload.sent_at.to_date

    post unmark_sent_administratio_sales_invoice_path(invoice)
    refute invoice.reload.sent?
    assert_nil invoice.delivery_channel
  end

  test "un brouillon ne se marque pas envoyé, ni une facture déjà envoyée par My Semisto" do
    draft = create_draft
    post mark_sent_administratio_sales_invoice_path(draft)
    refute draft.reload.sent?

    invoice = create_draft.issue!(@user)
    invoice.update!(sent_at: Time.current, delivery_channel: "email", delivery_status: "delivered", delivery_address: "x@example.be")
    post mark_sent_administratio_sales_invoice_path(invoice)
    assert_equal "email", invoice.reload.delivery_channel
    post unmark_sent_administratio_sales_invoice_path(invoice)
    assert invoice.reload.sent?
  end

  test "l'API marque une facture envoyée hors My Semisto et retire la mention" do
    headers = bearer
    invoice = create_draft.issue!(@user)
    post "/api/v1/administratio/sales_invoices/#{invoice.id}/mark_sent", headers: headers, params: { sent_on: Date.current.iso8601 }.to_json
    assert_response :success
    assert_equal "manual", response.parsed_body.dig("sales_invoice", "delivery_channel")
    assert response.parsed_body.dig("sales_invoice", "sent_at").present?

    post "/api/v1/administratio/sales_invoices/#{invoice.id}/mark_sent", headers: headers, params: { sent_on: "2001-01-01" }.to_json
    assert_response :unprocessable_content
    assert_equal "invalid_date", response.parsed_body.dig("error", "code")

    post "/api/v1/administratio/sales_invoices/#{invoice.id}/unmark_sent", headers: headers
    assert_response :success
    assert_nil response.parsed_body.dig("sales_invoice", "sent_at")
  end

  # 2026-12-01 : déduire un acompte : la liste des recettes du client, puis
  # l'enregistrement de la ligne d'acompte retranchée.
  test "les acomptes du client se listent, et une ligne d'acompte se retranche à l'enregistrement" do
    deposit = @hub.revenues.create!(name: "Acompte conception (exemple)", category: "Prestations de services", structure: @structure,
                                    contact: @client, date: Date.new(2026, 3, 14), status: "received", vat_rate: "21",
                                    amount_excl_vat_cents: 10_000, vat_cents: 2_100, total_incl_vat_cents: 12_100, preserve_totals: true)
    get advances_administratio_sales_invoices_path(contact_id: @client.id), as: :json
    found = response.parsed_body["advances"]
    assert_equal [ deposit.id ], found.map { _1["id"] }
    assert_equal "100,00", found.first["lines"].first["unit_price"]

    invoice = create_draft
    patch administratio_sales_invoice_path(invoice), params: { sales_invoice: { lines_attributes: {
      "1" => { kind: "advance", description: "Acompte déjà facturé", quantity: "1", unit_price_euros: "100,00", vat_rate: "21",
               advance_revenue_id: deposit.id, position: "1" }
    } } }
    invoice.reload
    assert_equal 20_000, invoice.amount_excl_vat_cents
    assert_equal 24_200, invoice.total_incl_vat_cents
    assert_equal deposit, invoice.lines.find(&:advance?).advance_revenue
    # Le formulaire (React) remontre l'acompte à 100,00 : `field_values.lignes` de l'API.
    assert_equal "100,00", Administratio::ExpensesView.input(invoice.ordered_lines.find(&:advance?).unit_price_cents)
  end

  # Relecture sécurité #83 : supprimer une recette citée comme acompte
  # répond par une alerte, pas par une erreur 500 (clé étrangère).
  test "supprimer une recette déduite comme acompte : refusé avec une alerte" do
    deposit = @hub.revenues.create!(name: "Acompte conception (exemple)", category: "Prestations de services", structure: @structure,
                                    contact: @client, date: Date.new(2026, 3, 14), status: "received", vat_rate: "21",
                                    amount_excl_vat_cents: 10_000, vat_cents: 2_100, total_incl_vat_cents: 12_100, preserve_totals: true)
    invoice = create_draft
    invoice.lines.create!(SalesInvoice.advance_lines_for(deposit).first)
    delete administratio_revenue_path(deposit), params: { deletion_reason: "Erreur de saisie (exemple)" }
    assert_redirected_to administratio_revenue_path(deposit)
    assert flash[:alert].present?
    assert Revenue.exists?(deposit.id)
  end

  # Relecture compta #81 : l'écran v1 voit les mêmes bloquants que l'API, et une
  # recette refusée en cours d'émission ne finit pas en erreur 500.
  test "émettre depuis l'écran : exercice clôturé, date antérieure, recette refusée" do
    invoice = @hub.sales_invoices.create!(structure: @structure, contact: @client, title: "Conception", issue_date: Date.new(2025, 12, 20),
                                          lines_attributes: [ { description: "Conception", quantity: 1, unit_price_euros: "100,00", vat_rate: "21" } ])
    @hub.fiscal_years.create!(structure: @structure, starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31)).update_column(:status, "closed")
    post issue_administratio_sales_invoice_path(invoice)
    assert_redirected_to administratio_sales_invoice_path(invoice)
    assert_match(/clôturé/, flash[:alert])
    assert_nil invoice.reload.number

    invoice.update!(issue_date: Date.new(2026, 11, 20))
    post issue_administratio_sales_invoice_path(invoice)
    assert invoice.reload.issued?

    before = @hub.sales_invoices.create!(structure: @structure, contact: @client, title: "Plants", issue_date: Date.new(2026, 11, 2),
                                        lines_attributes: [ { description: "Plants", quantity: 1, unit_price_euros: "10,00", vat_rate: "21" } ])
    post issue_administratio_sales_invoice_path(before)
    assert_match(/20\/11\/2026/, flash[:alert])
    assert_nil before.reload.number

    before.update!(issue_date: Date.new(2026, 11, 25))
    revenue = Revenue.new
    revenue.errors.add(:base, "recette refusée (exemple)")
    origin = SalesInvoice.instance_method(:record_revenue!)
    private = SalesInvoice.private_method_defined?(:record_revenue!)
    begin
      SalesInvoice.define_method(:record_revenue!) { raise ActiveRecord::RecordInvalid, revenue }
      post issue_administratio_sales_invoice_path(before)
    ensure
      SalesInvoice.define_method(:record_revenue!, origin)
      SalesInvoice.send(:private, :record_revenue!) if private
    end
    assert_redirected_to administratio_sales_invoice_path(before)
    assert_match(/recette refusée/, flash[:alert])
    assert_equal [ nil, "draft" ], [ before.reload.number, before.status ]
  end
end
