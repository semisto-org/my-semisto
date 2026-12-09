require "application_system_test_case"

# #1280 et #1281 — LES DEUX RETOURS SUR LES PANNEAUX FLOTTANTS, la même famille
# d'objets et le même remède (`popover_controller`), d'où un seul banc.
#
#   #1280 « Quand tu mets le premier message sur un canal (ex: chat), si l'on
#          clique sur les 3 points, il n'y a que la moitié qui s'affiche. »
#   #1281 « La fenêtre qui s'ouvre reste ouverte même si tu cliques ailleurs. »
#
# CE QUE CE BANC MESURE, ET POURQUOI IL NE RESSEMBLE PAS AUX AUTRES.
#
# Le défaut de #1280 est INVISIBLE À `assert_selector`, comme ceux de #1053 et
# #1084 : le panneau existe, il a une boîte, Capybara le dit « visible ». Ce
# qu'il n'a pas, c'est des PIXELS PEINTS — le fil du salon (`#campfire_lines`,
# `overflow-y-auto` en `flex-col-reverse`) le coupe net. On ne demande donc pas
# si le panneau est là : on demande OÙ il est (`getBoundingClientRect`) et QUI
# reçoit le clic à son aplomb (`document.elementFromPoint`), les deux seules
# questions auxquelles le défaut répondait mal.
#
# Relevé AVANT correctif, 1440×757, salon d'un seul message :
#   fil     haut=157  bas=561
#   panneau haut=540  bas=853  (313 px de haut, 21 px visibles)
#   elementFromPoint au milieu du panneau → `main.mx-auto`, la page DERRIÈRE.
class PanneauxFlottantsTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @chat = @project.install_tool!(kind: "campfire", name: "Chat", creator: @user).root_recording
    @chat.recordable.lines.create!(creator: @user, body: "Premier message du salon")
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    @message = Recording.compose!(bucket: @project, creator: @user, parent: board, recordable: Message.new, title: "Belle récolte")
  end

  MENU_SALON = "[data-testid=campfire-line-menu]".freeze
  ABONNES = "[data-testid=subscribers]".freeze

  # LA SONDE. Le rectangle du panneau ouvert, celui du conteneur qui rogne, et
  # l'élément que la page dit recevoir un clic en trois points du panneau.
  #
  # Les points sont sondés EN RETRAIT de 14 px du haut et du bas : le panneau
  # porte `rounded-xl` (12 px de rayon) et le pixel du bord exact n'appartient à
  # aucune surface peinte — le sonder rendrait le fond de la page sur un menu
  # parfaitement placé, et le banc mentirait dans l'autre sens.
  SONDE = <<~JS.freeze
    ((selecteurDetails, selecteurCoupe) => {
      const details = document.querySelector(selecteurDetails)
      const panneau = Array.prototype.find.call(details.children, function (e) {
        if (e.tagName === 'SUMMARY') return false
        const p = getComputedStyle(e).position
        return p === 'absolute' || p === 'fixed'
      })
      const coupe = document.querySelector(selecteurCoupe)
      const r = panneau.getBoundingClientRect()
      const c = coupe.getBoundingClientRect()
      const d = details.querySelector('summary').getBoundingClientRect()
      const recu = {}
      const points = [ [ 'haut', r.top + 14 ], [ 'milieu', (r.top + r.bottom) / 2 ], [ 'bas', r.bottom - 14 ] ]
      for (let i = 0; i < points.length; i++) {
        const x = Math.round(r.left + r.width / 2), y = Math.round(points[i][1])
        const el = document.elementFromPoint(x, y)
        recu[points[i][0]] = {
          dedans: !!el && panneau.contains(el),
          quoi: el ? (el.getAttribute('data-testid') || (el.tagName.toLowerCase() + '.' + String(el.className || '').split(' ')[0])) : 'rien',
          x: x, y: y
        }
      }
      return {
        gauche: Math.round(r.left), droite: Math.round(r.right),
        haut: Math.round(r.top), bas: Math.round(r.bottom),
        largeur: Math.round(r.width), hauteur: Math.round(r.height),
        coupeHaut: Math.round(c.top), coupeBas: Math.round(c.bottom),
        declencheurHaut: Math.round(d.top), declencheurBas: Math.round(d.bottom),
        coupeOverflow: getComputedStyle(coupe).overflowY,
        position: getComputedStyle(panneau).position,
        vue: { largeur: document.documentElement.clientWidth, hauteur: document.documentElement.clientHeight },
        recu: recu
      }
    })(arguments[0], arguments[1])
  JS


  # Au-dessus de `sm`, le ··· d'une ligne de chat ne se PEINT qu'au survol
  # (`sm:opacity-0 sm:group-hover:opacity-100`) : Capybara le dit invisible, d'où
  # `visible: :all`. Un élément à opacité nulle reste parfaitement cliquable —
  # il n'est pas retiré du hit-testing —, et `js_click` le vérifie avant de
  # cliquer : si quoi que ce soit le recouvrait vraiment, le banc le dirait.
  def ouvrir_le_menu_du_salon!
    return if has_selector?("#{MENU_SALON}[open]", visible: :all, wait: 0)
    # `> summary` et non ` summary` : le panneau du ··· contient lui-même des
    # `<details>` (« Copier le lien »), invisibles tant qu'il est replié mais que
    # `visible: :all` ramasse aussi. Trois poignées pour un menu, et Capybara
    # refuse de choisir.
    js_click "#{MENU_SALON} > summary", visible: :all
    assert_selector "#{MENU_SALON}[open]", visible: :all, wait: ATTENTE_SERVEUR
  end

  # Les deux questions, dans l'ordre où on veut les lire : « qui reçoit le clic »
  # d'abord — c'est la question à laquelle le rognage répondait mal, et son
  # échec NOMME le coupable (le fil du salon) —, puis « où est le panneau », qui
  # attrape le débordement de fenêtre que le même geste produit.
  def exiger_entier_a_lecran!(r, largeur)
    perdus = r["recu"].reject { |_, point| point["dedans"] }
    assert perdus.empty?,
      "à #{largeur} px, #{perdus.size} des #{r['recu'].size} points sondés du panneau ne reçoivent " \
      "pas le clic : #{perdus.map { |nom, p| "#{nom} (#{p['x']}, #{p['y']}) → « #{p['quoi']} »" }.join(' · ')} " \
      "— panneau #{r['haut']}→#{r['bas']} (#{r['hauteur']} px), conteneur à défilement " \
      "#{r['coupeHaut']}→#{r['coupeBas']}"

    assert r["haut"] >= 0,
      "à #{largeur} px, le panneau sort de l'écran par le haut : haut = #{r['haut']} px (hauteur #{r['hauteur']})"
    assert r["bas"] <= r["vue"]["hauteur"],
      "à #{largeur} px, le panneau sort de l'écran par le bas : bas à #{r['bas']} px " \
      "pour une fenêtre de #{r['vue']['hauteur']} px (hauteur du panneau #{r['hauteur']})"
    assert r["gauche"] >= 0,
      "à #{largeur} px, le panneau sort de l'écran par la gauche : gauche = #{r['gauche']} px"
    assert r["droite"] <= r["vue"]["largeur"],
      "à #{largeur} px, le panneau sort de l'écran par la droite : bord droit à #{r['droite']} px " \
      "pour un viewport de #{r['vue']['largeur']} px"
  end

  # La garde qui empêche ce banc de devenir vert pour une raison qui n'est pas la
  # sienne : si le fil cessait d'être un conteneur à défilement, ou si le message
  # cessait d'être collé à son pied, il n'y aurait plus de #1280 à mesurer. Elle
  # interroge le DÉCLENCHEUR, jamais le panneau — le panneau, lui, est ce que le
  # correctif déplace.
  def exiger_la_geometrie_du_defaut!(r)
    assert_equal "auto", r["coupeOverflow"],
      "le fil du salon n'est plus un conteneur à défilement : ce banc ne mesure plus le cas de #1280"
    assert r["coupeBas"] - r["declencheurBas"] < r["hauteur"],
      "le ··· n'est plus collé au pied du fil : il reste #{r['coupeBas'] - r['declencheurBas']} px " \
      "sous lui pour un panneau de #{r['hauteur']} px — ce banc ne mesure plus le cas de #1280"
  end

  test "#1280 — le ··· du premier message d'un salon s'affiche en entier, pas rogné par le fil" do
    sign_in_as @user
    visit messagerie_salon_path(@chat)
    assert_selector "[data-testid=campfire-line]"

    ouvrir_le_menu_du_salon!
    r = page.evaluate_script(SONDE, MENU_SALON, "#campfire_lines")
    exiger_la_geometrie_du_defaut! r
    exiger_entier_a_lecran! r, r["vue"]["largeur"]
  end

  test "#1280 — à 390 px aussi, le ··· du premier message tient tout entier" do
    sign_in_as @user
    visit messagerie_salon_path(@chat)
    assert_selector "[data-testid=campfire-line]"

    en_mobile do |viewport|
      assert_equal 390, viewport, "le viewport doit vraiment faire 390 px, sinon la mesure ment"
      ouvrir_le_menu_du_salon!
      r = page.evaluate_script(SONDE, MENU_SALON, "#campfire_lines")
      exiger_la_geometrie_du_defaut! r
      exiger_entier_a_lecran! r, 390
    end
  end

  test "#1281 — le panneau des abonnés se referme au clic ailleurs dans la page" do
    sign_in_as @user
    visit message_path(@message)
    assert_selector ABONNES

    ouvrir_le_tiroir! ABONNES
    # Le clic « ailleurs » porte sur le TITRE du message : un nœud inerte, loin
    # du panneau, et que personne ne confondra avec un geste de fermeture. Il
    # passe par `js_click` — le clic Selenium natif se perd sur ce projet
    # (#1073), et un banc qui rougirait pour un clic avalé n'apprendrait rien.
    js_click "h1", text: "Belle récolte"
    assert_no_selector "#{ABONNES}[open]", visible: :all, wait: ATTENTE_SERVEUR
  end

  # L'invariant de #1084, transposé : là où l'ancrage CSS tient, RIEN ne bouge.
  # Le panneau des abonnés d'un message n'a aucun ancêtre qui le rogne — le
  # contrôleur ne doit lui poser aucun style en ligne, sans quoi la moindre
  # retouche de la vue serait écrasée par du JavaScript.
  test "un panneau qui a la place garde exactement la position que la vue lui a donnée" do
    sign_in_as @user
    visit message_path(@message)
    assert_selector ABONNES

    ouvrir_le_tiroir! ABONNES
    pose = page.evaluate_script(<<~JS, ABONNES)
      ((selecteur) => {
        const details = document.querySelector(selecteur)
        const panneau = Array.prototype.find.call(details.children, function (e) {
          if (e.tagName === 'SUMMARY') return false
          const p = getComputedStyle(e).position
          return p === 'absolute' || p === 'fixed'
        })
        return { enLigne: panneau.getAttribute('style') || '', position: getComputedStyle(panneau).position }
      })(arguments[0])
    JS
    assert_equal "", pose["enLigne"],
      "le contrôleur a posé des styles en ligne sur un panneau qui tenait déjà : #{pose['enLigne']}"
    assert_equal "absolute", pose["position"],
      "le panneau a quitté son ancrage CSS alors qu'il avait la place"
  end

  # ── #1314 — LES PANNEAUX QUE #1281 N'AVAIT PAS PRIS ─────────────────────────
  #
  # #1281 n'a posé `popover` que sur les deux panneaux que les retours
  # NOMMAIENT — le ··· d'une ligne de chat et « N abonnés ». Le relevé du
  # 2026-09-18 (`<details>` dont un enfant direct est positionné, sans
  # `data-controller`) en trouvait neuf autres, plus quatre de la même famille
  # que la sonde automatique n'avait pas vus. Tous des MENUS : ils recouvrent la
  # page, et rien ne les refermait qu'un second clic sur leur propre poignée.
  #
  # TROIS ÉCRANS, ET PAS TROIS FOIS LE MÊME. Le critère demande « au moins trois
  # écrans distincts », et l'intérêt de trois n'est pas le compte : c'est que le
  # panneau y arrive par trois chemins différents — une page d'outil (le
  # « + Nouveau » d'un dossier), une page de hub (le menu Auteur de la
  # recherche), et le chrome de l'accueil (la goutte de teinte, rendue par un
  # partiel partagé). Un correctif qui ne tiendrait que dans un seul de ces
  # contextes rougirait ici.
  #
  # PREUVE PAR MUTATION, faite avant de livrer : le contrôleur `popover` retiré
  # des trois vues, les trois tests échouent en disant « le panneau … est resté
  # ouvert ». Remis, ils passent.

  # Le geste, écrit une fois. `> summary` et non ` summary` : plusieurs de ces
  # panneaux contiennent leurs PROPRES `<details>` (le « Renommer » d'une
  # colonne, les exports d'une palette), que `visible: :all` ramasserait aussi —
  # et Capybara refuse alors de choisir entre trois poignées.
  #
  # Le clic « ailleurs » passe par `js_click` : le clic Selenium natif se perd
  # sur ce projet (#1073), et un banc qui rougirait pour un clic avalé
  # n'apprendrait rien. `js_click` vérifie en plus le hit-testing réel, donc il
  # refuse de cliquer un nœud qu'une personne ne pourrait pas atteindre.
  def exiger_fermeture_au_clic_dehors!(panneau, ailleurs, **ou)
    assert_selector panneau, visible: :all, wait: ATTENTE_SERVEUR
    js_click "#{panneau} > summary", visible: :all
    assert has_selector?("#{panneau}[open]", visible: :all, wait: ATTENTE_SERVEUR),
           "le panneau #{panneau} ne s'est pas ouvert : le clic sur son <summary> n'a pas porté"

    js_click ailleurs, **ou
    assert has_no_selector?("#{panneau}[open]", visible: :all, wait: ATTENTE_SERVEUR),
           "le panneau #{panneau} est resté ouvert après un clic sur #{ailleurs} — " \
           "le contrôleur `popover` manque sur son `<details>` (#1314)"
  end

  # Et l'autre moitié du geste : Échap. Le critère la nomme au même titre que le
  # clic, et c'est la seule sortie au clavier — sans elle, un panneau ouvert
  # piège la navigation au Tab.
  def exiger_fermeture_a_echap!(panneau)
    js_click "#{panneau} > summary", visible: :all
    assert has_selector?("#{panneau}[open]", visible: :all, wait: ATTENTE_SERVEUR),
           "le panneau #{panneau} ne s'est pas ouvert : le clic sur son <summary> n'a pas porté"

    find("body").send_keys(:escape)
    assert has_no_selector?("#{panneau}[open]", visible: :all, wait: ATTENTE_SERVEUR),
           "le panneau #{panneau} est resté ouvert après Échap (#1314)"
  end

  test "#1314 — le menu « + Nouveau » d'un dossier se referme au clic ailleurs et à Échap" do
    vault = @project.install_tool!(kind: "vault", name: "Docs et fichiers", creator: @user).root_recording
    sign_in_as @user
    visit vault_path(vault)
    assert_selector "h1", text: vault.title, wait: ATTENTE_SERVEUR

    # Le titre du dossier : un nœud inerte, loin du menu, et que personne ne
    # confondra avec un geste de fermeture.
    exiger_fermeture_au_clic_dehors! "[data-testid='vault-new-menu']", "h1", text: vault.title
    exiger_fermeture_a_echap! "[data-testid='vault-new-menu']"
  end

  test "#1314 — le menu Auteur de la recherche se referme au clic ailleurs et à Échap" do
    sign_in_as @user
    visit search_path(q: "Belle")
    assert_selector "[data-testid=search-filters]", wait: ATTENTE_SERVEUR

    exiger_fermeture_au_clic_dehors! "[data-testid=search-author-menu]", "h1"
    exiger_fermeture_a_echap! "[data-testid=search-author-menu]"
  end

  test "#1314 — la goutte de teinte de l'accueil se referme au clic ailleurs et à Échap" do
    sign_in_as @user
    visit projects_path
    assert_selector "[data-testid=tint-picker]", wait: ATTENTE_SERVEUR

    # Le titre de l'accueil : rien de cliquable.
    exiger_fermeture_au_clic_dehors! "[data-testid=tint-picker]", "h1"
    exiger_fermeture_a_echap! "[data-testid=tint-picker]"
  end

  # L'invariant de #1084 gelé sur un des panneaux de #1314, comme le demande le
  # critère : le menu Auteur de la recherche a la place (ancré à GAUCHE, en haut
  # d'une page qui ne rogne rien), donc `popover` ne doit RIEN lui poser en
  # ligne. Sans cette garde, le contrôleur pourrait se mettre à recaler tous les
  # panneaux « par sécurité » et écraser silencieusement l'ancrage des treize
  # vues qu'on vient de câbler.
  test "#1314 — un des panneaux câblés garde exactement la position que sa vue lui a donnée" do
    sign_in_as @user
    visit search_path(q: "Belle")
    assert_selector "[data-testid=search-author-menu]", wait: ATTENTE_SERVEUR

    js_click "[data-testid=search-author-menu] > summary", visible: :all
    assert has_selector?("[data-testid=search-author-menu][open]", visible: :all, wait: ATTENTE_SERVEUR),
           "le menu Auteur ne s'est pas ouvert : le clic sur son <summary> n'a pas porté"

    pose = page.evaluate_script(<<~JS, "[data-testid=search-author-menu]")
      ((selecteur) => {
        const details = document.querySelector(selecteur)
        const panneau = Array.prototype.find.call(details.children, function (e) {
          if (e.tagName === 'SUMMARY') return false
          const p = getComputedStyle(e).position
          return p === 'absolute' || p === 'fixed'
        })
        const r = panneau.getBoundingClientRect()
        return {
          enLigne: panneau.getAttribute('style') || '',
          position: getComputedStyle(panneau).position,
          haut: Math.round(r.top), bas: Math.round(r.bottom),
          vue: document.documentElement.clientHeight
        }
      })(arguments[0])
    JS
    assert pose["bas"] <= pose["vue"],
      "le menu Auteur déborde de la fenêtre (#{pose['haut']}→#{pose['bas']} pour #{pose['vue']} px) : " \
      "ce banc ne mesure plus le cas « il a la place »"
    assert_equal "", pose["enLigne"],
      "le contrôleur a posé des styles en ligne sur un panneau qui tenait déjà : #{pose['enLigne']}"
    assert_equal "absolute", pose["position"],
      "le panneau a quitté son ancrage CSS alors qu'il avait la place"
  end
end
