require "application_system_test_case"

# ── #1198 — LA GARDE DU GESTE D'ÉCRITURE DANS UN ÉDITEUR LEXXY ───────────────
#
# Deux bancs de `main` — `ping_composer` et `chat_send_button` — rendaient
# `Expected: "à jeudi" / Actual: ""` : le texte tapé n'arrivait jamais jusqu'au
# corps. Les trois relevés de la nuit du 2026-09-10→11 disent la même chose sous
# trois angles : le rouge n'est PAS reproductible en isolement, il suit la
# CHARGE. Un défaut produit franc ne se comporte pas comme ça ; une course, si.
#
# CE BANC-CI EXISTE PARCE QU'UN ROUGE QUI DEMANDE UNE MACHINE CHARGÉE N'EST PAS
# UNE GARDE. Il reproduit la course à la main — en RETIRANT la plage de
# sélection du document, qui est exactement l'état que la charge produisait — et
# il la mesure de façon déterministe, à un worker comme à trois.
#
# LE MÉCANISME, ET C'EST LUI QUE CE FICHIER NOMME. Les deux bancs écrivaient
# ainsi : `zone.focus()` puis `document.execCommand("insertText", …)`. Or
# `execCommand` n'écrit pas « dans un élément » : il agit sur la SÉLECTION du
# document. Quand aucune plage n'est posée dans le `[contenteditable]` — ce qui
# arrive dès que le document n'a pas le focus, c'est-à-dire sous plusieurs Chrome
# headless concurrents — la commande ne fait RIEN, rend `false`, et ne lève pas.
# Le banc croyait sa frappe arrivée, le composer restait vide, et l'échec
# tombait plus loin : sur l'emoji qui s'insère « à côté de rien », sur le bouton
# « Envoyer » resté inerte, sur le message qui n'atterrit pas.
#
# La parade est dans `saisir_dans_lediteur!` : poser la plage explicitement par
# l'API Selection — un appel DOM direct, qui ne peut pas se perdre — et prouver
# l'arrivée sur `value`/`isBlank`, c'est-à-dire sur ce que Lexxy SAIT et ce que
# `chat_composer_controller.js` lit, jamais sur le texte que le DOM affiche.
class LexxySaisieTest < ApplicationSystemTestCase
  CHAMP = "[data-testid=ping-composer-field]".freeze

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

  # Le geste D'AVANT, joué dans l'état que la charge produisait. Il ne doit RIEN
  # écrire — et c'est la démonstration : ce banc rougirait si l'on remettait
  # l'ancien geste dans `saisir_dans_lediteur!`.
  test "sans plage de sélection, le geste d'avant n'écrit rien — c'est la cause" do
    visit messagerie_ping_path(@conversation)
    editeur_pret!(CHAMP)

    mesure = page.evaluate_script(<<~JS, "à jeudi")
      (() => {
        const champ = document.querySelector(#{CHAMP.to_json})
        const zone = champ.querySelector("[contenteditable]")
        zone.focus()
        window.getSelection().removeAllRanges()
        const retour = document.execCommand("insertText", false, arguments[0])
        return { retour: retour, isBlank: champ.isBlank, value: String(champ.value) }
      })()
    JS

    assert_equal false, mesure["retour"],
      "execCommand a écrit sans plage de sélection : relire cette garde, le mécanisme a changé"
    assert_equal true, mesure["isBlank"],
      "l'éditeur tient du texte alors que la commande a échoué — value : #{mesure['value']}"
  end

  # Le geste D'APRÈS, joué dans le MÊME état. Il écrit, et l'éditeur le sait.
  test "sans plage de sélection, saisir_dans_lediteur! écrit quand même" do
    visit messagerie_ping_path(@conversation)
    editeur_pret!(CHAMP)
    page.execute_script("window.getSelection().removeAllRanges()")

    saisir_dans_lediteur!(CHAMP, "à jeudi")

    assert lediteur_tient?(CHAMP, "à jeudi"),
      "la saisie n'est pas arrivée jusqu'à l'état de Lexxy"
    # Et le PRODUIT le voit : c'est `isBlank` que lit `chat_composer_controller.js`
    # pour allumer « Envoyer ». Un texte présent dans le DOM mais absent de l'état
    # de l'éditeur laisserait ce bouton inerte — c'était le second rouge de `main`.
    assert_selector "[data-testid=ping-send]:not([disabled])", wait: ATTENTE_SERVEUR
  end

  # La saisie est IDEMPOTENTE : c'est ce qui autorise `rejouer_le_geste!` à la
  # rejouer sans produire un texte doublé (le faux vert que l'ancien
  # `frapper_dans_lediteur!` évitait par un `innerHTML = ""` écrit dans le dos de
  # Lexical).
  test "rejouer la saisie remplace, ne double pas" do
    visit messagerie_ping_path(@conversation)
    editeur_pret!(CHAMP)

    3.times { saisir_dans_lediteur!(CHAMP, "à jeudi") }

    texte = page.evaluate_script(<<~JS)
      (() => {
        const bac = document.createElement("div")
        bac.innerHTML = String(document.querySelector(#{CHAMP.to_json}).value)
        return bac.textContent
      })()
    JS
    assert_equal "à jeudi", texte.to_s.tr(" ", " ").strip
  end

  # `editeur_pret!` attend Lexical BRANCHÉ, pas seulement le nœud présent.
  # L'attribut est posé par Lexical lui-même dans `setRootElement`, la fonction
  # qui enregistre aussi ses écouteurs : c'est le signal « l'éditeur écoute ».
  test "l'éditeur est déclaré prêt sur le signal de Lexical, pas sur le nœud" do
    visit messagerie_ping_path(@conversation)
    editeur_pret!(CHAMP)

    assert_selector "#{CHAMP} [contenteditable][data-lexical-editor=true]", visible: :all
  end
end
