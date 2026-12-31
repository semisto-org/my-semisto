require "test_helper"

# Academio (2026-10-19) — le formulaire d'avis de l'email « Comment c'était ? »,
# sans connexion : le lien de l'email ouvre le formulaire pour CET inscrit et
# CETTE séance, l'avis rejoint les retours de séance, un seul avis par séance.
class PublicClassSessionReviewTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @user = @hub.users.first
    @activity = Project.create!(hub: @hub, name: "Atelier greffe", kind: "academy",
      registration_mode: "open", academy_status: "planned", creator: @user)
    @activity.project_memberships.create!(user: @user)
    @list = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    @contact = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Martin", email: "lea@example.com")
    @participant = Recording.compose!(bucket: @activity, creator: @user, parent: @list,
      recordable: Participant.new(contact: @contact, status: "registered", source: "form")).recordable
    @session = Recording.compose!(bucket: @activity, creator: @user, parent: @activity.schedule_root!(creator: @user),
      recordable: ScheduleEntry.new(starts_at: 1.day.ago, ends_at: 1.day.ago + 6.hours), title: "Greffe").recordable
  end

  def feedback_path_from_mail
    mail = AcademyMailer.feedback_request(@participant, @session)
    assert_includes mail.html_part.body.to_s, "feedback-cta"
    url = mail.text_part.body.to_s[%r{http://\S+/feedback/\S+}]
    assert url, "le lien d'avis est dans l'email"
    URI(url).path
  end

  test "l'inscrit donne son avis depuis l'email, sans connexion, une seule fois" do
    path = feedback_path_from_mail
    get path
    assert_response :success
    assert_select "[data-testid=session-feedback-page] h1", text: "Atelier greffe"

    assert_difference -> { SessionFeedback.count }, 1 do
      post path, params: { rating: "5", would_recommend: "1", comment: "Une journée lumineuse." }
    end
    assert_redirected_to path
    feedback = SessionFeedback.last
    assert_equal [ 5, true, @contact.id, @session.id ], [ feedback.rating, feedback.would_recommend, feedback.contact_id, feedback.schedule_entry_id ]
    assert_equal @activity.id, feedback.recording.bucket_id

    follow_redirect!
    assert_select "[data-testid=session-feedback-thanks]"

    assert_no_difference -> { SessionFeedback.count } do
      post path, params: { rating: "1", would_recommend: "0" }
    end
  end

  test "sans note, le formulaire revient avec l'erreur ; un jeton faux ne mène nulle part" do
    path = feedback_path_from_mail
    assert_no_difference -> { SessionFeedback.count } do
      post path, params: { would_recommend: "1" }
    end
    assert_response :unprocessable_entity
    assert_select "[data-testid=flash]"

    get "/feedback/faux-jeton"
    assert_response :not_found
  end
end
