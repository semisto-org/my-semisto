require "test_helper"

# Administratio — « Dupliquer » une dépense ou une recette (2026-10-22, demande de
# Michael) : le formulaire de création part d'une copie qui reprend les champs
# administratifs (pôle, catégorie, structure, taux, contrepartie, ventilation…)
# mais ni le numéro, ni la date, ni les justificatifs, ni le paiement.
class AdministratioDupliquerPieceTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @structure = structures(:yggdrasil)
    @poles = [ @hub.poles.create!(label: "Academy", canonical_key: "academy", position: 0, enabled: true),
               @hub.poles.create!(label: "Design Lab", canonical_key: "design", position: 1, enabled: true) ]
    @projet = Project.create!(hub: @hub, name: "Jardin Dupont", kind: "design", creator: @user)
    @contact = Contact.create!(hub: @hub, organisation_name: "Jardinerie du Bocq")
  end

  test "la copie d'une dépense reprend les champs administratifs et laisse le reste" do
    source = @hub.expenses.create!(
      name: "Abonnement Notion", supplier: "Notion Labs", supplier_contact: @contact, structure: @structure,
      pole_ids: @poles.map(&:id), category: "Logiciels", expense_type: "services_and_goods", billing_zone: "intra_eu",
      amount_excl_vat_euros: "100", vat_rate: "21", payment_type: "bank_card", status: "paid",
      invoice_date: Date.new(2026, 9, 3), payment_date: Date.new(2026, 9, 4), notes: "<p>Mensuel</p>",
      allocations_attributes: [ { project_id: @projet.id, amount_euros: "60", note: "part design" } ]
    )
    source.documents.attach(io: StringIO.new("%PDF-1.4"), filename: "facture.pdf", content_type: "application/pdf")
    assert source.reload.numbered?

    copie = source.duplicata
    assert copie.new_record?
    assert_equal [ "Abonnement Notion", "Notion Labs", @contact.id, @structure.id, "Logiciels", "intra_eu", "21", nil, nil ],
                 [ copie.name, copie.supplier, copie.supplier_contact_id, copie.structure_id, copie.category,
                   copie.billing_zone, copie.vat_rate, copie.amount_excl_vat_cents, copie.total_incl_vat_cents ]
    assert_equal @poles.map(&:id).sort, copie.pole_ids.sort
    assert_equal [ [ @projet.id, nil, "part design" ] ], copie.allocations.map { |a| [ a.project_id, a.amount_cents, a.note ] }
    assert_equal "Mensuel", copie.notes.to_plain_text
    assert_equal [ Date.current, "processing", nil, nil, false ],
                 [ copie.invoice_date, copie.status, copie.payment_date, copie.piece_number, copie.documents.attached? ]

    get new_administratio_expense_path(dupliquer: source.id)
    assert_response :success
    assert_select "h1", text: I18n.t("administratio.duplication.titre_depense")
    assert_select "[data-testid=bandeau-duplication]", text: /#{Regexp.escape(source.piece_reference)}/
    assert_select "input[name='expense[name]'][value='Abonnement Notion']"
    assert_select "input[name='expense[category]'][value='Logiciels']"
    # Michael, 2026-10-22 — les montants restent vides.
    assert_select "input[name='expense[amount_euros]']:not([value])"
    @poles.each { |p| assert_select "input[name='expense[pole_ids][]'][value='#{p.id}'][checked]" }
  end

  test "enregistrer la copie d'une dépense crée une nouvelle pièce, avec son propre numéro" do
    source = @hub.expenses.create!(name: "Loyer", supplier: "Les 4 Sources", structure: @structure, pole_ids: [ @poles.first.id ],
                                   category: "Loyer", amount_excl_vat_euros: "300", vat_rate: "exempt",
                                   payment_type: "bank_transfer", status: "paid", invoice_date: Date.new(2026, 9, 1))
    assert_difference -> { @hub.expenses.count }, 1 do
      post administratio_expenses_path, params: { expense: {
        name: "Loyer", supplier: "Les 4 Sources", structure_id: @structure.id, pole_ids: [ @poles.first.id ], category: "Loyer",
        amount_excl_vat_euros: "300", vat_rate: "exempt", payment_type: "bank_transfer", status: "processing",
        invoice_date: Date.current, expense_type: "services_and_goods", billing_zone: "belgium"
      } }
    end
    copie = @hub.expenses.order(:id).last
    assert copie.numbered?
    refute_equal source.reload.piece_reference, copie.piece_reference
    assert_equal [ @poles.first.id ], copie.pole_ids
  end

  test "la copie d'une recette reprend client, pôle, catégorie, rubrique et lignes, sans montants" do
    source = @hub.revenues.create!(
      name: "Formation taille", contact: @contact, structure: @structure, pole: @poles.first, category: "Formations",
      legal_rubric: "subsides", contribution_euros: "50", payment_method: "bank_transfer", status: "received",
      date: Date.new(2026, 9, 10), received_at: Date.new(2026, 9, 12), vat_rate: Revenue::MULTI_RATE,
      lines_attributes: [ { label: "Inscription", amount_euros: "200", vat_rate: "21" },
                          { label: "Repas", amount_euros: "30", vat_rate: "6" } ],
      allocations_attributes: [ { project_id: @projet.id, amount_euros: "230" } ]
    )

    copie = source.duplicata
    assert_equal [ "Formation taille", @contact.id, @structure.id, @poles.first.id, "Formations", "subsides", nil, Revenue::MULTI_RATE ],
                 [ copie.name, copie.contact_id, copie.structure_id, copie.pole_id, copie.category, copie.legal_rubric,
                   copie.contribution_cents, copie.vat_rate ]
    assert_equal [ [ "Inscription", "21", nil ], [ "Repas", "6", nil ] ],
                 copie.lines.map { |l| [ l.label, l.vat_rate, l.amount_excl_vat_cents ] }
    assert_equal [ [ @projet.id, nil ] ], copie.allocations.map { |a| [ a.project_id, a.amount_cents ] }
    assert_equal [ Date.current, "draft", nil, nil ], [ copie.date, copie.status, copie.received_at, copie.piece_number ]

    get new_administratio_revenue_path(dupliquer: source.id)
    assert_response :success
    assert_select "h1", text: I18n.t("administratio.duplication.titre_recette")
    assert_select "select[name='revenue[legal_rubric]'] option[selected][value='subsides']"
    assert_select "input[name='revenue[lines_attributes][0][label]'][value='Inscription']"
    assert_select "input[name='revenue[lines_attributes][0][amount_euros]']:not([value])"
    assert_select "input[name='revenue[contribution_euros]']:not([value])"
  end

  test "la fiche et la page d'édition proposent « Dupliquer »" do
    ex = @hub.expenses.create!(name: "X", amount_excl_vat_euros: "10", vat_rate: "0", payment_type: "bank_transfer", status: "processing")
    rev = @hub.revenues.create!(name: "Y", amount_excl_vat_euros: "10", vat_rate: "0", status: "draft")
    get administratio_expense_path(ex), headers: { "Turbo-Frame" => "document_modal" }
    assert_select "a[data-testid=expense-detail-duplicate][href=?]", new_administratio_expense_path(dupliquer: ex.id)
    get edit_administratio_expense_path(ex)
    assert_select "a[data-testid=expense-edit-duplicate][href=?]", new_administratio_expense_path(dupliquer: ex.id)
    get administratio_revenue_path(rev), headers: { "Turbo-Frame" => "document_modal" }
    assert_select "a[data-testid=revenue-detail-duplicate][href=?]", new_administratio_revenue_path(dupliquer: rev.id)
    get edit_administratio_revenue_path(rev)
    assert_select "a[data-testid=revenue-edit-duplicate][href=?]", new_administratio_revenue_path(dupliquer: rev.id)
  end

  test "on ne duplique pas la pièce d'un autre hub" do
    autre = hubs(:catalunya).expenses.create!(name: "Ailleurs", amount_excl_vat_euros: "10", vat_rate: "0",
                                              payment_type: "bank_transfer", status: "processing")
    get new_administratio_expense_path(dupliquer: autre.id)
    assert_response :not_found
  end
end
