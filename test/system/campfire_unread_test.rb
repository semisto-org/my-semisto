require "application_system_test_case"

# #1262 — ISC-1320/1324/1325/1326, VUS AU NAVIGATEUR.
#
# Ce que l'intégration ne peut pas prouver : qu'une ligne écrite par quelqu'un
# d'autre ALLUME l'en-tête sans rechargement, que le salon RESTÉ OUVERT ET
# VISIBLE se remarque lu tout seul (le contrôleur Stimulus), que l'onglet passé
# EN ARRIÈRE-PLAN ne marque plus rien — et qu'à 390 px la tuile Chat et son
# « n nouveaux » ne débordent pas.
class CampfireUnreadSystemTest < ApplicationSystemTestCase
  setup do
    @un = users(:one)
    @deux = users(:two)
    @hub = @un.memberships.order(:created_at, :id).first.hub
    # Même ménage que `unread_ball_test` : la session s'ouvre sur le PREMIER hub
    # du user ; sans ça le projet serait hors champ.
    [ @un, @deux ].each do |u|
      Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" }
      Membership.where(user: u).where.not(hub_id: @hub.id).delete_all
    end

    @projet = Project.create!(hub: @hub, name: "Chantier 1262", kind: "circle", creator: @deux)
    [ @un, @deux ].each do |u|
      @projet.project_memberships.create!(user: u).update_column(:created_at, 2.days.ago)
    end
    outil = @projet.install_tool!(kind: "campfire", name: "Chat", creator: @deux)
    outil.update!(settings: { "auto_subscribe" => false })
    # Le décor de l'issue : membre du projet, PAS abonné au salon. Sans ça la
    # `Notification` d'abonnement allumerait le lanceur pour une autre raison
    # que celle qu'on teste.
    @chat = outil.root_recording
    @chat.subscriptions.destroy_all
  end

  # « L'autre écrit » — au modèle, comme `unread_ball_test` fait parler ses
  # pings : un second navigateur ne prouverait rien de plus qu'un `create!`, et
  # coûterait un Chrome de plus sur une machine qui en fait déjà neuf.
  def ecrire!(corps = "Une ligne de plus")
    @chat.recordable.lines.create!(creator: @deux, body: corps)
  end

  def marqueur = CampfireRead.where(user: @un, campfire_id: @chat.recordable_id).pick(:read_at)

  # Fait croire à la page qu'elle est passée en arrière-plan. Chrome headless
  # n'a pas d'onglets : on redéfinit `document.visibilityState` — la propriété
  # même que le contrôleur lit — et on émet l'événement que le navigateur
  # émettrait.
  def passer_en_arriere_plan!
    page.execute_script(<<~JS)
      Object.defineProperty(document, "visibilityState", { configurable: true, get: () => "hidden" })
      document.dispatchEvent(new Event("visibilitychange"))
    JS
  end

  test "une ligne allume l'en-tête sans rechargement ; ouvrir le salon l'éteint" do
    sign_in_as @un
    visit root_path
    assert_no_selector "[data-testid=my-bar-pings-badge]"

    ecrire!
    # Une ligne de salon allume la boule « Messagerie » SANS RECHARGEMENT,
    # abonné ou non. Depuis le 2026-11-02, la cloche, elle, reste éteinte
    # (Michael : « La petite boule rouge sur "Messagerie" est suffisante. »).
    assert_selector "[data-testid=my-bar-pings-badge]", wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=cadre-notifications-dot]"
    # Le point de la CARTE, lui, est rendu au serveur : la diffusion ne vise que
    # les cibles nommées par ISC-1316 (le lanceur et la boule), pas trente
    # cartes. Il apparaît au rechargement suivant, et c'est assumé.
    visit root_path
    assert_selector "[data-testid=card-tool-unread-dot]"

    visit messagerie_salon_path(@chat)
    assert_selector "[data-testid=chat-room]"
    assert_no_selector "[data-testid=my-bar-pings-badge]", wait: ATTENTE_SERVEUR
  end

  test "salon OUVERT ET VISIBLE : une ligne qui arrive se marque lue toute seule" do
    sign_in_as @un
    visit messagerie_salon_path(@chat)
    assert_selector "[data-testid=chat-room]"
    avant = marqueur
    assert_not_nil avant, "prémisse : l'ouverture a posé le marqueur"

    ecrire!("Sous ses yeux")
    assert_selector "#campfire_lines", text: "Sous ses yeux", wait: ATTENTE_SERVEUR

    # Le contrôleur Stimulus repose le marqueur, débouncé. L'oracle est la BASE,
    # pas l'écran : c'est le marqueur qui décide de ce qui restera non lu.
    attendre_que { marqueur && marqueur > avant }
    # Une conversation qu'on suit des yeux ne doit pas s'annoncer comme nouvelle.
    assert_no_selector "[data-testid=my-bar-pings-badge]", wait: ATTENTE_SERVEUR
  end

  test "onglet en ARRIÈRE-PLAN : rien n'est marqué lu, et l'en-tête s'allume" do
    sign_in_as @un
    visit messagerie_salon_path(@chat)
    assert_selector "[data-testid=chat-room]"
    avant = marqueur

    passer_en_arriere_plan!
    ecrire!("Pendant l'absence")
    assert_selector "#campfire_lines", text: "Pendant l'absence", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=my-bar-pings-badge]", wait: ATTENTE_SERVEUR

    # Le débounce vaut 1,5 s : au-delà, si le marqueur n'a pas bougé, c'est que
    # la garde de visibilité a tenu.
    sleep 3
    assert_equal avant, marqueur,
      "en arrière-plan, le non-lu doit s'accumuler — c'est tout l'intérêt du marqueur"
  end

  test "ISC-1326 : à 390 px le bouton Chat et son compte de non-lus ne débordent pas" do
    3.times { |i| ecrire!("l#{i}") }
    sign_in_as @un
    visit project_path(@projet)
    assert_selector "[data-testid=project-chat-unread]", text: "3"

    en_mobile do |largeur|
      assert_equal 390, largeur, "prémisse : la page est bien composée à 390 px"
      visit project_path(@projet)
      assert_selector "[data-testid=project-chat-unread]", text: "3"

      mesures = page.evaluate_script(<<~JS)
        (() => {
          const tuile = document.querySelector('[data-testid=project-chat-unread]').closest('[data-testid=project-chat]')
          const r = tuile.getBoundingClientRect()
          return { droite: Math.round(r.right), largeur: document.documentElement.clientWidth,
                   scrollX: window.scrollX, doc: document.documentElement.scrollWidth }
        })()
      JS
      assert_operator mesures["droite"], :<=, mesures["largeur"],
        "le bouton Chat déborde à droite à 390 px"
      assert_equal 0, mesures["scrollX"]
      assert_operator mesures["doc"], :<=, 390, "le document déborde à 390 px"
    end
  end

  # Les captures jointes à la PR : le bouton Chat du projet avec son « 3 », l'en-tête
  # allumé par un chat seul, aux deux largeurs.
  test "captures : le bouton Chat et l'en-tête allumés" do
    3.times { |i| ecrire!("l#{i}") }
    sign_in_as @un
    visit project_path(@projet)
    assert_selector "[data-testid=project-chat-unread]", text: "3"
    assert_selector "[data-testid=my-bar-pings-badge]"

    screenshot_responsive("1262-tuile-chat-nouveau")

    visit root_path
    assert_selector "[data-testid=card-tool-unread-dot]"
    screenshot_responsive("1262-carte-projet-point")
  end

  private

  # Une attente bornée sur une condition qui vit en BASE et non à l'écran :
  # `assert_selector` ne sait pas l'interroger. Même seuil que le reste du banc.
  def attendre_que(limite: ATTENTE_SERVEUR)
    fin = Time.current + limite
    loop do
      return true if yield
      flunk("condition jamais atteinte en #{limite} s") if Time.current > fin

      sleep 0.2
    end
  end
end
