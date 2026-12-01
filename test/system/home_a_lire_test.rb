require "application_system_test_case"

# #1263 — ISC-1329/1330/1332/1333, VUS AU NAVIGATEUR.
#
# Ce que l'intégration ne peut pas prouver : qu'un clic sur une ligne de ping
# OUVRE LA BARRE LATÉRALE et y charge la conversation (deux gestes, un seul
# clic : Turbo pour le cadre, Stimulus pour le panneau), que la ligne disparaît
# de la file une fois lue, qu'un salon ouvert quitte la file au retour, et qu'à
# 390 px les lignes s'empilent sans déborder.
#
# `js_click` et non `.click` — la parade du dépôt (#1073/#1344). Mesuré ici
# aussi, sur ces lignes précises : le clic Selenium natif ne produit AUCUN
# événement `click` sur le document (écouteur en capture posé avant le geste,
# tableau vide après), sans qu'une seule exception soit levée, et l'URL ne bouge
# pas. `js_click` garde l'honnêteté du banc : il refuse de cliquer ce qui serait
# recouvert ou hors de l'écran.
class HomeALireSystemTest < ApplicationSystemTestCase
  setup do
    @un = users(:one)
    @deux = users(:two)
    @hub = @un.memberships.order(:created_at, :id).first.hub
    # Même ménage que `unread_ball_test` : la session s'ouvre sur le PREMIER hub
    # du user ; sans ça la conversation et le projet seraient hors champ.
    [ @un, @deux ].each do |u|
      Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" }
      Membership.where(user: u).where.not(hub_id: @hub.id).delete_all
    end

    @conversation = PingConversation.create!(hub: @hub, name: "Devis serre")
    [ @un, @deux ].each { |u| @conversation.ping_participants.create!(user: u) }

    @projet = Project.create!(hub: @hub, name: "Verger nord", kind: "circle", creator: @deux)
    [ @un, @deux ].each do |u|
      @projet.project_memberships.create!(user: u).update_column(:created_at, 2.days.ago)
    end
    outil = @projet.install_tool!(kind: "campfire", name: "Chat", creator: @deux)
    outil.update!(settings: { "auto_subscribe" => false })
    # Le décor de #1262 : membre du projet, PAS abonné au salon.
    @chat = outil.root_recording
    @chat.subscriptions.destroy_all
  end

  def pinguer!(corps = "Tu as vu le devis ?")
    @conversation.ping_messages.create!(creator: @deux, body: corps)
  end

  def bavarder!(corps = "On plante lundi")
    @chat.recordable.lines.create!(creator: @deux, body: corps)
  end

  # ── ISC-1329 — un clic mène DANS la conversation, prête à répondre ─────────

  test "cliquer une ligne de ping ouvre la conversation dans la Messagerie, et la ligne s'en va" do
    pinguer!
    sign_in_as @un
    visit root_path

    assert_selector "[data-testid=home-a-lire]"
    assert_selector "[data-testid=a-lire-ping]", text: "Devis serre"
    assert_selector "[data-testid=a-lire-ping-ball]", text: "1"

    js_click("[data-testid=a-lire-ping]")

    # Depuis le 2026-10-05, la conversation s'ouvre dans la Messagerie.
    assert_selector "[data-testid=messagerie-panneau] [data-testid=ping-room]", text: "Tu as vu le devis ?", wait: ATTENTE_SERVEUR
    assert_equal messagerie_ping_path(@conversation), URI.parse(page.current_url).path

    # Et au rechargement, elle ne revient pas.
    visit root_path
    assert_no_selector "[data-testid=home-a-lire]"
  end

  # ── ISC-1330 — un salon a un écran, et le clic y mène ──────────────────────

  test "cliquer une ligne de salon ouvre le salon ; au retour, elle a disparu" do
    2.times { |i| bavarder!("Ligne #{i}") }
    sign_in_as @un
    visit root_path

    assert_selector "[data-testid=a-lire-campfire]", text: "Verger nord"
    assert_selector "[data-testid=a-lire-campfire-count]", text: "2 nouveaux"

    js_click("[data-testid=a-lire-campfire]")
    assert_selector "[data-testid=chat-room]", wait: ATTENTE_SERVEUR

    visit root_path
    assert_no_selector "[data-testid=a-lire-campfire]"
    # Plus rien à lire : la section n'existe plus du tout.
    assert_no_selector "[data-testid=home-a-lire]"
  end

  # ── ISC-1333 — mobile ──────────────────────────────────────────────────────

  test "à 390 px les lignes s'empilent, rien ne déborde" do
    pinguer!
    2.times { |i| bavarder!("Ligne #{i}") }
    sign_in_as @un
    visit root_path
    assert_selector "[data-testid=home-a-lire]"

    en_mobile do |largeur|
      assert_equal 390, largeur, "prémisse : la page est bien composée à 390 px"
      visit root_path
      assert_selector "[data-testid=a-lire-ping]"
      assert_selector "[data-testid=a-lire-campfire]"

      mesures = page.evaluate_script(<<~JS)
        (() => {
          const lignes = Array.from(document.querySelectorAll('[data-testid=a-lire-ping], [data-testid=a-lire-campfire]'))
          const droite = Math.max(...lignes.map((l) => Math.round(l.getBoundingClientRect().right)))
          const ping = document.querySelector('[data-testid=a-lire-ping]').getBoundingClientRect()
          return { droite: droite, largeur: document.documentElement.clientWidth,
                   scrollX: window.scrollX, doc: document.documentElement.scrollWidth,
                   hauteur_ligne: Math.round(ping.height) }
        })()
      JS

      assert_operator mesures["droite"], :<=, mesures["largeur"],
        "une ligne de la file déborde à droite à 390 px"
      assert_equal 0, mesures["scrollX"]
      assert_operator mesures["doc"], :<=, 390, "le document déborde à 390 px"
      # Les lignes s'EMPILENT : titre et boule en haut, extrait dessous — donc
      # une ligne fait plus haut que son visage seul (36 px).
      assert_operator mesures["hauteur_ligne"], :>, 40,
        "l'extrait doit passer SOUS le titre, pas à côté"
    end
  end

  # ── Les captures jointes à la PR ───────────────────────────────────────────

  test "captures : l'accueil avec « À lire », desktop et 390 px" do
    pinguer!
    2.times { |i| bavarder!("Ligne #{i}") }
    sign_in_as @un
    visit root_path
    assert_selector "[data-testid=home-a-lire]"
    assert_selector "[data-testid=a-lire-ping]"
    assert_selector "[data-testid=a-lire-campfire]"

    screenshot_responsive("1263-accueil-a-lire")

    # La conversation ouverte DEPUIS une ligne — dans la Messagerie.
    js_click("[data-testid=a-lire-ping]")
    assert_selector "[data-testid=ping-room]", text: "Tu as vu le devis ?", wait: ATTENTE_SERVEUR
    screenshot_responsive("1263-messagerie-depuis-la-file")
  end
end
