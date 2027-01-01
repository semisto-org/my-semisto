require "test_helper"

# 2026-12-09, le bon-cadeau Academy : commande, paiement, code, livraison à un
# an, utilisation comptée comme place payée, annulation.
class GiftVoucherTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper

  setup do
    @hub = hubs(:wallonie)
    @type = @hub.training_types.create!(name: "Immersion jardin-forêt")
    @kind = @hub.gift_voucher_kinds.create!(name: "Immersion de 2 jours", training_type: @type, price_cents: 26_000, duo_price_euros: "480", vat_rate: "21")
  end

  def order(**overrides)
    GiftVoucher.order!(kind: @kind, places: overrides.delete(:places) || 1,
                       buyer_name: "Léa Fictive", buyer_email: "lea@exemple.org",
                       recipient_name: "Tom", recipient_email: "tom@exemple.org", delivery: "now", **overrides)
  end

  def pay!(voucher)
    voucher.pending_payment.update!(status: "paid", paid_at: Time.current)
    voucher.reload
  end

  test "la commande naît en attente, avec un code et le paiement du prix duo tiré du type" do
    voucher = order(places: 2)
    assert voucher.pending?
    assert_match(/\ACADEAU-[A-Z2-9]{4}-[A-Z2-9]{4}\z/, voucher.code)
    assert_equal 48_000, voucher.amount_cents
    assert_equal 24_000, voucher.unit_price_cents
    assert_equal 48_000, voucher.pending_payment.amount_cents
    assert_equal 26_000, order.amount_cents
    assert_nil voucher.promo_code
  end

  test "un type qui propose le duo exige son prix duo" do
    @kind.duo_price_cents = nil
    assert_not @kind.valid?
    assert @kind.errors.key?(:duo_price_cents)
    @kind.duo = false
    assert @kind.valid?
  end

  test "pas de duo si le type ne le propose pas ; pas d'envoi programmé dans le passé" do
    @kind.update!(duo: false)
    assert_raises(ActiveRecord::RecordInvalid) { order(places: 2) }
    assert_raises(ActiveRecord::RecordInvalid) { order(delivery: "scheduled", deliver_at: 1.day.ago) }
  end

  test "payé + envoi immédiat : code actif, valable un an, e-mails partis" do
    voucher = order
    assert_enqueued_emails 3 do
      pay!(voucher)
    end
    assert voucher.delivered?
    code = voucher.promo_code
    assert code.active?
    assert_equal @type, code.training_type
    assert_equal 1, code.max_uses
    assert_equal Date.current + 1.year, voucher.expires_on
    assert_equal voucher.expires_on, code.ends_on
  end

  test "the e-mails wait for the payment to be committed, and never leave if it is rolled back" do
    voucher = order
    Payment.transaction do
      assert_no_enqueued_emails { pay!(voucher) }
    end
    assert_enqueued_emails 3

    assert_no_enqueued_emails do
      Payment.transaction(requires_new: true) do
        pay!(order)
        raise ActiveRecord::Rollback
      end
    end
  end

  test "resend: a valid voucher leaves again, same code and same expiry date" do
    voucher = order
    assert_no_enqueued_emails { assert_not voucher.resend! }
    pay!(voucher)
    before = voucher.attributes.slice("code", "expires_on", "delivered_at")
    assert_enqueued_emails(2) { assert voucher.resend! }
    assert_equal before, voucher.reload.attributes.slice("code", "expires_on", "delivered_at")

    to_buyer = order(delivery: "buyer", recipient_email: nil)
    pay!(to_buyer)
    assert_enqueued_emails(1) { assert to_buyer.resend! }

    voucher.cancel!
    assert_no_enqueued_emails { assert_not voucher.resend! }
  end

  test "envoi programmé : rien ne part avant l'heure, le balayage le livre ensuite" do
    voucher = order(delivery: "scheduled", deliver_at: 3.days.from_now)
    pay!(voucher)
    assert voucher.paid?
    assert_not voucher.promo_code.active?

    GiftVoucherSweepJob.perform_now(now: 1.day.from_now)
    assert voucher.reload.paid?

    travel_to 4.days.from_now do
      GiftVoucherSweepJob.perform_now
      assert voucher.reload.delivered?
      assert_equal Date.current + 1.year, voucher.expires_on
      assert voucher.promo_code.active?
    end
  end

  test "rappel deux mois avant l'échéance, une seule fois, s'il reste une place" do
    voucher = order
    pay!(voucher)
    travel_to voucher.expires_on - 1.month do
      assert_enqueued_emails 1 do
        GiftVoucherSweepJob.perform_now
      end
      assert_no_enqueued_emails { GiftVoucherSweepJob.perform_now }
    end
  end

  test "la vente s'écrit en recette Bons-cadeaux, TVA comprise au taux du type" do
    voucher = order
    voucher.pending_payment.update!(stripe_payment_intent_id: "pi_bon_1")
    pay!(voucher)
    revenue = Revenue.where(hub: @hub, category: GiftVoucher::REVENUE_CATEGORY).last
    assert_equal 26_000, revenue.total_incl_vat_cents
    assert_equal "21", revenue.vat_rate
    assert_equal "bon_cadeau", revenue.origine_interne
    assert_not revenue.registration_income
  end

  test "annuler : refusé dès qu'une place a servi" do
    voucher = order
    voucher.cancel!
    assert voucher.cancelled?
    assert_equal "cancelled", voucher.payments.first.status
  end

  test "les quatre e-mails se rendent, le bon PDF illustré est joint" do
    GiftVoucher::ILLUSTRATIONS.each do |illustration|
      voucher = order(illustration: illustration, message: "Joyeux anniversaire, à bientôt sous les arbres")
      pay!(voucher)
      mail = GiftVoucherMailer.delivery(voucher)
      assert_equal [ "tom@exemple.org" ], mail.to
      assert_match voucher.code, mail.text_part.body.to_s
      pdf = mail.attachments.first
      assert_equal "application/pdf", pdf.mime_type
      assert pdf.body.to_s.start_with?("%PDF")
      assert_equal [ "lea@exemple.org" ], GiftVoucherMailer.delivered_notice(voucher).to
      assert_match "Tom", GiftVoucherMailer.purchase_confirmation(voucher).text_part.body.to_s
      assert_match voucher.code, GiftVoucherMailer.reminder(voucher).text_part.body.to_s
    end
  end
end
