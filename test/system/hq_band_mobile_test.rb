require "application_system_test_case"

# LE BANDEAU DU QG À 390 px — retour Michael du 2026-09-18, capture à l'appui :
# « sur mobile, le bloc QG n'est pas bien rendu, ce n'est pas lisible ».
#
# CE QUE LE DÉFAUT ÉTAIT, ET POURQUOI `flex-wrap` NE SUFFISAIT PAS.
#
# La rangée du bandeau enveloppait déjà (`flex-wrap`), mais sa colonne de texte
# est `flex-1` — c'est-à-dire `flex: 1 1 0%` — avec `min-w-0` : une boîte qui se
# rétrécit INDÉFINIMENT plutôt que de pousser quoi que ce soit à la ligne. Rien
# ne débordant jamais, l'enveloppement ne se déclenchait jamais non plus.
#
# Relevé AVANT correctif, 390 px, un hub au nom long : bandeau 358 px, icône 48,
# colonne de texte **122**, visages 102 — les trois sur une seule bande. D'où ce
# que montre la capture : le libellé « LE QG DU HUB » cassé en trois lignes, le
# nom du hub tronqué à « Sem… », et la phrase rendue à un mot par ligne.
#
# CE QUE CE BANC MESURE. Pas « le bandeau est-il là » — il l'a toujours été, et
# `assert_selector` le disait visible pendant tout le défaut. Il mesure la
# GÉOMÉTRIE : la bande verticale qu'occupe chaque bloc, et la largeur qui reste
# au texte. Les deux seules questions auxquelles le défaut répondait mal.
class HqBandMobileTest < ApplicationSystemTestCase
  # Le cas du retour, pas un cas commode : un nom de hub qui a besoin de place,
  # et assez de membres pour que la pile des visages pousse un « +N ».
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @hub.update!(name: "Semisto Wallonie")
    @qg = @hub.ensure_hq!(@user)

    12.times do |i|
      membre = User.create!(email_address: "membre#{i}@example.test",
                            first_name: "Membre", last_name: "N#{i}",
                            password: "azerty123456")
      @hub.memberships.find_or_create_by!(user: membre) { |m| m.role = "member" }
      @qg.project_memberships.find_or_create_by!(user: membre)
    end
  end

  BANDEAU = "[data-testid=home-hq-band]".freeze

  # LA SONDE. Pour chacun des trois blocs de la rangée : son rectangle, et la
  # bande verticale qu'il occupe. Deux blocs « partagent une bande » quand leurs
  # intervalles [haut, bas] se recoupent — le bon critère ici, puisque
  # `items-center` aligne les centres et non les bords : comparer les `top`
  # ferait rougir un desktop parfaitement sain.
  def geometrie_du_bandeau
    page.evaluate_script(<<~JS, BANDEAU)
      ((selecteur) => {
        const bandeau = document.querySelector(selecteur)
        const rangee = bandeau.querySelector('div.relative.flex')
        const blocs = Array.prototype.map.call(rangee.children, function (enfant) {
          const r = enfant.getBoundingClientRect()
          return { gauche: Math.round(r.left), largeur: Math.round(r.width),
                   haut: Math.round(r.top), bas: Math.round(r.bottom) }
        })
        const nom = rangee.children[1].querySelector('div.truncate')
        return {
          viewport: window.innerWidth,
          bandeau: Math.round(bandeau.getBoundingClientRect().width),
          blocs: blocs,
          texte: blocs[1].largeur,
          nomTronque: nom.scrollWidth > nom.clientWidth + 1
        }
      })(arguments[0])
    JS
  end

  def se_recouvrent?(a, b)
    a["haut"] < b["bas"] && b["haut"] < a["bas"]
  end

  test "à 390 px les visages prennent leur propre ligne et rendent sa largeur au texte" do
    sign_in_as @user

    en_mobile do |largeur|
      visit root_path(ancienne: 1)
      assert_selector BANDEAU

      g = geometrie_du_bandeau
      icone, texte, visages = g["blocs"]

      assert_equal largeur, g["viewport"],
        "le banc mesure une autre largeur que celle qu'il a demandée"

      refute se_recouvrent?(texte, visages),
        "les visages partagent encore la bande du texte (texte #{texte['haut']}–#{texte['bas']}, " \
        "visages #{visages['haut']}–#{visages['bas']}) : la rangée n'a pas enveloppé"

      assert se_recouvrent?(icone, texte),
        "l'icône a quitté la ligne du texte : le bandeau s'empile sur trois lignes au lieu de deux"

      # 122 px sur 358 avant correctif, soit 34 %. La moitié du bandeau est le
      # seuil sous lequel la phrase retombe à un mot par ligne.
      assert_operator g["texte"], :>, g["bandeau"] / 2,
        "la colonne de texte ne fait que #{g['texte']} px sur #{g['bandeau']} : " \
        "c'est la largeur qui rendait la phrase illisible"

      refute g["nomTronque"],
        "le nom du hub est encore tronqué faute de place"
    end
  end

  # L'INVARIANT INVERSE. Le correctif ne doit rien changer là où la place ne
  # manquait pas : au-dessus de `sm`, les trois blocs partagent une seule bande.
  test "en desktop les trois blocs restent sur une seule bande" do
    sign_in_as @user
    visit root_path(ancienne: 1)
    assert_selector BANDEAU

    g = geometrie_du_bandeau
    icone, texte, visages = g["blocs"]

    assert se_recouvrent?(icone, texte), "l'icône a quitté la bande du texte en desktop"
    assert se_recouvrent?(texte, visages), "les visages ont quitté la bande du texte en desktop"
    assert_operator visages["gauche"], :>, texte["gauche"],
      "les visages ne sont plus à droite du texte"
  end
end
