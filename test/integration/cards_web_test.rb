require "test_helper"

class CardsWebTest < ActionDispatch::IntegrationTest
  # Ce que l'éditeur de l'app ne sait pas garder : une vidéo brute (un filet, lui, se reprend dans l'app).
  FILET_HORIZONTAL = %(<p>Avant</p><video src="https://exemple.org/v.mp4"></video>).freeze

  setup do
    @user = users(:one)
    @other = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    # Une session Academy : la page v1 d'une carte (`cards#show`) n'y est PAS redirigée vers l'app
    # React (#292), elle reste la page mesurée par ces tests. Les gestes (PATCH, POST) sont les mêmes.
    @project = Project.create!(hub: @hub, name: "Session IT", kind: "academy", creator: @user)
    @project.project_memberships.create!(user: @user)
    @project.project_memberships.create!(user: @other) # assignable : la borne exige un membre (3e relecture #292)
    @table = @project.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording
    cols = @table.children.where(recordable_type: "CardColumn").order(:position)
    @triage = cols.first
    @done = cols.last
  end

  test "create a card with title, multiple assignees, due and notes (ISC-124)" do
    assert_difference -> { Card.count }, 1 do
      post card_column_cards_path(@triage), params: { card: {
        title: "Corriger un bug",
        assignee_ids: [ @user.id, @other.id ],
        due_on: "2026-07-01",
        content: "<div>quelques détails</div>"
      } }
    end
    card = Recording.where(recordable_type: "Card").order(:created_at).last.recordable
    assert_equal "Corriger un bug", card.title
    assert_equal 2, card.assignees.count
    assert_equal Date.new(2026, 7, 1), card.due_on
    assert_includes card.content.to_plain_text, "détails"
  end

  test "creating a card with subtasks builds ordered child Todo recordings (ISC-124/126)" do
    assert_difference -> { Todo.count }, 2 do
      post card_column_cards_path(@triage), params: { card: { title: "Carte avec étapes" }, subtasks: {
        "0" => { title: "Étape 1", due_on: "2026-07-10", assignee_ids: [ @user.id, @other.id ] },
        "1" => { title: "Étape 2" }
      } }
    end
    card = Recording.where(recordable_type: "Card").order(:created_at).last
    subs = card.children.where(recordable_type: "Todo").order(:position).to_a
    assert_equal [ "Étape 1", "Étape 2" ], subs.map(&:title)
    assert_equal [ 0, 1 ], subs.map(&:position)
    assert_equal Date.new(2026, 7, 10), subs.first.recordable.due_on
    assert_equal 2, subs.first.recordable.assignees.count
    assert subs.last.recordable.assignees.empty?
  end

  test "blank subtask rows are ignored when creating a card (ISC-124)" do
    assert_difference -> { Todo.count }, 1 do
      post card_column_cards_path(@triage), params: { card: { title: "Carte" }, subtasks: {
        "0" => { title: "" },
        "1" => { title: "Vraie étape" }
      } }
    end
  end

  test "the new-card form exposes a subtasks field; the edit form does not (ISC-124)" do
    get new_card_column_card_path(@triage, ancienne: 1)
    assert_response :success
    assert_select "[data-controller~=?]", "subtask-rows"
    assert_select "template[data-subtask-rows-target=?]", "template"
    assert_select "button[data-action=?]", "subtask-rows#add"

    post card_column_cards_path(@triage), params: { card: { title: "Éditée" } }
    card = Recording.where(recordable_type: "Card").order(:created_at).last
    # « Modifier » vit dans l'app React : seule une carte à notes non-fichier garde le formulaire v1.
    card.recordable.update!(content: "<p>Avant</p>")
    ActionText::RichText.where(record: card.recordable).update_all(body: FILET_HORIZONTAL)
    get edit_card_path(card)
    assert_response :success
    assert_select "[data-controller~='subtask-rows']", false
  end

  test "Save and add another reopens the modal on the same column (ISC-123/124)" do
    post card_column_cards_path(@triage), params: { card: { title: "A" }, add_another: "1" }
    assert_redirected_to card_table_path(@table, add_to: @triage.id)
    # Le tableau préremplit alors la frame de modale, qui se rouvre sur cette colonne (page v1, ?ancienne=1 :
    # le tableau de tous les jours est l'écran React).
    get card_table_path(@table, add_to: @triage.id, ancienne: 1)
    assert_response :success
    assert_select "turbo-frame#card_modal[src=?]", new_card_column_card_path(@triage)
  end

  # ---- ISC-123/124/131 : les points d'entrée d'ajout, et la modale --------

  test "the board offers all three add-card entries, each targeting the modal frame (ISC-123)" do
    get card_table_path(@table, ancienne: 1)
    assert_response :success
    # (a) en tête de tableau, à côté du filtre — le chemin qui manquait.
    assert_select "[data-testid=board-add-card][href=?]", new_card_column_card_path(@triage)
    assert_select "[data-testid=board-add-card][data-turbo-frame=card_modal]"
    # (b) l'entrée par colonne, CONSERVÉE (demande explicite de Michael).
    assert_select "[data-testid=column-add-card][data-turbo-frame=card_modal]", minimum: 1
    # (c) l'entrée du ••• de la colonne.
    assert_select "[data-testid=menu-add-card][data-turbo-frame=card_modal]", minimum: 1
    # Le raccourci Shift+M clique la même cible, donc ouvre la même modale.
    assert_select "[data-shortcut=new-card][data-turbo-frame=card_modal]"
    # Et la frame qui reçoit les modales est posée sur la page.
    assert_select "turbo-frame#card_modal"
  end

  test "the card form is served in a dialog when the frame asks for it (ISC-124)" do
    get new_card_column_card_path(@triage), headers: { "Turbo-Frame" => "card_modal" }
    assert_response :success
    assert_select "turbo-frame#card_modal [data-testid=card-composer-modal]" do
      # Le titre nomme la destination, quel que soit le chemin emprunté.
      assert_select "h2", text: I18n.t("ui.nouvelle_carte_dans", column: @triage.recordable.display_name)
      # Champs au design system (pas de formulaire brut) + fermeture de modale.
      assert_select "input#card_title.input"
      assert_select "label.field-label[for=card_title]"
      assert_select "[data-testid=modal-close][data-action=?]", "modal#close"
    end
    # La soumission SORT de la frame, sinon le tableau s'afficherait dedans.
    assert_select "form[data-turbo-frame=_top]"
  end

  test "the same card form still renders full-page on direct access (ISC-124)" do
    get new_card_column_card_path(@triage, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=card-composer-modal]", 0
    assert_select "h1", text: I18n.t("ui.nouvelle_carte_dans", column: @triage.recordable.display_name)
    assert_select "input#card_title.input"
  end

  test "adding a column goes through a modal button, not a permanent text field (ISC-131)" do
    get card_table_path(@table, ancienne: 1)
    assert_response :success
    # Le bouton « + » ouvre la modale…
    assert_select "[data-testid=board-add-column][href=?]", new_card_table_card_column_path(@table)
    assert_select "[data-testid=board-add-column][data-turbo-frame=card_modal]"
    # …et le champ texte planté en permanence sur le board a disparu.
    assert_select "form[action=?] input[name=?]", card_table_card_columns_path(@table), "card_column[title]", 0
  end

  test "the column modal creates the column (ISC-131)" do
    get new_card_table_card_column_path(@table), headers: { "Turbo-Frame" => "card_modal" }
    assert_response :success
    assert_select "turbo-frame#card_modal [data-testid=column-composer-modal]" do
      assert_select "h2", text: I18n.t("ui.ajouter_une_colonne")
      assert_select "input#card_column_title.input"
      assert_select "label.field-label[for=card_column_title]"
    end

    assert_difference -> { CardColumn.count }, 1 do
      post card_table_card_columns_path(@table), params: { card_column: { title: "Montée" } }
    end
    created = @table.children.where(recordable_type: "CardColumn").order(:created_at).last
    assert_equal "Montée", created.title
    assert created.recordable.normal?, "une colonne ajoutée est une colonne de travail"
    # Elle se range AVANT « Terminé », qui reste la dernière (ISC-131, non régressé).
    kinds = @table.children.where(recordable_type: "CardColumn").active.order(:position, :created_at).map { |c| c.recordable.kind }
    assert_equal "done", kinds.last
  end

  test "the new-card form is titled for its column (ISC-123)" do
    get new_card_column_card_path(@triage, ancienne: 1)
    assert_response :success
    assert_select "h1", /#{@triage.recordable.display_name}/
    assert_select "select[name=?]", "card[assignee_ids][]"
    assert_select "input[name=?]", "card[due_on]"
  end

  test "card detail shows fields and a Move-along selector (ISC-125)" do
    post card_column_cards_path(@triage), params: { card: { title: "Bug", assignee_ids: [ @user.id ], due_on: "2026-07-02" } }
    card = Recording.where(recordable_type: "Card").order(:created_at).last
    get card_path(card)
    assert_response :success
    assert_select "h1", /Bug/
    assert_includes response.body, @user.display_name
    assert_select "select[name=?]", "card[card_column_id]"
    # La byline « Ajoutée par … » était rendue et protégée par RIEN : elle fait
    # pourtant partie nommée de l'ISC-125, et c'est le seul endroit de la fiche
    # qui dit d'où vient la carte.
    assert_includes response.body, I18n.t("ui.ajoutee_par", name: @user.display_name)
  end

  test "moving a card via the detail selector updates its column (ISC-125)" do
    post card_column_cards_path(@triage), params: { card: { title: "Bug" } }
    card = Recording.where(recordable_type: "Card").order(:created_at).last
    patch card_path(card), params: { card: { card_column_id: @done.id } }
    assert_equal @done.id, card.reload.parent_id
  end

  test "editing a card updates title, assignees, due and notes (ISC-124/125)" do
    post card_column_cards_path(@triage), params: { card: { title: "Bug" } }
    card = Recording.where(recordable_type: "Card").order(:created_at).last
    patch card_path(card), params: { card: {
      title: "Bug corrigé", assignee_ids: [ @other.id ], due_on: "2026-07-03", content: "<div>note</div>"
    } }
    assert_equal "Bug corrigé", card.reload.title
    assert_equal [ @other.id ], card.recordable.assignee_ids
    assert_equal Date.new(2026, 7, 3), card.recordable.due_on
  end

  test "l'écran de modification d'une carte est celui de l'app React" do
    cercle = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    cercle.project_memberships.create!(user: @user)
    table = cercle.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording
    colonne = table.children.where(recordable_type: "CardColumn").order(:position).first
    post card_column_cards_path(colonne), params: { card: { title: "Bug", due_on: "2026-07-02" } }
    card = Recording.where(recordable_type: "Card").order(:created_at).last
    get edit_card_path(card)
    assert_redirected_to "/app/projets/#{card.bucket_id}/cartes/#{card.id}"
    get card_path(card)
    assert_redirected_to "/app/projets/#{card.bucket_id}/cartes/#{card.id}"
  end

  test "the edit form renders with the card's current values (ISC-124), for notes holding a non-file attachment" do
    post card_column_cards_path(@triage), params: { card: { title: "Bug", due_on: "2026-07-02", content: "<p>Avant</p>" } }
    card = Recording.where(recordable_type: "Card").order(:created_at).last
    ActionText::RichText.where(record: card.recordable).update_all(body: FILET_HORIZONTAL)
    get edit_card_path(card)
    assert_response :success
    assert_select "input[name=?][value=?]", "card[title]", "Bug"
    assert_select "select[name=?]", "card[assignee_ids][]"
  end

  test "the board renders a card linking to its detail, plus add-card entries (ISC-123/125)" do
    post card_column_cards_path(@triage), params: { card: { title: "Visible sur le board" } }
    card = Recording.where(recordable_type: "Card").order(:created_at).last
    get card_table_path(@table, ancienne: 1)
    assert_response :success
    assert_select "a[href=?]", card_path(card), text: "Visible sur le board"
    assert_select "a[href=?]", new_card_column_card_path(@triage)
  end

  test "drag-reorder within a column renumbers positions (ISC-128)" do
    3.times { |i| post card_column_cards_path(@triage), params: { card: { title: "C#{i}" } } }
    cards = Recording.where(recordable_type: "Card").order(:created_at).to_a
    # drop the last card at the front of the same column
    patch card_path(cards.last), params: { card: { card_column_id: @triage.id, position: 0 } }
    ordered = @triage.children.where(recordable_type: "Card").active.order(:position, :created_at).to_a
    assert_equal cards.last.id, ordered.first.id
    assert_equal [ 0, 1, 2 ], ordered.map(&:position)
  end

  test "drag into another column places the card at the given index (ISC-128)" do
    post card_column_cards_path(@triage), params: { card: { title: "A" } }
    card = Recording.where(recordable_type: "Card").order(:created_at).last
    patch card_path(card), params: { card: { card_column_id: @done.id, position: 0 } }
    assert_equal @done.id, card.reload.parent_id
    assert_equal 0, card.reload.position
  end

  test "add a subtask to a card — a child Todo with assignee and due (ISC-126)" do
    post card_column_cards_path(@triage), params: { card: { title: "Carte" } }
    card = Recording.where(recordable_type: "Card").order(:created_at).last
    assert_difference -> { Todo.count }, 1 do
      post card_subtasks_path(card), params: { todo: { title: "Étape 1", due_on: "2026-07-05", assignee_ids: [ @user.id ] } }
    end
    sub = card.children.where(recordable_type: "Todo").last
    assert_equal "Étape 1", sub.title
    assert_equal Date.new(2026, 7, 5), sub.recordable.due_on
    assert_equal [ @user.id ], sub.recordable.assignee_ids
  end

  test "completing a subtask does NOT move or complete the card (ISC-127)" do
    post card_column_cards_path(@triage), params: { card: { title: "Carte" } }
    card = Recording.where(recordable_type: "Card").order(:created_at).last
    post card_subtasks_path(card), params: { todo: { title: "Étape" } }
    sub = card.children.where(recordable_type: "Todo").last
    patch todo_path(sub) # toggle complete (reuses TodosController#update)
    assert sub.recordable.reload.completed?
    assert_equal @triage.id, card.reload.parent_id
    assert_not card.recordable.done?
  end

  test "card detail lists subtasks with a fraction badge (ISC-126)" do
    post card_column_cards_path(@triage), params: { card: { title: "Carte" } }
    card = Recording.where(recordable_type: "Card").order(:created_at).last
    post card_subtasks_path(card), params: { todo: { title: "A" } }
    post card_subtasks_path(card), params: { todo: { title: "B" } }
    patch todo_path(card.children.where(recordable_type: "Todo").order(:position).first) # complete one
    get card_path(card)
    assert_response :success
    assert_includes response.body, "1/2"
  end

  test "watch and unwatch a column (ISC-130)" do
    assert_not @triage.subscribed?(@user)
    post subscriptions_path(recording_id: @triage.id)
    assert @triage.subscribed?(@user)
    post subscriptions_path(recording_id: @triage.id)
    assert_not @triage.subscribed?(@user)
  end

  test "adding a card to a watched column notifies watchers, not the creator (ISC-130)" do
    @triage.subscribe!(@other)
    assert_difference -> { Notification.where(recipient: @other, kind: "card_added").count }, 1 do
      post card_column_cards_path(@triage), params: { card: { title: "Nouvelle" } }
    end
    @triage.subscribe!(@user) # creator also watches
    assert_no_difference -> { Notification.where(recipient: @user, kind: "card_added").count } do
      post card_column_cards_path(@triage), params: { card: { title: "Autre" } }
    end
  end

  # « à CHAQUE nouvelle carte » (ISC-130) : le test précédent ne prouvait qu'UNE
  # notification pour UN ajout — le « à chaque » tenait à l'absence de `coalesce`
  # dans l'appel, c'est-à-dire à la lecture du code. Deux ajouts, deux notifications.
  test "chaque nouvelle carte d'une colonne suivie notifie à nouveau (ISC-130)" do
    @triage.subscribe!(@other)
    assert_difference -> { Notification.where(recipient: @other, kind: "card_added").count }, 3 do
      3.times { |i| post card_column_cards_path(@triage), params: { card: { title: "Carte #{i}" } } }
    end
  end

  test "board shows the watch toggle and empty-watcher state (ISC-130)" do
    get card_table_path(@table, ancienne: 1)
    assert_response :success
    assert_select "button", text: I18n.t("ui.watch_column")
    assert_includes response.body, I18n.t("ui.nobody_watching")
  end

  test "enable On Hold on a work column, refused on system columns (ISC-129/121)" do
    work = @table.children.where(recordable_type: "CardColumn").order(:position).find { |c| c.recordable.normal? }
    patch card_column_path(work), params: { card_column: { on_hold_enabled: true } }
    assert work.recordable.reload.on_hold_enabled
    patch card_column_path(@triage), params: { card_column: { on_hold_enabled: true } }
    assert_response :forbidden
    assert_not @triage.recordable.reload.on_hold_enabled
  end

  test "move a card to '[Col]: On hold' pauses it; moving back clears it (ISC-129)" do
    work = @table.children.where(recordable_type: "CardColumn").order(:position).find { |c| c.recordable.normal? }
    work.recordable.update!(on_hold_enabled: true)
    post card_column_cards_path(work), params: { card: { title: "Tâche" } }
    card = Recording.where(recordable_type: "Card").order(:created_at).last
    patch card_path(card), params: { card: { card_column_id: "#{work.id}:hold" } }
    assert card.recordable.reload.on_hold
    assert_equal work.id, card.reload.parent_id
    patch card_path(card), params: { card: { card_column_id: work.id } }
    assert_not card.recordable.reload.on_hold
  end

  test "board renders the ON HOLD zone and its empty state when enabled (ISC-129)" do
    work = @table.children.where(recordable_type: "CardColumn").order(:position).find { |c| c.recordable.normal? }
    work.recordable.update!(on_hold_enabled: true)
    get card_table_path(@table, ancienne: 1)
    assert_response :success
    assert_includes response.body, I18n.t("ui.on_hold_zone")
    assert_includes response.body, I18n.t("ui.nothing_on_hold")
  end

  test "the pause renders as a separator INSIDE the column, after the active cards (ISC-129)" do
    work = @table.children.where(recordable_type: "CardColumn").order(:position).find { |c| c.recordable.normal? }
    work.recordable.update!(on_hold_enabled: true)
    get card_table_path(@table, ancienne: 1)
    assert_response :success
    # Le filet titré et sa zone sont DES DESCENDANTS de la colonne — pas un bloc posé à côté.
    assert_select "[data-column-id='#{work.id}'] [data-card-drag-hold] [data-card-drag-separator]", 1
    assert_select "[data-column-id='#{work.id}'] [data-card-drag-hold]", text: /#{I18n.t("ui.on_hold_zone")}/
    # Et la colonne porte bien les deux régions : cartes actives puis pause.
    assert_select "[data-column-id='#{work.id}'] [data-card-drag-cards]", 1
    # La pause n'existe pas sur une colonne système (ISC-121 — pas de régression).
    assert_select "[data-column-id='#{@triage.id}'] [data-card-drag-hold]", 0
  end

  test "dropping a card under the separator pauses it, and it stays paused after reload (ISC-129)" do
    work = @table.children.where(recordable_type: "CardColumn").order(:position).find { |c| c.recordable.normal? }
    work.recordable.update!(on_hold_enabled: true)
    post card_column_cards_path(work), params: { card: { title: "Carte parquée" } }
    card = Recording.where(recordable_type: "Card").order(:created_at).last

    # Requête EXACTE que produit le glisser sous le filet : destination « <id>:hold »,
    # position vide (l'ordre des cartes actives ne concerne pas la pause).
    patch card_path(card), params: { card: { card_column_id: "#{work.id}:hold", position: "" } }
    assert card.recordable.reload.on_hold, "la carte lâchée sous le filet doit passer en pause"
    assert_equal work.id, card.reload.parent_id, "elle ne quitte pas la colonne"

    get card_table_path(@table, ancienne: 1) # rechargement : la pause a persisté et se rend sous le filet
    assert_select "[data-column-id='#{work.id}'] [data-card-drag-hold]", text: /Carte parquée/
    assert_select "[data-column-id='#{work.id}'] [data-card-drag-cards]", text: /Carte parquée/, count: 0
  end

  test "dropping a paused card above the separator lifts the pause (ISC-129)" do
    work = @table.children.where(recordable_type: "CardColumn").order(:position).find { |c| c.recordable.normal? }
    work.recordable.update!(on_hold_enabled: true)
    post card_column_cards_path(work), params: { card: { title: "Carte relancée" } }
    card = Recording.where(recordable_type: "Card").order(:created_at).last
    card.recordable.update!(on_hold: true)

    # Glisser au-dessus du filet = même colonne, destination sans « :hold », avec position.
    patch card_path(card), params: { card: { card_column_id: work.id, position: "0" } }
    assert_not card.recordable.reload.on_hold, "la carte lâchée au-dessus du filet sort de la pause"

    get card_table_path(@table, ancienne: 1)
    assert_select "[data-column-id='#{work.id}'] [data-card-drag-cards]", text: /Carte relancée/
    assert_select "[data-column-id='#{work.id}'] [data-card-drag-hold]", text: /Carte relancée/, count: 0
  end

  test "collapse and expand a work column, persisted per user (ISC-131.4)" do
    work = @table.children.where(recordable_type: "CardColumn").order(:position).find { |c| c.recordable.normal? }
    assert_not work.collapsed_by?(@user)
    post collapse_card_column_path(work)
    assert work.collapsed_by?(@user)
    post collapse_card_column_path(work)
    assert_not work.collapsed_by?(@user)
  end

  test "collapse is private per user and refused on system columns (ISC-131.4/121)" do
    work = @table.children.where(recordable_type: "CardColumn").order(:position).find { |c| c.recordable.normal? }
    work.toggle_collapse!(@user)
    assert work.collapsed_by?(@user)
    assert_not work.collapsed_by?(@other)
    post collapse_card_column_path(@triage)
    assert_response :forbidden
    assert_not @triage.collapsed_by?(@user)
  end

  test "a collapsed column hides its body on the board (ISC-131.4)" do
    work = @table.children.where(recordable_type: "CardColumn").order(:position).find { |c| c.recordable.normal? }
    post card_column_cards_path(work), params: { card: { title: "Cachée si réduite" } }
    post collapse_card_column_path(work)
    get card_table_path(@table, ancienne: 1)
    assert_response :success
    refute_includes response.body, "Cachée si réduite"
  end

  test "the board filters cards by title (ISC-134)" do
    post card_column_cards_path(@triage), params: { card: { title: "Réparer le toit" } }
    post card_column_cards_path(@triage), params: { card: { title: "Planter un arbre" } }
    get card_table_path(@table, filter: "toit", ancienne: 1)
    assert_response :success
    # Le titre retenu est rendu AVEC son surlignage (#430) — donc en morceaux.
    assert_select "a[href=?]", card_path(Recording.find_by(title: "Réparer le toit")), text: "Réparer le toit"
    assert_select "mark", text: "toit"
    refute_includes response.body, "Planter un arbre"
  end

  test "the board shows a filter field (ISC-134)" do
    get card_table_path(@table, ancienne: 1)
    assert_response :success
    assert_select "input[name=filter]"
  end

  test "a card inherits the spine — Notify-me, bookmark, boost, comment, trash (ISC-134.1)" do
    post card_column_cards_path(@triage), params: { card: { title: "Carte" } }
    card = Recording.where(recordable_type: "Card").order(:created_at).last

    # Notify-me + bookmark first (commenting auto-subscribes, so test the toggle on a clean card)
    post subscriptions_path(recording_id: card.id)
    assert card.subscribed?(@user)
    post bookmarks_path(recording_id: card.id)
    assert card.bookmarked?(@user)
    assert_difference -> { card.boosts.count }, 1 do
      post boosts_path(recording_id: card.id, content: "🙌")
    end
    assert_difference -> { card.comments.count }, 1 do
      post card_comments_path(card), params: { comment: { body: "Un commentaire" } }
    end
    patch trash_recording_path(card)
    assert_equal "trashed", card.reload.status
  end

  # ---- ISC-126 : sous-tâches rondes, éditables, ajout replié, réordonnables ----

  def seed_subtasks(card, *titles)
    titles.map.with_index do |t, i|
      post card_subtasks_path(card), params: { todo: { title: t } }
      card.children.where(recordable_type: "Todo").order(:position, :created_at).to_a[i]
    end
    card.children.where(recordable_type: "Todo").order(:position, :created_at).to_a
  end

  # 2026-08-28 — L'AJOUT N'EST PLUS REPLIÉ. Il l'était depuis ISC-126 : une
  # invite « Ajouter une sous-tâche… », un panneau de trois champs derrière. À la
  # demande de Michael (« améliore la création/édition de sous-tâches »), le
  # champ de titre est désormais TOUJOURS LÀ, en dernière ligne de la liste, et
  # seuls les détails (échéance, assigné·e·s) restent repliés. Écart de parité
  # assumé : chez eux l'invite ouvre le panneau entier, ici on tape et on entre.
  test "subtask rows use ROUND checkboxes and a one-line composer (ISC-126, revu 2026-08-28)" do
    post card_column_cards_path(@triage), params: { card: { title: "Carte" } }
    card = Recording.where(recordable_type: "Card").order(:created_at).last
    seed_subtasks(card, "Étape 1")

    get card_path(card)
    assert_response :success
    # Cases RONDES : jamais une <input type=checkbox> carrée sur la liste.
    assert_select "[data-testid=subtask-list] input[type=checkbox]", 0
    assert_select "[data-testid=subtask-check]" do |els|
      assert_includes els.first["class"], "rounded-full"
    end
    # Le COMPOSEUR : un champ de titre visible d'emblée, dans le formulaire d'ajout.
    assert_select "form[data-testid=subtask-add-form][action=?]", card_subtasks_path(card) do
      assert_select "input[name=?][data-testid=subtask-add-title]", "todo[title]"
    end
    # Les DÉTAILS restent repliés, aux styles du DS et pas en formulaire brut.
    assert_select "details[data-testid=subtask-add]:not([open])" do
      assert_select "summary", text: /#{Regexp.escape(I18n.t("ui.subtask_add_details"))}/
      assert_select ".field-label", minimum: 2
      assert_select "input.input-sm", minimum: 1
    end
  end

  test "an existing subtask is editable — label, assignee and date (ISC-126)" do
    post card_column_cards_path(@triage), params: { card: { title: "Carte" } }
    card = Recording.where(recordable_type: "Card").order(:created_at).last
    sub = seed_subtasks(card, "Titre initial").first
    # L'assigné doit voir le projet (borne `assignable_users`, 2e relecture #292).
    @project.project_memberships.find_or_create_by!(user: @other)

    get card_path(card)
    assert_select "[data-testid=subtask-edit-form][action=?]", todo_path(sub)

    patch todo_path(sub), params: { todo: { title: "Titre corrigé", due_on: "2026-08-12", assignee_ids: [ @other.id ] } }
    assert_equal "Titre corrigé", sub.reload.title
    assert_equal Date.new(2026, 8, 12), sub.recordable.due_on
    assert_equal [ @other.id ], sub.recordable.assignee_ids
    # Éditer une sous-tâche ne saute pas sur sa page propre : on revient au parent.
    assert_redirected_to todo_path(sub) # pas de Referer en test → fallback

    # Mode « sans date » : soumettre la date vide la retire.
    patch todo_path(sub), params: { todo: { due_on: "" } }
    assert_nil sub.recordable.reload.due_on
  end

  test "subtasks reorder, and the order survives a reload (ISC-126)" do
    post card_column_cards_path(@triage), params: { card: { title: "Carte" } }
    card = Recording.where(recordable_type: "Card").order(:created_at).last
    subs = seed_subtasks(card, "A", "B", "C")
    assert_equal %w[A B C], subs.map(&:title)

    # La requête que produit le glisser : l'ordre complet, recalculé depuis le DOM.
    patch reorder_card_subtasks_path(card), params: {
      order: [ { id: subs[2].id, position: 0 }, { id: subs[0].id, position: 1 }, { id: subs[1].id, position: 2 } ]
    }, as: :json
    assert_response :no_content

    # Rechargé depuis la base — donc l'ordre a bien survécu.
    assert_equal %w[C A B], card.children.where(recordable_type: "Todo").order(:position, :created_at).map(&:title)
    get card_path(card)
    assert_response :success
    keys = css_select("[data-testid=subtask-row]").map { |el| el["data-key"].to_i }
    assert_equal [ subs[2].id, subs[0].id, subs[1].id ], keys
  end

  test "reorder ignores a subtask id that belongs to another card (ISC-126)" do
    post card_column_cards_path(@triage), params: { card: { title: "Carte A" } }
    card_a = Recording.where(recordable_type: "Card").order(:created_at).last
    seed_subtasks(card_a, "A1")
    post card_column_cards_path(@triage), params: { card: { title: "Carte B" } }
    card_b = Recording.where(recordable_type: "Card").order(:created_at).last
    foreign = seed_subtasks(card_b, "B1").first
    before = foreign.position

    patch reorder_card_subtasks_path(card_a), params: { order: [ { id: foreign.id, position: 9 } ] }, as: :json
    assert_response :no_content
    assert_equal before, foreign.reload.position, "une id étrangère est ignorée en silence"
  end

  test "ticking a subtask leaves the card in its column and updates the fraction (ISC-126/127)" do
    post card_column_cards_path(@triage), params: { card: { title: "Carte" } }
    card = Recording.where(recordable_type: "Card").order(:created_at).last
    subs = seed_subtasks(card, "A", "B")
    assert_equal [ 0, 2 ], card.recordable.subtask_progress

    patch todo_path(subs.first)
    assert subs.first.recordable.reload.completed?
    # ISC-127 — la carte n'a PAS bougé, et n'est pas devenue « terminée ».
    assert_equal @triage.id, card.reload.parent_id
    assert_not card.recordable.done?
    # Le badge fraction suit (non-régression du rendu sur la face de la carte).
    assert_equal [ 1, 2 ], card.recordable.subtask_progress
    get card_table_path(@table, ancienne: 1)
    assert_select "[title=?]", I18n.t("ui.sous_taches"), text: "1/2"
  end

  test "card detail surfaces inherited comments and spine actions (ISC-134.1)" do
    post card_column_cards_path(@triage), params: { card: { title: "Carte" } }
    card = Recording.where(recordable_type: "Card").order(:created_at).last
    post card_comments_path(card), params: { comment: { body: "Bonjour la carte" } }
    get card_path(card)
    assert_response :success
    assert_includes response.body, "Bonjour la carte"
    # La barre de boost partagée (art. 1099) porte le bouton Booster.
    assert_select "[data-testid=boost-bar] [data-testid=boost-button]"
  end

  test "card detail groups manage actions behind a ••• overflow menu (parité Basecamp)" do
    post card_column_cards_path(@triage), params: { card: { title: "Carte" } }
    card = Recording.where(recordable_type: "Card").order(:created_at).last
    get card_path(card)
    assert_response :success
    # La barre permanente porte « Modifier » en action promue — comme chez eux,
    # où la carte affiche « Bookmark · Edit · ··· » — et le ••• porte le reste.
    assert_select "[data-testid=perma-toolbar]" do
      assert_select "a[href=?]", edit_card_path(card), text: I18n.t("ui.modifier")
      assert_select "[data-testid=overflow-trigger]"
      assert_select "[data-testid=overflow-panel]" do
        assert_select "form[action=?]", trash_recording_path(card)
      end
    end
  end

  test "the card ••• wires every inherited spine action (ISC-134.1)" do
    post card_column_cards_path(@triage), params: { card: { title: "Carte" } }
    card = Recording.where(recordable_type: "Card").order(:created_at).last
    get card_path(card)
    assert_response :success
    assert_select "[data-testid=overflow-panel]" do
      # Copier le lien — controller `clipboard` partagé, source = l'URL de la carte.
      assert_select "[data-testid=copy-link] input[data-clipboard-target=source][value=?]", card_url(card)
      # Journal des modifications — pointe le fil d'Event de la carte.
      assert_select "[data-testid=change-log][href='#card-thread']", text: I18n.t("ui.change_log")
      # Qui a été prévenu — état vide explicite quand personne ne l'a été.
      assert_select "[data-testid=notified]", text: /#{I18n.t("ui.nobody_notified")}/
      # Archiver et corbeille — les deux actions `recordings#…` de la spine.
      assert_select "form[action=?]", archive_recording_path(card)
      assert_select "form[action=?]", trash_recording_path(card)
    end
  end

  test "moving a card records a dated Event naming the destination column (ISC-128/134.1)" do
    post card_column_cards_path(@triage), params: { card: { title: "Carte" } }
    card = Recording.where(recordable_type: "Card").order(:created_at).last

    assert_difference -> { card.events.where(action: "moved").count }, 1 do
      patch card_path(card), params: { card: { card_column_id: @done.id } }
    end
    event = card.events.where(action: "moved").last
    assert_equal @user, event.actor
    assert_equal @done.recordable.display_name, event.details["column"]

    # Un patch qui ne change PAS de colonne ne fabrique pas d'entrée de fil.
    assert_no_difference -> { card.events.where(action: "moved").count } do
      patch card_path(card), params: { card: { card_column_id: @done.id } }
    end
  end

  test "the pause is a named destination in the card thread (ISC-129/134.1)" do
    work = @table.children.where(recordable_type: "CardColumn").order(:position).find { |c| c.recordable.normal? }
    work.recordable.update!(on_hold_enabled: true)
    post card_column_cards_path(work), params: { card: { title: "Carte" } }
    card = Recording.where(recordable_type: "Card").order(:created_at).last

    patch card_path(card), params: { card: { card_column_id: "#{work.id}:hold" } }
    event = card.events.where(action: "moved").last
    assert_equal "#{work.recordable.display_name} : #{I18n.t("ui.on_hold")}", event.details["column"]
  end

  test "the card thread interleaves moves and comments in chronological order (ISC-134.1)" do
    post card_column_cards_path(@triage), params: { card: { title: "Carte" } }
    card = Recording.where(recordable_type: "Card").order(:created_at).last

    # Un déplacement, PUIS un commentaire, PUIS un second déplacement.
    patch card_path(card), params: { card: { card_column_id: @done.id } }
    post card_comments_path(card), params: { comment: { body: "Enfin terminé" } }
    patch card_path(card), params: { card: { card_column_id: @triage.id } }

    kinds = card.thread.map(&:first)
    assert_equal [ :event, :event, :comment, :event ], kinds,
      "le fil mêle les Events (création + 2 déplacements) et le commentaire, du plus ancien au plus récent"

    get card_path(card)
    assert_response :success
    assert_select "[data-testid=card-thread]" do
      assert_select "[data-testid=thread-event]", 3
      assert_select "[data-testid=thread-comment]", 1
    end
    # La ligne de déplacement nomme l'auteur, la destination et la date.
    assert_includes response.body, I18n.t("ui.card_moved_to", column: @done.recordable.display_name)
    assert_includes response.body, "Enfin terminé"
  end

  # 3e relecture #292 : la v1 de l'écran carte tient la même borne que l'API.
  def etranger_au_projet
    user = User.create!(email_address: "etrangere@exemple.org", first_name: "Etrangere", last_name: "Exemple",
                        password: "secret-secret-1")
    hubs(:catalunya).memberships.create!(user: user, role: "member")
    user
  end

  test "creer une carte avec un utilisateur d'un autre hub : alerte, aucune carte, aucune notification" do
    etranger = etranger_au_projet
    assert_no_difference -> { Card.count } do
      assert_no_difference -> { Notification.where(recipient: etranger).count } do
        post card_column_cards_path(@triage), params: { card: { title: "Intrus", assignee_ids: [ etranger.id ] } }
      end
    end
    assert_redirected_to root_path
    assert_equal I18n.t("flash.cards.assignees_not_members"), flash[:alert]
    assert_empty TodoAssignment.where(user: etranger)
  end

  test "creer une carte avec une sous-tache confiee a un utilisateur d'un autre hub : rien n'est ecrit" do
    etranger = etranger_au_projet
    assert_no_difference -> { Recording.where(bucket: @project, recordable_type: %w[Card Todo]).count } do
      post card_column_cards_path(@triage), params: {
        card: { title: "Intrus" },
        subtasks: { "0" => { title: "Creuser", assignee_ids: [ etranger.id ] } }
      }
    end
    assert_equal I18n.t("flash.cards.assignees_not_members"), flash[:alert]
    assert_equal 0, Notification.where(recipient: etranger).count
  end

  test "modifier une carte avec un utilisateur d'un autre hub : alerte, aucune assignation" do
    etranger = etranger_au_projet
    card = Card.post!(@triage, creator: @user, title: "Planter")
    assert_no_difference -> { Notification.where(recipient: etranger).count } do
      patch card_path(card), params: { card: { title: "Renommee", assignee_ids: [ etranger.id ] } }
    end
    assert_equal I18n.t("flash.cards.assignees_not_members"), flash[:alert]
    assert_equal "Planter", card.reload.title
    assert_empty card.recordable.assignee_ids
  end
end
