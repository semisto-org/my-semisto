require "test_helper"

class CheckinAskJobTest < ActiveSupport::TestCase
  setup do
    # #1141 — Check-ins est masqué à l'échelle du produit (`Tool::HIDDEN_KINDS`)
    # et un outil masqué ne pose plus rien. Les scénarios de CADENCE se placent
    # donc dans le monde où l'outil est montré ; ceux du masquage, plus bas,
    # rendent la constante et prouvent le silence.
    montrer_types!("questionnaire")
    @hub = hubs(:wallonie)
    @creator = users(:one)
    @other = users(:two)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @creator)
    @project.project_memberships.create!(user: @creator)
    @project.project_memberships.create!(user: @other)
    @outil = @project.install_tool!(kind: "questionnaire", name: "Check-ins", creator: @creator)
    @questionnaire = @outil.root_recording
    # 1051 — le job juge chaque question à SON heure : les tests se placent au
    # tick de 9 h (l'heure par défaut) pour que la cadence seule décide.
    travel_to Time.zone.local(2026, 8, 6, 9, 0)
  end

  teardown do
    travel_back
    restaurer_types_masques!
  end

  def make_question(frequency: "weekly", last_asked_at: nil)
    Recording.compose!(bucket: @project, creator: @creator, parent: @questionnaire,
                       recordable: Question.new(frequency: frequency, last_asked_at: last_asked_at),
                       title: "Sur quoi tu bosses ?")
  end

  # ── ISC-3/4 — a due question is asked, members notified, last_asked_at advances ──
  test "a never-asked question is due and the job notifies all human members" do
    question = make_question
    assert question.recordable.due?

    assert_difference -> { Notification.where(kind: "checkin").count }, 2 do
      CheckinAskJob.perform_now
    end

    assert_not_nil question.recordable.reload.last_asked_at
    assert_not question.recordable.due?, "no longer due right after being asked"
  end

  # ── ISC-3 — a question that is NOT due is skipped, last_asked_at untouched ──
  test "a question that is not yet due is skipped" do
    asked_at = 1.hour.ago
    question = make_question(frequency: "weekly", last_asked_at: asked_at)
    assert_not question.recordable.due?

    assert_no_difference -> { Notification.where(kind: "checkin").count } do
      CheckinAskJob.perform_now
    end
    # last_asked_at is not bumped for a non-due question.
    assert_in_delta asked_at.to_f, question.recordable.reload.last_asked_at.to_f, 1.0
  end

  # ── ISC-7 — a person who opted out of THIS question is not notified ──
  test "a person who opted out of the question is not notified" do
    question = make_question
    CheckinOptout.create!(question_recording: question, user: @other)

    CheckinAskJob.perform_now

    assert_equal 0, Notification.where(kind: "checkin", recipient: @other).count
    assert_equal 1, Notification.where(kind: "checkin", recipient: @creator).count
  end

  # ── ISC-5 — le job passe par la spine, donc il hérite du moteur calme ──────────
  # #794 — et depuis, « Chut… » DIFFÈRE au lieu de supprimer : la demande de
  # check-in est bien créée, non lue, et attend la levée du silence. Un check-in
  # discrètement effacé, c'est une question qu'on n'a jamais su qu'on nous posait.
  test "a globally silenced user still gets the check-in, deferred (spine notify!)" do
    @other.silence_notifications!
    make_question

    CheckinAskJob.perform_now

    demande = Notification.where(kind: "checkin", recipient: @other)
    assert_equal 1, demande.count
    assert demande.first.unread?, "elle attend la levée du silence, non lue"
    assert_equal 1, Notification.where(kind: "checkin", recipient: @creator).count
  end

  # ── ISC-6 — Nova (AI) is never asked an automatic check-in ──
  test "the AI teammate Nova is never notified" do
    nova = User.nova
    @project.project_memberships.find_or_create_by!(user: nova)
    make_question

    CheckinAskJob.perform_now

    assert_equal 0, Notification.where(kind: "checkin", recipient: nova).count
  end

  # ── 1051 §3.3 — chaque question part à SON heure ──
  test "a question with another ask hour waits for its own tick" do
    question = make_question
    question.recordable.update!(ask_hour: 14)

    assert_no_difference -> { Notification.where(kind: "checkin").count } do
      CheckinAskJob.perform_now
    end

    travel_to Time.zone.local(2026, 8, 6, 14, 0)
    assert_difference -> { Notification.where(kind: "checkin").count }, 2 do
      CheckinAskJob.perform_now
    end
  end

  # ── 1051 §3.6 — une question en pause n'est jamais posée ──
  test "a paused question is never asked" do
    question = make_question
    question.recordable.update!(paused: true)

    assert_no_difference -> { Notification.where(kind: "checkin").count } do
      CheckinAskJob.perform_now
    end
    assert_nil question.recordable.reload.last_asked_at
  end

  # ── 1051 §3.2 — la sélection explicite borne les interrogés ──
  test "an explicit participant selection narrows who is asked" do
    question = make_question
    QuestionParticipant.create!(question_recording: question, user: @other)

    CheckinAskJob.perform_now

    assert_equal 0, Notification.where(kind: "checkin", recipient: @creator).count
    assert_equal 1, Notification.where(kind: "checkin", recipient: @other).count
  end

  # ── ISC-25 — hub isolation: a question in hub A never notifies hub B members ──
  test "the job does not notify members of another hub" do
    other_hub = hubs(:catalunya)
    foreign_creator = users(:one) # same user, different hub membership
    foreign_member = User.create!(email_address: "cat@example.com", password: "password", kind: "human")
    Membership.create!(user: foreign_member, hub: other_hub, role: "member")
    foreign_project = Project.create!(hub: other_hub, name: "Cercle CAT", kind: "circle", creator: foreign_creator)
    foreign_project.project_memberships.create!(user: foreign_member)
    foreign_qn = foreign_project.install_tool!(kind: "questionnaire", name: "Check-ins", creator: foreign_creator).root_recording
    Recording.compose!(bucket: foreign_project, creator: foreign_creator, parent: foreign_qn,
                       recordable: Question.new(frequency: "weekly"), title: "Question CAT")

    # The wallonie question:
    make_question

    CheckinAskJob.perform_now

    # @other (wallonie member) must not be notified by the catalunya question and vice-versa.
    @other_notifs = Notification.where(kind: "checkin", recipient: @other)
    assert_equal 1, @other_notifs.count, "wallonie member asked exactly once (its own hub question)"
    assert_equal 0, Notification.where(kind: "checkin", recipient: foreign_member).joins(:recording)
                                .where(recordings: { bucket_id: @project.id }).count,
                 "catalunya member never asked the wallonie question"
  end

  # ── #1141 — UN OUTIL QU'ON NE VOIT PLUS NE POSE PLUS SES QUESTIONS ───────────
  #
  # Le défaut relevé en prod le 2026-09-06 : Check-ins masqué depuis un mois, et
  # la question quotidienne « Ça va ? » qui continuait d'arriver tous les matins.
  # Le job ne consultait que la cadence ; la règle d'affichage vit pourtant en un
  # seul endroit (`Tool#shown?`), « pour qu'aucun écran n'ait à s'en souvenir ».
  # Il fallait qu'il s'en souvienne aussi.

  test "un outil Check-ins éteint dans le projet ne pose plus sa question" do
    question = make_question
    @outil.update!(enabled: false)

    assert_no_difference -> { Notification.where(kind: "checkin").count } do
      CheckinAskJob.perform_now
    end
    assert_nil question.recordable.reload.last_asked_at,
      "un tour non posé ne consomme pas l'échéance — sinon rallumer sauterait un tour"
  end

  test "un type Check-ins éteint par le hub ne pose plus ses questions" do
    question = make_question
    # Écrit directement : `disable_tool!` refuse les types non basculables, et
    # `questionnaire` en est un. Ce qui est testé ici est la LECTURE du réglage.
    @hub.update!(disabled_tools: %w[questionnaire])

    assert_no_difference -> { Notification.where(kind: "checkin").count } do
      CheckinAskJob.perform_now
    end
    assert_nil question.recordable.reload.last_asked_at
  end

  # Le masquage PRODUIT (`Tool::HIDDEN_KINDS`) — l'état réel de la prod depuis le
  # 2026-08-03, et la cause exacte du ticket. La constante est rendue le temps de
  # ce test : c'est le monde de Michael, celui où plus aucune question ne part.
  test "le masquage produit de Check-ins suffit à taire toutes les questions" do
    question = make_question
    restaurer_types_masques!
    assert_includes Tool::HIDDEN_KINDS, "questionnaire", "garde-fou : le test ne prouve rien sans ça"

    assert_no_difference -> { Notification.where(kind: "checkin").count } do
      CheckinAskJob.perform_now
    end
    assert_nil question.recordable.reload.last_asked_at
  end

  test "un projet archivé ou à la corbeille ne pose plus ses questions" do
    question = make_question
    @project.update!(status: "archived")

    assert_no_difference -> { Notification.where(kind: "checkin").count } do
      CheckinAskJob.perform_now
    end

    @project.update!(status: "trashed")
    assert_no_difference -> { Notification.where(kind: "checkin").count } do
      CheckinAskJob.perform_now
    end
    assert_nil question.recordable.reload.last_asked_at
  end

  # Déjà porté par `status: "active"` dans la requête du job — épinglé ici parce
  # que c'est le geste de soulagement qui a été fait en prod le 2026-09-06.
  test "une question à la corbeille n'est plus posée" do
    question = make_question
    question.trash!

    assert_no_difference -> { Notification.where(kind: "checkin").count } do
      CheckinAskJob.perform_now
    end
  end

  # Rallumer ne RATTRAPE pas. Dix jours d'outil éteint, c'est dix tours perdus,
  # pas dix notifications d'un coup au réveil : la cadence se compare en dates
  # depuis 1051, et un tour non posé n'a rien consommé.
  test "rallumer l'outil après dix jours ne pose qu'une seule question" do
    question = make_question(frequency: "daily")
    @outil.update!(enabled: false)

    10.times do |jour|
      travel_to Time.zone.local(2026, 8, 6 + jour, 9, 0)
      CheckinAskJob.perform_now
    end
    assert_equal 0, Notification.where(kind: "checkin").count, "outil éteint : rien pendant dix jours"

    @outil.update!(enabled: true)
    travel_to Time.zone.local(2026, 8, 16, 9, 0)
    assert_difference -> { Notification.where(kind: "checkin").count }, 2 do
      CheckinAskJob.perform_now
    end

    # Le même tick rejoué, puis le suivant dans la même journée : toujours rien.
    assert_no_difference -> { Notification.where(kind: "checkin").count } do
      CheckinAskJob.perform_now
    end
    assert_equal Date.new(2026, 8, 16), question.recordable.reload.last_asked_at.to_date
  end
end
