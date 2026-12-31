require "test_helper"

# Semisto Experience (2026-10-07) — étape 2 : une proposition de formateur.
# Jauge (minimum obligatoire), frais prévus en euros, convention versionnée,
# et le choix de la coordination qui crée la session.
class ExperienceProposalTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    travel_to Time.zone.local(2026, 10, 7, 10)
    @hub = hubs(:wallonie)
    @user = users(:one)
    @type = @hub.training_types.create!(name: "Semisto Experience", experience: true)
    @venue = @hub.training_locations.create!(name: "Naninne")
    @slot = @hub.experience_slots.create!(training_type: @type, training_location: @venue, date: Date.new(2027, 3, 13),
                                          start_time: "09:30", end_time: "15:30", theme: "Greffe")
    @agreement = @hub.experience_agreements.create!(body: "Article 1.\n\nArticle 2.")
    @contact = @hub.contacts.create!(kind: "person", first_name: "Julien", last_name: "Greffeur", email: "julien@example.com")
    @trainer = ExperienceTrainer.for_contact!(hub: @hub, contact: @contact, invited_by: @user)
  end

  teardown { travel_back }

  def proposal(**attrs)
    p = @hub.experience_proposals.new({ experience_slot: @slot, experience_trainer: @trainer, title: "Greffer ses fruitiers",
                                        summary: "Une journée de greffe.", min_participants: 6, max_participants: 14,
                                        price_euros: "65", billing_name: "Julien Greffeur", billing_number: "BE0123456789" }.merge(attrs))
    p.accept_agreement!(@agreement)
    p
  end

  def make_member!
    member = Member.create!(email: "julien@example.com", name: "Julien Greffeur", locale: "fr")
    enrollment = MemberEnrollment.create!(member: member, hub: @hub, status: "active", joined_on: Date.current)
    # Membre = en ordre de cotisation dans le hub, pas seulement inscrit.
    enrollment.membership_fees.create!(hub: @hub, source: "paid_manual", status: "paid", paid_at: Time.current,
                                       starts_on: Date.current, ends_on: Date.current + 1.year - 1.day, amount_cents: 2000)
    enrollment
  end

  test "la convention se versionne d'elle-même, par hub" do
    assert_equal 1, @agreement.version
    assert_equal 2, @hub.experience_agreements.create!(body: "v2").version
    assert_equal 2, ExperienceAgreement.current_for(@hub).version
    assert_match "Article 2.", @agreement.body.to_plain_text
  end

  test "la convention est un texte riche, et une version vide ne se publie pas" do
    rich = @hub.experience_agreements.create!(body: "<h2>Article 1</h2><ul><li>Être <strong>membre</strong></li></ul>")
    assert_includes rich.reload.body.to_trix_html, "<strong>membre</strong>"
    assert_not @hub.experience_agreements.new(body: "<p> </p>").valid?
  end

  test "le formateur est le contact rangé dans l'annuaire Academy, avec un jeton long" do
    assert @contact.reload.tags.any? { |t| t.name.downcase == Contact::ACADEMY_TAG }
    assert_operator @trainer.token.length, :>=, 32
    assert_equal @trainer, ExperienceTrainer.for_contact!(hub: @hub, contact: @contact)
    assert_not @trainer.asbl_member?
    make_member!
    assert @trainer.asbl_member?
  end

  test "prix fixé par Semisto, frais saisis en euros, minimum d'office et maximum au-dessus" do
    p = proposal(min_participants: nil, planned_costs: [ { "label" => "Porte-greffes", "amount_euros" => "42,50" }, { "label" => "", "amount_euros" => "" } ])
    assert p.save, p.errors.full_messages.to_sentence
    assert_equal 5000, p.price_cents, "50 € TVAC, quel que soit le prix envoyé"
    assert_equal ExperienceProposal::DEFAULT_MIN_PARTICIPANTS, p.min_participants
    assert_equal [ { "label" => "Porte-greffes", "amount_cents" => 4250 } ], p.planned_costs
    assert_equal 4250, p.planned_costs_cents
    assert_equal @agreement, p.experience_agreement

    bad = proposal(min_participants: 10, max_participants: 8)
    assert_not bad.valid?
    assert bad.errors.of_kind?(:max_participants, :below_min)
  end

  test "rémunération : facture avec numéro, ou volontariat sans numéro" do
    assert_not proposal(billing_number: "").valid?
    assert proposal(billing_mode: "volunteer", billing_number: "").valid?
    assert_not proposal(billing_mode: "cash").valid?
  end

  test "une date fermée ou dont la date limite est passée n'accepte plus de proposition" do
    @slot.update!(status: "closed")
    assert proposal.invalid?
    @slot.update!(status: "open")
    travel_to Date.new(2026, 12, 14)
    assert proposal.invalid?
  end

  test "retenir ne demande plus que le formateur soit membre de l'ASBL" do
    p = proposal.tap(&:save!)
    assert_not p.experience_trainer.asbl_member?
    p.select!(by: @user)
    assert_equal "selected", p.reload.status
  end

  test "retenir crée la session, sa séance et son prix, attribue la date et décline les autres" do
    make_member!
    p = proposal.tap(&:save!)
    the_other = ExperienceTrainer.for_contact!(hub: @hub, contact: @hub.contacts.create!(kind: "person", first_name: "Anne", email: "anne@example.com"))
    other = proposal(experience_trainer: the_other, title: "Taille d'hiver").tap(&:save!)

    activity = p.select!(by: @user)

    assert activity.persisted?
    assert_equal "academy", activity.kind
    assert_equal @type, activity.training_type
    assert_equal @venue, activity.training_location
    assert_equal 14, activity.max_participants
    assert_equal [ @contact.id ], activity.facilitator_ids
    entry = Recording.where(bucket: activity, recordable_type: "ScheduleEntry").first.recordable
    assert_equal @slot.starts_at, entry.starts_at
    assert_equal @slot.ends_at, entry.ends_at
    list = activity.participant_list_root(creator: @user).recordable
    assert_equal 5000, list.base_category.price_cents
    assert_equal 0, list.base_category.deposit_cents, "paiement intégral : pas d'acompte"
    assert_equal 21, activity.vat_rate.to_i

    assert_equal "selected", p.reload.status
    assert_equal activity, p.project
    assert_equal "assigned", @slot.reload.status
    assert_equal activity, @slot.project
    assert_equal "declined", other.reload.status

    error = assert_raises(ExperienceProposal::NotSelectable) { other.select!(by: @user) }
    assert_equal "slot_taken", error.message
  end

  test "une proposition déclinée se retient encore ; une retirée, non" do
    p = proposal.tap(&:save!)
    p.update!(status: "declined", decided_at: Time.current, decided_by: @user)
    assert_equal "declined", p.reload.status
    p.select!(by: @user)
    assert_equal "selected", p.reload.status

    other = ExperienceTrainer.for_contact!(hub: @hub, contact: @hub.contacts.create!(kind: "person", first_name: "Anne", email: "anne@example.com"))
    removed = proposal(experience_trainer: other, title: "Taille d'hiver").tap(&:save!)
    removed.withdraw!
    error = assert_raises(ExperienceProposal::NotSelectable) { removed.select!(by: @user) }
    assert_equal "not_submitted", error.message
  end

  test "une date attribuée ne se rouvre pas par le formulaire" do
    make_member!
    proposal.tap(&:save!).select!(by: @user)
    assert_not @slot.reload.update(status: "open")
    assert @slot.errors.of_kind?(:status, :already_assigned)
  end

  test "une date qui a reçu une proposition ne se supprime pas" do
    proposal.save!
    assert_not @slot.destroy
  end
end
