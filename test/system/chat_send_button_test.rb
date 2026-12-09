require "application_system_test_case"

# #867 — Michael, 2026-08-24 : « dans le chat (pings + outil "chat" des projets),
# ne pas envoyer au clic sur <Enter>. Il faut cliquer sur "Envoyer" pour envoyer
# le message. »
#
# CE QUE LA SONDE A MESURÉ, et qui corrige l'issue : l'envoi sur Entrée ne venait
# PAS de Lexxy. Dans le ping plein écran, Entrée n'a jamais envoyé (0 message
# créé, le texte reste dans le composer), et le bundle de Lexxy n'appelle nulle
# part `requestSubmit`. La seule surface où Entrée envoyait vraiment est la
# réponse rapide de la sidebar, qui est un `text_field_tag` — soumission
# implicite du HTML. C'est là qu'est le remède, et c'est de là que venaient les
# deux traces Sentry du même jour.
#
# Ce fichier garde donc trois choses : le geste clavier (depuis le 2026-10-06,
# Entrée envoie comme Slack et Maj+Entrée va à la ligne), le bouton existe à
# TOUTE largeur (il portait `sm:hidden`), et il est inerte quand il n'y a rien
# à envoyer.
class ChatSendButtonTest < ApplicationSystemTestCase
  DESKTOP_LARGE = [ 1440, 900 ].freeze

  setup do
    @user = users(:one)
    @user.update!(full_name: "Michael Brasseur")
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @autre = users(:two)
    @autre.update!(full_name: "Marie Dupont")
    Membership.find_or_create_by!(user: @autre, hub: @hub) { |m| m.role = "member" }
    @conversation = PingConversation.one_on_one(hub: @hub, users: [ @user, @autre ])
    sign_in_as @user
  end

  # #1094 — LE COMPOSER EST PRÊT QUAND SON `[contenteditable]` EST LÀ, pas quand
  # son enveloppe l'est. `[data-testid=ping-composer-field]` désigne le
  # `<lexxy-editor>`, qui vient avec le HTML ; son `[contenteditable]` n'apparaît
  # qu'après l'upgrade du custom element. Ce banc attendait l'enveloppe puis
  # pilotait l'intérieur par `document.querySelector` — qui rend `null` tant que
  # l'upgrade n'a pas eu lieu. Sous charge, `zone.focus()` levait, ou la frappe
  # partait dans le vide et laissait un composer vide (donc un bouton inerte, et
  # un envoi accusé à tort). C'est le défaut que #1042 avait réparé DANS
  # `lexxy_migration` sans le partager.
  def composer!
    editeur_pret!("[data-testid=ping-composer-field]")
  end

  # Le nombre de paragraphes de l'éditeur — l'oracle qui prouve qu'une TOUCHE
  # est arrivée sans rien envoyer (Entrée insère un paragraphe : mesuré).
  def paragraphes
    page.evaluate_script(
      "document.querySelectorAll('[data-testid=ping-composer-field] [contenteditable] p').length"
    ).to_i
  end

  # #1198 — LA FRAPPE EST ARRIVÉE QUAND **LEXXY** LA TIENT, pas quand le DOM
  # l'affiche. Ce banc posait le focus, tirait un coup unique d'`insertText` —
  # qui ne fait rien sans plage de sélection dans le `[contenteditable]` — puis
  # vérifiait par `assert_selector … text:`, c'est-à-dire sur le DOM. Les deux
  # rouges de `main` suivaient mécaniquement d'un composer que le produit tient
  # pour VIDE : le bouton « Envoyer » reste inerte (`refreshSend` lit `isBlank`)
  # et ⌘/Ctrl+Entrée refuse de soumettre (`submitOnControlEnter` lit `isBlank`).
  # Le geste vit maintenant dans le banc partagé, qui pose la plage, attend
  # l'éditeur BRANCHÉ et prouve sur `value`.
  def taper(texte)
    saisir_dans_lediteur!("[data-testid=ping-composer-field]", texte)
  end

  # L'ORACLE D'UN ENVOI RÉUSSI.
  #
  # `assert_text "…"` ne vaut RIEN ici : le texte est déjà à l'écran, on vient de
  # le taper dans le composer. L'attente passe donc instantanément, sans rien
  # prouver — et `assert_difference` mesure la base avant que l'écriture ait
  # atterri. Sous charge, la fenêtre s'élargit et le test rougit (relevé au banc
  # complet du 2026-08-27, vert 5/5 en isolé : le profil exact de #919).
  #
  # On attend donc la LIGNE DU FIL, qui n'existe qu'une fois le message
  # enregistré et diffusé — un signal qui n'était pas là avant.
  def atterri!(texte)
    assert_selector "[data-testid=ping-message]", text: texte, wait: ATTENTE_SERVEUR
  end

  test "le bouton « Envoyer » est visible EN GRAND ÉCRAN — il portait sm:hidden" do
    page.driver.browser.manage.window.resize_to(*DESKTOP_LARGE)
    visit messagerie_ping_path(@conversation)
    composer!
    bouton = find("[data-testid=ping-send]")
    assert bouton.visible?, "au-dessus de 640 px, le bouton disparaissait : c'est le défaut"
    assert_equal I18n.t("ui.envoyer"), bouton.value,
      "« ↑ » ne dit pas ce qu'il fait — Michael demandait un bouton « Envoyer »"
  end

  # Michael, 2026-10-06 : « active l'envoi du message lorsque l'utilisateur
  # appuie <Enter> (on va imiter Slack au maximum) ». Le geste de #867
  # (« Entrée n'envoie pas ») est RENVERSÉ : Entrée envoie, Maj+Entrée va à la
  # ligne. La méthode de #1094 tient toujours, elle change seulement de touche.
  #
  # Prouver que Maj+Entrée N'A PAS envoyé demande deux choses qu'une durée fixe
  # ne donne ni l'une ni l'autre : que la touche soit BIEN ARRIVÉE (une frappe
  # perdue ferait passer le banc pour la mauvaise raison — c'est la famille de
  # #1073, et elle est mesurée sur ce dépôt), et qu'un envoi éventuel ait EU LE
  # TEMPS d'atterrir (une seconde en dur parie sur la vitesse de la machine).
  #
  # On tient les deux par des SIGNAUX :
  #   * Maj+Entrée insère un paragraphe dans l'éditeur. C'est la preuve que la
  #     touche a porté, et elle ne dépend d'aucun envoi.
  #   * on envoie ENSUITE un canari par le bouton, et on attend qu'il atterrisse.
  #     Un message parti sur Maj+Entrée serait forcément arrivé AVANT lui. Le
  #     fil ne doit donc contenir que le canari.
  test "Maj+Entrée va à la ligne sans envoyer ; le bouton, si" do
    visit messagerie_ping_path(@conversation)
    taper "à jeudi"

    lignes = paragraphes
    frapper_touche!("[data-testid=ping-composer-field] [contenteditable]", [ :shift, :enter ]) do
      has_selector?("[data-testid=ping-composer-field] [contenteditable] p:nth-of-type(#{lignes + 1})")
    end

    taper "canari"
    js_click "[data-testid=ping-send]"
    atterri!("canari")

    assert_equal 1, @conversation.ping_messages.reload.count,
      "Maj+Entrée a envoyé un message : le fil en contient un de plus que le seul canari"
  end

  # Entrée envoie — et SANS ligne vide en trop : le contrôleur écoute en capture,
  # avant que Lexical n'insère le paragraphe. L'oracle de l'envoi est le même
  # que pour ⌘/Ctrl+Entrée : le composer se vide, la ligne atterrit.
  test "Entrée envoie, comme Slack" do
    visit messagerie_ping_path(@conversation)
    taper "envoyé sur Entrée"
    frapper_touche!("[data-testid=ping-composer-field] [contenteditable]", :enter) do
      has_no_selector?("[data-testid=ping-composer-field] [contenteditable]", text: "envoyé sur Entrée")
    end
    atterri!("envoyé sur Entrée")

    message = @conversation.ping_messages.reload.sole
    assert_equal "envoyé sur Entrée", message.body.to_s.strip
    assert_no_match %r{<p>\s*(<br>)?\s*</p>}, message.rich_body.body.to_html,
      "Entrée ne doit pas laisser de paragraphe vide dans le message envoyé"
  end

  test "le bouton est inerte tant qu'il n'y a rien à envoyer" do
    visit messagerie_ping_path(@conversation)
    composer!

    # #1094 — `assert find(…).disabled?` LISAIT LE DOM UNE FOIS, et c'était le
    # rouge reproductible de ce banc. Le serveur rend le bouton SANS `disabled`
    # (vérifié à la sonde : l'attribut n'est pas dans `pings/show`) — c'est
    # `chat_composer#connect` qui le pose. Entre le HTML et le `connect`, il y a
    # tout le chargement de l'importmap : le banc mesurait la vitesse de
    # démarrage du JS, pas le produit. `assert_selector` ré-interroge jusqu'au
    # seuil partagé, et rougit toujours si le garde ne vient jamais.
    assert has_selector?("[data-testid=ping-send][disabled]", wait: ATTENTE_SERVEUR),
           "un composer vide ne doit pas offrir un clic qui échoue"

    taper "bonjour"
    assert_selector "[data-testid=ping-send]:not([disabled])", wait: ATTENTE_SERVEUR
  end

  test "⌘/Ctrl+Entrée envoie toujours — le raccourci n'est pas retiré" do
    visit messagerie_ping_path(@conversation)
    taper "raccourci"
    # #1198 — la précaution n'est plus au site d'appel, et c'est ce qui la rend
    # tenable : `frapper_touche!` ne rejoue plus le chord tant que sa CONSÉQUENCE
    # manque (une soumission en vol ressemblait à une touche perdue, et le banc
    # envoyait deux fois), il le rejoue tant que la TOUCHE n'a pas été reçue par
    # la page. Le bloc ci-dessous redevient ce qu'il doit être : l'oracle de
    # l'envoi (`turbo:submit-end->chat-composer#reset` vide le composer).
    frapper_touche!("[data-testid=ping-composer-field] [contenteditable]", [ :control, :enter ]) do
      has_no_selector?("[data-testid=ping-composer-field] [contenteditable]", text: "raccourci")
    end
    atterri!("raccourci")
    assert_equal 1, @conversation.ping_messages.reload.count
  end

  # Michael, 2026-10-06 : « le texte passe sous les icônes de droite. Puis si je
  # continue, ça passe bien à la ligne. » La réserve de droite du champ était
  # une constante calée sur quatre icônes ; « Envoyer » (#867) a allongé la
  # rangée sans qu'elle suive. L'oracle est géométrique : aucune ligne du texte
  # saisi ne doit dépasser le bord gauche de la rangée de contrôles — mesuré sur
  # les rectangles du texte lui-même, à deux largeurs.
  [ [ 1440, 900 ], [ 390, 844 ] ].each do |largeur, hauteur|
    test "à #{largeur} px, le texte enroule AVANT les icônes de droite" do
      page.driver.browser.manage.window.resize_to(largeur, hauteur)
      visit messagerie_ping_path(@conversation)
      taper "Très fort : On espère collaborer avec vous pour cette fin 2026 et participer à un coup de Kick pour Rixensart, dsqdd dsqdd"

      mesure = page.evaluate_script(<<~JS)
        (() => {
          const zone = document.querySelector("[data-testid=ping-composer-field] [contenteditable]")
          const rangee = document.querySelector("#composer [data-chat-composer-target=controls]")
          const plage = document.createRange()
          plage.selectNodeContents(zone)
          const droites = Array.from(plage.getClientRects()).filter((r) => r.width > 0).map((r) => r.right)
          return { texte: Math.max(...droites), rangee: rangee.getBoundingClientRect().left }
        })()
      JS

      assert_operator mesure["texte"], :<=, mesure["rangee"],
        "le texte (bord droit #{mesure["texte"]}) passe sous les contrôles (bord gauche #{mesure["rangee"]})"
    end
  end
end
