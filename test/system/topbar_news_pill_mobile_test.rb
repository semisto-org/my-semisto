require "application_system_test_case"

# LA PASTILLE « IL Y A DU NOUVEAU ! » À 390 px — retour Michael du 2026-09-18,
# capture à l'appui : le titre du shell et la pastille s'écrivent l'un SUR
# l'autre, et plus rien ne se lit.
#
# POURQUOI RIEN NE POUSSAIT RIEN. Le titre du shell est centré en
# `absolute left-1/2 -translate-x-1/2` (`_shell_header.html.erb`) : hors flux,
# donc aucun voisin ne peut le déplacer. Tant que la barre restait courte à
# droite, le centre était libre. Mais le lanceur de notifications n'avait de
# variante compacte que dans son état ÉTEINT (`hidden sm:inline` pour le mot,
# `sm:hidden` pour la cloche) ; ALLUMÉ, il rendait « Il y a du nouveau ! 👋 » à
# toutes les largeurs. Mesuré avant correctif à 390 px : pastille 193→374,
# titre 141→249 — cinquante-six pixels de recouvrement.
#
# C'est le même chevauchement que la ligne 25 du `_shell_header` croyait réglé
# en retirant la pastille hub. Il était seulement revenu par l'autre bout, ce
# qui est la raison d'être de ce banc : la prochaine fois, il rougira.
#
# Le point rouge, lui, reste à toutes les largeurs — c'est LUI qui porte
# l'information ; la phrase ne fait que l'écrire en toutes lettres.
class TopbarNewsPillMobileTest < ApplicationSystemTestCase
  setup do
    @moi = users(:one)
    @autre = users(:two)
    @hub = @moi.memberships.order(:created_at, :id).first.hub

    projet = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @moi)
    board = projet.install_tool!(kind: "message_board", name: "Annonces", creator: @moi).root_recording
    rec = Recording.compose!(bucket: projet, creator: @autre, parent: board,
                             recordable: Message.new, title: "Point météo")
    Notification.create!(recipient: @moi, actor: @autre, recording: rec, kind: "comment")
  end

  PASTILLE = "[data-testid=notif-launcher]".freeze

  # LA SONDE. Les deux rectangles, et leur intersection. Pas `assert_text` : le
  # texte était bel et bien présent pendant tout le défaut — c'est sa POSITION
  # qui le rendait illisible.
  def geometrie_de_la_barre
    page.evaluate_script(<<~JS, PASTILLE)
      ((selecteur) => {
        const pastille = document.querySelector(selecteur)
        const titre = Array.prototype.find.call(document.querySelectorAll('div'), function (d) {
          const c = (d.className || '').toString()
          return c.includes('absolute') && c.includes('left-1/2')
        })
        const p = pastille.getBoundingClientRect(), t = titre.getBoundingClientRect()
        return {
          viewport: window.innerWidth,
          pastille: { gauche: Math.round(p.left), droite: Math.round(p.right), largeur: Math.round(p.width) },
          titre: { gauche: Math.round(t.left), droite: Math.round(t.right) },
          recouvrement: Math.round(Math.max(0, Math.min(p.right, t.right) - Math.max(p.left, t.left)))
        }
      })(arguments[0])
    JS
  end

  test "à 390 px la pastille allumée ne recouvre plus le titre du shell" do
    sign_in_as @moi

    en_mobile do |largeur|
      visit root_path(ancienne: 1)
      assert_selector PASTILLE, wait: 5
      assert page.has_selector?("[data-testid=notif-launcher-dot]"),
        "le point rouge doit rester à toutes les largeurs : c'est lui qui dit qu'il y a du nouveau"

      g = geometrie_de_la_barre
      assert_equal largeur, g["viewport"],
        "le banc mesure une autre largeur que celle qu'il a demandée"

      assert_equal 0, g["recouvrement"],
        "la pastille (#{g['pastille']['gauche']}–#{g['pastille']['droite']}) recouvre encore le titre " \
        "(#{g['titre']['gauche']}–#{g['titre']['droite']}) sur #{g['recouvrement']} px"

      # 181 px avant correctif, sur une barre de 390 : la moitié de l'écran pour
      # un lanceur qui a déjà un point rouge pour parler.
      assert_operator g["pastille"]["largeur"], :<, largeur / 3,
        "la pastille prend #{g['pastille']['largeur']} px de large : elle n'a pas pris sa forme compacte"
    end
  end

  # L'INVARIANT INVERSE. Là où la place existe, la phrase reste écrite en toutes
  # lettres — c'est ce que vérifie déjà `notifications_sidebar_two_voices_test`,
  # et le correctif ne doit pas le lui retirer.
  # Sur grand écran, l'en-tête du haut est replié dans la barre du cadre : la
  # place existe sur tablette, où l'en-tête porte encore la pastille.
  test "sur tablette la pastille écrit toujours la phrase en toutes lettres" do
    sign_in_as @moi
    en_mobile(largeur: 800, hauteur: 1000) do
      visit root_path(ancienne: 1)
      assert_selector PASTILLE, wait: 5

      assert_equal "Il y a du nouveau", find(PASTILLE).text.strip
      assert_equal 0, geometrie_de_la_barre["recouvrement"],
        "la pastille recouvre le titre sur tablette"
    end
  end
end
