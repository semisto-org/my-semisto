require "test_helper"

# Semisto Experience (2026-10-07) — les emails du parcours d'un formateur.
class ExperienceMailerTest < ActionMailer::TestCase
  setup do
    travel_to Time.zone.local(2026, 10, 7, 10)
    @hub = hubs(:wallonie)
    type = @hub.training_types.create!(name: "Semisto Experience", experience: true)
    @slot = @hub.experience_slots.create!(training_type: type, date: Date.new(2027, 3, 13), start_time: "09:30", end_time: "15:30")
    contact = @hub.contacts.create!(kind: "person", first_name: "Julien", last_name: "Greffeur", email: "julien@example.com")
    @trainer = ExperienceTrainer.for_contact!(hub: @hub, contact: contact)
    @proposal = @hub.experience_proposals.new(experience_slot: @slot, experience_trainer: @trainer, title: "Greffer ses fruitiers",
                                              summary: "Une journée.", min_participants: 6, max_participants: 12, price_euros: "60",
                                              billing_name: "Julien", billing_number: "BE01")
    @proposal.accept_agreement!(@hub.experience_agreements.create!(body: "Art."))
    @proposal.save!
  end

  teardown { travel_back }

  test "l'invitation porte le lien personnel" do
    mail = ExperienceMailer.invitation(@trainer)
    assert_equal [ "julien@example.com" ], mail.to
    assert_equal [ ExperienceMailer::ACADEMY_INBOX ], mail.reply_to
    assert_includes mail.html_part.body.to_s, "/experience/#{@trainer.token}"
    assert_includes mail.text_part.body.to_s, "/experience/#{@trainer.token}"
  end

  test "la coordination est avertie d'une proposition, avec réponse directe au formateur" do
    mail = ExperienceMailer.proposal_received(@proposal)
    assert_equal [ ExperienceMailer::ACADEMY_INBOX ], mail.to
    assert_equal [ "julien@example.com" ], mail.reply_to
    assert_includes mail.subject, "Julien GREFFEUR"
    assert_includes mail.text_part.body.to_s, "Greffer ses fruitiers"
  end

  test "la réponse dit retenue ou non retenue" do
    @proposal.update!(status: "declined")
    mail = ExperienceMailer.proposal_decided(@proposal)
    assert_includes mail.text_part.body.to_s, "n'a pas été retenue"
    @proposal.update!(status: "selected")
    assert_includes ExperienceMailer.proposal_decided(@proposal).subject, "est retenue"
  end

  test "le formateur·rice reçoit un accusé de réception, au prénom et au tutoiement" do
    mail = ExperienceMailer.proposal_acknowledged(@proposal)
    assert_equal [ "julien@example.com" ], mail.to
    assert_equal [ ExperienceMailer::ACADEMY_INBOX ], mail.reply_to
    assert_includes mail.subject, "Greffer ses fruitiers"
    text = mail.text_part.body.to_s
    assert_includes text, "Bonjour Julien,"
    assert_not_includes text, "Greffeur"
    assert_includes text, "Ta proposition"
    assert_includes text, "/experience/#{@trainer.token}"
    assert_includes mail.html_part.body.to_s, "bien reçue"
  end

  test "l'invitation tutoie et salue au prénom" do
    text = ExperienceMailer.invitation(@trainer).text_part.body.to_s
    assert_includes text, "Bonjour Julien,"
    assert_includes text, "Nous te proposons d'y animer ton activité"
    assert_not_includes text, "vous"
  end
end
