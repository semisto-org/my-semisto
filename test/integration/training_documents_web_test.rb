require "test_helper"

# ISC-850/851 (#1015) — LA SOUS-PAGE « DOCUMENTS » DE L'OUTIL FORMATION.
#
# Les documents de formation ne se déposaient que depuis le portail My Semisto,
# par un formateur : poser un support de cours obligeait le coordinateur à
# sortir de Terranova, et la valeur `uploaded_by: "team"` du modèle n'était
# produite par aucun écran interne.
#
# Trois choses se prouvent ici :
#   • la page LIT, depuis le 2026-12, en React (l'adresse v1 y mène) ; le
#     compte reste sur la porte de l'outil ;
#   • elle ÉCRIT — dépôt multi-fichiers via le cœur PARTAGÉ avec le portail,
#     renommage, retrait à la CORBEILLE (jamais une destruction) ;
#   • son accès est l'APPARTENANCE AU PROJET — un membre sans le grant
#     `academio` fait tout ; un non-membre d'un `invite_only` et un utilisateur
#     d'un autre hub reçoivent 404.
class TrainingDocumentsWebTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    # AUCUN InterfaceGrant `academio` : c'est tout le propos d'ISC-850.

    @activity = Project.create!(hub: @hub, name: "Taille douce", kind: "academy", creator: @user)
    @activity.project_memberships.create!(user: @user)
    @list = @activity.participant_list_root(creator: @user)
    @session = add_session(@activity, title: "Week-end 1", starts_at: Date.new(2026, 10, 3).in_time_zone.change(hour: 10))
  end

  # ── Fabriques ──────────────────────────────────────────────────────────────
  def add_session(activity, title:, starts_at:)
    schedule = (activity.tools.find_by(kind: "schedule") ||
                activity.install_tool!(kind: "schedule", name: "Calendrier", creator: @user)).root_recording
    Recording.compose!(bucket: activity, creator: @user, parent: schedule,
                       recordable: ScheduleEntry.new(starts_at: starts_at, ends_at: starts_at + 6.hours),
                       title: title)
  end

  def add_document(activity, name:, uploaded_by: "team", schedule_entry: nil, uploaded_at: Time.current)
    doc = TrainingDocument.new(name: name, uploaded_by: uploaded_by, uploaded_at: uploaded_at,
                               schedule_entry: schedule_entry)
    doc.file.attach(fixture_file_upload("sample.txt", "text/plain"))
    Recording.compose!(bucket: activity, creator: @user, recordable: doc, title: name)
    doc
  end

  def txt = fixture_file_upload("sample.txt", "text/plain")
  def pdf = fixture_file_upload("document.pdf", "application/pdf")
  def index_path = participant_list_documents_path(@list)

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

  # ── v2 : la lecture est en React ──────────────────────────────────────────
  # La sous-page (généraux d'abord, puis une section par séance, l'origine du
  # dépôt, la corbeille) se lit par `GET /api/v1/my/academy/sessions/:id/documents`
  # (api_academy_session_documents_test.rb) ; l'adresse v1 y mène.
  test "l'adresse v1 de la sous-page mène à l'écran React de la session" do
    add_document(@activity, name: "Plan d'accès")
    get index_path
    assert_redirected_to "/app/academy/sessions/#{@list.id}/documents"
  end

  test "le message d'un dépôt suit jusqu'à l'écran React" do
    post index_path, params: { files: [ txt ] }
    assert_redirected_to index_path
    follow_redirect!
    assert_redirected_to "/app/academy/sessions/#{@list.id}/documents"
    assert_equal I18n.t("training.documents.added", count: 1), flash[:notice]
  end

  # ── ISC-850 — le dépôt (cœur partagé avec le portail) ──────────────────────
  test "dépose deux fichiers d'un coup, en « équipe », dans le bucket du projet" do
    assert_difference -> { TrainingDocument.count }, 2 do
      post index_path, params: { files: [ txt, txt ] }
    end
    assert_redirected_to index_path

    docs = TrainingDocument.order(:id).last(2)
    assert docs.all? { |d| d.uploaded_by == "team" }, "un dépôt interne est un dépôt d'ÉQUIPE"
    assert docs.all? { |d| d.recording.bucket_id == @activity.id }
    assert docs.all? { |d| d.recording.creator_id == @user.id }
    assert docs.all? { |d| d.file.attached? }
    assert docs.all? { |d| d.uploaded_at.present? }
    # Nom par défaut = nom du fichier.
    assert_equal [ "sample.txt", "sample.txt" ], docs.map(&:name)
  end

  test "le nom saisi prime sur le nom du fichier, et la séance rattache" do
    post index_path, params: { files: [ txt ], name: "Support de cours", session_id: @session.recordable_id }
    doc = TrainingDocument.order(:id).last
    assert_equal "Support de cours", doc.name
    assert_equal "Support de cours", doc.recording.title
    assert_equal @session.recordable_id, doc.schedule_entry_id
  end

  test "sans fichier, rien n'est créé et le message le dit" do
    assert_no_difference -> { TrainingDocument.count } do
      post index_path, params: { name: "Vide" }
    end
    assert_equal I18n.t("training.documents.no_file"), flash[:alert]
  end

  test "un fichier au-dessus de la limite est refusé PAR LE SERVEUR" do
    with_max_bytes(10) do
      assert_no_difference -> { TrainingDocument.count } do
        post index_path, params: { files: [ txt ] }
      end
    end
    assert_match "sample.txt", flash[:alert]
  end

  test "une séance d'une AUTRE formation est refusée" do
    other = Project.create!(hub: @hub, name: "Autre formation", kind: "academy", creator: @user)
    other.project_memberships.create!(user: @user)
    foreign_class_session = add_session(other, title: "Ailleurs", starts_at: 1.week.from_now)

    assert_no_difference -> { TrainingDocument.count } do
      post index_path, params: { files: [ txt ], session_id: foreign_class_session.recordable_id }
    end
    assert_equal I18n.t("training.documents.invalid_session"), flash[:alert]
  end

  test "le modèle refuse aussi une séance étrangère — la garde n'est pas seulement dans l'écran" do
    other = Project.create!(hub: @hub, name: "Autre formation", kind: "academy", creator: @user)
    foreign_class_session = add_session(other, title: "Ailleurs", starts_at: 1.week.from_now)
    doc = add_document(@activity, name: "Support")

    # Le document EXISTE, son recording porte donc son bucket : c'est la
    # situation où `session_belongs_to_activity` a de quoi comparer, et où
    # l'API polymorphe pourrait tenter le rattachement croisé.
    doc.schedule_entry_id = foreign_class_session.recordable_id
    assert_not doc.valid?
    assert_includes doc.errors.attribute_names, :schedule_entry
  end

  test "un PDF déclenche sa compression, un texte non — l'effet suit le FICHIER, pas la porte" do
    assert_enqueued_with(job: PdfCompressionJob) do
      post index_path, params: { files: [ pdf ] }
    end
    assert_no_enqueued_jobs(only: PdfCompressionJob) do
      post index_path, params: { files: [ txt ] }
    end
  end

  test "un dépôt interne ne notifie PAS Slack — personne d'extérieur n'a rien posé" do
    assert_no_enqueued_jobs(only: SlackNotificationJob) do
      post index_path, params: { files: [ txt ] }
    end
  end

  # ── ISC-850 — renommer ─────────────────────────────────────────────────────
  test "renommer change le nom ET le titre du recording" do
    doc = add_document(@activity, name: "Ancien nom")

    patch participant_list_document_path(@list, doc.recording), params: { training_document: { name: "Nouveau nom" } }
    assert_redirected_to index_path

    assert_equal "Nouveau nom", doc.reload.name
    assert_equal "Nouveau nom", doc.recording.reload.title
  end

  test "un nom vide est refusé" do
    doc = add_document(@activity, name: "Ancien nom")
    patch participant_list_document_path(@list, doc.recording), params: { training_document: { name: "   " } }
    assert_equal I18n.t("training.documents.name_required"), flash[:alert]
    assert_equal "Ancien nom", doc.reload.name
  end

  # ── ISC-850 — retirer = CORBEILLE, jamais destruction ──────────────────────
  test "retirer met à la corbeille de la spine et laisse le document restaurable" do
    doc = add_document(@activity, name: "À retirer")

    assert_no_difference -> { TrainingDocument.count } do
      delete participant_list_document_path(@list, doc.recording)
    end
    assert_redirected_to index_path
    assert_equal "trashed", doc.recording.reload.status
    assert doc.recording.trashed_at.present?

    assert_not_includes TrainingDocuments.for(@activity).map(&:id), doc.id, "un document en corbeille ne se liste plus"

    doc.recording.restore!
    assert_includes TrainingDocuments.for(@activity).map(&:id), doc.id
  end

  test "un document d'une AUTRE formation est introuvable depuis cette sous-page" do
    other = Project.create!(hub: @hub, name: "Autre formation", kind: "academy", creator: @user)
    other.project_memberships.create!(user: @user)
    foreign = add_document(other, name: "Pas ici")

    patch participant_list_document_path(@list, foreign.recording), params: { training_document: { name: "Volé" } }
    assert_response :not_found

    delete participant_list_document_path(@list, foreign.recording)
    assert_response :not_found
    assert_equal "active", foreign.recording.reload.status
  end

  # ── ISC-850 — l'accès : appartenance au projet, sans grant ─────────────────
  test "un membre du projet SANS grant academio lit et dépose" do
    assert_empty InterfaceGrant.where(user: @user, hub: @hub, interface: "academio")

    get index_path
    assert_response :redirect

    assert_difference -> { TrainingDocument.count }, 1 do
      post index_path, params: { files: [ txt ] }
    end
  end

  # « Fermer Academy » (décision Michael du 2026-10-05) : une session Academy
  # n'est plus lisible par le reste du hub — exception à #1170. Le non-invité
  # tombe en 404, en lecture comme en écriture.
  test "un non-membre d'une formation invite_only ne la lit pas, et n'écrit rien" do
    assert_equal "invite_only", @activity.access
    doc = add_document(@activity, name: "Secret")
    sign_in_as users(:two)
    post switch_hub_path(@hub)

    get index_path
    assert_response :not_found

    post index_path, params: { files: [ txt ] }
    assert_response :not_found

    delete participant_list_document_path(@list, doc.recording)
    assert_response :not_found
    assert_equal "active", doc.recording.reload.status
  end

  test "isolation de hub : la sous-page d'une formation d'un autre hub est introuvable" do
    other_hub = hubs(:catalunya)
    foreign = Project.create!(hub: other_hub, name: "Formation Catalane", kind: "academy", creator: @user)
    foreign.project_memberships.create!(user: @user)
    list = foreign.participant_list_root(creator: @user)

    get participant_list_documents_path(list)
    assert_response :not_found

    post participant_list_documents_path(list), params: { files: [ txt ] }
    assert_response :not_found
  end

  test "un outil Participants posé sur un cercle n'a pas de sous-page Documents" do
    circle = Project.create!(hub: @hub, name: "Cercle", kind: "circle", creator: @user)
    circle.project_memberships.create!(user: @user)
    list = circle.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording

    get participant_list_documents_path(list)
    assert_response :not_found
  end
end
