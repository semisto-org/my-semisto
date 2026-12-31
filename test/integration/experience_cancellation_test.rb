require "test_helper"

# Semisto Experience — sous le minimum, la coordination est alertée à J-7
# (une fois) et décide (convention v2, 2026-10-12). Annuler fait tomber les
# inscriptions, rembourse Stripe, liste les paiements hors Stripe et prévient
# tout le monde. Rien ne s'annule tout seul.
class ExperienceCancellationTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  setup do
    travel_to Time.zone.local(2026, 9, 1, 10)
    @user = users(:one)
    @hub = hubs(:wallonie)
    type = @hub.training_types.create!(name: "Semisto Experience", experience: true)
    @slot = @hub.experience_slots.create!(training_type: type, date: Date.new(2026, 10, 13), start_time: "09:30", end_time: "15:30",
                                          proposals_deadline: Date.new(2026, 9, 30))
    contact = @hub.contacts.create!(kind: "person", first_name: "Julien", last_name: "Greffeur", email: "julien@example.com")
    Member.create!(email: "julien@example.com", name: "Julien Greffeur", locale: "fr").then do |m|
      MemberEnrollment.create!(member: m, hub: @hub, status: "active", joined_on: Date.current)
    end
    trainer = ExperienceTrainer.for_contact!(hub: @hub, contact: contact)
    agreement = @hub.experience_agreements.create!(body: "Art.")
    @proposal = @hub.experience_proposals.new(experience_slot: @slot, experience_trainer: trainer, title: "Greffer ses fruitiers",
                                              summary: "Une journée.", min_participants: 3, max_participants: 12, price_euros: "60",
                                              billing_name: "Julien", billing_number: "BE01")
    @proposal.accept_agreement!(agreement)
    @proposal.save!
    @activity = @proposal.select!(by: @user)
    @lou = enroll("Lou", "lou@example.com")
    @zoe = enroll("Zoé", "zoe@example.com")
    @stripe = @lou.payments.create!(amount_cents: 6000, kind: "full", status: "paid", stripe_payment_intent_id: "pi_123")
    @transfer = @zoe.payments.create!(amount_cents: 6000, kind: "full", status: "paid")
  end

  teardown { travel_back }

  def enroll(first_name, email)
    list = @activity.participant_list_root(creator: @user)
    contact = @hub.contacts.create!(kind: "person", first_name: first_name, last_name: "Inscrite", email: email)
    Recording.compose!(bucket: @activity, creator: @user, parent: list,
                       recordable: Participant.new(contact: contact, status: "registered"), title: contact.display_name).recordable
  end

  test "plus de sept jours avant, aucune alerte" do
    travel_to Date.new(2026, 10, 5).in_time_zone.change(hour: 7)
    assert_no_enqueued_emails { Experience::MinAlert.run! }
    assert_nil @proposal.reload.below_min_alerted_at
  end

  test "à J-7 sous le minimum : une seule alerte à la coordination, rien n'est annulé" do
    travel_to Date.new(2026, 10, 6).in_time_zone.change(hour: 7)
    assert_enqueued_emails 1 do
      Experience::MinAlert.run!
    end
    assert @proposal.reload.below_min_alerted_at
    assert_not @proposal.cancelled?
    assert_not @activity.reload.academy_cancelled?
    assert_equal %w[registered registered], [ @lou.reload.status, @zoe.reload.status ]

    # Le lendemain, pas de deuxième alerte.
    travel_to Date.new(2026, 10, 7).in_time_zone.change(hour: 7)
    assert_no_enqueued_emails { Experience::MinAlert.run! }

    mail = ExperienceMailer.below_min(@proposal)
    assert_equal [ ExperienceMailer::ACADEMY_INBOX ], mail.to
    assert_equal [ "julien@example.com" ], mail.reply_to
    assert_includes mail.text_part.body.to_s, "2 inscrits pour un minimum de 3"
  end

  test "au minimum, pas d'alerte" do
    enroll("Max", "max@example.com")
    travel_to Date.new(2026, 10, 9).in_time_zone.change(hour: 7)
    assert_no_enqueued_emails { Experience::MinAlert.run! }
  end

  test "la coordination annule : inscriptions annulées, Stripe remboursé, le reste listé, chacun prévenu" do
    InterfaceGrant.find_or_create_by!(user: @user, interface: "academio", hub: @hub)
    sign_in_as @user
    post switch_hub_path(@hub)
    travel_to Date.new(2026, 10, 7).in_time_zone.change(hour: 10)

    get edit_academio_experience_slot_path(@slot)
    assert_redirected_to "/app/academy/experience/#{@slot.id}"
    get "/api/v1/my/academy/experience/#{@slot.id}"
    retained = JSON.parse(response.body).dig("academy_experience_date", "retained_session")
    assert retained["cancellable"]
    assert retained["under_minimum"], "2 inscrits pour un minimum de 3"
    assert_equal [ 2, 3 ], retained.values_at("registrants", "minimum")

    refund = Struct.new(:id, :charge, :amount).new("re_1", "ch_1", 6000)
    stub_singleton(Stripe::Refund, :create, ->(*_a) { refund }) do
      assert_enqueued_emails 4 do # 2 inscrits, le formateur, la coordination
        post cancel_academio_experience_proposal_path(@proposal)
      end
    end
    assert_redirected_to edit_academio_experience_slot_path(@slot)
    assert @proposal.reload.cancelled?
    assert @activity.reload.academy_cancelled?
    assert_equal %w[cancelled cancelled], [ @lou.reload.status, @zoe.reload.status ]
    assert @stripe.reload.refunded?
    assert @transfer.reload.paid?
    assert_not @activity.participant_list_root(creator: @user).recordable.registration_open?

    get "/api/v1/my/academy/experience/#{@slot.id}"
    retained = JSON.parse(response.body).dig("academy_experience_date", "retained_session")
    assert retained["cancelled_on"].present?
    assert_not retained["cancellable"]
    # Annuler une seconde fois ne refait rien.
    assert_no_enqueued_emails { post cancel_academio_experience_proposal_path(@proposal) }

    summary = ExperienceMailer.cancelled_summary(@proposal, { refunded: [ { name: "Lou Inscrite", amount_cents: 6000 } ],
                                                              manual: [ { name: "Zoé Inscrite", amount_cents: 6000 } ], failed: [] })
    assert_includes summary.text_part.body.to_s, "Zoé Inscrite"
    mail = ExperienceMailer.cancelled_participant(@lou, @activity)
    assert_equal [ "lou@example.com" ], mail.to
    assert_includes mail.text_part.body.to_s, "60,00"
    assert_includes ExperienceMailer.cancelled_trainer(@proposal).text_part.body.to_s, "frais"
  end

  test "la coordination règle le minimum de la session" do
    InterfaceGrant.find_or_create_by!(user: @user, interface: "academio", hub: @hub)
    sign_in_as @user
    post switch_hub_path(@hub)
    patch academio_experience_proposal_path(@proposal), params: { experience_proposal: { min_participants: "2", price_cents: "1" } }
    assert_redirected_to edit_academio_experience_slot_path(@slot)
    assert_equal 2, @proposal.reload.min_participants
    assert_equal 5000, @proposal.price_cents
    assert_not @proposal.below_min?
  end

  test "une inscription annulée ne peut plus payer en ligne" do
    pending = @lou.payments.create!(amount_cents: 1000, kind: "balance", status: "pending")
    assert pending.payable?
    @lou.update!(status: "cancelled")
    assert_not pending.reload.payable?
  end
end
