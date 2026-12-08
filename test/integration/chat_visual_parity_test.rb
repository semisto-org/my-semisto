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
