require "test_helper"

# ISC-269 — album photo PAR SESSION du portail My Semisto. Édition réservée au
# FORMATEUR (accès accordé ET non inscrit) → sinon 404 opaque. La session doit
# appartenir à l'activité (sinon 404). Blanc = efface (AC-6) ; lien non-URL rejeté
# (AC-7). Reprend la matrice album AC-1→8 (plan §4).
class MySemistoPhotoAlbumTest < ActionDispatch::IntegrationTest
  include PortailSurHoteDedie

  setup do
    MySemisto::AuthThrottle.reset!
    @member   = members(:one_member)
    @stranger = members(:two_member)
    @user     = users(:one)
    @wallonie = hubs(:wallonie)
  end

  teardown { MySemisto::AuthThrottle.reset! }

  # ── Helpers (réutilisés de my_semisto_academy_test) ─────────────────────────
  def sign_in_portal(member = @member)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(member) }
  end

  def create_activity(hub: @wallonie, name: "Formation", academy_status: "confirmed")
    Project.create!(hub: hub, name: name, kind: "academy", creator: @user, academy_status: academy_status)
  end

  def enroll(activity, member:)
    list = (activity.tools.find_by(kind: "participant_list") ||
            activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user)).root_recording
    contact = Contact.find_or_create_by!(hub: activity.hub, member: member) do |c|
      c.kind = "person"; c.first_name = "Part"; c.last_name = "Icipant"; c.email = member.email
    end
    Recording.compose!(bucket: activity, creator: @user, parent: list,
                       recordable: Participant.new(contact: contact, status: "registered"), title: contact.display_name)
  end

  def add_session(activity, title: "Séance", starts_at: 3.days.from_now, **attrs)
    schedule = (activity.tools.find_by(kind: "schedule") ||
                activity.install_tool!(kind: "schedule", name: "Calendrier", creator: @user)).root_recording
    Recording.compose!(bucket: activity, creator: @user, parent: schedule,
                       recordable: ScheduleEntry.new(starts_at: starts_at, **attrs), title: title)
  end

  def make_trainer(activity, member: @member)
    contact = Contact.pour_utilisateur!(activity.hub, User.find_by!(member_id: member.id))
    activity.update!(facilitator_ids: (activity.facilitator_ids | [ contact.id ]))
  end

  def album_url(activity, session) = "/my/academy/#{activity.id}/sessions/#{session.recordable.id}/photo-album"

  # ── AC-1 — un formateur pose un album (200 + persistance) ────────────────────
  test "AC-1 a trainer sets a session photo album and it persists" do
    activity = create_activity
    make_trainer(activity)
    session = add_session(activity)
    sign_in_portal
    patch album_url(activity, session), params: { photo_album_url: "https://photos.app.goo.gl/abc123" }
    assert_redirected_to "/my/trainer/#{activity.id}"
    assert_equal "https://photos.app.goo.gl/abc123", session.recordable.reload.photo_album_url
  end

  # ── AC-2 — modification d'un album existant ──────────────────────────────────
  test "AC-2 a trainer updates an existing album" do
    activity = create_activity
    make_trainer(activity)
    session = add_session(activity, photo_album_url: "https://photos.app.goo.gl/old")
    sign_in_portal
    patch album_url(activity, session), params: { photo_album_url: "https://photos.app.goo.gl/new" }
    assert_equal "https://photos.app.goo.gl/new", session.recordable.reload.photo_album_url
  end

  # ── AC-3 — blanc efface le lien ──────────────────────────────────────────────
  test "AC-3 a blank value clears the album link" do
    activity = create_activity
    make_trainer(activity)
    session = add_session(activity, photo_album_url: "https://photos.app.goo.gl/old")
    sign_in_portal
    patch album_url(activity, session), params: { photo_album_url: "   " }
    assert_redirected_to "/my/trainer/#{activity.id}"
    assert_nil session.recordable.reload.photo_album_url
  end

  # ── AC-4 — lien non-URL rejeté (validation), valeur inchangée ────────────────
  test "AC-4 a non-URL value is rejected and the previous value is kept" do
    activity = create_activity
    make_trainer(activity)
    session = add_session(activity, photo_album_url: "https://photos.app.goo.gl/old")
    sign_in_portal
    patch album_url(activity, session), params: { photo_album_url: "pas une url" }
    follow_redirect!
    assert_match CGI.escapeHTML(I18n.t("my_semisto.academy.album_form.invalid")), response.body
    assert_equal "https://photos.app.goo.gl/old", session.recordable.reload.photo_album_url
  end

  # ── AC-5 — un participant ne peut pas éditer (404) ──────────────────────────
  test "AC-5 a participant cannot edit the album (404, unchanged)" do
    activity = create_activity
    enroll(activity, member: @member)
    session = add_session(activity)
    sign_in_portal
    patch album_url(activity, session), params: { photo_album_url: "https://photos.app.goo.gl/x" }
    assert_response :not_found
    assert_nil session.recordable.reload.photo_album_url
  end

  # ── AC-6 — un étranger ne voit rien (404) ───────────────────────────────────
  test "AC-6 a stranger gets 404 when editing an album" do
    activity = create_activity
    make_trainer(activity, member: @member)
    session = add_session(activity)
    sign_in_portal(@stranger)
    patch album_url(activity, session), params: { photo_album_url: "https://photos.app.goo.gl/x" }
    assert_response :not_found
    assert_nil session.recordable.reload.photo_album_url
  end

  # ── AC-7 — session d'une AUTRE activité → 404 ───────────────────────────────
  test "AC-7 editing a session from another activity returns 404" do
    activity_a = create_activity(name: "A")
    make_trainer(activity_a)
    activity_b = create_activity(name: "B")
    session_b = add_session(activity_b)
    sign_in_portal
    patch album_url(activity_a, session_b), params: { photo_album_url: "https://photos.app.goo.gl/x" }
    assert_response :not_found
    assert_nil session_b.recordable.reload.photo_album_url
  end

  # ── AC-8 — le lien d'album est affiché sur la fiche (lecture) ────────────────
  test "AC-8 the album link is shown on the activity fiche when present" do
    activity = create_activity
    enroll(activity, member: @member)
    add_session(activity, title: "Vedette", starts_at: 2.days.from_now, photo_album_url: "https://photos.app.goo.gl/album")
    sign_in_portal
    get "/my/academy/#{activity.id}"
    assert_response :success
    assert_select "[data-testid=session-album] a[href='https://photos.app.goo.gl/album']"
  end

  # ── Non authentifié → redirection login ─────────────────────────────────────
  test "an unauthenticated album edit redirects to login" do
    activity = create_activity
    make_trainer(activity)
    session = add_session(activity)
    patch album_url(activity, session), params: { photo_album_url: "https://photos.app.goo.gl/x" }
    assert_redirected_to "/my/login"
  end
end
