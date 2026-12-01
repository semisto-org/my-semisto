require "test_helper"

# Phase 6b (parité Academy, inc. 6) — backlog d'idées d'activités. Hub-scopé,
# grant-gated academio.
class AcademioIdeasWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)
  end

  # PROMOUVOIR — le geste qui remplace l'ancien statut d'activité « Idée » (retiré
  # 2026-07-14 : le mot désignait deux choses, un statut ET le Carnet). On ne crée plus une
  # activité fantôme étiquetée « idée » : on note l'idée au Carnet, puis on la PROMEUT quand
  # elle prend corps. L'idée ne se duplique pas — elle DEVIENT l'activité.
  # Refonte, étape 6 (2026-10-17) — une activité est une entrée du CATALOGUE
  # (TrainingType) : la promotion n'ouvre plus de session.
  test "promouvoir une idée : elle entre au catalogue des activités et quitte le carnet" do
    idea = @hub.idea_notes.create!(title: "Atelier vannerie", content: "Osier, saule, clématite.")

    assert_no_difference -> { @hub.projects.where(kind: "academy").count } do
      assert_difference -> { @hub.training_types.count }, 1 do
        assert_difference -> { IdeaNote.count }, -1 do
          post promote_academio_idea_path(idea)
        end
      end
    end

    activity = @hub.training_types.order(:id).last
    assert_equal "Atelier vannerie", activity.name
    assert_includes activity.notes.body.to_html, "Osier, saule, clématite."
    assert_redirected_to academio_activity_path(activity)
  end

  test "un nom déjà au catalogue : rien n'est créé, l'idée reste au carnet" do
    @hub.training_types.create!(name: "Atelier vannerie")
    idea = @hub.idea_notes.create!(title: "atelier vannerie")

    assert_no_difference -> { @hub.training_types.count } do
      post promote_academio_idea_path(idea)
    end
    assert_redirected_to academio_ideas_path
    assert IdeaNote.exists?(idea.id)
  end

  # Retour terrain du 2026-10-05 (Michael) : la promotion passe par une modale
  # qui confirme et laisse corriger le nom. Un clic isolé ne crée plus rien.
  test "le carnet confirme la promotion dans une modale, nom prérempli" do
    idea = @hub.idea_notes.create!(title: "Atelier vannerie")
    get academio_ideas_path

    assert_select "button[data-testid=idea-promote][type=button]"
    assert_select "form[action=?]", promote_academio_idea_path(idea), 1
    assert_select "dialog[data-testid=idea-promote-modal] form[action=?]", promote_academio_idea_path(idea)
    assert_select "[data-testid=idea-promote-name][value=?]", "Atelier vannerie"
  end

  test "le nom choisi dans la modale devient celui de l'activité, les notes ses notes" do
    idea = @hub.idea_notes.create!(title: "Atelier vannerie", notes: "<p>Osier et <strong>saule</strong>.</p>")
    post promote_academio_idea_path(idea), params: { name: "  Vannerie sauvage — printemps  " }

    activity = @hub.training_types.order(:id).last
    assert_equal "Vannerie sauvage — printemps", activity.name
    assert_includes activity.notes.body.to_html, "<strong>saule</strong>"
  end

  test "un nom vide retombe sur le titre de l'idée" do
    idea = @hub.idea_notes.create!(title: "Atelier vannerie")
    post promote_academio_idea_path(idea), params: { name: "  " }
    assert_equal "Atelier vannerie", @hub.training_types.order(:id).last.name
  end

  # « Description » devient « Notes », en éditeur riche (Lexxy).
  test "les notes d'une idée s'éditent en éditeur riche, et reprennent l'ancien texte brut" do
    idea = @hub.idea_notes.create!(title: "Idée", content: "Première ligne\nseconde <b>ligne</b>\n\nAutre paragraphe")
    get edit_academio_idea_path(idea)
    assert_select "label", text: "Notes"
    assert_select "lexxy-editor[data-testid=idea-notes]" do |editeur|
      valeur = editeur.first["value"]
      assert_includes valeur, "<p>Première ligne<br>seconde &lt;b&gt;ligne&lt;/b&gt;</p>"
      assert_includes valeur, "<p>Autre paragraphe</p>"
    end

    patch academio_idea_path(idea), params: { idea_note: { title: "Idée", notes: "<p>Notes <em>riches</em></p>" } }
    idea.reload
    assert_includes idea.notes.body.to_html, "<em>riches</em>"
    assert_equal "", idea.content, "le texte brut est repris par les notes, puis vidé"

    get academio_ideas_path
    assert_select "[data-testid=idea-card]", text: /Notes riches/
  end

  test "une idée d'un autre hub n'est pas promouvable" do
    foreign = hubs(:catalunya).idea_notes.create!(title: "Idea catalana")

    assert_no_difference -> { Project.where(kind: "academy").count } do
      post promote_academio_idea_path(foreign)
    end
    assert_response :not_found
    assert IdeaNote.exists?(id: foreign.id)
  end

  test "liste + création d'une idée (titre, catégorie, tags, contenu)" do
    get academio_ideas_path
    assert_response :success
    assert_select "[data-testid=idea-new-form]"

    assert_difference -> { IdeaNote.count }, 1 do
      post academio_ideas_path, params: { idea_note: {
        title: "Stage vannerie sauvage", category: "Stage", notes: "<p>2 jours en automne</p>",
        tags: "vannerie, automne, débutant" } }
    end
    idea = @hub.idea_notes.order(:created_at).last
    assert_equal "Stage vannerie sauvage", idea.title
    assert_equal %w[vannerie automne débutant], idea.tags
    assert_equal "2 jours en automne", idea.notes.to_plain_text

    get academio_ideas_path
    assert_select "[data-testid=idea-card]", 1
  end

  test "édition d'une idée" do
    idea = @hub.idea_notes.create!(title: "Idée", tags: [ "a" ])
    get edit_academio_idea_path(idea)
    assert_response :success
    assert_select "[data-testid=idea-form]"

    patch academio_idea_path(idea), params: { idea_note: { title: "Idée affinée", tags: "b, c" } }
    assert_response :redirect
    assert_equal "Idée affinée", idea.reload.title
    assert_equal %w[b c], idea.tags
  end

  test "suppression d'une idée" do
    idea = @hub.idea_notes.create!(title: "À jeter")
    assert_difference -> { IdeaNote.count }, -1 do
      delete academio_idea_path(idea)
    end
  end

  test "isolation hub : on ne voit/édite pas l'idée d'un autre hub" do
    other = hubs(:catalunya).idea_notes.create!(title: "Ailleurs")
    get edit_academio_idea_path(other)
    assert_response :not_found # show_exceptions :rescuable → 404
  end

  test "titre requis" do
    post academio_ideas_path, params: { idea_note: { title: "" } }
    assert_response :redirect # alerte, pas de création
    assert_equal 0, @hub.idea_notes.count
  end

  # 2026-10-07 (Michael) — RETROUVER une note du carnet.
  test "la recherche lit titre, notes riches, texte brut, catégorie et tags, sans accents" do
    @hub.idea_notes.create!(title: "Greffe en fente", tags: %w[printemps arbres])
    @hub.idea_notes.create!(title: "Atelier", notes: "<p>Taille des <strong>pêchers</strong></p>")
    @hub.idea_notes.create!(title: "Vieille idée", content: "Vannerie d'osier")
    @hub.idea_notes.create!(title: "Visite", category: "Découverte")
    hubs(:catalunya).idea_notes.create!(title: "Greffe catalana")

    { "greffe" => [ "Greffe en fente" ], "PECHERS" => [ "Atelier" ], "osier" => [ "Vieille idée" ],
      "decouverte" => [ "Visite" ], "greffe printemps" => [ "Greffe en fente" ],
      "greffe osier" => [], "strong" => [] }.each do |q, attendus|
      get academio_ideas_path(q: q)
      assert_response :success
      assert_equal attendus.sort, css_select("[data-testid=idea-title]").map { |h| h.text.strip }.sort, "q=#{q}"
    end

    get academio_ideas_path(q: "greffe")
    assert_select "[data-testid=idea-title] mark", text: "Greffe"
    assert_select "[data-testid=ideas-count]", text: "1 idée sur 4"
  end

  test "les filtres catégorie et tag, et les pastilles des cartes qui y mènent" do
    @hub.idea_notes.create!(title: "Greffe", category: "Stage", tags: %w[printemps])
    @hub.idea_notes.create!(title: "Taille", category: "stage", tags: %w[hiver])
    @hub.idea_notes.create!(title: "Visite", category: "Découverte", tags: %w[printemps])

    get academio_ideas_path
    assert_select "select[name=category] option", 3 # « Toutes » + Découverte + Stage (sans doublon de casse)
    assert_select "select[name=tag] option", 3
    assert_select "[data-testid=idea-tag][href=?]", academio_ideas_path(tag: "printemps")
    assert_select "[data-testid=ideas-count]", 0

    get academio_ideas_path(category: "STAGE")
    assert_equal %w[Greffe Taille], css_select("[data-testid=idea-title]").map { |h| h.text.strip }.sort

    get academio_ideas_path(tag: "printemps", category: "Découverte")
    assert_equal %w[Visite], css_select("[data-testid=idea-title]").map { |h| h.text.strip }

    get academio_ideas_path(q: "introuvable")
    assert_select "[data-testid=ideas-no-result]"
    assert_select "[data-testid=ideas-empty]", 0
  end

  test "un carnet vide n'affiche pas de barre de recherche" do
    get academio_ideas_path
    assert_select "[data-testid=ideas-search]", 0
    assert_select "[data-testid=ideas-empty]"
  end
end
