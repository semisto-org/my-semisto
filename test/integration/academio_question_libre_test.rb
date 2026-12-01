require "test_helper"

# Academy (2026-10-09) — LA QUESTION LIBRE DU FORMULAIRE D'INSCRIPTION. Réglée sur
# le type d'activité, posée sur le formulaire public de toutes ses sessions ; la
# réponse est gardée avec la question posée, se lit sur la ligne de l'inscrit·e,
# dans la sous-page « Réponses », et s'exporte en CSV.
class AcademioQuestionLibreTest < ActionDispatch::IntegrationTest
  QUESTION = "Quel est ton profil professionnel, en 2 phrases ?".freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @type = @hub.training_types.create!(name: "Formation pour les pros", registration_question: QUESTION)
    @activity = Project.create!(hub: @hub, name: "Pros 2027", kind: "academy",
      registration_mode: "open", academy_status: "planned", creator: @user, training_type: @type)
    @activity.project_memberships.create!(user: @user)
    @list_rec = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    @token = @list_rec.recordable.ensure_registration_token!
  end

  def register(email: "ana@example.com", answer: nil)
    post public_inscription_path(@token), params: { participant: {
      contact_name: "Ana Lopez", email: email, phone: "0470 12 34 56", terms: "1", payment_type: "full",
      registration_answer: answer
    }.compact }
  end

  def display_name_for(email) = Contact.find_by(email: email).display_name

  def last_participant = @list_rec.children.where(recordable_type: "Participant").order(:id).last.recordable

  test "le formulaire public pose la question du type, et seulement s'il y en a une" do
    get public_inscription_path(@token)
    assert_select "[data-testid=registration-question]", text: /#{Regexp.escape(QUESTION)}/
    assert_select "[data-testid=field-registration-answer]:not([required])"

    @type.update!(registration_question: "")
    get public_inscription_path(@token)
    assert_select "[data-testid=registration-question]", false
  end

  test "la réponse est gardée avec la question posée" do
    register(answer: "  Paysagiste depuis 10 ans.\nJe veux me former aux jardins-forêts.  ")
    assert_redirected_to public_inscription_confirmation_path(@token)

    pa = last_participant
    assert_equal QUESTION, pa.registration_question
    assert_equal "Paysagiste depuis 10 ans.\nJe veux me former aux jardins-forêts.", pa.registration_answer
    assert_not pa.form_data.key?("registration_answer")

    # Reformuler la question ne réécrit pas ce à quoi la personne a répondu.
    @type.update!(registration_question: "Autre question ?")
    assert_equal QUESTION, pa.reload.registration_question
  end

  test "sans question, une réponse forgée n'est pas retenue" do
    @type.update!(registration_question: "")
    register(answer: "spam")
    assert_equal "", last_participant.registration_answer
  end

  test "réponse obligatoire : l'inscription s'arrête sans réponse" do
    @type.update!(registration_question_required: true)
    get public_inscription_path(@token)
    assert_select "[data-testid=field-registration-answer][required]"

    assert_no_difference -> { Participant.count } do
      register(answer: "  ")
    end
    assert_response :unprocessable_entity
    assert_match CGI.escapeHTML(I18n.t("public.inscription.question_required", question: QUESTION)), response.body

    register(answer: "Maraîchère.")
    assert_equal "Maraîchère.", last_participant.registration_answer
  end

  test "la question se règle dans le gabarit du type" do
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)
    get edit_academio_type_path(@type)
    assert_select "input[data-testid=type-registration-question][value=?]", QUESTION

    patch academio_type_path(@type), params: { training_type: {
      registration_question: "  Ton   métier ?  ", registration_question_required: "1"
    } }
    @type.reload
    assert_equal "Ton métier ?", @type.registration_question
    assert @type.registration_question_required
  end

  test "les réponses se lisent sur la ligne, dans « Réponses » et en CSV" do
    register(answer: "Paysagiste depuis 10 ans.")
    register(email: "bob@example.com")

    sign_in_as @user
    post switch_hub_path(@hub)
    get participant_list_path(@list_rec)
    assert_response :success
    assert_select "[data-testid=participant-answer]", text: /Paysagiste depuis 10 ans/
    assert_select "[data-testid=answers-door-count]", text: "1"

    get participant_list_answers_path(@list_rec)
    assert_response :success
    assert_select "[data-testid=answers-question]", text: /#{Regexp.escape(QUESTION)}/
    assert_select "[data-testid=answer-row]", 2
    assert_select "[data-testid=answer-text]", text: "Paysagiste depuis 10 ans."

    get participant_list_answers_path(@list_rec, format: :csv)
    assert_response :success
    assert_match "text/csv", response.media_type
    rows = CSV.parse(response.body.delete_prefix("﻿"), col_sep: ";")
    assert_equal I18n.t("training.answers.csv.answer"), rows.first.last
    assert_equal [ display_name_for("ana@example.com"), "ana@example.com" ], rows[1].first(2)
    assert_equal [ QUESTION, "Paysagiste depuis 10 ans." ], rows[1].last(2)
    assert_equal 3, rows.size
  end

  test "pas de porte « Réponses » quand le type ne pose pas de question" do
    @type.update!(registration_question: "")
    sign_in_as @user
    post switch_hub_path(@hub)
    get participant_list_path(@list_rec)
    assert_select "[data-testid=open-answers]", false
  end

  test "« Réponses » est gardée par la visibilité du projet" do
    outsider = users(:two)
    sign_in_as outsider
    get participant_list_answers_path(@list_rec)
    assert_includes [ 302, 404 ], response.status
  end
end
