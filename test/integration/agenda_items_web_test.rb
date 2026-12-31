require "test_helper"

# ISC-811 (T2 Réunions) — l'ordre du jour par l'ÉCRAN : l'organisateur ajoute,
# corrige, supprime, réordonne ; le lecteur voit tout mais ne touche à rien —
# et chaque mutation DIFFUSE la section chez tous les abonnés de la page (D6,
# record-level). La preuve du live est ici : un abonnement Turbo vaut pour le
# document entier, `assert_broadcasts` compte ce que les autres reçoivent.
class AgendaItemsWebTest < ActionDispatch::IntegrationTest
  include ActionCable::TestHelper

  setup do
    @organizer = users(:one)
    @lecteur = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @organizer)
    [ @organizer, @lecteur ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @organizer).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 7.days.from_now.change(hour: 9, min: 30),
                                    ends_at: 7.days.from_now.change(hour: 16, min: 30)),
      title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @organizer.id ])
  end

  def flux = Turbo::StreamsChannel.send(:stream_name_from, [ @entry, :agenda ])

  # ── L'organisateur ──────────────────────────────────────────────────────────

  test "l'organisateur ajoute un point et une pause — chaque ajout diffuse la section" do
    sign_in_as @organizer
    post switch_hub_path(@hub)

    assert_difference -> { @entry.agenda_items.count }, 1 do
      assert_broadcasts flux, 1 do
        post schedule_entry_agenda_items_path(@recording),
             params: { agenda_item: { kind: "point", title: "Météo et tour d'ouverture", owner_id: @organizer.id, duration_minutes: 15 } }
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
    sign_in_as @organizer
    post switch_hub_path(@hub)

    assert_no_difference -> { @entry.agenda_items.count } do
      post schedule_entry_agenda_items_path(@recording), params: { agenda_item: { kind: "point", title: "" } }
    end
    assert_response :unprocessable_content
  end

  test "corriger, supprimer, réordonner diffusent aussi — et le reorder UNE seule fois" do
    Current.user = @organizer
    a = @entry.agenda_items.create!(kind: "point", title: "A", duration_minutes: 15, position: 0)
    b = @entry.agenda_items.create!(kind: "point", title: "B", duration_minutes: 30, position: 1)
    pause = @entry.agenda_items.create!(kind: "pause", duration_minutes: 45, position: 2)
    Current.user = nil

    sign_in_as @organizer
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

  test "le lecteur qui force les routes est refusé en 403 — et rien ne change" do
    Current.user = @organizer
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

  # ── L'AJOUT EN HAUT ET LA SOMME DES DURÉES (Michael, 2026-11-10) ───────────

  test "après l'ajout, le formulaire dit où le point est allé" do
    sign_in_as @organizer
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
    Current.user = @organizer
    a = @entry.agenda_items.create!(kind: "point", title: "Météo", duration_minutes: 15, position: 0)
    b = @entry.agenda_items.create!(kind: "pause", duration_minutes: 10, position: 1)
    c = @entry.agenda_items.create!(kind: "point", title: "Budget", position: 2)
    d = @entry.agenda_items.create!(kind: "point", title: "Divers", duration_minutes: 5, position: 3)
    Current.user = nil

    starts = @entry.agenda_start_times
    assert_equal [ a.id, b.id, c.id ], starts.keys, "après un point sans durée, plus d'heure inventée"
    assert_equal %w[09:30 09:45 09:55], starts.values.map { |t| t.strftime("%H:%M") }

    sign_in_as @lecteur
    post switch_hub_path(@hub)

    @entry.update!(all_day: true)
    assert_equal({}, @entry.agenda_start_times, "une journée entière n'a pas d'heure de départ")
  end

  # ── LE DESCRIPTIF (#1254) ───────────────────────────────────────────────────

  test "l'organisateur ajoute un point AVEC descriptif — une seule diffusion, et il se lit sous le titre" do
    sign_in_as @organizer
    post switch_hub_path(@hub)

    assert_broadcasts flux, 1 do
      post schedule_entry_agenda_items_path(@recording),
           params: { agenda_item: { kind: "point", title: "Budget 2026",
                                    description: "<p>On arbitre la pépinière avant l'hiver.</p>" } }
    end
    assert_response :success
    item = @entry.agenda_items.reload.last
    assert item.description?
  end

  test "un point ajouté SANS rien écrire ne porte aucun descriptif — ni en base, ni à l'écran" do
    sign_in_as @organizer
    post switch_hub_path(@hub)

    # Ce que l'éditeur envoie quand il est resté replié : du vide habillé.
    post schedule_entry_agenda_items_path(@recording),
         params: { agenda_item: { kind: "point", title: "Divers", description: "<div><br></div>" } }
    assert_response :success
    item = @entry.agenda_items.reload.last
    assert_not item.description?
    assert_equal 0, ActionText::RichText.where(record_type: "AgendaItem", record_id: item.id).count
  end

  test "corriger puis VIDER le descriptif : l'écriture diffuse, l'effacement le retire" do
    Current.user = @organizer
    item = @entry.agenda_items.create!(kind: "point", title: "Budget 2026", description: "<p>Premier jet.</p>")
    Current.user = nil

    sign_in_as @organizer
    post switch_hub_path(@hub)

    assert_broadcasts flux, 1 do
      patch schedule_entry_agenda_item_path(@recording, item),
            params: { agenda_item: { description: "<p>Second jet, plus clair.</p>" } }
    end
    assert_equal "Second jet, plus clair.", item.reload.description_text

    patch schedule_entry_agenda_item_path(@recording, item),
          params: { agenda_item: { description: "<div><br></div>" } }
    assert_not item.reload.description?
  end

  test "le formulaire d'édition porte le descriptif — déplié s'il existe, jamais sur une pause" do
    Current.user = @organizer
    described = @entry.agenda_items.create!(kind: "point", title: "Budget 2026", description: "<p>Contexte.</p>")
    bare = @entry.agenda_items.create!(kind: "point", title: "Divers")
    pause = @entry.agenda_items.create!(kind: "pause", duration_minutes: 45)
    Current.user = nil

    sign_in_as @organizer
    post switch_hub_path(@hub)

    get edit_schedule_entry_agenda_item_path(@recording, described)
    assert_select "[data-testid=agenda-description-toggle]", text: /Descriptif/
    assert_match 'data-disclosure-open-value="true"', response.body

    get edit_schedule_entry_agenda_item_path(@recording, bare)
    assert_select "[data-testid=agenda-description-toggle]", text: /Ajouter un descriptif/
    assert_no_match(/data-disclosure-open-value="true"/, response.body)

    get edit_schedule_entry_agenda_item_path(@recording, pause)
    assert_select "[data-testid=agenda-description-toggle]", count: 0
  end

  test "une pause refuse un descriptif, même par un POST forgé — 422 et rien créé" do
    sign_in_as @organizer
    post switch_hub_path(@hub)

    assert_no_difference -> { @entry.agenda_items.count } do
      post schedule_entry_agenda_items_path(@recording),
           params: { agenda_item: { kind: "pause", duration_minutes: 45, description: "<p>Tartes.</p>" } }
    end
    assert_response :unprocessable_content
    assert_select "[data-testid=agenda-form-errors]", text: /doit être vide/
  end

  test "un lecteur qui forge l'écriture du descriptif est refusé en 403 — et rien ne change" do
    Current.user = @organizer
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
