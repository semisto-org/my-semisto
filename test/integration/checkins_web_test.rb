require "test_helper"

class CheckinsWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @other = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @project.project_memberships.create!(user: @other)
    @questionnaire = @project.install_tool!(kind: "questionnaire", name: "Check-ins", creator: @user).root_recording
  end

  def make_question(title: "Sur quoi tu bosses ?", frequency: "weekly")
    Recording.compose!(bucket: @project, creator: @user, parent: @questionnaire,
                       recordable: Question.new(frequency: frequency), title: title)
  end

  # ── ISC-22 — create a question ──────────────────────────────────────────
  test "create a question" do
    assert_difference -> { Question.count }, 1 do
      post questionnaire_questions_path(@questionnaire), params: { question: { title: "Qu'as-tu fait aujourd'hui ?", frequency: "daily" } }
    end
    assert_response :redirect
    question = Recording.where(recordable_type: "Question").order(:created_at).last
    assert_equal "daily", question.recordable.frequency
  end

  # ── ISC-23 — answer a question, it appears in the feed ──────────────────
  test "answer a question and see it in the feed" do
    question = make_question
    assert_difference -> { Answer.count }, 1 do
      post question_answers_path(question), params: { answer: { body: "<div>Planté des arbres</div>" } }
    end
    follow_redirect!
    assert_match "Planté des arbres", response.body
  end

  # 1099 — une réponse de check-in est boostable (barre de boost partagée).
  test "une réponse de check-in expose la barre de boost et peut être boostée" do
    question = make_question
    answer = Recording.compose!(bucket: @project, creator: @other, parent: question,
                                recordable: Answer.new, title: "Réponse")
    get question_path(question)
    assert_response :success
    assert_select "[data-testid=boost-bar]", minimum: 1
    assert_select "[data-testid=boost-form] input[name=recording_id][value=?]", answer.id.to_s

    assert_difference -> { answer.boosts.count }, 1 do
      post boosts_path(recording_id: answer.id, content: "🙌")
    end
  end

  # ── ISC-16 — list screen renders title + new-question + each question ───
  test "list screen renders the check-ins title, the new-question affordance and questions" do
    make_question(title: "Sur quoi tu bosses ?")
    get questionnaire_path(@questionnaire)
    assert_response :success
    assert_match "Check-ins", response.body
    assert_match I18n.t("ui.nouvelle_question"), response.body
    assert_match "Sur quoi tu bosses ?", response.body
  end

  # ── ISC-17 — list card shows a correct answer counter and last answer preview ──
  test "list card shows the answer count and a preview of the last answer" do
    question = make_question
    post question_answers_path(question), params: { answer: { body: "<div>Première réponse</div>" } }
    post question_answers_path(question), params: { answer: { body: "<div>Dernière réponse ici</div>" } }

    get questionnaire_path(@questionnaire)
    assert_response :success
    assert_match "2", response.body                     # counter
    assert_match "Dernière réponse ici", response.body  # last-answer preview
  end

  # ── ISC-18 — list shows responder avatars (initials pastille) ───────────
  test "list shows responder avatars" do
    question = make_question
    post question_answers_path(question), params: { answer: { body: "<div>Une réponse</div>" } }
    get questionnaire_path(@questionnaire)
    assert_response :success
    # Avatar partial renders an initials pastille with a background-color style.
    assert_match "background-color", response.body
  end

  # ── ISC-19 — feed screen header + answers ───────────────────────────────
  test "feed screen renders header and answers" do
    question = make_question(title: "Sur quoi tu bosses ?")
    post question_answers_path(question), params: { answer: { body: "<div>Ma réponse</div>" } }
    get question_path(question)
    assert_response :success
    assert_match "Sur quoi tu bosses ?", response.body
    assert_match "Ma réponse", response.body
    assert_match @user.display_name, response.body
  end

  # ── ISC-20 — feed empty state ───────────────────────────────────────────
  test "feed screen shows the empty state when nobody has answered" do
    question = make_question
    get question_path(question)
    assert_response :success
    assert_match I18n.t("ui.checkin_empty"), response.body
  end

  # ── ISC-21 — feed has an answer composer ────────────────────────────────
  test "feed screen shows the answer composer with a Répondre button" do
    question = make_question
    get question_path(question)
    assert_response :success
    assert_match I18n.t("ui.repondre"), response.body
  end

  # ── ISC-10 — opt out of a question ──────────────────────────────────────
  test "a member can opt out of a question" do
    question = make_question
    assert_difference -> { CheckinOptout.count }, 1 do
      post question_optout_path(question)
    end
    assert_response :redirect
    assert CheckinOptout.exists?(question_recording: question, user: @user)
  end

  # ── ISC-11 — opt back in (delete the opt-out) ───────────────────────────
  test "a member can opt back in to a question" do
    question = make_question
    CheckinOptout.create!(question_recording: question, user: @user)
    assert_difference -> { CheckinOptout.count }, -1 do
      delete question_optout_path(question)
    end
    assert_response :redirect
    assert_not CheckinOptout.exists?(question_recording: question, user: @user)
  end

  # ── ISC-24 — hub isolation on answering ─────────────────────────────────
  test "a member of hub A cannot answer a question of hub B" do
    other_hub = hubs(:catalunya)
    foreign_project = Project.create!(hub: other_hub, name: "Cercle CAT", kind: "circle", creator: @user)
    foreign_qn = foreign_project.install_tool!(kind: "questionnaire", name: "Check-ins", creator: @user).root_recording
    foreign_question = Recording.compose!(bucket: foreign_project, creator: @user, parent: foreign_qn,
                                          recordable: Question.new(frequency: "weekly"), title: "Question CAT")

    # current hub is wallonie; foreign_question lives in catalunya.
    assert_no_difference -> { Answer.count } do
      post question_answers_path(foreign_question), params: { answer: { body: "<div>fuite</div>" } }
    end
    assert_response :not_found
  end

  # ── ISC-24b — hub isolation on viewing the feed ─────────────────────────
  test "a member of hub A cannot view a question feed of hub B" do
    other_hub = hubs(:catalunya)
    foreign_project = Project.create!(hub: other_hub, name: "Cercle CAT", kind: "circle", creator: @user)
    foreign_qn = foreign_project.install_tool!(kind: "questionnaire", name: "Check-ins", creator: @user).root_recording
    foreign_question = Recording.compose!(bucket: foreign_project, creator: @user, parent: foreign_qn,
                                          recordable: Question.new(frequency: "weekly"), title: "Question CAT")
    get question_path(foreign_question)
    assert_response :not_found
  end

  # 1051 — « Ne plus me poser cette question » / « Me la reposer » (stop-asking UI).
  test "stop-asking : la page question expose le toggle d'opt-out et il bascule" do
    q = make_question

    # Par défaut : bouton « Ne plus me poser cette question ».
    get question_path(q)
    assert_response :success
    assert_select "[data-testid=checkin-stop-asking]", 1
    assert_select "[data-testid=checkin-resume]", 0

    # Opt-out → crée la ligne CheckinOptout.
    assert_difference -> { CheckinOptout.count }, 1 do
      post question_optout_path(q)
    end

    # Désormais : bouton « Me la reposer ».
    get question_path(q)
    assert_select "[data-testid=checkin-resume]", 1
    assert_select "[data-testid=checkin-stop-asking]", 0

    # Reprendre → retire l'opt-out.
    assert_difference -> { CheckinOptout.count }, -1 do
      delete question_optout_path(q)
    end
  end

  # ── 1051 §3.2 — composer riche : heure + participants ───────────────────
  test "create a question with an ask hour and a narrowed participant selection" do
    post questionnaire_questions_path(@questionnaire),
         params: { question: { title: "Standup ?", frequency: "daily", ask_hour: 14, participant_ids: [ "", @other.id.to_s ] } }
    question = Recording.where(recordable_type: "Question").order(:created_at).last
    assert_equal 14, question.recordable.ask_hour
    assert_equal [ @other.id ], QuestionParticipant.where(question_recording_id: question.id).pluck(:user_id)

    # La page de la question annonce qui est interrogé et quand (§3.2).
    get question_path(question)
    assert_select "[data-testid=checkin-schedule]", text: /14 h/
    assert_select "[data-testid=checkin-schedule]", text: /#{Regexp.escape(@other.display_name)}/
  end

  # Tous cochés = « tout le projet » : rien n'est matérialisé, la question
  # reste dynamique (un futur membre du projet sera interrogé).
  test "selecting every member materialises nothing and reads as the whole project" do
    post questionnaire_questions_path(@questionnaire),
         params: { question: { title: "Météo ?", frequency: "weekly", participant_ids: [ "", @user.id.to_s, @other.id.to_s ] } }
    question = Recording.where(recordable_type: "Question").order(:created_at).last
    assert_equal 0, QuestionParticipant.where(question_recording_id: question.id).count

    get question_path(question)
    assert_select "[data-testid=checkin-schedule]", text: /tout le projet/
  end

  # ── 1051 §3.6 — Edit : question, cadence, heure, participants ───────────
  test "update changes title, frequency, hour and participant selection" do
    q = make_question
    patch question_path(q), params: { question: { title: "Nouvelle formulation ?", frequency: "monthly",
                                                  ask_hour: 8, participant_ids: [ "", @user.id.to_s ] } }
    assert_redirected_to question_path(q)
    q.reload
    assert_equal "Nouvelle formulation ?", q.title
    assert_equal "monthly", q.recordable.frequency
    assert_equal 8, q.recordable.ask_hour
    assert_equal [ @user.id ], QuestionParticipant.where(question_recording_id: q.id).pluck(:user_id)
  end

  test "the edit card unfolds in place with the current values" do
    q = make_question
    get question_path(q, edition: 1)
    assert_select "[data-testid=checkin-edit-card]" do
      assert_select "input[name='question[title]'][value=?]", q.title
      assert_select "select[name='question[ask_hour]']"
    end
  end

  # ── 1051 §3.6 — pause admin (« Ne plus poser cette question ») ──────────
  test "pausing a question shows the badge everywhere and resuming clears it" do
    q = make_question
    patch question_path(q), params: { question: { paused: true } }
    assert q.recordable.reload.paused?

    get question_path(q)
    assert_select "[data-testid=checkin-paused-badge]"
    assert_select "[data-testid=checkin-unpause]"

    get questionnaire_path(@questionnaire)
    assert_select "[data-testid=checkin-paused-badge]"

    patch question_path(q), params: { question: { paused: false } }
    assert_not q.recordable.reload.paused?
    get question_path(q)
    assert_select "[data-testid=checkin-paused-badge]", 0
  end

  # L'isolation : un membre du hub B ne peut pas éditer une question du hub A.
  test "a member of another hub cannot update a question" do
    q = make_question
    foreign = User.create!(email_address: "intrus@example.com", password: "password", kind: "human")
    Membership.create!(user: foreign, hub: hubs(:catalunya), role: "member")
    sign_in_as foreign
    post switch_hub_path(hubs(:catalunya))
    patch question_path(q), params: { question: { title: "Piraté" } }
    assert_response :not_found
    assert_not_equal "Piraté", q.reload.title
  end

  # ── #1141 — la notification déjà reçue reste ouvrable ────────────────────────
  #
  # Le geste exact de Michael le 2026-09-06 : suivre `/notifications/241/open`
  # vers une question dont l'outil Check-ins n'est plus montré. Éteindre un outil
  # range le dock ; ça n'efface pas ce qui est déjà écrit, et surtout pas les
  # notifications déjà parties. La question reste donc ADRESSABLE — c'est le
  # principe déjà posé pour le masquage produit (`Tool::HIDDEN_KINDS`), sous
  # lequel ce test tourne d'ailleurs sans rien changer : `questionnaire` y est
  # masqué depuis le 2026-08-03 et l'écran répond quand même.
  test "ouvrir une notification de check-in dont l'outil est éteint mène à la question" do
    question = make_question(title: "Ça va ?")
    question.notify!(kind: "checkin", actor: @user, recipients: [ @user ])
    notification = Notification.where(kind: "checkin", recipient: @user).order(:id).last
    assert_not_nil notification
    @project.tools.find_by(kind: "questionnaire").update!(enabled: false)

    get open_notification_path(notification)
    assert_response :redirect
    follow_redirect!
    assert_response :success
    assert_match "Ça va ?", response.body
    assert notification.reload.read?, "consommer, c'est lire — même sur un outil rangé"
  end

  # Le hub, lui, dit que l'outil « n'existe pas ici » (#1025) : l'écran se ferme
  # proprement, en 404 et jamais en 500. Épinglé pour que la distinction entre
  # les deux bascules reste vraie depuis une notification, pas seulement depuis
  # un lien direct.
  test "ouvrir une notification de check-in d'un outil éteint PAR LE HUB rend un 404 propre" do
    question = make_question(title: "Ça va ?")
    question.notify!(kind: "checkin", actor: @user, recipients: [ @user ])
    notification = Notification.where(kind: "checkin", recipient: @user).order(:id).last
    @hub.update!(disabled_tools: %w[questionnaire])

    get open_notification_path(notification)
    assert_response :redirect
    follow_redirect!
    assert_response :not_found
  end
end
