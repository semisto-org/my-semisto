require "test_helper"

# Le Playbook de Semisto (2026-10-24) — chapitres et pages, droits par chapitre,
# brouillons, commentaires qui préviennent les auteurs, corbeille récupérable par
# les admins, historique des versions, « J'ai lu », rappel de révision.
class PlaybookTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:one)  # admin de Wallonie
    @member = users(:two) # membre de Wallonie
    @hub = hubs(:wallonie)
    @hub.ensure_hq!(@admin)
    @chapter = PlaybookChapter.compose!(hub: @hub, creator: @admin, title: "Notre gouvernance")
    @published = PlaybookPage.compose!(@chapter, creator: @admin, title: "Prise de décision",
                                                body: "<p>Nous décidons par consentement.</p>", status: "published")
    @draft = PlaybookPage.compose!(@chapter, creator: @admin, title: "Rôles en chantier", body: "<p>À écrire</p>")
  end

  def sign_in(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  # 2026-12 — les écrans de lecture et d'écriture sont en React (`/app/playbook`,
  # `ApiMyPlaybookTest`, `ApiMyPlaybookEditionTest`) : les adresses v1 y mènent.
  test "les adresses v1 du Playbook mènent à l'app" do
    sign_in @member
    {
      playbook_path => "/app/playbook",
      playbook_corbeille_path => "/app/playbook/trash",
      new_playbook_chapter_path => "/app/playbook/chapters/new",
      playbook_chapter_path(@chapter) => "/app/playbook/chapters/#{@chapter.id}",
      new_playbook_chapter_playbook_page_path(@chapter) => "/app/playbook/chapters/#{@chapter.id}/pages/new",
      playbook_page_path(@published) => "/app/playbook/pages/#{@published.id}",
      historique_playbook_page_path(@published) => "/app/playbook/pages/#{@published.id}/history"
    }.each do |v1, v2|
      get v1
      assert_redirected_to v2
    end
  end

  test "l'entrée Playbook de la barre du cadre mène à l'app" do
    sign_in @admin
    get edit_playbook_page_path(@published, ancienne: 1)
    assert_response :success
    assert_select "a[href='/app/playbook']"
  end

  test "la porte /ouvrir d'une page (recherche, notification) mène à l'app" do
    sign_in @member
    get "/open/recording/#{@published.id}"
    follow_redirect! while response.redirect? && !response.location.to_s.include?("/app/")
    assert_equal "/app/playbook/pages/#{@published.id}", URI(response.location.to_s).path
  end

  test "un membre ne crée ni ne modifie rien sans être co-auteur" do
    sign_in @member
    get edit_playbook_page_path(@published)
    assert_response :forbidden
    patch playbook_page_path(@published), params: { playbook_page: { title: "Pirate" } }
    assert_response :forbidden
    patch trash_recording_path(@published)
    assert_response :forbidden
    assert_equal "active", @published.reload.status
  end

  test "un co-auteur du chapitre ajoute, modifie et supprime ses pages" do
    @chapter.recordable.coauthorships.create!(user: @member, granted_by: @admin)
    sign_in @member

    post playbook_chapter_playbook_pages_path(@chapter),
         params: { playbook_page: { title: "Le pôle Academy", body: "<p>Formations</p>", status: "published" } }
    page = Recording.where(recordable_type: "PlaybookPage").order(:id).last
    assert_redirected_to playbook_page_path(page)
    assert_equal [ @member ], page.recordable.authors.to_a
    assert page.subscribed?(@member)

    patch playbook_page_path(@published), params: { playbook_page: { title: "Prise de décision", body: "<p>Nous décidons ensemble.</p>" } }
    assert_redirected_to playbook_page_path(@published)
    assert_includes @published.recordable.reload.authors, @member

    patch trash_recording_path(page)
    assert_equal "trashed", page.reload.status
    assert_redirected_to playbook_chapter_path(@chapter)
  end

  test "une page supprimée reste dans la corbeille, seul un admin la restaure, et la purge ne l'emporte pas" do
    @published.trash!
    @published.update_columns(trashed_at: 60.days.ago)
    TrashPurgeJob.perform_now
    assert Recording.exists?(@published.id)

    sign_in @member
    patch restore_recording_path(@published)
    assert_response :forbidden

    sign_in @admin
    patch restore_recording_path(@published)
    assert_equal "active", @published.reload.status
  end

  test "un commentaire prévient les auteurs de la page" do
    sign_in @member
    assert_difference -> { Notification.where(recipient: @admin, kind: "comment").count }, 1 do
      post playbook_page_comments_path(@published), params: { comment: { body: "<p>Et le consentement ?</p>" } }
    end
    assert_redirected_to playbook_page_path(@published)
  end

  test "l'admin gère les chapitres et accorde un co-auteur" do
    sign_in @admin
    post playbook_chapters_path, params: { playbook_chapter: { title: "L'essence de Semisto", description: "<p>Qui nous sommes</p>" } }
    chapter = Recording.where(recordable_type: "PlaybookChapter").order(:id).last
    assert_redirected_to playbook_chapter_path(chapter)
    assert_equal 1, chapter.recordable.position

    post playbook_chapter_coauthors_path(chapter), params: { user_id: @member.id }
    assert chapter.recordable.coauthor?(@member)
    delete playbook_chapter_coauthor_path(chapter, @member.id)
    assert_not chapter.recordable.reload.coauthor?(@member)

    patch deplacer_playbook_chapter_path(chapter, direction: "haut")
    assert_equal [ "L'essence de Semisto", "Notre gouvernance" ], Playbook.chapters(@hub).map(&:title)
  end

  test "un membre ne gère pas les chapitres" do
    sign_in @member
    post playbook_chapters_path, params: { playbook_chapter: { title: "Pirate" } }
    assert_redirected_to playbook_path
    assert_equal 1, Playbook.chapters(@hub).count
  end

  test "l'historique garde chaque version et montre ce qui a changé" do
    sign_in @admin
    patch playbook_page_path(@published), params: { playbook_page: { title: "Prise de décision", body: "<p>Nous décidons par consentement éclairé.</p>" } }
    assert_equal 1, @published.recordable.versions.count

    get "/api/v1/my/playbook/pages/#{@published.id}/history"
    assert_response :success
    chunks = JSON.parse(response.body).dig("playbook_history", "versions").sole["chunks"]
    assert(chunks.any? { _1["genre"] == "ajoute" && _1["texte"].include?("éclairé") })
  end

  test "le diff mot à mot" do
    chunks = PlaybookHistory.diff("le chat dort", "le chien dort")
    assert_equal [ [ :egal, "le " ], [ :retire, "chat" ], [ :ajoute, "chien" ], [ :egal, " dort" ] ],
                 chunks.map { |m| [ m.genre, m.texte ] }
  end

  test "une page clé demande « J'ai lu »" do
    @published.recordable.update!(key_page: true)
    sign_in @member
    to_read = -> { get "/api/v1/my/playbook"; JSON.parse(response.body).dig("playbook", "to_read").map { _1["titre"] } }
    assert_equal [ "Prise de décision" ], to_read.call

    post lu_playbook_page_path(@published)
    assert @published.recordable.read_by?(@member)
    assert_equal [], to_read.call
  end

  test "la date de révision rappelle les auteurs, une fois" do
    @published.recordable.update!(review_on: Date.current)
    assert_difference -> { Notification.where(recipient: @admin, kind: "reminder").count }, 1 do
      PlaybookRevisionJob.perform_now
      PlaybookRevisionJob.perform_now
    end
  end

  test "un autre hub ne voit pas ce Playbook" do
    other = hubs(:catalunya)
    other.ensure_hq!(@admin)
    sign_in_as @admin
    post switch_hub_path(other)
    get "/api/v1/my/playbook/pages/#{@published.id}"
    assert_response :not_found
    get edit_playbook_page_path(@published)
    assert_response :not_found
  end

  test "l'API suit les mêmes droits que l'écran" do
    token = ApiToken.create!(user: @member, hub: @hub, name: "test")
    headers = { "Authorization" => "Bearer #{token.raw_token}" }

    get "/api/v1/recordings", headers: headers, params: { type: "PlaybookPage" }
    titles = JSON.parse(response.body)["recordings"].map { |r| r["title"] }
    assert_includes titles, "Prise de décision"
    assert_not_includes titles, "Rôles en chantier"

    get "/api/v1/recordings/#{@draft.id}", headers: headers
    assert_response :forbidden

    post "/api/v1/recordings", headers: headers,
         params: { type: "PlaybookPage", parent_id: @chapter.id, title: "Pirate" }
    assert_response :forbidden
    patch "/api/v1/recordings/#{@published.id}", headers: headers, params: { title: "Pirate" }
    assert_response :forbidden

    @chapter.recordable.coauthorships.create!(user: @member)
    post "/api/v1/recordings", headers: headers,
         params: { type: "PlaybookPage", parent_id: @chapter.id, title: "Le pôle Nursery", body: "<p>Plants</p>", status: "published" }
    assert_response :created
    body = JSON.parse(response.body)["recording"]
    assert_equal "published", body.dig("playbook_page", "status")
    assert_equal [ @member.id ], body.dig("playbook_page", "authors").map { |a| a["id"] }

    patch "/api/v1/recordings/#{@published.id}", headers: headers, params: { body: "<p>Autrement</p>" }
    assert_response :success
    assert_equal 1, @published.recordable.versions.count
  end

  test "un fichier envoyé s'insère dans le corps par son signed-id" do
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("GIF89a"), filename: "semeur.gif", content_type: "image/gif")
    page = PlaybookPage.compose!(@chapter, creator: @admin, title: "Le semeur",
                                            body: %(<p>Avant</p><action-text-attachment signed-id="#{blob.signed_id}" caption="Van Gogh"></action-text-attachment>))
    assert_equal [ blob ], page.recordable.body.body.attachables
    assert_match "Van Gogh", page.recordable.body.to_s
  end

  test "un lien YouTube seul sur sa ligne devient la vidéo, un lien dans une phrase reste un lien" do
    @published.recordable.update!(body: '<p><a href="https://www.youtube.com/watch?v=dQw4w9WgXcQ">Notre film</a></p>' \
                                      '<p>Voir <a href="https://vimeo.com/123456789">cette vidéo</a> aussi.</p>')
    sign_in @member
    get "/api/v1/my/playbook/pages/#{@published.id}"
    body = Nokogiri::HTML5.fragment(JSON.parse(response.body).dig("playbook_page", "body_html"))
    assert body.at_css("iframe[src='https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ']")
    assert_nil body.at_css("iframe[src*=vimeo]")
    assert body.at_css("a[href='https://vimeo.com/123456789']")
  end
end
