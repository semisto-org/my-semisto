require "test_helper"

# P.1 — 3 emails FR : commande reçue → pépinière (reply_to client), confirmation →
# client, « prête » → client. Sujets/destinataires/reply_to.
class NurserioMailerTest < ActionMailer::TestCase
  include NurserioTestHelper

  setup do
    @site  = create_site(contact_email: "pepiniere@example.com")
    @batch = create_batch(site: @site)
    @order = create_order(site: @site, email: "client@example.com")
    add_line(@order, @batch, quantity: 2)
  end

  test "order_received part À LA PÉPINIÈRE avec reply_to le client et mention stock non réservé" do
    mail = NurserioMailer.order_received(@order)
    assert_equal [ "pepiniere@example.com" ], mail.to
    assert_equal [ "client@example.com" ], mail.reply_to
    assert_equal "Nouvelle commande #{@order.order_number}", mail.subject
    assert_includes mail.body.to_s, "pas encore réservé"
  end

  test "confirmation part au CLIENT" do
    mail = NurserioMailer.confirmation(@order)
    assert_equal [ "client@example.com" ], mail.to
    assert_equal "Votre commande #{@order.order_number} est bien reçue", mail.subject
  end

  test "ready part au CLIENT avec le sujet « prête »" do
    mail = NurserioMailer.ready(@order)
    assert_equal [ "client@example.com" ], mail.to
    assert_equal "Votre commande #{@order.order_number} est prête", mail.subject
  end

  test "aucune adresse pépinière → email non émis (non bloquant)" do
    site = create_site(contact_email: "")
    order = create_order(site: site, email: "client@example.com")
    assert_nil NurserioMailer.order_received(order).to
  end
end
