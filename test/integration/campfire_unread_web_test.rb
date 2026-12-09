require "test_helper"

# #1262 — ISC-1320, 1323, 1325, 1327. LES SALONS ENTRENT DANS LE NON-LU.
#
# Deuxième tranche « transition Slack → Terranova ». #1261 a fait compter les
# pings ; les salons, eux, restaient inaudibles pour qui vient de Slack — une
# ligne ne prévenait que les ABONNÉS du salon, si bien qu'un membre du projet
# non abonné n'avait ni notification, ni point, ni compteur.
#
# Ce banc garde les surfaces : la pose du marqueur par le serveur (et son refus
# sur un préchargement), la route de re-pose, le compteur unifié à trois
# composantes, le point « nouveau » de la tuile Chat et des cartes de l'accueil.
class CampfireUnreadWebTest < ActionDispatch::IntegrationTest
  PREFETCH = { "X-Sec-Purpose" => "prefetch" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    @autre = users(:two)
    [ @moi, @autre ].each do |u|
      Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" }
    end
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  def projet(nom = "Chantier", entre_le: 2.days.ago)
    p = Project.create!(hub: @hub, name: nom, kind: "circle", creator: @autre)
    p.project_memberships.create!(user: @autre)
    pm = p.project_memberships.create!(user: @moi)
    pm.update_column(:created_at, entre_le)
    p
  end

  # `auto_subscribe: false` par défaut, et c'est LE décor de l'issue : un membre
  # du projet qui n'est PAS abonné au salon. Sans ce réglage, la première ligne
  # d'un salon endormi réveille tout le projet (#795) et crée une `Notification`
  # — le lanceur s'allumerait alors pour la composante `notifications`, et le
  # banc ne prouverait plus rien de la composante `chats`.
  def salon(p, nom: "Chat", abonnement_auto: false)
    outil = p.install_tool!(kind: "campfire", name: nom, creator: @autre)
    outil.update!(settings: { "auto_subscribe" => abonnement_auto })
    # `install_tool!` abonne d'office les membres du projet AVANT qu'on puisse
    # poser le réglage (#795) : on défait l'abonnement pour retrouver le décor
    # de l'issue — être membre du projet sans suivre le salon.
    outil.root_recording.subscriptions.destroy_all unless abonnement_auto
    outil.root_recording
  end

  def ligne(recording, corps: "Coucou", auteur: @autre)
    recording.recordable.lines.create!(creator: auteur, body: corps)
  end

  # ── ISC-1320 — la pose du marqueur ─────────────────────────────────────────

  test "ouvrir le salon pose le marqueur « lu »" do
    chat = salon(projet)
    ligne(chat)

    assert_difference -> { CampfireRead.where(user: @moi).count }, 1 do
      get messagerie_salon_path(chat)
    end
    assert_response :success
    assert_equal 0, Campfire.total_unread_for(@moi, @hub)
  end

  # #872 — Turbo 8 précharge au survol. Un GET qui mute est le défaut ; survoler
  # un lien de salon ne doit RIEN marquer lu.
  test "un PRÉCHARGEMENT ne marque rien lu" do
    chat = salon(projet)
    ligne(chat)

    assert_no_difference -> { CampfireRead.where(user: @moi).count } do
      get messagerie_salon_path(chat), headers: PREFETCH
    end
    assert_equal 1, Campfire.total_unread_for(@moi, @hub),
      "survoler un lien ne lit rien — le non-lu doit être intact"
  end

  test "l'aperçu de la tuile Chat sur la page projet ne marque PAS lu" do
    p = projet
    chat = salon(p)
    ligne(chat)

    assert_no_difference -> { CampfireRead.where(user: @moi).count } do
      get project_path(p)
    end
    assert_equal 1, Campfire.total_unread_for(@moi, @hub), "on n'a pas ouvert le salon"
  end

  test "le PATCH de re-pose marque lu et ne rend aucun corps" do
    chat = salon(projet)
    ligne(chat)

    patch read_campfire_path(chat)
    assert_response :no_content
    assert_equal 0, Campfire.total_unread_for(@moi, @hub)
  end

  test "le PATCH de re-pose refuse un salon qu'on ne peut pas ouvrir" do
    ailleurs = hubs(:catalunya)
    Membership.find_or_create_by!(user: @autre, hub: ailleurs) { |m| m.role = "member" }
    p = Project.create!(hub: ailleurs, name: "Chez eux", kind: "circle", creator: @autre)
    p.project_memberships.create!(user: @autre)
    chat = Current.set(user: @autre) { salon(p) }

    # Un salon d'un hub dont je ne suis pas membre n'a pas de marqueur à poser.
    assert_no_difference -> { CampfireRead.count } do
      patch read_campfire_path(chat)
    end
    assert_response :not_found
  end

  # 2026-11-02 : les salons n'allument PLUS la cloche (Michael : « La
  # petite boule rouge sur "Messagerie" est suffisante. ») ─────────────────────

  test "zéro notification, zéro ping, une ligne de salon : la cloche reste éteinte" do
    chat = salon(projet)
    ligne(chat)

    get root_path
    assert_select "[data-testid=notif-launcher-dot]", 0, "un chat seul n'allume plus la cloche"
    assert_select "[data-testid=sidebar-pill-dot]", 0, "…ni la pastille du panneau"
    assert_select "[data-testid=my-bar-pings-badge]", text: "1"
  end

  test "le salon ouvert, le lanceur s'éteint" do
    chat = salon(projet)
    ligne(chat)
    get messagerie_salon_path(chat)

    get root_path
    assert_select "[data-testid=notif-launcher-dot]", 0
  end

  # ISC-1323 disait « pings seuls » : c'était le bouton Pings. Depuis la
  # Messagerie (2026-10-05), il mène aux canaux autant qu'aux messages directs,
  # et Michael a tranché : « si j'ai des messages à lire, afficher une boule
  # rouge » — un salon non lu en est.
  test "la boule de la My Bar compte aussi un chat non lu" do
    chat = salon(projet)
    ligne(chat)

    get root_path
    assert_select "[data-testid=my-bar-pings-badge]", text: "1"
  end

  test "le title du lanceur ne parle plus des messages de salon" do
    chat = salon(projet)
    2.times { |i| ligne(chat, corps: "l#{i}") }

    get root_path
    assert_select "[data-testid=notif-launcher]" do |elements|
      assert_equal I18n.t("my_bar.notifications"), elements.first["title"]
    end
  end

  # ── ISC-1325 — le point « nouveau » sur la tuile et sur les cartes ─────────

  # 2026-10-05 — le Chat a quitté le dock : le compte est porté par le bouton
  # « Chat » de la barre du projet, avec la même mesure.
  test "le bouton Chat du projet porte le compte, rien à zéro" do
    p = projet
    chat = salon(p)

    get project_path(p)
    assert_select "[data-testid=project-chat-unread]", 0, "zéro non-lu : rien du tout"

    3.times { |i| ligne(chat, corps: "l#{i}") }
    get project_path(p)
    assert_select "[data-testid=project-chat-unread][title='3 non lus']", text: "3"

    get messagerie_salon_path(chat)
    get project_path(p)
    assert_select "[data-testid=project-chat-unread]", 0, "ouvert puis revenu : le compte a disparu"
  end

  test "ISC-1327 — le singulier est « 1 non lu », pas « 1 non lus »" do
    p = projet
    ligne(salon(p))

    get project_path(p)
    assert_select "[data-testid=project-chat-unread][title='1 non lu']", text: "1"
  end

  test "la carte projet de l'accueil porte un POINT, sans nombre" do
    p = projet
    chat = salon(p)

    get root_path
    assert_select "[data-testid=card-tool-unread-dot]", 0

    2.times { |i| ligne(chat, corps: "l#{i}") }
    get root_path
    assert_select "[data-testid=card-tool-unread-dot]", 1
    # Sur une icône de 15 px, un chiffre ne se lit pas : le compte exact vit sur
    # la tuile de la page projet, la carte ne porte qu'un point.
    assert_select "[data-testid=card-tool-icon]", text: /2/, count: 0
  end

  # LE COÛT. Dix projets sur l'accueil, et le compte des salons reste UNE
  # requête : c'est la seule chose qui distingue cette fonctionnalité d'un
  # `unread_for?` par carte.
  test "dix projets sur l'accueil : le compte des salons ne coûte qu'UNE requête" do
    10.times { |i| ligne(salon(projet("Projet #{i}"))) }

    n = 0
    abonnement = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, charge|
      next if charge[:name] == "SCHEMA"
      n += 1 if charge[:sql].to_s.include?("GROUP BY") && charge[:sql].to_s.include?("campfire_lines")
    end
    get root_path
    ActiveSupport::Notifications.unsubscribe(abonnement)

    assert_response :success
    assert_select "[data-testid=card-tool-unread-dot]", 10
    assert_equal 2, n,
      "une pour les cartes (`@chat_unread`), une pour le compteur unifié — jamais une par carte"
  end

  # ── ISC-1322 — hub-scopage strict ──────────────────────────────────────────

  test "ISC-195 — un salon non lu dans un AUTRE hub n'allume rien ici" do
    ailleurs = hubs(:catalunya)
    Membership.find_or_create_by!(user: @moi, hub: ailleurs) { |m| m.role = "member" }
    Membership.find_or_create_by!(user: @autre, hub: ailleurs) { |m| m.role = "member" }
    p = Project.create!(hub: ailleurs, name: "Là-bas", kind: "circle", creator: @autre)
    p.project_memberships.create!(user: @autre)
    p.project_memberships.create!(user: @moi).update_column(:created_at, 2.days.ago)
    ligne(Current.set(user: @autre) { salon(p) })

    get root_path
    assert_select "[data-testid=my-bar-pings-badge]", 0, "la Wallonie compte un non-lu de Catalunya"

    post switch_hub_path(ailleurs)
    get root_path
    assert_equal "1", css_select("[data-testid=my-bar-pings-badge]").sole.text, "prémisse : le non-lu existe bien, ailleurs"
  end
end
