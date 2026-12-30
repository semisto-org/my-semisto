require "test_helper"

class QuestionTest < ActiveSupport::TestCase
  setup do
    # #1141 — Check-ins est masqué à l'échelle du produit et un outil masqué ne
    # pose plus rien : les tests de CADENCE se placent dans le monde où l'outil
    # est montré. Ceux d'`askable?`, plus bas, éteignent eux-mêmes ce qu'il faut.
    montrer_types!("questionnaire")
    @hub = hubs(:wallonie)
    @creator = users(:one)
    @other = users(:two)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @creator)
    @project.project_memberships.create!(user: @creator)
    @project.project_memberships.create!(user: @other)
    @outil = @project.install_tool!(kind: "questionnaire", name: "Check-ins", creator: @creator)
    @questionnaire = @outil.root_recording
  end

  teardown { restaurer_types_masques! }

  def build_question(frequency:, last_asked_at: nil, ask_hour: 9, paused: false)
    rec = Recording.compose!(bucket: @project, creator: @creator, parent: @questionnaire,
                             recordable: Question.new(frequency: frequency, last_asked_at: last_asked_at,
                                                      ask_hour: ask_hour, paused: paused),
                             title: "Sur quoi tu bosses ?")
    rec.recordable
  end

  # L'horloge des tests de cadence : « aujourd'hui à H heures », dans le
  # fuseau de l'app — `due?` compare l'heure locale, jamais UTC (la prod
  # tourne en TZ système UTC, le fuseau vit dans Time.zone).
  def at_hour(hour, date: Date.current)
    Time.zone.local(date.year, date.month, date.day, hour)
  end

  # ── due? — jamais posée (ISC-12) ────────────────────────────────────────
  test "a never-asked question is due at its ask hour" do
    assert build_question(frequency: "weekly").due?(at_hour(9))
  end

  # 1051 §3.3 — l'HEURE fait partie du rendez-vous : à une autre heure que la
  # sienne, une question n'est jamais due, même jamais posée.
  test "a never-asked question is not due at another hour" do
    assert_not build_question(frequency: "weekly").due?(at_hour(14))
    assert build_question(frequency: "weekly", ask_hour: 14).due?(at_hour(14))
  end

  # 1051 §3.6 — « Stop asking this question » : une question en pause n'est
  # jamais due, même à son heure et en retard.
  test "a paused question is never due" do
    assert_not build_question(frequency: "daily", last_asked_at: 3.days.ago, paused: true).due?(at_hour(9))
  end

  # ── due? daily (ISC-13) ─────────────────────────────────────────────────
  test "daily question is not due again the same day" do
    question = build_question(frequency: "daily", last_asked_at: at_hour(9) - 2.minutes)
    assert_not question.due?(at_hour(9))
  end

  # L'anti-dérive : le tick d'aujourd'hui peut sonner quelques secondes AVANT
  # l'heure exacte d'hier (9:00:10 après un 9:00:30). Une cadence comparée en
  # durées (`<= now - 1.day`) sauterait un jour sur deux ; comparée en DATES,
  # « posée hier » suffit.
  test "daily question asked yesterday is due at today's tick even seconds early" do
    yesterday = at_hour(9, date: Date.current - 1) + 30.seconds
    question = build_question(frequency: "daily", last_asked_at: yesterday)
    assert question.due?(at_hour(9) + 10.seconds)
  end

  # ── due? weekly (ISC-14) ────────────────────────────────────────────────
  test "weekly question is not due 6 days after last ask" do
    question = build_question(frequency: "weekly", last_asked_at: at_hour(9, date: Date.current - 6))
    assert_not question.due?(at_hour(9))
  end

  test "weekly question is due 7 days after last ask" do
    question = build_question(frequency: "weekly", last_asked_at: at_hour(9, date: Date.current - 7))
    assert question.due?(at_hour(9))
  end

  # ── due? monthly (ISC-15) ───────────────────────────────────────────────
  test "monthly question is not due 20 days after last ask" do
    question = build_question(frequency: "monthly", last_asked_at: at_hour(9, date: Date.current - 20))
    assert_not question.due?(at_hour(9))
  end

  test "monthly question is due one month after last ask" do
    question = build_question(frequency: "monthly", last_asked_at: at_hour(9, date: Date.current << 1))
    assert question.due?(at_hour(9))
  end

  # ── ask_hour — bornes ───────────────────────────────────────────────────
  test "ask_hour outside 0..23 is invalid" do
    question = Question.new(frequency: "weekly", ask_hour: 24)
    assert_not question.valid?
    assert question.errors[:ask_hour].any?
  end

  # ── asked_members — opt-out + humains only (ISC-9, ISC-6) ────────────────
  test "asked_members returns all human project members by default" do
    question = build_question(frequency: "weekly")
    members = question.asked_members
    assert_includes members, @creator
    assert_includes members, @other
  end

  test "asked_members excludes a person who opted out of this question" do
    question = build_question(frequency: "weekly")
    CheckinOptout.create!(question_recording: question.recording, user: @other)
    members = question.asked_members
    assert_includes members, @creator
    assert_not_includes members, @other
  end

  test "asked_members excludes AI members like Nova" do
    nova = User.nova
    @project.project_memberships.find_or_create_by!(user: nova)
    question = build_question(frequency: "weekly")
    assert_not_includes question.asked_members, nova
  end

  # ── asked_members — sélection explicite (1051 §3.2) ─────────────────────
  test "asked_members honours an explicit participant selection" do
    question = build_question(frequency: "weekly")
    QuestionParticipant.create!(question_recording: question.recording, user: @other)
    members = question.asked_members
    assert_not_includes members, @creator
    assert_includes members, @other
  end

  # Un sélectionné qui a demandé l'opt-out reste retiré : les deux mécanismes
  # se composent, la sélection ne force jamais la main d'une personne.
  test "an opted-out person stays excluded even when selected" do
    question = build_question(frequency: "weekly")
    QuestionParticipant.create!(question_recording: question.recording, user: @other)
    CheckinOptout.create!(question_recording: question.recording, user: @other)
    assert_empty question.asked_members
  end

  # La sélection ne peut jamais faire sortir du projet : un participant
  # sélectionné puis retiré du projet n'est plus interrogé.
  test "a selected person who left the project is not asked" do
    question = build_question(frequency: "weekly")
    QuestionParticipant.create!(question_recording: question.recording, user: @other)
    @project.project_memberships.find_by(user: @other).destroy!
    assert_empty question.asked_members
  end

  # ── #1141 — askable? : « peut-on encore te poser ? » ────────────────────────
  #
  # Les quatre combinaisons montré/masqué × actif/en pause, puis les états du
  # projet. La règle d'affichage n'est pas recopiée ici : ces tests prouvent
  # qu'`askable?` APPELLE bien `Tool#shown?`, y compris quand le masquage vient
  # du hub ou du produit.

  test "askable? est vrai quand l'outil est montré et la question active" do
    assert build_question(frequency: "weekly").askable?
  end

  test "askable? est faux quand la question est en pause, outil montré" do
    assert_not build_question(frequency: "weekly", paused: true).askable?
  end

  test "askable? est faux quand l'outil est éteint dans le projet" do
    question = build_question(frequency: "weekly")
    @outil.update!(enabled: false)
    assert_not question.askable?
  end

  test "askable? est faux quand l'outil est éteint dans le projet ET la question en pause" do
    question = build_question(frequency: "weekly", paused: true)
    @outil.update!(enabled: false)
    assert_not question.askable?
  end

  test "askable? est faux quand le hub a éteint le type Check-ins" do
    question = build_question(frequency: "weekly")
    @hub.update!(disabled_tools: %w[questionnaire])
    assert_not question.askable?
  end

  # Le masquage PRODUIT, c'est-à-dire l'état réel de la prod depuis le 2026-08-03.
  test "askable? est faux quand le produit masque Check-ins" do
    question = build_question(frequency: "weekly")
    restaurer_types_masques!
    assert_includes Tool::HIDDEN_KINDS, "questionnaire", "garde-fou : le test ne prouve rien sans ça"
    assert_not question.askable?
  end

  # Le hub du PROJET décide, pas celui qu'un lecteur regarde : sans ça, une
  # question de Wallonie se tairait parce qu'un autre hub a éteint l'outil.
  test "askable? lit le réglage du hub du projet, jamais celui d'un autre hub" do
    question = build_question(frequency: "weekly")
    hubs(:catalunya).update!(disabled_tools: %w[questionnaire])
    Current.hub = hubs(:catalunya)
    assert question.askable?, "aucune fuite inter-hubs : le réglage catalan ne tait pas la question wallonne"
  ensure
    Current.hub = nil
  end

  test "askable? est faux quand le projet est archivé ou à la corbeille" do
    question = build_question(frequency: "weekly")
    @project.update!(status: "archived")
    assert_not question.askable?

    @project.update!(status: "trashed")
    assert_not question.reload.askable?
  end

  # `due?` s'ouvre sur `askable?` : une question masquée n'est jamais due, même
  # à son heure et en retard de trois jours.
  test "due? est faux dès que la question n'est pas askable" do
    question = build_question(frequency: "daily", last_asked_at: at_hour(9, date: Date.current - 3))
    assert question.due?(at_hour(9))
    @outil.update!(enabled: false)
    assert_not question.due?(at_hour(9))
  end
end
