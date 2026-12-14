require "test_helper"

# Parité visuelle du TABLEAU DE CARTES — invariants de composition, relevés au
# `getComputedStyle` sur le vrai Basecamp le 2026-08-03
# (Reference/Basecamp/VISUAL-SPEC.md §8).
#
# Le grief tenait en une phrase : chez nous les COLONNES criaient et les CARTES
# chuchotaient. Chaque colonne portait un fond teinté, une bordure, une ombre,
# un titre en majuscules interlettrées et une ligne « Personne ne suit » ;
# chaque carte portait un rayon de 12, une ombre et un titre en semi-gras. Chez
# eux la colonne est **transparente, sans bordure ni ombre**, son titre est en
# 14 px poids 600 casse normale, et la carte est un rectangle de rayon 4 à
# bordure d'un pixel.
class CardTableVisualParityTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @table = @project.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording
    @colonnes = @table.children.where(recordable_type: "CardColumn").active.order(:position, :created_at).to_a
    @travail = @colonnes.find { |c| c.recordable.normal? } || @colonnes.find { |c| c.recordable.triage? }
    Recording.compose!(bucket: @project, creator: @user, parent: @travail,
                       recordable: Card.new, title: "Choisir les variétés")
  end

  # Le titre reste, à LEUR échelle. J'avais d'abord étendu au tableau la règle
  # mesurée sur le CHAT — « pas de H1, la barre dit où l'on est » — sans la
  # vérifier ici. Leur écran de tableau porte bien un H1 : « Card Table »,
  # **24 px / 800**. Le chat est l'exception, pas la règle.
  test "le titre est à leur échelle, pas plus gros et plus mou" do
    get card_table_path(@table, ancienne: 1)

    titre = css_select("h1").first
    assert titre, "leur écran de tableau porte un H1 — c'est le chat qui n'en a pas"
    classes = titre["class"].to_s
    assert_includes classes, "text-2xl", "24 px mesurés chez eux, pas 30"
    assert_includes classes, "font-extrabold", "poids 800 mesuré chez eux, pas 600"
    assert_select "[data-panel] [data-testid=perma-toolbar]", 1
  end

  # CORRECTION du 2026-08-03. Ma première lecture disait « colonne
  # transparente » : elle ne lisait que `background-color`, qui vaut bien
  # `rgba(0,0,0,0)`. Le fond est un **`background-image`** — un seul
  # `linear-gradient` qui fait **4 px** de la couleur pleine puis le fond
  # teinté (~7 % de l'accent rendu sur blanc, vérifié sur deux colonnes).
  #
  # La matrice, dictée par Michael puis confirmée au relevé :
  #   triage  → AUCUN fond
  #   normal  → la couleur choisie, ou un gris neutre quand aucune ne l'est
  #   not_now → gris, non modifiable · done → vert, non modifiable
  test "une colonne de travail porte son liseré de 4 px et son fond teinté" do
    get card_table_path(@table, ancienne: 1)

    colonne = css_select("[data-testid=card-column]").find { |c| c["style"].to_s.include?("linear-gradient") }
    assert colonne, "une colonne de travail porte un dégradé : 4 px de liseré, puis le fond"
    style = colonne["style"].to_s
    assert_includes style, "4px", "le liseré fait 4 px, pas 3"
    assert_includes style, "color-mix(in srgb", "le fond est une teinte de l'accent, pas une couleur inventée"
    assert_includes style, "7%", "~7 % de l'accent rendu sur blanc, mesuré chez eux"
  end

  test "une colonne sans couleur choisie prend le gris neutre, pas rien" do
    get card_table_path(@table, ancienne: 1)

    sans_couleur = @colonnes.find { |c| c.recordable.normal? && c.recordable.color.blank? }
    assert sans_couleur, "le tableau installe au moins une colonne de travail sans couleur"
    colonne = css_select("[data-column-id='#{sans_couleur.id}']").first
    assert_includes colonne["style"].to_s, ApplicationHelper::COLUMN_NEUTRAL_HEX,
      "chez eux une colonne fraîchement ajoutée est grise, pas nue"
  end

  test "le triage n'a aucun fond" do
    get card_table_path(@table, ancienne: 1)

    triage = @colonnes.find { |c| c.recordable.triage? }
    colonne = css_select("[data-column-id='#{triage.id}']").first
    assert_not_includes colonne["style"].to_s, "linear-gradient",
      "mesuré chez eux : la voie de triage ne porte aucun fond"
  end

  test "Pas maintenant est gris et Terminé vert, sans que la couleur soit modifiable" do
    get card_table_path(@table, ancienne: 1)

    not_now = @colonnes.find { |c| c.recordable.not_now? }
    done = @colonnes.find { |c| c.recordable.done? }
    corps = response.body

    assert_includes corps, ApplicationHelper::COLUMN_NEUTRAL_HEX, "Pas maintenant est gris"
    assert_includes corps, ApplicationHelper::COLUMN_DONE_HEX, "Terminé est vert"
    # La palette ne s'offre qu'aux colonnes renommables — Not now et Done n'y ont pas droit.
    assert_not not_now.recordable.renamable?
    assert_not done.recordable.renamable?
  end

  # Mesuré sur leur `h2` : **14 px, poids 600, casse NORMALE** — « Scheduled (2) ».
  # Le nôtre criait en MAJUSCULES interlettrées. (La première lecture, à 16 px/400,
  # portait sur le conteneur `header` et non sur le `h2` du titre.)
  test "le titre de colonne parle au lieu de crier" do
    get card_table_path(@table, ancienne: 1)

    titre = css_select("[data-testid=card-column] h2, [data-testid=card-column] input[name='card_column[title]']").first
    assert titre, "la colonne doit porter un titre"
    classes = titre["class"].to_s
    assert_includes classes, "text-sm"
    assert_includes classes, "font-semibold"
    assert_not_includes classes, "uppercase"
    assert_not_includes classes, "tracking-[", "leur titre n'est pas interlettré : letter-spacing -0,1px"
  end

  # Le compteur est une propriété du TITRE, pas un contrôle de plus à droite :
  # chez eux il vit entre parenthèses juste après lui.
  test "le compteur suit le titre, entre parenthèses" do
    get card_table_path(@table, ancienne: 1)

    compteur = css_select("[data-testid=column-count]").first
    assert compteur, "chaque colonne annonce son nombre de cartes"
    assert_match(/\(\d+\)/, compteur.text.strip)
  end

  # Mesurée : `padding 8px 12px`, `border-radius 4px`, `border 1px`, AUCUNE
  # ombre, titre en poids 400. La nôtre se présentait comme une tuile.
  test "la carte est un rectangle, pas une tuile" do
    get card_table_path(@table, ancienne: 1)

    carte = css_select("[data-card-drag-target=card]").first
    assert carte, "le tableau doit rendre au moins une carte"
    classes = carte["class"].to_s
    assert_includes classes, "rounded ", "rayon 4 mesuré chez eux, pas 12"
    assert_not_includes classes, "rounded-xl"
    assert_not_includes classes, "shadow-card"
    assert_not_includes classes, "hover:-translate-y"

    lien = css_select("[data-card-drag-target=card] a").first
    assert_includes lien["class"].to_s, "font-normal", "leur titre de carte est en poids 400"
  end

  # Deux traitements de colonne sont RETIRÉS — la bordure et l'ombre, qui
  # n'appartiennent à aucune décision écrite. Le fond teinté RESTE : c'est
  # ISC-131.2, et une décision du projet ne se renverse pas au fil d'une passe
  # de composition, même contre une mesure. Idem pour « Personne ne suit »
  # (ISC-130). Les deux écarts avec Basecamp sont consignés, pas effacés.
  test "la colonne n'a ni bordure ni ombre" do
    get card_table_path(@table, ancienne: 1)

    colonne = css_select("[data-testid=card-column]").first
    assert_not_includes colonne["class"].to_s, "shadow-"
    assert_not_includes colonne["class"].to_s, "border border-"
  end

  private

  def colonne_de_travail
    css_select("[data-testid=card-column]").first["class"].to_s
  end
end
