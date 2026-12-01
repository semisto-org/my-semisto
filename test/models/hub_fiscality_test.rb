require "test_helper"

# ISC-222 (volet TVA) — les taux de TVA sont une configuration PAR HUB ; les
# modèles finances (Expense/Revenue) valident contre la config de LEUR hub, plus
# aucune liste belge en dur. Probe « deux hubs de pays différents » incluse.
class HubFiscalityTest < ActiveSupport::TestCase
  test "défaut : taux belges, clés universelles ajoutées aux options, 21 en taux standard" do
    hub = hubs(:wallonie)
    assert_equal %w[0 6 12 21], hub.vat_rates
    assert_equal %w[0 6 12 21 exempt intracom], hub.vat_rate_options
    assert_equal "21", hub.default_vat_rate
  end

  test "vat_rates_text : parsing, normalisation, dédoublonnage, tri" do
    hub = hubs(:catalunya)
    hub.vat_rates_text = "21, 04 ; 10  10 5.50%"
    assert hub.valid?, hub.errors.full_messages.to_sentence
    assert_equal %w[4 5.5 10 21], hub.vat_rates
    assert_equal "4, 5.5, 10, 21", hub.vat_rates_text
  end

  test "taux invalides refusés avec un message nommant le jeton" do
    hub = hubs(:catalunya)

    hub.vat_rates_text = "abc, 21"
    assert_not hub.valid?
    assert hub.errors[:vat_rates].any? { |m| m.include?("abc") }

    hub.vat_rates_text = "150"
    assert_not hub.valid?

    hub.vat_rates_text = ""
    assert_not hub.valid?
  end

  test "probe ISC-222 : deux hubs de pays différents valident chacun contre SA config" do
    hubs(:catalunya).update!(vat_rates_text: "0, 4, 10, 21") # taux espagnols
    assert expense_for(hubs(:catalunya), rate: "4").valid?
    assert_not expense_for(hubs(:catalunya), rate: "6").valid?, "6 % (belge) ne doit pas passer dans le hub espagnol"
    assert expense_for(hubs(:wallonie), rate: "6").valid?
  end

  test "TVA décimale calculée au cent (BigDecimal, pas to_i)" do
    hubs(:catalunya).update!(vat_rates_text: "0, 5.5")
    expense = expense_for(hubs(:catalunya), rate: "5.5")
    assert expense.valid?, expense.errors.full_messages.to_sentence
    assert_equal 550, expense.vat_cents # 100 € HT × 5,5 %
    assert_equal 10_550, expense.total_incl_vat_cents
  end

  test "les recettes valident aussi contre la config du hub et calculent en décimal" do
    hubs(:catalunya).update!(vat_rates_text: "0, 5.5")
    revenue = Revenue.new(hub: hubs(:catalunya), name: "Vente formation", vat_rate: "5.5",
                          status: "draft", payment_method: "bank_transfer", amount_excl_vat_euros: "200")
    assert revenue.valid?, revenue.errors.full_messages.to_sentence
    assert_equal 1_100, revenue.vat_cents # 200 € HT × 5,5 %
    assert_not Revenue.new(hub: hubs(:catalunya), name: "X", vat_rate: "21", status: "draft",
                           payment_method: "bank_transfer", amount_excl_vat_euros: "10").valid?
  end

  test "exempt et intracom restent valides quel que soit le hub, TVA nulle" do
    hubs(:catalunya).update!(vat_rates_text: "0, 4")
    expense = expense_for(hubs(:catalunya), rate: "intracom")
    assert expense.valid?, expense.errors.full_messages.to_sentence
    assert_equal 0, expense.vat_cents
  end

  private

  def expense_for(hub, rate:)
    Expense.new(hub:, name: "Dépense test", vat_rate: rate, billing_zone: "belgium",
                expense_type: "services_and_goods", status: "planned",
                payment_type: "bank_transfer", amount_excl_vat_euros: "100")
  end
end
