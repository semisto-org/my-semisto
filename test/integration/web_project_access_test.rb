require "test_helper"

# ISC-443 — l'accès projet tient AUSSI côté web.
#
# Découvert le 2026-07-31 en câblant `visible_to` sur l'API (ISC-374) : le même
# trou existait sur toute l'app web, et en pire. Un membre du hub non invité à un
# projet `invite_only` pouvait ouvrir ses documents et ses messages en 200 (titre
# compris), y commenter, booster, s'abonner, mettre en marque-page — et **mettre
# le contenu à la corbeille**. Seul `projects#show` refusait, avec une garde qui
# réécrivait la règle en Ruby pour la troisième fois.
#
# 115 résolutions de recording dans 54 contrôleurs cherchaient avec
# `Recording.in_hub` : « dans ce hub », qui ne dit rien de l'accès au projet.
# Elles passent toutes par `visible_recordings` (ApplicationController).
#
# Ces probes sont négatives : chacune échoue si la garde saute.
#
# ── #1170 (2026-09-11) — LE RENVERSEMENT, ET CE QUE CE BANC GARDE MAINTENANT ──
#
# Décision Michael du 2026-09-09 : « il n'y aurait pas de projet secret dans
# Terranova ». `invite_only` ne gouverne plus que l'ÉCRITURE et l'appartenance —
# la LECTURE s'ouvre à tout membre du hub. Les probes de LECTURE de ce banc
# passent donc de 404 à 200 ; celles d'ÉCRITURE restent des refus, mais en **403**
# (`Project::ReadOnlyAccess`, levée au MODÈLE par `ProjectWriteGuarded`), parce
# qu'un 404 mentirait sur un élément qu'on vient de lire à l'écran. Le BOOKMARK
# devient permis : décision explicite de Michael, la seule écriture tolérée.
class WebProjectAccessTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:one)
    @member = users(:two)   # membre du hub, PAS de ce projet
    @hub = hubs(:wallonie)

    @private = Project.create!(hub: @hub, name: "Dossier sensible", kind: "circle",
                               creator: @admin, access: "invite_only")
    assert_not @private.members.include?(@member), "prémisse : le membre n'est pas invité"

    @vault = Recording.compose!(bucket: @private, creator: @admin, recordable: Vault.new, title: "Coffre")
    @doc = Recording.compose!(bucket: @private, creator: @admin, parent: @vault,
                              recordable: Document.new, title: "Salaires 2026")
    @board = Recording.compose!(bucket: @private, creator: @admin, recordable: MessageBoard.new, title: "Board")
    @message = Recording.compose!(bucket: @private, creator: @admin, parent: @board,
                                  recordable: Message.new, title: "Confidentiel")

    sign_in_as @member
    post switch_hub_path(@hub)
  end

  # ── Lecture ────────────────────────────────────────────────────────────────

  test "a document of an invite_only project IS readable since #1170" do
    get document_path(@doc)
    assert_response :success

    # Dans un coffre posé comme outil du projet, la page est celle de l'app React (#294) : la garde de lecture
    # passe (la redirection ne part qu'APRÈS elle), et `api_my_project_documents_test` prouve que l'API la lit.
    vault = read = nil
    Current.set(user: @admin, hub: @hub) do
      vault = @private.install_tool!(kind: "vault", name: "Docs", creator: @admin).root_recording
      read = Recording.compose!(bucket: @private, creator: @admin, parent: vault, recordable: Document.new, title: "Charte")
    end
    get document_path(read)
    assert_redirected_to "/app/projects/#{@private.id}/documents/document/#{read.id}"
  end

  test "a message of an invite_only project IS readable since #1170" do
    get message_path(@message)
    assert_response :success
  end

  test "its message board is readable too" do
    get message_board_path(@board, ancienne: 1)
    assert_response :success
  end

  # …et la frontière d'écriture, elle, n'a pas bougé d'un iota.
  test "reading does not make it writable" do
    assert_not @private.writable_by?(@member)
  end

  # ── Écriture — c'est là que le trou faisait le plus de dégâts ──────────────

  test "one cannot comment on it" do
    assert_no_difference -> { Recording.where(recordable_type: "Comment").count } do
      post message_comments_path(@message), params: { comment: { body: "j'écris ici" } }
    end
    assert_response :forbidden
  end

  test "one cannot boost it" do
    assert_no_difference -> { Boost.count } do
      post boosts_path, params: { recording_id: @message.id, content: "👀" }
    end
    assert_response :forbidden
  end

  test "one cannot subscribe to it" do
    assert_no_difference -> { Subscription.count } do
      post subscriptions_path, params: { recording_id: @message.id }
    end
    assert_response :forbidden
  end

  # #1170 — LE BOOKMARK CHANGE DE CÔTÉ, et c'est une décision explicite de
  # Michael : « aucune action qui crée des données sur le projet — si ce n'est
  # faire un bookmark, puisque ça c'est OK ». Une trace personnelle posée sur soi
  # n'est pas une écriture sur le projet ; `Bookmark` n'est pas gardé au modèle.
  test "one CAN bookmark it — la seule écriture tolérée" do
    assert_difference -> { Bookmark.count }, 1 do
      post bookmarks_path, params: { recording_id: @message.id }
    end
    assert_response :redirect
  end

  # Le plus grave des gestes trouvés : un non-membre jetait le travail d'autrui.
  test "one cannot put it in the trash" do
    patch trash_recording_path(@message)
    assert_response :forbidden
    assert_equal "active", @message.reload.status
  end

  # ── Ce que l'accès doit continuer d'autoriser ──────────────────────────────

  test "being invited opens reading and writing, as it should" do
    @private.project_memberships.create!(user: @member)

    get message_path(@message)
    assert_response :success

    assert_difference -> { Recording.where(recordable_type: "Comment").count }, 1 do
      post message_comments_path(@message), params: { comment: { body: "maintenant je peux" } }
    end
  end

  test "an all_access project stays open to every member of the hub" do
    open_project = Project.create!(hub: @hub, name: "Ouvert", kind: "circle",
                                   creator: @admin, access: "all_access")
    board = Recording.compose!(bucket: open_project, creator: @admin,
                               recordable: MessageBoard.new, title: "Ouvert")

    get message_board_path(board, ancienne: 1)
    assert_response :success
  end

  test "a hub admin reaches an invite_only project without being a project member" do
    sign_in_as @admin
    post switch_hub_path(@hub)

    get message_path(@message)
    assert_response :success
  end

  # ── Garde-fou structurel : que l'oubli redevienne impossible ───────────────
  #
  # La leçon des 115 occurrences : la règle n'était pas fausse, elle n'était pas
  # APPELÉE. Un test qui ne vérifie que les écrans d'aujourd'hui laisserait le
  # prochain contrôleur rouvrir le trou. Celui-ci lit le code.

  test "no controller resolves a recording through in_hub" do
    offenders = Dir[Rails.root.join("app/controllers/**/*.rb")].filter_map do |path|
      body = File.read(path)
      hits = body.scan(/Recording\.in_hub\([^)]*\)\.find/)
      "#{path.sub(Rails.root.to_s + '/', '')} (#{hits.size})" if hits.any?
    end

    assert_empty offenders,
      "Ces contrôleurs résolvent un recording sans vérifier l'accès projet : " \
      "#{offenders.join(', ')}. Utiliser `visible_recordings` — `in_hub` ne dit " \
      "que « dans ce hub », pas « ouvert à cette personne » (ISC-443)."
  end
end
