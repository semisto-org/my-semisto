require "application_system_test_case"

# #1206 — LES TROIS ÉCRANS DE MOT DE PASSE TIENNENT DANS UN TÉLÉPHONE.
#
# ISC-1232 se mesure, il ne se juge pas à l'œil : un écran « qui a l'air bien »
# sur une capture peut déborder de quelques pixels que personne ne voit tant
# qu'on ne fait pas glisser la page. La question posée ici est la seule qui
# compte — `scrollWidth` du document dépasse-t-il son `clientWidth` ? — et elle
# a une réponse chiffrée.
#
# Le défaut qu'elle attrape est réel et n'a rien de théorique : `.btn` porte
# `white-space: nowrap` (application.css), et « Envoyer les instructions de
# réinitialisation » mesure plus large que les ~310 px de contenu d'une carte
# `max-w-sm` à 390 px. Un bouton pleine largeur dont le libellé déborde pousse
# la page entière hors de l'écran. C'est pour cette mesure que `passwords/new`
# emploie un `<button>` repliable plutôt qu'un `<input type=submit>` — Chrome ne
# replie pas la valeur d'un bouton de formulaire.
class PasswordScreensTest < ApplicationSystemTestCase
  setup { @user = users(:one) }

  # Le document ET la carte : le débordement peut naître de l'un comme de
  # l'autre, et seul le premier se voit au doigt.
  MESURE = <<~JS.freeze
    (() => {
      const d = document.documentElement
      const carte = document.querySelector('[data-testid=ecran-compte]')
      const r = carte.getBoundingClientRect()
      return { scroll: d.scrollWidth, client: d.clientWidth, viewport: window.innerWidth,
               carte_gauche: r.left, carte_droite: r.right, carte_scroll: carte.scrollWidth,
               carte_client: carte.clientWidth }
    })()
  JS

  def assert_tient_a_390(screen)
    en_mobile do
      assert_selector "[data-testid=ecran-compte]", wait: ATTENTE_SERVEUR
      m = page.evaluate_script(MESURE)

      assert_equal 390, m["viewport"], "l'émulation CDP n'a pas pris"
      assert_operator m["scroll"], :<=, m["client"],
        "#{screen} déborde à 390 px : scrollWidth=#{m["scroll"]} > clientWidth=#{m["client"]}"
      assert_operator m["carte_scroll"], :<=, m["carte_client"],
        "#{screen} : la carte elle-même déborde (#{m["carte_scroll"]} > #{m["carte_client"]})"
      assert_operator m["carte_gauche"], :>=, 0, "#{screen} : la carte sort par la gauche"
      assert_operator m["carte_droite"], :<=, m["client"], "#{screen} : la carte sort par la droite"
    end
  end

  test "« mot de passe oublié » tient à 390 px" do
    visit new_password_path
    assert_tient_a_390 "passwords/new"
  end

  # LA CONTRE-MESURE. Une sonde de débordement qui n'a jamais vu un débordement
  # ne prouve rien : verte, elle peut l'être parce que la page va bien comme
  # parce qu'elle regarde à côté. On pose donc un débordement pour de vrai — un
  # `min-width` plus large que l'écran sur la carte — et on exige que la sonde
  # le voie. Le geste vit dans le navigateur, sur le style en ligne de la carte :
  # la vue n'est pas touchée, et rien ne survit au rechargement.
  #
  # Elle a déjà servi, et pas pour rien. J'avais d'abord écrit cette
  # contre-mesure en rendant le libellé du bouton insécable, persuadé que
  # « Envoyer les instructions de réinitialisation » débordait d'une carte de
  # 310 px. Le banc a répondu `scrollWidth=390, clientWidth=390` : pas de
  # débordement du tout, le libellé tient sur une ligne. Le remède que j'avais
  # posé dans la vue — un `<button>` au texte repliable — corrigeait un mal
  # inexistant et repliait le libellé sur deux lignes. Il est parti.
  test "la sonde de débordement voit vraiment un débordement" do
    visit new_password_path

    en_mobile do
      assert_selector "[data-testid=ecran-compte]", wait: ATTENTE_SERVEUR
      before = page.evaluate_script(MESURE)
      assert_operator before["scroll"], :<=, before["client"], "l'écran livré tient — c'est le point de départ"

      page.execute_script("document.querySelector('[data-testid=ecran-compte]').style.minWidth = '600px'")
      after = page.evaluate_script(MESURE)

      assert_operator after["scroll"], :>, after["client"],
        "une carte de 600 px dans un écran de 390 DOIT faire déborder la page — sinon la mesure " \
        "d'ISC-1232 ne mesure rien (scrollWidth=#{after["scroll"]}, clientWidth=#{after["client"]})"
    end
  end

  test "« modifier ton mot de passe » tient à 390 px" do
    visit edit_password_path(@user.password_reset_token)
    assert_tient_a_390 "passwords/edit"
  end

  test "« ce lien a expiré » tient à 390 px" do
    token = @user.invitation_token
    # Dans le fuseau du hub, comme le modèle : `travel` ajoute 10 jours de
    # 24 h, si bien qu'à moins de 10 jours du passage à l'heure d'hiver le
    # lien restait valide une heure de plus et le test rougissait.
    travel_to Time.zone.now + User::INVITATION_TOKEN_EXPIRES_IN + 1.minute do
      visit edit_password_path(token)
      assert_text I18n.t("ui.invitation_expired_title"), wait: ATTENTE_SERVEUR
      assert_tient_a_390 "passwords/expired"
    end
  end
end
