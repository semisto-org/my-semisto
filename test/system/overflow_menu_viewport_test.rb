require "application_system_test_case"

# #1084 — le ··· partagé : un déclencheur qui passe à la ligne sortait son
# panneau de l'écran.
#
# CE QUE CE BANC MESURE, ET POURQUOI IL NE RESSEMBLE PAS AUX AUTRES.
#
# `shared/_overflow_menu` ancre son panneau sur son déclencheur, en `right-0`
# par défaut : le bord DROIT du panneau se colle au bord droit du bouton, et le
# panneau pousse vers la GAUCHE. Tant que le bouton a de la place devant lui,
# tout va bien. Une rangée de contrôles qui se replie sur un écran étroit la lui
# retire d'un coup : le ··· se retrouve EN TÊTE de ligne, et le panneau part
# dans le vide.
#
# Mesuré le 2026-09-03 (issue #1084) sur l'écran To-dos à 390 px : panneau rendu
# à **x = −203 px**. Le défaut est INVISIBLE À `assert_selector`, exactement
# comme celui de #1053 : le nœud existe, il a une boîte, Capybara le dit
# « visible ». Ce banc ne demande donc pas si le panneau est là. Il demande OÙ
# il est (`getBoundingClientRect`) et QUI reçoit le clic à son aplomb
# (`document.elementFromPoint`) — les deux seules questions auxquelles le défaut
# répondait mal.
#
# ── POURQUOI LE BANC POSE LUI-MÊME LA GÉOMÉTRIE ──────────────────────────────
#
# Le cas de référence de #1084 est une GÉOMÉTRIE — « un déclencheur en tête
# d'une rangée repliée » — et non un écran. L'écran To-dos la portait le
# 2026-09-03 ; #1035 l'a écartée POUR SON ÉCRAN en alignant ses contrôles à
# droite (`justify-end`, todosets/show.html.erb), ce qui remet le ··· au bord
# droit où l'ancrage a un sens. Le partial partagé, lui, est resté nu : c'est le
# constat qui a ouvert l'issue.
#
# Un banc qui se contenterait de regarder l'écran d'aujourd'hui serait donc vert
# pour une raison qui n'est pas la sienne, et le resterait le jour où une autre
# rangée repliée ramènerait le défaut. On REMET donc la géométrie en place, par
# le seul geste qui l'avait écartée — retirer `justify-end` de la rangée — et on
# VÉRIFIE d'abord qu'elle est bien revenue (le déclencheur doit réellement être
# en tête de ligne) avant de mesurer quoi que ce soit. Le panneau, lui, n'est
# jamais touché : ce qu'on éprouve est bien le chrome partagé.
#
# Aux DEUX largeurs, parce qu'un remède qui recalerait tout le monde casserait
# les menus qui vont bien : au bureau, l'ancrage à droite doit rester intact, au
# pixel près.
class OverflowMenuViewportTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Jardin Dupont", kind: "design", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @set = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    Recording.compose!(bucket: @project, creator: @user, parent: @set,
                       recordable: Todolist.new, title: "Préparation du terrain")
  end

  # Le ··· de l'outil To-dos : `panel_class: "min-w-[17rem]"`, 272 px rendus —
  # le plus large des menus de cet écran, donc celui qui déborde le plus.
  OUTIL = "[data-testid=overflow-trigger][aria-label='Actions de cet outil']".freeze
  # …et le témoin de non-régression : le ··· de la barre permanente, déjà collé
  # au bord droit de son en-tête. Lui n'a jamais eu besoin d'aide.
  BARRE = "[data-testid=overflow-trigger][aria-label=\"Plus d'actions\"]".freeze

  # Replace le déclencheur dans sa rangée : `justify-end` (l'écran d'aujourd'hui)
  # → `justify-start` (la géométrie de #1084) ou `justify-center` (celle qui
  # départage les deux remèdes possibles, cf. le commentaire du contrôleur).
  DEPLACER = <<~JS.freeze
    ((declencheur, classe) => {
      const rangee = declencheur.closest('.flex-wrap')
      rangee.classList.remove('justify-end', 'justify-start', 'justify-center')
      rangee.classList.add(classe)
      return rangee.className
    })(arguments[0], arguments[1])
  JS

  # LA SONDE. Rectangle du panneau ouvert, largeur RÉELLE du viewport, et
  # l'élément que la page dit recevoir un clic en cinq points du panneau.
  #
  # Les quatre coins sont sondés EN RETRAIT de 14 px : le panneau porte
  # `rounded-xl` (12 px de rayon), et le pixel du coin exact n'appartient donc à
  # aucune surface peinte — le sonder rendrait le fond de la page sur un menu
  # parfaitement placé, et le banc mentirait dans l'autre sens.
  SONDE = <<~JS.freeze
    ((declencheur) => {
      const bloc = declencheur.closest('[data-controller~="overflow-menu"]')
      const panneau = bloc.querySelector('[data-overflow-menu-target=panel]')
      const r = panneau.getBoundingClientRect()
      const t = declencheur.getBoundingClientRect()
      const retrait = 14

      const points = {
        centre: [ r.left + r.width / 2, r.top + r.height / 2 ],
        "haut-gauche": [ r.left + retrait, r.top + retrait ],
        "haut-droite": [ r.right - retrait, r.top + retrait ],
        "bas-gauche": [ r.left + retrait, r.bottom - retrait ],
        "bas-droite": [ r.right - retrait, r.bottom - retrait ]
      }
      const recu = {}
      for (const nom of Object.keys(points)) {
        const x = Math.round(points[nom][0]), y = Math.round(points[nom][1])
        const el = document.elementFromPoint(x, y)
        recu[nom] = {
          dedans: !!el && panneau.contains(el),
          quoi: el ? (el.getAttribute('data-testid') ||
                      (el.tagName.toLowerCase() + '.' + String(el.className || '').split(' ')[0])) : 'rien',
          x: x, y: y
        }
      }

      return {
        x: Math.round(r.left), droite: Math.round(r.right), largeur: Math.round(r.width),
        haut: Math.round(r.top), bas: Math.round(r.bottom),
        vue: document.documentElement.clientWidth, fenetre: window.innerWidth,
        declencheurGauche: Math.round(t.left), declencheurDroite: Math.round(t.right),
        recu: recu
      }
    })(arguments[0])
  JS

  # Le panneau grandit depuis son coin d'ancrage (`.tn-menu`, 250 ms) : mesurer
  # pendant la transition rendrait la boîte TRANSFORMÉE, pas la boîte posée. On
  # attend donc le signal — opacité pleine, transformation à l'identité —
  # jamais une durée.
  STABLE = <<~JS.freeze
    ((declencheur) => {
      const bloc = declencheur.closest('[data-controller~="overflow-menu"]')
      const panneau = bloc.querySelector('[data-overflow-menu-target=panel]')
      if (panneau.hidden) return false
      const s = getComputedStyle(panneau)
      return s.opacity === '1' && (s.transform === 'none' || s.transform === 'matrix(1, 0, 0, 1, 0, 0)')
    })(arguments[0])
  JS

  # #1350 — la sonde de stabilité REFAIT SA CAPTURE à chaque tour : elle est
  # jouée pendant que le panneau s'anime, c'est-à-dire pendant le seul moment où
  # le nœud peut être remplacé sous elle. Le nœud rendu ensuite est pris une fois
  # la stabilité acquise, donc après le dernier rendu.
  def ouvrir_le_menu!(selecteur)
    js_click selecteur
    attendre_en_base!("le panneau de #{selecteur} ne s'est jamais stabilisé") do
      sur_le_noeud_vivant!("panneau de #{selecteur}") { page.evaluate_script(STABLE, find(selecteur)) }
    end
    find(selecteur)
  end

  # LES DEUX QUESTIONS, dans l'ordre où on veut les lire : « où est le panneau »,
  # puis « qui reçoit le clic ». La première nomme le défaut, la seconde prouve
  # qu'il coûte l'usage.
  def exiger_dans_la_fenetre!(element, largeur)
    r = page.evaluate_script(SONDE, element)

    assert r["x"] >= 0,
      "à #{largeur} px, le panneau sort de l'écran par la gauche : x = #{r['x']} px " \
      "(largeur #{r['largeur']}, déclencheur #{r['declencheurGauche']}→#{r['declencheurDroite']})"
    assert r["droite"] <= r["vue"],
      "à #{largeur} px, le panneau sort de l'écran par la droite : bord droit à #{r['droite']} px " \
      "pour un viewport de #{r['vue']} px"

    r["recu"].each do |nom, point|
      assert point["dedans"],
        "à #{largeur} px, un clic en (#{point['x']}, #{point['y']}) — #{nom} du panneau — " \
        "atterrit sur « #{point['quoi']} », pas dans le menu"
    end
    r
  end

  test "à 390 px, un ··· en tête de rangée repliée garde tout son panneau dans la fenêtre" do
    sign_in_as @user
    visit todoset_path(@set, ancienne: 1)
    assert_selector OUTIL

    en_mobile do |viewport|
      assert_equal 390, viewport, "le viewport doit vraiment faire 390 px, sinon la mesure ment"
      page.execute_script(DEPLACER, find(OUTIL), "justify-start")

      element = ouvrir_le_menu!(OUTIL)
      # La capture est prise AVANT les assertions, à dessein : c'est la preuve
      # qu'on veut voir quand le banc est rouge, et Rails ne photographie un
      # échec qu'en teardown — l'émulation CDP est alors déjà levée, et la
      # capture montre un bureau qui ne prouve rien.
      puts "SHOT 390: #{page.save_screenshot(Rails.root.join('tmp/screenshots/1084-tete-de-ligne-390.png').to_s)}"
      r = exiger_dans_la_fenetre!(element, 390)

      # La géométrie qui CRÉE le défaut doit être celle qu'on mesure : sans
      # cette garde, un banc qui aurait perdu son déplacement passerait au vert
      # en ne prouvant rien.
      assert r["declencheurDroite"] < r["largeur"],
        "le déclencheur n'est pas en tête de ligne (il s'arrête à #{r['declencheurDroite']} px, " \
        "le panneau fait #{r['largeur']} px) : ce banc ne mesure plus le cas de #1084"
    end
  end

  test "à 390 px, un ··· au milieu de sa rangée tient aussi — la bascule d'alignement n'aurait pas suffi" do
    sign_in_as @user
    visit todoset_path(@set, ancienne: 1)
    assert_selector OUTIL

    en_mobile do |viewport|
      assert_equal 390, viewport
      page.execute_script(DEPLACER, find(OUTIL), "justify-center")

      element = ouvrir_le_menu!(OUTIL)
      r = exiger_dans_la_fenetre!(element, 390)

      # C'est LE cas qui départage les deux remèdes, et il mérite d'être gelé :
      # ancré à droite le panneau déborde par la gauche, ancré à gauche il
      # déborderait par la droite (272 px de panneau posés à partir du
      # déclencheur, dans une fenêtre de 390). Seule une contrainte au viewport
      # le fait tenir des deux côtés à la fois.
      assert r["declencheurGauche"] > 0 && r["declencheurDroite"] < r["vue"],
        "le déclencheur doit être au milieu de la rangée (#{r['declencheurGauche']}→" \
        "#{r['declencheurDroite']} px), sinon ce banc ne départage plus rien"
      assert r["declencheurGauche"] + r["largeur"] > r["vue"],
        "à #{r['declencheurGauche']} px, un panneau de #{r['largeur']} px devrait déborder par la " \
        "droite si on se contentait de basculer l'ancrage — sinon ce banc ne prouve pas le choix"
    end
  end

  test "au bureau, l'ancrage à droite reste intact au pixel près" do
    sign_in_as @user
    visit todoset_path(@set, ancienne: 1)
    assert_selector OUTIL

    element = ouvrir_le_menu!(OUTIL)
    r = exiger_dans_la_fenetre!(element, 1440)

    # LA non-régression : là où il y a la place, rien ne bouge — le bord droit
    # du panneau reste collé au bord droit du déclencheur, exactement comme
    # `right-0` le veut, et AUCUN style en ligne n'est posé.
    assert_equal r["declencheurDroite"], r["droite"],
      "au bureau, le panneau ne doit PAS être recalé : bord droit à #{r['droite']} px " \
      "alors que le déclencheur s'arrête à #{r['declencheurDroite']} px"
    assert_equal "", page.evaluate_script(<<~JS, element).to_s
      ((d) => d.closest('[data-controller~="overflow-menu"]')
                .querySelector('[data-overflow-menu-target=panel]').style.left)(arguments[0])
    JS
  end

  test "à 390 px, un ··· déjà bien placé n'est pas recalé" do
    sign_in_as @user
    visit todoset_path(@set, ancienne: 1)
    assert_selector BARRE

    en_mobile do |viewport|
      assert_equal 390, viewport
      element = ouvrir_le_menu!(BARRE)
      r = exiger_dans_la_fenetre!(element, 390)

      assert_equal r["declencheurDroite"], r["droite"],
        "le ··· de la barre permanente tient dans l'écran sans aide : il ne doit pas bouger " \
        "(bord droit du panneau #{r['droite']} px, du déclencheur #{r['declencheurDroite']} px)"
    end
  end
end
