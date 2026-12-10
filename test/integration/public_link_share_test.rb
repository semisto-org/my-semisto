require "test_helper"

# ISC-156 — le lien public, du geste de partage jusqu'à son ouverture par
# quelqu'un d'extérieur. `public_links_web_test` couvre déjà le chemin nominal ;
# ce fichier tient les trois points que la revue du 2026-07-29 a fait remonter :
# le lien mort, le refus muet, et l'entrée de partage introuvable.
class PublicLinkShareTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @vault = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
  end

  # ── La cause du lien mort : le contrôle était offert sur des types que le
  # rendu public ne sait pas lire. Le bouton créait un lien, et l'URL envoyée à
  # quelqu'un d'extérieur répondait 404 — rupture invisible depuis l'app.
  # Cette probe lie les deux listes par le COMPORTEMENT : tout type qui propose
  # le partage doit s'ouvrir, tout type qui ne s'ouvre pas doit se taire.

  test "chaque type qui propose le partage produit un lien réellement ouvrable" do
    # La fiche d'un événement vit dans l'app React : la page v1 redirige. Son
    # lien public se lit dans `minutes_gestures.public_link` (réunion terminée) ou
    # dans `minutes.public_link` (événement ordinaire), jamais dans une vue v1.
    (Public::RecordingsController::VIEWABLE_TYPES - [ "ScheduleEntry" ]).each do |type|
      recording = recording_of(type)
      if %w[Message Document].include?(type)
        # La page d'un message ou d'un document est celle de l'app React (#293, #294) : elle offre le partage
        # quand la page des gestes de l'élément dit `shareable` (`GestesDeLElement.test.tsx` lit ce champ).
        get "/api/v1/recordings/#{recording.id}/gestures"
        assert_response :success
        assert JSON.parse(response.body)["shareable"], "#{type} doit proposer le partage"
      else
        get detail_path_for(recording)
        assert_response :success
        assert_select "[data-testid='public-link-control']", 1, "#{type} doit proposer le partage"
      end

      post public_links_path, params: { recording_id: recording.id }
      token = recording.reload.public_link.token

      sign_out
      get public_recording_path(token)
      assert_response :success, "le lien public d'un #{type} doit s'ouvrir sans session"
      sign_in_as @user
      post switch_hub_path(@hub)
    end
  end

  test "un type que le rendu public ne sait pas lire ne propose pas le partage" do
    upload = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                                recordable: Upload.new, title: "plan.png")
    upload.recordable.file.attach(io: File.open(Rails.root.join("test/fixtures/files/avatar.png")),
                                  filename: "avatar.png", content_type: "image/png")
    assert_not_includes Public::RecordingsController::VIEWABLE_TYPES, "Upload"

    get upload_path(upload, ancienne: 1)
    assert_response :success
    assert_select "[data-testid='public-link-control']", 0,
                  "offrir le partage ici enverrait un lien qui répond 404 chez le destinataire"
    assert_select "[data-testid='send-to-someone']", 0
  end

  # ── Le refus doit être une page, pas un 404 nu : le destinataire ne pouvait
  # pas distinguer « ce lien a été retiré » d'une application en panne.

  test "un lien révoqué rend une page de refus explicite, sans erreur serveur" do
    link = share!(document!)
    patch public_link_path(link), params: { active: "0" }
    sign_out

    get public_recording_path(link.token)
    assert_response :not_found
    assert_select "[data-testid='public-unavailable']", 1
    assert_select "h1", text: "Ce lien n'est plus disponible"
    assert_match(/Demande un nouveau lien/, response.body)
  end

  test "un jeton inconnu rend la même page, sans révéler qu'un jeton a existé" do
    revoked = share!(document!)
    patch public_link_path(revoked), params: { active: "0" }
    sign_out

    get public_recording_path(revoked.token)
    revoked_body = response.body
    get public_recording_path("jeton-qui-n-a-jamais-existe")
    assert_response :not_found
    assert_equal revoked_body, response.body,
                 "un refus qui varie selon le motif dirait au visiteur qu'un jeton a existé"
  end

  test "une chose mise à la corbeille cesse d'être publique, avec la même page" do
    document = document!
    link = share!(document)
    patch trash_recording_path(document)
    sign_out

    get public_recording_path(link.token)
    assert_response :not_found
    assert_select "[data-testid='public-unavailable']", 1
  end

  # ── L'entrée de partage doit aussi vivre dans le ··· , comme chez Basecamp.

  test "le ··· d'une page de détail mène au partage" do
    # Session Academy : la page v1 d'un document d'un projet ordinaire est celle de l'app React (#294), dont
    # l'entrée de partage est `shareable` des gestes de l'élément (test ci-dessus).
    session = session_academy!(hub: @hub, user: @user)
    coffre = session.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    document = Recording.compose!(bucket: session, creator: @user, parent: coffre,
                                  recordable: Document.new, title: "Charte")

    get document_path(document)
    assert_response :success
    entry = css_select("[data-testid='send-to-someone']").first
    assert entry.present?, "le ··· doit porter l'entrée de partage"
    assert_equal "#public-link", entry["href"]
    assert_select "#public-link", 1, "l'ancre du ··· doit exister sur la page"
  end

  # ── Isolation : un jeton ne devient jamais une clé sur un autre hub.

  test "le jeton d'un autre hub reste introuvable depuis celui-ci" do
    other_hub = hubs(:catalunya)
    post switch_hub_path(other_hub)
    other_project = Project.create!(hub: other_hub, name: "Cercle CA", kind: "circle", creator: @user)
    other_project.project_memberships.create!(user: @user)
    other_vault = other_project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    foreign = Recording.compose!(bucket: other_project, creator: @user, parent: other_vault,
                                 recordable: Document.new, title: "Secret du hub B")

    post switch_hub_path(@hub)
    assert_no_difference -> { PublicLink.count } do
      post public_links_path, params: { recording_id: foreign.id }
    end
    assert_response :not_found
  end

  private
    def document!(title: "Charte", body: "<div>Les règles du cercle</div>")
      post vault_documents_path(@vault), params: { document: { title: title, body: body } }
      Recording.where(recordable_type: "Document").order(:created_at).last
    end

    def message!
      board = @project.tools.find_by(kind: "message_board")&.root_recording ||
              @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
      post message_board_messages_path(board),
           params: { message: { title: "Bonjour", category: "Annonce", body: "<div>Salut</div>" } }
      Recording.where(recordable_type: "Message").order(:created_at).last
    end

    def recording_of(type)
      case type
      when "Document" then document!
      when "Message" then message!
      when "ScheduleEntry" then event_with_minutes!
      end
    end

    def detail_path_for(recording)
      case recording.recordable_type
      when "Document" then document_path(recording)
      when "ScheduleEntry" then schedule_entry_path(recording)
      end
    end

    # Un événement ordinaire au compte rendu écrit à la main (2026-11-27).
    def event_with_minutes!(minutes: "<p>On plante en mars.</p>")
      schedule = @project.tools.find_by(kind: "schedule")&.root_recording ||
                 @project.install_tool!(kind: "schedule", name: "Agenda", creator: @user).root_recording
      Recording.compose!(bucket: @project, creator: @user, parent: schedule,
        recordable: ScheduleEntry.new(starts_at: 2.days.ago.change(hour: 9), ends_at: 2.days.ago.change(hour: 11),
                                      meeting_mode: false, minutes: minutes),
        title: "Réunion avec la commune")
    end

    def share!(recording, include_comments: false)
      post public_links_path,
           params: { recording_id: recording.id, include_comments: include_comments ? "1" : "0" }
      recording.reload.public_link
    end
end
