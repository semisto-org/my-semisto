require "test_helper"

# 2026-12-15, l'offre entreprises des bons-cadeaux Academy : la commande en
# nombre, le palier de remise, la facture émise d'office, les bons émis au
# paiement de la facture et envoyés ensemble à la personne de contact.
class GiftVoucherOrderTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper
  include ActiveJob::TestHelper

  setup do
    @hub = hubs(:wallonie)
    @structure = structures(:semisto_asbl)
    @structure.update!(iban: "BE68 5390 0754 7034", address: "Rue de la Forêt 1\n5530 Yvoir", next_invoice_number: 120)
    @experience = @hub.training_types.create!(name: "Semisto Experience")
    @focus = @hub.training_types.create!(name: "Semaine Focus")
    @exp_kind = @hub.gift_voucher_kinds.create!(name: "Semisto Experience", training_type: @experience, price_cents: 5_000, duo_price_euros: "90", vat_rate: "21")
    @focus_kind = @hub.gift_voucher_kinds.create!(name: "Semaine Focus", training_type: @focus, price_cents: 98_000, duo: false, vat_rate: "6")
  end

  def place!(items: [ { kind_id: @exp_kind.id, places: 1, quantity: 3 }, { kind_id: @exp_kind.id, places: 2, quantity: 1 } ], **overrides)
    GiftVoucherOrder.place!(hub: @hub, items: items, company_name: "Fictive SRL", street: "Rue des Tilleuls 3", postal_code: "5000",
                            city: "Namur", contact_name: "Lina Fictive", contact_email: "lina@exemple.org",
                            message: "Merci pour cette année !", illustration: "printemps", **overrides)
  end

  test "la commande crée un bon en attente par bon commandé, aux prix des types" do
    order = place!
    assert order.ordered?
    assert_equal 4, order.gift_vouchers.count
    assert order.gift_vouchers.all?(&:pending?)
    assert order.gift_vouchers.all? { _1.delivery == "buyer" && _1.buyer_name == "Fictive SRL" && _1.recipient_name.blank? }
    assert_equal 3 * 5_000 + 9_000, order.total_cents
    assert_equal 0, order.discount_percent
    assert_equal [ [ 1, 3, 5_000 ], [ 2, 1, 9_000 ] ], order.items.map { [ _1.places, _1.quantity, _1.unit_cents ] }.sort
  end

  test "le palier de remise du hub s'applique dès le seuil et se fige sur la commande" do
    @hub.update!(gift_voucher_discount_threshold: 4, gift_voucher_discount_percent: 10)
    order = place!
    assert_equal 10, order.discount_percent
    assert_equal 3 * 4_500 + 8_100, order.total_cents

    @hub.update!(gift_voucher_discount_percent: 20)
    assert_equal 10, order.reload.discount_percent

    small = place!(items: [ { kind_id: @exp_kind.id, places: 1, quantity: 3 } ])
    assert_equal 0, small.discount_percent
  end

  test "commande vide, trop grosse, type inactif ou duo non proposé : refusée" do
    assert_raises(GiftVoucherOrder::Refused) { place!(items: []) }
    assert_raises(GiftVoucherOrder::Refused) { place!(items: [ { kind_id: @exp_kind.id, places: 1, quantity: 201 } ]) }
    assert_raises(GiftVoucherOrder::Refused) { place!(items: [ { kind_id: @focus_kind.id, places: 2, quantity: 2 } ]) }
    @exp_kind.update!(active: false)
    assert_raises(GiftVoucherOrder::Refused) { place!(items: [ { kind_id: @exp_kind.id, places: 1, quantity: 2 } ]) }
  end

  test "coordonnées et numéro de TVA vérifiés" do
    assert_raises(ActiveRecord::RecordInvalid) { place!(street: "") }
    error = assert_raises(ActiveRecord::RecordInvalid) { place!(vat_number: "BE0123456788") }
    assert error.record.errors.key?(:vat_number)
  end

  test "la facture est émise d'office, prix TVAC, une ligne par type et nombre de places, recette « Bons-cadeaux »" do
    @hub.update!(gift_voucher_discount_threshold: 4, gift_voucher_discount_percent: 10)
    order = place!(items: [ { kind_id: @exp_kind.id, places: 1, quantity: 3 }, { kind_id: @focus_kind.id, places: 1, quantity: 1 } ])

    invoice = order.invoice!
    order.reload
    assert order.invoiced?
    assert invoice.issued?
    assert invoice.prices_include_vat?
    assert_equal 120, invoice.number
    assert_equal order.total_cents, invoice.total_incl_vat_cents
    # Les montants HTVA affichés à l'entreprise sont ceux de la facture.
    assert_equal order.total_excl_vat_cents, invoice.amount_excl_vat_cents
    assert_equal order.vat_breakdown.sum { _1[:vat_cents] }, invoice.vat_cents
    assert_equal 2, invoice.lines.size
    assert invoice.lines.all? { _1.description.include?("remise sur quantité de 10 %") }
    assert_equal %w[21 6], invoice.lines.map(&:vat_rate)
    assert_equal GiftVoucher::REVENUE_CATEGORY, invoice.revenue.category

    contact = order.contact
    assert contact.organisation?
    assert_equal "Fictive SRL", contact.organisation_name
    assert_equal "lina@exemple.org", contact.email

    # Sans numéro de TVA : un particulier pour la facture, partie par e-mail.
    assert_equal "email", invoice.delivery_channel
    assert_nil order.invoice_error

    # Idempotent.
    assert_no_difference -> { SalesInvoice.count } do
      assert_equal invoice, order.invoice!
    end
  end

  test "avec un numéro de TVA sans Recommand configuré : facture émise, envoi à faire par l'équipe" do
    order = place!(vat_number: "BE0790.631.657")
    invoice = order.invoice!
    order.reload
    assert invoice.issued?
    assert order.invoiced?
    assert_not invoice.sent?
    assert order.invoice_error.present?
    assert_equal "BE0790631657", order.contact.vat_number
  end

  test "la même entreprise est retrouvée dans les Contacts" do
    existing = @hub.contacts.create!(kind: "organisation", organisation_name: "Fictive SRL", street: "Rue des Tilleuls 3",
                                     postal_code: "5000", city: "Namur")
    order = place!
    order.invoice!
    assert_equal existing, order.reload.contact
  end

  test "une émission bloquée laisse le brouillon et dit pourquoi ; la relance l'émet" do
    @structure.update!(iban: "")
    order = place!
    invoice = order.invoice!
    order.reload
    assert invoice.draft?
    assert order.ordered?
    assert order.invoice_error.present?
    assert_equal invoice, order.sales_invoice

    @structure.update!(iban: "BE68 5390 0754 7034")
    order.invoice!
    order.reload
    assert order.invoiced?
    assert order.sales_invoice.issued?
    assert_nil order.invoice_error
  end

  test "la recette de la facture encaissée émet tous les bons, valables un an, et les envoie ensemble" do
    order = place!
    invoice = order.invoice!
    travel_to Time.zone.local(2027, 1, 15, 10) do
      assert_enqueued_emails 1 do
        invoice.revenue.update!(status: "received", received_at: Date.current)
      end
      order.reload
      assert order.paid?
      order.gift_vouchers.each do |voucher|
        assert voucher.delivered?
        assert_equal Date.new(2028, 1, 15), voucher.expires_on
        assert voucher.promo_code.active?
        assert_equal voucher.places, voucher.promo_code.max_uses
        assert_equal @experience.id, voucher.promo_code.training_type_id
      end

      # Une seconde passe ne renvoie rien.
      assert_no_enqueued_emails { assert_not order.fulfil! }
    end
  end

  test "l'e-mail des bons porte le PDF de tous les bons et le récapitulatif des codes" do
    order = place!
    order.invoice!
    order.sales_invoice.revenue.update!(status: "received", received_at: Date.current)
    mail = GiftVoucherOrderMailer.vouchers(order.reload)
    assert_equal [ "lina@exemple.org" ], mail.to
    assert_equal 1, mail.attachments.size
    pdf = mail.attachments.first
    assert_equal "bons-cadeaux-fictive-srl.pdf", pdf.filename
    assert_equal 4, HexaPDF::Document.new(io: StringIO.new(pdf.body.decoded)).pages.count
    order.gift_vouchers.each { |voucher| assert_includes mail.html_part.body.to_s, voucher.code }
  end

  test "le PDF imprime le logo de l'entreprise et laisse la ligne « Pour » vide" do
    logo = { io: File.open(Rails.root.join("app/assets/images/gift_vouchers/fete-vignette.jpg")), filename: "logo.jpg", content_type: "image/jpeg" }
    order = place!(logo: logo)
    assert order.logo.attached?
    data = GiftVoucherPdf.render_many(order.gift_vouchers.to_a)
    doc = HexaPDF::Document.new(io: StringIO.new(data))
    assert_equal 4, doc.pages.count
    images = doc.each.count { |obj| obj.is_a?(HexaPDF::Type::Image) }
    assert_equal 2, images, "l'illustration et le logo, chacun embarqué une seule fois"
  end

  test "un logo qui n'est pas une image est refusé" do
    logo = { io: StringIO.new("pas une image"), filename: "logo.txt", content_type: "text/plain" }
    error = assert_raises(ActiveRecord::RecordInvalid) { place!(logo: logo) }
    assert error.record.errors.key?(:logo)
  end

  test "les bons d'entreprise n'ont pas de rappel d'échéance" do
    order = place!
    order.invoice!
    order.sales_invoice.revenue.update!(status: "received", received_at: Date.current)
    travel_to 11.months.from_now do
      assert_no_enqueued_emails { GiftVoucherSweepJob.perform_now }
    end
  end

  test "annuler une commande non payée annule ses bons ; refusé une fois payée" do
    order = place!
    order.cancel!
    assert order.reload.cancelled?
    assert order.gift_vouchers.all?(&:cancelled?)

    paid = place!
    paid.invoice!
    paid.sales_invoice.revenue.update!(status: "received", received_at: Date.current)
    assert_raises(GiftVoucherOrder::Refused) { paid.reload.cancel! }
  end

  test "un bon d'entreprise payé règle une place à l'inscription comme les autres" do
    order = place!(items: [ { kind_id: @exp_kind.id, places: 1, quantity: 1 } ])
    order.invoice!
    order.sales_invoice.revenue.update!(status: "received", received_at: Date.current)
    voucher = order.gift_vouchers.first.reload
    assert voucher.promo_code.active?
    assert_equal 1, voucher.remaining_places
  end
end
