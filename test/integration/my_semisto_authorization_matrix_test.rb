require "test_helper"

# ISC-282 / 215 / 209 — GATE d'autorisation du portail My Semisto.
#
# Preuve SYSTÉMATIQUE (table-driven, jamais 60 tests copiés-collés) que la doctrine
# du plan §2 tient cellule par cellule :
#
#   • Le jeton porte l'IDENTITÉ SEULE (member_id) — AUCUN droit. Les droits (inscrit /
#     accès accordé / upload) sont résolus LIVE à chaque requête, au niveau modèle.
#   • Erreur d'accès en écriture = 404 OPAQUE (jamais 403). Non authentifié = redirect
#     /login (web). La cellule piège « inscrit ET formateur » = PAS d'upload est un cas
#     à part (déjà couvert par my_semisto_documents_test AC-2).
#   • Aucune fuite inter-membre (ISC-215) ni session portail pour une IA (ISC-209).
#
# 4 sujets × les routes du portail : non-authentifié / membre étranger / inscrit /
# formateur non-inscrit.
class MySemistoAuthorizationMatrixTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include ActionMailer::TestHelper

  setup do
    MySemisto::AuthThrottle.reset!
    @member   = members(:one_member) # one@example.com → users(:one)
    @user     = users(:one)
    @wallonie = hubs(:wallonie)
    # P6 — l'étranger est membre de l'ASBL (adhésion → il se connecte) ; la matrice
    # éprouve la RELATION à l'activité, pas le gate (couvert par les tests dédiés).
    @stranger = Member.create!(email: "stranger@example.com", name: "Stranger", locale: "fr")
    MemberEnrollment.create!(member: @stranger, hub: @wallonie, status: "active")
  end

  teardown { MySemisto::AuthThrottle.reset! }

  # ── Helpers (repris des tests my_semisto_* existants) ───────────────────────
  def sign_in_portal(member)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(member) }
  end

  def create_activity(name:, hub: @wallonie)
    Project.create!(hub: hub, name: name, kind: "academy", creator: @user, academy_status: "confirmed")
  end

  def enroll(activity, member: nil, email: nil)
    list = (activity.tools.find_by(kind: "participant_list") ||
            activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user)).root_recording
    contact =
      if member
        Contact.find_or_create_by!(hub: activity.hub, member: member) do |c|
          c.kind = "person"; c.first_name = "Part"; c.last_name = "Icipant"; c.email = member.email
        end
      else
        Contact.create!(hub: activity.hub, kind: "person", first_name: "Part", last_name: "Icipant", email: email)
      end
    Recording.compose!(bucket: activity, creator: @user, parent: list,
                       recordable: Participant.new(contact: contact, status: "registered"), title: contact.display_name)
  end

  def add_session(activity, starts_at:)
    schedule = (activity.tools.find_by(kind: "schedule") ||
                activity.install_tool!(kind: "schedule", name: "Calendrier", creator: @user)).root_recording
    Recording.compose!(bucket: activity, creator: @user, parent: schedule,
                       recordable: ScheduleEntry.new(starts_at: starts_at), title: "Séance")
  end

  def make_trainer(activity, member:)
    contact = Contact.pour_utilisateur!(activity.hub, User.find_by!(member_id: member.id))
    activity.update!(facilitator_ids: (activity.facilitator_ids | [ contact.id ]))
  end

  # Accès My Semisto accordé (mandat 2026-07-10) : un CONTACT du membre dans access_contact_ids.
  def grant_access(activity, member:)
    contact = Contact.find_or_create_by!(hub: activity.hub, member: member) do |c|
      c.kind = "person"; c.first_name = "Acc"; c.last_name = "Edant"; c.email = member.email
    end
    activity.update!(access_contact_ids: (activity.access_contact_ids | [ contact.id ]))
  end

  def add_document(activity)
    doc = TrainingDocument.new(name: "Doc", uploaded_by: "team", uploaded_at: Time.current)
    doc.file.attach(fixture_file_upload("sample.txt", "text/plain"))
    Recording.compose!(bucket: activity, creator: @user, recordable: doc, title: "Doc")
    doc
  end

  def txt = fixture_file_upload("sample.txt", "text/plain")

  # Provisionne une activité complète (séance passée + 1 document + 1 autre
  # participant contactable), en attribuant au sujet son RÔLE sur l'activité.
  def provision_activity(role:, member:)
    act   = create_activity(name: "Act-#{role}")
    sess  = add_session(act, starts_at: 2.days.ago).recordable
    other = enroll(act, email: "target-#{role}@example.com").recordable # cible covoiturage
    case role
    when :inscrit   then enroll(act, member: member)
    when :formateur then make_trainer(act, member: member)
    when :accedant  then grant_access(act, member: member)
    end # :stranger / :anon → aucune relation
    doc = add_document(act)
    [ act, sess, doc, other ]
  end

  # Les 7 routes activité, avec le DROIT requis (read/upload/registered) et des
  # params VALIDES (pour que la cellule autorisée franchisse la porte sans 404 dû
  # à une ressource manquante).
  def activity_routes(act, sess, doc, other)
    [
      { name: "academy#show",       method: :get,    right: :read,       path: "/my/academy/#{act.id}" },
      { name: "documents#create",   method: :post,   right: :upload,     path: "/my/academy/#{act.id}/documents", params: { files: [ txt ] } },
      { name: "documents#destroy",  method: :delete, right: :upload,     path: "/my/academy/#{act.id}/documents/#{doc.recording.id}" },
      { name: "photo_album#update", method: :patch,  right: :upload,     path: "/my/academy/#{act.id}/sessions/#{sess.id}/photo-album", params: { photo_album_url: "https://example.com/a" } },
      { name: "feedback#create",    method: :post,   right: :registered, path: "/my/academy/#{act.id}/sessions/#{sess.id}/feedback", params: { rating: 4, would_recommend: "1", comment: "ok" } },
      { name: "carpooling#update",  method: :patch,  right: :registered, path: "/my/academy/#{act.id}/carpooling", params: { carpooling: "none" } },
      { name: "carpooling#contact", method: :post,   right: :registered, path: "/my/academy/#{act.id}/carpooling/contact", params: { participant_id: other.id, message: "coucou" } }
    ]
  end

  # Les routes NON activité (dashboard, annuaire, profil) : le sujet-rôle ne s'y
  # applique pas (le profil est self-scopé) — non-auth → login, tout membre → OK.
  def flat_routes
    [
      { name: "dashboard#show",       method: :get,    path: "/my" },
      { name: "academy#index",        method: :get,    path: "/my/academy" },
      { name: "directory#show",       method: :get,    path: "/my/directory" },
      { name: "profile#show",         method: :get,    path: "/my/profile" },
      { name: "profile#update",       method: :patch,  path: "/my/profile", params: { member: { bio: "Bonjour" } } },
      { name: "profile#visibility",   method: :patch,  path: "/my/profile/visibility", params: { visible_in_directory: "1" } },
      { name: "profile#avatar",       method: :delete, path: "/my/profile/avatar" }
    ]
  end

  # Attendu d'une cellule (sujet × droit requis) — la doctrine, pas l'implémentation.
  def expected_cell(subject, right)
    return :login     if subject == :anon
    return :not_found if subject == :stranger # aucun droit → 404 opaque partout
    if subject == :inscrit
      right == :upload ? :not_found : :ok      # lecture + feedback + covoiturage ; upload REFUSÉ
    elsif subject == :accedant
      right == :read ? :ok : :not_found        # accès accordé = PARTICIPANT en lecture SEULE : ni upload ni feedback/covoiturage
    else # :formateur (non inscrit)
      right == :registered ? :not_found : :ok  # lecture + upload/album ; feedback/covoiturage REFUSÉS
    end
  end

  def classify_response
    return :not_found if @response.status == 404
    if @response.redirect?
      return :login if @response.location.to_s.include?("/my/login")
    end
    :ok # porte de droits franchie (2xx, 422 métier, ou 3xx vers la fiche)
  end

  # ── LA MATRICE ──────────────────────────────────────────────────────────────
  test "ISC-282 matrice d'autorisation — routes activité × 4 sujets, cellule par cellule" do
    holes = []
    { anon: nil, stranger: @stranger, inscrit: @member, formateur: @member, accedant: @member }.each do |subject, member|
      reset! # nouvelle session HTTP (cookies vierges) par sujet
      act, sess, doc, other = provision_activity(role: subject, member: member)
      sign_in_portal(member) unless subject == :anon

      activity_routes(act, sess, doc, other).each do |r|
        public_send(r[:method], r[:path], params: r[:params] || {})
        expected = expected_cell(subject, r[:right])
        actual   = classify_response
        holes << "#{subject}/#{r[:name]}: attendu #{expected}, obtenu #{actual}" if actual != expected
      end
    end
    assert_empty holes, "Trous d'autorisation (matrice) :\n#{holes.join("\n")}"
  end

  test "ISC-282 routes non-activité — non-authentifié → login, membre authentifié → accès" do
    # non authentifié : chaque route redirige vers le login
    reset!
    flat_routes.each do |r|
      public_send(r[:method], r[:path], params: r[:params] || {})
      assert @response.redirect? && @response.location.to_s.include?("/my/login"),
             "#{r[:name]} (non-auth) devrait rediriger vers /login (obtenu #{@response.status})"
    end

    # membre authentifié : la porte est franchie (ni 404, ni redirect login)
    reset!
    sign_in_portal(@member)
    flat_routes.each do |r|
      public_send(r[:method], r[:path], params: r[:params] || {})
      refute_equal 404, @response.status, "#{r[:name]} ne doit pas 404 pour un membre"
      if @response.redirect?
        refute_includes @response.location.to_s, "/my/login", "#{r[:name]} ne doit pas rediriger vers login"
      end
    end
  end

  # ── P6 — sujet « non-membre ASBL » (aucune adhésion) : n'obtient AUCUNE session ──
  # Extension de la matrice : un membre valide mais SANS adhésion ASBL est traité
  # comme non-authentifié (jeton login rejeté → login partout), là où l'étranger
  # ADHÉRENT franchit la porte d'auth et bute sur le 404 opaque des droits.
  test "P6 un membre sans adhésion ASBL ne franchit jamais l'auth du portail (login partout)" do
    disabled = Member.create!(email: "off-matrix@example.com", name: "Off", locale: "fr")
    act, sess, doc, other = provision_activity(role: :inscrit, member: disabled)
    # Doctrine « droits live » : même inscrit à l'activité, sans adhésion ASBL le
    # gate refuse tout — on simule un retrait explicite par l'admin.
    disabled.reload.member_enrollments.destroy_all
    reset!
    # tentative de connexion par jeton login : refusée (aucune session posée)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(disabled) }

    (activity_routes(act, sess, doc, other) + flat_routes).each do |r|
      public_send(r[:method], r[:path], params: r[:params] || {})
      assert_equal :login, classify_response, "#{r[:name]} : un membre désactivé doit rester au login"
    end
  end

  # Fiche annuaire : la visibilité tient à l'OPT-IN de la cible (ISC-213), pas au sujet.
  test "ISC-215 fiche annuaire — opt-in visible, opt-out 404 opaque" do
    visible = Member.create!(email: "vis@example.com", name: "Visible", locale: "fr", visible_in_directory: true)
    hidden  = Member.create!(email: "hid@example.com", name: "Hidden",  locale: "fr", visible_in_directory: false)
    sign_in_portal(@member)
    get "/my/directory/#{visible.id}"
    assert_response :success
    get "/my/directory/#{hidden.id}"
    assert_response :not_found
  end

  # ── ISC-282 — droits résolus LIVE (le jeton n'embarque aucun droit) ─────────
  test "ISC-282 droits live : retirer l'inscription coupe l'accès malgré un one-click 21 j encore valide" do
    act = create_activity(name: "Live")
    add_session(act, starts_at: 2.days.ago)
    registration = enroll(act, member: @member)

    # connexion par un jeton one-click 21 j — il ne porte QUE member_id
    get "/my/auth/verify", params: { token: MySemisto::Token.generate_one_click_token(@member, redirect: "/academy/#{act.id}") }
    get "/my/academy/#{act.id}"
    assert_response :success, "l'inscrit accède à sa fiche"

    # l'inscription est retirée (corbeille) — même session, même jeton
    registration.trash!

    get "/my/academy/#{act.id}"
    assert_response :not_found, "droits ré-évalués à la requête suivante → 404 (le jeton ne fige rien)"
  end

  # ── ISC-215 — anti fuite inter-membre ───────────────────────────────────────
  test "ISC-215 le PATCH profil ne cible QUE Current.member (jamais un autre membre)" do
    other = members(:two_member)
    other_bio_before = other.bio
    sign_in_portal(@member)
    patch "/my/profile", params: { member: { bio: "MA bio", id: other.id } }
    assert_equal "<p>MA bio</p>", @member.reload.bio
    assert_equal other_bio_before, other.reload.bio, "le membre B ne doit JAMAIS être modifié par A"
  end

  test "ISC-215 le feedback d'un membre B est invisible dans la fiche de A" do
    act  = create_activity(name: "Partagée")
    sess = add_session(act, starts_at: 2.days.ago).recordable
    enroll(act, member: @member)
    other = members(:two_member)
    enroll(act, member: other)

    # B dépose un avis avec un commentaire distinctif
    sign_in_portal(other)
    post "/my/academy/#{act.id}/sessions/#{sess.id}/feedback",
         params: { rating: 5, would_recommend: "1", comment: "SECRET-DE-B" }

    # A consulte la fiche : il ne voit ni le commentaire ni un « mon avis » rempli
    sign_in_portal(@member)
    get "/my/academy/#{act.id}"
    assert_response :success
    assert_no_match "SECRET-DE-B", @response.body
    assert_select "[data-testid=feedback-comment]", count: 0
  end

  test "ISC-215 le covoiturage de A n'écrit que sur SON trajet, jamais celui de B" do
    act = create_activity(name: "Covoit")
    add_session(act, starts_at: 2.days.ago)
    enroll(act, member: @member)
    other = members(:two_member)
    b_part = enroll(act, member: other).recordable

    sign_in_portal(@member)
    patch "/my/academy/#{act.id}/carpooling",
          params: { carpooling: "offering", departure_city: "Namur" }

    assert_equal "offering", MySemisto::MemberParticipant.for(@member, act).carpooling
    assert_equal "none", b_part.reload.carpooling, "le trajet de B est inchangé"
  end

  test "ISC-215 les documents d'une activité de B seule → 404 pour A" do
    act = create_activity(name: "Chez B")
    other = members(:two_member)
    enroll(act, member: other)
    doc = add_document(act)

    sign_in_portal(@member) # A n'a aucune relation avec cette activité
    get "/my/academy/#{act.id}"
    assert_response :not_found
    assert_no_difference("Recording.active.count") do
      delete "/my/academy/#{act.id}/documents/#{doc.recording.id}"
    end
    assert_response :not_found
  end

  # ── ISC-209 — une IA n'a pas de Member et n'obtient aucune session portail ───
  test "ISC-209 un User IA n'a pas de Member et ne peut obtenir aucune session portail" do
    ai_email = "nova-bot@terranova.test"
    ai = User.create!(email_address: ai_email, full_name: "Bot", kind: "ai", password: SecureRandom.hex(16))
    assert_nil ai.member_id, "un User IA ne DOIT jamais avoir de Member (member_id null par construction)"
    assert_not Member.exists?(email: ai_email)

    # créer un User IA AVEC un Member est refusé au niveau modèle
    invalid = User.new(email_address: "ai2@terranova.test", kind: "ai", password: "x", member: @member)
    assert_not invalid.valid?
    assert invalid.errors.of_kind?(:member_id, :present)

    # demande de lien pour l'email IA → réponse CONSTANTE (anti-énumération), 0 mail
    assert_no_enqueued_emails do
      post "/my/login", params: { email: ai_email }
    end
    assert_redirected_to "/my/login"

    # aucun chemin n'a posé de session portail
    get "/my"
    assert_redirected_to "/my/login"

    # TODO(9.2 — wallet Semos / ledger) : re-prober qu'un User IA n'a ni wallet ni
    # émission côté portail quand le ledger existera (absent en v1, parité §5).
  end
end
