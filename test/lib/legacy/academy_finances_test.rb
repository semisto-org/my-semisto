require "test_helper"

# Run réel 2026-07-06 — Legacy::Academy::RegistrationFinancesImporter (volet
# finances des inscriptions, gap rattrapé après la chaîne structurelle 6b.2).
class LegacyAcademyFinancesTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @creator = users(:one)
    # Chaîne structurelle minimale : une formation + une catégorie + une inscription.
    Legacy::AcademyImporter.new(hub: @hub, creator: @creator).run(
      trainings: [ { id: 1, title: "Taille douce" } ],
      categories: [ { id: 9, training_id: 1, label: "Plein tarif", price: 250.0 } ],
      registrations: [ { id: 42, training_id: 1, contact_name: "Léa Martin", contact_email: "lea@example.org" } ]
    )
    @participant = LegacyRef.for("academy_training_registrations", 42).new_record
  end

  def finance_row(overrides = {})
    { id: 42, participant_category_id: 9, amount_paid: 250.0, payment_status: "paid",
      carpooling: "offering", departure_city: "Yvoir", photo_consent: true,
      updated_at: Time.zone.parse("2025-09-10 12:00") }.merge(overrides)
  end

  test "crée un Payment payé au centime exact, Stripe préservé (M4), catégorie posée" do
    report = nil
    assert_difference -> { Payment.count } => 1 do
      report = Legacy::Academy::RegistrationFinancesImporter.new
        .tap { |i| i.run([ finance_row(stripe_payment_intent_id: "pi_legacy_123") ]) }.report
    end
    assert_equal 1, report.created

    payment = Payment.last
    assert_equal 25_000, payment.amount_cents
    assert_equal "paid", payment.status
    assert_equal "full", payment.kind
    assert_equal "pi_legacy_123", payment.stripe_payment_intent_id
    assert_equal Time.zone.parse("2025-09-10 12:00"), payment.paid_at

    @participant.reload
    assert_equal "Plein tarif", @participant.participant_category.label
    assert_equal "offering", @participant.carpooling
    assert_equal "Yvoir", @participant.departure_city
    assert @participant.photo_consent
  end

  test "partial → kind deposit ; montant payé exact même incomplet" do
    Legacy::Academy::RegistrationFinancesImporter.new.run([ finance_row(amount_paid: 100.0, payment_status: "partial") ])
    payment = Payment.last
    assert_equal 10_000, payment.amount_cents
    assert_equal "deposit", payment.kind
    assert_equal "paid", payment.status
  end

  test "aucun paiement (amount_paid 0) → pas de Payment, mais catégorie et enrichissements posés" do
    assert_no_difference -> { Payment.count } do
      Legacy::Academy::RegistrationFinancesImporter.new.run([ finance_row(amount_paid: 0, payment_status: "pending") ])
    end
    @participant.reload
    assert_equal "Plein tarif", @participant.participant_category.label
    assert_equal "Yvoir", @participant.departure_city
  end

  test "rejeu ×2 = zéro doublon de Payment (provenance namespacée)" do
    importer = Legacy::Academy::RegistrationFinancesImporter.new
    importer.run([ finance_row ])
    assert_no_difference -> { Payment.count } do
      Legacy::Academy::RegistrationFinancesImporter.new.run([ finance_row ])
    end
    assert LegacyRef.for("academy_training_registrations#finances", 42)
  end

  test "une catégorie déjà posée n'est jamais écrasée (la prod vivante fait foi)" do
    manual = LegacyRef.for("academy_participant_categories", 9).new_record
    @participant.update!(participant_category: manual)
    Legacy::Academy::RegistrationFinancesImporter.new.run([ finance_row(participant_category_id: 999_999) ])
    assert_equal manual.id, @participant.reload.participant_category_id
  end
end
