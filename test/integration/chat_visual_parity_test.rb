require "test_helper"

# Parité visuelle du chat — invariants de COMPOSITION, relevés au
# `getComputedStyle` sur le vrai Basecamp le 2026-08-02
# (cf. Reference/Basecamp/VISUAL-SPEC.md).
#
# Ces assertions ne portent pas sur des fonctions : elles portent sur des
# décisions de mise en page qu'aucun `assert_select` de fonctionnalité ne
# protégeait. C'est précisément ce qui manquait — 90 tests système, 2 seulement
# mesuraient une géométrie, et tout ce qui n'était pas mesuré a dérivé.
class ChatVisualParityTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @projet = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user)
    @projet.project_memberships.create!(user: @user)
    @recording = @projet.install_tool!(kind: "campfire", name: "Chat", creator: @user).root_recording
    @campfire = @recording.recordable
  end

  # LE mécanisme d'ancrage, mesuré chez eux : `.chat__lines` est en
  # `flex-direction: column-reverse` + `overflow-y: auto` + `flex: 1 1 0%`. C'est
  # ce qui colle la conversation au bas et l'y garde à chaque nouveau message,
  # sans une ligne de JS. Nous avions `max-h-[60vh]` sur une colonne normale :
  # une boîte au milieu de la page, dont le composer passait sous la ligne de
  # flottaison — on ne voyait même pas où écrire.
  test "la liste est ancrée au bas par column-reverse" do
    dire("Bonjour")

    get messagerie_salon_path(@recording)
    assert_response :success

    liste = css_select("#campfire_lines").first
    classes = liste["class"].to_s
    assert_includes classes, "flex-col-reverse", "sans column-reverse, la conversation ne colle plus au bas"
    assert_includes classes, "overflow-y-auto"
    assert_includes classes, "flex-1", "la liste doit absorber la hauteur restante, pas plafonner à 60vh"
    assert_not_includes classes, "max-h-", "un plafond en vh refait une boîte au milieu de la page"
  end

  # Le salon tenait sa hauteur par un `h-[calc(100dvh-14rem)]` — 14rem calées à
  # la main sur la somme des morceaux du shell. Le jour où la barre permanente
  # est entrée dans le panneau, ce nombre est devenu faux sans que rien ne le
  # dise. La hauteur se DÉRIVE maintenant de la mise en page, comme chez eux.
  test "le salon tient la hauteur sans nombre calé à la main" do
    get messagerie_salon_path(@recording)

    salon = css_select("[data-testid=chat-room]").first["class"].to_s
    assert_includes salon, "flex-1", "le salon absorbe la hauteur restante"
    assert_no_match(/h-\[calc\(/, salon,
      "une hauteur calculée à la main sur le shell devient fausse au premier pixel de shell qui bouge")

    # La chaîne qui lui passe cette hauteur : sans `h-dvh` sur le body, une
    # longue conversation fait grandir le document et le composer repart sous
    # la ligne de flottaison.
    assert_select "body.h-dvh", 1
    assert_select "main.flex-1", 1
    assert_select "[data-panel].flex-1", 1
  end

  # En `column-reverse`, le premier enfant du DOM se rend EN BAS. L'ordre du DOM
  # doit donc être du plus récent au plus ancien — sinon le fil se lit à
  # l'envers à l'écran.
  test "le DOM va du plus récent au plus ancien" do
    dire("Le premier", 2.hours.ago)
    dire("Le dernier", 1.minute.ago)

    get messagerie_salon_path(@recording)
    corps = response.body

    assert corps.index("Le dernier") < corps.index("Le premier"),
      "en column-reverse, le plus récent est en tête de DOM pour s'afficher en bas"
  end

  # Leur `header.date-divider` (« Thursday, June 4 »). Sans lui, une conversation
  # sur deux jours affiche « 16:12 » puis « 09:04 » et se lit à rebours.
  test "chaque jour porte son séparateur, au-dessus de ses messages" do
    dire("Hier", 1.day.ago.change(hour: 16))
    dire("Aujourd'hui", Time.current.change(hour: 9))

    get messagerie_salon_path(@recording)
    assert_select "[data-testid=chat-day-divider]", 2

    corps = response.body
    jour_ancien = I18n.l(1.day.ago.to_date, format: "%A %-d %B").capitalize
    # Le séparateur se rend APRÈS ses lignes dans le DOM pour apparaître
    # AU-DESSUS d'elles à l'écran.
    assert corps.index("Hier") < corps.index(jour_ancien),
      "le séparateur suit ses lignes dans le DOM, donc les précède à l'écran"
  end

  # Pas de H1 : mesuré, leur écran de chat n'en a aucun. C'est la barre qui dit
  # où l'on est. Un grand titre en plus du fil d'Ariane, c'est deux mécanismes
  # pour le même travail.
  test "aucun titre ne double le fil d'Ariane" do
    get messagerie_salon_path(@recording)

    assert_select "h1", 0
    assert_select "[data-testid=perma-toolbar]", 1
  end

  # …et c'est précisément pour ça que le fil doit porter le NOM DE L'OUTIL.
  # Relevé sur leur salon 9970938537 le 2026-08-03 : `nav.perma-toolbar__breadcrumbs`
  # tient deux miettes — le projet (14 px / 700) puis « Chat » (14 px / 400).
  # Chez nous il n'en portait qu'une : sur le seul écran sans H1, rien ne disait
  # dans quel outil on se trouvait.
  test "le fil d'Ariane porte le projet PUIS le nom de l'outil" do
    get messagerie_salon_path(@recording)

    miettes = css_select("[data-testid=perma-toolbar] nav a, [data-testid=perma-toolbar] nav span")
                .map { |n| n.text.strip }.reject(&:empty?).reject { |t| t == "›" }
    assert_equal [ @projet.name, @recording.title ], miettes,
      "le fil doit dire « Projet › Chat » — sans H1, c'est le seul repère d'écran"
    assert_equal @recording.title, miettes.last,
      "la dernière miette est l'outil courant, pas le projet"
  end

  # Le nom vient du TITRE du salon, pas d'un « Chat » en dur : un hub peut l'avoir
  # renommé, et c'est ce nom-là que l'utilisateur cherche dans le fil.
  test "un salon renommé porte son nom dans le fil" do
    @recording.update!(title: "Le perchoir")

    get messagerie_salon_path(@recording)

    miettes = css_select("[data-testid=perma-toolbar] nav a, [data-testid=perma-toolbar] nav span")
                .map { |n| n.text.strip }.reject(&:empty?).reject { |t| t == "›" }
    assert_equal "Le perchoir", miettes.last
  end

  # La bulle : `padding 8.8px 16px`, `radius 8px`, fond distinct, et surtout une
  # largeur BORNÉE — elle épouse son contenu au lieu de s'étirer.
  test "chaque message est dans une bulle bornée" do
    dire("Court")

    get messagerie_salon_path(@recording)
    bulle = css_select("[data-testid=campfire-line-bubble]").first
    assert bulle, "un message sans bulle flotte sur le blanc"

    classes = bulle["class"].to_s
    assert_includes classes, "max-w-", "sans borne, la bulle s'étire sur toute la ligne"
    assert_includes classes, "rounded-lg"
  end

  # Leur pastille porte l'AVATAR de qui a réagi : on voit qui, sans survoler.
  # La nôtre ne le disait que dans un `title` — invisible au clavier comme à
  # l'œil.
  test "une réaction montre qui a réagi" do
    ligne = dire("Une nouvelle")
    Boost.create!(boostable: ligne, booster: @user, content: "🙌")

    get messagerie_salon_path(@recording)
    assert_select "[data-testid=chat-boost-chip]", 1
    # L'avatar est rendu à la taille demandée (h-7 = 28 px dans une pastille de
    # 32, comme chez eux). Sans lui, on ne sait qui a réagi qu'en survolant.
    assert_select "[data-testid=chat-boost-chip] .h-7", 1,
      "sans avatar dans la pastille, on ne sait pas qui a réagi"
  end

  # ── C-b : où l'on AJOUTE une réaction — #596 ───────────────────────────────
  #
  # Relevé sur leur capture du 2026-08-03 (menu ··· ouvert sur une ligne de
  # chat) : les choix d'emoji vivent en TÊTE du menu, en grille de 8 sur deux
  # rangées de 4 ; les pastilles déjà posées restent dans la bulle. Chez nous
  # l'ajout se faisait par un bouton 🙌 découvert au survol de la bulle, qui
  # postait un emoji EN DUR — une réaction unique là où le modèle en tient dix.
  #
  # (a) Plus aucun contrôle d'ajout dans la bulle.
  test "la bulle n'offre plus d'ajouter une réaction" do
    ligne = dire("Une nouvelle")

    get messagerie_salon_path(@recording)
    assert_select "[data-testid=chat-boost-button]", 0,
      "le bouton de survol postait un 🙌 en dur : le geste est passé dans le menu ···"
    assert_select "##{ancre(ligne)} [data-testid=campfire-line-bubble] form[action=?]",
      boost_campfire_campfire_line_path(@recording, ligne), 0,
      "aucun chemin d'AJOUT de réaction ne part plus de la bulle"
  end

  # (b) La rangée de pastilles ne se rend QUE s'il y a une réaction. Elle
  # portait un `group-hover:mt-2` qui réservait 8 px sous chaque bulle pour un
  # bouton qui n'existe plus : sans réaction, il ne reste RIEN à cet endroit.
  test "la rangée de réactions n'existe que si quelqu'un a réagi" do
    muette = dire("Personne n'a réagi")
    boostee = dire("Celle-là a plu")
    Boost.create!(boostable: boostee, booster: @user, content: "👏")

    get messagerie_salon_path(@recording)

    assert_select "##{ancre(muette)} [data-testid=chat-boosts]", 0,
      "sans réaction, la rangée ne doit rien laisser — ni conteneur vide, ni marge de survol"
    assert_select "##{ancre(boostee)} [data-testid=chat-boosts]", 1
    assert_select "##{ancre(boostee)} [data-testid=chat-boost-chip]", 1
  end

  # (c) La grille : 8 emoji, en TÊTE du menu, DÉRIVÉS du registre du modèle.
  # L'assertion ITÈRE `Boost::QUICK.first(8)` au lieu d'en recopier la liste :
  # une copie se contenterait de prouver qu'elle est égale à elle-même. Et elle
  # porte sur l'`action` du formulaire, donc sur le contenu réellement posté —
  # pas sur le texte du bouton, qu'un `assert_match` lirait échappé.
  test "le menu s'ouvre sur la grille des 8 emoji du registre" do
    ligne = dire("Réagissez")

    get messagerie_salon_path(@recording)

    assert_select "##{ancre(ligne)} [data-testid=chat-boost-menu-emoji]", 8,
      "leur grille fait 8 emoji sur 2 rangées de 4"

    Boost::QUICK.first(8).each do |emoji|
      assert_select "##{ancre(ligne)} form[action=?] [data-testid=chat-boost-menu-emoji]",
        boost_campfire_campfire_line_path(@recording, ligne, content: emoji), 1,
        "#{emoji} manque à la grille : le jeu se dérive de Boost::QUICK, il ne se recopie pas"
    end

    panneau = css_select("##{ancre(ligne)} [data-testid=campfire-line-menu] [role=menu]").first
    tete = panneau.element_children.first
    assert tete.css("[data-testid=chat-boost-menu-emoji]").any?,
      "la grille est en TÊTE du menu, avant toute autre entrée"
    assert_includes tete["class"].to_s, "grid-cols-4",
      "4 colonnes pour 8 boutons : c'est ce qui fait les deux rangées de leur relevé"
  end

  # (d) Le filet, et l'ordre des entrées SOUS lui. Le menu garde ses trois
  # gestes : Copier le lien · Modifier · Supprimer. « Reply », « Bubble up » et
  # « Bookmark » de leur capture n'existent pas chez nous — un item sans sa
  # fonction est un bouton qui ment, et cette ligne-ci le prouve par le compte.
  test "un filet sépare la grille des actions, qui gardent leur ordre" do
    sienne = dire("À moi")

    get messagerie_salon_path(@recording)

    panneau = css_select("##{ancre(sienne)} [data-testid=campfire-line-menu] [role=menu]").first
    apres_la_grille = panneau.element_children.drop(1)
    assert_includes apres_la_grille.first["class"].to_s, "border-t",
      "sans filet, la grille et les actions se lisent comme une seule liste"

    ordre = panneau.css("[data-testid=campfire-line-copy-link], " \
                        "[data-testid=campfire-line-edit-form], " \
                        "[data-testid=campfire-line-delete]").map { |e| e["data-testid"] }
    assert_equal %w[campfire-line-copy-link campfire-line-edit-form campfire-line-delete], ordre,
      "les trois gestes restent sous le filet, dans cet ordre"
  end

  # La grille vaut sur la ligne d'un AUTRE : réagir au message de quelqu'un est
  # le cas nominal d'un salon, et le ··· est sur toutes les lignes depuis #576.
  test "on réagit au message d'un autre comme au sien" do
    sienne = dire("À moi")
    autre = dire("Pas à moi", Time.current, auteur: users(:two))

    get messagerie_salon_path(@recording)

    assert_select "##{ancre(autre)} [data-testid=chat-boost-menu-emoji]", 8
    assert_select "##{ancre(sienne)} [data-testid=chat-boost-menu-emoji]", 8
  end

  # Le partiel est aussi rendu par la DIFFUSION Turbo, sans local `campfire` et
  # hors requête. Les chemins de boost en dépendent : la grille ne peut s'y
  # construire, et le rendu ne doit pas lever pour autant.
  test "la diffusion rend la ligne sans local campfire, sans lever" do
    ligne = dire("Diffusée")
    Boost.create!(boostable: ligne, booster: @user, content: "🎉")

    html = ApplicationController.render(partial: "campfire_lines/line", locals: { line: ligne })

    assert_includes html, "Diffusée"
    assert_not_includes html, "chat-boost-menu-emoji",
      "sans le local campfire, aucun chemin de boost n'est constructible"
  end

  # Mesuré : quatre contrôles pairs de 32×32, un seul traitement, aucun libellé.
  # Nous avions cinq contrôles pour trois traitements — c'est ce compte-là qui se
  # lit « pas fini ».
  #
  # #867 — CE TEST A CHANGÉ DE SENS, et c'est délibéré. Il exigeait `sm:hidden`
  # sur le bouton d'envoi : au-dessus de 640 px, leur éditeur n'en porte aucun
  # (`submit_on_control_enter`), et nous suivions ce relevé. Michael a demandé
  # l'inverse le 2026-08-24 : « il faut cliquer sur "Envoyer" pour envoyer le
  # message. » Sa demande prime sur la règle « par défaut, comme Basecamp », et
  # l'écart de parité est désormais assumé DANS L'AUTRE SENS.
  #
  # Le test garde donc la règle nouvelle plutôt que de disparaître : sans lui,
  # rien n'empêcherait une passe de parité future de remettre `sm:hidden` en
  # invoquant le relevé Basecamp — ce qui est exactement ce qu'il faut empêcher.
  test "le composer aligne des contrôles pairs, avec un bouton Envoyer à TOUTE largeur" do
    get messagerie_salon_path(@recording)

    envoi = css_select("input[type=submit]").find { |e| e["class"].to_s.include?("h-8") }
    assert envoi, "le composer doit porter un bouton d'envoi"
    assert_not_includes envoi["class"].to_s, "sm:hidden",
      "#867 — le bouton ne doit plus disparaître au-dessus de sm"
    assert_equal I18n.t("ui.envoyer"), envoi["value"],
      "« ↑ » ne dit pas ce qu'il fait : Michael demandait un bouton « Envoyer »"

    # Le libellé du micro ne s'AFFICHE plus — il reste au lecteur d'écran.
    assert_select "[data-testid=voice-record-button] .sr-only", 1
  end

  # Le champ est l'objet de l'écran : chez eux il fait 100 % du bloc et les
  # icônes flottent par-dessus. Chez nous il partageait une rangée avec cinq
  # contrôles et n'en gardait qu'un tiers.
  test "le champ occupe toute la largeur du composer" do
    get messagerie_salon_path(@recording)

    champ = css_select("[data-testid=chat-composer-field]").first
    assert_includes champ["class"].to_s, "w-full"
  end

  # L'état vide fait quatre choses chez eux : dire à quoi sert l'outil, nommer
  # l'action suivante, montrer le champ, et pré-remplir le premier message.
  test "l'état vide explique, nomme l'action et pré-remplit" do
    get messagerie_salon_path(@recording)

    # Par `assert_select` et non `assert_match` sur le corps : l'apostrophe de
    # « c'est » sort échappée en `&#39;`, une comparaison de chaîne brute échoue
    # sur du texte parfaitement correct.
    assert_select "[data-testid=chat-empty]", 1
    assert_select "[data-testid=chat-empty]", text: /conversation informelle du projet/
    assert_select "[data-testid=chat-empty]", text: /dire bonjour/

    # #597 — le pré-remplissage se lit sur l'ATTRIBUT `value` et non sur le texte
    # du nœud : un `<lexxy-editor>` porte son contenu initial en attribut, et son
    # texte de nœud est celui de sa barre d'outils (« Gras », « Italique »…). Une
    # assertion sur `.text` passerait au vert en lisant les libellés de la barre.
    champ = css_select("[data-testid=chat-composer-field]").first
    assert_equal I18n.t("ui.chat_empty_first"), champ["value"],
      "le coût du premier message doit tomber à une touche"
  end

  test "dès qu'il y a un message, l'aide disparaît et le champ est vide" do
    dire("Déjà dit")

    get messagerie_salon_path(@recording)
    assert_select "[data-testid=chat-empty]", 0
    assert_nil css_select("[data-testid=chat-composer-field]").first["value"],
      "un champ pré-rempli hors état vide ferait envoyer « Salut ! » à chaque message"
  end

  # ── C-g : le message survolé (`···`) — #576 ────────────────────────────────
  #
  # Relevé sur le vrai Basecamp le 2026-08-03 (VISUAL-SPEC §6 bis) : leurs **17
  # lignes** portent le `···`, **quatre auteurs** différents, **aucune
  # n'appartenant au lecteur**. La frame d'action est vide jusqu'au survol et vit
  # dans `.chat-line__meta` ; c'est un `position: absolute` qui la projette dans
  # la gouttière.
  #
  # Chez nous il ne sortait que sur ses propres lignes : survoler le message d'un
  # autre ne donnait RIEN — ni le pointer, ni le citer par son lien. Ce n'est pas
  # une nuance de style, c'est un geste absent.
  test "le ··· se découvre sur la ligne d'un autre, et y propose au moins le lien" do
    sienne = dire("À moi")
    autre = dire("Pas à moi", Time.current, auteur: users(:two))

    get messagerie_salon_path(@recording)
    assert_response :success

    # Les DEUX lignes le portent — c'est le compte qui fait la parité, pas la
    # présence sur une ligne choisie. Le `data-testid` n'est pas décoratif : la
    # règle qui découvre le menu au CLAVIER (`[open]`, `:focus-within`, dans
    # `app/assets/stylesheets/application.css`) est clée dessus.
    assert_select "[data-testid=campfire-line-menu]", 2,
      "survoler le message d'un autre ne donnait rien : ni le pointer, ni le citer"

    # Sur la ligne d'un autre : le lien, et RIEN qui suppose un droit qu'on n'a pas.
    assert_select "##{ancre(autre)} [data-testid=campfire-line-copy-link]", 1
    assert_select "##{ancre(autre)} [data-testid=campfire-line-copy-link]", text: /#{I18n.t("ui.copy_link")}/
    assert_select "##{ancre(autre)} [data-testid=campfire-line-edit-form]", 0,
      "un formulaire d'édition sur la ligne d'un autre promet un geste que le serveur refuse"
    # #799 — « Supprimer » y est désormais, parce que le lecteur (`@user`) est
    # ADMIN du hub et que le serveur le lui accorde. La règle « aucun item sans
    # son droit » n'a pas changé — c'est le droit qui a changé. Le cas du membre
    # ordinaire est couvert par le test « un membre simple voit aussi le ··· ».
    assert_select "##{ancre(autre)} [data-testid=campfire-line-delete]", 1

    # Et le repère de la flèche haut du composer ne désigne QUE sa propre ligne.
    assert_select "##{ancre(sienne)} [data-own-line]", 1
    assert_select "##{ancre(autre)} [data-own-line]", 0
  end

  # Le menu ne dépend d'aucun rang : un membre simple le voit sur la ligne d'un
  # autre, exactement comme l'admin. Ce qu'il y trouve, lui, dépend de ses droits.
  test "un membre simple voit aussi le ··· sur la ligne d'un autre" do
    membre = users(:two)
    @projet.project_memberships.create!(user: membre)
    ligne = dire("Écrit par l'admin")

    sign_out
    sign_in_as membre
    post switch_hub_path(@hub)

    get messagerie_salon_path(@recording)
    assert_response :success
    assert_select "##{ancre(ligne)} [data-testid=campfire-line-copy-link]", 1
    assert_select "##{ancre(ligne)} [data-testid=campfire-line-edit-form]", 0
    assert_select "##{ancre(ligne)} [data-testid=campfire-line-delete]", 0
  end

  # Sa propre ligne garde les deux gestes, à leur place : dans le même menu, sous
  # le lien. Le contenu varie, pas la présence du menu.
  test "sur sa propre ligne, Modifier et Supprimer restent dans le ···" do
    sienne = dire("À moi")
    dire("Pas à moi", Time.current, auteur: users(:two))

    get messagerie_salon_path(@recording)

    # #597 — le formulaire d'édition porte le même éditeur riche que le composer.
    assert_select "##{ancre(sienne)} [data-testid=campfire-line-edit-form] lexxy-editor[name=?]",
      "campfire_line[rich_body]", 1
    assert_select "##{ancre(sienne)} [data-testid=campfire-line-delete]", 1
    assert_select "##{ancre(sienne)} [data-testid=campfire-line-copy-link]", 1,
      "le lien vaut aussi sur ses propres lignes — c'est le même geste"
  end

  # « Aucun item ne s'affiche sans droit correspondant. » La règle tient ; c'est le
  # DROIT qui a bougé. #799 — un admin de hub SUPPRIME la ligne d'un autre (parité
  # Basecamp : « admins and owners can delete other people's chat messages »),
  # sans pouvoir la MODIFIER. Vue et serveur lisent le même prédicat
  # (`CampfireLine#destroyable_by?`) : le test le prouve des deux côtés dans le
  # même souffle, sans quoi on ouvre un menu et on oublie la route.
  test "#799 — l'admin de hub voit Supprimer sur la ligne d'un autre, et la route le suit" do
    assert Membership.exists?(user: @user, hub: @hub, role: "admin"),
      "la prémisse du test : le lecteur est bien admin du hub"
    autre = dire("Pas à moi", Time.current, auteur: users(:two))

    get messagerie_salon_path(@recording)
    assert_select "##{ancre(autre)} [data-testid=campfire-line-menu]", 1
    assert_select "##{ancre(autre)} [data-testid=campfire-line-delete]", 1
    assert_select "##{ancre(autre)} [data-testid=campfire-line-edit-form]", 0,
      "l'admin retire un message ; il ne réécrit pas les mots d'un membre sous sa signature"

    delete campfire_campfire_line_path(@recording, autre)
    assert_response :redirect
    assert_not CampfireLine.exists?(autre.id)
  end

  # L'ancre : `/campfires/:id#campfire_line_42`. C'est ce que « Copier le lien »
  # met dans le presse-papier, et c'est ce qui permet de pointer UN message dans
  # une conversation de six mois. Sans `id` sur la ligne, l'URL ne désigne rien.
  test "chaque ligne porte son ancre, et le lien copié la vise" do
    ligne = dire("Cible")

    get messagerie_salon_path(@recording)

    assert_select "##{ancre(ligne)}[data-testid=campfire-line]", 1,
      "sans id sur la ligne, le lien copié ramène en haut du salon et rien de plus"

    source = css_select("##{ancre(ligne)} [data-testid=campfire-line-copy-link] input[type=hidden]").first
    assert_equal root_url.chomp("/") + Messagerie::Liens.salon(@recording, message: ligne.id), source["value"],
      "le lien doit porter l'ancre de LA ligne, pas l'URL nue du salon"

    # Le fil câble le mécanisme qui amène la ligne à l'écran et la signale : le
    # défilement natif par fragment ne suffit pas dans un conteneur qui défile en
    # `column-reverse`, et une visite Turbo (`pushState`) ne met pas `:target` à
    # jour.
    fil = css_select("#campfire_lines").first
    assert_includes fil["data-controller"].to_s, "anchor"
    assert_equal "tn-anchor-flash", fil["data-anchor-flash-class"]
  end

  # Mesuré : 25×25 dans la gouttière (VISUAL-SPEC §3). La bulle est bornée à 75 %
  # de la ligne — c'est CE qui garantit que le menu ne recouvre jamais le texte.
  # `h-dots` vaut le token `--spacing-dots: 25px` : la valeur vit dans `@theme`,
  # pas en `h-[25px]` au fil des vues.
  test "le ··· fait 25 px et vit hors de la bulle, dans la gouttière" do
    dire("Un message")

    get messagerie_salon_path(@recording)

    resume = css_select("[data-testid=campfire-line-menu] summary").first
    classes = resume["class"].to_s
    assert_includes classes, "h-dots"
    assert_includes classes, "w-dots"

    menu = css_select("[data-testid=campfire-line-menu]").first
    assert_includes menu["class"].to_s, "flex-none",
      "le ··· doit garder sa taille : compressé, il empiéterait sur la bulle"
    assert_select "[data-testid=campfire-line-bubble] [data-testid=campfire-line-menu]", 0,
      "le menu vit dans la gouttière, pas dans la bulle — sinon il recouvre le texte"
    assert_includes css_select("[data-testid=campfire-line-bubble]").first["class"].to_s, "max-w-",
      "sans borne sur la bulle, il n'y a plus de gouttière où poser le ···"
  end

  private

  def dire(texte, quand = Time.current, auteur: @user)
    CampfireLine.create!(campfire: @campfire, creator: auteur, body: texte,
                         created_at: quand, updated_at: quand)
  end

  # L'ancre d'une ligne, telle que `dom_id` la produit dans la vue.
  def ancre(line) = "campfire_line_#{line.id}"
end
