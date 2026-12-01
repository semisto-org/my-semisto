require "test_helper"

# Semisto Experience (2026-10-07) — étape 2, de bout en bout : la coordination
# publie la convention et invite un formateur ; le formateur, par son lien
# personnel, propose, corrige, retire ; la coordination retient ou décline.
class ExperienceProposalsWebTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  setup do
    travel_to Time.zone.local(2026, 10, 7, 10)
    @user = users(:one)
    @hub = hubs(:wallonie)
    @type = @hub.training_types.create!(name: "Semisto Experience", experience: true)
    @lieu = @hub.training_locations.create!(name: "Naninne")
    @slot = @hub.experience_slots.create!(training_type: @type, training_location: @lieu, date: Date.new(2027, 3, 13),
                                          start_time: "09:30", end_time: "15:30", theme: "Greffe")
  end

  teardown { travel_back }

  def coordination!
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)
  end

  def trainer!(email: "julien@example.com")
    contact = @hub.contacts.create!(kind: "person", first_name: "Julien", last_name: "Greffeur", email: email)
    ExperienceTrainer.for_contact!(hub: @hub, contact: contact)
  end

  def proposal_params(**extra)
    { experience_slot_id: @slot.id, title: "Greffer ses fruitiers", summary: "Une journée de greffe.",
      min_participants: "6", max_participants: "14", price_euros: "65", billing_name: "Julien Greffeur",
      billing_number: "BE0123456789", planned_costs: [ { label: "Porte-greffes", amount_euros: "42,50" } ] }.merge(extra)
  end

  test "la coordination publie la convention, invite un formateur et lui envoie son lien" do
    coordination!
    get academio_experience_agreement_path
    assert_response :success
    assert_select "[data-testid=agreement-none]"
    assert_select "lexxy-editor[data-testid=agreement-editor]"
    post academio_experience_agreement_path, params: { experience_agreement: { body: "<h2>Article 1</h2><p>Être <strong>membre</strong>.</p>" } }
    assert_equal 1, ExperienceAgreement.current_for(@hub).version
    assert_includes ExperienceAgreement.current_for(@hub).body.to_trix_html, "<strong>membre</strong>"
    post academio_experience_agreement_path, params: { experience_agreement: { body: "Article 1 revu." } }
    get academio_experience_agreement_path
    assert_select "[data-testid=agreement-current]", text: /Version 2/
    assert_select "[data-testid=agreement-versions] li", 2

    get academio_experience_trainers_path
    assert_response :success
    assert_difference -> { @hub.experience_trainers.count }, 1 do
      post academio_experience_trainers_path, params: { contact: { first_name: "Julien", last_name: "Greffeur", email: "julien@example.com" } }
    end
    trainer = @hub.experience_trainers.last
    assert_equal "julien@example.com", trainer.email

    get academio_experience_trainers_path
    assert_select "[data-testid=experience-trainer]", 1
    assert_select "[data-testid=trainer-link][value=?]", public_experience_url(trainer.token)
    assert_select "[data-testid=trainer-member]", text: "Pas encore membre"

    assert_enqueued_emails 1 do
      post send_invitation_academio_experience_trainer_path(trainer)
    end
    assert trainer.reload.invitation_sent_at

    old = trainer.token
    post regenerate_link_academio_experience_trainer_path(trainer)
    assert_not_equal old, trainer.reload.token
    get public_experience_path(old)
    assert_response :not_found
  end

  test "le formateur voit les dates ouvertes, propose en acceptant la convention, corrige puis retire" do
    agreement = @hub.experience_agreements.create!(body: "<p>Article 1 : être <strong>membre</strong>.</p><script>alert(1)</script>")
    trainer = trainer!
    get public_experience_path(trainer.token)
    assert_response :success
    assert_select "[data-testid=open-slot]", 1
    assert_select "[data-testid=membership-notice]"

    get public_experience_new_proposal_path(trainer.token, slot_id: @slot.id)
    assert_response :success
    assert_select "[data-testid=agreement-box] strong", "membre"
    assert_select "[data-testid=agreement-box] script", 0
    # Le formulaire du test du 2026-10-12 : astérisque expliqué, horaires fixes,
    # public fixe (plus de champ), « À prévoir » prérempli, convention sans ASBL.
    assert_select "[data-testid=required-note]", text: /astérisque/
    assert_select "[data-testid=program-hint]", text: /12 h 30 à 13 h 30/
    assert_select "[data-testid=audience-note]", text: /débutant·es en jardin-forêt/
    assert_select "textarea[name='experience_proposal[audience]']", 0
    assert_select "[data-testid=field-what-to-bring]", text: /pique-nique/
    assert_select "[data-testid=agreement-box]", text: /J'ai lu et j'accepte la convention \(version \d+\)\./
    assert_select "[data-testid=agreement-box]", text: /adhésion/, count: 0
    assert_select "[data-testid=fixed-terms]", text: /50,00.*minimum de 6/m
    assert_select "input[name='experience_proposal[price_euros]']", 0
    assert_select "input[name='experience_proposal[min_participants]']", 0
    assert_select "[data-testid=billing-volunteer]"

    # Sans accepter la convention, rien ne part.
    assert_no_difference -> { ExperienceProposal.count } do
      post public_experience_proposals_path(trainer.token), params: { experience_proposal: proposal_params }
    end
    assert_response :unprocessable_entity

    # Deux emails : l'avis à la coordination et l'accusé de réception au formateur·rice.
    assert_enqueued_emails 2 do
      post public_experience_proposals_path(trainer.token), params: { experience_proposal: proposal_params, accept_agreement: "1" }
    end
    proposal = trainer.experience_proposals.last
    assert_redirected_to public_experience_path(trainer.token)
    assert_equal agreement, proposal.experience_agreement
    assert_equal 4250, proposal.planned_costs_cents
    # Convention v2 : le prix envoyé (65 €) ne compte pas, Semisto fixe 50 € et le minimum.
    assert_equal 5000, proposal.price_cents
    assert_equal ExperienceProposal::DEFAULT_MIN_PARTICIPANTS, proposal.min_participants
    assert_equal "invoice", proposal.billing_mode

    get public_experience_path(trainer.token)
    assert_select "[data-testid=my-proposal]", 1
    assert_select "[data-testid=proposal-status]", text: "Envoyée"

    get public_experience_edit_proposal_path(trainer.token, proposal)
    assert_response :success
    # Le volontariat se passe du numéro d'entreprise.
    patch public_experience_proposal_path(trainer.token, proposal),
          params: { experience_proposal: proposal_params(billing_mode: "volunteer", billing_number: "") }
    assert proposal.reload.volunteer?
    patch public_experience_proposal_path(trainer.token, proposal), params: { experience_proposal: proposal_params(title: "Greffe en fente") }
    assert_equal "Greffe en fente", proposal.reload.title

    post public_experience_withdraw_proposal_path(trainer.token, proposal)
    assert_equal "withdrawn", proposal.reload.status
    get public_experience_edit_proposal_path(trainer.token, proposal)
    assert_redirected_to public_experience_path(trainer.token)
  end

  test "un formateur ne voit ni ne touche la proposition d'un autre" do
    agreement = @hub.experience_agreements.create!(body: "Article 1.")
    julien = trainer!
    anne = trainer!(email: "anne@example.com")
    p = @hub.experience_proposals.new(proposal_params.merge(experience_trainer: julien))
    p.accept_agreement!(agreement)
    p.save!

    get public_experience_path(anne.token)
    assert_select "[data-testid=my-proposal]", 0
    get public_experience_edit_proposal_path(anne.token, p)
    assert_response :not_found
    post public_experience_withdraw_proposal_path(anne.token, p)
    assert_response :not_found
    assert_equal "submitted", p.reload.status
  end

  test "sans convention publiée, le formateur ne peut pas proposer" do
    trainer = trainer!
    get public_experience_path(trainer.token)
    assert_select "[data-testid=propose]", 0
    post public_experience_proposals_path(trainer.token), params: { experience_proposal: proposal_params, accept_agreement: "1" }
    assert_response :unprocessable_entity
    assert_equal 0, ExperienceProposal.count
  end

  test "la coordination retient une proposition, même d'un non-membre : la session naît, les autres sont déclinées" do
    coordination!
    agreement = @hub.experience_agreements.create!(body: "Article 1.")
    julien = trainer!
    anne = trainer!(email: "anne@example.com")
    pj = @hub.experience_proposals.new(proposal_params.merge(experience_trainer: julien)).tap { |p| p.accept_agreement!(agreement) }.tap(&:save!)
    pa = @hub.experience_proposals.new(proposal_params(title: "Taille").merge(experience_trainer: anne)).tap { |p| p.accept_agreement!(agreement) }.tap(&:save!)

    get academio_experience_slots_path(year: 2027)
    assert_select "[data-testid=experience-slot-proposals]", text: "2 propositions"

    get edit_academio_experience_slot_path(@slot)
    assert_select "[data-testid=experience-proposal]", 2
    assert_select "[data-testid=proposal-member]", text: "Pas encore membre", count: 2
    assert_select "[data-testid=select-proposal]:not([disabled])", 2

    assert_enqueued_emails 2 do
      post select_academio_experience_proposal_path(pj)
    end
    activity = pj.reload.project
    assert_redirected_to project_path(activity)
    assert_equal "declined", pa.reload.status
    assert_equal "assigned", @slot.reload.status

    get edit_academio_experience_slot_path(@slot)
    assert_select "[data-testid=experience-assigned-project] a", text: activity.name
    assert_select "[data-testid=select-proposal]", 0
  end

  test "retenir un formateur pas en ordre lui demande sa cotisation, avec le lien dans l'email de réponse" do
    MembershipFeeRate.create!(hub: @hub, membership_type: "adherent", amount_cents: 2000,
                              valid_from: Date.new(2026, 1, 1), valid_until: Date.new(2028, 12, 31))
    coordination!
    agreement = @hub.experience_agreements.create!(body: "Article 1.")
    julien = trainer!
    pj = @hub.experience_proposals.new(proposal_params.merge(experience_trainer: julien)).tap { |p| p.accept_agreement!(agreement) }.tap(&:save!)

    assert_difference -> { MembershipFee.count }, 1 do
      post select_academio_experience_proposal_path(pj)
    end
    julien.reload
    fee = julien.enrollment.next_pending_fee
    assert_equal 2000, fee.amount_cents
    assert fee.requested_at.present?
    assert_equal julien.contact.reload.member, julien.enrollment.member
    assert_equal :requested, julien.membership_state
    refute julien.asbl_member?

    mail = ExperienceMailer.proposal_decided(pj.reload)
    assert_includes mail.text_part.body.to_s, "Payer ma cotisation : http://"
    assert_includes mail.html_part.body.to_s, fee.pending_payment.pay_token

    get edit_academio_experience_slot_path(@slot)
    assert_select "[data-testid=proposal-member]", text: "Cotisation demandée"

    # Une seconde demande reprend la cotisation en attente, sans doublon.
    assert_no_difference -> { MembershipFee.count } do
      assert_equal fee, Experience::MembershipRequest.new(julien).call
    end

    # Un formateur en ordre ne reçoit aucune demande.
    fee.update!(status: "paid", paid_at: Time.current)
    assert_equal :member, julien.reload.membership_state
    assert_nil Experience::MembershipRequest.new(julien).call
    refute_includes ExperienceMailer.proposal_decided(pj).text_part.body.to_s, "cotisation"
  end

  test "décliner une proposition prévient le formateur ; une proposition d'un autre hub est introuvable" do
    coordination!
    agreement = @hub.experience_agreements.create!(body: "Article 1.")
    p = @hub.experience_proposals.new(proposal_params.merge(experience_trainer: trainer!)).tap { |x| x.accept_agreement!(agreement) }.tap(&:save!)
    assert_enqueued_emails 1 do
      post decline_academio_experience_proposal_path(p)
    end
    assert_equal "declined", p.reload.status

    # Déclinée, elle se retient encore si l'on change d'avis.
    get edit_academio_experience_slot_path(@slot)
    assert_select "[data-testid=select-proposal]", 1
    assert_select "[data-testid=decline-proposal]", 0
    post select_academio_experience_proposal_path(p)
    assert_equal "selected", p.reload.status

    ailleurs = hubs(:catalunya)
    type = ailleurs.training_types.create!(name: "Experience", experience: true)
    slot = ailleurs.experience_slots.create!(training_type: type, date: Date.new(2027, 3, 13), start_time: "09:30", end_time: "15:30")
    contact = ailleurs.contacts.create!(kind: "person", first_name: "Pau", email: "pau@example.com")
    foreign = ailleurs.experience_proposals.new(proposal_params(experience_slot_id: slot.id).merge(experience_trainer: ExperienceTrainer.for_contact!(hub: ailleurs, contact: contact)))
    foreign.accept_agreement!(ailleurs.experience_agreements.create!(body: "Art."))
    foreign.save!
    post decline_academio_experience_proposal_path(foreign)
    assert_response :not_found
    assert_equal "submitted", foreign.reload.status
  end
end
