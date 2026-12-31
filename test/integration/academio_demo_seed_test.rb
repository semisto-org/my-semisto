require "test_helper"

# Durcissement Academy : le script de démo pose le solde en attente d'une
# inscription à moitié payée, et seulement s'il RESTE quelque chose à payer.
# L'arrondi d'un petit tarif pouvait tout couvrir : le script créait alors un
# paiement de 0 €, que le modèle refuse, et tombait au milieu de la saison.
class AcademioDemoSeedTest < ActiveSupport::TestCase
  test "le script sème la saison sans paiement à 0 € ni solde négatif" do
    load Rails.root.join("script/academio_demo_seed.rb").to_s

    paid = Payment.where("amount_cents <= 0")
    assert_empty paid.to_a, "aucun paiement nul ou négatif"
    assert Payment.where(status: "pending", kind: "balance").exists?, "les soldes en attente sont bien posés"
    Payment.where(status: "pending", kind: "balance").includes(:participant).find_each do |balance|
      the_paid = balance.participant.payments.where(status: "paid").sum(:amount_cents)
      assert_equal balance.participant.expected_cents, the_paid + balance.amount_cents, "payé + solde = dû"
    end
  end
end
