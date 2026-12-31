require "test_helper"

# v2 : les Recettes d'Administratif (`/api/v1/my/administration/revenues`), sur le
# patron des Dépenses. La liste (mêmes filtres, comptes et totaux que l'écran v1
# `/administratio/revenues`, un seul pôle par recette), la fiche (client, facture
# de vente et son envoi Peppol, import Peppol, origine interne, journal), le
# formulaire, la cellule (liste blanche v1), la suppression encadrée et le verrou
# d'exercice clôturé ; la garde (grant `administratio` du hub courant), rien
# d'un autre hub.
class ApiMyAdministratifRecettesTest < ActionDispatch::IntegrationTest
  URL = "/api/v1/my/administration/revenues".freeze
  MEME_ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @asbl = structures(:semisto_asbl)
  end

  teardown { Administratio::RecettesVue.plafond = Administratio::RecettesVue::PLAFOND }

  def recette(name = "Atelier greffe", euros = 100, status: "confirmed", date: Date.current, **attrs)
    @hub.revenues.create!(name: name, amount_excl_vat_euros: euros.to_s, vat_rate: "0", status: status,
                          payment_method: "bank_transfer", date: date, structure: @asbl, **attrs)
  end

  def lire(params = {})
    get URL, params: params
    assert_response :success
    response.parsed_body["administratif_recettes"]
  end

  def champ(record, field, value)
    patch "#{URL}/#{record.id}/field", params: { field: field, value: value }, as: :json, headers: MEME_ORIGINE
    response.parsed_body
  end

  def cloturer(year)
    @hub.fiscal_years.create!(structure: @asbl, starts_on: Date.new(year, 1, 1), ends_on: Date.new(year, 12, 31))
        .update_column(:status, "closed")
  end

  def contact(name, hub: @hub) = hub.contacts.create!(kind: "organisation", organisation_name: name)

  test "sans le grant administratio : 403 partout, rien d'écrit" do
    record = recette
    InterfaceGrant.where(user: @user, interface: "administratio").delete_all
    get URL
    assert_response :forbidden
    get "#{URL}/#{record.id}"
    assert_response :forbidden
    get "#{URL}/form"
    assert_response :forbidden
    post URL, params: { name: "X", amount_euros: "1" }, as: :json, headers: MEME_ORIGINE
    assert_response :forbidden
    champ(record, "name", "Autre")
    assert_response :forbidden
    delete "#{URL}/#{record.id}", headers: MEME_ORIGINE
    assert_response :forbidden
    assert_equal "Atelier greffe", record.reload.name
  end

  test "la liste : onglets de la v1 comptés dans le filtre, client, contribution, totaux, coquille" do
    client = contact("Atelier Vert")
    recette("Atelier greffe", 100, contact: client, contribution_euros: "10")
    recette("Subside", 300, status: "received", payment_method: "cash")
    recette("Brouillon", 50, status: "draft")
    hubs(:catalunya).revenues.create!(name: "Ailleurs", amount_excl_vat_euros: "9", vat_rate: "0", status: "confirmed", date: Date.current)

    l = lire
    assert_equal %w[Brouillon Subside Atelier\ greffe].sort, l["lignes"].map { |r| r["name"] }.sort
    assert_equal [ nil, "confirmed", "draft", "received" ], l["onglets"].map { |o| o["cle"] }
    assert_equal [ 3, 1, 1, 1 ], l["onglets"].map { |o| o["nombre"] }
    assert_equal "revenues", l.dig("colonnes", "table")
    assert_includes l.dig("colonnes", "ordre"), "client"
    assert_equal 45_000, l.dig("totaux", "total_incl_vat")
    assert l["barre"].present?

    workshop = l["lignes"].find { |r| r["name"] == "Atelier greffe" }
    assert_equal "Atelier Vert", workshop.dig("client", "nom")
    assert_equal "/app/administration/suppliers?contact=#{client.id}", workshop.dig("client", "url")
    assert_equal 1_000, workshop["contribution"]
    assert_equal client.id.to_s, workshop.dig("valeurs", "contact_id")
    assert lire.dig("lignes").find { |r| r["name"] == "Subside" }["especes"]

    collected = lire(status: "received")
    assert_equal [ "Subside" ], collected["lignes"].map { |r| r["name"] }
    assert_equal 3, collected["onglets"].first["nombre"], "les onglets comptent sans le statut"
    assert_not_includes response.body, "—"
  end

  test "les filtres : un seul pôle ou « sans pôle », projet ventilé, montant, recherche" do
    pole = @hub.poles.create!(label: "Design Lab", canonical_key: "design_lab_t")
    project = Project.create!(hub: @hub, name: "Jardin Dupont", kind: "design", creator: @user)
    with = recette("Design jardin", 1_000, pole: pole)
    with.update!(allocations_attributes: [ { project_id: project.id, amount_euros: "1000" } ])
    recette("Sans pôle", 20)

    l = lire(pole_id: pole.id)
    assert_equal [ "Design jardin" ], l["lignes"].map { |r| r["name"] }
    assert_equal "Design Lab", l["lignes"].first.dig("pole", "nom")
    assert_equal [ "Sans pôle" ], lire(pole_id: "aucun")["lignes"].map { |r| r["name"] }
    assert_equal [ "Design jardin" ], lire(project_id: project.id)["lignes"].map { |r| r["name"] }
    assert_equal [ project.name ], lire["lignes"].find { |r| r["name"] == "Design jardin" }["project"]
    assert_equal [ "Design jardin" ], lire(montant_min: "999,99")["lignes"].map { |r| r["name"] }
    assert_equal [ "Sans pôle" ], lire(q: "sans")["lignes"].map { |r| r["name"] }
  end

  test "origine interne : pas de justificatif attendu, ni dans « sans justificatif »" do
    recette("Vente du comptoir", 12, status: "received", origine_interne: "comptoir")
    recette("Facture design", 500, status: "received")
    l = lire
    counter_sale = l["lignes"].find { |r| r["name"] == "Vente du comptoir" }
    assert_equal "interne", counter_sale.dig("piece", "etat")
    assert_match "comptoir", counter_sale.dig("piece", "titre")
    assert_equal "manquant", l["lignes"].find { |r| r["name"] == "Facture design" }.dig("piece", "etat")
    assert_equal 1, l.dig("filtres", "sans_justificatif")
    assert_equal [ "Facture design" ], lire(justificatif: "manquant")["lignes"].map { |r| r["name"] }

    get "#{URL}/#{@hub.revenues.find_by!(name: "Vente du comptoir").id}"
    f = response.parsed_body["recette"]
    assert_not f["justificatif_requis"]
    assert_match "comptoir", f["origine_interne"]
  end

  test "la fiche : client, montants, sa facture et son envoi Peppol, ou « émettre » ; une recette d'un autre hub est introuvable" do
    client = contact("Atelier Vert")
    record = recette("Design jardin", 1_000, contact: client, contribution_euros: "100")
    get "#{URL}/#{record.id}"
    assert_response :success
    f = response.parsed_body["recette"]
    assert_equal [ "Design jardin", 100_000, "Atelier Vert", 10_000 ], [ f["libelle"], f["ttc_cents"], f.dig("client", "nom"), f["contribution_cents"] ]
    assert_nil f["facture"]
    assert_equal "/app/administration/invoices?record=new&revenue=#{record.id}", f["emettre_facture"]
    assert_not f["peppol"]

    invoice = @hub.sales_invoices.create!(structure: @asbl, title: "Design jardin", revenue: record, contact: client)
    invoice.update_columns(sent_at: Time.current, delivery_channel: "peppol", delivery_status: "delivered")
    record.update_column(:billit_order_id, "doc_123")
    get "#{URL}/#{record.id}"
    f = response.parsed_body["recette"]
    assert_equal invoice.label, f.dig("facture", "libelle")
    assert_equal "/app/administration/invoices?record=#{invoice.id}", f.dig("facture", "url")
    assert_equal [ "Peppol", "Livrée" ], [ f.dig("facture", "envoi", "canal"), f.dig("facture", "envoi", "statut", "libelle") ]
    assert_nil f["emettre_facture"]
    assert f["peppol"]
    assert_equal "/app/administration/invoices?record=new&duplicate=#{invoice.id}", f.dig("liens", "dupliquer_facture")
    # Facturée, elle ne se supprime pas (la facture ne s'efface jamais).
    assert_equal [ false, "facturee" ], f["suppression"].values_at("possible", "refus")

    elsewhere = hubs(:catalunya).revenues.create!(name: "Ailleurs", amount_excl_vat_euros: "5", vat_rate: "0", status: "draft", date: Date.current)
    get "#{URL}/#{elsewhere.id}"
    assert_response :not_found
  end

  test "le formulaire : recette neuve aux défauts v1, à modifier, copie aux montants vides ; les listes du hub" do
    get "#{URL}/form"
    assert_response :success
    f = response.parsed_body["formulaire"]
    v = f["valeurs"]
    assert_equal [ nil, "draft", "0", Date.current.iso8601, "" ], v.values_at("id", "status", "vat_rate", "date", "legal_rubric")
    assert_equal Revenue::PAYMENT_METHODS, f.dig("options", "encaissements").map { |o| o["cle"] }
    assert_equal Revenue::LEGAL_RUBRICS, f.dig("options", "rubriques").map { |o| o["cle"] }
    assert_nil f.dig("options", "contacts")

    record = recette("Cotisation 2026", 1234.5, category: "Cotisations", contribution_euros: "12,5")
    get "#{URL}/form", params: { id: record.id }
    v = response.parsed_body.dig("formulaire", "valeurs")
    assert_equal [ record.id, "1234,50", "cotisations", "12,50" ], v.values_at("id", "amount_euros", "legal_rubric", "contribution_euros")

    get "#{URL}/form", params: { duplicate: record.id }
    v = response.parsed_body.dig("formulaire", "valeurs")
    assert_equal [ nil, "Cotisation 2026", "", "", "draft" ], v.values_at("id", "name", "amount_euros", "contribution_euros", "status")

    other = hubs(:catalunya).revenues.create!(name: "Ailleurs", amount_excl_vat_euros: "1", vat_rate: "0", status: "draft", date: Date.current)
    get "#{URL}/form", params: { id: other.id }
    assert_response :not_found
  end

  test "créer, modifier : montants avec milliers, contribution, client du hub, justificatif, notes ; illisible, 422 jamais 0" do
    client = contact("Atelier Vert")
    post URL, params: { name: "Design jardin", structure_id: @asbl.id, status: "confirmed", vat_rate: "21", vat_included: "false",
                        amount_euros: "12.345,67", contribution_euros: "1 000", contact_id: client.id, date: "2026-11-02",
                        payment_method: "bank_transfer", registration_income: "true", notes: "Ligne 1\nLigne 2",
                        documents: [ fixture_file_upload("facture.png", "image/png") ] },
         headers: MEME_ORIGINE
    assert_response :created
    record = @hub.revenues.order(:id).last
    assert_equal [ 1_234_567, 100_000, client.id, true ], [ record.amount_excl_vat_cents, record.contribution_cents, record.contact_id, record.registration_income ]
    assert_equal 1, record.documents.attachments.size
    assert_match "Ligne 1<br>Ligne 2", record.notes.body.to_html
    assert_equal "Design jardin", response.parsed_body.dig("recette", "libelle")

    patch "#{URL}/#{record.id}", params: { vat_included: "true", amount_euros: "12 100", contribution_euros: "10" }, as: :json, headers: MEME_ORIGINE
    assert_response :success, response.body
    assert_equal [ 1_210_000, 1_000_000 ], [ record.reload.total_incl_vat_cents, record.amount_excl_vat_cents ]

    [ { amount_euros: "12,3,4" }, { contribution_euros: "abc" }, { amount_euros: "1.234" } ].each do |body|
      patch "#{URL}/#{record.id}", params: body, as: :json, headers: MEME_ORIGINE
      assert_response :unprocessable_content
      assert_equal "invalid", response.parsed_body.dig("error", "code")
      assert response.parsed_body.dig("error", "champs", body.keys.first.to_s).present?, body
    end
    assert_equal [ 1_000_000, 1_000 ], [ record.reload.amount_excl_vat_cents, record.contribution_cents ]

    elsewhere = contact("Ailleurs", hub: hubs(:catalunya))
    patch "#{URL}/#{record.id}", params: { contact_id: elsewhere.id }, as: :json, headers: MEME_ORIGINE
    assert_response :not_found
    pole_elsewhere = hubs(:catalunya).poles.create!(label: "Ailleurs", canonical_key: "ailleurs_t")
    patch "#{URL}/#{record.id}", params: { pole_id: pole_elsewhere.id }, as: :json, headers: MEME_ORIGINE
    assert_response :not_found
    assert_equal [ client.id, nil ], [ record.reload.contact_id, record.pole_id ]
  end

  test "la cellule : la liste blanche v1 des recettes, un client et un pôle DU hub seulement" do
    record = recette
    client = contact("Atelier Vert")
    body = champ(record, "contact_id", client.id.to_s)
    assert_response :success
    assert_equal "Atelier Vert", body.dig("ligne", "client", "nom")

    champ(record, "contact_id", contact("Ailleurs", hub: hubs(:catalunya)).id.to_s)
    assert_response :not_found
    assert_equal client.id, record.reload.contact_id

    champ(record, "received_at", "2026-03-04")
    assert_equal Date.new(2026, 3, 4), record.reload.received_at
    body = champ(record, "payment_method", "cash")
    assert body.dig("ligne", "especes")
    body = champ(record, "status", "received")
    assert_equal "Encaissée", body.dig("ligne", "status", "libelle")
    pole = @hub.poles.create!(label: "Design Lab", canonical_key: "design_lab_t")
    body = champ(record, "pole_id", pole.id.to_s)
    assert_equal pole.id.to_s, body.dig("ligne", "valeurs", "pole_id")
    body = champ(record, "total_incl_vat", "1 234,56")
    assert_equal 123_456, body.dig("ligne", "total_incl_vat")

    body = champ(record, "amount_excl_vat", "douze")
    assert_response :unprocessable_content
    assert_equal "amount_excl_vat", body.dig("error", "field")

    # Hors liste blanche (la contribution se modifie au formulaire).
    body = champ(record, "contribution_euros", "5")
    assert_response :unprocessable_content
    assert_equal "invalid", body.dig("error", "code")
    assert_equal 0, record.reload.contribution_cents.to_i
  end

  test "exercice clôturé : la cellule, la modification et la suppression répondent fiscal_year_closed" do
    an = Date.current.year - 1
    record = recette(date: Date.new(an, 3, 10))
    cloturer(an)
    body = champ(record, "name", "Corrigée")
    assert_response :unprocessable_content
    assert_equal "fiscal_year_closed", body.dig("error", "code")
    patch "#{URL}/#{record.id}", params: { amount_euros: "5" }, as: :json, headers: MEME_ORIGINE
    assert_equal "fiscal_year_closed", response.parsed_body.dig("error", "code")
    delete "#{URL}/#{record.id}", params: { reason: "Erreur" }, as: :json, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert_equal "fiscal_year_closed", response.parsed_body.dig("error", "code")
    get "#{URL}/#{record.id}"
    assert response.parsed_body.dig("recette", "verrouillee")
    assert_equal "exercice_cloture", response.parsed_body.dig("recette", "suppression", "refus")
    assert_equal "Atelier greffe", record.reload.name
  end

  test "supprimer : motif exigé pour une recette numérotée, refusée si rapprochée ; retirer un justificatif va au journal" do
    draft = recette("Brouillon", status: "draft")
    delete "#{URL}/#{draft.id}", headers: MEME_ORIGINE
    assert_response :no_content

    numbered = recette("Numérotée", status: "received")
    get "#{URL}/#{numbered.id}"
    assert response.parsed_body.dig("recette", "suppression", "motif_requis")
    delete "#{URL}/#{numbered.id}", headers: MEME_ORIGINE
    assert_equal "undeletable", response.parsed_body.dig("error", "code")
    delete "#{URL}/#{numbered.id}", params: { reason: "Doublon" }, as: :json, headers: MEME_ORIGINE
    assert_response :no_content

    reconciled = recette("Rapprochée", status: "received")
    tx = CashAccount.caisse_for(@hub).transactions.create!(date: Date.current, amount_cents: reconciled.total_incl_vat_cents)
    tx.reconcile_with!(reconciled)
    get "#{URL}/#{reconciled.id}"
    f = response.parsed_body["recette"]
    assert_equal [ false, "rapprochee" ], f["suppression"].values_at("possible", "refus")
    assert f["soldee"]
    assert_equal 1, lire["lignes"].find { |r| r["id"] == reconciled.id }["rapprochements"]

    reconciled.documents.attach(fixture_file_upload("facture.png", "image/png"))
    delete "#{URL}/#{reconciled.id}/receipts/#{reconciled.documents.attachments.first.id}", headers: MEME_ORIGINE
    assert_response :success
    assert_empty response.parsed_body.dig("recette", "justificatifs")
    assert_includes response.parsed_body.dig("recette", "journal").map { |e| e["action"] }, "document_removed"
  end

  test "au-delà du plafond, la liste s'arrête et le dit" do
    3.times { |i| recette("Pièce #{i}", 10) }
    Administratio::RecettesVue.plafond = 2
    l = lire
    assert_equal [ 2, 3, true, 3_000 ], [ l["lignes"].size, l["total"], l["tronque"], l.dig("totaux", "total_incl_vat") ]
  end
end
