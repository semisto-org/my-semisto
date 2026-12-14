require "test_helper"

# ISC-1135/1136 (#1181) — la lentille `/builder` : liste, fiche, dépôt, édition.
#
# Le fil rouge de ce banc : un utilisateur ORDINAIRE (ni admin de hub, ni
# bâtisseur) doit pouvoir tout faire sauf traiter. C'est la promesse de la
# lecture ouverte, et c'est ce qu'un grant mal posé casserait en silence.
class BuilderLensTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:two) # membre simple de la Wallonie
    @hub = hubs(:wallonie)
    @projet = Project.builder
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  # Refonte, étape 1 (2026-10-14) — le Builder est gelé : il s'ouvre toujours
  # sans grant par son adresse, mais la barre ne le propose plus.
  test "la lentille s'ouvre sans grant, et la barre ne la propose plus" do
    get builder_root_path
    assert_response :success
    assert_select "[data-testid=builder-index]"
    assert_select "[data-testid=cadre-builder]", 0
    assert_includes response.body, "Terranova Builder"
  end

  test "déposer une demande : elle naît, abonne son auteur et journalise sa naissance" do
    get new_builder_request_path
    assert_response :success
    # Les quatre types, chacun avec sa ligne d'aide en français.
    BuilderRequest::KINDS.each { |k| assert_select "[data-testid=builder-kind-#{k}]" }
    assert_includes response.body, "Quelque chose ne marche pas"
    assert_includes response.body, "Je ne sais pas comment faire"

    assert_difference -> { BuilderRequest.count }, 1 do
      post builder_requests_path, params: {
        builder_request: { kind: "bug", title: "Le calendrier saute une semaine",
                           body: "<div>Vu ce matin sur mobile.</div>" }
      }
    end

    demande = Recording.where(recordable_type: "BuilderRequest").order(:id).last
    assert_redirected_to builder_request_path(demande)
    follow_redirect!
    assert_includes response.body, "Merci, ta demande est notée."
    assert_includes response.body, "Le calendrier saute une semaine"

    assert_equal @projet.id, demande.bucket_id
    assert demande.subscribed?(@user), "l'auteur suit sa demande : c'est ainsi qu'il saura qu'on lui répond"
    assert demande.events.exists?(action: "created")
  end

  test "le titre est obligatoire : le formulaire revient, il ne perd pas la saisie" do
    assert_no_difference -> { BuilderRequest.count } do
      post builder_requests_path, params: { builder_request: { kind: "idea", title: "", body: "<div>x</div>" } }
    end
    assert_response :unprocessable_content
    assert_select "[data-testid=builder-errors]"
  end

  # ISC-1148/1149 (#1183) — les onglets « Toutes / Mes demandes » de B1 ont laissé
  # la place aux TRIS ; « Mes demandes » est devenu une case de la barre de
  # filtres. Deux contrôles pour le même paramètre `mine` auraient été deux
  # vérités dès qu'un autre filtre était posé. Le COMPORTEMENT testé ici — la
  # liste se rétrécit à ses propres demandes — n'a pas changé d'un iota.
  test "la liste se filtre sur « Mes demandes » et ne montre alors que les siennes" do
    mienne = composer!(creator: @user, titre: "La mienne")
    autre = composer!(creator: users(:one), titre: "Celle d'un autre")

    get builder_requests_path
    assert_response :success
    assert_select "[data-testid=builder-sort-top]"
    assert_select "[data-testid=builder-filter-mine]"
    assert_select "[data-testid=builder-row][data-id=?]", mienne.id.to_s, 1
    assert_select "[data-testid=builder-row][data-id=?]", autre.id.to_s, 1
    assert_select "[data-testid=builder-row] [data-testid=builder-status]", minimum: 2
    assert_select "[data-testid=builder-row-author]", { minimum: 2 }, "chaque ligne nomme son auteur"
    assert_includes response.body, "Nouveau"
    assert_includes response.body, "La mienne"

    get builder_requests_path(mine: 1)
    assert_response :success
    # On lit les LIGNES et pas la page entière : le titre d'une demande peut
    # reparaître ailleurs dans le shell (récents, menu de saut), et une
    # assertion sur `response.body` mesurerait alors autre chose que la liste.
    assert_select "[data-testid=builder-row][data-id=?]", mienne.id.to_s, 1
    assert_select "[data-testid=builder-row][data-id=?]", autre.id.to_s, 0
  end

  test "une demande FUSIONNÉE quitte la liste : c'est l'autre qui porte la discussion" do
    survivante = composer!(creator: @user, titre: "La survivante")
    doublon = composer!(creator: @user, titre: "Le doublon")
    doublon.recordable.update!(status: "merged", merged_into: survivante.recordable)

    get builder_requests_path
    assert_select "[data-testid=builder-row][data-id=?]", survivante.id.to_s, 1
    assert_select "[data-testid=builder-row][data-id=?]", doublon.id.to_s, 0
  end

  test "la fiche est une page de recording standard : barre, favori, boosts, fil" do
    demande = composer!(creator: @user)
    demande.comment!(creator: users(:one), body: "<div>Moi aussi, tiens.</div>")

    get builder_request_path(demande)
    assert_response :success
    assert_select "[data-testid=perma-toolbar]", 1
    assert_select "[data-testid=pt-bookmark]", 1
    assert_select "[data-testid=subscribers-bar]", 1
    assert_select "[data-testid=overflow-panel]", minimum: 1
    assert_select "form[action=?]", builder_request_comments_path(demande)
    assert_includes response.body, "Moi aussi, tiens."
    # Les gestes hérités de la spine pointent bien sur CE recording.
    assert_select "form[action=?]", archive_recording_path(demande)
    assert_select "form[action=?]", trash_recording_path(demande)
  end

  test "commenter, booster et mettre en favori marchent SANS code spécifique" do
    demande = composer!(creator: users(:one))

    assert_difference -> { demande.comments.count }, 1 do
      post builder_request_comments_path(demande), params: { comment: { body: "<div>Pareil ici</div>" } }
    end
    assert_redirected_to builder_request_path(demande)

    post boosts_path(recording_id: demande.id), params: { content: "🙌" }
    assert demande.boosts.exists?(booster: @user)

    post bookmarks_path(recording_id: demande.id)
    assert demande.bookmarked?(@user)
  end

  test "un catalan voit et commente la demande d'un wallon" do
    demande = composer!(creator: @user, titre: "Depuis la Wallonie")
    catalan = User.create!(email_address: "cat@example.com", password: "password", first_name: "Nuria")
    Membership.create!(user: catalan, hub: hubs(:catalunya), role: "member")

    sign_in_as catalan
    post switch_hub_path(hubs(:catalunya))
    get builder_request_path(demande)
    assert_response :success, "la feuille de route d'un produit unique ne se scinde pas par hub"

    assert_difference -> { demande.comments.count }, 1 do
      post builder_request_comments_path(demande), params: { comment: { body: "<div>Ací també</div>" } }
    end
  end

  test "l'auteur édite sa demande tant qu'elle est Nouveau, et plus après" do
    demande = composer!(creator: @user)

    get edit_builder_request_path(demande)
    assert_response :success

    patch builder_request_path(demande), params: { builder_request: { title: "Titre corrigé", body: "<div>mieux</div>" } }
    assert_redirected_to builder_request_path(demande)
    assert_equal "Titre corrigé", demande.reload.title

    demande.recordable.update!(status: "considering")
    get edit_builder_request_path(demande)
    assert_redirected_to builder_request_path(demande)
    patch builder_request_path(demande), params: { builder_request: { title: "Forcé" } }
    assert_equal "Titre corrigé", demande.reload.title, "le PATCH forgé bute au même endroit que le clic"
  end

  test "un tiers n'édite pas la demande d'un autre" do
    demande = composer!(creator: users(:one))

    get edit_builder_request_path(demande)
    assert_redirected_to builder_request_path(demande)

    patch builder_request_path(demande), params: { builder_request: { title: "Détourné" } }
    assert_not_equal "Détourné", demande.reload.title
  end

  test "un bâtisseur édite tout" do
    demande = composer!(creator: users(:one))
    grant!(@user, "builder", hub: @hub)

    patch builder_request_path(demande), params: { builder_request: { title: "Reformulé par un bâtisseur" } }
    assert_equal "Reformulé par un bâtisseur", demande.reload.title
  end

  test "la page du projet builder redirige vers la lentille" do
    admin = users(:one)
    Membership.find_or_create_by!(user: admin, hub: @projet.hub) { |m| m.role = "admin" }
    sign_in_as admin
    post switch_hub_path(@projet.hub)

    get project_path(@projet, ancienne: 1)
    assert_redirected_to builder_root_path
  end

  test "la recherche globale trouve une demande, et « La totale » la nomme" do
    demande = composer!(creator: @user, titre: "Une histoire de vignettes")

    get search_path(ancienne: 1, q: "vignettes")
    assert_response :success
    assert_includes response.body, "Une histoire de vignettes"
    assert_includes response.body, builder_request_path(demande)
  end

  test "une @mention dans un commentaire notifie, et @nova est convocable" do
    demande = composer!(creator: @user)
    nova = User.nova

    # `@nova` sur un recording : le mécanisme existant (`Recording#comment!`)
    # s'applique sans qu'on ait rien écrit ici — ce test prouve qu'il s'applique
    # AUSSI à une demande, ce qui est tout l'intérêt d'un recordable.
    commentaire = demande.comment!(creator: @user, body: "<div>@nova peux-tu regarder ?</div>",
                                   mentioned: [ nova ])

    assert Mention.exists?(mentionable: commentaire, mentioned_user: nova)
    assert Notification.exists?(recipient: nova, recording: demande)
    assert demande.subscribed?(nova), "citée, Nova suit la demande — c'est ce qui la convoque"
  end

  private

  def composer!(creator:, titre: "Une demande", kind: "bug")
    Recording.compose!(bucket: @projet, creator: creator,
                       recordable: BuilderRequest.new(kind: kind), title: titre)
  end
end
