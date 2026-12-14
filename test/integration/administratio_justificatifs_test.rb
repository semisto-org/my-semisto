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
