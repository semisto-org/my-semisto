require "test_helper"

# v2 : les Dépenses d'Administratif en ÉDITION. La cellule (même liste blanche et
# mêmes gestes que la v1 `PATCH /administratio/expenses/:id/champ`), le
# formulaire du tiroir (Nouvelle dépense, Modifier, Dupliquer), la suppression
# encadrée, le retrait d'un justificatif, le journal de la pièce, et le verrou
# d'exercice clôturé sous son code `fiscal_year_closed`.
class ApiMyAdministratifDepensesEditionTest < ActionDispatch::IntegrationTest
  URL = "/api/v1/my/administratif/depenses".freeze
  MEME_ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @asbl = structures(:semisto_asbl)
  end

  def depense(nom = "Plants de haie", euros: 100, status: "processing", date: Date.current, **attrs)
    @hub.expenses.create!(name: nom, amount_excl_vat_euros: euros.to_s, vat_rate: "21", status: status,
                          payment_type: "bank_transfer", invoice_date: date, structure: @asbl, **attrs)
  end

  def champ(piece, field, value)
    patch "#{URL}/#{piece.id}/champ", params: { field: field, value: value }, as: :json, headers: MEME_ORIGINE
    JSON.parse(response.body)
  end

  def cloturer(annee)
    @hub.fiscal_years.create!(structure: @asbl, starts_on: Date.new(annee, 1, 1), ends_on: Date.new(annee, 12, 31))
        .update_column(:status, "closed")
  end

  test "sans le grant administratio : 403 partout, rien d'écrit" do
    piece = depense
    InterfaceGrant.where(user: @user, interface: "administratio").delete_all
    champ(piece, "name", "Autre")
    assert_response :forbidden
    get "#{URL}/formulaire"
    assert_response :forbidden
    post URL, params: { name: "X", amount_euros: "1" }, as: :json, headers: MEME_ORIGINE
    assert_response :forbidden
    delete "#{URL}/#{piece.id}", headers: MEME_ORIGINE
    assert_response :forbidden
    assert_equal "Plants de haie", piece.reload.name
  end

  test "la cellule : un champ de la liste blanche, la rangée rendue à jour" do
    piece = depense
    corps = champ(piece, "name", "  Godets  ")
    assert_response :success
    assert_equal "Godets", corps.dig("ligne", "name")
    assert_equal "Godets", corps.dig("ligne", "valeurs", "name")

    champ(piece, "status", "paid")
    assert_equal "paid", piece.reload.status

    champ(piece, "invoice_date", "2026-03-04")
    assert_equal Date.new(2026, 3, 4), piece.reload.invoice_date

    pole = @hub.poles.where(enabled: true).first || @hub.poles.create!(label: "Design Lab", canonical_key: "design_lab")
    corps = champ(piece, "pole_ids", [ pole.id.to_s ])
    assert_equal [ pole.id.to_s ], corps.dig("ligne", "valeurs", "pole_ids")

    # Un champ hors liste blanche ne s'écrit pas.
    corps = champ(piece, "structure_id", structures(:yggdrasil).id)
    assert_response :unprocessable_content
    assert_equal "invalid", corps.dig("error", "code")
    assert_equal @asbl.id, piece.reload.structure_id
  end

  test "la cellule montant lit les milliers ; illisible, 422 avec le message du champ, jamais 0" do
    piece = depense(euros: 100)
    corps = champ(piece, "amount_excl_vat", "1.234,56")
    assert_response :success
    assert_equal 123_456, corps.dig("ligne", "amount_excl_vat")
    assert_equal "1234,56", corps.dig("ligne", "valeurs", "amount_excl_vat")

    corps = champ(piece, "total_incl_vat", "1 210,00")
    assert_equal 121_000, piece.reload.total_incl_vat_cents
    assert_equal 100_000, piece.amount_excl_vat_cents

    corps = champ(piece, "amount_excl_vat", "douze")
    assert_response :unprocessable_content
    assert_equal "invalid", corps.dig("error", "code")
    assert_equal "amount_excl_vat", corps.dig("error", "field")
    assert_match(/\A.+ : /, corps.dig("error", "messages").first)
    assert_equal 100_000, piece.reload.amount_excl_vat_cents
  end

  test "la cellule fournisseur et projet : un contact et un projet DU hub seulement" do
    piece = depense
    contact = @hub.contacts.create!(kind: "organisation", organisation_name: "Pépinière Exemple")
    corps = champ(piece, "supplier_contact_id", contact.id.to_s)
    assert_equal "Pépinière Exemple", corps.dig("ligne", "supplier", "nom")
    assert_equal "Pépinière Exemple", piece.reload.supplier

    ailleurs = hubs(:catalunya).contacts.create!(kind: "organisation", organisation_name: "Ailleurs")
    champ(piece, "supplier_contact_id", ailleurs.id.to_s)
    assert_response :not_found
    assert_equal contact.id, piece.reload.supplier_contact_id

    projet = @hub.projects.active.where(is_template: false).first
    corps = champ(piece, "project_id", projet.id.to_s)
    assert_response :success
    assert_equal projet.id.to_s, corps.dig("ligne", "valeurs", "project_id")
    assert_equal [ piece.amount_excl_vat_cents ], piece.allocations.reload.map(&:amount_cents)
  end

  test "exercice clôturé : la cellule, la modification et la suppression répondent fiscal_year_closed" do
    an = Date.current.year - 1
    piece = depense(date: Date.new(an, 3, 10))
    cloturer(an)

    corps = champ(piece, "name", "Corrigée")
    assert_response :unprocessable_content
    assert_equal "fiscal_year_closed", corps.dig("error", "code")

    patch "#{URL}/#{piece.id}", params: { amount_euros: "5" }, as: :json, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert_equal "fiscal_year_closed", response.parsed_body.dig("error", "code")

    delete "#{URL}/#{piece.id}", params: { reason: "Erreur" }, as: :json, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert_equal "fiscal_year_closed", response.parsed_body.dig("error", "code")
    assert_equal "Plants de haie", piece.reload.name

    # L'API privée existante répond sous le même code.
    patch "/api/v1/administratio/expenses/#{piece.id}", params: { name: "Autre" }, as: :json, headers: MEME_ORIGINE
    assert_equal "fiscal_year_closed", response.parsed_body.dig("error", "code")

    get "#{URL}/#{piece.id}"
    assert response.parsed_body.dig("depense", "verrouillee")
    assert_not response.parsed_body.dig("depense", "suppression", "possible")
  end

  test "le formulaire : pièce neuve, pièce à modifier, copie aux montants vides ; les listes du hub" do
    get "#{URL}/formulaire"
    assert_response :success
    f = response.parsed_body["formulaire"]
    assert_nil f.dig("valeurs", "id")
    assert_equal "processing", f.dig("valeurs", "status")
    assert_equal Date.current.iso8601, f.dig("valeurs", "invoice_date")
    assert_includes f.dig("options", "statuts").map { |o| o["cle"] }, "paid"

    # Les contacts et les projets se cherchent (`/my/administratif/contacts`, `/projects`) : le formulaire ne les liste plus.
    assert_nil f.dig("options", "contacts")
    assert_nil f.dig("options", "projets")

    piece = depense("Godets", euros: 1234.5)
    get "#{URL}/formulaire", params: { id: piece.id }
    v = response.parsed_body.dig("formulaire", "valeurs")
    assert_equal piece.id, v["id"]
    assert_equal "1234,50", v["amount_euros"]

    get "#{URL}/formulaire", params: { dupliquer: piece.id }
    v = response.parsed_body.dig("formulaire", "valeurs")
    assert_nil v["id"]
    assert_equal "Godets", v["name"]
    assert_equal "", v["amount_euros"]

    autre = hubs(:catalunya).expenses.create!(name: "Ailleurs", amount_excl_vat_euros: "1", vat_rate: "0", status: "paid")
    get "#{URL}/formulaire", params: { id: autre.id }
    assert_response :not_found
  end

  test "créer, modifier : le montant saisi HT ou TTC avec ses milliers, un justificatif joint, les notes en texte" do
    contact = @hub.contacts.create!(kind: "organisation", organisation_name: "Pépinière Exemple")
    post URL, params: { name: "Godets", structure_id: @asbl.id, status: "processing", vat_rate: "21", vat_included: "false",
                        amount_euros: "12.345,67", supplier_contact_id: contact.id, invoice_date: "2026-11-02",
                        notes: "Ligne 1\nLigne 2", documents: [ fixture_file_upload("facture.png", "image/png") ] },
         headers: MEME_ORIGINE
    assert_response :created
    piece = @hub.expenses.order(:id).last
    assert_equal 1_234_567, piece.amount_excl_vat_cents
    assert_equal 1, piece.documents.attachments.size
    assert_match "Ligne 1<br>Ligne 2", piece.notes.body.to_html
    assert_equal "Godets", response.parsed_body.dig("depense", "libelle")

    patch "#{URL}/#{piece.id}", params: { vat_included: "true", amount_euros: "121" }, as: :json, headers: MEME_ORIGINE
    assert_response :success
    assert_equal 12_100, piece.reload.total_incl_vat_cents
    assert_equal 10_000, piece.amount_excl_vat_cents

    patch "#{URL}/#{piece.id}", params: { amount_euros: "12,3,4" }, as: :json, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert_equal "invalid", response.parsed_body.dig("error", "code")
    assert response.parsed_body.dig("error", "champs", "amount_euros").present?
    assert_equal 10_000, piece.reload.amount_excl_vat_cents

    ailleurs = hubs(:catalunya).contacts.create!(kind: "organisation", organisation_name: "Ailleurs")
    patch "#{URL}/#{piece.id}", params: { supplier_contact_id: ailleurs.id }, as: :json, headers: MEME_ORIGINE
    assert_response :not_found
    assert_equal contact.id, piece.reload.supplier_contact_id
  end

  test "une ligne multi-taux existante saisie illisible : 422 montant_illisible, jamais l'ancien montant en silence" do
    piece = @hub.expenses.create!(name: "Facture mixte", status: "paid", structure: @asbl,
                                  lines_attributes: [ { label: "Biens", amount_euros: "100", vat_rate: "6" } ])
    ligne = piece.lines.first
    patch "#{URL}/#{piece.id}", params: { lines_attributes: [ { id: ligne.id, label: "Biens", amount_euros: "1.234", vat_rate: "6" } ] },
                                as: :json, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert_equal "invalid", response.parsed_body.dig("error", "code")
    assert_match "1 234,56", response.parsed_body.dig("error", "messages").join(" ")
    assert_equal 10_000, ligne.reload.amount_excl_vat_cents
  end

  test "retirer un justificatif : il quitte la pièce et entre au journal" do
    piece = depense
    piece.documents.attach(fixture_file_upload("facture.png", "image/png"))
    attachment = piece.documents.attachments.first
    delete "#{URL}/#{piece.id}/justificatifs/#{attachment.id}", headers: MEME_ORIGINE
    assert_response :success
    assert_empty response.parsed_body.dig("depense", "justificatifs")
    assert_includes response.parsed_body.dig("depense", "journal").map { |e| e["action"] }, "document_removed"
  end

  test "supprimer : motif exigé pour une pièce numérotée, refusée si rapprochée" do
    brouillon = depense("Brouillon", status: "planned")
    delete "#{URL}/#{brouillon.id}", headers: MEME_ORIGINE
    assert_response :no_content
    assert_not @hub.expenses.exists?(brouillon.id)

    numerotee = depense("Numérotée", status: "paid")
    get "#{URL}/#{numerotee.id}"
    assert response.parsed_body.dig("depense", "suppression", "motif_requis")
    delete "#{URL}/#{numerotee.id}", headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert_equal "undeletable", response.parsed_body.dig("error", "code")
    delete "#{URL}/#{numerotee.id}", params: { reason: "Doublon" }, as: :json, headers: MEME_ORIGINE
    assert_response :no_content

    rapprochee = depense("Rapprochée", status: "paid")
    tx = CashAccount.caisse_for(@hub).transactions.create!(date: Date.current, amount_cents: -rapprochee.total_incl_vat_cents)
    tx.reconcile_with!(rapprochee)
    get "#{URL}/#{rapprochee.id}"
    assert_not response.parsed_body.dig("depense", "suppression", "possible")
    delete "#{URL}/#{rapprochee.id}", params: { reason: "Doublon" }, as: :json, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert @hub.expenses.exists?(rapprochee.id)
  end

  test "la fiche porte son journal ; la rangée et la fiche, les logos des comptes rapprochés" do
    piece = depense(status: "paid")
    champ(piece, "name", "Godets")
    get "#{URL}/#{piece.id}"
    journal = response.parsed_body.dig("depense", "journal")
    assert_equal %w[created updated], journal.map { |e| e["action"] }
    assert_includes journal.last["changements"].map { |c| c["apres"] }, "Godets"
    assert_not_includes response.body, "—"

    stripe = @hub.cash_accounts.create!(name: "Stripe", kind: "bank")
    tx = stripe.transactions.create!(date: Date.current, amount_cents: -piece.total_incl_vat_cents, source: "manual", currency: "EUR")
    tx.reconcile_with!(piece)
    get "#{URL}/#{piece.id}"
    assert_equal [ { "nom" => "Stripe", "logo" => "stripe" } ], response.parsed_body.dig("depense", "comptes").map { |c| c.slice("nom", "logo") }
    get URL
    rangee = response.parsed_body.dig("administratif_depenses", "lignes").find { |r| r["id"] == piece.id }
    assert_equal 1, rangee["rapprochements"]
    assert_equal "stripe", rangee.dig("comptes", 0, "logo")
  end
end
