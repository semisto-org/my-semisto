require "application_system_test_case"

# Michael, 2026-10-09 : « quand on poste un message en tapant <Enter>, il y a
# comme un temps de latence qui est vraiment visible. Le message reste affiché
# dans l'input, puis apparaît dans les messages de la conversation, puis
# disparaît de l'input. Pendant un court instant, il est visible en double.
# Lorsque l'envoi part, ça doit être fluide. »
#
# Le remède (`chat_composer#depart`) : le champ se vide DÈS que l'envoi part et
# le message se pose aussitôt dans le fil, « en attente », jusqu'à ce que la
# vraie ligne le remplace. Un échec rend le texte au champ.
#
# L'ORACLE, c'est l'état INTERMÉDIAIRE — celui que Michael voyait. Sur une
# machine rapide l'aller-retour dure quelques millisecondes et le banc ne le
# verrait jamais : on RETIENT donc la requête d'envoi (un `fetch` enveloppé, que
# le test libère) pour photographier l'écran pendant qu'elle est en vol.
class ChatEnvoiFluideTest < ApplicationSystemTestCase
  CHAMP = "[data-testid=ping-composer-field]".freeze

  setup do
    @user = users(:one)
    @user.update!(full_name: "Michael Brasseur")
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @autre = users(:two)
    Membership.find_or_create_by!(user: @autre, hub: @hub) { |m| m.role = "member" }
    @conversation = PingConversation.one_on_one(hub: @hub, users: [ @user, @autre ])
    sign_in_as @user
  end

  # Retient l'envoi du composer jusqu'à `window.__libererEnvoi()` ; avec
  # `echec: true`, les fait échouer comme une coupure réseau.
  def retenir_les_envois!(echec: false)
    page.execute_script(<<~JS, echec)
      const echec = arguments[0]
      const origine = window.fetch
      window.fetch = function (ressource, options = {}) {
        // Seul le formulaire du composer part en FormData — l'indicateur
        // « … écrit » poste aussi, il ne doit pas être retenu.
        if (!(options.body instanceof FormData)) return origine.apply(this, arguments)
        if (echec) return Promise.reject(new TypeError("réseau coupé (banc)"))
        const args = arguments
        return new Promise((resoudre) => { window.__libererEnvoi = () => resoudre(origine.apply(this, args)) })
      }
    JS
  end

  def champ_texte = find("#{CHAMP} [contenteditable]", visible: :all).text

  test "Entrée : le champ se vide tout de suite et le message est déjà dans le fil" do
    visit messagerie_ping_path(@conversation)
    saisir_dans_lediteur!(CHAMP, "on se voit jeudi")
    retenir_les_envois!

    frapper_touche!("#{CHAMP} [contenteditable]", :enter) do
      has_selector?("[data-testid=chat-pending-line]", text: "on se voit jeudi")
    end

    # Pendant que l'envoi est en vol : plus rien dans le champ, une seule fois
    # le message à l'écran — dans le fil.
    assert_selector "#ping_messages > [data-testid=chat-pending-line]:first-child", text: "on se voit jeudi"
    assert_no_selector "#{CHAMP} [contenteditable]", text: "on se voit jeudi"
    assert_equal 0, @conversation.ping_messages.count, "la requête devait être retenue"

    page.execute_script("window.__libererEnvoi()")

    # La vraie ligne arrive et remplace celle en attente : toujours une seule fois.
    assert_selector "[data-testid=ping-message]", text: "on se voit jeudi", wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=chat-pending-line]"
    assert_equal 1, all("[data-testid=ping-message], [data-testid=chat-pending-line]", text: "on se voit jeudi").size
    assert_equal "on se voit jeudi", @conversation.ping_messages.sole.body.to_s.strip
  end

  test "un envoi qui échoue rend le texte au champ" do
    visit messagerie_ping_path(@conversation)
    saisir_dans_lediteur!(CHAMP, "ne pas perdre ceci")
    retenir_les_envois!(echec: true)

    frapper_touche!("#{CHAMP} [contenteditable]", :enter) do
      has_no_selector?("[data-testid=chat-pending-line]") && champ_texte.include?("ne pas perdre ceci")
    end

    assert_includes champ_texte, "ne pas perdre ceci"
    assert_no_selector "[data-testid=chat-pending-line]"
    assert_equal 0, @conversation.ping_messages.count
  end

  test "dans un salon de la Messagerie, la ligne en attente prend la place de la vraie" do
    projet = Project.create!(hub: @hub, name: "QG", kind: "circle", creator: @user)
    projet.project_memberships.find_or_create_by!(user: @user)
    salon = projet.install_tool!(kind: "campfire", name: "general", creator: @user).root_recording
    # Un salon vide pré-remplit son composer (« Salut ! ») : on part d'un salon
    # qui a déjà vécu.
    salon.recordable.lines.create!(creator: @user, body: "premier message")

    visit messagerie_salon_path(salon)
    champ = "[data-testid=chat-composer-field]"
    saisir_dans_lediteur!(champ, "bonjour le salon")
    retenir_les_envois!

    frapper_touche!("#{champ} [contenteditable]", :enter) do
      has_selector?("#campfire_lines > [data-testid=chat-pending-line]:first-child", text: "bonjour le salon")
    end
    assert_no_selector "#{champ} [contenteditable]", text: "bonjour le salon"

    page.execute_script("window.__libererEnvoi()")
    assert_selector "[data-testid=campfire-line]", text: "bonjour le salon", wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=chat-pending-line]"
  end
end
