require "application_system_test_case"

# Les packs d'inscription de la formation. Depuis ISC-842 ils se lisent ET s'écrivent
# depuis la page de l'outil « Formation » du projet : prix groupé, tarifs inclus,
# économie, sélections des participants (flux multi-packs), recettes, édition. Ce
# banc garde en plus le volet financier du Reporting, qui reste dans la lentille
# (il est transversal à la saison) — d'où le grant `academio` du décor, dont la
# page de l'outil n'a, elle, aucun besoin.
# Captures desktop + mobile pour la PR.
class TrainingPacksTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)

    @activity = @hub.projects.create!(name: "Cursus forêt-jardin 2026", kind: "academy", creator: @user)
    @activity.project_memberships.create!(user: @user)
    @list = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording

    @cat_full = compose_category("Plein", 25000)
    @cat_red  = compose_category("Réduit", 15000)

    pack = compose_pack("Pack duo", 35000)
    pack.recordable.training_pack_items.create!(participant_category: @cat_full.recordable, quantity: 1)
    pack.recordable.training_pack_items.create!(participant_category: @cat_red.recordable, quantity: 2)

    lea = compose_participant("Léa", "Martin")
    compose_participant("Tom", "Colin")
    lea.recordable.registration_packs.create!(training_pack: pack.recordable)
  end

  test "consulter les packs Academio et le volet financier" do
    sign_in_as @user

    # Les packs vivent DANS l'activite depuis 2026-07-14 (plus d'index — un
    # pack n'a aucun sens hors de son activite, #696 tri « perime »), et depuis
    # l'epic #1013 sur la page de son outil « Formation », dans le projet.
    visit edit_project_training_path(@activity)
    assert_selector "[data-testid=pack-row]", minimum: 1
    assert_text "Pack duo"
    assert_selector "[data-testid=pack-savings]" # économie affichée (550 vs 350 €)
    assert_selector "[data-testid=pack-selection]", text: /Léa/
    screenshot_responsive("formation-packs")

    # Le volet financier vit sous « Bilan » (academio/finances) depuis la
    # scission Remplissage/Bilan (#696, tri « perime »).
    visit academio_finances_path
    assert_selector "[data-testid=finances-totals]"
    # Le reste à encaisser porte l'ATTENDU des inscriptions (dont les packs) ;
    # le tableau par activité est conditionnel aux écritures Administratio (#696).
    assert_selector "[data-testid=finances-outstanding]"
    screenshot_responsive("academio-reporting-financials")
  end

  # #975 — L'ACOMPTE S'ÉDITE, ET L'ÉDITION NE L'EFFACE PLUS. Le panneau ne portait que
  # le nom et le prix, et `#update` écrivait l'acompte SANS CONDITION : corriger un nom
  # le remettait à zéro sans un mot, puis le formulaire public — qui retombe sur le prix
  # plein quand l'acompte n'est pas positif — débitait l'inscrit du montant TOTAL chez
  # Stripe. Trois écrans séparaient la cause de l'effet.
  #
  # Le geste réel, dans un vrai navigateur : je pose 300 € d'acompte, j'enregistre, je
  # rouvre le panneau, je ne corrige QUE le nom — et l'acompte tient. C'est ce
  # second aller-retour qui prouve la boucle complète (champ pré-rempli → renvoyé →
  # conservé), là où le test d'intégration prouve la garde côté serveur.
  #
  # ── #1073 (ISC-993) — ET ON L'OUVRE PAR SON BOUTON, SANS DÉPLIER « NOUVEAU PACK »
  #
  # Ce banc ouvrait le panneau en POSANT `data-disclosure-open-value` à la main. Le
  # contournement passait au vert sur un écran où le geste était IMPOSSIBLE : la
  # section « Packs » est elle-même un `disclosure` replié — son panneau est le
  # formulaire de création — et elle CONTIENT la liste des packs ; les règles de
  # fermeture de `motion/panneaux.css`, écrites en sélecteur DESCENDANT, refermaient
  # donc tout panneau d'édition ouvert dessous. Poser l'attribut ne change rien à
  # cela, et `visible: :all` ne le voit pas : les nœuds sont là, hauts de 0 px.
  #
  # Le banc clique donc le VRAI bouton (`js_click`, la parade documentée une fois
  # pour toutes dans `ApplicationSystemTestCase`), exige la visibilité STRICTE du
  # champ, et vérifie à chaque étape que la section de création reste REPLIÉE.
  test "éditer l'acompte d'un pack, et le garder quand on ne corrige que le nom" do
    sign_in_as @user
    visit edit_project_training_path(@activity)
    assert_selector "[data-testid=pack-row]", minimum: 1
    assert_equal "false", ouverture_section,
                 "la section des packs doit partir repliée : sinon le banc ne prouve rien"

    ouvrir_panneau_edition_du_pack!
    js_fill "training_pack[deposit_euros]", "300"
    enregistrer_le_pack!

    assert_selector "[data-testid=pack-deposit]", text: /300/
    assert_equal 30000, TrainingPack.find_by(name: "Pack duo").deposit_cents
    screenshot_responsive("academio-pack-acompte")

    # La perte silencieuse d'hier : on ne touche QUE le nom.
    ouvrir_panneau_edition_du_pack!
    assert_equal "300.0", find("[data-testid=pack-deposit-input]").value
    js_fill "training_pack[name]", "Pack duo corrigé"
    enregistrer_le_pack!

    assert_text "Pack duo corrigé"
    assert_selector "[data-testid=pack-deposit]", text: /300/
    assert_equal 30000, TrainingPack.find_by(name: "Pack duo corrigé").deposit_cents

    # Les captures de la PR — panneau d'édition OUVERT, section de création
    # toujours repliée. On repart d'une page NEUVE : après un enregistrement,
    # Turbo peut afficher un aperçu de cache (titre de la veille, curseur dans un
    # champ) et la capture montrerait un écran qui n'a jamais existé.
    visit edit_project_training_path(@activity)
    ouvrir_panneau_edition_du_pack!
    capture_panneau_edition(ENV.fetch("TN_SHOT", "1073-pack-edition-apres"))
  end

  private

  # Le panneau d'édition s'ouvre par SON BOUTON — et on exige qu'il soit ouvert POUR
  # DE VRAI (visibilité stricte de Capybara, pas `visible: :all`), la section de
  # création restant repliée.
  #
  # Le clic passe par `js_click` : un clic Selenium natif sur ce bouton n'atteint
  # jamais l'action Stimulus (mesuré 12/12 le 2026-09-03 — la note complète vit dans
  # `ApplicationSystemTestCase#js_click`, et nulle part ailleurs). Il est REJOUÉ tant
  # que le panneau n'est pas ouvert : juste après le rechargement qui suit un
  # enregistrement, Turbo peut rendre un aperçu de cache que la page réelle remplace,
  # et le clic tombe alors dans un DOM jeté. On ne clique jamais un panneau déjà
  # ouvert — un `toggle` de trop le refermerait.
  def ouvrir_panneau_edition_du_pack!
    assert_selector "[data-testid=pack-edit-toggle]"
    attendre_en_base!("le panneau « Modifier le pack » ne s'est pas ouvert") do
      js_click("[data-testid=pack-edit-toggle]") unless page.has_selector?("[data-testid=pack-deposit-input]", wait: 0)
      page.has_selector?("[data-testid=pack-deposit-input]", wait: 1)
    end
    assert_equal "false", ouverture_section,
                 "ouvrir l'édition d'un pack ne doit PAS demander d'ouvrir le formulaire de création"
  end

  def ouverture_section
    page.evaluate_script("document.querySelector('[data-testid=activity-packs]').getAttribute('data-disclosure-open-value')")
  end

  # Soumission déterministe (`js_submit`, cf. la note #1073 de
  # `ApplicationSystemTestCase`) — ciblée sur le bouton d'enregistrement DU PACK, la
  # carte portant aussi le bouton « Ajouter au participant ».
  def enregistrer_le_pack!
    js_submit "[data-testid=pack-row] input[type=submit][value='#{I18n.t("training.packs.save")}']"
  end

  # Le panneau d'édition, au bureau puis à 390 px. L'émulation d'appareil et non
  # `resize_to` : sous ~500 px, Chrome redimensionne la fenêtre sans redimensionner
  # le viewport sur ce Mac, et une capture qui ment ne prouve rien.
  #
  # #1358 — la pose passe par `en_mobile`, qui porte la barrière de #1347
  # (attente de l'événement `resize`) et rend la fenêtre au bureau en `ensure`.
  # Le garde local sur `window.innerWidth` disparaît avec elle : le socle
  # vérifie `documentElement.clientWidth`, qui est le viewport de MISE EN PAGE
  # — celui sur lequel le CSS a été résolu, donc celui qu'une capture prétend
  # montrer — et il le vérifie APRÈS le `resize`, pas pendant.
  def capture_panneau_edition(nom)
    capture_section("#{nom}-1440")

    en_mobile do
      # Passer en émulation REPLIE le panneau (mesuré : la capture montrait la section
      # fermée alors que le bureau la montrait ouverte). On le rouvre sous la nouvelle
      # largeur, et on l'exige ouvert avant de déclencher.
      ouvrir_panneau_edition_du_pack!
      capture_section("#{nom}-390")
    end
  end

  # La SECTION des packs, cadrée sur elle-même.
  #
  # `page.save_screenshot` ne convient pas ici : Chrome headless rend la capture
  # depuis l'ORIGINE du document, pas depuis la position de défilement — un
  # `scrollIntoView` suivi d'une capture photographie donc le haut de la page et ne
  # montre rien de ce qu'il prétend montrer (vérifié en regardant l'image). On demande
  # donc à CDP une capture BORNÉE au rectangle de la section, en coordonnées de
  # document : cadrage exact, aux deux largeurs.
  def capture_section(nom)
    dossier = Rails.root.join("tmp/screenshots")
    FileUtils.mkdir_p(dossier)
    cadre = page.evaluate_script(<<~JS)
      (() => {
        // Remonter en haut : les barres `position: fixed` (My Bar) sont rendues UNE
        // fois, à leur place dans le viewport courant. Page défilée, elles
        // atterrissent en plein milieu du cadre et barrent le contenu.
        window.scrollTo(0, 0)
        const s = document.querySelector('[data-testid=activity-packs]')
        const b = s.getBoundingClientRect()
        return { x: Math.max(0, Math.round(b.left + window.scrollX) - 12),
                 y: Math.max(0, Math.round(b.top + window.scrollY) - 12),
                 width: Math.round(b.width) + 24, height: Math.round(b.height) + 24 }
      })()
    JS
    image = page.driver.browser.execute_cdp("Page.captureScreenshot",
      format: "png", captureBeyondViewport: true, clip: cadre.merge("scale" => 2))
    chemin = dossier.join("#{nom}.png")
    File.binwrite(chemin, Base64.decode64(image["data"]))
    puts "SHOT #{nom} : #{chemin} (#{cadre.inspect})"
  end

  def compose_category(label, price_cents)
    Recording.compose!(bucket: @activity, creator: @user, parent: @list,
                       recordable: ParticipantCategory.new(label: label, price_cents: price_cents), title: label)
  end

  def compose_pack(name, price_cents)
    Recording.compose!(bucket: @activity, creator: @user, parent: @list,
                       recordable: TrainingPack.new(name: name, price_cents: price_cents), title: name)
  end

  def compose_participant(first, last)
    contact = @hub.contacts.create!(kind: "person", first_name: first, last_name: last)
    Recording.compose!(bucket: @activity, creator: @user, parent: @list,
                       recordable: Participant.new(contact: contact, status: "registered", source: "manual"),
                       title: contact.display_name)
  end
end
