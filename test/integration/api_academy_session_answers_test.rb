require "test_helper"

# v2 : la sous-page « Réponses au formulaire » d'une session
# (`GET /api/v1/my/academy/sessions/:id/answers`), jumelle de l'écran v1
# `participant_lists/answers#show`. Lecture pure ; garde : appartenance au projet,
# sans grant. Seul le lien « Modifier la question » demande `academio`.
class ApiAcademySessionAnswersTest < ActionDispatch::IntegrationTest
  QUESTION = "Quel est ton profil professionnel, en 2 phrases ?".freeze

  setup do
    @hub = hubs(:wallonie)
    @user = users(:two) # simple membre du hub, sans grant
    sign_in_as @user
    post switch_hub_path(@hub)
    @type = @hub.training_types.create!(name: "Formation pour les pros", registration_question: QUESTION)
    @activity = Project.create!(hub: @hub, name: "Concevoir sa forêt comestible", kind: "academy", academy_status: "planned",
                                registration_mode: "closed", creator: @user, access: "invite_only", training_type: @type)
    @activity.project_memberships.create!(user: @user)
    @list = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
  end

  def inscrire(first_name, status: "registered", question: QUESTION, reponse: "")
    contact = @hub.contacts.create!(kind: "person", first_name: first_name, last_name: "Exemple", email: "#{first_name.downcase}@exemple.org")
    Recording.compose!(bucket: @activity, creator: @user, parent: @list, title: first_name,
                       recordable: Participant.new(contact: contact, status: status, registration_question: question, registration_answer: reponse))
  end

  def lire
    get "/api/v1/my/academy/sessions/#{@list.id}/answers"
    assert_response :success
    JSON.parse(response.body)["academy_session_answers"]
  end

  test "the question, then one row per registration not cancelled, oldest first; the tab leads here" do
    nina = inscrire("Nina", reponse: "Maraîchère.\nJe plante une forêt comestible.")
    inscrire("Zoé", status: "cancelled", reponse: "Annulée")
    tom = inscrire("Tom")
    lea = inscrire("Lea", question: "Ton terrain ?", reponse: "Un verger")

    a = lire
    assert_equal QUESTION, a["question"]
    assert_nil a["modifier_question"], "without the academio grant, no link to the type"
    assert_equal "/participant_lists/#{@list.id}/answers.csv", a["export_url"]
    assert_equal [ nina.id, tom.id, lea.id ], a["reponses"].map { |r| r["id"] }
    assert_equal "Maraîchère.\nJe plante une forêt comestible.", a["reponses"][0]["reponse"]
    assert_equal "/app/academy/sessions/#{@list.id}/registrations/#{nina.id}", a["reponses"][0]["fiche"]
    assert_nil a["reponses"][0]["question_posee"]
    assert_nil a["reponses"][1]["reponse"]
    assert_equal "Ton terrain ?", a["reponses"][2]["question_posee"], "the question changed since: say what was asked"
    assert_equal "/app/academy/sessions/#{@list.id}/answers", a.dig("entete", "onglets").find { |o| o["cle"] == "answers" }["url"]

    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)
    assert_equal "/app/academy/types/#{@type.id}", lire["modifier_question"]
  end

  test "no question on the type: null, and nobody yet" do
    @type.update!(registration_question: "")
    a = lire
    assert_nil a["question"]
    assert_empty a["reponses"]
  end

  test "outside the project, a non-academy project, or another hub: 404" do
    outsider = User.create!(email_address: "outsider@exemple.org", password: "secret-password-123", first_name: "Hors", last_name: "Projet")
    @hub.memberships.create!(user: outsider, role: "member")
    sign_in_as outsider
    post switch_hub_path(@hub)
    get "/api/v1/my/academy/sessions/#{@list.id}/answers"
    assert_response :not_found

    sign_in_as @user
    post switch_hub_path(@hub)
    @activity.update!(kind: "circle")
    get "/api/v1/my/academy/sessions/#{@list.id}/answers"
    assert_response :not_found
    @activity.update!(kind: "academy")

    sign_in_as users(:one)
    post switch_hub_path(@hub)
    far = Current.set(user: users(:one), hub: hubs(:catalunya)) do
      p = Project.create!(hub: hubs(:catalunya), name: "Ailleurs", kind: "academy", creator: users(:one))
      p.install_tool!(kind: "participant_list", name: "Participants", creator: users(:one)).root_recording
    end
    get "/api/v1/my/academy/sessions/#{far.id}/answers"
    assert_response :not_found
  end
end
