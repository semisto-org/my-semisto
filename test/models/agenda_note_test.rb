require "test_helper"

# ISC-1064 (#1169) — LA NOTE PARTAGÉE D'UN POINT D'ORDRE DU JOUR, au modèle.
#
# Ce banc tient trois choses, et la troisième est la plus importante : c'est un
# incident vécu, pas une précaution théorique.
#   1. le contrat de la note — une par point, née à la première écriture, jamais
#      sur une pause, emportée avec son point ;
#   2. l'ouverture — quiconque écrit, il n'y a NI garde organisateur NI garde
#      auteur : c'est la note de la réunion, pas celle de quelqu'un ;
#   3. **une sauvegarde de fond ne vide jamais rien** (ISA, 2026-09-09).
class AgendaNoteTest < ActiveSupport::TestCase
  setup do
    @organizer = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @organizer)
    [ @organizer, @other_one ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @organizer).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 2.hours.ago, ends_at: 2.hours.from_now),
      title: "Point Academy")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @organizer.id ])

    Current.user = @organizer
    @point = @entry.agenda_items.create!(kind: "point", title: "Budget pépinière", position: 0)
    @pause = @entry.agenda_items.create!(kind: "pause", position: 1, duration_minutes: 20)
    Current.user = nil
  end

  teardown { Current.user = nil }

  # ── Le contrat ──────────────────────────────────────────────────────────────

  test "la note naît à la PREMIÈRE écriture, et il n'y en a jamais deux" do
    assert_nil @point.reload.note

    first = AgendaNote.write!(agenda_item: @point, user: @organizer, html: "<div>Le devis est arrivé</div>")
    assert first.persisted?
    assert_equal @organizer, first.last_author
    assert_equal "Le devis est arrivé", first.plain_text

    second = AgendaNote.write!(agenda_item: @point, user: @other_one, html: "<div>Le devis est arrivé. Signé.</div>")
    assert_equal first.id, second.id, "une seconde écriture doit RÉÉCRIRE la note, pas en créer une deuxième"
    assert_equal 1, AgendaNote.where(agenda_item_id: @point.id).count
    assert_equal @other_one, second.reload.last_author, "la dernière plume est celle qui vient d'écrire"
  end

  test "l'unicité est posée par la BASE, pas par une promesse" do
    AgendaNote.write!(agenda_item: @point, user: @organizer, html: "<div>un</div>")
    duplicate = AgendaNote.new(agenda_item: @point)
    assert_not duplicate.valid?
    assert_raises(ActiveRecord::RecordNotUnique) do
      duplicate.save!(validate: false)
    end
  end

  test "une PAUSE n'a pas de note — on ne documente pas un café" do
    assert_raises(AgendaNote::PauseHasNoNote) do
      AgendaNote.write!(agenda_item: @pause, user: @organizer, html: "<div>café</div>")
    end
    assert_nil @pause.reload.note

    # Et la porte de la console est tenue par la même règle.
    assert_not AgendaNote.new(agenda_item: @pause).valid?
  end

  test "supprimer le point emporte sa note" do
    AgendaNote.write!(agenda_item: @point, user: @organizer, html: "<div>quelque chose</div>")
    Current.user = @organizer
    assert_difference -> { AgendaNote.count }, -1 do
      @point.destroy!
    end
  end

  test "content? — un rich text « vide » n'est pas nil" do
    note = AgendaNote.write!(agenda_item: @point, user: @organizer, html: "<div></div>")
    assert note.persisted?
    assert_not note.content?, "ouvrir l'éditeur sans rien écrire ne documente pas un point"
    assert_not @point.reload.note?
    assert_nil @point.note_excerpt

    note = AgendaNote.write!(agenda_item: @point, user: @organizer, html: "<div>Trois cents plants commandés</div>")
    assert note.content?
    assert @point.reload.note?
    assert_equal "Trois cents plants commandés", @point.note_excerpt
  end

  test "l'extrait est coupé, et c'est du texte brut — jamais du HTML" do
    AgendaNote.write!(agenda_item: @point, user: @organizer,
                      html: "<div><strong>Décision</strong> : #{'très long ' * 40}fin</div>")
    excerpt = @point.reload.note_excerpt
    assert_equal AgendaNote::EXCERPT_LENGTH, excerpt.length
    assert_not_includes excerpt, "<"
    assert excerpt.start_with?("Décision : très long")
  end

  test "AUCUNE garde de rôle : un participant qui n'organise pas écrit la note" do
    # `AgendaItem` refuserait cette écriture à `@autre` (garde organisateurs) ;
    # la note, elle, est celle de la RÉUNION.
    Current.user = @other_one
    note = AgendaNote.write!(agenda_item: @point, user: @other_one, html: "<div>vu en séance</div>")
    assert note.persisted?
    assert_equal @other_one, note.last_author
  end

  # ── LA RÈGLE DE L'ISA, 2026-09-09 ───────────────────────────────────────────
  #
  # « Une sauvegarde de fond ne vide jamais rien. » Michael a perdu des notes
  # écrites avant une réunion parce que le `#flush` posté par `disconnect()` —
  # que Turbo déclenche AUSSI sur le clone de cache, où `lexxy-editor` n'est pas
  # hydraté et rend une `value` vide — a écrasé la note. Le contrôleur Stimulus
  # refuse d'envoyer (autosave_guard.js) ; ceci est la SECONDE ligne, au modèle,
  # parce qu'une garde de contrôleur se contourne par la porte d'à côté.

  test "UNE SAUVEGARDE DE FOND NE VIDE JAMAIS UNE NOTE QUI DIT QUELQUE CHOSE" do
    AgendaNote.write!(agenda_item: @point, user: @organizer, html: "<div>Trois cents plants commandés</div>")

    surviving = AgendaNote.write!(agenda_item: @point, user: @other_one, html: "", background: true)

    assert_equal "Trois cents plants commandés", surviving.plain_text
    assert_equal "Trois cents plants commandés", @point.reload.note.plain_text
    assert_equal @organizer, surviving.reload.last_author, "une sauvegarde refusée ne change même pas la dernière plume"
  end

  test "le vide HABILLÉ est du vide : <div><br></div> ne vide pas non plus en fond" do
    AgendaNote.write!(agenda_item: @point, user: @organizer, html: "<div>Trois cents plants</div>")
    AgendaNote.write!(agenda_item: @point, user: @organizer, html: "<div><br></div>", background: true)
    assert_equal "Trois cents plants", @point.reload.note.plain_text
  end

  test "vider est un geste HUMAIN explicite — et celui-là passe" do
    AgendaNote.write!(agenda_item: @point, user: @organizer, html: "<div>Trois cents plants</div>")

    AgendaNote.write!(agenda_item: @point, user: @organizer, html: "<div></div>")

    assert_not @point.reload.note.content?, "une sauvegarde au premier plan vide, elle : c'est un geste"
  end

  test "une sauvegarde de fond ÉCRIT quand elle a quelque chose à dire" do
    AgendaNote.write!(agenda_item: @point, user: @organizer, html: "<div>un</div>")
    AgendaNote.write!(agenda_item: @point, user: @other_one, html: "<div>un puis deux</div>", background: true)
    assert_equal "un puis deux", @point.reload.note.plain_text
  end

  test "une note qui ne dit rien peut être réécrite vide en fond, sans drame" do
    AgendaNote.write!(agenda_item: @point, user: @organizer, html: "<div></div>")
    assert_nothing_raised do
      AgendaNote.write!(agenda_item: @point, user: @organizer, html: "", background: true)
    end
  end

  # ── Live (D6) ───────────────────────────────────────────────────────────────

  test "chaque écriture rejoue la ligne de l'ODJ — et rien d'autre par Turbo" do
    stream = Turbo::StreamsChannel.send(:stream_name_from, [ @entry, :agenda ])
    # ISC-1437 (2026-09-21) — UNE diffusion : la section ODJ (la porte unique
    # `AgendaItem.diffuser`, qui emporte aussi le bandeau et le mur). Le texte
    # lui-même voyage par le document Yjs (`CollabDocChannel`), plus par Turbo.
    assert_broadcasts stream, 1 do
      AgendaNote.write!(agenda_item: @point, user: @organizer, html: "<div>en direct</div>")
    end
  end
end
