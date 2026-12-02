require "test_helper"
require "action_mailbox/test_helper"

# v2 : les fils relais de Semisto Experience vus par la coordination, en
# React. Ce que lisent la liste (`GET /my/academy/experience/messages`) et un
# fil (`…/messages/:id`), et la réponse à l'inscrit à la place du formateur
# (`POST …/messages/:id/reponses`), comme l'écran v1 ; même garde (le grant
# `academio` dans le hub courant), et rien d'un autre hub.
class ApiMyAcademyExperienceMessagesTest < ActionDispatch::IntegrationTest
  include ActionMailbox::TestHelper
  include ActionMailer::TestHelper

  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    travel_to Time.zone.local(2026, 10, 8, 10)
    @moi = users(:one)
    @hub = hubs(:wallonie)
    type = @hub.training_types.create!(name: "Semisto Experience", experience: true)
    slot = @hub.experience_slots.create!(training_type: type, date: Date.new(2027, 3, 13), start_time: "09:30", end_time: "15:30")
    contact = @hub.contacts.create!(kind: "person", first_name: "Julien", last_name: "Greffeur", email: "julien@exemple.org")
    trainer = ExperienceTrainer.for_contact!(hub: @hub, contact: contact)
    agreement = @hub.experience_agreements.create!(body: "Art.")
    proposal = @hub.experience_proposals.new(experience_slot: slot, experience_trainer: trainer, title: "Greffer ses fruitiers",
                                             summary: "Une journée.", min_participants: 3, max_participants: 12, price_euros: "60",
                                             billing_name: "Julien", billing_number: "BE01")
    proposal.accept_agreement!(agreement)
    proposal.save!
    @activity = proposal.select!(by: @moi)
    @list = @activity.participant_list_root(creator: @moi)
    @lou = inscrire("Lou", "lou@exemple.org")
    @relay = ExperienceRelay.for_participant(@lou)
    receive_inbound_email_from_mail(to: @relay.address, from: "lou@exemple.org", subject: "Question", body: "Faut-il des gants ?")
    InterfaceGrant.find_or_create_by!(user: @moi, hub: @hub, interface: "academio") { |g| g.granted_by = @moi }
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  teardown { travel_back }

  def inscrire(prenom, email)
    personne = @hub.contacts.create!(kind: "person", first_name: prenom, last_name: "Inscrite", email: email)
    Recording.compose!(bucket: @activity, creator: @moi, parent: @list,
                       recordable: Participant.new(contact: personne, status: "registered"), title: personne.display_name).recordable
  end

  test "la liste : le fil le plus récent d'abord, « à répondre », le nombre de messages, l'extrait" do
    noe = inscrire("Noé", "noe@exemple.org")
    autre = ExperienceRelay.for_participant(noe)
    travel 1.hour
    autre.experience_messages.create!(hub: @hub, direction: "to_participant", body: "Bienvenue à la journée.")
    get "/api/v1/my/academy/experience/messages"
    assert_response :success
    m = JSON.parse(response.body)["academy_experience_messages"]
    assert_equal [ autre.id, @relay.id ], m["fils"].map { |f| f["id"] }
    lou = m["fils"].last
    assert_equal({ "inscrit" => @relay.participant_name, "session" => @activity.name, "formateur" => "Julien GREFFEUR", "extrait" => "Faut-il des gants ?",
                   "a_repondre" => true, "messages" => 1, "messages_libelle" => "1 message", "url" => "/app/academy/experience/messages/#{@relay.id}" },
                 lou.except("id", "dernier_le"))
    assert_not m["fils"].first["a_repondre"], "le dernier mot est au formateur"
    assert_equal "/app/academy/experience/messages", m["volets"].find { |v| v["cle"] == "conversations" }["url"]
  end

  test "un fil : les messages dans l'ordre, qui parle, la réponse possible" do
    @relay.experience_messages.create!(hub: @hub, direction: "to_participant", author: @moi, subject: "Re: Question", body: "Oui, des gants.")
    get "/api/v1/my/academy/experience/messages/#{@relay.id}"
    assert_response :success
    f = JSON.parse(response.body)["academy_experience_fil"]
    assert_equal @relay.participant_name, f.dig("fil", "inscrit")
    assert_equal [ [ "to_trainer", @relay.participant_name, false, "Faut-il des gants ?" ],
                   [ "to_participant", "Coordination (#{@moi.display_name})", true, "Oui, des gants." ] ],
                 f["messages"].map { |x| [ x["sens"], x["de"], x["coordination"], x["corps"].strip ] }
    assert_equal "Re: Question", f["messages"].last["objet"]
    assert_equal({ "possible" => true, "refus" => nil }, f["reponse"])
  end

  test "une réponse de la coordination dont l'auteur n'a plus de nom se signe « Coordination Semisto », sans tiret" do
    message = @relay.experience_messages.new(hub: @hub, direction: "to_participant", author_id: @moi.id, body: "Oui.", created_at: Time.current)
    message.association(:author).target = nil
    message.association(:author).loaded!
    page = AcademyExperienceMessagesResource::Fil.new(@relay, [ message ])
    de = AcademyExperienceMessagesResource::FilResource.new(page).serializable_hash.deep_stringify_keys.dig("messages", 0, "de")
    assert_equal "Coordination Semisto", de
  end

  test "répondre : le message part à l'inscrit, signé de la coordination, avec la session de l'écran" do
    assert_difference -> { @relay.experience_messages.count }, 1 do
      assert_enqueued_emails 1 do
        post "/api/v1/my/academy/experience/messages/#{@relay.id}/reponses", params: { subject: "", body: "  Oui, des gants de jardin. " },
                                                                              headers: ORIGINE, as: :json
      end
    end
    assert_response :created
    assert_equal "Message envoyé à #{@relay.participant_name}.", JSON.parse(response.body)["annonce"]
    message = @relay.experience_messages.last
    assert_equal [ "to_participant", @moi.id, "Oui, des gants de jardin." ], [ message.direction, message.author_id, message.body ]
  end

  test "répondre : un message vide, un fil fermé, un inscrit sans adresse sont refusés" do
    post "/api/v1/my/academy/experience/messages/#{@relay.id}/reponses", params: { body: " " }, headers: ORIGINE, as: :json
    assert_response :unprocessable_content
    assert_equal "invalid", JSON.parse(response.body).dig("error", "code")

    @lou.contact.update_columns(email: nil)
    post "/api/v1/my/academy/experience/messages/#{@relay.id}/reponses", params: { body: "Bonjour" }, headers: ORIGINE, as: :json
    assert_equal "participant_without_email", JSON.parse(response.body).dig("error", "code")
    get "/api/v1/my/academy/experience/messages/#{@relay.id}"
    assert_equal({ "possible" => false, "refus" => I18n.t("my_semisto.experience.messages.no_email") },
                 JSON.parse(response.body).dig("academy_experience_fil", "reponse"))

    @lou.contact.update_columns(email: "lou@exemple.org")
    @lou.update!(status: "cancelled")
    assert_no_difference -> { ExperienceMessage.count } do
      post "/api/v1/my/academy/experience/messages/#{@relay.id}/reponses", params: { body: "Bonjour" }, headers: ORIGINE, as: :json
    end
    assert_equal "relay_closed", JSON.parse(response.body).dig("error", "code")
    get "/api/v1/my/academy/experience/messages/#{@relay.id}"
    assert_equal "Ce fil est fermé : l'inscription est annulée ou la session n'a plus de formateur.",
                 JSON.parse(response.body).dig("academy_experience_fil", "reponse", "refus")
  end

  test "sans le grant academio : 403 sur la liste, le fil et la réponse" do
    InterfaceGrant.where(user: @moi, hub: @hub, interface: "academio").delete_all
    get "/api/v1/my/academy/experience/messages"
    assert_response :forbidden
    get "/api/v1/my/academy/experience/messages/#{@relay.id}"
    assert_response :forbidden
    post "/api/v1/my/academy/experience/messages/#{@relay.id}/reponses", params: { body: "Bonjour" }, headers: ORIGINE, as: :json
    assert_response :forbidden
  end

  test "isolation : le fil d'un autre hub est introuvable et absent de la liste" do
    @relay.update_columns(hub_id: hubs(:catalunya).id)
    ExperienceMessage.where(experience_relay_id: @relay.id).update_all(hub_id: hubs(:catalunya).id)
    get "/api/v1/my/academy/experience/messages/#{@relay.id}"
    assert_response :not_found
    assert_no_difference -> { ExperienceMessage.count } do
      post "/api/v1/my/academy/experience/messages/#{@relay.id}/reponses", params: { body: "Bonjour" }, headers: ORIGINE, as: :json
    end
    assert_response :not_found
    get "/api/v1/my/academy/experience/messages"
    assert_equal [], JSON.parse(response.body).dig("academy_experience_messages", "fils")
  end
end
