require "application_system_test_case"

# #848 — ActionCable ne reconnaissait plus l'état de sa propre WebSocket.
#
# `Connection#getState` (actioncable 8.1.3.1) ÉNUMÈRE les constantes statiques
# du constructeur WebSocket :
#
#     for (let state in adapters.WebSocket) { ... }
#
# Chrome 151 ne les expose plus comme énumérables — mesuré sur la production :
# `for (const s in WebSocket)` rend `[]` alors que `WebSocket.OPEN` vaut 1.
# `getState()` renvoie donc `null` en permanence, `isOpen()` est toujours faux,
# aucun `<turbo-cable-stream-source>` ne reçoit son attribut `connected`, et le
# ConnectionMonitor démolit la connexion toutes les 30-40 s en la croyant
# périmée (cycle ouverture/fermeture visible dans les journaux de prod).
#
# CE QUE CE BANC PEUT ET NE PEUT PAS PROUVER. Un témoin (retiré depuis) a montré
# que le navigateur du banc ne marque JAMAIS `connected`, même sans masquage et
# sans cette réparation : le cable ne s'établit pas dans l'environnement de test.
# Assurer l'attribut ici prouverait donc l'environnement, pas le correctif.
#
# On teste par conséquent le MÉCANISME réparé, de façon déterministe : la classe
# WebSocket que le consumer utilise réellement expose-t-elle ses constantes à
# l'énumération, celle-là même que `getState` pratique ? La vérification de bout
# en bout, elle, se fait à l'écran sur la production.
class CableConnectedStateTest < ApplicationSystemTestCase
  CONSTANTES = %w[CONNECTING OPEN CLOSING CLOSED].freeze

  setup do
    @user = users(:one)
    # Le hub de la PREMIÈRE adhésion : c'est celui que la session choisit d'office
    # (patron de chat_boost_test). En posant un autre hub, la page du salon
    # redirige et n'a alors aucun flux à porter.
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @chat = @project.install_tool!(kind: "campfire", name: "Chat", creator: @user).root_recording
  end

  # Les deux moitiés de l'histoire sur une seule page : la condition a bien été
  # reproduite AVANT le démarrage de l'application (état relevé par le script
  # d'injection lui-même, que la réparation ne peut pas réécrire), et le global
  # est réparé APRÈS. Interroger le global après coup ne dirait rien — la
  # réparation aurait effacé la trace de ce qu'on voulait observer.
  test "la condition est reproduite, puis réparée au démarrage" do
    sign_in_as @user
    masquer_les_constantes
    visit messagerie_salon_path(@chat)

    # `assert_equal []` et non `assert_empty` : Capybara redéfinit `assert_empty`
    # pour ses nœuds, et l'appliquer à un tableau part dans son moteur de sélecteurs.
    assert_equal [], page.evaluate_script("window.__etatAvantReparation"),
      "avant l'application, l'énumération que pratique getState ne rendait rien"
    assert_equal 1, page.evaluate_script("WebSocket.OPEN"),
      "la constante existait déjà — elle n'était que non énumérable"
    assert_equal CONSTANTES.sort,
      page.evaluate_script("(() => { const k = []; for (const s in WebSocket) k.push(s); return k; })()").sort,
      "après l'application, elle les rend toutes"
  end

  test "l'adaptateur d'ActionCable garde ses constantes énumérables malgré tout" do
    sign_in_as @user
    masquer_les_constantes
    visit messagerie_salon_path(@chat)
    assert_selector "turbo-cable-stream-source", visible: :all, wait: 10

    vues = page.evaluate_script(<<~JS)
      (() => {
        const el = document.querySelector('turbo-cable-stream-source');
        const ws = el.subscription?.consumer?.connection?.webSocket;
        if (!ws) return null;
        const k = []; for (const s in ws.constructor) k.push(s); return k;
      })()
    JS

    assert vues, "le consumer doit avoir construit une WebSocket"
    assert_equal CONSTANTES.sort, vues.sort,
      "sans la réparation, l'énumération que pratique getState ne rend RIEN"
  end

  private

  # Rejoue la condition de Chrome 151 AVANT tout script de la page.
  #
  # On ne peut PAS masquer les constantes en place : la spécification les déclare
  # `configurable: false`, et `defineProperty` lève alors une exception (mesuré —
  # c'est ce qui faisait échouer la première version de cette sonde). On remplace
  # donc le global par une sous-classe qui porte ses PROPRES copies non
  # énumérables : elles occultent celles de la classe parente, et `for...in` ne
  # visite pas un nom déjà occulté par une propriété propre non énumérable.
  def masquer_les_constantes
    page.driver.browser.execute_cdp("Page.addScriptToEvaluateOnNewDocument", source: <<~JS)
      (() => {
        const Reelle = WebSocket;
        class WebSocketMasquee extends Reelle {}
        for (const nom of ["CONNECTING", "OPEN", "CLOSING", "CLOSED"]) {
          Object.defineProperty(WebSocketMasquee, nom, { value: Reelle[nom], enumerable: false, configurable: true });
        }
        globalThis.WebSocket = WebSocketMasquee;
        // On fige l'état MASQUÉ avant que l'application ne le répare : c'est la
        // seule fenêtre où il est observable.
        const vues = []; for (const s in globalThis.WebSocket) vues.push(s);
        globalThis.__etatAvantReparation = vues;
      })();
    JS
  end
end
