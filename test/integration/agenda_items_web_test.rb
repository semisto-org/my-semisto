require "test_helper"

# ISC-811 (T2 Réunions) — l'ordre du jour par l'ÉCRAN : l'organisateur ajoute,
# corrige, supprime, réordonne ; le lecteur voit tout mais ne touche à rien —
# et chaque mutation DIFFUSE la section chez tous les abonnés de la page (D6,
# record-level). La preuve du live est ici : un abonnement Turbo vaut pour le
# document entier, `assert_broadcasts` compte ce que les autres reçoivent.
class AgendaItemsWebTest < ActionDispatch::IntegrationTest
  include ActionCable::TestHelper

  setup do
    @orga = users(:one)
    @lecteur = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @orga)
    [ @orga, @lecteur ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @orga).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 7.days.from_now.change(hour: 9, min: 30),
                                    ends_at: 7.days.from_now.change(hour: 16, min: 30)),
      title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @orga.id ])
  end

  def flux = Turbo::StreamsChannel.send(:stream_name_from, [ @entry, :agenda ])

  # ── L'organisateur ──────────────────────────────────────────────────────────

  test "l'organisateur ajoute un point et une pause — chaque ajout diffuse la section" do
    sign_in_as @orga
    post switch_hub_path(@hub)

    assert_difference -> { @entry.agenda_items.count }, 1 do
      assert_broadcasts flux, 1 do
        post schedule_entry_agenda_items_path(@recording),
             params: { agenda_item: { kind: "point", title: "Météo et tour d'ouverture", owner_id: @orga.id, duration_minutes: 15 } }
      end
    end
    assert_response :success

    assert_broadcasts flux, 1 do
      post schedule_entry_agenda_items_path(@recording),
           params: { agenda_item: { kind: "pause", duration_minutes: 45 } }
    end
    assert_equal %w[point pause], @entry.agenda_items.reload.map(&:kind)
    # La réponse de l'acteur rejoue la section : le total y est déjà recalculé.
    assert_match "1 h", response.body
  end

  test "un point sans titre rejoue le formulaire en 422, la liste ne bouge pas" do
    sign_in_as @orga
    post switch_hub_path(@hub)

    assert_no_difference -> { @entry.agenda_items.count } do
      post schedule_entry_agenda_items_path(@recording), params: { agenda_item: { kind: "point", title: "" } }
    end
    assert_response :unprocessable_content
  end

  test "corriger, supprimer, réordonner diffusent aussi — et le reorder UNE seule fois" do
    Current.user = @orga
    a = @entry.agenda_items.create!(kind: "point", title: "A", duration_minutes: 15, position: 0)
    b = @entry.agenda_items.create!(kind: "point", title: "B", duration_minutes: 30, position: 1)
    pause = @entry.agenda_items.create!(kind: "pause", duration_minutes: 45, position: 2)
    Current.user = nil

    sign_in_as @orga
    post switch_hub_path(@hub)

    assert_broadcasts flux, 1 do
      patch schedule_entry_agenda_item_path(@recording, a), params: { agenda_item: { title: "A bis", duration_minutes: 20 } }
    end
    assert_equal "A bis", a.reload.title

    # Trois lignes bougent, UNE diffusion : la section se rejoue entière.
    assert_broadcasts flux, 1 do
      patch reorder_schedule_entry_agenda_items_path(@recording),
            params: { order: [ { id: pause.id, position: 0 }, { id: b.id, position: 1 }, { id: a.id, position: 2 } ] },
            as: :json
    end
    assert_response :no_content
    assert_equal [ pause.id, b.id, a.id ], @entry.agenda_items.reload.map(&:id)

    assert_broadcasts flux, 1 do
      delete schedule_entry_agenda_item_path(@recording, b)
    end
    assert_not AgendaItem.exists?(b.id)
  end

  # ── Le lecteur (non-organisateur) ───────────────────────────────────────────

  test "le lecteur voit l'ODJ en lecture seule : pas d'affordances, et la page le dit" do
    Current.user = @orga
    @entry.agenda_items.create!(kind: "point", title: "Météo et tour d'ouverture", duration_minutes: 15)
    Current.user = nil

    sign_in_as @lecteur
    post switch_hub_path(@hub)
    get schedule_entry_path(@recording)
    assert_response :success
    assert_match "Météo et tour d&#39;ouverture", response.body
    assert_match 'data-agenda-editable="false"', response.body
    assert_no_match "agenda-add-toggle", response.body # pas de formulaire d'ajout
    assert_match "aux mains des organisateurs", response.body # le hint explique
  end

  test "le lecteur qui force les routes est refusé en 403 — et rien ne change" do
    Current.user = @orga
    item = @entry.agenda_items.create!(kind: "point", title: "Météo", duration_minutes: 15)
    Current.user = nil

    sign_in_as @lecteur
    post switch_hub_path(@hub)

    assert_no_difference -> { @entry.agenda_items.count } do
      post schedule_entry_agenda_items_path(@recording), params: { agenda_item: { kind: "point", title: "Intrusion" } }
    end
    assert_response :forbidden

    get edit_schedule_entry_agenda_item_path(@recording, item)
    assert_response :forbidden

    patch schedule_entry_agenda_item_path(@recording, item), params: { agenda_item: { title: "Réécrit" } }
    assert_response :forbidden
    assert_equal "Météo", item.reload.title

    delete schedule_entry_agenda_item_path(@recording, item)
    assert_response :forbidden
    assert AgendaItem.exists?(item.id)

    patch reorder_schedule_entry_agenda_items_path(@recording),
          params: { order: [ { id: item.id, position: 5 } ] }, as: :json
    assert_response :forbidden
    assert_equal 0, item.reload.position
  end

  test "l'organisateur voit ses affordances : ajout, wrapper éditable, abonnement Turbo" do
    sign_in_as @orga
    post switch_hub_path(@hub)
    get schedule_entry_path(@recording)
    assert_response :success
    assert_match 'data-agenda-editable="true"', response.body
    assert_match "agenda-add-toggle", response.body
    assert_match "turbo-cable-stream-source", response.body
  end

  # ── L'AJOUT EN HAUT ET LA SOMME DES DURÉES (Michael, 2026-11-10) ───────────

  test "le formulaire d'ajout précède la liste dans la page, et la liste est rangée APRÈS lui" do
    Current.user = @orga
    @entry.agenda_items.create!(kind: "point", title: "Budget", duration_minutes: 30, position: 0)
    @entry.agenda_items.create!(kind: "pause", duration_minutes: 15, position: 1)
    Current.user = nil

    sign_in_as @orga
    post switch_hub_path(@hub)
    get schedule_entry_path(@recording)
    assert_response :success

    # L'ordre VISUEL est porté par `order-*` (la cible diffusée est `contents`) :
    # en-tête 1, ajout 2, liste 3, aide 4.
    assert_select "[data-testid=agenda-layout].flex.flex-col"
    assert_select "##{ActionView::RecordIdentifier.dom_id(@entry, :agenda_stream)}.contents"
    assert_select "[data-testid=agenda-add].order-2 [data-testid=agenda-add-toggle]"
    assert_select "ol[data-testid=agenda-items].order-3"
    assert_select "[data-testid=agenda-hint].order-4"

    # La somme des durées, d'office : 30 + 15.
    assert_select "[data-testid=agenda-total][data-minutes='45']", text: /45 min prévues/
  end

  test "après l'ajout, le formulaire dit où le point est allé" do
    sign_in_as @orga
    post switch_hub_path(@hub)
    post schedule_entry_agenda_items_path(@recording),
         params: { agenda_item: { kind: "point", title: "Tour de table", duration_minutes: 10 } },
         as: :turbo_stream
    assert_response :success
    assert_match "« Tour de table » ajouté en fin d&#39;ordre du jour.", response.body
    assert_match 'data-minutes="10"', response.body
  end

  # ── L'HEURE DE CHAQUE POINT ET LES FLÈCHES (Michael, 2026-11-10) ───────────

  test "chaque point affiche son heure prévue : début de réunion + durées cumulées, et rien après un point sans durée" do
    Current.user = @orga
    a = @entry.agenda_items.create!(kind: "point", title: "Météo", duration_minutes: 15, position: 0)
    b = @entry.agenda_items.create!(kind: "pause", duration_minutes: 10, position: 1)
    c = @entry.agenda_items.create!(kind: "point", title: "Budget", position: 2)
    d = @entry.agenda_items.create!(kind: "point", title: "Divers", duration_minutes: 5, position: 3)
    Current.user = nil

    debuts = @entry.agenda_start_times
    assert_equal [ a.id, b.id, c.id ], debuts.keys, "après un point sans durée, plus d'heure inventée"
    assert_equal %w[09:30 09:45 09:55], debuts.values.map { |t| t.strftime("%H:%M") }

    sign_in_as @lecteur
    post switch_hub_path(@hub)
    get schedule_entry_path(@recording)
    assert_select "#row_agenda_item_#{a.id} [data-testid=agenda-item-start]", text: "09:30"
    assert_select "#row_agenda_item_#{b.id} [data-testid=agenda-item-start]", text: "09:45"
    assert_select "#row_agenda_item_#{c.id} [data-testid=agenda-item-start]", text: "09:55"
    assert_select "#row_agenda_item_#{d.id} [data-testid=agenda-item-start]", count: 0

    @entry.update!(all_day: true)
    assert_equal({}, @entry.agenda_start_times, "une journée entière n'a pas d'heure de départ")
  end

  test "les flèches monter / descendre sont sur chaque ligne, avec un libellé nommé" do
    Current.user = @orga
    @entry.agenda_items.create!(kind: "point", title: "Météo", duration_minutes: 15, position: 0)
    @entry.agenda_items.create!(kind: "point", title: "Budget", duration_minutes: 30, position: 1)
    Current.user = nil

    sign_in_as @orga
    post switch_hub_path(@hub)
    get schedule_entry_path(@recording)
    assert_select "[data-testid=agenda-item-up][data-action='agenda-reorder#moveUp'][aria-label=?]", "Monter « Budget »"
    assert_select "[data-testid=agenda-item-down][data-action='agenda-reorder#moveDown'][aria-label=?]", "Descendre « Météo »"
    assert_select "[data-testid=agenda-item-move].agenda-outil", count: 2
  end

  # ── LE DESCRIPTIF (#1254) ───────────────────────────────────────────────────

  test "l'organisateur ajoute un point AVEC descriptif — une seule diffusion, et il se lit sous le titre" do
    sign_in_as @orga
    post switch_hub_path(@hub)

    assert_broadcasts flux, 1 do
      post schedule_entry_agenda_items_path(@recording),
           params: { agenda_item: { kind: "point", title: "Budget 2026",
                                    description: "<p>On arbitre la pépinière avant l'hiver.</p>" } }
    end
    assert_response :success
    item = @entry.agenda_items.reload.last
    assert item.description?

    get schedule_entry_path(@recording)
    assert_select "[data-testid=agenda-item-description]", text: /pépinière/
  end

  test "un point ajouté SANS rien écrire ne porte aucun descriptif — ni en base, ni à l'écran" do
    sign_in_as @orga
    post switch_hub_path(@hub)

    # Ce que l'éditeur envoie quand il est resté replié : du vide habillé.
    post schedule_entry_agenda_items_path(@recording),
         params: { agenda_item: { kind: "point", title: "Divers", description: "<div><br></div>" } }
    assert_response :success
    item = @entry.agenda_items.reload.last
    assert_not item.description?
    assert_equal 0, ActionText::RichText.where(record_type: "AgendaItem", record_id: item.id).count

    get schedule_entry_path(@recording)
    assert_select "[data-testid=agenda-item-description]", count: 0
  end

  test "corriger puis VIDER le descriptif : l'écriture diffuse, l'effacement le retire" do
    Current.user = @orga
    item = @entry.agenda_items.create!(kind: "point", title: "Budget 2026", description: "<p>Premier jet.</p>")
    Current.user = nil

    sign_in_as @orga
    post switch_hub_path(@hub)

    assert_broadcasts flux, 1 do
      patch schedule_entry_agenda_item_path(@recording, item),
            params: { agenda_item: { description: "<p>Second jet, plus clair.</p>" } }
    end
    assert_equal "Second jet, plus clair.", item.reload.description_text

    patch schedule_entry_agenda_item_path(@recording, item),
          params: { agenda_item: { description: "<div><br></div>" } }
    assert_not item.reload.description?

    get schedule_entry_path(@recording)
    assert_select "[data-testid=agenda-item-description]", count: 0
  end

  test "le formulaire d'édition porte le descriptif — déplié s'il existe, jamais sur une pause" do
    Current.user = @orga
    decrit = @entry.agenda_items.create!(kind: "point", title: "Budget 2026", description: "<p>Contexte.</p>")
    nu = @entry.agenda_items.create!(kind: "point", title: "Divers")
    pause = @entry.agenda_items.create!(kind: "pause", duration_minutes: 45)
    Current.user = nil

    sign_in_as @orga
    post switch_hub_path(@hub)

    get edit_schedule_entry_agenda_item_path(@recording, decrit)
    assert_select "[data-testid=agenda-description-toggle]", text: /Descriptif/
    assert_match 'data-disclosure-open-value="true"', response.body

    get edit_schedule_entry_agenda_item_path(@recording, nu)
    assert_select "[data-testid=agenda-description-toggle]", text: /Ajouter un descriptif/
    assert_no_match(/data-disclosure-open-value="true"/, response.body)

    get edit_schedule_entry_agenda_item_path(@recording, pause)
    assert_select "[data-testid=agenda-description-toggle]", count: 0
  end

  test "une pause refuse un descriptif, même par un POST forgé — 422 et rien créé" do
    sign_in_as @orga
    post switch_hub_path(@hub)

    assert_no_difference -> { @entry.agenda_items.count } do
      post schedule_entry_agenda_items_path(@recording),
           params: { agenda_item: { kind: "pause", duration_minutes: 45, description: "<p>Tartes.</p>" } }
    end
    assert_response :unprocessable_content
    assert_select "[data-testid=agenda-form-errors]", text: /doit être vide/
  end

  test "le descriptif se lit par un NON-organisateur — c'est du contenu, pas une affordance" do
    Current.user = @orga
    @entry.agenda_items.create!(kind: "point", title: "Budget 2026",
                                description: "<p>On arbitre la pépinière avant l'hiver.</p>")
    Current.user = nil

    sign_in_as @lecteur
    post switch_hub_path(@hub)
    get schedule_entry_path(@recording)

    assert_response :success
    assert_select "[data-testid=agenda-item-description]", text: /pépinière/ do |bloc|
      assert_not_includes bloc.first["class"].to_s, "agenda-outil",
                          "le descriptif est du contenu : il ne se cache pas derrière la garde d'affordance"
    end
    # …et il ne gagne aucun geste au passage : la ligne reste en lecture seule.
    assert_select "[data-testid=agenda-description-toggle]", count: 0
  end

  test "un lecteur qui forge l'écriture du descriptif est refusé en 403 — et rien ne change" do
    Current.user = @orga
    item = @entry.agenda_items.create!(kind: "point", title: "Budget 2026")
    Current.user = nil

    sign_in_as @lecteur
    post switch_hub_path(@hub)

    patch schedule_entry_agenda_item_path(@recording, item),
          params: { agenda_item: { description: "<p>Intrusion.</p>" } }

    assert_response :forbidden
    assert_not item.reload.description?
  end
end
