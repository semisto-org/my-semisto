require "test_helper"

# La Messagerie — la vue « façon Slack » (demande Michael du 2026-10-05).
#
# Ce que ce banc garde : la colonne (favoris en haut, canaux rangés par dossier,
# messages directs), le panneau qui rend le MÊME salon et le MÊME ping que leurs
# écrans d'outil, le retour dans la Messagerie après un envoi, le bouton Pings
# de la My Bar qui y mène, et les pings sortis de la barre des notifications.
class MessagerieTest < ActionDispatch::IntegrationTest
  include ActionCable::TestHelper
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

  def projet(nom, dossier: nil, favori: false)
    p = Project.create!(hub: @hub, name: nom, kind: "circle", creator: @autre, folder: dossier)
    p.project_memberships.create!(user: @autre)
    pm = p.project_memberships.create!(user: @moi, starred: favori)
    pm.update_column(:created_at, 2.days.ago)
    p
  end

  def salon(p)
    p.tools.find_by(kind: "campfire")&.root_recording || p.install_tool!(kind: "campfire", name: "Chat", creator: @autre).root_recording
  end

  def canaux_affiches = css_select("[data-testid=messagerie-canal]").map { |a| a.text.squish }

  test "la colonne range les favoris en haut, puis les canaux par dossier, puis les messages directs" do
    clients = Folder.create!(hub: @hub, name: "Projets clients", icon: "🌳")
    interne = Folder.create!(hub: @hub, name: "Interne")
    salon(projet("Verger Dupont", dossier: clients))
    salon(projet("Jardin Martin", dossier: clients, favori: true))
    salon(projet("Compta", dossier: interne))
    salon(projet("Sans rangement"))
    PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])

    get messagerie_path
    assert_response :success

    corps = response.body
    favoris = corps.index('data-testid="messagerie-favoris"')
    dossier = corps.index("Projets clients")
    directs = corps.index('data-testid="messagerie-directs"')
    assert favoris && dossier && directs
    assert favoris < dossier, "les favoris passent en premier"
    assert dossier < directs, "les canaux passent avant les messages directs"

    assert_select "[data-testid=messagerie-favoris] [data-testid=messagerie-canal]", text: /Jardin Martin/
    # Un favori n'est PAS répété dans son dossier.
    assert_select "[data-cle=folder_#{clients.id}] [data-testid=messagerie-canal]", count: 1, text: /Verger Dupont/
    assert_select "[data-cle=folder_#{interne.id}] [data-testid=messagerie-canal]", text: /Compta/
    assert_select "[data-cle=sans_dossier] [data-testid=messagerie-canal]", text: /Sans rangement/
    assert_select "[data-testid=messagerie-direct]", text: /#{@autre.display_name}/
  end

  test "un projet dont je ne suis pas membre n'a pas de canal ici" do
    etranger = Project.create!(hub: @hub, name: "Projet des autres", kind: "circle", creator: @autre)
    etranger.project_memberships.create!(user: @autre)
    salon(etranger)

    get messagerie_path
    assert_not canaux_affiches.any? { |t| t.include?("Projet des autres") }
  end

  test "un canal non lu passe en gras avec son compte, et l'ouvrir le marque lu" do
    chat = salon(projet("Chantier"))
    chat.recordable.lines.create!(creator: @autre, body: "Coucou")

    get messagerie_path
    assert_select "[data-testid=messagerie-canal][data-unread='1'] [data-testid=messagerie-non-lus]", text: "1"

    get messagerie_salon_path(chat)
    assert_response :success
    assert_select "[data-testid=messagerie-panneau] [data-testid=chat-room]"
    assert_select "[data-testid=messagerie-entete] h1", text: "# Chantier"
    assert CampfireRead.read_at_for(user: @moi, campfire: chat.recordable).present?
  end

  test "un préchargement du canal ne le marque pas lu" do
    chat = salon(projet("Chantier"))
    chat.recordable.lines.create!(creator: @autre, body: "Coucou")

    get messagerie_salon_path(chat), headers: PREFETCH
    assert_nil CampfireRead.read_at_for(user: @moi, campfire: chat.recordable)
  end

  test "écrire dans un canal depuis la Messagerie y ramène" do
    chat = salon(projet("Chantier"))

    post campfire_campfire_lines_path(chat), params: { campfire_line: { body: "Salut" } },
         headers: { "Referer" => "http://www.example.com#{messagerie_salon_path(chat)}" }
    assert_redirected_to messagerie_salon_path(chat)

    # Depuis l'écran de l'outil, rien ne change.
    post campfire_campfire_lines_path(chat), params: { campfire_line: { body: "Re" } },
         headers: { "Referer" => "http://www.example.com#{campfire_path(chat)}" }
    assert_redirected_to campfire_path(chat)
  end

  test "un referer étranger ne détourne jamais la redirection" do
    chat = salon(projet("Chantier"))
    post campfire_campfire_lines_path(chat), params: { campfire_line: { body: "Salut" } },
         headers: { "Referer" => "https://evil.example#{messagerie_salon_path(chat)}" }
    assert_redirected_to campfire_path(chat)

    # Ni vers un AUTRE salon de la Messagerie que celui où l'on écrit.
    autre = salon(projet("Ailleurs"))
    post campfire_campfire_lines_path(chat), params: { campfire_line: { body: "Salut" } },
         headers: { "Referer" => "http://www.example.com#{messagerie_salon_path(autre)}" }
    assert_redirected_to campfire_path(chat)
  end

  test "un message direct s'ouvre dans le panneau et répondre y ramène" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    conv.ping_messages.create!(creator: @autre, body: "Tu as vu ?")

    get messagerie_ping_path(conv)
    assert_response :success
    assert_select "[data-testid=messagerie-panneau] [data-testid=ping-room]"
    assert_not conv.unread_for?(@moi)

    post ping_ping_messages_path(conv), params: { ping_message: { body: "Oui" } },
         headers: { "Referer" => "http://www.example.com#{messagerie_ping_path(conv)}" }
    assert_redirected_to messagerie_ping_path(conv)
  end

  test "le ping d'une conversation dont je ne fais pas partie est introuvable" do
    tiers = User.create!(email_address: "tiers-messagerie@terranova.test", password: "password-tiers-1234", full_name: "Tiers")
    Membership.create!(user: tiers, hub: @hub, role: "member")
    conv = PingConversation.one_on_one(hub: @hub, users: [ @autre, tiers ])

    get messagerie_ping_path(conv)
    assert_response :not_found
  end

  test "le « + » des messages directs ouvre la conversation créée dans la Messagerie" do
    get composer_pings_path(from: "messagerie")
    assert_select "form[action='#{pings_path(from: "messagerie")}'][data-turbo-frame=_top]"

    post pings_path(from: "messagerie"), params: { user_ids: [ @autre.id ] }
    conv = PingConversation.for_participant(@moi, @hub).last
    assert_redirected_to messagerie_ping_path(conv)
  end

  test "le bouton Pings de la My Bar mène à la Messagerie" do
    get root_path
    assert_select "a#my_bar_pings[href='#{messagerie_path(nouveau: 1)}']"
  end

  test "les pings ont quitté la barre des notifications" do
    PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    get root_path
    assert_select "[data-testid=notifications-sidebar]"
    assert_select "[data-testid=notif-section-pings]", 0
    assert_select "turbo-frame#ping_quick_reply", 0
  end

  test "le trait « Nouveaux messages » sépare ce qu'on avait lu de ce qui est arrivé depuis" do
    chat = salon(projet("Chantier"))
    lue = chat.recordable.lines.create!(creator: @autre, body: "Ancienne", created_at: 2.hours.ago)
    CampfireRead.touch_read(user: @moi, campfire: chat.recordable, at: 1.hour.ago)
    nouvelle = chat.recordable.lines.create!(creator: @autre, body: "Nouvelle")

    get messagerie_salon_path(chat)
    assert_select "[data-testid=ping-unread-divider]", 1
    # Le trait suit sa ligne dans le DOM (`column-reverse`) : au-dessus à l'écran.
    corps = response.body
    assert corps.index("campfire_line_#{nouvelle.id}") < corps.index("ping-unread-divider")
    assert corps.index("ping-unread-divider") < corps.index("campfire_line_#{lue.id}")

    get messagerie_salon_path(chat)
    assert_select "[data-testid=ping-unread-divider]", 0, "tout est lu au second passage"
  end

  test "l'écran de l'outil Chat ne pose pas de trait" do
    chat = salon(projet("Chantier"))
    chat.recordable.lines.create!(creator: @autre, body: "Ancienne", created_at: 2.hours.ago)
    CampfireRead.touch_read(user: @moi, campfire: chat.recordable, at: 1.hour.ago)
    chat.recordable.lines.create!(creator: @autre, body: "Nouvelle")

    get campfire_path(chat)
    assert_select "[data-testid=ping-unread-divider]", 0
  end

  test "un projet à plusieurs salons nomme chaque canal par son salon" do
    qg = projet("QG")
    general = salon(qg)
    life = qg.install_tool!(kind: "campfire", name: "life", creator: @autre).root_recording
    life.subscribe!(@moi)
    salon(projet("Seul"))

    get messagerie_path
    assert_includes canaux_affiches, "#QG · #{general.title}"
    assert_includes canaux_affiches, "#QG · life"
    assert_includes canaux_affiches, "#Seul", "un projet à un seul salon garde son nom nu"

    get messagerie_salon_path(life)
    assert_select "[data-testid=messagerie-entete] h1", text: "# QG · life"
  end

  test "les salons du QG ont leur section entre les favoris et les dossiers, même étoilé" do
    clients = Folder.create!(hub: @hub, name: "Projets clients", color: "#2f855a")
    salon(projet("Jardin Martin", favori: true))
    salon(projet("Verger Dupont", dossier: clients))
    hq = @hub.hq_project || @hub.ensure_hq!(@autre)
    hq.update!(name: "Semisto HQ")
    pm = hq.project_memberships.find_or_create_by!(user: @moi)
    pm.update!(starred: true)
    general = salon(hq)
    life = hq.install_tool!(kind: "campfire", name: "life", creator: @autre).root_recording
    life.subscribe!(@moi)

    get messagerie_path
    corps = response.body
    favoris = corps.index('data-testid="messagerie-favoris"')
    qg = corps.index('data-testid="messagerie-qg"')
    dossier = corps.index("data-cle=\"folder_#{clients.id}\"")
    assert favoris && qg && dossier
    assert favoris < qg, "les favoris passent avant le QG"
    assert qg < dossier, "le QG passe avant les dossiers"

    assert_select "[data-testid=messagerie-titre-qg]", text: "Semisto HQ"
    assert_select "[data-testid=messagerie-qg] [data-testid=messagerie-canal]", count: 2
    # La ligne ne montre que le salon ; le nom du QG reste dans le texte, caché,
    # pour que « Aller à » trouve « HQ ».
    assert_select "[data-testid=messagerie-qg] [data-testid=messagerie-canal] span.truncate", text: "Semisto HQ · life"
    assert_select "[data-testid=messagerie-qg] span.truncate > span.hidden", count: 2, text: "Semisto HQ ·"
    # Les marques des titres : étoile jaune, cercle plein pour le QG (blanc sur
    # la colonne prune, prune depuis que la colonne est blanche — redesign
    # 2026-10-24), cercle de la couleur du dossier (Michael, 2026-10-07).
    assert_select "[data-testid=messagerie-titre-favoris] [data-testid=messagerie-etoile-favoris].text-yellow-400"
    assert_select "[data-testid=messagerie-titre-qg] [data-testid=messagerie-pastille-qg].bg-brand-600"
    assert_select "[data-cle=folder_#{clients.id}] [data-testid=messagerie-pastille-dossier][style*='#2f855a']"
    # Étoilé ou pas, un salon du QG n'est ni dans les favoris ni dans un dossier.
    assert_select "[data-testid=messagerie-favoris] [data-testid=messagerie-canal]", count: 1, text: /Jardin Martin/
    assert_select "[data-testid=messagerie-dossier] [data-testid=messagerie-canal]", text: /Semisto HQ/, count: 0
  end

  test "les lignes portent auteur et heure pour le fil compact" do
    chat = salon(projet("Chantier"))
    ligne = chat.recordable.lines.create!(creator: @autre, body: "Un")

    get messagerie_salon_path(chat)
    assert_select "[data-controller~=messagerie-fil] #campfire_line_#{ligne.id}[data-auteur='#{@autre.id}'][data-at]"
    assert_select "[data-testid=messagerie-recherche][data-messagerie-target=recherche]"
  end

  # ── La My Bar dans la Messagerie (Michael, 2026-10-05) ─────────────────────

  test "la boule du bouton Pings compte aussi les canaux non lus" do
    chat = salon(projet("Chantier"))
    chat.subscribe!(@moi)
    chat.recordable.lines.create!(creator: @autre, body: "Coucou")
    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    conv.ping_messages.create!(creator: @autre, body: "Tu as vu ?")

    get root_path
    assert_select "[data-testid=my-bar-pings-badge]", text: "2"
  end

  test "écrire dans un salon allume l'indicateur chez les autres abonnés, pas chez soi" do
    chat = salon(projet("Chantier"))
    [ @moi, @autre ].each { |u| chat.subscribe!(u) }

    assert_broadcasts(flux(@autre), 1) do
      assert_no_broadcasts(flux(@moi)) do
        post messagerie_salon_ecrit_path(chat)
      end
    end
    assert_response :no_content
    assert_includes broadcasts(flux(@autre)).last.to_s, "#{@moi.display_name} écrit…"
  end

  test "écrire dans un message direct allume l'indicateur de l'autre participant" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    assert_broadcasts(flux(@autre), 1) { post messagerie_ping_ecrit_path(conv) }
  end

  test "on ne signale rien là où l'on n'a pas accès" do
    tiers = User.create!(email_address: "tiers-ecrit@terranova.test", password: "password-tiers-1234", full_name: "Tiers")
    Membership.create!(user: tiers, hub: @hub, role: "member")
    conv = PingConversation.one_on_one(hub: @hub, users: [ @autre, tiers ])

    post messagerie_ping_ecrit_path(conv)
    assert_response :not_found
  end

  test "une rafale de frappes ne donne qu'une diffusion" do
    chat = salon(projet("Chantier"))
    chat.subscribe!(@autre)
    avec_cache_memoire do
      assert_broadcasts(flux(@autre), 1) { 3.times { post messagerie_salon_ecrit_path(chat) } }
    end
  end

  test "le bouton porte le crochet de l'état actif, et l'indicateur sa place vide" do
    get messagerie_path
    assert_select "a#my_bar_pings.tn-my-bar-pings"
    assert_select "#my_bar_pings_activite[hidden]", 1
  end

  # ── Les non lus en tête (Michael, 2026-10-05) ──────────────────────────────

  test "les canaux et messages directs non lus montent en tête, le plus récent d'abord" do
    clients = Folder.create!(hub: @hub, name: "Projets clients")
    salon(projet("Calme", dossier: clients))
    vieux = salon(projet("Vieux chantier", dossier: clients))
    vieux.recordable.lines.create!(creator: @autre, body: "Hier", created_at: 1.day.ago)
    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    conv.ping_messages.create!(creator: @autre, body: "Tu as vu ?")

    get messagerie_path
    en_tete = css_select("[data-testid=messagerie-non-lus-section] a").map { |a| a.text.squish }
    assert_equal 2, en_tete.size
    assert_match(/#{@autre.display_name}/, en_tete.first, "le message direct, plus récent, d'abord")
    assert_match(/Vieux chantier/, en_tete.last)
    assert corps_index("messagerie-non-lus-section") < corps_index("messagerie-dossier"), "tout en haut"
    assert_select "[data-cle=folder_#{clients.id}] [data-testid=messagerie-canal]", count: 1, text: /Calme/
    assert_select "[data-testid=messagerie-directs] [data-testid=messagerie-direct]", 0
  end

  test "un seul endroit avec du nouveau : le bouton de la My Bar y mène tout droit" do
    chat = salon(projet("Chantier"))
    chat.recordable.lines.create!(creator: @autre, body: "Coucou")

    get messagerie_path(nouveau: 1)
    assert_redirected_to messagerie_salon_path(chat)

    get messagerie_path(liste: 1)
    assert_response :success, "le « ← » du téléphone veut la liste"
  end

  # ── Revenir là où l'on était (Michael, 2026-10-05) ─────────────────────────

  test "revenir dans la Messagerie rouvre le dernier salon ouvert" do
    chat = salon(projet("Chantier"))
    get messagerie_salon_path(chat)
    get root_path

    get messagerie_path
    assert_redirected_to messagerie_salon_path(chat)
    get messagerie_path(nouveau: 1)
    assert_redirected_to messagerie_salon_path(chat), "le bouton de la My Bar aussi, quand rien n'est nouveau ailleurs"
  end

  test "revenir dans la Messagerie rouvre le dernier message direct ouvert" do
    salon(projet("Chantier"))
    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    get messagerie_salon_path(salon(projet("Autre")))
    get messagerie_ping_path(conv)

    get messagerie_path
    assert_redirected_to messagerie_ping_path(conv)
  end

  test "un seul endroit avec du nouveau passe avant le dernier endroit ouvert" do
    ancien = salon(projet("Ancien"))
    get messagerie_salon_path(ancien)
    neuf = salon(projet("Neuf"))
    neuf.recordable.lines.create!(creator: @autre, body: "Coucou")

    get messagerie_path(nouveau: 1)
    assert_redirected_to messagerie_salon_path(neuf)
  end

  test "un préchargement ne compte pas comme une visite" do
    chat = salon(projet("Chantier"))
    get messagerie_salon_path(chat), headers: PREFETCH

    get messagerie_path
    assert_response :success
  end

  test "un ping archivé depuis est oublié : on retombe sur la liste" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    get messagerie_ping_path(conv)
    conv.archive!

    get messagerie_path
    assert_response :success
    get messagerie_path
    assert_response :success
  end

  test "le dernier endroit est retenu par hub" do
    chat = salon(projet("Chantier"))
    get messagerie_salon_path(chat)
    ailleurs = hubs(:catalunya)
    Membership.find_or_create_by!(user: @moi, hub: ailleurs) { |m| m.role = "member" }
    post switch_hub_path(ailleurs)

    get messagerie_path
    assert_response :success
  end

  test "le « ← » du téléphone mène à la liste, même avec un dernier endroit" do
    chat = salon(projet("Chantier"))
    get messagerie_salon_path(chat)
    assert_select "[data-testid=messagerie-entete] a[href=?]", messagerie_path(liste: 1)

    get messagerie_path(liste: 1)
    assert_response :success
  end

  test "deux endroits avec du nouveau : la liste, pas de saut" do
    salon(projet("Chantier")).recordable.lines.create!(creator: @autre, body: "Un")
    PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ]).ping_messages.create!(creator: @autre, body: "Deux")

    get messagerie_path(nouveau: 1)
    assert_response :success
  end

  test "le salon qu'on ouvre n'est plus compté dans les non lus de la colonne" do
    chat = salon(projet("Chantier"))
    chat.recordable.lines.create!(creator: @autre, body: "Coucou")

    get messagerie_salon_path(chat)
    assert_select "[data-testid=messagerie-non-lus-section]", 0
  end

  def corps_index(testid) = response.body.index(%(data-testid="#{testid}"))

  def flux(user) = Turbo::StreamsChannel.send(:stream_name_from, [ user, @hub, :notifications ])

  def avec_cache_memoire
    ancien = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    yield
  ensure
    Rails.cache = ancien
  end
end
