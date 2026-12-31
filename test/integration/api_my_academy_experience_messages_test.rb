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

  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    travel_to Time.zone.local(2026, 10, 8, 10)
    @me = users(:one)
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
    @activity = proposal.select!(by: @me)
    @list = @activity.participant_list_root(creator: @me)
    @lou = register("Lou", "lou@exemple.org")
    @relay = ExperienceRelay.for_participant(@lou)
    receive_inbound_email_from_mail(to: @relay.address, from: "lou@exemple.org", subject: "Question", body: "Faut-il des gants ?")
    InterfaceGrant.find_or_create_by!(user: @me, hub: @hub, interface: "academio") { |g| g.granted_by = @me }
    sign_in_as @me
    post switch_hub_path(@hub)
  end

  teardown { travel_back }

  def register(first_name, email)
    person = @hub.contacts.create!(kind: "person", first_name: first_name, last_name: "Inscrite", email: email)
    Recording.compose!(bucket: @activity, creator: @me, parent: @list,
                       recordable: Participant.new(contact: person, status: "registered"), title: person.display_name).recordable
  end

  test "la liste : le fil le plus récent d'abord, « à répondre », le nombre de messages, l'extrait" do
    noe = register("Noé", "noe@exemple.org")
    other = ExperienceRelay.for_participant(noe)
    travel 1.hour
    other.experience_messages.create!(hub: @hub, direction: "to_participant", body: "Bienvenue à la journée.")
    get "/api/v1/my/academy/experience/messages"
    assert_response :success
    m = JSON.parse(response.body)["academy_experience_messages"]
    assert_equal [ other.id, @relay.id ], m["threads"].map { |f| f["id"] }
    lou = m["threads"].last
    assert_equal({ "registrant" => @relay.participant_name, "session" => @activity.name, "trainer" => "Julien GREFFEUR", "excerpt" => "Faut-il des gants ?",
                   "to_answer" => true, "messages" => 1, "messages_label" => "1 message", "url" => "/app/academy/experience/messages/#{@relay.id}" },
                 lou.except("id", "last_on"))
    assert_not m["threads"].first["to_answer"], "le dernier mot est au formateur"
    assert_equal "/app/academy/experience/messages", m["panes"].find { |v| v["key"] == "conversations" }["url"]
  end

  test "un fil : les messages dans l'ordre, qui parle, la réponse possible" do
    @relay.experience_messages.create!(hub: @hub, direction: "to_participant", author: @me, subject: "Re: Question", body: "Oui, des gants.")
    get "/api/v1/my/academy/experience/messages/#{@relay.id}"
    assert_response :success
    f = JSON.parse(response.body)["academy_experience_thread"]
    assert_equal @relay.participant_name, f.dig("thread", "registrant")
    assert_equal [ [ "to_trainer", @relay.participant_name, false, "Faut-il des gants ?" ],
                   [ "to_participant", "Coordination (#{@me.display_name})", true, "Oui, des gants." ] ],
                 f["messages"].map { |x| [ x["direction"], x["de"], x["coordination"], x["body"].strip ] }
    assert_equal "Re: Question", f["messages"].last["subject"]
    assert_equal({ "possible" => true, "refusal" => nil }, f["reply"])
  end

  test "une réponse de la coordination dont l'auteur n'a plus de nom se signe « Coordination Semisto », sans tiret" do
    message = @relay.experience_messages.new(hub: @hub, direction: "to_participant", author_id: @me.id, body: "Oui.", created_at: Time.current)
    message.association(:author).target = nil
    message.association(:author).loaded!
    page = AcademyExperienceMessagesResource::ThreadView.new(@relay, [ message ])
    de = AcademyExperienceMessagesResource::ThreadResource.new(page).serializable_hash.deep_stringify_keys.dig("messages", 0, "de")
    assert_equal "Coordination Semisto", de
  end

  test "répondre : le message part à l'inscrit, signé de la coordination, avec la session de l'écran" do
    assert_difference -> { @relay.experience_messages.count }, 1 do
      assert_enqueued_emails 1 do
        post "/api/v1/my/academy/experience/messages/#{@relay.id}/replies", params: { subject: "", body: "  Oui, des gants de jardin. " },
                                                                              headers: ORIGIN, as: :json
      end
    end
    assert_response :created
    assert_equal "Message envoyé à #{@relay.participant_name}.", JSON.parse(response.body)["announcement"]
    message = @relay.experience_messages.last
    assert_equal [ "to_participant", @me.id, "Oui, des gants de jardin." ], [ message.direction, message.author_id, message.body ]
  end

  test "répondre : un message vide, un fil fermé, un inscrit sans adresse sont refusés" do
    post "/api/v1/my/academy/experience/messages/#{@relay.id}/replies", params: { body: " " }, headers: ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal "invalid", JSON.parse(response.body).dig("error", "code")

    @lou.contact.update_columns(email: nil)
    post "/api/v1/my/academy/experience/messages/#{@relay.id}/replies", params: { body: "Bonjour" }, headers: ORIGIN, as: :json
    assert_equal "participant_without_email", JSON.parse(response.body).dig("error", "code")
    get "/api/v1/my/academy/experience/messages/#{@relay.id}"
    assert_equal({ "possible" => false, "refusal" => I18n.t("my_semisto.experience.messages.no_email") },
                 JSON.parse(response.body).dig("academy_experience_thread", "reply"))

    @lou.contact.update_columns(email: "lou@exemple.org")
    @lou.update!(status: "cancelled")
    assert_no_difference -> { ExperienceMessage.count } do
      post "/api/v1/my/academy/experience/messages/#{@relay.id}/replies", params: { body: "Bonjour" }, headers: ORIGIN, as: :json
    end
    assert_equal "relay_closed", JSON.parse(response.body).dig("error", "code")
    get "/api/v1/my/academy/experience/messages/#{@relay.id}"
    assert_equal "Ce fil est fermé : l'inscription est annulée ou la session n'a plus de formateur.",
                 JSON.parse(response.body).dig("academy_experience_thread", "reply", "refusal")
  end

  test "sans le grant academio : 403 sur la liste, le fil et la réponse" do
    InterfaceGrant.where(user: @me, hub: @hub, interface: "academio").delete_all
    get "/api/v1/my/academy/experience/messages"
    assert_response :forbidden
    get "/api/v1/my/academy/experience/messages/#{@relay.id}"
    assert_response :forbidden
    post "/api/v1/my/academy/experience/messages/#{@relay.id}/replies", params: { body: "Bonjour" }, headers: ORIGIN, as: :json
    assert_response :forbidden
  end

  test "isolation : le fil d'un autre hub est introuvable et absent de la liste" do
    @relay.update_columns(hub_id: hubs(:catalunya).id)
    ExperienceMessage.where(experience_relay_id: @relay.id).update_all(hub_id: hubs(:catalunya).id)
    get "/api/v1/my/academy/experience/messages/#{@relay.id}"
    assert_response :not_found
    assert_no_difference -> { ExperienceMessage.count } do
      post "/api/v1/my/academy/experience/messages/#{@relay.id}/replies", params: { body: "Bonjour" }, headers: ORIGIN, as: :json
    end
    assert_response :not_found
    get "/api/v1/my/academy/experience/messages"
    assert_equal [], JSON.parse(response.body).dig("academy_experience_messages", "threads")
  end
end
