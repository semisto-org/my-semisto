require "test_helper"

# Les débouchés des Semos (epic #826 phase 7, D17, D19, D21, D26, D29, ISC-1607) :
# acheter auprès d'un pôle, sous les plafonds, et l'annuler avant remise.
class SemosPurchaseTest < ActiveSupport::TestCase
  setup do
    travel_to Time.zone.local(2026, 10, 20, 12, 0)
    @hub = hubs(:wallonie)
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 10, 1)))
    @nursery = @hub.poles.create!(label: "Pépinière-école", canonical_key: "nursery")
    @academy = @hub.poles.create!(label: "Academy", canonical_key: "academy", position: 1)
    SemosAccount.ensure_for!(@hub)
    @member = members(:one_member)
    @wallet = Semos::Wallet.activate!(@member, accepted_version: SemosCharter::VERSION) # +5
    Semos::Ledger.post!(debit: SemosAccount.system!(@hub, :emission), credit: @wallet, amount_cents: 2_000, kind: "volunteer_grant")
    @plant = @hub.semos_outlets.create!(pole: @nursery, title: "Godet", price_cents: 100, member_yearly_cap: 30, pole_wide_cap: true)
    @tree = @hub.semos_outlets.create!(pole: @nursery, title: "Fruitier formé", price_cents: 300, member_yearly_cap: 30, pole_wide_cap: true)
    @day = @hub.semos_outlets.create!(pole: @academy, title: "Journée de module", price_cents: 300, stock: 3)
  end

  teardown { travel_back }

  def buy(outlet, quantity = 1, member: @member) = Semos::Purchase.buy!(member: member, outlet: outlet, quantity: quantity)

  test "acheter crédite le portefeuille du pôle et émet un bon en attente" do
    voucher = buy(@plant, 2)

    assert voucher.pending?
    assert_match(/\A[A-Z2-9]{6}\z/, voucher.code)
    assert_equal 200, voucher.amount_cents
    assert_equal 2_500 - 200, @wallet.balance_cents
    pole_wallet = SemosAccount.for_pole!(@nursery)
    assert_equal 200, pole_wallet.balance_cents
    assert_equal "purchase", voucher.entry.kind
    assert_equal voucher, voucher.entry.source
    assert_equal "2 × Godet · Pépinière-école · bon #{voucher.code}", voucher.entry.memo
    assert Semos::Ledger.verify_chain.ok?
  end

  test "le stock se décrémente, et la dernière place ne se vend qu'une fois" do
    buy(@day, 2)
    assert_equal 1, @day.reload.stock
    error = assert_raises(Semos::Purchase::Refused) { buy(@day, 2) }
    assert_equal "il n'en reste qu'un en Semos", error.message
    buy(@day, 1)
    assert @day.reload.sold_out?
    assert_equal "il n'en reste plus en Semos", assert_raises(Semos::Purchase::Refused) { buy(@day) }.message
  end

  test "le plafond annuel commun compte godets et fruitiers ensemble" do
    Semos::Ledger.post!(debit: SemosAccount.system!(@hub, :emission), credit: @wallet, amount_cents: 10_000, kind: "volunteer_grant")
    buy(@plant, 25)
    assert_equal 5, @tree.remaining_for(@member)
    error = assert_raises(Semos::Purchase::Refused) { buy(@tree, 6) }
    assert_equal "plafond de 30 par an : tu peux encore en prendre 5", error.message
    buy(@tree, 5)
    assert_equal "tu as atteint le plafond de 30 par an pour ce débouché",
                 assert_raises(Semos::Purchase::Refused) { buy(@plant) }.message

    travel_to Time.zone.local(2027, 1, 2, 12, 0)
    assert_equal 30, @plant.remaining_for(@member)
  end

  test "le plancher est celui du registre : au-delà, l'achat est refusé et rien n'est émis" do
    # 25 Semos, plancher −5 : 30 Semos de marge, 10 fruitiers = 30, le 11e passe sous le plancher.
    buy(@tree, 10)
    assert_raises(Semos::Ledger::FloorReached) { buy(@plant, 1) }
    assert_equal 1, SemosRedemption.count
    assert_equal(-500, @wallet.balance_cents)
  end

  test "hors de sa fenêtre ou retiré de la vente, un débouché ne se vend pas" do
    @day.update!(available_from: Date.new(2026, 11, 1))
    assert_raises(Semos::Purchase::Refused) { buy(@day) }
    @day.update!(available_from: nil, active: false)
    assert_raises(Semos::Purchase::Refused) { buy(@day) }
  end

  test "un portefeuille gelé ne dépense pas, une quantité absurde est refusée" do
    assert_raises(Semos::Purchase::Refused) { buy(@plant, 0) }
    assert_raises(Semos::Purchase::Refused) { buy(@plant, "abc") }
    @wallet.freeze_wallet!
    assert_raises(Semos::Ledger::Refused) { buy(@plant) }
    assert_equal 0, SemosRedemption.count
  end

  test "sans portefeuille, pas d'achat" do
    assert_raises(Semos::Purchase::Refused) { buy(@plant, member: members(:two_member)) }
  end

  test "annuler un bon non remis contre-passe l'achat et rend le stock ; un bon remis ne s'annule pas" do
    admin = users(:one)
    voucher = buy(@day, 2)
    Semos::Purchase.cancel!(voucher, actor: admin)

    assert voucher.reload.cancelled?
    assert_equal admin, voucher.cancelled_by
    assert_equal 3, @day.reload.stock
    assert_equal 2_500, @wallet.balance_cents
    assert voucher.entry.reversed?
    assert_equal 0, @day.units_taken_by(@member)

    other = buy(@day)
    Semos::Purchase.honor!(other, actor: admin)
    assert other.reload.honored?
    assert_raises(Semos::Purchase::Refused) { Semos::Purchase.cancel!(other, actor: admin) }
    assert_raises(Semos::Purchase::Refused) { Semos::Purchase.honor!(other, actor: admin) }
  end

  test "un bon de visite crée un code promo à usage unique par unité, valable pour tout le type d'activité" do
    user = users(:one)
    visit = @hub.training_types.create!(name: "Visite de jardin-forêt")
    other_type = @hub.training_types.create!(name: "Taille fruitière")
    outlet = @hub.semos_outlets.create!(pole: @academy, title: "Bon visite", price_cents: 200,
                                        training_type: visit, promo_amount_cents: 2_000)
    voucher = buy(outlet, 2)

    codes = voucher.promo_codes.order(:id)
    assert_equal [ "SEMOS-#{voucher.code}-1", "SEMOS-#{voucher.code}-2" ], codes.map(&:code)
    assert codes.all? { _1.discount_kind == "amount" && _1.amount_cents == 2_000 && _1.max_uses == 1 && _1.active? }
    assert_equal visit, codes.first.training_type

    session = Project.create!(hub: @hub, name: "Visite d'octobre", kind: "academy", creator: user, training_type: visit)
    elsewhere = Project.create!(hub: @hub, name: "Taille", kind: "academy", creator: user, training_type: other_type)
    assert_equal codes.first, codes.first.check!(session)
    assert_equal :not_for_activity, assert_raises(PromoCode::Refused) { codes.first.check!(elsewhere) }.reason

    # Un code a servi : le bon ne s'annule plus.
    list = session.install_tool!(kind: "participant_list", name: "Participants", creator: user).root_recording
    contact = @hub.contacts.people.create!(first_name: "Ana", last_name: "Lopez")
    Recording.compose!(bucket: session, creator: user, parent: list,
      recordable: Participant.new(contact: contact, status: "registered", promo_code: codes.first, discount_cents: 2_000))
    assert codes.first.exhausted?
    error = assert_raises(Semos::Purchase::Refused) { Semos::Purchase.cancel!(voucher, actor: user) }
    assert_equal I18n.t("semos.purchase.errors.promo_used"), error.message
  end

  test "un bon de visite annulé désactive ses codes ; un débouché sans activité n'en crée pas" do
    visit = @hub.training_types.create!(name: "Visite de jardin-forêt")
    outlet = @hub.semos_outlets.create!(pole: @academy, title: "Bon visite", price_cents: 200,
                                        training_type: visit, promo_amount_cents: 2_000)
    voucher = buy(outlet)
    assert_equal [ "SEMOS-#{voucher.code}" ], voucher.promo_codes.map(&:code)
    Semos::Purchase.cancel!(voucher, actor: users(:one))
    assert_not voucher.promo_codes.first.reload.active?

    assert_no_difference -> { PromoCode.count } do
      buy(@plant)
    end
    assert_not outlet.update(promo_amount_cents: nil), "une activité sans montant est refusée"
  end

  test "le catalogue ratifié se pose retiré de la vente, une seule fois" do
    created = SemosOutlet.seed_ratified!(@hub)
    assert_equal 4, created.size # « Journée de module » existait déjà : gardée telle quelle
    assert @day.reload.active?
    assert created.none?(&:active?)
    young = created.find { _1.title == "Godet ou jeune plant" }
    assert_equal [ 100, 30, true ], [ young.price_cents, young.member_yearly_cap, young.pole_wide_cap ]
    assert_nil created.find { _1.title == "Plant excédentaire de fin de saison" }.member_yearly_cap
    assert_empty SemosOutlet.seed_ratified!(@hub)
  end
end
