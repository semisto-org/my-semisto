require "test_helper"

# ISC-1147→1153 (#1183) — RÉAGIR ET TRIER, PAR L'ÉCRAN.
#
# Le fil rouge : un membre ORDINAIRE vote, trie, filtre et lit ; un BÂTISSEUR
# étiquette, note et fusionne. Ce que ce banc mesure vraiment, c'est la
# frontière entre les deux — et qu'aucun paramètre d'URL ne la franchit.
class BuilderTriageWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:two) # membre simple de la Wallonie
    @hub = hubs(:wallonie)
    @projet = Project.builder
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  # ── ISC-1147 — voter par l'écran ───────────────────────────────────────────

  test "voter et dévoter : Turbo Stream, compteur, abonnement" do
    demande = composer!(creator: users(:one), titre: "Le calendrier saute")

    assert_difference -> { BuilderVote.count }, 1 do
      post builder_request_vote_path(demande), as: :turbo_stream
    end
    assert_response :success
    assert_includes response.body, "builder-vote-#{demande.id}"
    # ISC-1228 (#1239) — le bouton que RENVOIE le Turbo Stream porte déjà le bon
    # mot : c'est lui qui remplace la ligne et la fiche, pas un rechargement.
    assert_includes response.body, "Moi aussi ✓"
    assert_equal 1, demande.recordable.reload.votes_count
    assert demande.subscribed?(@user)

    assert_difference -> { BuilderVote.count }, -1 do
      delete builder_request_vote_path(demande), as: :turbo_stream
    end
    assert_response :success
    assert_equal 0, demande.recordable.reload.votes_count
    assert demande.subscribed?(@user), "le retrait de la voix garde l'abonnement"
  end

  test "l'auteur n'a pas de bouton, et un POST forgé bute au même endroit" do
    mienne = composer!(creator: @user, titre: "La mienne")

    get builder_request_path(mienne)
    assert_response :success
    assert_select "[data-testid=builder-vote]", 0, "on ne vote pas sa propre demande"

    assert_no_difference -> { BuilderVote.count } do
      post builder_request_vote_path(mienne), as: :turbo_stream
    end
    assert_response :forbidden
  end

  test "le bouton dit son état, et la fiche dit combien de gens sont derrière" do
    demande = composer!(creator: users(:one))

    get builder_request_path(demande)
    assert_select "[data-testid=builder-vote][data-state=off]", 1
    assert_select "[data-testid=builder-vote][data-state=off] span", text: "Moi aussi"
    assert_select "[data-testid=builder-vote-count]", text: /Personne encore/

    demande.recordable.vote!(@user)
    get builder_request_path(demande)
    assert_select "[data-testid=builder-vote][data-state=on]", 1
    # ISC-1228 (#1239) — L'ÉTAT ACTIF GARDE LE MOT DU GESTE : « Moi aussi ✓ »,
    # la coche en plus et rien d'autre. Le libellé est lu SUR LA PAGE et non
    # dans les locales — c'est le rendu qui ment, jamais le YAML.
    assert_select "[data-testid=builder-vote][data-state=on] span", text: "Moi aussi ✓"
    assert_select "[data-testid=builder-vote-count]", text: /1 personne a aussi besoin de ça/
  end

  # ── ISC-1148 — les trois tris ──────────────────────────────────────────────

  test "Top, Récent et Tendance rendent trois ordres différents" do
    ancienne = composer!(creator: users(:one), titre: "L'ancienne très soutenue")
    recente = composer!(creator: users(:one), titre: "La récente qui monte")
    neuve = composer!(creator: users(:one), titre: "La toute neuve sans voix")

    ancienne.update_columns(created_at: 90.days.ago)
    recente.update_columns(created_at: 20.days.ago)
    neuve.update_columns(created_at: 1.hour.ago)

    voter!(ancienne, 5, il_y_a: 60.days)
    voter!(recente, 2, il_y_a: 2.days)

    assert_equal [ ancienne.id, recente.id, neuve.id ], ids_de(builder_requests_path),
      "Top : le plus de voix d'abord (5 · 2 · 0)"
    assert_equal [ neuve.id, recente.id, ancienne.id ], ids_de(builder_requests_path(sort: "recent")),
      "Récent : la plus jeune d'abord"
    assert_equal [ recente.id, ancienne.id, neuve.id ], ids_de(builder_requests_path(sort: "trending")),
      "Tendance : les voix des 7 derniers jours d'abord, les anciennes ne comptent plus"
  end

  test "les onglets de tri portent l'URL et marquent l'actif" do
    get builder_requests_path(sort: "trending")
    assert_response :success
    assert_select "[data-testid=builder-sort-trending][aria-current=page]", 1
    assert_select "[data-testid=builder-sort-top][aria-current=page]", 0
  end

  test "le tri survit à un filtre, et le filtre au tri" do
    composer!(creator: users(:one), kind: "idea", titre: "Une idée")
    get builder_requests_path(sort: "recent", kind: "idea")
    assert_response :success
    assert_select "[data-testid=builder-sort-recent][aria-current=page]", 1
    # La croix d'une pastille garde le tri : sans ça, retirer un filtre
    # remettrait discrètement l'ordre à « Top ».
    assert_select "[data-testid=builder-active-filter-remove][href*=?]", "sort=recent"
  end

  # ── ISC-1149 — les filtres ─────────────────────────────────────────────────

  test "chaque filtre, seul" do
    bug = composer!(creator: users(:one), kind: "bug", titre: "Un bug")
    idee = composer!(creator: users(:one), kind: "idea", titre: "Une idée")
    mienne = composer!(creator: @user, titre: "La mienne")
    suivie = composer!(creator: users(:one), titre: "La suivie")
    suivie.subscribe!(@user)
    ecranee = composer!(creator: users(:one), titre: "Sur le calendrier", screen: "Calendrier")
    taguee = composer!(creator: users(:one), titre: "L'étiquetée")
    taguee.recordable.tag!("mobile", by: batisseur!)

    assert_equal [ bug.id ], ids_de(builder_requests_path(kind: "bug")) & [ bug.id, idee.id ]
    assert_includes ids_de(builder_requests_path(mine: 1)), mienne.id
    assert_not_includes ids_de(builder_requests_path(mine: 1)), bug.id
    assert_equal [ suivie.id ], ids_de(builder_requests_path(following: 1))
    assert_equal [ ecranee.id ], ids_de(builder_requests_path(screen: "Calendrier"))
    assert_equal [ taguee.id ], ids_de(builder_requests_path(tag: "MOBILE")),
      "un tag se filtre par son NOM, insensible à la casse"
  end

  test "deux filtres se composent, et le compteur dit le résultat" do
    composer!(creator: @user, kind: "bug", titre: "Mon bug")
    idee = composer!(creator: @user, kind: "idea", titre: "Mon idée")
    composer!(creator: users(:one), kind: "idea", titre: "L'idée d'un autre")

    assert_equal [ idee.id ], ids_de(builder_requests_path(mine: 1, kind: "idea"))
    get builder_requests_path(mine: 1, kind: "idea")
    assert_select "[data-testid=builder-count]", text: "1 demande"
    assert_select "[data-testid=builder-active-filter]", 2
  end

  test "fusionnées et refusées sont exclues par défaut, et reviennent quand le statut les nomme" do
    vivante = composer!(creator: users(:one), titre: "La vivante")
    fusionnee = composer!(creator: users(:one), titre: "La fusionnée")
    fusionnee.recordable.update!(status: "merged", merged_into: vivante.recordable)
    refusee = composer!(creator: users(:one), titre: "La refusée")
    refusee.recordable.update!(status: "declined", declined_reason: "Hors périmètre pour l'instant.")

    par_defaut = ids_de(builder_requests_path)
    assert_includes par_defaut, vivante.id
    assert_not_includes par_defaut, fusionnee.id
    assert_not_includes par_defaut, refusee.id

    assert_equal [ fusionnee.id ], ids_de(builder_requests_path(status: "merged"))
    assert_equal [ refusee.id ], ids_de(builder_requests_path(status: "declined"))
  end

  test "« Sans réponse » est IGNORÉ pour un non-bâtisseur, et il ne s'affiche pas" do
    repondue = composer!(creator: users(:one), titre: "Déjà répondue")
    repondue.comment!(creator: batisseur!, body: "<div>On regarde.</div>")
    muette = composer!(creator: users(:one), titre: "Restée muette")

    get builder_requests_path(unanswered: 1)
    assert_response :success
    assert_select "[data-testid=builder-filter-unanswered]", 0, "le triage ne s'affiche qu'à ceux qui répondent"
    ids = ids_de(builder_requests_path(unanswered: 1))
    assert_includes ids, repondue.id, "le paramètre est ignoré, pas refusé : la liste reste juste"
    assert_includes ids, muette.id

    grant!(@user, "builder", hub: @hub)
    assert_equal [ muette.id ], ids_de(builder_requests_path(unanswered: 1))
  end

  test "l'état vide dit quoi faire, selon qu'un filtre est posé ou non" do
    get builder_requests_path
    assert_select "[data-testid=builder-empty]", text: /Rien pour l'instant/

    get builder_requests_path(kind: "idea")
    assert_select "[data-testid=builder-empty]", text: /enlève un filtre/
  end

  # ── ISC-1150 — les étiquettes par l'écran ──────────────────────────────────

  test "la fiche : un bâtisseur pose une étiquette, un autre ne voit que les pastilles" do
    demande = composer!(creator: users(:one))

    get builder_request_path(demande)
    assert_select "[data-testid=builder-tag-input]", 0, "poser une étiquette est un pouvoir de bâtisseur"

    grant!(@user, "builder", hub: @hub)
    get builder_request_path(demande)
    assert_select "[data-testid=builder-tag-input]", 1

    post builder_request_tags_path(demande), params: { names: "mobile" }, as: :turbo_stream
    assert_response :success
    assert_equal [ "mobile" ], demande.recordable.reload.tags.map(&:name)

    get builder_request_path(demande)
    assert_select "[data-testid=builder-tag][href=?]", builder_requests_path(tag: "mobile"), 1

    tag = Tag.find_by(name: "mobile")
    delete builder_request_tag_path(demande, tag), as: :turbo_stream
    assert_response :success
    assert_empty demande.recordable.reload.tags
  end

  test "un non-bâtisseur ne pose pas d'étiquette, même en forgeant la requête" do
    demande = composer!(creator: users(:one))

    post builder_request_tags_path(demande), params: { names: "forcé" }
    assert_redirected_to builder_root_path
    assert_empty demande.recordable.reload.tags
  end

  test "l'écran des étiquettes : compte, renommage, suppression qui détache" do
    demande = composer!(creator: users(:one))
    grant!(@user, "builder", hub: @hub)
    demande.recordable.tag!("mobile", by: batisseur!)
    tag = Tag.find_by(name: "mobile")

    get builder_tags_path
    assert_response :success
    assert_select "[data-testid=builder-tags-row][data-id=?]", tag.id.to_s, 1
    assert_select "[data-testid=builder-tag-usage]", text: "1 demande"

    patch builder_tag_path(tag), params: { name: "Mobile & PWA" }
    assert_redirected_to builder_tags_path
    assert_equal "Mobile & PWA", tag.reload.name

    assert_difference -> { Tag.count }, -1 do
      delete builder_tag_path(tag)
    end
    assert_redirected_to builder_tags_path
    assert demande.reload.persisted?, "supprimer DÉTACHE : la demande ne bouge pas"
    assert_empty demande.recordable.reload.tags
  end

  # ── ISC-1151 — la fusion par l'écran ───────────────────────────────────────

  test "la modale de fusion, le bandeau, et « Aussi demandé via »" do
    doublon = composer!(creator: users(:one), titre: "La doublon")
    maitresse = composer!(creator: users(:one), titre: "La maîtresse")
    grant!(@user, "builder", hub: @hub)

    get new_builder_request_merge_path(doublon)
    assert_response :success
    assert_select "[data-testid=builder-merge-modal]", 1
    assert_select "[data-testid=builder-merge-search]", 1
    assert_select "[data-testid=builder-merge-url]", 1
    assert_select "[data-testid=builder-merge-warning]", text: /définitif/

    post builder_request_merge_path(doublon), params: { into: maitresse.id }
    assert_redirected_to builder_request_path(maitresse)
    assert_equal "merged", doublon.recordable.reload.status

    get builder_request_path(doublon)
    assert_select "[data-testid=builder-merged-banner]", 1
    assert_select "[data-testid=builder-vote]", 0, "une doublon ne se vote plus : elle ne porte plus la discussion"

    get builder_request_path(maitresse)
    assert_select "[data-testid=builder-also-asked-row]", 1
    assert_includes response.body, "La doublon"
  end

  test "la fusion accepte un LIEN collé, et refuse ce qu'elle ne retrouve pas" do
    doublon = composer!(creator: users(:one), titre: "La doublon")
    maitresse = composer!(creator: users(:one), titre: "La maîtresse")
    grant!(@user, "builder", hub: @hub)

    post builder_request_merge_path(doublon),
         params: { url: "https://app.semisto.org#{builder_request_path(maitresse)}" }
    assert_redirected_to builder_request_path(maitresse)
    assert_equal "merged", doublon.recordable.reload.status

    autre = composer!(creator: users(:one), titre: "Une autre")
    post builder_request_merge_path(autre), params: { url: "https://ailleurs.example/rien" }
    assert_redirected_to builder_request_path(autre)
    assert_equal "new", autre.recordable.reload.status
  end

  test "un non-bâtisseur ne fusionne pas, ni par la modale ni par un POST" do
    doublon = composer!(creator: users(:one), titre: "La doublon")
    maitresse = composer!(creator: users(:one), titre: "La maîtresse")

    get new_builder_request_merge_path(doublon)
    assert_redirected_to builder_root_path

    post builder_request_merge_path(doublon), params: { into: maitresse.id }
    assert_redirected_to builder_root_path
    assert_equal "new", doublon.recordable.reload.status
  end

  # ── ISC-1152 — les notes internes ──────────────────────────────────────────

  test "les notes internes : ABSENTES du DOM pour un non-bâtisseur" do
    demande = composer!(creator: users(:one))
    demande.recordable.update!(builder_notes: "<div>À voir avec Nova.</div>")

    get builder_request_path(demande)
    assert_response :success
    assert_select "[data-testid=builder-notes]", 0
    assert_not_includes response.body, "À voir avec Nova",
      "cacher en CSS n'est pas cacher : le navigateur défait le CSS, pas l'absence"

    patch builder_request_notes_path(demande), params: { builder_request: { builder_notes: "<div>Forcé</div>" } }
    assert_redirected_to builder_root_path
    assert_includes demande.recordable.reload.builder_notes.to_s, "Nova"
  end

  test "les notes internes : un bâtisseur les lit et les écrit au fil de l'eau" do
    demande = composer!(creator: users(:one))
    grant!(@user, "builder", hub: @hub)

    get builder_request_path(demande)
    assert_select "[data-testid=builder-notes]", 1
    assert_select "[data-testid=builder-notes-editor]", 1

    patch builder_request_notes_path(demande),
          params: { builder_request: { builder_notes: "<div>Doublon probable de #12.</div>" } },
          as: :turbo_stream
    assert_response :success
    assert_includes demande.recordable.reload.builder_notes.to_s, "Doublon probable"
  end

  # ── ISC-1153 — l'habit ─────────────────────────────────────────────────────

  test "la ligne de liste porte tout ce qui permet de décider sans ouvrir" do
    demande = composer!(creator: users(:one), titre: "Le calendrier saute une semaine", screen: "Calendrier")
    demande.recordable.update!(body: "<div>Vu ce matin sur mobile, la semaine 34 manque.</div>")
    demande.recordable.tag!("mobile", by: batisseur!)
    demande.comment!(creator: users(:one), body: "<div>Pareil ici.</div>")

    get builder_requests_path
    assert_response :success
    ligne = "[data-testid=builder-row][data-id=#{demande.id}]"
    assert_select "#{ligne} [data-testid=builder-kind]", 1
    assert_select "#{ligne} [data-testid=builder-row-excerpt]", text: /la semaine 34 manque/
    assert_select "#{ligne} [data-testid=builder-vote]", 1
    assert_select "#{ligne} [data-testid=builder-status]", 1
    assert_select "#{ligne} [data-testid=builder-row-comments]", 1
    assert_select "#{ligne} [data-testid=builder-tag]", 1
    assert_select "#{ligne} [data-testid=builder-row-screen]", 1
    assert_select "#{ligne} [data-testid=builder-row-author]", 1
  end

  test "la fiche porte ses blocs : Soutiens, Tags, Contexte" do
    demande = composer!(creator: users(:one))
    demande.recordable.vote!(@user)

    get builder_request_path(demande)
    assert_select "[data-testid=builder-support]", 1
    assert_select "[data-testid=builder-voters]", 1, "les visages disent QUI d'autre, pas seulement combien"
    assert_select "[data-testid=builder-tags-section]", 1
    assert_select "[data-testid=builder-context]", 1
  end

  private

  # `screen` est `attr_readonly` (c'est un CONSTAT de capture, ISC-1141) : il se
  # pose à la naissance ou pas du tout — `update_columns` le refuse depuis
  # Rails 7.1, et c'est bien ainsi.
  def composer!(creator:, titre: "Une demande", kind: "bug", screen: nil)
    Recording.compose!(bucket: @projet, creator: creator,
                       recordable: BuilderRequest.new(kind: kind, screen: screen), title: titre)
  end

  # Les ids RENDUS par la liste, dans l'ordre où ils sortent — c'est le seul
  # moyen honnête de prouver un tri : lire la page, pas la relation.
  def ids_de(chemin)
    get chemin
    assert_response :success, chemin
    css_select("[data-testid=builder-row]").map { |noeud| noeud["data-id"].to_i }
  end

  def voter!(recording, combien, il_y_a:)
    combien.times do |i|
      user = User.create!(email_address: "votant-#{recording.id}-#{i}@example.com",
                          password: "password", first_name: "Votant#{i}")
      vote = BuilderVote.create!(builder_request: recording.recordable, user: user)
      vote.update_columns(created_at: il_y_a.ago, updated_at: il_y_a.ago)
    end
    recording.recordable.reload
  end

  def batisseur!
    @batisseur ||= User.create!(email_address: "batisseur-web@example.com", password: "password",
                                first_name: "Bea").tap do |user|
      InterfaceGrant.create!(user: user, interface: "builder", hub: nil)
    end
  end
end
