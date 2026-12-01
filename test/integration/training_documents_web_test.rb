require "test_helper"

# ISC-850/851 (#1015) — LA SOUS-PAGE « DOCUMENTS » DE L'OUTIL FORMATION.
#
# Les documents de formation ne se déposaient que depuis le portail My Semisto,
# par un formateur : poser un support de cours obligeait le coordinateur à
# sortir de Terranova, et la valeur `uploaded_by: "team"` du modèle n'était
# produite par aucun écran interne.
#
# Trois choses se prouvent ici :
#   • la page LIT — groupée « Généraux » puis par séance, avec l'origine du
#     dépôt et le compte sur la porte de l'outil ;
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

  # ── ISC-850 — la lecture ───────────────────────────────────────────────────
  test "la sous-page liste les documents groupés : généraux d'abord, puis par séance" do
    general = add_document(@activity, name: "Plan d'accès", uploaded_at: 2.days.ago)
    de_seance = add_document(@activity, name: "Support week-end 1", schedule_entry: @session.recordable)

    get index_path
    assert_response :success

    # 2026-10-28 — une session Academy n'a plus de barre : l'espace Academy est
    # distinct de « Projets », aucun fil ne remonte au projet.
    assert_select "[data-testid=perma-toolbar]", count: 0
    assert_select "h1", text: I18n.t("training.documents.title")

    assert_select "[data-testid=documents-general] [data-testid=document-name]", text: general.name
    assert_select "[data-testid=documents-session] [data-testid=document-name]", text: de_seance.name
    # L'ORDRE : les généraux avant la première séance.
    assert_operator response.body.index("data-testid=\"documents-general\""), :<,
                    response.body.index("data-testid=\"documents-session\"")
    assert_select "[data-testid=documents-count]", text: /2 documents/
  end

  test "chaque ligne dit sa taille, sa date et QUI a déposé — équipe ou formateur" do
    add_document(@activity, name: "Support équipe", uploaded_by: "team")
    add_document(@activity, name: "Support formateur", uploaded_by: "trainer")

    get index_path
    assert_response :success
    origines = css_select("[data-testid=document-origin]").map { |n| n.text.strip }
    assert_includes origines, I18n.t("training.documents.uploaded_by.team")
    assert_includes origines, I18n.t("training.documents.uploaded_by.trainer")
    assert_select "[data-testid=document-date]", 2
    assert_select "[data-testid=document-download]", 2
  end

  test "une séance mise à la corbeille n'emporte pas ses documents hors de l'écran" do
    doc = add_document(@activity, name: "Support orphelin", schedule_entry: @session.recordable)
    @session.trash!

    get index_path
    assert_response :success
    # Toujours actif, donc toujours servi au portail : il doit rester VISIBLE
    # ici, et il retombe dans « Généraux » faute de séance à nommer.
    assert_select "[data-testid=documents-general] [data-testid=document-name]", text: doc.name
    assert_select "[data-testid=documents-session]", false
    assert_select "[data-testid=documents-count]", text: /1 document/
  end

  test "sans document, l'état vide porte le geste de dépôt" do
    get index_path
    assert_response :success
    assert_select "[data-testid=empty-state]"
    assert_select "[data-testid=empty-action]", text: I18n.t("training.documents.add")
    assert_match I18n.t("training.documents.empty_heading"), response.body
  end

  # ── ISC-851 — la porte de l'outil et son compte ────────────────────────────
  test "la page de l'outil porte la porte « Documents » avec le compte des actifs" do
    add_document(@activity, name: "Un")
    add_document(@activity, name: "Deux")

    get participant_list_path(@list)
    assert_response :success
    assert_select "a[data-testid=open-documents][href=?]", index_path
    assert_select "[data-testid=documents-door-count]", text: "2"
  end

  test "un document retiré ne compte plus sur la porte" do
    doc = add_document(@activity, name: "Un")
    doc.recording.trash!

    get participant_list_path(@list)
    assert_select "[data-testid=documents-door-count]", text: "0"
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
    autre = Project.create!(hub: @hub, name: "Autre formation", kind: "academy", creator: @user)
    autre.project_memberships.create!(user: @user)
    seance_etrangere = add_session(autre, title: "Ailleurs", starts_at: 1.week.from_now)

    assert_no_difference -> { TrainingDocument.count } do
      post index_path, params: { files: [ txt ], session_id: seance_etrangere.recordable_id }
    end
    assert_equal I18n.t("training.documents.invalid_session"), flash[:alert]
  end

  test "le modèle refuse aussi une séance étrangère — la garde n'est pas seulement dans l'écran" do
    autre = Project.create!(hub: @hub, name: "Autre formation", kind: "academy", creator: @user)
    seance_etrangere = add_session(autre, title: "Ailleurs", starts_at: 1.week.from_now)
    doc = add_document(@activity, name: "Support")

    # Le document EXISTE, son recording porte donc son bucket : c'est la
    # situation où `session_belongs_to_activity` a de quoi comparer, et où
    # l'API polymorphe pourrait tenter le rattachement croisé.
    doc.schedule_entry_id = seance_etrangere.recordable_id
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

    get index_path
    assert_select "[data-testid=document-name]", false, "un document en corbeille ne se liste plus"

    doc.recording.restore!
    get index_path
    assert_select "[data-testid=document-name]", text: "À retirer"
  end

  test "la confirmation de retrait NOMME le document qui part" do
    add_document(@activity, name: "Plan d'accès")
    get index_path
    assert_select "form[data-turbo-confirm=?]", I18n.t("training.documents.remove_confirm", name: "Plan d'accès")
  end

  test "un document d'une AUTRE formation est introuvable depuis cette sous-page" do
    autre = Project.create!(hub: @hub, name: "Autre formation", kind: "academy", creator: @user)
    autre.project_memberships.create!(user: @user)
    etranger = add_document(autre, name: "Pas ici")

    patch participant_list_document_path(@list, etranger.recording), params: { training_document: { name: "Volé" } }
    assert_response :not_found

    delete participant_list_document_path(@list, etranger.recording)
    assert_response :not_found
    assert_equal "active", etranger.recording.reload.status
  end

  # ── ISC-850 — l'accès : appartenance au projet, sans grant ─────────────────
  test "un membre du projet SANS grant academio lit et dépose" do
    assert_empty InterfaceGrant.where(user: @user, hub: @hub, interface: "academio")

    get index_path
    assert_response :success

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
    autre_hub = hubs(:catalunya)
    etrangere = Project.create!(hub: autre_hub, name: "Formation Catalane", kind: "academy", creator: @user)
    etrangere.project_memberships.create!(user: @user)
    liste = etrangere.participant_list_root(creator: @user)

    get participant_list_documents_path(liste)
    assert_response :not_found

    post participant_list_documents_path(liste), params: { files: [ txt ] }
    assert_response :not_found
  end

  test "un outil Participants posé sur un cercle n'a pas de sous-page Documents" do
    cercle = Project.create!(hub: @hub, name: "Cercle", kind: "circle", creator: @user)
    cercle.project_memberships.create!(user: @user)
    liste = cercle.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording

    get participant_list_documents_path(liste)
    assert_response :not_found
  end
end
