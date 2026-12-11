require "test_helper"

class CardTableWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    # Session Academy : les pages v1 d'une colonne et d'une carte n'y sont pas redirigées vers l'app
    # React (#292) ; ce sont elles que ces tests mesurent.
    @project = Project.create!(hub: @hub, name: "Session IT", kind: "academy", creator: @user)
    @project.project_memberships.create!(user: @user)
    @table = @project.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording
    @columns = @table.children.where(recordable_type: "CardColumn").order(:position)
  end

  test "add a card to Triage, then move it to Terminé (done)" do
    triage = @columns.first
    done = @columns.last

    assert_difference -> { Card.count }, 1 do
      post card_column_cards_path(triage), params: { card: { title: "Corriger un bug" } }
    end
    card = Recording.where(recordable_type: "Card").order(:created_at).last
    assert_not card.recordable.done?

    patch card_path(card), params: { card: { card_column_id: done.id } }
    assert card.reload.parent_id == done.id
    assert card.recordable.done?
  end

  test "board renders the restriction matrix, colour menu and no card checkbox (ISC-121/122/131.2)" do
    @columns.second.recordable.update!(color: "green") # "En cours"

    get card_table_path(@table, ancienne: 1)
    assert_response :success

    # Done is now a compact rail linking to its own column page (Basecamp layout), not an inline column.
    assert_select "a[href=?]", card_column_path(@columns.find { |c| c.recordable.done? })
    # Deux affordances de renommage par colonne renommable (Triage + En cours) :
    # l'en-tête ET l'entrée « Renommer » du ••• (ISC-131.1, #428) — donc 4 champs.
    # Le champ d'ajout de colonne planté sur le board a disparu avec ISC-131 (#426),
    # remplacé par un bouton « + » qui ouvre une modale : c'est pourquoi 4 et non 5.
    # (Les deux PR se contredisaient sur ce compteur ; arbitré à l'intégration.)
    assert_select "input[name=?]", "card_column[title]", count: 4
    assert_select "[data-testid=column-rename]", count: 2
    assert_select "[data-testid=board-add-column]"
    # ••• column menu is present and a coloured column renders an inline accent (Tailwind-purge-proof).
    assert_select "summary", text: "•••"
    # Le liseré n'est plus une `border-top` de 3 px : mesuré chez eux le
    # 2026-08-03, l'accent ET le fond teinté viennent d'un SEUL
    # `linear-gradient`, dont la première bande fait **4 px**.
    assert_includes response.body, "linear-gradient(#5a8f57, #5a8f57 4px" # muted feuille (Humus & Prune palette)
    # ISC-122 anti: completion is column membership, never a card checkbox.
    # Borné au BOARD (card-drag) : l'oracle « zéro checkbox sur la page » s'est
    # mis à compter la case « projets archivés » du panneau de saut de l'EN-TÊTE
    # (ISC-175) — hors sujet pour une anti qui parle des cartes.
    assert_select "[data-controller~=card-drag] input[type=checkbox]", false
  end

  # ---- ISC-130 : l'avatar d'un surveillant est sa PHOTO (#431) --------------

  test "a watcher with a photo renders an image in the column header (ISC-130)" do
    work = @columns.find { |c| c.recordable.normal? }
    @user.avatar.attach(io: file_fixture("avatar.png").open, filename: "avatar.png", content_type: "image/png")
    work.subscribe!(@user)

    get card_table_path(@table, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=watching-label]", text: I18n.t("ui.watching_label")
    assert_select "[data-testid=watchers]" do
      # Une VRAIE image, servie par ActiveStorage — plus une initiale écrite à la main.
      assert_select "img[alt=?]", @user.display_name
      # L'initiale reste posée dessous, cachée : c'est le repli si l'image échoue.
      assert_select "[data-avatar-target=fallback][hidden]"
    end
  end

  test "a watcher without a photo still renders their initial (ISC-130 — l'état vide)" do
    work = @columns.find { |c| c.recordable.normal? }
    assert_not @user.avatar.attached?
    work.subscribe!(@user)

    get card_table_path(@table, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=watchers]" do
      assert_select "img", 0
      assert_select "span[title=?]", @user.display_name, text: avatar_initial_for(@user)
    end
  end

  test "the column page renders assignee photos too, same partial (ISC-130)" do
    work = @columns.find { |c| c.recordable.normal? }
    @user.avatar.attach(io: file_fixture("avatar.png").open, filename: "avatar.png", content_type: "image/png")
    post card_column_cards_path(work), params: { card: { title: "Assignée", assignee_ids: [ @user.id ] } }

    get card_column_path(work)
    assert_response :success
    assert_select "img[alt=?]", @user.display_name
  end

  private

  # L'initiale telle que la calcule `ApplicationHelper#avatar_initial` (2 lettres
  # quand le nom a deux mots) — on vérifie le rendu réel, pas une supposition.
  def avatar_initial_for(user)
    name = user.display_name.to_s.strip
    words = name.split(/\s+/)
    (words.size >= 2 ? words.first(2).map { |w| w[0] }.join : name[0, 2]).upcase
  end

  public
  # ---- ISC-134 / ISC-364 : le filtre du tableau (#430) --------------------

  def seed_card(column, title)
    post card_column_cards_path(column), params: { card: { title: title } }
    Recording.where(recordable_type: "Card").order(:created_at).last
  end

  test "filtering hides the columns that became empty, and counters follow (ISC-134)" do
    triage = @columns.find { |c| c.recordable.triage? }
    work = @columns.find { |c| c.recordable.normal? }
    seed_card(triage, "Réparer la clôture")
    seed_card(work, "Commander les paillis")
    seed_card(work, "Réparer le portail")

    get card_table_path(@table, filter: "réparer", ancienne: 1)
    assert_response :success
    # Les deux colonnes qui portent un résultat sont là…
    assert_select "[data-column-id=?]", triage.id.to_s
    assert_select "[data-column-id=?]", work.id.to_s
    # …et le compteur de la colonne de travail dit 1, pas 2.
    assert_select "[data-column-id='#{work.id}'] [data-testid=column-count]", text: "(1)"
    # « Pas maintenant » et « Terminé » n'ont aucun résultat : leurs rails disparaissent.
    assert_select "a[href=?]", card_column_path(@columns.find { |c| c.recordable.not_now? }), 0
    assert_select "a[href=?]", card_column_path(@columns.find { |c| c.recordable.done? }), 0
    # Hors filtre, tout revient — une colonne vide est un état de travail normal.
    get card_table_path(@table, ancienne: 1)
    assert_select "a[href=?]", card_column_path(@columns.find { |c| c.recordable.done? })
  end

  test "the filter state lives in the URL and survives a reload (ISC-134)" do
    triage = @columns.find { |c| c.recordable.triage? }
    seed_card(triage, "Réparer la clôture")
    seed_card(triage, "Planter un arbre")

    # Une simple requête sur l'URL suffit à rendre l'état filtré : rien n'est en session.
    get card_table_path(@table, filter: "clôture", ancienne: 1)
    assert_response :success
    assert_select "input[name=filter][value=?]", "clôture"
    refute_includes response.body, "Planter un arbre"
    # …et la croix ramène au tableau complet.
    assert_select "[data-testid=filter-clear][href=?]", card_table_path(@table)

    get card_table_path(@table, ancienne: 1)
    assert_select "[data-testid=filter-clear]", 0
    assert_includes response.body, "Planter un arbre"
  end

  test "the filter ignores accents, both ways (ISC-364)" do
    triage = @columns.find { |c| c.recordable.triage? }
    seed_card(triage, "Voyage en Grèce")
    seed_card(triage, "Voyage en Grece") # sans accent, saisi par quelqu'un d'autre

    # « grece » trouve les DEUX…
    get card_table_path(@table, filter: "grece", ancienne: 1)
    assert_response :success
    assert_select "[data-card-drag-target=card]", 2
    # …et « grèce » aussi : le repli vaut des deux côtés de la comparaison.
    get card_table_path(@table, filter: "grèce", ancienne: 1)
    assert_select "[data-card-drag-target=card]", 2
  end

  test "the matched fragment is highlighted, accents ignored (ISC-134/364)" do
    triage = @columns.find { |c| c.recordable.triage? }
    seed_card(triage, "Voyage en Grèce")

    get card_table_path(@table, filter: "grece", ancienne: 1)
    assert_response :success
    # Le titre reste rendu AVEC ses accents ; seul le fragment est marqué.
    assert_select "mark", text: "Grèce"
    assert_select "a", text: "Voyage en Grèce"
  end

  # ---- ISC-363 : consulter et restaurer les colonnes archivées (#429) -------

  test "archiving a column takes its cards along, both readable in the project archive (ISC-363)" do
    work = @columns.find { |c| c.recordable.normal? }
    post card_column_cards_path(work), params: { card: { title: "Carte A" } }
    post card_column_cards_path(work), params: { card: { title: "Carte B" } }

    post archive_card_column_path(work)
    assert_equal "archived", work.reload.status
    cards = work.children.where(recordable_type: "Card").to_a
    assert_equal [ "archived" ], cards.map(&:status).uniq
    # Le MÊME instant d'archivage — c'est ce qui rend la restauration en bloc exacte.
    assert_equal [ work.archived_at ], cards.map(&:archived_at).uniq

    # La surface d'archivés du projet — celle qui existait déjà — les montre tous.
    get "/api/v1/my/projects/#{@project.id}/archived"
    assert_response :success
    elements = JSON.parse(response.body)["project_archived"]["elements"]
    assert_includes elements.map { _1["title"] }, work.title
    # Les cartes y sont lisibles, décalées sous leur colonne (`avec_parent`, sans bouton propre).
    enfants = elements.select { _1["avec_parent"] }
    assert_equal [ "Carte A", "Carte B" ], enfants.map { _1["title"] }.sort
    assert_equal [ work.title ], enfants.map { _1["avec_parent"] }.uniq
    assert_nil elements.find { _1["title"] == work.title }["avec_parent"]
  end

  test "the board links to the archive only when a column is archived (ISC-363)" do
    get card_table_path(@table, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=archived-columns-link]", 0, "rien à consulter, donc pas de lien"

    work = @columns.find { |c| c.recordable.normal? }
    post archive_card_column_path(work)
    get card_table_path(@table, ancienne: 1)
    assert_select "[data-testid=archived-columns-link][href=?]", archived_project_path(@project) do
      assert_select "*", text: /#{I18n.t("ui.archived_columns_link")}/
    end
  end

  test "restoring an archived column brings its cards back (ISC-363)" do
    work = @columns.find { |c| c.recordable.normal? }
    post card_column_cards_path(work), params: { card: { title: "Carte A" } }
    post card_column_cards_path(work), params: { card: { title: "Carte B" } }
    post archive_card_column_path(work)

    patch restore_recording_path(work)
    assert_equal "active", work.reload.status
    assert_nil work.archived_at
    # Les DEUX cartes sont revenues — c'était le défaut : la colonne revenait vide.
    cards = work.children.where(recordable_type: "Card").to_a
    assert_equal [ "active" ], cards.map(&:status).uniq
    # Et elle est de nouveau sur le tableau.
    get card_table_path(@table, ancienne: 1)
    assert_select "[data-column-id=?]", work.id.to_s
    assert_includes response.body, "Carte A"
  end

  test "a card archived on its own does NOT come back with its column (ISC-363)" do
    work = @columns.find { |c| c.recordable.normal? }
    post card_column_cards_path(work), params: { card: { title: "Partie avant" } }
    lone = work.children.where(recordable_type: "Card").last
    lone.archive! # archivée séparément, AVANT la colonne
    travel 1.minute do
      post card_column_cards_path(work), params: { card: { title: "Partie avec" } }
      post archive_card_column_path(work)
    end

    patch restore_recording_path(work)
    assert_equal "archived", lone.reload.status, "un choix pris pour elle seule n'est pas défait"
    assert_equal "active", work.children.find_by(title: "Partie avec").status
  end

  test "a trashed column is not in the archive, and vice versa (ISC-363)" do
    work = @columns.find { |c| c.recordable.normal? }
    delete card_column_path(work) # corbeille (colonne vide — régime existant)
    assert_equal "trashed", work.reload.status

    get "/api/v1/my/projects/#{@project.id}/archived"
    assert_response :success
    assert_not_includes JSON.parse(response.body)["project_archived"]["elements"].map { _1["title"] }, work.title
    get "/api/v1/my/projects/#{@project.id}/trash"
    assert_response :success
    assert_includes JSON.parse(response.body)["project_trash"]["elements"].map { _1["title"] }, work.title
    # …et le tableau ne propose pas le lien d'archive pour une colonne à la corbeille.
    get card_table_path(@table, ancienne: 1)
    assert_select "[data-testid=archived-columns-link]", 0
  end

  test "an archived column from another hub is never visible (isolation)" do
    other_hub = hubs(:catalunya)
    other_user = users(:two)
    other_project = Project.create!(hub: other_hub, name: "Ailleurs", kind: "circle", creator: other_user)
    other_table = other_project.install_tool!(kind: "card_table", name: "Tableau", creator: other_user).root_recording
    foreign = other_table.children.where(recordable_type: "CardColumn").find { |c| c.recordable.normal? }
    foreign.archive_with_children!

    # Depuis MON hub, la surface d'archivés de MON projet ne la montre pas…
    get "/api/v1/my/projects/#{@project.id}/archived"
    assert_response :success
    assert_not_includes JSON.parse(response.body)["project_archived"]["elements"].map { _1["id"] }, foreign.id
    # …et je ne peux pas la restaurer en forgeant la requête.
    patch restore_recording_path(foreign)
    assert_response :not_found
    assert_equal "archived", foreign.reload.status
  end

  # ---- ISC-131.1/.2/.4 + ISC-362 : la colonne comme objet (#428) ----------

  test "the column ••• carries a Rename entry, and it renames (ISC-131.1)" do
    work = @columns.find { |c| c.recordable.normal? }
    get card_table_path(@table, ancienne: 1)
    assert_response :success
    assert_select "[data-column-id=?] [data-testid=column-rename]", work.id.to_s do
      assert_select "summary", text: I18n.t("ui.renommer")
      assert_select "form[action=?] [data-testid=column-rename-field]", card_column_path(work)
    end
    # Le renommage au clic sur le nom reste disponible en plus (deux affordances).
    assert_select "[data-column-id=?] input[name=?]", work.id.to_s, "card_column[title]", minimum: 2

    patch card_column_path(work), params: { card_column: { title: "Montée" } }
    assert_equal "Montée", work.reload.title
    # …et jamais sur une colonne système (ISC-121 non régressé).
    assert_select "[data-column-id=?] [data-testid=column-rename]", @columns.find { |c| c.recordable.done? }.id.to_s, 0
  end

  test "the chosen colour tints the column background and its cards, without rounding (ISC-131.2)" do
    work = @columns.find { |c| c.recordable.normal? }
    work.recordable.update!(color: "teal")
    post card_column_cards_path(work), params: { card: { title: "Teintée" } }

    get card_table_path(@table, ancienne: 1)
    assert_response :success
    hex = "#4f8a7e" # teal, palette Humus & Prune
    column = css_select("[data-column-id='#{work.id}']").first
    # 2026-08-03 : le liseré et le fond viennent d'un SEUL `linear-gradient`,
    # dont la première bande fait 4 px — c'est leur mécanique exacte, relevée
    # après une première lecture fausse qui ne regardait que `background-color`.
    assert_includes column["style"], "linear-gradient(#{hex}, #{hex} 4px", "le liseré de 4 px ouvre le dégradé"
    assert_includes column["style"], "color-mix(in srgb, #{hex} 7%", "le FOND est teinté, pas seulement le liseré"
    # Rayon 4 px, mesuré sur leur `article.kanban-column` : l'ancienne assertion
    # « aucun arrondi » venait d'une lecture antérieure au relevé chiffré.
    assert_includes column["class"], "rounded"
    # Et la teinte descend sur les cartes de cette colonne.
    card = css_select("[data-column-id='#{work.id}'] [data-card-drag-target=card]").first
    assert_includes card["style"], "color-mix(in srgb, #{hex} 7%"
  end

  test "a collapsed column renders vertical, and the state stays private per user (ISC-131.4)" do
    work = @columns.find { |c| c.recordable.normal? }
    get card_table_path(@table, ancienne: 1)
    # Déployée : flèches convergentes pour replier, titre horizontal.
    assert_select "[data-column-id=?] [data-testid=icon-collapse]", work.id.to_s
    assert_select "[data-column-id=?] [data-testid=column-vertical-title]", work.id.to_s, 0

    post collapse_card_column_path(work)
    get card_table_path(@table, ancienne: 1)
    assert_response :success
    # Repliée : titre VERTICAL (writing-mode), et flèches divergentes pour déployer.
    assert_select "[data-column-id=?] [data-testid=column-vertical-title]", work.id.to_s do |els|
      assert_includes els.first["style"], "vertical-rl"
    end
    assert_select "[data-column-id=?] [data-testid=icon-expand]", work.id.to_s
    # Le repli reste privé : un autre utilisateur voit la colonne déployée.
    assert work.collapsed_by?(@user)
    assert_not work.collapsed_by?(users(:two))
  end

  test "work columns reorder, and the order survives a reload (ISC-362)" do
    post card_table_card_columns_path(@table), params: { card_column: { title: "Deuxième" } }
    work = @table.children.where(recordable_type: "CardColumn").active.select { |c| c.recordable.normal? }
                 .sort_by { |c| [ c.position, c.created_at ] }
    assert_equal 2, work.size

    patch reorder_card_table_card_columns_path(@table), params: {
      order: [ { id: work[1].id, position: 0 }, { id: work[0].id, position: 1 } ]
    }, as: :json
    assert_response :no_content

    # Relu depuis la base : les deux colonnes de travail ont permuté…
    kinds = @table.children.where(recordable_type: "CardColumn").active.includes(:recordable)
                  .sort_by { |c| [ c.position, c.created_at ] }
    assert_equal [ work[1].id, work[0].id ], kinds.select { |c| c.recordable.normal? }.map(&:id)
    # …et Triage reste ÉPINGLÉ en tête, Pas maintenant et Terminé en queue.
    assert_equal %w[triage normal normal not_now done], kinds.map { |c| c.recordable.kind }
  end

  test "reorder: the work columns it does not name keep their order, whatever the table's physical order" do
    %w[Deuxième Troisième].each { |t| post card_table_card_columns_path(@table), params: { card_column: { title: t } } }
    work = @table.children.where(recordable_type: "CardColumn").active.select { |c| c.recordable.normal? }
                 .sort_by { |c| [ c.position, c.created_at ] }
    assert_equal 3, work.size
    # Un UPDATE déplace une ligne dans le tas de PostgreSQL : sans ORDER BY, la
    # première colonne de travail se lirait alors après les autres.
    work.first(2).each { |c| c.update_column(:title, "#{c.title} ") }

    patch reorder_card_table_card_columns_path(@table), params: { order: [ { id: work[2].id, position: 0 } ] }, as: :json
    assert_response :no_content
    ordre = @table.children.where(recordable_type: "CardColumn").active.includes(:recordable)
                  .sort_by { |c| [ c.position, c.created_at ] }.select { |c| c.recordable.normal? }.map(&:id)
    assert_equal [ work[2].id, work[0].id, work[1].id ], ordre
  end

  test "reorder cannot move Triage, Not now or Done (ISC-362/121)" do
    triage = @columns.find { |c| c.recordable.triage? }
    done = @columns.find { |c| c.recordable.done? }
    not_now = @columns.find { |c| c.recordable.not_now? }

    # On poste l'ordre le plus hostile possible : Terminé d'abord, Triage en dernier.
    patch reorder_card_table_card_columns_path(@table), params: {
      order: [ { id: done.id, position: 0 }, { id: not_now.id, position: 1 }, { id: triage.id, position: 2 } ]
    }, as: :json
    assert_response :no_content

    kinds = @table.children.where(recordable_type: "CardColumn").active.includes(:recordable)
                  .sort_by { |c| [ c.position, c.created_at ] }.map { |c| c.recordable.kind }
    assert_equal %w[triage normal not_now done], kinds, "la séquence est reconstruite, pas obéie"
  end

  test "reorder ignores a column that belongs to another board (ISC-362)" do
    other_table = @project.install_tool!(kind: "card_table", name: "Autre", creator: @user).root_recording
    foreign = other_table.children.where(recordable_type: "CardColumn").find { |c| c.recordable.normal? }
    before = foreign.position

    patch reorder_card_table_card_columns_path(@table), params: { order: [ { id: foreign.id, position: 0 } ] }, as: :json
    assert_response :no_content
    assert_equal before, foreign.reload.position, "une colonne d'un autre tableau est ignorée"
  end

  test "the board exposes a drag handle on work columns only (ISC-362)" do
    get card_table_path(@table, ancienne: 1)
    assert_response :success
    work = @columns.find { |c| c.recordable.normal? }
    assert_select "[data-column-id=?] [data-testid=column-handle][draggable=true]", work.id.to_s
    # Ni Triage, ni Terminé : ils ne bougent pas.
    assert_select "[data-column-id=?] [data-testid=column-handle]", @columns.find { |c| c.recordable.triage? }.id.to_s, 0
    # La rangée porte l'URL de persistance de l'ordre.
    assert_select "[data-column-reorder-url-value=?]", reorder_card_table_card_columns_path(@table)
  end

  test "Not Now and Done render as rails linking to their own column page" do
    not_now = @columns.find { |c| c.recordable.not_now? }
    done = @columns.find { |c| c.recordable.done? }
    get card_table_path(@table, ancienne: 1)
    assert_select "a[href=?]", card_column_path(not_now)
    assert_select "a[href=?]", card_column_path(done)
  end

  test "column page lists its cards; Not Now offers Add-a-card, Done does not" do
    not_now = @columns.find { |c| c.recordable.not_now? }
    done = @columns.find { |c| c.recordable.done? }
    post card_column_cards_path(not_now), params: { card: { title: "Carte parquée" } }

    get card_column_path(not_now)
    assert_response :success
    assert_match "Carte parquée", response.body
    assert_select "a[href=?]", new_card_column_card_path(not_now)

    get card_column_path(done)
    assert_response :success
    assert_select "a[href=?]", new_card_column_card_path(done), count: 0
  end

  test "a card column carries the comment spine on its page" do
    triage = @columns.first
    assert_difference -> { Comment.count }, 1 do
      post card_column_comments_path(triage), params: { comment: { body: "Note de colonne" } }
    end
    get card_column_path(triage)
    assert_match "Note de colonne", response.body
  end

  test "moving a card into Done stamps completed_at; leaving Done clears it" do
    triage = @columns.first
    done = @columns.find { |c| c.recordable.done? }
    post card_column_cards_path(triage), params: { card: { title: "À terminer" } }
    card = Recording.where(recordable_type: "Card").order(:created_at).last
    assert_nil card.recordable.completed_at

    patch card_path(card), params: { card: { card_column_id: done.id } }
    assert_not_nil card.recordable.reload.completed_at

    patch card_path(card), params: { card: { card_column_id: triage.id } }
    assert_nil card.recordable.reload.completed_at
  end

  test "Done column page groups cards under a completion-date divider" do
    triage = @columns.first
    done = @columns.find { |c| c.recordable.done? }
    post card_column_cards_path(triage), params: { card: { title: "Récolté" } }
    card = Recording.where(recordable_type: "Card").order(:created_at).last
    patch card_path(card), params: { card: { card_column_id: done.id } }

    get card_column_path(done)
    assert_response :success
    assert_match "Récolté", response.body
    assert_select "[data-testid=date-divider]"
  end

  test "Not Now and Done rails are drag-drop targets" do
    not_now = @columns.find { |c| c.recordable.not_now? }
    done = @columns.find { |c| c.recordable.done? }
    get card_table_path(@table, ancienne: 1)
    assert_select "a[href=?][data-card-drag-target=column]", card_column_path(not_now)
    assert_select "a[href=?][data-card-drag-target=column]", card_column_path(done)
  end

  # #245 — board cards move by drag only: no permanent per-card column selector,
  # but the hidden fields the drag controller fills are still there.
  test "board cards carry no visible column selector, only the drag hidden fields (#245)" do
    triage = @columns.first
    post card_column_cards_path(triage), params: { card: { title: "Défricher" } }

    get card_table_path(@table, ancienne: 1)
    assert_response :success
    assert_select "select[name=?]", "card[card_column_id]", count: 0
    assert_select "form[data-move] input[type=hidden][name=?]", "card[card_column_id]"
    assert_select "form[data-move] input[type=hidden][name=?]", "card[position]"
  end

  # #245 — the "Déplacer vers…" selector stays on the card page as the drag fallback.
  test "card detail keeps the Move-along selector as fallback (#245)" do
    triage = @columns.first
    post card_column_cards_path(triage), params: { card: { title: "Fiche carte" } }
    card = Recording.where(recordable_type: "Card").order(:created_at).last

    get card_path(card)
    assert_response :success
    assert_select "select[name=?]", "card[card_column_id]"
  end

  # #245 — card titles are legible sans-serif, not the old serif italic register.
  # Le POIDS n'était pas l'objet de #245 : son grief était le serif italique.
  # Mesuré sur leur carte le 2026-08-03, le titre est en **14 px poids 400** ;
  # nous étions en semi-gras. Le test garde l'intention de #245 — sans-serif,
  # jamais serif ni italique — et cesse d'épingler un poids qu'il n'a jamais
  # voulu défendre.
  test "board card titles use sans-serif, never serif italic (#245)" do
    triage = @columns.first
    post card_column_cards_path(triage), params: { card: { title: "Titre lisible" } }

    get card_table_path(@table, ancienne: 1)
    assert_select "a", text: "Titre lisible" do |els|
      klass = els.first["class"].to_s
      assert_includes klass, "font-sans"
      assert_not_includes klass, "font-serif"
      assert_not_includes klass, "italic"
    end
  end

  # #245 — work columns are a horizontally scrolling no-wrap row, never a vertical stack.
  test "work columns render as a no-wrap horizontally scrolling row (#245)" do
    get card_table_path(@table, ancienne: 1)
    assert_response :success
    # The work-column container never wraps; it scrolls on overflow.
    assert_select "div.flex.flex-nowrap.overflow-x-auto"
    # Work columns keep an explicit width and never shrink (side-by-side).
    assert_select "[data-card-drag-target=column].shrink-0"
  end
end
