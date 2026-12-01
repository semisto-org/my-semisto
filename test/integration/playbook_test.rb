require "test_helper"

# Le Playbook de Semisto (2026-10-24) — chapitres et pages, droits par chapitre,
# brouillons, commentaires qui préviennent les auteurs, corbeille récupérable par
# les admins, historique des versions, « J'ai lu », rappel de révision.
class PlaybookTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:one)  # admin de Wallonie
    @membre = users(:two) # membre de Wallonie
    @hub = hubs(:wallonie)
    @hub.ensure_hq!(@admin)
    @chapitre = PlaybookChapter.compose!(hub: @hub, creator: @admin, title: "Notre gouvernance")
    @publiee = PlaybookPage.compose!(@chapitre, creator: @admin, title: "Prise de décision",
                                                body: "<p>Nous décidons par consentement.</p>", status: "published")
    @brouillon = PlaybookPage.compose!(@chapitre, creator: @admin, title: "Rôles en chantier", body: "<p>À écrire</p>")
  end

  def connecter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  test "l'équipe lit les pages publiées, jamais les brouillons" do
    connecter @membre
    get playbook_path
    assert_response :success
    assert_select "[data-testid=playbook-chapitre]", text: /Notre gouvernance/
    assert_match "Prise de décision", response.body
    assert_no_match "Rôles en chantier", response.body

    get playbook_page_path(@publiee)
    assert_response :success
    assert_select "[data-testid=playbook-auteurs]", text: /#{@admin.display_name}/
    assert_select "[data-testid=playbook-invite-commentaire]"
    assert_select "[data-testid=playbook-modifier]", count: 0

    get playbook_page_path(@brouillon)
    assert_response :not_found
  end

  test "l'entrée Playbook est dans la barre du cadre" do
    connecter @membre
    get playbook_path
    assert_select "a[href='#{playbook_path}']"
  end

  test "un membre ne crée ni ne modifie rien sans être co-auteur" do
    connecter @membre
    get new_playbook_chapter_playbook_page_path(@chapitre)
    assert_response :not_found
    patch playbook_page_path(@publiee), params: { playbook_page: { title: "Pirate" } }
    assert_response :forbidden
    patch trash_recording_path(@publiee)
    assert_response :forbidden
    assert_equal "active", @publiee.reload.status
  end

  test "un co-auteur du chapitre ajoute, modifie et supprime ses pages" do
    @chapitre.recordable.coauthorships.create!(user: @membre, granted_by: @admin)
    connecter @membre

    post playbook_chapter_playbook_pages_path(@chapitre),
         params: { playbook_page: { title: "Le pôle Academy", body: "<p>Formations</p>", status: "published" } }
    page = Recording.where(recordable_type: "PlaybookPage").order(:id).last
    assert_redirected_to playbook_page_path(page)
    assert_equal [ @membre ], page.recordable.authors.to_a
    assert page.subscribed?(@membre)

    patch playbook_page_path(@publiee), params: { playbook_page: { title: "Prise de décision", body: "<p>Nous décidons ensemble.</p>" } }
    assert_redirected_to playbook_page_path(@publiee)
    assert_includes @publiee.recordable.reload.authors, @membre

    patch trash_recording_path(page)
    assert_equal "trashed", page.reload.status
    assert_redirected_to playbook_chapter_path(@chapitre)
  end

  test "une page supprimée reste dans la corbeille, seul un admin la restaure, et la purge ne l'emporte pas" do
    @publiee.trash!
    @publiee.update_columns(trashed_at: 60.days.ago)
    TrashPurgeJob.perform_now
    assert Recording.exists?(@publiee.id)

    connecter @membre
    patch restore_recording_path(@publiee)
    assert_response :forbidden
    get playbook_corbeille_path
    assert_redirected_to playbook_path

    connecter @admin
    get playbook_corbeille_path
    assert_select "[data-testid=playbook-corbeille]", text: /Prise de décision/
    patch restore_recording_path(@publiee)
    assert_equal "active", @publiee.reload.status
  end

  test "un commentaire prévient les auteurs de la page" do
    connecter @membre
    assert_difference -> { Notification.where(recipient: @admin, kind: "comment").count }, 1 do
      post playbook_page_comments_path(@publiee), params: { comment: { body: "<p>Et le consentement ?</p>" } }
    end
    assert_redirected_to playbook_page_path(@publiee)
  end

  test "l'admin gère les chapitres et accorde un co-auteur" do
    connecter @admin
    post playbook_chapters_path, params: { playbook_chapter: { title: "L'essence de Semisto", description: "<p>Qui nous sommes</p>" } }
    chapitre = Recording.where(recordable_type: "PlaybookChapter").order(:id).last
    assert_redirected_to playbook_chapter_path(chapitre)
    assert_equal 1, chapitre.recordable.position

    post playbook_chapter_coauthors_path(chapitre), params: { user_id: @membre.id }
    assert chapitre.recordable.coauthor?(@membre)
    delete playbook_chapter_coauthor_path(chapitre, @membre.id)
    assert_not chapitre.recordable.reload.coauthor?(@membre)

    patch deplacer_playbook_chapter_path(chapitre, sens: "haut")
    assert_equal [ "L'essence de Semisto", "Notre gouvernance" ], Playbook.chapitres(@hub).map(&:title)
  end

  test "un membre ne gère pas les chapitres" do
    connecter @membre
    post playbook_chapters_path, params: { playbook_chapter: { title: "Pirate" } }
    assert_redirected_to playbook_path
    assert_equal 1, Playbook.chapitres(@hub).count
  end

  test "l'historique garde chaque version et montre ce qui a changé" do
    connecter @admin
    patch playbook_page_path(@publiee), params: { playbook_page: { title: "Prise de décision", body: "<p>Nous décidons par consentement éclairé.</p>" } }
    assert_equal 1, @publiee.recordable.versions.count

    get historique_playbook_page_path(@publiee)
    assert_response :success
    assert_select "[data-testid=playbook-historique] ins", text: /éclairé/
  end

  test "le diff mot à mot" do
    morceaux = PlaybookHistorique.diff("le chat dort", "le chien dort")
    assert_equal [ [ :egal, "le " ], [ :retire, "chat" ], [ :ajoute, "chien" ], [ :egal, " dort" ] ],
                 morceaux.map { |m| [ m.genre, m.texte ] }
  end

  test "une page clé demande « J'ai lu »" do
    @publiee.recordable.update!(key_page: true)
    connecter @membre
    get playbook_path
    assert_select "[data-testid=playbook-a-lire]", text: /Prise de décision/

    post lu_playbook_page_path(@publiee)
    assert @publiee.recordable.read_by?(@membre)
    get playbook_path
    assert_select "[data-testid=playbook-a-lire]", count: 0
  end

  test "la date de révision rappelle les auteurs, une fois" do
    @publiee.recordable.update!(review_on: Date.current)
    assert_difference -> { Notification.where(recipient: @admin, kind: "reminder").count }, 1 do
      PlaybookRevisionJob.perform_now
      PlaybookRevisionJob.perform_now
    end
  end

  test "un autre hub ne voit pas ce Playbook" do
    autre = hubs(:catalunya)
    autre.ensure_hq!(@admin)
    sign_in_as @admin
    post switch_hub_path(autre)
    get playbook_page_path(@publiee)
    assert_response :not_found
  end

  test "l'API suit les mêmes droits que l'écran" do
    jeton = ApiToken.create!(user: @membre, hub: @hub, name: "test")
    entetes = { "Authorization" => "Bearer #{jeton.raw_token}" }

    get "/api/v1/recordings", headers: entetes, params: { type: "PlaybookPage" }
    titres = JSON.parse(response.body)["recordings"].map { |r| r["title"] }
    assert_includes titres, "Prise de décision"
    assert_not_includes titres, "Rôles en chantier"

    get "/api/v1/recordings/#{@brouillon.id}", headers: entetes
    assert_response :forbidden

    post "/api/v1/recordings", headers: entetes,
         params: { type: "PlaybookPage", parent_id: @chapitre.id, title: "Pirate" }
    assert_response :forbidden
    patch "/api/v1/recordings/#{@publiee.id}", headers: entetes, params: { title: "Pirate" }
    assert_response :forbidden

    @chapitre.recordable.coauthorships.create!(user: @membre)
    post "/api/v1/recordings", headers: entetes,
         params: { type: "PlaybookPage", parent_id: @chapitre.id, title: "Le pôle Nursery", body: "<p>Plants</p>", status: "published" }
    assert_response :created
    corps = JSON.parse(response.body)["recording"]
    assert_equal "published", corps.dig("playbook_page", "status")
    assert_equal [ @membre.id ], corps.dig("playbook_page", "authors").map { |a| a["id"] }

    patch "/api/v1/recordings/#{@publiee.id}", headers: entetes, params: { body: "<p>Autrement</p>" }
    assert_response :success
    assert_equal 1, @publiee.recordable.versions.count
  end

  test "un fichier envoyé s'insère dans le corps par son signed-id" do
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("GIF89a"), filename: "semeur.gif", content_type: "image/gif")
    page = PlaybookPage.compose!(@chapitre, creator: @admin, title: "Le semeur",
                                            body: %(<p>Avant</p><action-text-attachment signed-id="#{blob.signed_id}" caption="Van Gogh"></action-text-attachment>))
    assert_equal [ blob ], page.recordable.body.body.attachables
    assert_match "Van Gogh", page.recordable.body.to_s
  end

  test "un lien YouTube seul sur sa ligne devient la vidéo, un lien dans une phrase reste un lien" do
    @publiee.recordable.update!(body: '<p><a href="https://www.youtube.com/watch?v=dQw4w9WgXcQ">Notre film</a></p>' \
                                      '<p>Voir <a href="https://vimeo.com/123456789">cette vidéo</a> aussi.</p>')
    connecter @membre
    get playbook_page_path(@publiee)
    assert_select "iframe[src='https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ']"
    assert_select "iframe[src*=vimeo]", count: 0
    assert_select "a[href='https://vimeo.com/123456789']"
  end
end
