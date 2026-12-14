require "test_helper"

# ISC-270/272/273/274/275 — écritures MEMBRE de la fiche activité My Semisto :
#   • Avis de séance (inscrit, séance passée/en cours) — AC feedback 1→11.
#   • Covoiturage : « Mon trajet » (option invalide → 422), listes ANONYMISÉES
#     (aucun email / nom complet / téléphone dans le HTML), relais email (to = cible,
#     reply_to = expéditeur, message vide → 422), exclusion de « none » et de soi.
#   • Trombinoscope OPT-IN : section présente si partage ON, ABSENTE si OFF.
class MySemistoFeedbackCarpoolingTest < ActionDispatch::IntegrationTest
  include PortailSurHoteDedie

  include ActiveJob::TestHelper
  include ActionMailer::TestHelper

  setup do
    MySemisto::AuthThrottle.reset!
    @member   = members(:one_member) # one@example.com → users(:one)
    @stranger = members(:two_member)
    @user     = users(:one)
    @wallonie = hubs(:wallonie)
  end

  teardown { MySemisto::AuthThrottle.reset! }

  # ── Helpers ────────────────────────────────────────────────────────────────
  def sign_in_portal(member = @member)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(member) }
  end

  def create_activity(name: "Formation", academy_status: "confirmed", starts_on: nil, ends_on: nil, share: false)
    Project.create!(hub: @wallonie, name: name, kind: "academy", creator: @user,
                    academy_status: academy_status, starts_on: starts_on, ends_on: ends_on,
                    share_participant_directory: share)
  end

  def participant_list(activity)
    (activity.tools.find_by(kind: "participant_list") ||
     activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user)).root_recording
  end

  def enroll(activity, member: @member)
    contact = Contact.find_or_create_by!(hub: activity.hub, member: member) do |c|
      c.kind = "person"; c.first_name = "Membre"; c.last_name = "Courant"; c.email = member.email
    end
    Recording.compose!(bucket: activity, creator: @user, parent: participant_list(activity),
                       recordable: Participant.new(contact: contact, status: "registered"), title: contact.display_name)
      .recordable
  end

  # Un AUTRE participant (contact hub, jamais un Member) avec covoiturage renseigné.
  def enroll_rider(activity, first:, last:, email:, phone: nil, carpooling:, city:, postal: "5000", country: "BE")
    contact = Contact.create!(hub: activity.hub, kind: "person", first_name: first, last_name: last, email: email, phone: phone)
    Recording.compose!(bucket: activity, creator: @user, parent: participant_list(activity),
                       recordable: Participant.new(contact: contact, status: "registered", carpooling: carpooling,
                                                   departure_city: city, departure_postal_code: postal, departure_country: country),
                       title: contact.display_name).recordable
  end

  def make_trainer(activity, member: @member)
    contact = Contact.pour_utilisateur!(activity.hub, User.find_by!(member_id: member.id))
    activity.update!(facilitator_ids: (activity.facilitator_ids | [ contact.id ]))
  end

  def add_session(activity, title:, starts_at:, ends_at: nil, **attrs)
    schedule = (activity.tools.find_by(kind: "schedule") ||
                activity.install_tool!(kind: "schedule", name: "Calendrier", creator: @user)).root_recording
    Recording.compose!(bucket: activity, creator: @user, parent: schedule,
                       recordable: ScheduleEntry.new(starts_at: starts_at, ends_at: ends_at, **attrs), title: title)
      .recordable
  end

  def feedback_url(activity, session) = "/my/academy/#{activity.id}/sessions/#{session.id}/feedback"
  def submit_feedback(activity, session, **params)
    post feedback_url(activity, session), params: { rating: 4, would_recommend: "1", comment: "" }.merge(params)
  end

  # ══ FEEDBACK — AC 1→11 ══════════════════════════════════════════════════════

  # AC-1 : un inscrit note une séance passée → enregistré (auteur = son contact).
  test "AC-1 a registered member submits feedback on a past session" do
    activity = create_activity
    contact = enroll(activity).contact
    session = add_session(activity, title: "Séance", starts_at: 2.days.ago)
    sign_in_portal
    assert_difference("SessionFeedback.count", 1) do
      submit_feedback(activity, session, rating: 5, would_recommend: "1", comment: "Super")
    end
    assert_redirected_to "/my/academy/#{activity.id}"
    fb = SessionFeedback.order(:id).last
    assert_equal 5, fb.rating
    assert_equal true, fb.would_recommend
    assert_equal "Super", fb.comment
    assert_equal contact.id, fb.contact_id
    assert_equal activity.id, fb.recording.bucket_id
  end

  # AC-2 : commentaire optionnel → "" par défaut.
  test "AC-2 the comment is optional and defaults to empty" do
    activity = create_activity
    enroll(activity)
    session = add_session(activity, title: "Séance", starts_at: 1.day.ago)
    sign_in_portal
    submit_feedback(activity, session, rating: 3, would_recommend: "0", comment: "")
    assert_equal "", SessionFeedback.order(:id).last.comment
    assert_equal false, SessionFeedback.order(:id).last.would_recommend
  end

  # AC-3 : doublon → 409 + message « déjà laissé un avis ».
  test "AC-3 a duplicate feedback returns 409" do
    activity = create_activity
    enroll(activity)
    session = add_session(activity, title: "Séance", starts_at: 2.days.ago)
    sign_in_portal
    submit_feedback(activity, session)
    assert_no_difference("SessionFeedback.count") do
      submit_feedback(activity, session)
    end
    assert_response :conflict
    assert_match CGI.escapeHTML(I18n.t("my_semisto.academy.feedback.errors.duplicate")), response.body
  end

  # AC-4 : séance future → 422.
  test "AC-4 feedback on a future session returns 422" do
    activity = create_activity
    enroll(activity)
    session = add_session(activity, title: "Séance", starts_at: 5.days.from_now)
    sign_in_portal
    assert_no_difference("SessionFeedback.count") { submit_feedback(activity, session) }
    assert_response :unprocessable_entity
  end

  # AC-5 : un formateur NON inscrit → 404 (canGiveFeedback false).
  test "AC-5 a non-registered trainer cannot submit feedback (404)" do
    activity = create_activity
    make_trainer(activity)
    session = add_session(activity, title: "Séance", starts_at: 2.days.ago)
    sign_in_portal
    assert_no_difference("SessionFeedback.count") { submit_feedback(activity, session) }
    assert_response :not_found
  end

  # AC-6 : note hors 1–5 → 422.
  test "AC-6 a rating out of 1..5 returns 422" do
    activity = create_activity
    enroll(activity)
    session = add_session(activity, title: "Séance", starts_at: 2.days.ago)
    sign_in_portal
    assert_no_difference("SessionFeedback.count") { submit_feedback(activity, session, rating: 9) }
    assert_response :unprocessable_entity
    assert_no_difference("SessionFeedback.count") { submit_feedback(activity, session, rating: 0) }
    assert_response :unprocessable_entity
  end

  # AC-7 : recommandation requise → 422.
  test "AC-7 a missing recommendation returns 422" do
    activity = create_activity
    enroll(activity)
    session = add_session(activity, title: "Séance", starts_at: 2.days.ago)
    sign_in_portal
    assert_no_difference("SessionFeedback.count") do
      submit_feedback(activity, session, would_recommend: "")
    end
    assert_response :unprocessable_entity
  end

  # AC-8 : séance d'une AUTRE activité → 422, rien créé.
  test "AC-8 a session from another activity returns 422" do
    activity_a = create_activity(name: "A")
    enroll(activity_a)
    activity_b = create_activity(name: "B")
    session_b = add_session(activity_b, title: "Séance B", starts_at: 2.days.ago)
    sign_in_portal
    assert_no_difference("SessionFeedback.count") { submit_feedback(activity_a, session_b) }
    assert_response :unprocessable_entity
  end

  # AC-9 : myFeedback exposé sur la fiche (« Merci pour votre avis » + commentaire).
  test "AC-9 an existing feedback is shown on the fiche and not editable" do
    activity = create_activity
    enroll(activity)
    session = add_session(activity, title: "Séance", starts_at: 2.days.ago)
    sign_in_portal
    submit_feedback(activity, session, rating: 4, would_recommend: "1", comment: "Très clair")
    get "/my/academy/#{activity.id}"
    assert_response :success
    assert_select "[data-testid=feedback-done]"
    assert_match I18n.t("my_semisto.academy.feedback.thanks"), response.body
    assert_match I18n.t("my_semisto.academy.feedback.recommends"), response.body
    assert_match "Très clair", response.body
    assert_select "[data-testid=feedback-form]", count: 0 # non modifiable
  end

  # AC-10 : pas de formulaire pour une séance future (canGiveFeedback false).
  test "AC-10 no feedback form for a future session" do
    activity = create_activity
    enroll(activity)
    add_session(activity, title: "Future", starts_at: 5.days.from_now)
    sign_in_portal
    get "/my/academy/#{activity.id}"
    assert_response :success
    assert_select "[data-testid=feedback-form]", count: 0
  end

  # AC-11 : le formulaire est proposé à l'inscrit sur une séance passée…
  test "AC-11 the feedback form is offered to a registered member on a past session but not to a trainer" do
    activity = create_activity
    enroll(activity)
    add_session(activity, title: "Passée", starts_at: 2.days.ago)
    sign_in_portal
    get "/my/academy/#{activity.id}"
    assert_select "[data-testid=feedback-form]"

    # …mais PAS à un formateur non inscrit (canGiveFeedback false).
    trainer_activity = create_activity(name: "Vue formateur")
    make_trainer(trainer_activity)
    add_session(trainer_activity, title: "Passée", starts_at: 2.days.ago)
    get "/my/academy/#{trainer_activity.id}"
    follow_redirect!
    assert_response :success
    assert_select "[data-testid=feedback-form]", count: 0
  end

  # ══ COVOITURAGE — ISC-272/273/274 ═══════════════════════════════════════════

  # « Mon trajet » : mise à jour de l'option + du lieu de départ.
  test "a member updates their own carpooling trip" do
    activity = create_activity
    me = enroll(activity)
    sign_in_portal
    patch "/my/academy/#{activity.id}/carpooling",
          params: { carpooling: "offering", departure_city: "Namur", departure_postal_code: "5000", departure_country: "BE" }
    assert_response :redirect
    me.reload
    assert_equal "offering", me.carpooling
    assert_equal "Namur", me.departure_city
  end

  # Option invalide → 422, rien changé.
  test "an invalid carpooling option returns 422" do
    activity = create_activity
    me = enroll(activity)
    sign_in_portal
    patch "/my/academy/#{activity.id}/carpooling", params: { carpooling: "teleportation" }
    assert_response :unprocessable_entity
    assert_equal "none", me.reload.carpooling
  end

  # Listes ANONYMISÉES (ISC-273) : prénom + lieu, JAMAIS email / nom complet / tél.
  test "the carpooling lists are anonymized (no email, full name or phone in the HTML)" do
    activity = create_activity
    enroll(activity) # moi, sans covoiturage (none) → exclu des listes
    enroll_rider(activity, first: "Alice", last: "Vandenberghe", email: "alice.vdb@example.com",
                 phone: "+32498112233", carpooling: "offering", city: "Namur")
    enroll_rider(activity, first: "Bruno", last: "Lefevre", email: "bruno.lefevre@example.com",
                 phone: "+32477009988", carpooling: "seeking", city: "Dinant", postal: "5500")
    sign_in_portal
    get "/my/academy/#{activity.id}"
    assert_response :success
    body = response.body

    # Prénoms présents ; pastilles conducteur/chercheur présentes.
    assert_select "[data-testid=carpooling-drivers]"
    assert_select "[data-testid=carpooling-seekers]"
    assert_match "Alice", body
    assert_match "Bruno", body
    assert_match "Namur", body

    # Anti-fuite : aucun nom complet, email ou téléphone.
    assert_no_match "Vandenberghe", body
    assert_no_match "Lefevre", body
    assert_no_match "alice.vdb@example.com", body
    assert_no_match "bruno.lefevre@example.com", body
    assert_no_match "+32498112233", body
    assert_no_match "+32477009988", body
  end

  # « none » et soi-même sont exclus des listes.
  test "the carpooling lists exclude none and myself" do
    activity = create_activity
    me = enroll(activity)
    me.update!(carpooling: "offering", departure_city: "Ciney") # je propose, mais pas dans les listes
    enroll_rider(activity, first: "Chloé", last: "Martin", email: "chloe@example.com", carpooling: "none", city: "Huy")
    sign_in_portal
    get "/my/academy/#{activity.id}"
    body = response.body
    assert_match CGI.escapeHTML(I18n.t("my_semisto.academy.carpooling.empty")), body # personne d'autre ≠ none
    assert_select "[data-testid=carpooling-rider]", count: 0 # aucune ligne dans les listes
    assert_no_match "Chloé", body # « none » exclu
  end

  # Relais email (ISC-274) : to = cible, reply_to = expéditeur, adresses hors HTML.
  test "contacting a rider relays an email with to target and reply_to sender" do
    activity = create_activity
    enroll(activity)
    rider = enroll_rider(activity, first: "Alice", last: "Vdb", email: "alice.vdb@example.com",
                         carpooling: "offering", city: "Namur")
    sign_in_portal
    perform_enqueued_jobs do
      assert_emails 1 do
        post "/my/academy/#{activity.id}/carpooling/contact",
             params: { participant_id: rider.id, message: "Je passe par Namur, on s'organise ?" }
      end
    end
    assert_response :redirect
    mail = ActionMailer::Base.deliveries.last
    assert_equal [ "alice.vdb@example.com" ], mail.to
    assert_equal [ @member.email ], mail.reply_to
    assert_match "Je passe par Namur", mail.body.encoded
  end

  # Message vide → 422, aucun email.
  test "an empty carpooling message returns 422 and sends nothing" do
    activity = create_activity
    enroll(activity)
    rider = enroll_rider(activity, first: "Alice", last: "Vdb", email: "alice.vdb@example.com",
                         carpooling: "offering", city: "Namur")
    sign_in_portal
    assert_no_enqueued_emails do
      post "/my/academy/#{activity.id}/carpooling/contact", params: { participant_id: rider.id, message: "  " }
    end
    assert_response :unprocessable_entity
  end

  # Un non-inscrit (formateur) n'a pas accès au covoiturage → 404.
  test "a non-registered trainer cannot update carpooling (404)" do
    activity = create_activity
    make_trainer(activity)
    sign_in_portal
    patch "/my/academy/#{activity.id}/carpooling", params: { carpooling: "offering" }
    assert_response :not_found
  end

  # ══ TROMBINOSCOPE OPT-IN — ISC-275 ══════════════════════════════════════════

  test "the participants directory is shown when sharing is ON, with dashes for empty fields" do
    activity = create_activity(share: true)
    enroll(activity)
    enroll_rider(activity, first: "Alice", last: "Martin", email: "alice.martin@example.com",
                 phone: "+3281000000", carpooling: "none", city: "Namur")
    enroll_rider(activity, first: "Sans", last: "Contact", email: nil, phone: nil, carpooling: "none", city: "")
    sign_in_portal
    get "/my/academy/#{activity.id}"
    assert_response :success
    assert_select "[data-testid=participants-directory]"
    body = response.body
    assert_match "Alice Martin", body            # nom complet ASSUMÉ (opt-in admin)
    assert_match "alice.martin@example.com", body # email visible
    assert_match "+3281000000", body              # téléphone visible
    assert_match I18n.t("my_semisto.academy.participants.none"), body # « — » pour les vides
  end

  test "the participants directory is ABSENT from the HTML when sharing is OFF" do
    activity = create_activity(share: false)
    enroll(activity)
    enroll_rider(activity, first: "Alice", last: "Martin", email: "alice.martin@example.com",
                 phone: "+3281000000", carpooling: "none", city: "Namur")
    sign_in_portal
    get "/my/academy/#{activity.id}"
    assert_response :success
    assert_select "[data-testid=participants-directory]", count: 0
    assert_no_match "alice.martin@example.com", response.body
    assert_no_match "+3281000000", response.body
  end
end
