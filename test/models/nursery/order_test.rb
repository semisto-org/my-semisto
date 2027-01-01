require "test_helper"

# P.1 — machine d'états GARDÉE au niveau modèle + réservation (scénarios chiffrés) +
# numérotation PEP concurrente par année.
class Nursery::OrderTest < ActiveSupport::TestCase
  include NurserioTestHelper
  include ActionMailer::TestHelper

  # ── Machine d'états : transitions LÉGALES ────────────────────────────────
  test "cycle légal new → processing → ready → picked_up" do
    order = create_order(site: create_site)
    add_line(order, create_batch(available: 10), quantity: 2)

    order.process!
    assert_equal "processing", order.reload.status
    assert order.prepared_at.present?

    order.ready!
    assert_equal "ready", order.reload.status
    assert order.ready_at.present?

    order.pick_up!
    assert_equal "picked_up", order.reload.status
    assert order.picked_up_at.present?
  end

  test "cancel légal depuis new et depuis processing" do
    from_new = create_order
    from_new.cancel!
    assert_equal "cancelled", from_new.reload.status

    from_proc = create_order(site: create_site)
    add_line(from_proc, create_batch(available: 5), quantity: 1)
    from_proc.process!
    from_proc.cancel!
    assert_equal "cancelled", from_proc.reload.status
  end

  # ── Machine d'états : transitions ILLÉGALES = erreur de validation ────────
  test "saut d'état interdit rejeté au niveau modèle (validation)" do
    order = create_order
    assert_not order.update(status: "ready"),     "new → ready doit être refusé"
    assert order.errors[:status].present?
    assert_not order.update(status: "picked_up"), "new → picked_up doit être refusé"

    ready = create_order(site: create_site)
    add_line(ready, create_batch(available: 3), quantity: 1)
    ready.process!
    ready.ready!
    assert_not ready.update(status: "cancelled"), "ready → cancelled doit être refusé"

    ready.pick_up!
    assert_not ready.update(status: "new"), "picked_up est terminal"
  end

  test "les méthodes de transition bang remontent l'illégalité en RecordInvalid" do
    order = create_order
    assert_raises(ActiveRecord::RecordInvalid) { order.pick_up! } # new → picked_up
    assert_raises(ActiveRecord::RecordInvalid) { order.ready! }   # new → ready
    assert_equal "new", order.reload.status

    order.cancel!
    assert_raises(ActiveRecord::RecordInvalid) { order.process! } # cancelled → processing
  end

  # ── Réservation : le stock n'est réservé qu'au passage en processing ──────
  test "process! réserve le stock (available−, reserved+) et fige la ligne" do
    batch = create_batch(available: 10)
    order = create_order(site: batch.site)
    line = add_line(order, batch, quantity: 4)

    result = order.process!
    assert result.fully_reserved?
    batch.reload
    assert_equal 6, batch.available_quantity
    assert_equal 4, batch.reserved_quantity
    assert_equal 4, line.reload.reserved_quantity
  end

  test "réservation PARTIELLE non silencieuse : les lignes non servables sont remontées" do
    ok_batch    = create_batch(available: 10)
    short_batch = create_batch(available: 3, site: ok_batch.site)
    order = create_order(site: ok_batch.site)
    ok_line    = add_line(order, ok_batch, quantity: 4)     # servable
    short_line = add_line(order, short_batch, quantity: 5)  # 3 dispo < 5 → non servable

    result = order.process!
    assert result.partial?
    assert_equal [ ok_line.id ],    result.reserved_lines.map(&:id)
    assert_equal [ short_line.id ], result.unservable_lines.map(&:id)
    # Le lot en manque n'est PAS entamé (rien réservé pour la ligne non servable).
    assert_equal 3, short_batch.reload.available_quantity
    assert_equal 0, short_line.reload.reserved_quantity
    assert_equal "processing", order.reload.status
  end

  test "cancel! libère exactement le réservé" do
    batch = create_batch(available: 10)
    order = create_order(site: batch.site)
    add_line(order, batch, quantity: 4)
    order.process!
    assert_equal 6, batch.reload.available_quantity

    order.cancel!
    batch.reload
    assert_equal 10, batch.available_quantity
    assert_equal 0, batch.reserved_quantity
  end

  test "pick_up! consomme le réservé (available reste décrémenté)" do
    batch = create_batch(available: 10)
    order = create_order(site: batch.site)
    add_line(order, batch, quantity: 4)
    order.process!
    order.ready!
    order.pick_up!

    batch.reload
    assert_equal 6, batch.available_quantity # les 4 ont bien quitté la pépinière
    assert_equal 0, batch.reserved_quantity
  end

  # ── Numérotation PEP-{année}-{NNNN} ──────────────────────────────────────
  test "séquence PEP par hub et par année, gapless" do
    a = create_order
    b = create_order
    c = create_order
    year = Date.current.year
    assert_equal [ "PEP-#{year}-0001", "PEP-#{year}-0002", "PEP-#{year}-0003" ], [ a, b, c ].map(&:order_number)
  end

  test "séquence isolée par hub" do
    wal = create_order(hub: hubs(:wallonie))
    cat = create_order(hub: hubs(:catalunya))
    assert_equal "PEP-#{Date.current.year}-0001", wal.order_number
    assert_equal "PEP-#{Date.current.year}-0001", cat.order_number
  end

  test "la séquence repart à 0001 par année" do
    create_order
    following = Date.current.year + 1
    travel_to Time.utc(following, 3, 1) do
      assert_equal "PEP-#{following}-0001", create_order.order_number
    end
  end

  test "numéros legacy préservés : la génération reprend au-dessus" do
    year = Date.current.year
    imported = create_order(order_number: "PEP-#{year}-0005")
    assert_equal "PEP-#{year}-0005", imported.order_number
    assert_equal "PEP-#{year}-0006", create_order.order_number
  end

  test "index unique [hub_id, order_number] = garde-fou anti-collision concurrente" do
    order = create_order
    assert_raises(ActiveRecord::RecordNotUnique) do
      Nursery::Order.insert!({ hub_id: order.hub_id, order_number: order.order_number,
                               status: "new", price_level: "standard",
                               created_at: Time.current, updated_at: Time.current })
    end
  end

  # ── Emails : ready! notifie (deliver_later) sans jamais bloquer ───────────
  test "ready! enqueue l'email « prête » quand le client a un email" do
    order = create_order(site: create_site, email: "alice@example.com")
    add_line(order, create_batch(available: 3), quantity: 1)
    order.process!
    assert_enqueued_email_with(NurserioMailer, :ready, args: [ order ]) { order.ready! }
  end

  test "ready! sans email client : transition OK, aucun email (non bloquant)" do
    order = create_order(site: create_site, email: "")
    add_line(order, create_batch(available: 3), quantity: 1)
    order.process!
    assert_no_enqueued_emails { order.ready! }
    assert_equal "ready", order.reload.status
  end
end
