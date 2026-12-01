require "test_helper"

# #252 — adoption du système de formulaires DS (TnFormBuilder) sur les surfaces
# « raw » hors Academio/Planto (audit UI juillet 2026, PR #244). Épingle, surface
# par surface : plus de widget natif nu (file/datetime-local/select multiple sans
# label), labels .field-label au-dessus des champs, et les flux create/update
# inchangés — y compris le composant date+heure recombiné (combine_date_time!).
class FormsDs252Test < ActionDispatch::IntegrationTest
  setup do
    @user  = users(:one) # admin de Wallonie
    @other = users(:two)
    @hub   = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  # ── 1. Personnes et rôles ──────────────────────────────────────────────────

  test "personnes & rôles : avatar cliquable (input caché), actions destructives en menu, un seul primaire" do
    get hub_settings_people_path
    assert_response :success

    # L'input file existe (testid épinglé) mais n'est plus le widget natif visible.
    assert_select "input[type=file][data-testid=person-avatar-input].sr-only"
    assert_select "[data-testid=person-avatar-submit]", 0 # l'envoi part au choix du fichier

    # Les actions destructives / secondaires vivent dans le menu ··· par ligne.
    assert_select "[data-testid=overflow-trigger]"
    assert_select "[data-overflow-menu-target=panel] form[data-testid=remove-person]"
    assert_select "[data-overflow-menu-target=panel] form[data-testid=send-login-link]"

    # L'ajout de membre a des labels au-dessus des champs (plus de placeholders-labels).
    # #812 — les champs se nomment `invitees[][…]` depuis que le formulaire
    # accepte PLUSIEURS invités d'un coup. La règle DS épinglée ici est
    # inchangée — label au-dessus, aucun placeholder-label — seuls les noms de
    # champs ont bougé, et les assertions les suivent plutôt que de disparaître.
    # #1063 — le champ unique est devenu Prénom + Nom ; la règle DS ne bouge pas.
    assert_select "label.field-label[for=invitees_0_first_name]"
    assert_select "label.field-label[for=invitees_0_last_name]"
    assert_select "label.field-label[for=invitees_0_email]"
    assert_select "input[name='invitees[][first_name]']:not([placeholder])"
    assert_select "input[name='invitees[][last_name]']:not([placeholder])"

    # Un seul bouton primaire sur l'écran : « Ajouter au hub ».
    assert_select "main .btn-primary", 1
  end

  test "personnes & rôles : l'upload d'avatar via le formulaire cliquable fonctionne toujours" do
    membership = @hub.memberships.find_by!(user: @other)
    patch avatar_hub_settings_person_path(membership),
          params: { user: { avatar: fixture_file_upload("avatar.png", "image/png") } }
    assert_redirected_to hub_settings_people_path
    assert @other.reload.avatar.attached?
  end

  # ── 2. Fiche carte ────────────────────────────────────────────────────────

  def build_card_world
    project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    project.project_memberships.create!(user: @user)
    table = project.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording
    column = table.children.where(recordable_type: "CardColumn").order(:position).first
    post card_column_cards_path(column), params: { card: {
      title: "Carte test", due_on: "2026-07-01", content: "<div>notes importantes</div>"
    } }
    Recording.where(recordable_type: "Card").order(:created_at).last
  end

  test "fiche carte : assignés et échéance éditables, rangée sous-tâche labellisée" do
    card = build_card_world
    get card_path(card)
    assert_response :success

    # Édition inline derrière divulgation <details> (DS § Formulaires, règle 5).
    assert_select "details[data-testid=card-assignees-edit] select[name='card[assignee_ids][]']"
    assert_select "details[data-testid=card-due-edit] input[type=date][name='card[due_on]']"

    # La rangée d'ajout de sous-tâche est labellisée — plus de select multiple nu.
    # 2026-08-28 : le TITRE est passé en composeur d'une ligne (un champ, Entrée,
    # la ligne suivante) — son libellé est porté par `aria-label` + placeholder,
    # le registre des composeurs de l'app (« Une tâche à ne pas oublier… »). Les
    # champs de détail, eux, gardent leur `field-label` : c'est là que la règle
    # mordait, un `select multiple` nu ne se devine pas.
    assert_select "input[name='todo[title]'][aria-label=?]", I18n.t("ui.ajouter_sous_tache")
    assert_select "label.field-label[for=todo_due_on]"
    # 2026-08-29 — les assignés passent par LE sélecteur multi-membres (jetons +
    # filtre) : le libellé est un span.field-label au-dessus du composant, et le
    # <select multiple> de secours (sans JS) reste soumis sous le même nom.
    assert_select "[data-testid=subtask-add-assignees-field]"
    assert_select "select[name='todo[assignee_ids][]'].select-sm"
  end

  test "fiche carte : un patch échéance seule ne détruit ni notes ni assignés" do
    card = build_card_world
    card.recordable.assignee_ids = [ @other.id ]

    patch card_path(card), params: { card: { due_on: "2026-08-15" } }
    assert_redirected_to card_path(card)

    rec = card.recordable.reload
    assert_equal Date.new(2026, 8, 15), rec.due_on
    assert_includes rec.content.to_plain_text, "notes importantes", "un patch partiel ne doit pas écraser les notes"
    assert_equal [ @other.id ], rec.assignee_ids, "un patch partiel ne doit pas toucher les assignés"
  end

  test "fiche carte : un patch assignés seuls fonctionne et préserve le reste" do
    card = build_card_world

    patch card_path(card), params: { card: { assignee_ids: [ "", @other.id.to_s ] } }
    assert_redirected_to card_path(card)

    rec = card.recordable.reload
    assert_equal [ @other.id ], rec.assignee_ids
    assert_equal Date.new(2026, 7, 1), rec.due_on
    assert_includes rec.content.to_plain_text, "notes importantes"
  end

  # ── 3. Nouvel événement (hub + composer projet) ───────────────────────────

  test "nouvel événement hub : composant date+heure du DS, plus de datetime-local" do
    # new_event exige au moins un projet AU CALENDRIER ALLUMÉ (sinon redirection
    # calendrier) — le calendrier global ne parle qu'à ces projets-là.
    project = Project.create!(hub: @hub, name: "Cercle Agenda", kind: "circle", creator: @user)
    project.project_memberships.create!(user: @user)
    project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user)

    get new_calendar_event_path
    assert_response :success

    # G1 — le calendrier général monte désormais le composer RICHE partagé
    # (scope `schedule_entry`), toujours via le composant date+heure du DS (#252) :
    # jamais de datetime-local natif.
    assert_select "input[type=datetime-local]", 0
    assert_select "input[type=date][name='schedule_entry[starts_at_date]']"
    assert_select "input[type=time][name='schedule_entry[starts_at_time]']"
    assert_select "input[type=date][name='schedule_entry[ends_at_date]']"
  end

  test "nouvel événement hub : la création recombine date + heure" do
    assert_difference -> { ScheduleEntry.count }, 1 do
      post calendar_events_path, params: {
        project_id: "hub",
        event: { title: "Réunion 252", starts_at_date: "2026-07-10", starts_at_time: "09:30",
                 ends_at_date: "2026-07-10", ends_at_time: "11:00" }
      }
    end
    entry = ScheduleEntry.order(:created_at).last
    assert_equal Time.zone.parse("2026-07-10 09:30"), entry.starts_at
    assert_equal Time.zone.parse("2026-07-10 11:00"), entry.ends_at
  end

  def build_schedule_world
    project = Project.create!(hub: @hub, name: "Cercle Jardin", kind: "circle", creator: @user)
    project.project_memberships.create!(user: @user)
    project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
  end

  test "composer projet : composant date+heure du DS, heure vide = 00:00" do
    schedule = build_schedule_world
    get new_schedule_schedule_entry_path(schedule)
    assert_response :success
    assert_select "input[type=datetime-local]", 0
    assert_select "input[type=date][name='schedule_entry[starts_at_date]']"
    assert_select "input[type=time][name='schedule_entry[starts_at_time]']"
    # G4 — participants en chips typeahead (ex-select), testids épinglés.
    assert_select "[data-testid=participants-field]"

    assert_difference -> { ScheduleEntry.count }, 1 do
      post schedule_schedule_entries_path(schedule),
           params: { schedule_entry: { title: "Sortie 252", starts_at_date: "2026-07-12", all_day: "1" } }
    end
    assert_equal Time.zone.parse("2026-07-12 00:00"), ScheduleEntry.order(:created_at).last.starts_at
  end

  test "composer projet : poster starts_at directement reste supporté (rétro-compat)" do
    schedule = build_schedule_world
    assert_difference -> { ScheduleEntry.count }, 1 do
      post schedule_schedule_entries_path(schedule),
           params: { schedule_entry: { title: "Atelier legacy", starts_at: "2026-07-01T10:00" } }
    end
    assert_equal Time.zone.parse("2026-07-01 10:00"), ScheduleEntry.order(:created_at).last.starts_at
  end

  # ── 4. Nouveau contact ────────────────────────────────────────────────────

  test "nouveau contact : labels au-dessus de chaque champ, placeholders réservés aux exemples" do
    InterfaceGrant.create!(user: @user, interface: "contacto", hub: @hub)
    get new_contacto_contact_path
    assert_response :success

    %w[contact_kind contact_first_name contact_last_name contact_email contact_phone].each do |id|
      assert_select "label.field-label[for=#{id}]", 1
    end
    # Plus de placeholder-comme-label sur les champs identité.
    assert_select "input[name='contact[first_name]']:not([placeholder])"
    assert_select "input[name='contact[last_name]']:not([placeholder])"
    assert_select "input[type=tel][name='contact[phone]']"
  end

  # ── 5 & 6. Transactions : saisie rapide + page « Formulaire complet » liée ─

  test "grand livre : montant vide (placeholder 0,00), labels DS, formulaire complet lié" do
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    get administratio_transactions_path
    assert_response :success

    assert_select "[data-testid=transaction-form]" do
      assert_select "input[data-testid=tx-amount][placeholder='0,00']:not([value])"
      assert_select "input[type=date][data-testid=tx-date]"
      assert_select "label.field-label", minimum: 4
    end
    # #252 — la page complète n'est plus orpheline : liée depuis la saisie rapide.
    assert_select "a[data-testid=tx-full-form-link][href=?]", new_administratio_transaction_path

    get new_administratio_transaction_path
    assert_response :success
    assert_select "[data-testid=transaction-form]"
  end
end
