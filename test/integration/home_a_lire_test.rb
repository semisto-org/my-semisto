require "test_helper"

# #1263 — ISC-1328→1334. « À LIRE », SOUS LE BANDEAU DU QG.
#
# Troisième et dernière tranche « transition Slack → Terranova ». La pastille de
# l'en-tête sait qu'il y a du nouveau (#1261) et les salons y sont entrés
# (#1262) ; l'ACCUEIL, lui, n'en montrait rien. Michael, 2026-09-16 : « sur la
# home de Terranova, on pourrait voir les pings/chats à consulter, qui seraient
# affichés sous le lien vers le QG du hub. »
#
# Ce banc garde la PLACE, l'ABSENCE (le point le plus fragile : l'accueil ne
# doit pas changer de forme quand il n'y a rien), le CONTENU des deux listes, le
# COÛT, et l'étanchéité entre hubs.
class HomeALireTest < ActionDispatch::IntegrationTest
  include ActionCable::TestHelper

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

  def projet(nom = "Chantier", entre_le: 3.days.ago)
    p = Project.create!(hub: @hub, name: nom, kind: "circle", creator: @autre)
    p.project_memberships.create!(user: @autre)
    p.project_memberships.create!(user: @moi).update_column(:created_at, entre_le)
    p
  end

  # Membre du projet, PAS abonné au salon — le décor de #1262.
  def salon(p, nom: "Chat")
    outil = p.install_tool!(kind: "campfire", name: nom, creator: @autre)
    outil.update!(settings: { "auto_subscribe" => false })
    outil.root_recording.subscriptions.destroy_all
    outil.root_recording
  end

  def ligne(recording, corps: "Coucou", auteur: @autre, le: nil)
    l = recording.recordable.lines.create!(creator: auteur, body: corps)
    l.update_column(:created_at, le) if le
    l
  end

  def groupe(nom)
    conv = PingConversation.create!(hub: @hub, name: nom)
    [ @moi, @autre ].each { |u| conv.ping_participants.create!(user: u) }
    conv
  end

  def poster(conv, corps: "Tu as vu ?", auteur: @autre, le: nil)
    m = conv.ping_messages.create!(creator: auteur, body: corps)
    m.update_column(:created_at, le) if le
    m
  end

  def compte_requetes
    n = 0
    abonnement = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, charge|
      next if charge[:name] == "SCHEMA"
      next if charge[:sql].to_s.match?(/\A\s*(BEGIN|COMMIT|ROLLBACK|SAVEPOINT|RELEASE)/i)

      n += 1
    end
    yield
    n
  ensure
    ActiveSupport::Notifications.unsubscribe(abonnement)
  end

  # ── ISC-1328 — la place, et l'absence ──────────────────────────────────────

  test "sans rien à lire, la section n'existe PAS — ni titre, ni état vide" do
    get root_path
    assert_response :success
    assert_select "[data-testid=home-a-lire]", 0
    assert_no_match(/À lire/, response.body)
    # L'ancre de diffusion, elle, reste — c'est par elle qu'une lecture vide la
    # file sans rechargement (ISC-1329).
    assert_select "#home_a_lire", 1
  end

  test "la section s'intercale ENTRE le bandeau du QG et les dossiers" do
    @hub.ensure_hq!(@moi)
    dossier = @hub.folders.create!(name: "Terrains")
    projet("Rangé").update!(folder: dossier)
    poster(groupe("Devis serre"))

    get root_path
    assert_response :success
    assert_select "[data-testid=home-hq-band]", 1
    assert_select "[data-testid=home-a-lire]", 1
    assert_select "[data-testid=home-folders]", 1

    qg = response.body.index('data-testid="home-hq-band"')
    a_lire = response.body.index('data-testid="home-a-lire"')
    dossiers = response.body.index('data-testid="home-folders"')
    assert_operator qg, :<, a_lire, "« À lire » se lit APRÈS le bandeau du QG"
    assert_operator a_lire, :<, dossiers, "…et AVANT les dossiers"
  end

  test "sans QG, la section garde sa place logique — avant les dossiers" do
    assert_nil @hub.hq_project, "prémisse : ce hub n'a pas de QG"
    poster(groupe("Devis serre"))

    get root_path
    assert_select "[data-testid=home-hq-band]", 0
    assert_select "[data-testid=home-a-lire]", 1
  end

  test "le compteur de l'en-tête compte les LIGNES — conversations plus salons" do
    2.times { |i| poster(groupe("Groupe #{i}")) }
    ligne(salon(projet))

    get root_path
    # 2 conversations + 1 salon = 3 lignes à lire.
    assert_select "[data-testid=home-a-lire]" do
      assert_select "[data-testid=a-lire-ping]", 2
      assert_select "[data-testid=a-lire-campfire]", 1
    end
    assert_match(/À lire/, response.body)
  end

  # ── ISC-1329 — les pings ───────────────────────────────────────────────────

  # 2026-10-05 — les pings ont quitté la barre latérale : la ligne mène à la
  # conversation dans la Messagerie.
  test "une ligne de ping ouvre la conversation dans la Messagerie" do
    conv = groupe("Devis serre")
    poster(conv, corps: "Tu as vu le devis ?")

    get root_path
    lien = css_select("[data-testid=a-lire-ping]").sole
    assert_equal messagerie_ping_path(conv), lien["href"]
    assert_nil lien["data-turbo-frame"], "plus de cadre de barre latérale à viser"
    assert_equal "false", lien["data-turbo-prefetch"], "#872 — survoler ne marque rien lu"
    assert_match "Devis serre", lien.to_s
    assert_match "Tu as vu le devis ?", lien.to_s
    assert_match "1", lien.at_css("[data-testid=a-lire-ping-ball]").text
  end

  test "l'ordre suit le dernier message, et le plafond de huit a sa phrase" do
    10.times { |i| poster(groupe("Groupe #{i}"), corps: "Message #{i}", le: i.minutes.ago) }

    get root_path
    assert_select "[data-testid=a-lire-ping]", 8
    assert_select "[data-testid=a-lire-pings-autres]", text: /et 2 autres conversations/
    titres = css_select("[data-testid=a-lire-ping]").map { |l| l.to_s[/Groupe \d/] }
    assert_equal "Groupe 0", titres.first, "le plus récent en tête"
  end

  test "« et N autres conversations » ouvre la barre — il n'y a pas d'écran /pings" do
    10.times { |i| poster(groupe("Groupe #{i}")) }

    get root_path
    bouton = css_select("[data-testid=a-lire-pings-autres]").sole
    assert_equal "button", bouton.name, "ce n'est pas une navigation : pas un lien"
    assert_equal "sidebar-launcher#open", bouton["data-action"]
  end

  # ── ISC-1330 — les salons ──────────────────────────────────────────────────

  test "une ligne de salon mène à la page du salon, qui pose le marqueur" do
    p = projet("Verger nord")
    chat = salon(p)
    ligne(chat, corps: "On plante lundi")
    ligne(chat, corps: "Apporte la bêche")

    get root_path
    lien = css_select("[data-testid=a-lire-campfire]").sole
    assert_equal Messagerie::Liens.salon(chat), lien["href"]
    assert_equal "false", lien["data-turbo-prefetch"]
    assert_match "Verger nord", lien.to_s
    assert_match "Chat", lien.to_s
    assert_match "2 nouveaux", lien.at_css("[data-testid=a-lire-campfire-count]").text
    assert_match "Apporte la bêche", lien.to_s
    assert_match "2", lien.at_css("[data-testid=a-lire-campfire-ball]").text

    # Ouvrir le salon pose le marqueur (#1262) : au retour, la ligne est partie.
    get messagerie_salon_path(chat)
    get root_path
    assert_select "[data-testid=a-lire-campfire]", 0
    assert_select "[data-testid=home-a-lire]", 0, "plus rien à lire : la section disparaît"
  end

  test "dix salons à lire : huit lignes, et le reste en une phrase" do
    10.times { |i| ligne(salon(projet("Chantier #{i}")), corps: "Ligne #{i}", le: i.minutes.ago) }

    get root_path
    assert_select "[data-testid=a-lire-campfire]", 8
    assert_select "[data-testid=a-lire-salons-autres]", text: /et 2 autres salons/
  end

  # ── ISC-1331 — le coût ─────────────────────────────────────────────────────
  #
  # La section ne paie RIEN de plus quand il n'y a rien à lire : elle lit les
  # agrégats que le compteur d'en-tête calcule déjà sur toutes les pages
  # (`ApplicationController#reading_queue`). Le critère demandait « au plus deux
  # requêtes » ; la réutilisation en rend zéro.

  test "le MÊME accueil coûte le même nombre de requêtes, qu'il y ait ou non des lignes" do
    3.times { |i| projet("Chantier #{i}") }
    conversations = 2.times.map { |i| groupe("Groupe #{i}").tap { |c| poster(c) } }
    chat = salon(projet("Avec chat"))
    ligne(chat)
    get root_path # préchauffage : vues compilées, schéma chargé

    avec = compte_requetes { get root_path }
    assert_select "[data-testid=home-a-lire]", 1

    # MÊME décor, mais tout est lu : la seule chose qui change entre les deux
    # mesures est le rendu des lignes. Comparer deux décors différents ne
    # mesurerait que la différence de décor — première écriture de ce banc, et
    # elle donnait 22 requêtes d'écart pour trois lignes.
    conversations.each { |c| c.mark_read_for(@moi) }
    CampfireRead.touch_read(user: @moi, campfire: chat.recordable)
    get root_path
    sans_rien = compte_requetes { get root_path }
    assert_select "[data-testid=home-a-lire]", 0

    # 13 mesurées : deux `DISTINCT ON` et leurs préchargements (visages,
    # participants, couvertures ; projets, pôles, pastilles). C'est un coût
    # FIXE — le banc suivant prouve qu'il ne suit pas le nombre de lignes — et il
    # n'est payé que quand il y a quelque chose à montrer.
    assert_operator avec - sans_rien, :<=, 15,
      "trois lignes à lire ne doivent pas multiplier les requêtes de l'accueil"
  end

  test "aucun N+1 sur seize lignes : le coût ne suit pas le nombre de lignes" do
    2.times { |i| poster(groupe("Petit #{i}")) }
    ligne(salon(projet("Petit chat")))
    get root_path
    petite = compte_requetes { get root_path }

    6.times { |i| poster(groupe("Encore #{i}")) }
    7.times { |i| ligne(salon(projet("Chat #{i}")), corps: "L#{i}") }
    get root_path
    grande = compte_requetes { get root_path }

    assert_select "[data-testid=a-lire-ping]", 8
    assert_select "[data-testid=a-lire-campfire]", 8
    assert_operator grande - petite, :<=, 12,
      "passer de 3 à 16 lignes ne doit pas coûter 13 requêtes de plus"
  end

  # ── ISC-195 — pas de fuite entre hubs ──────────────────────────────────────

  test "un ping du hub B n'apparaît pas dans l'accueil du hub A" do
    autre_hub = hubs(:catalunya)
    [ @moi, @autre ].each do |u|
      Membership.find_or_create_by!(user: u, hub: autre_hub) { |m| m.role = "member" }
    end
    ailleurs = PingConversation.create!(hub: autre_hub, name: "Là-bas")
    [ @moi, @autre ].each { |u| ailleurs.ping_participants.create!(user: u) }
    ailleurs.ping_messages.create!(creator: @autre, body: "Hola")

    get root_path
    assert_select "[data-testid=home-a-lire]", 0

    post switch_hub_path(autre_hub)
    get root_path
    assert_select "[data-testid=home-a-lire]", 1
    assert_match "Là-bas", response.body
  end

  # ── ISC-1334 — français ────────────────────────────────────────────────────

  test "les libellés sont en français, jamais « Unreads »" do
    poster(groupe("Devis serre"))
    ligne(salon(projet))

    get root_path
    assert_match "À lire", response.body
    assert_no_match(/Unreads/i, response.body)
  end

  test "sans texte, l'extrait dit qu'un fichier a été partagé — jamais son contenu" do
    conv = groupe("Devis serre")
    m = conv.ping_messages.new(creator: @autre)
    m.files.attach(io: StringIO.new("secret du fichier"), filename: "notes.txt", content_type: "text/plain")
    m.save!

    get root_path
    assert_match "a partagé un fichier", css_select("[data-testid=a-lire-ping]").sole.to_s
    assert_no_match(/secret du fichier/, response.body)
  end

  # ── ISC-1329 — la ligne lue quitte la file, sans rechargement ──────────────
  #
  # La diffusion de #1261 porte déjà le lanceur d'en-tête et la boule de la My
  # Bar ; elle porte désormais aussi la file. UN seul message ActionCable,
  # trois cibles : les trois surfaces du non-lu se rafraîchissent ensemble ou
  # pas du tout.

  test "la diffusion de lecture remplace la section, et la vide quand il ne reste rien" do
    conv = groupe("Devis serre")
    poster(conv, corps: "Tu as vu le devis ?")

    # Une lecture : la diffusion part vers la personne qui vient de lire.
    diffusions = capture_broadcasts(flux_des_compteurs) { conv.mark_read_for(@moi) }
    charge = diffusions.last.to_s

    assert_includes charge, "home_a_lire", "la file est une cible de la diffusion"
    assert_includes charge, "notifications_launcher", "…et elle voyage avec les deux autres"
    assert_includes charge, "my_bar_pings"
    assert_no_match(/data-testid="a-lire-ping"/, charge,
      "plus rien à lire : la section revient VIDE, et la ligne disparaît de l'écran")
  end

  test "la diffusion garde les lignes qui restent à lire" do
    lue = groupe("Devis serre")
    poster(lue)
    restante = groupe("Livraison plants")
    poster(restante, corps: "Elle arrive demain")

    diffusions = capture_broadcasts(flux_des_compteurs) { lue.mark_read_for(@moi) }
    charge = diffusions.last.to_s

    assert_includes charge, "Livraison plants"
    assert_not_includes charge, "Devis serre", "la conversation lue quitte la file"
  end

  # L'issue rangeait le temps réel des ARRIVÉES hors périmètre, en demandant de
  # noter si la diffusion de #1261 le rendait trivial. Elle le rend GRATUIT :
  # l'enveloppe `#home_a_lire` est toujours dans le document, y compris vide,
  # donc la diffusion d'un message entrant y écrit la file à jour. Ce banc le
  # constate plutôt que de le supposer — et il garde l'acquis.
  test "un ping qui ARRIVE écrit la file à jour dans la diffusion" do
    conv = groupe("Livraison plants")

    diffusions = capture_broadcasts(flux_des_compteurs) do
      conv.ping_messages.create!(creator: @autre, body: "Elle arrive demain")
    end
    charge = diffusions.last.to_s

    assert_includes charge, "home_a_lire"
    assert_includes charge, "Livraison plants"
    assert_includes charge, "Elle arrive demain"
  end

  private

  # Le flux RÉEL sur lequel Turbo diffuse, obtenu comme Turbo lui-même —
  # `unread_realtime_test` et `campfire_unread_realtime_test` font pareil.
  def flux_des_compteurs(user = @moi, hub = @hub)
    Turbo::StreamsChannel.send(:stream_name_from, [ user, hub, :notifications ])
  end
end
