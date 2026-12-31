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
class HomeToReadSystemTest < ApplicationSystemTestCase
  setup do
    @first_one = users(:one)
    @second_one = users(:two)
    @hub = @first_one.memberships.order(:created_at, :id).first.hub
    # Même ménage que `unread_ball_test` : la session s'ouvre sur le PREMIER hub
    # du user ; sans ça la conversation et le projet seraient hors champ.
    [ @first_one, @second_one ].each do |u|
      Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" }
      Membership.where(user: u).where.not(hub_id: @hub.id).delete_all
    end

    @conversation = PingConversation.create!(hub: @hub, name: "Devis serre")
    [ @first_one, @second_one ].each { |u| @conversation.ping_participants.create!(user: u) }

    @project = Project.create!(hub: @hub, name: "Verger nord", kind: "circle", creator: @second_one)
    [ @first_one, @second_one ].each do |u|
      @project.project_memberships.create!(user: u).update_column(:created_at, 2.days.ago)
    end
    tool = @project.install_tool!(kind: "campfire", name: "Chat", creator: @second_one)
    tool.update!(settings: { "auto_subscribe" => false })
    # Le décor de #1262 : membre du projet, PAS abonné au salon.
    @chat = tool.root_recording
    @chat.subscriptions.destroy_all
  end

  def send_ping!(body = "Tu as vu le devis ?")
    @conversation.ping_messages.create!(creator: @second_one, body: body)
  end

  def post_chat!(body = "On plante lundi")
    @chat.recordable.lines.create!(creator: @second_one, body: body)
  end

  # ── ISC-1329 — un clic mène DANS la conversation, prête à répondre ─────────

  test "cliquer une ligne de ping ouvre la conversation dans la Messagerie, et la ligne s'en va" do
    send_ping!
    sign_in_as @first_one
    visit root_path(ancienne: 1)

    assert_selector "[data-testid=home-a-lire]"
    assert_selector "[data-testid=a-lire-ping]", text: "Devis serre"
    assert_selector "[data-testid=a-lire-ping-ball]", text: "1"

    js_click("[data-testid=a-lire-ping]")

    # La conversation s'ouvre dans la Messagerie React.
    assert_current_path MessagingHub::Links.direct(@conversation), wait: SERVER_WAIT

    # Et au rechargement, elle ne revient pas.
    visit root_path(ancienne: 1)
    assert_no_selector "[data-testid=home-a-lire]"
  end

  # ── ISC-1330 — un salon a un écran, et le clic y mène ──────────────────────

  test "cliquer une ligne de salon ouvre le salon ; au retour, elle a disparu" do
    2.times { |i| post_chat!("Ligne #{i}") }
    sign_in_as @first_one
    visit root_path(ancienne: 1)

    assert_selector "[data-testid=a-lire-campfire]", text: "Verger nord"
    assert_selector "[data-testid=a-lire-campfire-count]", text: "2 nouveaux"

    js_click("[data-testid=a-lire-campfire]")
    assert_current_path MessagingHub::Links.room(@chat), wait: SERVER_WAIT

    visit root_path(ancienne: 1)
    assert_no_selector "[data-testid=a-lire-campfire]"
    # Plus rien à lire : la section n'existe plus du tout.
    assert_no_selector "[data-testid=home-a-lire]"
  end

  # ── ISC-1333 — mobile ──────────────────────────────────────────────────────

  test "à 390 px les lignes s'empilent, rien ne déborde" do
    send_ping!
    2.times { |i| post_chat!("Ligne #{i}") }
    sign_in_as @first_one
    visit root_path(ancienne: 1)
    assert_selector "[data-testid=home-a-lire]"

    on_mobile do |width|
      assert_equal 390, width, "prémisse : la page est bien composée à 390 px"
      visit root_path(ancienne: 1)
      assert_selector "[data-testid=a-lire-ping]"
      assert_selector "[data-testid=a-lire-campfire]"

      measures = page.evaluate_script(<<~JS)
        (() => {
          const lignes = Array.from(document.querySelectorAll('[data-testid=a-lire-ping], [data-testid=a-lire-campfire]'))
          const droite = Math.max(...lignes.map((l) => Math.round(l.getBoundingClientRect().right)))
          const ping = document.querySelector('[data-testid=a-lire-ping]').getBoundingClientRect()
          return { droite: droite, largeur: document.documentElement.clientWidth,
                   scrollX: window.scrollX, doc: document.documentElement.scrollWidth,
                   hauteur_ligne: Math.round(ping.height) }
        })()
      JS

      assert_operator measures["droite"], :<=, measures["largeur"],
        "une ligne de la file déborde à droite à 390 px"
      assert_equal 0, measures["scrollX"]
      assert_operator measures["doc"], :<=, 390, "le document déborde à 390 px"
      # Les lignes s'EMPILENT : titre et boule en haut, extrait dessous — donc
      # une ligne fait plus haut que son visage seul (36 px).
      assert_operator measures["hauteur_ligne"], :>, 40,
        "l'extrait doit passer SOUS le titre, pas à côté"
    end
  end

  # ── Les captures jointes à la PR ───────────────────────────────────────────

  test "captures : l'accueil avec « À lire », desktop et 390 px" do
    send_ping!
    2.times { |i| post_chat!("Ligne #{i}") }
    sign_in_as @first_one
    visit root_path(ancienne: 1)
    assert_selector "[data-testid=home-a-lire]"
    assert_selector "[data-testid=a-lire-ping]"
    assert_selector "[data-testid=a-lire-campfire]"

    screenshot_responsive("1263-accueil-a-lire")
  end
end
