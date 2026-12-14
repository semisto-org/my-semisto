require "application_system_test_case"

# Vérification de PARITÉ Card Table (issue #7, ISC-120→134.1) — écran Basecamp 5.
#
# Ce test n'implémente RIEN : il PROUVE l'état réel du Card Table server-complete
# (9 tranches mergées) en exerçant chaque état vérifiable au navigateur (desktop +
# mobile) et en capturant des screenshots par état. La checklist PASS/GAP par ISC
# vit dans le corps de la PR ; ici on produit les preuves.
#
# Gestes non pilotables de façon fiable sous selenium (drag&drop HTML5, notif Web
# Push) : prouvés indirectement (données / navigation) et signalés comme tels dans
# la PR — jamais faussement cochés.
class CardTableParityTest < ApplicationSystemTestCase
  setup do
    @user  = users(:one)
    @other = users(:two)
    # Le hub que le contrôleur choisira par défaut (première membership) — robuste.
    @hub = @user.memberships.order(:created_at, :id).first.hub

    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "academy", creator: @user) # session Academy : la page v1 d'une carte ou d'une colonne n'y est pas redirigée vers React (#292)
    @project.project_memberships.create!(user: @user)
    @project.project_memberships.create!(user: @other)

    @table = @project.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording
    cols = @table.children.where(recordable_type: "CardColumn").active.order(:position, :created_at).to_a
    @triage  = cols.find { |c| c.recordable.triage? }
    @wip     = cols.find { |c| c.recordable.normal? }   # « En cours »
    @not_now = cols.find { |c| c.recordable.not_now? }  # « Pas maintenant »
    @done    = cols.find { |c| c.recordable.done? }     # « Terminé »
  end

  # ---- helpers -------------------------------------------------------------

  def seed_card(column, title, due_on: nil, assignees: [], content: nil)
    rec = Recording.compose!(bucket: @project, creator: @user, parent: column,
      recordable: Card.new(due_on: due_on, content: content), title: title)
    rec.recordable.assignee_ids = assignees.map(&:id) if assignees.any?
    rec
  end

  def seed_subtask(card_rec, title, due_on: nil, assignees: [])
    rec = Recording.compose!(bucket: @project, creator: @user, parent: card_rec,
      recordable: Todo.new(due_on: due_on), title: title)
    rec.recordable.assignee_ids = assignees.map(&:id) if assignees.any?
    rec
  end

  # Le menu ••• d'une colonne est un <details> — l'ouvrir par JS (fiabilité selenium).
  def open_column_menu(col_id)
    page.execute_script(
      "document.querySelector(\"[data-column-id='#{col_id}'] details\").open = true"
    )
  end

  def board!
    visit card_table_path(@table, ancienne: 1)
    assert_selector "h1", text: "Tableau", wait: ATTENTE_SERVEUR
  end

  # ---- ISC-120 / 121 / 122 / 123 : le tableau ------------------------------

  test "board: default columns, add-a-card entries, no card checkbox (ISC-120/121/122/123)" do
    seed_card(@triage, "Carte en triage")
    seed_card(@wip, "Carte en cours")
    sign_in_as @user
    board!

    # ISC-120 — colonnes par défaut Triage / En cours / (Pas maintenant) / Terminé.
    # #245 : les titres des colonnes de travail sont des champs d'édition inline
    # (input[value], pas du texte) ; les rails Not now/Done restent des <h2> dont
    # la casse rendue est UPPERCASE (CSS) — Selenium renvoie le texte transformé.
    assert_selector "input[name='card_column[title]'][value='Triage']"
    assert_selector "input[name='card_column[title]'][value='En cours']"
    assert_text /terminé/i
    # Not Now + Done = rails compacts qui ouvrent leur propre page (layout Basecamp).
    assert_selector "a[href='#{card_column_path(@done)}']"
    assert_selector "a[href='#{card_column_path(@not_now)}']"

    # ISC-121 — Triage + En cours renommables (champ titre) ; Not Now/Done non (rails).
    # 2 champs card_column[title] : Triage + En cours — l'ajout de colonne est
    # devenu un BOUTON « + » rond vers une modale (#696, tri « périmé »), plus
    # un champ permanent planté sur le board.
    assert_selector "input[name='card_column[title]']", count: 2
    assert_selector "[data-testid='board-add-column']"

    # ISC-122 — la complétion = appartenance à la colonne Done ; AUCUNE case à cocher de carte.
    assert_no_selector "input[type=checkbox]"

    # ISC-123 — trois entrées d'ajout :
    #  (a) « + Ajouter une carte » par colonne
    assert_selector "a", text: "Ajouter une carte", minimum: 1
    #  (b) cible du raccourci Shift+M
    assert_selector "a[data-shortcut='new-card']", visible: :all
    #  (c) ••• menu de colonne → « Ajouter une carte »
    open_column_menu(@wip.id)
    within "[data-column-id='#{@wip.id}']" do
      assert_selector "a", text: "Ajouter une carte"
    end

    screenshot_responsive "cardtable-01-board"

    # ISC-123 (b) — preuve fonctionnelle du raccourci Shift+M : on émet l'événement
    # clavier réel que keyboard_controller écoute (document keydown) ; le handler
    # clique la cible [data-shortcut=new-card] → formulaire de nouvelle carte.
    page.execute_script(
      "document.dispatchEvent(new KeyboardEvent('keydown', {key:'M', shiftKey:true, bubbles:true}))"
    )
    # La cible Shift+M ouvre le formulaire en MODALE (turbo-frame card_modal),
    # plus une page pleine (#696, tri « périmé »).
    assert_selector "turbo-frame#card_modal input[name='card[title]']", wait: ATTENTE_SERVEUR
  end

  # ---- ISC-124 : formulaire de création ------------------------------------

  test "new-card form: Title, Assign(multi), Due, Notes + Save / Save-and-add-another / Never mind (ISC-124)" do
    sign_in_as @user
    visit new_card_column_card_path(@triage, ancienne: 1)
    assert_selector "h1", text: "Ajouter une carte à Triage"

    # Champs du formulaire.
    assert_field "card[title]"
    # 2026-08-29 — Assign card (multi) : LE sélecteur multi-membres à jetons ;
    # le <select multiple> de secours reste dans le DOM mais masqué par le JS.
    assert_selector "[data-testid=card-assignees-input]"
    assert_selector "input[name='card[due_on]']"                       # Due on (date)
    assert_selector "lexxy-editor"                                     # Notes riches (ActionText)
    # ISC-124/126 — les sous-tâches SONT au formulaire de création (#183). Cette
    # assertion disait l'inverse (« GAP documenté : pas de champ Sous-tâches ») et
    # ne passait que par accident : elle cherchait `todo[title]`, alors que les
    # rangées se nomment `subtasks[i][title]`. Un test qui documente le contraire
    # de ce que fait le code est pire qu'un test manquant — il autorise la
    # régression au nom de la parité. On assert donc l'affordance réelle : le
    # bloc de rangées et son bouton d'ajout (la première rangée naît au clic).
    assert_selector "[data-controller~=subtask-rows]"
    assert_button I18n.t("ui.ajouter_sous_tache")
    # Trois boutons Basecamp (libellés FR d'après le design).
    assert_button "Enregistrer la carte"
    assert_button "Enregistrer et en ajouter une autre"
    assert_link "Annuler"
    screenshot_responsive "cardtable-02-newcard-form"

    # Fonctionnel : créer 3 cartes, dont une via « Enregistrer et en ajouter une autre ».
    fill_in "card[title]", with: "Alpha"
    find("[data-testid=card-assignees-input]").click
    find("[data-testid=card-assignees-list] [role=option]", text: @other.display_name).click
    click_button "Enregistrer et en ajouter une autre"
    # Le redirect renvoie sur un formulaire VIERGE (h1 identique — on attend le champ vidé).
    assert_field "card[title]", with: ""

    fill_in "card[title]", with: "Bravo"
    click_button "Enregistrer la carte"
    assert_text "Alpha"      # de retour sur le board
    assert_text "Bravo"
    assert_selector "h1", text: "Tableau"

    # Troisième carte pour tenir l'exigence « 3 entrées » de la mission.
    visit new_card_column_card_path(@triage, ancienne: 1)
    fill_in "card[title]", with: "Charlie"
    click_button "Enregistrer la carte"
    assert_text "Charlie"
    screenshot_responsive "cardtable-02-board-after-add"
  end

  # ---- ISC-125 / 126 / 127 : détail de carte -------------------------------

  test "card detail: Move-along-to, Assigned, Due, Notes, Subtasks; a subtask never moves the card (ISC-125/126/127)" do
    card = seed_card(@wip, "Détail carte", due_on: Date.current + 7, assignees: [ @user ], content: "Mes notes de carte")
    seed_subtask(card, "Sous-tâche A", due_on: Date.current + 2, assignees: [ @other ])
    seed_subtask(card, "Sous-tâche B")
    sign_in_as @user
    visit card_path(card)
    assert_selector "h1", text: "Détail carte"

    # ISC-125 — « Déplacer vers… » (toutes les colonnes) + champs de la carte.
    # (Les libellés de section sont en majuscules CSS — on assert la donnée, pas le label.)
    assert_selector "select[aria-label='Déplacer vers…'][name='card[card_column_id]']"
    assert_text @user.display_name                           # assigné
    assert_text (Date.current + 7).strftime("%d/%m/%Y")      # échéance
    assert_text "Mes notes de carte"                         # notes

    # ISC-126 — sous-tâches : assignée + datée, badge fraction.
    assert_text "Sous-tâche A"
    assert_text @other.display_name   # assigné de la sous-tâche
    assert_text "0/2"                 # badge fraction
    screenshot_responsive "cardtable-03-card-detail"

    # ISC-126 (ajout) — le formulaire est REPLIÉ derrière son invite (details,
    # #696 tri « périmé ») : on l'ouvre de façon déterministe avant de remplir.
    page.execute_script("document.querySelector('[data-testid=subtask-add]').setAttribute('open','')")
    fill_in "todo[title]", with: "Sous-tâche C"
    # Soumission déterministe (requestSubmit) — le clic headless se perd (#696).
    page.execute_script("document.querySelector('[data-testid=subtask-add-form]').requestSubmit()")
    assert_text "Sous-tâche C"
    assert_text "0/3"

    # ISC-127 — cocher une sous-tâche NE complète PAS et NE déplace PAS la carte.
    # La case est devenue un BOUTON rond (button_to, même affordance que la fiche
    # to-do — #696 tri « périmé ») : on clique le premier bouton de bascule.
    page.execute_script("document.querySelector('[data-testid=subtask-check]').closest('form').requestSubmit()")
    assert_text "1/3", wait: ATTENTE_SERVEUR
    board!
    within "[data-column-id='#{@wip.id}']" do
      assert_text "Détail carte"              # toujours en « En cours »
    end
    assert_not card.recordable.done?
  end

  # ---- ISC-122 / 128 : déplacement + complétion ----------------------------

  test "a card moves across columns via Move-along-to and completes when it reaches Done (ISC-122/128)" do
    card = seed_card(@triage, "Carte mobile")
    sign_in_as @user

    visit card_path(card)
    find("select[name='card[card_column_id]'] option", exact_text: "En cours").select_option
    assert_selector "h1", text: "Tableau"
    within "[data-column-id='#{@wip.id}']" do
      assert_text "Carte mobile"
    end
    assert_equal @wip.id, card.reload.parent_id
    screenshot_responsive "cardtable-04-moved-wip"

    visit card_path(card)
    find("select[name='card[card_column_id]'] option", exact_text: "Terminé").select_option
    assert_selector "h1", text: "Tableau"
    assert card.reload.recordable.done?     # ISC-122 — complétion = colonne Done

    visit card_column_path(@done)           # la carte apparaît sur la page Terminé
    assert_text "Carte mobile"
    screenshot_responsive "cardtable-04-done"
    # NOTE parité : le déplacement drag&drop (ISC-128, chemin natif JS) est prouvé
    # côté serveur (reposition) — vérifié indirectement ici ; Playwright DnD = Michael.
  end

  # ---- ISC-129 : zone On Hold ----------------------------------------------

  test "On Hold zone: enable, empty state, and parking a card in [Col]: En pause (ISC-129)" do
    card = seed_card(@wip, "À mettre en pause")
    sign_in_as @user
    board!

    open_column_menu(@wip.id)
    within "[data-column-id='#{@wip.id}']" do
      click_button "Activer la pause"
    end
    within "[data-column-id='#{@wip.id}']" do
      # Libellé de la sous-zone (source « En pause », rendu UPPERCASE par CSS —
      # Selenium renvoie le texte transformé).
      assert_text "EN PAUSE"
      assert_text "Rien en pause"   # état vide
      # Le filet vit DANS la colonne (ISC-129) — pas un bloc posé à côté d'elle.
      assert_selector "[data-card-drag-hold] [data-card-drag-separator]"
    end
    screenshot_responsive "cardtable-05-onhold-enabled"

    # Parquer la carte via la destination « En cours : En pause ».
    visit card_path(card)
    find("select[name='card[card_column_id]'] option", exact_text: "En cours : En pause").select_option
    assert_selector "h1", text: "Tableau"
    assert card.reload.recordable.on_hold?

    within "[data-column-id='#{@wip.id}']" do
      assert_text "À mettre en pause"
      assert_no_text "Rien en pause"
    end
    screenshot_responsive "cardtable-05-onhold-parked"
  end

  # ---- ISC-130 : watch column ----------------------------------------------

  test "watching a column toggles Suivre/Ne plus suivre and lists the watcher (ISC-130)" do
    sign_in_as @user
    board!
    within "[data-column-id='#{@wip.id}']" do
      assert_text "Personne ne suit"        # état de départ
    end
    screenshot_responsive "cardtable-06-nobody-watching"

    # Depuis la page de la colonne (bouton direct — fiable).
    visit card_column_path(@wip)
    assert_button "Suivre cette colonne"
    click_button "Suivre cette colonne"
    # La redirection post-suivi ne revient pas forcément sur la page colonne
    # (#696 tri « périmé ») : on y retourne pour lire l'état basculé.
    visit card_column_path(@wip)
    assert_button "Ne plus suivre"

    board!
    within "[data-column-id='#{@wip.id}']" do
      assert_no_text "Personne ne suit"
      assert_selector "span[title='#{@user.display_name}']"   # avatar du watcher
    end
    screenshot_responsive "cardtable-06-watching"
    # NOTE parité : la notif « nouvelle carte → watchers » (ISC-130) est prouvée côté
    # serveur (notify! kind card_added) — vérifiée indirectement ici.
  end

  # ---- ISC-131 : gestion des colonnes --------------------------------------

  test "columns: add via +, rename, recolour, archive, collapse persisted per user (ISC-131)" do
    seed_card(@wip, "Carte WIP")
    sign_in_as @user
    board!

    # ISC-131 — ajouter une colonne : le « + » rond ouvre une MODALE (#696,
    # tri « périmé » — le champ permanent « + Colonne » a disparu du board).
    find("[data-testid='board-add-column']").click
    add_field = find("turbo-frame#card_modal input[name='card_column[title]']", wait: ATTENTE_SERVEUR)
    add_field.set("Révision")
    add_field.native.send_keys(:return)
    # #245 : le titre de la nouvelle colonne est un champ d'édition inline (valeur, pas texte).
    assert_selector "input[name='card_column[title]'][value='Révision']", wait: ATTENTE_SERVEUR
    new_rec = Recording.where(recordable_type: "CardColumn", title: "Révision").order(:created_at).last

    # ISC-131.2 — recolorer « En cours » en vert via le menu •••.
    open_column_menu(@wip.id)
    within "[data-column-id='#{@wip.id}']" do
      find("button[title='green']").click
    end
    # `assert_selector "h1", text: "Tableau"` ne prouvait rien ICI : contrairement
    # aux deux gestes plus haut — qui partent de la page CARTE, dont le titre est
    # celui de la carte, et où « Tableau » signale donc le retour au tableau — on
    # ne quitte jamais le tableau pour colorer une colonne. Le titre est le même
    # avant et après, l'attente passait instantanément, et la base se lisait avant
    # que la couleur ait atterri.
    attendre_en_base!("la couleur de la colonne n'a pas atterri") do
      @wip.recordable.reload.color == "green"
    end
    assert_equal "green", @wip.recordable.reload.color
    screenshot_responsive "cardtable-07-column-coloured"

    # ISC-131.1 — renommer « En cours » → « Développement » (champ inline, onblur).
    within "[data-column-id='#{@wip.id}']" do
      field = find("input[name='card_column[title]']")
      field.set("Développement")
      field.native.send_keys(:tab)   # blur → requestSubmit
    end
    assert_selector "input[name='card_column[title]'][value='Développement']", wait: ATTENTE_SERVEUR
    assert_equal "Développement", @wip.reload.title

    # ISC-131.3 — archiver la colonne « Révision » (vide, colonne de travail).
    open_column_menu(new_rec.id)
    within "[data-column-id='#{new_rec.id}']" do
      click_button "Archiver"
    end
    assert_selector "h1", text: "Tableau"
    assert_no_selector "input[name='card_column[title]'][value='Révision']"

    # ISC-131.4 — replier « Développement » (persistant par utilisateur).
    within "[data-column-id='#{@wip.id}']" do
      find("button[title='Réduire']").click
    end
    assert_selector "h1", text: "Tableau"
    within "[data-column-id='#{@wip.id}']" do
      assert_selector "button[title='Déployer']"   # état replié
    end
    assert @wip.reload.collapsed_by?(@user)
    screenshot_responsive "cardtable-07-column-collapsed"

    # Persistance : recharger le tableau → toujours replié pour cet utilisateur.
    board!
    within "[data-column-id='#{@wip.id}']" do
      assert_selector "button[title='Déployer']"
    end
    # NOTE parité : l'isolation du collapse par utilisateur (2 sessions) est prouvée
    # côté serveur (table column_collapses, unicité user+recording).
  end

  # ---- ISC-134 : filtre -----------------------------------------------------

  test "the board Filter narrows cards by title (ISC-134)" do
    seed_card(@wip, "Alpha tomate")
    seed_card(@wip, "Bravo carotte")
    sign_in_as @user
    board!
    assert_text "Alpha tomate"
    assert_text "Bravo carotte"

    fill_in "filter", with: "tomate"
    find("input[name='filter']").native.send_keys(:return)
    assert_text "Alpha tomate"
    assert_no_text "Bravo carotte"
    screenshot_responsive "cardtable-08-filter"
  end

  # ---- ISC-134.1 : spine réutilisée ----------------------------------------

  test "card reuses the recording spine: boost, bookmark, Notify me, comments (ISC-134.1)" do
    card = seed_card(@wip, "Carte spine")
    sign_in_as @user
    visit card_path(card)

    # Boost (spine boosts) — depuis ISC-184 le déclencheur ouvre le COMPOSEUR
    # partagé (quick-emoji + champ court), plus un bouton « Booster » à 🙌 figé
    # (#696, tri « périmé »).
    page.execute_script("document.querySelector('[data-testid=boost-composer]').setAttribute('open','')")
    within "[data-testid='boost-composer']" do
      click_button "🙌"
    end
    assert_selector "[data-testid='boost-chip']", text: "🙌"

    # Bookmark (spine bookmarks) — il a REJOINT la barre permanente (#432 :
    # première action promue sur chaque écran ; #696 tri « périmé »).
    assert_selector "[data-testid='pt-bookmark'][data-state='off']"
    find("[data-testid='pt-bookmark']").click
    assert_selector "[data-testid='pt-bookmark'][data-state='on']", wait: ATTENTE_SERVEUR

    # Notify me / Suivre (spine subscriptions).
    assert_button "Suivre"
    click_button "Suivre"
    assert_button "Suivi"
    screenshot_responsive "cardtable-09-spine"

    # Commentaires hérités (spine comments) — form de commentaire présent.
    assert_selector "form[action='#{card_comments_path(card)}']"
    editor = find("lexxy-editor [contenteditable]")
    editor.click
    editor.send_keys("Un commentaire hérité")
    click_button "Commenter"
    assert_text "Un commentaire hérité"
    screenshot_responsive "cardtable-09-comment"
  end
end
