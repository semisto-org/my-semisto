require "test_helper"

# 2026-10-21 — les justificatifs manquants se voient : « Manquant » en rouge sur
# la ligne, le nombre dans le résumé et sur la bascule, une ligne à l'accueil.
# Une recette d'origine interne (comptoir, inscription, cotisation) n'en attend
# pas ; une pièce pas encore entrée dans les comptes non plus.
class AdministratioJustificatifsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
  end

  def recette(nom, status: "confirmed", **attrs)
    @hub.revenues.create!(name: nom, amount_excl_vat_euros: "10", vat_rate: "0", status: status,
                          payment_method: "bank_transfer", date: Date.current, **attrs)
  end

  def depense(nom, status: "processing")
    @hub.expenses.create!(name: nom, amount_excl_vat_euros: "10", vat_rate: "0", status: status,
                          payment_type: "bank_transfer", invoice_date: Date.current)
  end

  test "recettes : Manquant, Interne, et le brouillon qui n'attend rien encore" do
    recette("Facture client")
    recette("Inscription — Focus", origine_interne: "inscription")
    recette("Devis", status: "draft")
    get administratio_revenues_path
    assert_select "[data-testid=revenue-row]", text: /Facture client/ do
      assert_select "[data-testid=revenue-document-no]", text: /Manquant/
    end
    assert_select "[data-testid=revenue-row]", text: /Inscription/ do
      assert_select "[data-testid=revenue-document-interne][title=?]", "Pièce interne : paiement d'inscription"
    end
    assert_select "[data-testid=revenue-row]", text: /Devis/ do
      assert_select "[data-testid=revenue-document-attendu]"
    end
    assert_select "[data-testid=finance-sans-justificatif-compte]", text: /1/
  end

  test "le filtre Sans justificatif laisse de côté l'interne, et la bascule garde les filtres" do
    recette("Facture client")
    recette("Vente comptoir", origine_interne: "comptoir")
    get administratio_revenues_path(q: "a")
    assert_select "[data-testid=finance-sans-justificatif][href=?]", administratio_revenues_path(q: "a", justificatif: "manquant")
    get administratio_revenues_path(justificatif: "manquant")
    assert_select "[data-testid=revenue-row]", count: 1
    assert_select "[data-testid=revenue-row]", text: /Facture client/
  end

  test "dépenses : le nombre ne bouge pas avec l'onglet, et disparaît quand tout est justifié" do
    depense("Facture A", status: "processing")
    depense("Facture B", status: "paid")
    depense("Plus tard", status: "planned")
    get administratio_expenses_path(status: "paid")
    assert_select "[data-testid=finance-sans-justificatif-compte]", text: /2/
    assert_select "[data-testid=liste-justificatifs-manquants]", false # résumé retiré le 2026-11-02
    Expense.find_by(name: "Facture A").documents.attach(io: StringIO.new("%PDF"), filename: "a.pdf", content_type: "application/pdf")
    Expense.find_by(name: "Facture B").documents.attach(io: StringIO.new("%PDF"), filename: "b.pdf", content_type: "application/pdf")
    get administratio_expenses_path(filtres: "aucun") # l'adresse nue rendrait l'onglet retenu
    assert_select "[data-testid=finance-sans-justificatif]"
    assert_select "[data-testid=finance-sans-justificatif-compte]", false
  end

  test "l'accueil compte les pièces sans justificatif et mène à la liste filtrée" do
    depense("Facture A")
    recette("Facture client")
    recette("Cotisation 2026", origine_interne: "cotisation")
    lignes = AdministratioAccueil.new(hub: @hub, user: @user).a_traiter.index_by(&:key)
    assert_equal 1, lignes[:depenses_sans_justificatif].count
    assert_equal 1, lignes[:recettes_sans_justificatif].count
    assert_equal [ :revenues, { justificatif: "manquant" } ], lignes[:recettes_sans_justificatif].path_params
  end

  test "les encaissements d'inscription et les ventes du comptoir posent leur origine" do
    contact = @hub.contacts.create!(kind: "person", first_name: "Léa", email: "lea@example.com")
    participant = Participant.create!(contact: contact, status: "registered", source: "manual")
    participant.payments.create!(amount_cents: 5000, status: "pending", stripe_payment_intent_id: "pi_orig").mark_paid!
    assert_equal "inscription", Revenue.order(:id).last.origine_interne
    refute Revenue.order(:id).last.justificatif_requis?
  end
end
