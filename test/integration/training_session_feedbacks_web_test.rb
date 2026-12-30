require "test_helper"

# LA SOUS-PAGE « RETOURS DE SÉANCE » DE L'OUTIL FORMATION (epic #1013, phase 2 ;
# ISC-842). Les retours ont quitté la lentille Academio : ils décrivent une séance
# de CETTE formation, ils vivent dans l'outil.
#
# `SessionFeedback` reste un recordable project-scopé (composé via la spine) —
# seul l'écran change de shell. Couverture serveur (rapide/fiable) : rendu de la
# liste + formulaire, persistance de la création (rating/comment/would_recommend +
# parent = la séance), groupage par séance, garde par l'APPARTENANCE AU PROJET
# (jamais un grant) et isolation hub/activité stricte. Le rendu visuel + screenshots
# vivent dans le system test.
class TrainingSessionFeedbacksWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    # AUCUN `InterfaceGrant` : ISC-838/842 — la sous-page s'ouvre par la seule
    # appartenance au projet.

    @activity = Project.create!(hub: @hub, name: "Formation taille douce", kind: "academy", creator: @user)
    @activity.project_memberships.create!(user: @user)
    @schedule = @activity.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    @training = @activity.participant_list_root(creator: @user) # l'outil « Formation »

    @session1 = compose_session("Session 1 — Taille", 3.days.from_now.change(hour: 10))
    @session2 = compose_session("Session 2 — Greffe", 10.days.from_now.change(hour: 14))
  end

  # Les retours groupés par séance et le formulaire de saisie sont l'écran React
  # `/app/academy/sessions/:id/feedback` (api_academy_session_feedbacks_test).
  test "l'adresse v1 des retours mène à l'écran React" do
    get participant_list_session_feedbacks_path(@training)
    assert_redirected_to "/app/academy/sessions/#{@training.id}/feedback"
  end

  test "creating a feedback composes a project-scoped SessionFeedback parented to the session" do
    assert_difference -> { SessionFeedback.count }, 1 do
      post participant_list_session_feedbacks_path(@training), params: {
        schedule_entry_recording_id: @session1.id,
        session_feedback: { rating: 4, comment: "Très clair.", would_recommend: "1" }
      }
    end
    assert_redirected_to participant_list_session_feedbacks_path(@training)

    fb = SessionFeedback.last
    assert_equal 4, fb.rating
    assert_equal "Très clair.", fb.comment
    assert_equal true, fb.would_recommend
    assert_equal @session1.recordable, fb.schedule_entry
    assert_equal @activity.id, fb.recording.bucket_id        # project-scopé via le bucket
    assert_equal @session1, fb.recording.parent              # parent = le Recording de la séance
  end

  test "an unchecked would_recommend records nil (non renseigné)" do
    post participant_list_session_feedbacks_path(@training), params: {
      schedule_entry_recording_id: @session2.id,
      session_feedback: { rating: 3, comment: "", would_recommend: "" }
    }
    assert_nil SessionFeedback.last.would_recommend
  end

  test "an invalid rating is rejected without creating a feedback" do
    assert_no_difference -> { SessionFeedback.count } do
      post participant_list_session_feedbacks_path(@training), params: {
        schedule_entry_recording_id: @session1.id,
        session_feedback: { rating: 9, comment: "Hors barème." }
      }
    end
    assert_redirected_to participant_list_session_feedbacks_path(@training)
  end

  # ISC-838 — appartenance au projet, pas grant.
  test "a project member without the academio grant may open and write the feedbacks" do
    membre = users(:two)
    @activity.project_memberships.create!(user: membre)
    sign_in_as membre
    post switch_hub_path(@hub)

    get participant_list_session_feedbacks_path(@training)
    assert_redirected_to "/app/academy/sessions/#{@training.id}/feedback"

    assert_difference -> { SessionFeedback.count }, 1 do
      post participant_list_session_feedbacks_path(@training), params: {
        schedule_entry_recording_id: @session2.id,
        session_feedback: { rating: 5, comment: "Sans grant." }
      }
    end
    assert_nil InterfaceGrant.find_by(user: membre, interface: "academio", hub: @hub),
               "le retour a été enregistré sans aucun grant `academio`"
  end

  # « Fermer Academy » (décision Michael du 2026-10-05) : une session Academy
  # n'est plus lisible par le reste du hub — exception à #1170. Le non-invité
  # tombe en 404, en lecture comme en écriture.
  test "a non-member of the invite_only activity cannot read it" do
    sign_in_as users(:two)
    post switch_hub_path(@hub)
    get participant_list_session_feedbacks_path(@training)
    assert_response :not_found
  end

  test "hub isolation: an activity from another hub is not reachable" do
    other_hub = hubs(:catalunya)
    foreign = Project.create!(hub: other_hub, name: "Formation Catalane", kind: "academy", creator: @user)
    get participant_list_session_feedbacks_path(foreign.participant_list_root(creator: @user))
    assert_response :not_found
  end

  test "anti-fuite: creating with a session id from another activity is rejected" do
    other = Project.create!(hub: @hub, name: "Autre activité", kind: "academy", creator: @user)
    other.project_memberships.create!(user: @user)
    other_schedule = other.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    foreign_session = Recording.compose!(bucket: other, creator: @user, parent: other_schedule,
                                         recordable: ScheduleEntry.new(starts_at: 1.day.from_now),
                                         title: "Session étrangère")
    assert_no_difference -> { SessionFeedback.count } do
      post participant_list_session_feedbacks_path(@training), params: {
        schedule_entry_recording_id: foreign_session.id,
        session_feedback: { rating: 5, comment: "Fuite ?" }
      }
    end
    assert_response :not_found
  end

  # Un outil `participant_list` posé sur un CERCLE n'a pas de séances à noter.
  test "a participant_list on a non-academy project has no feedbacks sub-page" do
    cercle = Project.create!(hub: @hub, name: "Cercle jardinage", kind: "circle", creator: @user)
    cercle.project_memberships.create!(user: @user)
    liste = cercle.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    get participant_list_session_feedbacks_path(liste)
    assert_response :not_found
  end

  private

  def compose_session(title, starts_at)
    Recording.compose!(bucket: @activity, creator: @user, parent: @schedule,
                       recordable: ScheduleEntry.new(starts_at: starts_at, ends_at: starts_at + 2.hours),
                       title: title)
  end
end
