require "test_helper"

# Les règles que portaient les tests des pages « Nouvelle dépense », « Modifier »
# et « Nouvelle recette » v1 (retirées par la redirection vers le tiroir React),
# reprises sur l'API que les formulaires lisent : les taux du hub, les catégories
# du référentiel, la rubrique des comptes annuels, les notes riches, la
# recette saisie TVA comprise, les justificatifs listés, le projet cherché.
class ApiMyAdministrationFormRulesV1Test < ActionDispatch::IntegrationTest
  EXPENSES = "/api/v1/my/administration/expenses".freeze
  REVENUES = "/api/v1/my/administration/revenues".freeze
  SAME_ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @asbl = structures(:semisto_asbl)
  end

  def options(url, **params)
    get "#{url}/form", params: params
    assert_response :success
    response.parsed_body.dig("form", "options")
  end

  def field_values(url, **params)
    get "#{url}/form", params: params
    response.parsed_body.dig("form", "field_values")
  end

  test "le formulaire de dépense propose les taux du hub, pas la liste belge" do
    @hub.update!(vat_rates_text: "0, 4, 21")
    keys = options(EXPENSES)["rate"].map { _1["key"] }
    assert_includes keys, "4"
    assert_not_includes keys, "6"
    assert_includes keys, "exempt", "la clé universelle est toujours là"
  end

  test "les catégories actives alimentent les deux formulaires, par sorte, sans celles d'un autre hub" do
    @hub.finance_categories.create!(label: "Loyer", kind: "expense", position: 0)
    @hub.finance_categories.create!(label: "Subsides", kind: "revenue", position: 1)
    @hub.finance_categories.create!(label: "Divers", kind: "both", position: 2)
    @hub.finance_categories.create!(label: "Obsolète", kind: "expense", position: 3, enabled: false)
    hubs(:catalunya).finance_categories.create!(label: "Secret d'un autre hub", kind: "both")

    expenses = options(EXPENSES)["categories"]
    assert_includes expenses, "Loyer"
    assert_includes expenses, "Divers"
    [ "Subsides", "Obsolète", "Secret d'un autre hub" ].each { assert_not_includes expenses, _1 }

    revenues = options(REVENUES)["categories"]
    assert_includes revenues, "Subsides"
    assert_includes revenues, "Divers"
    [ "Loyer", "Obsolète", "Secret d'un autre hub" ].each { assert_not_includes revenues, _1 }
  end

  test "une catégorie hors référentiel reste acceptée à la saisie" do
    assert_difference -> { @hub.expenses.count }, 1 do
      post EXPENSES, params: { name: "Achat imprévu", structure_id: @asbl.id, status: "paid", vat_rate: "21", amount_euros: "42",
                               category: "Catégorie inventée", invoice_date: "2026-11-02" }, as: :json, headers: SAME_ORIGIN
    end
    assert_response :created
    assert_equal "Catégorie inventée", @hub.expenses.order(:id).last.category
    assert_empty @hub.finance_categories.where(label: "Catégorie inventée")
  end

  test "la recette choisit sa rubrique des comptes annuels, subsides compris, et elle s'enregistre" do
    assert_includes options(REVENUES)["sections"].map { _1["key"] }, "subsides"
    post REVENUES, params: { name: "Don Fondation", category: "Formations", legal_rubric: "dons_legs", amount_euros: "100", vat_rate: "0",
                             status: "received", date: Date.current.iso8601, structure_id: @asbl.id, payment_method: "bank_transfer" },
         as: :json, headers: SAME_ORIGIN
    assert_response :created
    assert_equal "dons_legs", @hub.revenues.find_by!(name: "Don Fondation").legal_rubric
  end

  test "les notes riches : le formulaire rend le HTML, l'enregistrement le garde (gras, liste), le texte brut reste accepté" do
    record = @hub.expenses.create!(name: "Godets", amount_excl_vat_euros: "10", vat_rate: "0", status: "paid", structure: @asbl,
                                  payment_type: "bank_transfer", invoice_date: Date.current)
    patch "#{EXPENSES}/#{record.id}", params: { notes_html: "<div><strong>Important</strong><ul><li>un</li></ul></div>" }, as: :json, headers: SAME_ORIGIN
    assert_response :success
    assert_includes record.reload.notes.body.to_html, "<strong>Important</strong>"
    v = field_values(EXPENSES, id: record.id)
    assert_includes v["notes_html"], "<strong>Important</strong>"

    revenue = @hub.revenues.create!(name: "Atelier", amount_excl_vat_euros: "10", vat_rate: "0", status: "confirmed", structure: @asbl,
                                    payment_method: "bank_transfer", date: Date.current)
    patch "#{REVENUES}/#{revenue.id}", params: { notes_html: "<div><em>Ancienne</em></div>" }, as: :json, headers: SAME_ORIGIN
    assert_response :success
    assert_includes field_values(REVENUES, id: revenue.id)["notes_html"], "<em>Ancienne</em>"

    patch "#{REVENUES}/#{revenue.id}", params: { notes: "Ligne 1\nLigne 2" }, as: :json, headers: SAME_ORIGIN
    assert_match "Ligne 1<br>Ligne 2", revenue.reload.notes.body.to_html
  end

  # Arrondi TVA (2026-10-20) : 100,00 € TTC saisi TVAC reste 100,00 € à l'édition.
  test "une recette saisie TVA comprise garde son TTC au cent et se rouvre en mode TTC" do
    post REVENUES, params: { name: "Formation", amount_euros: "100", vat_included: "true", vat_rate: "21", payment_method: "bank_transfer",
                             status: "confirmed", date: Date.current.iso8601, structure_id: @asbl.id }, as: :json, headers: SAME_ORIGIN
    assert_response :created
    rev = @hub.revenues.order(:id).last
    assert rev.vat_included?
    assert_equal [ 8_264, 1_736, 10_000 ], [ rev.amount_excl_vat_cents, rev.vat_cents, rev.total_incl_vat_cents ]
    v = field_values(REVENUES, id: rev.id)
    assert_equal [ true, "100,00" ], v.values_at("vat_included", "amount_euros")
  end

  test "les justificatifs joints sont listés dans le formulaire d'édition, un par pièce" do
    record = @hub.expenses.create!(name: "Facture fournisseur", amount_excl_vat_euros: "100", vat_rate: "21", status: "paid", structure: @asbl,
                                  payment_type: "bank_transfer", invoice_date: Date.current)
    %w[facture.pdf preuve.pdf].each { |name| record.documents.attach(io: StringIO.new("x"), filename: name, content_type: "application/pdf") }
    assert_equal %w[facture.pdf preuve.pdf], field_values(EXPENSES, id: record.id)["receipts"].pluck("name")

    revenue = @hub.revenues.create!(name: "Formation", amount_excl_vat_euros: "100", vat_rate: "0", status: "confirmed", structure: @asbl,
                                    payment_method: "bank_transfer", date: Date.current)
    assert_equal [], field_values(REVENUES, id: revenue.id)["receipts"]
    revenue.documents.attach(io: StringIO.new("x"), filename: "bon.pdf", content_type: "application/pdf")
    assert_equal %w[bon.pdf], field_values(REVENUES, id: revenue.id)["receipts"].pluck("name")
  end

  test "Dupliquer : la copie reprend catégorie, pôles, rubrique et lignes, mais jamais les montants" do
    poles = [ @hub.poles.create!(label: "Academy", canonical_key: "academy", position: 0, enabled: true),
              @hub.poles.create!(label: "Design", canonical_key: "design", position: 1, enabled: true) ]
    source = @hub.expenses.create!(name: "Abonnement Notion", supplier: "Notion Labs", structure: @asbl, category: "Logiciels", pole_ids: poles.map(&:id),
                                   amount_excl_vat_euros: "100", vat_rate: "21", payment_type: "bank_transfer", status: "paid", invoice_date: Date.new(2026, 9, 1))
    v = field_values(EXPENSES, duplicate: source.id)
    assert_equal [ nil, "Abonnement Notion", "Logiciels", "" ], v.values_at("id", "name", "category", "amount_euros")
    assert_equal poles.map { _1.id.to_s }.sort, v["pole_ids"].sort

    revenue = @hub.revenues.create!(name: "Formation taille", structure: @asbl, category: "Formations", legal_rubric: "subsides", contribution_euros: "50",
                                    payment_method: "bank_transfer", status: "received", date: Date.new(2026, 9, 10), received_at: Date.new(2026, 9, 12),
                                    vat_rate: Revenue::MULTI_RATE,
                                    lines_attributes: [ { label: "Inscription", amount_euros: "200", vat_rate: "21" } ])
    v = field_values(REVENUES, duplicate: revenue.id)
    assert_equal [ nil, "subsides", "", "draft" ], v.values_at("id", "legal_rubric", "contribution_euros", "status")
    assert_equal [ [ "Inscription", "" ] ], v["lines"].map { [ _1["label"], _1["amount_euros"] ] }
  end

  test "une recette d'un autre hub ne s'ouvre pas dans le formulaire de recette (404)" do
    elsewhere = hubs(:catalunya).revenues.create!(name: "Ailleurs", amount_excl_vat_euros: "1", vat_rate: "0", status: "draft", date: Date.current)
    get "#{REVENUES}/form", params: { id: elsewhere.id }
    assert_response :not_found
  end

  # ── Notes : la règle des corps riches (assainies, pièces d'un autre hub retirées, corps illisibles gardés) ──

  TRAP = %(<p onclick="alert(1)">Bonjour<script>alert(2)</script><img src="x" onerror="alert(3)"> <strong>gras</strong></p>).freeze
  IMAGE_RELATIVE = %(<p>Avant</p><img src="pomme.png">).freeze

  def sgid_of_another_hub
    elsewhere = hubs(:catalunya).expenses.create!(name: "Ailleurs", amount_excl_vat_euros: "1", vat_rate: "0", status: "paid",
                                                 payment_type: "bank_transfer", invoice_date: Date.current)
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("secret"), filename: "secret.txt", content_type: "text/plain")
    elsewhere.notes = %(<action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>)
    elsewhere.save!
    blob.attachable_sgid
  end

  def checks_sanitized_notes(record, url)
    sgid = sgid_of_another_hub
    patch "#{url}/#{record.id}", params: { notes_html: TRAP + %(<action-text-attachment sgid="#{sgid}"></action-text-attachment>) },
                                as: :json, headers: SAME_ORIGIN
    assert_response :success
    record.reload
    assert_empty record.notes.body.attachments, "le fichier d'un autre hub ne s'attache pas"
    [ record.notes.to_s, field_values(url, id: record.id)["notes_html"] ].each do |html|
      %w[<script onclick onerror secret.txt].each { |reason| assert_not_includes html, reason }
      assert_includes html, "<strong>gras</strong>"
    end
  end

  test "dépense : les notes riches sont assainies et le fichier d'un autre hub est retiré" do
    record = @hub.expenses.create!(name: "Godets", amount_excl_vat_euros: "10", vat_rate: "0", status: "paid", structure: @asbl,
                                  payment_type: "bank_transfer", invoice_date: Date.current)
    checks_sanitized_notes(record, EXPENSES)
  end

  test "recette : les notes riches sont assainies et le fichier d'un autre hub est retiré" do
    revenue = @hub.revenues.create!(name: "Atelier", amount_excl_vat_euros: "10", vat_rate: "0", status: "confirmed", structure: @asbl,
                                    payment_method: "bank_transfer", date: Date.current)
    checks_sanitized_notes(revenue, REVENUES)
  end

  test "création : les notes riches d'une pièce neuve sont assainies aussi" do
    post EXPENSES, params: { name: "Neuve", structure_id: @asbl.id, status: "paid", vat_rate: "0", amount_euros: "5", invoice_date: "2026-11-02",
                             payment_type: "bank_transfer", notes_html: TRAP }, as: :json, headers: SAME_ORIGIN
    assert_response :created
    html = @hub.expenses.order(:id).last.notes.to_s
    %w[<script onclick onerror].each { |reason| assert_not_includes html, reason }
    assert_includes html, "<strong>gras</strong>"
  end

  test "dépense : des notes que l'éditeur ne sait pas garder sont signalées et ne s'écrasent pas depuis l'écran (422 notes_not_editable)" do
    record = @hub.expenses.create!(name: "Godets", amount_excl_vat_euros: "10", vat_rate: "0", status: "paid", structure: @asbl,
                                  payment_type: "bank_transfer", invoice_date: Date.current, notes: "<p>Avant</p>")
    assert field_values(EXPENSES, id: record.id)["notes_editable"]
    ActionText::RichText.where(record: record, name: "notes").update_all(body: IMAGE_RELATIVE)
    v = field_values(EXPENSES, id: record.id)
    assert_equal false, v["notes_editable"]
    assert_not_includes v["notes_html"], "<script"

    patch "#{EXPENSES}/#{record.id}", params: { name: "Godets bis", notes_html: "<p>Écrasé</p>" }, as: :json, headers: SAME_ORIGIN
    assert_response :unprocessable_content
    assert_equal "notes_not_editable", response.parsed_body.dig("error", "code")
    assert_equal "Godets", record.reload.name, "rien n'est écrit"
    assert_includes record.notes.body.to_html, "pomme.png"

    patch "#{EXPENSES}/#{record.id}", params: { name: "Godets bis" }, as: :json, headers: SAME_ORIGIN
    assert_response :success, "sans les notes, le reste se modifie"
  end

  test "recette : des notes que l'éditeur ne sait pas garder sont signalées et ne s'écrasent pas depuis l'écran (422 notes_not_editable)" do
    revenue = @hub.revenues.create!(name: "Atelier", amount_excl_vat_euros: "10", vat_rate: "0", status: "confirmed", structure: @asbl,
                                    payment_method: "bank_transfer", date: Date.current, notes: "<p>Avant</p>")
    ActionText::RichText.where(record: revenue, name: "notes").update_all(body: IMAGE_RELATIVE)
    assert_equal false, field_values(REVENUES, id: revenue.id)["notes_editable"]

    patch "#{REVENUES}/#{revenue.id}", params: { notes_html: "<p>Écrasé</p>" }, as: :json, headers: SAME_ORIGIN
    assert_response :unprocessable_content
    assert_equal "notes_not_editable", response.parsed_body.dig("error", "code")
    assert_includes revenue.reload.notes.body.to_html, "pomme.png"
  end
end
