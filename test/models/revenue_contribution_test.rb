require "test_helper"

# #388 — contribution au fonctionnement de Semisto ASBL portée par la recette
# (reprise du legacy `contribution_semisto_amount`).
class RevenueContributionTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
  end

  def build_revenue(**attrs)
    @hub.revenues.new({ name: "Vente de plants", amount_excl_vat_euros: "100",
                        vat_rate: "6", status: "received" }.merge(attrs))
  end

  test "la contribution vaut 0 par défaut" do
    revenue = build_revenue
    assert revenue.save
    assert_equal 0, revenue.reload.contribution_cents
  end

  test "l'accessor euros accepte la virgule française" do
    revenue = build_revenue(contribution_euros: "12,50")
    assert revenue.save
    assert_equal 1_250, revenue.reload.contribution_cents
    assert_in_delta 12.50, revenue.contribution_euros, 0.001
  end

  test "une saisie illisible ou vide retombe à 0" do
    assert_equal 0, build_revenue(contribution_euros: "n'importe quoi").contribution_cents
    assert_equal 0, build_revenue(contribution_euros: "").contribution_cents
  end

  test "la contribution ne peut pas dépasser le TTC" do
    # HT 100 € à 6 % → TTC 106 €.
    revenue = build_revenue(contribution_euros: "106")
    assert revenue.valid?, revenue.errors.full_messages.join(" / ")

    too_much = build_revenue(contribution_euros: "106,01")
    assert_not too_much.valid?
    assert_match(/dépasser le TTC/, too_much.errors.full_messages.join)
  end

  test "un AVOIR importé (TTC négatif) reste valide sans contribution" do
    # #374 — une note de crédit Peppol porte des montants négatifs. Le plafond ne
    # doit pas se déclencher sur une contribution nulle.
    credit_note = build_revenue(preserve_totals: true)
    credit_note.assign_attributes(amount_excl_vat_cents: -10_000, vat_cents: -600,
                                  total_incl_vat_cents: -10_600)
    assert credit_note.valid?, credit_note.errors.full_messages.join(" / ")
  end

  test "la contribution ne peut pas être négative" do
    assert_not build_revenue(contribution_cents: -1).valid?
  end

  test "contributions_cents totalise sur un scope de recettes" do
    build_revenue(contribution_euros: "10").save!
    build_revenue(name: "Subside", contribution_euros: "25,50").save!
    build_revenue(name: "Sans contribution").save!
    assert_equal 3_550, @hub.revenues.contributions_cents
  end

  test "aucune écriture de caisse n'est dérivée de la contribution" do
    assert_no_difference -> { Transaction.count } do
      build_revenue(payment_method: "bank_transfer", contribution_euros: "50").save!
    end
  end
end
