require "test_helper"

# ISC-266/267/268 — documents de formation du portail My Semisto. Droit d'upload =
# FORMATEUR (accès accordé ET non inscrit) ; erreurs d'accès en écriture = 404
# opaque. Reprend la matrice AC des tests legacy (plan §4) : visibilité du bloc
# upload, dépôt (201, uploaded_by, session valide/absente/cross-activité, nom,
# 200 Mo), effets (1 Slack par dépôt, 1 job PDF par PDF) et suppression.
class MySemistoDocumentsTest < ActionDispatch::IntegrationTest
  include PortailSurHoteDedie

  include ActiveJob::TestHelper

  setup do
    MySemisto::AuthThrottle.reset!
    @member    = members(:one_member) # one@example.com → users(:one)
    @stranger  = members(:two_member) # two@example.com → users(:two)
    @user      = users(:one)
    @wallonie  = hubs(:wallonie)
    @catalunya = hubs(:catalunya)
  end

  teardown { MySemisto::AuthThrottle.reset! }

  # ── Helpers (réutilisés de my_semisto_academy_test) ─────────────────────────
  def sign_in_portal(member = @member)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(member) }
  end

  def create_activity(hub: @wallonie, name: "Formation", academy_status: "confirmed", starts_on: nil, ends_on: nil)
    Project.create!(hub: hub, name: name, kind: "academy", creator: @user,
                    academy_status: academy_status, starts_on: starts_on, ends_on: ends_on)
  end

  def enroll(activity, member: nil, email: nil, status: "registered")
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
                       recordable: Participant.new(contact: contact, status: status), title: contact.display_name)
  end

  def add_session(activity, title:, starts_at:, ends_at: nil, **attrs)
    schedule = (activity.tools.find_by(kind: "schedule") ||
                activity.install_tool!(kind: "schedule", name: "Calendrier", creator: @user)).root_recording
    Recording.compose!(bucket: activity, creator: @user, parent: schedule,
                       recordable: ScheduleEntry.new(starts_at: starts_at, ends_at: ends_at, **attrs), title: title)
  end

  # Rend `member` FORMATEUR de l'activité : son contact parmi les animateurs.
  def make_trainer(activity, member: @member)
    contact = Contact.pour_utilisateur!(activity.hub, User.find_by!(member_id: member.id))
    activity.update!(facilitator_ids: (activity.facilitator_ids | [ contact.id ]))
  end

  # Compose un document directement (pour les scénarios de suppression).
  def add_document(activity, name: "Doc", uploaded_by: "team", schedule_entry: nil)
    doc = TrainingDocument.new(name: name, uploaded_by: uploaded_by, uploaded_at: Time.current, schedule_entry: schedule_entry)
    doc.file.attach(fixture_file_upload("sample.txt", "text/plain"))
    Recording.compose!(bucket: activity, creator: @user, recordable: doc, title: name)
    doc
  end

  def pdf  = fixture_file_upload("document.pdf", "application/pdf")
  def txt  = fixture_file_upload("sample.txt", "text/plain")
  def documents_url(activity) = "/my/academy/#{activity.id}/documents"

  def with_max_bytes(value)
    silence_warnings do
      original = TrainingDocument::MAX_FILE_BYTES
      TrainingDocument.const_set(:MAX_FILE_BYTES, value)
      begin
        yield
      ensure
        TrainingDocument.const_set(:MAX_FILE_BYTES, original)
      end
    end
  end

  # ── AC-1/2 — visibilité du bloc upload (canUpload) ──────────────────────────
  test "AC-1 the upload block is visible to a trainer who is not enrolled" do
    activity = create_activity(name: "Vue formateur")
    make_trainer(activity)
    sign_in_portal
    # 2026-10-28 — sa fiche vit désormais dans l'Espace formateur.
    get "/my/academy/#{activity.id}"
    assert_redirected_to "/my/trainer/#{activity.id}"
    follow_redirect!
    assert_response :success
    assert_select "[data-testid=document-upload]"
  end

  test "AC-2 the upload block is hidden for a member who is enrolled AND a trainer" do
    activity = create_activity(name: "Inscrit et formateur")
    enroll(activity, member: @member)
    make_trainer(activity)
    sign_in_portal
    get "/my/academy/#{activity.id}"
    assert_response :success
    assert_select "[data-testid=document-upload]", count: 0
  end

  test "a plain participant sees the documents but not the upload block" do
    activity = create_activity(name: "Vue participant")
    enroll(activity, member: @member)
    add_document(activity, name: "Support")
    sign_in_portal
    get "/my/academy/#{activity.id}"
    assert_response :success
    assert_select "[data-testid=document-upload]", count: 0
    assert_match "Support", response.body
  end

  # ── AC-3/4 — écritures interdites (404 / redirect), rien créé ────────────────
  test "AC-3 a participant (non trainer) cannot upload and nothing is created" do
    activity = create_activity
    enroll(activity, member: @member)
    sign_in_portal
    assert_no_difference("TrainingDocument.count") do
      post documents_url(activity), params: { files: [ txt ] }
    end
    assert_response :not_found
  end

  test "AC-4 a stranger cannot upload to an activity and nothing is created" do
    foreign = create_activity(name: "Étrangère")
    enroll(foreign, member: @stranger)
    sign_in_portal
    assert_no_difference("TrainingDocument.count") do
      post documents_url(foreign), params: { files: [ txt ] }
    end
    assert_response :not_found
  end

  test "an unauthenticated upload redirects to login and creates nothing" do
    activity = create_activity
    make_trainer(activity)
    assert_no_difference("TrainingDocument.count") do
      post documents_url(activity), params: { files: [ txt ] }
    end
    assert_redirected_to "/my/login"
  end

  # ── AC-5/6 — dépôt réussi (uploaded_by trainer, fichier attaché) ────────────
  test "AC-5 a trainer uploads a document (uploaded_by trainer, file attached, flash)" do
    activity = create_activity
    make_trainer(activity)
    sign_in_portal
    assert_difference("TrainingDocument.count", 1) do
      post documents_url(activity), params: { files: [ pdf ] }
    end
    assert_redirected_to "/my/trainer/#{activity.id}"
    follow_redirect!
    assert_match I18n.t("my_semisto.academy.documents.added", count: 1), response.body

    doc = TrainingDocument.order(:id).last
    assert_equal "trainer", doc.uploaded_by
    assert doc.file.attached?
    assert_equal activity.id, doc.recording.bucket_id
  end

  # ── AC-7/8 — session valide / absente ───────────────────────────────────────
  test "AC-7 a document can be attached to a session of the activity" do
    activity = create_activity
    make_trainer(activity)
    session = add_session(activity, title: "Séance 1", starts_at: 3.days.from_now)
    sign_in_portal
    post documents_url(activity), params: { files: [ pdf ], session_id: session.recordable.id }
    assert_redirected_to "/my/trainer/#{activity.id}"
    assert_equal session.recordable.id, TrainingDocument.order(:id).last.schedule_entry_id
  end

  test "AC-8 a document with no session is general (schedule_entry_id nil)" do
    activity = create_activity
    make_trainer(activity)
    sign_in_portal
    post documents_url(activity), params: { files: [ pdf ] }
    assert_nil TrainingDocument.order(:id).last.schedule_entry_id
  end

  # ── AC-9 — session d'une AUTRE activité → erreur, rien créé ─────────────────
  test "AC-9 attaching a session from another activity fails and creates nothing" do
    activity_a = create_activity(name: "A")
    make_trainer(activity_a)
    activity_b = create_activity(name: "B")
    session_b = add_session(activity_b, title: "Séance B", starts_at: 3.days.from_now)
    sign_in_portal
    assert_no_difference("TrainingDocument.count") do
      post documents_url(activity_a), params: { files: [ pdf ], session_id: session_b.recordable.id }
    end
    follow_redirect!
    assert_match CGI.escapeHTML(I18n.t("my_semisto.academy.documents.invalid_session")), response.body
  end

  # ── AC-10 — nom explicite vs nom du fichier ─────────────────────────────────
  test "AC-10 an explicit name is used, otherwise the filename" do
    activity = create_activity
    make_trainer(activity)
    sign_in_portal
    post documents_url(activity), params: { files: [ pdf ], name: "Support de cours" }
    assert_equal "Support de cours", TrainingDocument.order(:id).last.name

    post documents_url(activity), params: { files: [ txt ] }
    assert_equal "sample.txt", TrainingDocument.order(:id).last.name
  end

  # ── AC-14 — fichier > 200 Mo → erreur /200 Mo/, rien créé ───────────────────
  test "AC-14 a file over the limit is rejected with the 200 Mo message and nothing is created" do
    activity = create_activity
    make_trainer(activity)
    sign_in_portal
    with_max_bytes(5) do
      assert_no_difference("TrainingDocument.count") do
        post documents_url(activity), params: { files: [ pdf ] }
      end
    end
    follow_redirect!
    assert_match(/200 Mo/, response.body)
  end

  # ── AC empty — au moins un fichier requis ───────────────────────────────────
  test "an empty upload shows the no-file message and creates nothing" do
    activity = create_activity
    make_trainer(activity)
    sign_in_portal
    assert_no_difference("TrainingDocument.count") do
      post documents_url(activity), params: {}
    end
    follow_redirect!
    assert_match I18n.t("my_semisto.academy.documents.no_file"), response.body
  end

  # ── AC-16/17 — jobs de compression PDF ──────────────────────────────────────
  test "AC-16 no PDF compression job for a non-PDF file" do
    activity = create_activity
    make_trainer(activity)
    sign_in_portal
    assert_no_enqueued_jobs only: PdfCompressionJob do
      post documents_url(activity), params: { files: [ txt ] }
    end
  end

  test "AC-17 exactly one PDF compression job per PDF file" do
    activity = create_activity
    make_trainer(activity)
    sign_in_portal
    assert_enqueued_jobs 1, only: PdfCompressionJob do
      post documents_url(activity), params: { files: [ pdf ] }
    end
    assert_enqueued_jobs 2, only: PdfCompressionJob do
      post documents_url(activity), params: { files: [ pdf, pdf ] }
    end
  end

  # ── AC-20/21 — notification Slack (exactement 1 par dépôt, texte complet) ────
  test "AC-20 exactly one Slack notification per deposit (multi-file)" do
    activity = create_activity
    make_trainer(activity)
    sign_in_portal
    assert_enqueued_jobs 1, only: SlackNotificationJob do
      post documents_url(activity), params: { files: [ pdf, txt ] }
    end
  end

  test "AC-21 the Slack text carries member, count, activity, session dd/mm and link" do
    activity = create_activity(name: "Taille des fruitiers")
    make_trainer(activity)
    session = add_session(activity, title: "Atelier", starts_at: Time.zone.local(2026, 6, 15, 10))
    sign_in_portal
    clear_enqueued_jobs
    post documents_url(activity), params: { files: [ pdf ], session_id: session.recordable.id }

    job = enqueued_jobs.find { |j| j[:job] == SlackNotificationJob }
    assert job, "une notification Slack doit être enfilée"
    text = job[:args].first
    assert_match @member.name, text
    assert_match activity.name, text
    assert_match "15/06", text
    assert_match "1 document", text
    assert_match "/academy/#{activity.id}", text
  end

  test "the Slack text says Général when no session is attached" do
    activity = create_activity(name: "Générale")
    make_trainer(activity)
    sign_in_portal
    clear_enqueued_jobs
    post documents_url(activity), params: { files: [ txt ] }
    text = enqueued_jobs.find { |j| j[:job] == SlackNotificationJob }[:args].first
    assert_match I18n.t("my_semisto.academy.documents.general_label"), text
  end

  # ── AC-23/24/25 — suppression ───────────────────────────────────────────────
  test "AC-23 a trainer can delete a document, including a team document" do
    activity = create_activity
    make_trainer(activity)
    doc = add_document(activity, name: "Doc équipe", uploaded_by: "team")
    sign_in_portal
    delete "/my/academy/#{activity.id}/documents/#{doc.recording.id}"
    assert_redirected_to "/my/trainer/#{activity.id}"
    assert_equal "trashed", doc.recording.reload.status
  end

  test "AC-24 a participant cannot delete a document (404, still active)" do
    activity = create_activity
    enroll(activity, member: @member)
    doc = add_document(activity, name: "Support")
    sign_in_portal
    delete "/my/academy/#{activity.id}/documents/#{doc.recording.id}"
    assert_response :not_found
    assert_equal "active", doc.recording.reload.status
  end

  test "AC-25 deleting a document across activities returns 404 (no leak)" do
    activity_a = create_activity(name: "A")
    make_trainer(activity_a)
    activity_b = create_activity(name: "B")
    doc_b = add_document(activity_b, name: "Doc B")
    sign_in_portal
    delete "/my/academy/#{activity_a.id}/documents/#{doc_b.recording.id}"
    assert_response :not_found
    assert_equal "active", doc_b.recording.reload.status
  end

  # ── Lecture — compteur « {n} doc(s) » sur les cartes de la liste ────────────
  test "the academy list shows a document count on the card" do
    activity = create_activity(name: "Avec docs")
    enroll(activity, member: @member)
    add_document(activity, name: "Un")
    add_document(activity, name: "Deux")
    sign_in_portal
    get "/my/academy"
    assert_response :success
    assert_select "[data-testid=activity-doc-count]"
    assert_match I18n.t("my_semisto.academy.documents.count", count: 2), response.body
  end

  # ── ISC-851 (#1015) — UNE SEULE VÉRITÉ DOCUMENTAIRE ─────────────────────────
  #
  # Deux portes de dépôt existent — la sous-page « Documents » de l'outil
  # Formation (l'équipe) et cette fiche du portail (un formateur). Elles écrivent
  # le MÊME recordable dans le MÊME bucket : ce qui entre par l'une ressort par
  # l'autre, sans qu'aucun partiel du portail ait changé. C'est ce que ces deux
  # tests mesurent, dans les deux sens.
  test "ISC-851 un document déposé depuis l'app interne apparaît sur la fiche du portail" do
    activity = create_activity(name: "Vue croisée")
    enroll(activity, member: @member)
    activity.project_memberships.create!(user: @user)
    list = activity.participant_list_root(creator: @user)

    # Porte INTERNE : un membre du projet, sans grant de lentille.
    sign_in_as @user
    post switch_hub_path(@wallonie)
    post participant_list_documents_path(list), params: { files: [ txt ], name: "Support de cours" }
    assert_redirected_to participant_list_documents_path(list)
    doc = TrainingDocument.order(:id).last
    assert_equal "team", doc.uploaded_by

    # Porte PORTAIL : l'inscrit·e le voit comme n'importe quel document.
    sign_in_portal
    get "/my/academy/#{activity.id}"
    assert_response :success
    assert_select "[data-testid=document-item]"
    assert_match "Support de cours", response.body
  end

  test "ISC-851 un dépôt de formateur apparaît sur la sous-page interne, marqué « formateur »" do
    activity = create_activity(name: "Vue croisée retour")
    make_trainer(activity)
    activity.project_memberships.create!(user: @user)
    list = activity.participant_list_root(creator: @user)

    # Tout sur l'adresse de l'app : la session d'équipe qui suit y est lue, et l'adresse
    # dédiée du portail (autre hôte, autres cookies) n'a rien à prouver ici.
    sur_l_adresse_de_l_app do
      sign_in_portal
      post documents_url(activity), params: { files: [ txt ], name: "Fiche du formateur" }
    end
    doc = TrainingDocument.order(:id).last
    assert_equal "trainer", doc.uploaded_by

    sign_in_as @user
    post switch_hub_path(@wallonie)
    # v2 : la sous-page interne est en React, lue par l'API de l'écran.
    get participant_list_documents_path(list)
    assert_redirected_to "/app/academy/sessions/#{list.id}/documents"
    get "/api/v1/my/academy/sessions/#{list.id}/documents"
    assert_response :success
    document = response.parsed_body.dig("academy_session_documents", "groups").flat_map { |g| g["documents"] }.find { |d| d["name"] == "Fiche du formateur" }
    assert_equal "trainer", document["origin"]
    assert_equal I18n.t("training.documents.uploaded_by.trainer"), document["origin_label"]
  end
end
