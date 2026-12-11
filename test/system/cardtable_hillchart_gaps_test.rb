require "application_system_test_case"

# Preuves NAVIGATEUR des 2 GAP fonctionnels comblés (audit Reference/BasecampParityAudit.md,
# PRs #174/#175). Ce test PROUVE le nouveau comportement et produit les screenshots joints
# à la PR (desktop + mobile).
#
#  - GAP 1 — ISC-124 : saisie de SOUS-TÂCHES au formulaire de CRÉATION de carte
#    (Card Table #7). Même modèle que le détail : Todos enfants (delegated_type).
#  - GAP 2 — ISC-140 : note RICHE (éditeur Trix/ActionText partagé, ISC-145) dans le
#    composer d'update Hill Chart (#8), en lieu et place de l'ancien <textarea>.
#
# HORS périmètre : ISC-142 (menu ••• sur l'historique Hill Chart) — laissé au chantier
# ••• overflow app-wide, non construit ici.
class CardtableHillchartGapsTest < ApplicationSystemTestCase
  setup do
    @user  = users(:one)
    @other = users(:two)
    @hub   = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "academy", creator: @user) # session Academy : la page v1 d'une carte ou d'une colonne n'y est pas redirigée vers React (#292)
    @project.project_memberships.create!(user: @user)
    @project.project_memberships.create!(user: @other)
  end

  # GAP 1 — le formulaire de création expose un champ Sous-tâches, et les lignes
  # saisies deviennent des Todos enfants (badge fraction sur le détail).
  test "the card CREATION form captures subtasks and persists them as child Todos (ISC-124)" do
    table  = @project.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording
    triage = table.children.where(recordable_type: "CardColumn").order(:position).first
    sign_in_as @user
    visit new_card_column_card_path(triage, ancienne: 1)
    assert_selector "h1", text: "Ajouter une carte à Triage"

    fill_in "card[title]", with: "Préparer la pépinière"

    # Le GAP comblé : ajouter deux sous-tâches DIRECTEMENT à la création. Le clic
    # est dispatché en JS (`js_click`) — même parade que le reste de la suite au
    # clic natif selenium parfois avalé ; le vrai clic navigateur déclenche bien
    # l'action Stimulus (prouvé : le listener réagit à un click DOM réel).
    # #1350 — deux clics, DEUX `find` : le bouton était capturé une fois puis
    # cliqué deux fois de part et d'autre d'une saisie, c'est-à-dire de part et
    # d'autre d'un rendu qui pouvait le remplacer. `js_click` refait la capture à
    # chaque geste, et chaque geste garde son propre bloc de reprise (ISC-1433).
    js_click "button[data-action='subtask-rows#add']"
    fill_in "subtasks[0][title]", with: "Commander les godets"
    js_click "button[data-action='subtask-rows#add']"
    fill_in "subtasks[1][title]", with: "Préparer le terreau"
    screenshot_responsive "gap1-cardtable-newcard-subtasks"

    page.execute_script("document.querySelector(\"form input[name='card[title]']\").form.requestSubmit()")
    assert_selector "h1", text: "Tableau", wait: ATTENTE_SERVEUR

    card = Recording.where(recordable_type: "Card").order(:created_at).last
    assert_equal [ "Commander les godets", "Préparer le terreau" ],
                 card.children.where(recordable_type: "Todo").order(:position).map(&:title)

    # Le détail reflète les sous-tâches créées à la volée (même modèle qu'un ajout inline).
    visit card_path(card)
    assert_text "Commander les godets"
    assert_text "Préparer le terreau"
    assert_text "0/2"
    screenshot_responsive "gap1-cardtable-detail-subtasks"
  end

  # GAP 2 — le composer d'update propose l'éditeur riche partagé (Trix + toolbar),
  # plus de <textarea> ; le notify-chooser et Save/Cancel restent en place.
  test "the Hill Chart update composer offers the shared rich-note editor (ISC-140)" do
    set  = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    list = Recording.compose!(bucket: @project, creator: @user, parent: set,
      recordable: Todolist.new, title: "Conception")
    list.recordable.update!(tracked_on_hill: true, hill_position: 30, hill_color: Todolist::HILL_COLORS[0])

    sign_in_as @user
    visit todoset_path(set, ancienne: 1)
    assert_selector "h1", text: set.title, wait: ATTENTE_SERVEUR

    # Ouvre le composer dans le turbo-frame (bouton « Mettre à jour », bas-gauche).
    click_link "Mettre à jour"
    assert_selector "[data-testid='hill-composer']", wait: ATTENTE_SERVEUR

    within "[data-testid='hill-composer']" do
      assert_no_selector "textarea[name='note']"                 # l'ancien textarea a disparu
      assert_selector "lexxy-toolbar"                            # barre de formatage riche
      # Lexxy (#730) est form-associated : plus d'input caché, l'éditeur porte le name.
      assert_selector "lexxy-editor[name='note']", visible: :all
      # Le notify-chooser + Save/Cancel restent présents (préservés).
      assert_selector "legend", text: "Notifier"
      assert_button "Enregistrer cette mise à jour"
      assert_link "Annuler"

      editor = find("lexxy-editor [contenteditable]")
      editor.click
      editor.send_keys("On a défriché le principal inconnu de conception.")
    end
    screenshot_responsive "gap2-hillchart-rich-note"
  end
end
