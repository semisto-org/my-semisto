require "test_helper"

# Semisto Experience (Michael, 2026-12-22) : l'appel public à formateur·rices,
# /semisto-experience/:hub. Le calendrier se lit, le lien personnel part par
# e-mail et ne s'affiche jamais.
class PublicExperienceCallsTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  setup do
    @hub = hubs(:wallonie)
    @type = @hub.training_types.create!(name: "Semisto Experience", experience: true)
    @venue = @hub.training_locations.create!(name: "Jardins d'ici")
    travel_to Date.new(2026, 12, 22)
    @open = @hub.experience_slots.create!(training_type: @type, training_location: @venue, date: Date.new(2027, 4, 10),
                                          start_time: "09:30", end_time: "15:30", theme: "Semis et boutures")
    @closed = @hub.experience_slots.create!(training_type: @type, date: Date.new(2027, 5, 8), start_time: "09:30", end_time: "15:30",
                                            status: "closed", theme: "Retiré")
    @late = @hub.experience_slots.create!(training_type: @type, date: Date.new(2027, 2, 13), start_time: "09:30", end_time: "15:30",
                                          proposals_deadline: Date.new(2026, 11, 13))
  end

  teardown { travel_back }

  test "hub inconnu ou sans type Semisto Experience : 404 plat" do
    get public_experience_call_path("nexistepas")
    assert_response :not_found
    @type.update_columns(experience: false)
    get public_experience_call_path(@hub.slug)
    assert_response :not_found
  end

  test "le calendrier montre les dates à venir et leur état, jamais une date retirée" do
    get public_experience_call_path(@hub.slug)
    assert_response :success
    assert_select "[data-testid=slot-open]", 1 do
      assert_select "[data-testid=slot-theme]", text: "Thème suggéré : Semis et boutures"
    end
    assert_select "[data-testid=slot-open] [data-testid=slot-ideas] li", text: "Semis et boutures", count: 0 # le thème posé ne se répète pas
    assert_select "[data-testid=slot-open] [data-testid=slot-ideas] li", text: "Greffe en couronne"
    assert_select "[data-testid=slot-deadline_passed]", 1 do
      assert_select "[data-testid=slot-theme]", 0
      assert_select "[data-testid=slot-ideas] li", text: "Taille des fruitiers"
    end
    assert_no_match "Retiré", response.body
    assert_select "[data-testid=experience-call-form]"
  end

  test "une date attribuée montre le titre retenu et qui l'anime, jamais son e-mail" do
    trainer = ExperienceTrainer.for_contact!(hub: @hub, contact: @hub.contacts.create!(kind: "person", first_name: "Julien", last_name: "FICTIF", email: "julien@exemple.org"))
    project = @hub.projects.create!(name: "Greffer ses fruitiers", kind: "academy", creator: users(:one))
    agreement = @hub.experience_agreements.create!(body: "<p>Article 1</p>")
    proposal = @hub.experience_proposals.new(experience_slot: @open, experience_trainer: trainer, title: "Greffer ses fruitiers", summary: "Une journée",
                                             program: "Matin et après-midi", max_participants: 12, what_to_bring: "Des bottes", billing_name: "Julien Fictif", billing_number: "BE0123456789")
    proposal.accept_agreement!(agreement)
    proposal.save!
    proposal.update_columns(status: "selected", project_id: project.id)
    @open.update!(status: "assigned", project: project)

    get public_experience_call_path(@hub.slug)
    assert_select "[data-testid=slot-assigned] [data-testid=slot-programme]", text: "Au programme : Greffer ses fruitiers"
    assert_select "[data-testid=slot-assigned] [data-testid=slot-trainer]", text: "Animée par Julien Fictif"
    assert_select "[data-testid=slot-assigned] [data-testid=slot-ideas]", 0
    assert_no_match "julien@exemple.org", response.body
  end

  test "demander son lien : contact et formateur·rice créés, lien envoyé par e-mail, jamais affiché" do
    assert_difference -> { @hub.contacts.count } => 1, -> { @hub.experience_trainers.count } => 1 do
      assert_enqueued_emails 1 do
        post public_experience_call_path(@hub.slug), params: { experience_call_request: { first_name: "Léa", last_name: "Fictive", email: "Lea@Exemple.org " } }
      end
    end
    assert_redirected_to public_experience_call_thanks_path(@hub.slug)
    trainer = @hub.experience_trainers.last
    assert_equal "lea@exemple.org", trainer.email
    assert trainer.invitation_sent_at
    follow_redirect!
    assert_match "lea@exemple.org", response.body
    assert_no_match trainer.token, response.body
  end

  test "une adresse déjà connue reprend son contact et son formateur·rice" do
    contact = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Connue", email: "lea@exemple.org")
    trainer = ExperienceTrainer.for_contact!(hub: @hub, contact: contact)
    assert_no_difference -> { @hub.contacts.count } do
      assert_no_difference -> { @hub.experience_trainers.count } do
        post public_experience_call_path(@hub.slug), params: { experience_call_request: { first_name: "Autre", email: "LEA@exemple.org" } }
      end
    end
    assert_equal "Connue", contact.reload.last_name
    assert trainer.reload.invitation_sent_at
  end

  test "champs manquants : le formulaire revient avec l'erreur, rien n'est créé" do
    assert_no_difference -> { @hub.contacts.count } do
      post public_experience_call_path(@hub.slug), params: { experience_call_request: { first_name: "", email: "pas-une-adresse" } }
    end
    assert_response :unprocessable_entity
    assert_select "[data-testid=flash]"
  end

  test "le pot de miel ne crée rien" do
    assert_no_difference -> { @hub.contacts.count } do
      post public_experience_call_path(@hub.slug), params: { website: "spam", experience_call_request: { first_name: "Bot", email: "bot@exemple.org" } }
    end
  end
end
