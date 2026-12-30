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
  test "answer a question" do
    question = make_question
    assert_difference -> { Answer.count }, 1 do
      post question_answers_path(question), params: { answer: { body: "<div>Planté des arbres</div>" } }
    end
    assert_redirected_to question_path(question)
  end

  # ── Check-ins (outil caché, sans écran React) : les adresses v1 mènent au projet ──
  test "la liste et la question v1 redirigent vers le projet en React" do
    question = make_question
    get questionnaire_path(@questionnaire)
    assert_redirected_to "/app/projects/#{@project.id}"
    get question_path(question)
    assert_redirected_to "/app/projects/#{@project.id}"
    get question_path(question, edition: 1)
    assert_redirected_to "/app/projects/#{@project.id}"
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
  test "stop-asking : le bouton d'opt-out bascule" do
    q = make_question

    # Opt-out → crée la ligne CheckinOptout.
    assert_difference -> { CheckinOptout.count }, 1 do
      post question_optout_path(q)
    end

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
  end

  # Tous cochés = « tout le projet » : rien n'est matérialisé, la question
  # reste dynamique (un futur membre du projet sera interrogé).
  test "selecting every member materialises nothing and reads as the whole project" do
    post questionnaire_questions_path(@questionnaire),
         params: { question: { title: "Météo ?", frequency: "weekly", participant_ids: [ "", @user.id.to_s, @other.id.to_s ] } }
    question = Recording.where(recordable_type: "Question").order(:created_at).last
    assert_equal 0, QuestionParticipant.where(question_recording_id: question.id).count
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

  # ── 1051 §3.6 — pause admin (« Ne plus poser cette question ») ──────────
  test "pausing a question, then resuming it" do
    q = make_question
    patch question_path(q), params: { question: { paused: true } }
    assert q.recordable.reload.paused?

    patch question_path(q), params: { question: { paused: false } }
    assert_not q.recordable.reload.paused?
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
    assert_redirected_to question_path(question)
    follow_redirect!
    assert_redirected_to "/app/projects/#{@project.id}"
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
