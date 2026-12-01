require "test_helper"

# ISC-1065→1067 (#1169) — LES NOTES PAR POINT, par l'ÉCRAN.
#
# Michael, 2026-09-09 : « chaque point de l'ordre du jour pourrait avoir son
# espace de prise de notes […] cliquer pour ouvrir une modale qui affiche un
# champ pour écrire les notes, enregistré en temps réel, et visible pour tout le
# monde en temps réel aussi ».
#
# Ce banc tient la porte (l'affordance, la modale, l'extrait), l'OUVERTURE (un
# participant qui n'organise pas écrit — c'est la note de la réunion), la
# frontière (qui ne voit pas l'événement reçoit 404), le PANNEAU de la colonne
# de notes (ISC-1445), et la règle qui coûte le plus cher quand on l'oublie :
# une sauvegarde de fond ne vide jamais rien.
#
# Depuis ISC-1437 (2026-09-21) il n'y a plus de plume : le texte vit dans un
# document Yjs (banc `CollabDocChannelTest`), ce banc ne tient que la copie HTML.
class AgendaNotesWebTest < ActionDispatch::IntegrationTest
  include ActionCable::TestHelper

  setup do
    @orga = users(:one)
    @participant = users(:two)
    @etranger = User.create!(email_address: "dehors@example.com", password: "password123")
    @hub = hubs(:wallonie)
    @hub.memberships.create!(user: @etranger)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @orga)
    [ @orga, @participant ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @orga).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 2.hours.ago, ends_at: 2.hours.from_now),
      title: "Point Academy")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @orga.id ])

    Current.user = @orga
    @budget = @entry.agenda_items.create!(kind: "point", title: "Budget pépinière", position: 0)
    @pause = @entry.agenda_items.create!(kind: "pause", position: 1, duration_minutes: 20)
    Current.user = nil
  end

  teardown { Current.user = nil }

  def flux = Turbo::StreamsChannel.send(:stream_name_from, [ @entry, :agenda ])

  def connecte(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def note_path(item = @budget) = schedule_entry_agenda_item_note_path(@recording, item)

  # ── La porte ────────────────────────────────────────────────────────────────

  test "l'affordance « Notes » est sur un POINT, jamais sur une pause" do
    connecte @orga
    get schedule_entry_path(@recording)
    assert_response :success

    assert_select "#row_agenda_item_#{@budget.id} [data-testid=agenda-item-notes]" do
      assert_select "[aria-label=?]", "Prendre des notes sur ce point"
    end
    assert_select "#row_agenda_item_#{@pause.id} [data-testid=agenda-item-notes]", count: 0
  end

  test "la modale se charge dans la frame et porte le TITRE du point et son PORTEUR" do
    @budget.update_columns(owner_id: @participant.id)
    connecte @orga
    get note_path
    assert_response :success

    assert_select "turbo-frame##{ActionView::RecordIdentifier.dom_id(@entry, :agenda_note_modal)}" do
      assert_select "[data-testid=agenda-note-modal]"
      assert_select "[data-testid=agenda-note-title]", text: "Budget pépinière"
      assert_select "[data-testid=agenda-note-owner]"
      assert_select "[data-testid=agenda-note-editor]"
    end
  end

  test "la modale d'une PAUSE est refusée — on ne documente pas un café" do
    connecte @orga
    get schedule_entry_agenda_item_note_path(@recording, @pause)
    assert_response :unprocessable_content

    patch schedule_entry_agenda_item_note_path(@recording, @pause), params: { agenda_note: { body: "<div>café</div>" } }
    assert_response :unprocessable_content
    assert_nil @pause.reload.note
  end

  # ── L'écriture, ouverte ─────────────────────────────────────────────────────

  test "un participant qui N'ORGANISE PAS écrit la note — c'est la note de la réunion" do
    connecte @participant

    # UNE diffusion par écriture (ISC-1437) : la section ODJ, pour l'extrait et
    # la pastille. Le texte, lui, voyage par le document Yjs, pas par Turbo.
    assert_broadcasts flux, 1 do
      patch note_path, params: { agenda_note: { body: "<div>Trois cents plants commandés</div>" } }
    end
    assert_response :no_content
    assert_equal "Trois cents plants commandés", @budget.reload.note.plain_text
    assert_equal @participant, @budget.note.last_author
  end

  test "l'écriture est un UPSERT : la note naît puis se réécrit, jamais deux" do
    connecte @orga
    patch note_path, params: { agenda_note: { body: "<div>un</div>" } }
    patch note_path, params: { agenda_note: { body: "<div>un puis deux</div>" } }
    assert_equal 1, AgendaNote.where(agenda_item_id: @budget.id).count
    assert_equal "un puis deux", @budget.reload.note.plain_text
  end

  # ── La frontière, telle qu'elle est depuis « pas de projet secret » ─────────
  #
  # #1169 ouvre l'écriture sur les RÔLES de la réunion : ni organisateur, ni
  # auteur, c'est la note DE LA RÉUNION. Ça n'ouvre pas la frontière du PROJET,
  # qui a bougé le 2026-09-09 (#1170) : un membre du hub qui n'est pas du projet
  # OUVRE désormais la page en lecture — et doit s'y voir refuser toute écriture,
  # au modèle (`ProjectWriteGuarded`), pas par un bouton caché.

  test "un membre du hub qui n'est PAS du projet lit la note — et ne l'écrit pas" do
    AgendaNote.write!(agenda_item: @budget, user: @orga, html: "<div>Trois cents plants</div>")
    connecte @etranger

    get note_path
    assert_response :success
    assert_select "[data-testid=agenda-note-static]", text: /Trois cents plants/

    patch note_path, params: { agenda_note: { body: "<div>intrusion</div>" } }
    assert_response :forbidden
    assert_equal "Trois cents plants", @budget.reload.note.plain_text
  end

  test "un AUTRE hub ne voit rien : 404 en lecture comme en écriture" do
    dehors = User.create!(email_address: "catalunya@example.com", password: "password123")
    hubs(:catalunya).memberships.create!(user: dehors)
    sign_in_as dehors
    post switch_hub_path(hubs(:catalunya))

    get note_path
    assert_response :not_found

    patch note_path, params: { agenda_note: { body: "<div>intrusion</div>" } }
    assert_response :not_found
    assert_nil @budget.reload.note
  end

  # ── L'extrait et la pastille, dans la liste ─────────────────────────────────

  test "un point documenté change d'habit : pastille et EXTRAIT sous le titre" do
    AgendaNote.write!(agenda_item: @budget, user: @orga, html: "<div>Trois cents plants commandés à Bio-Forêt</div>")
    connecte @participant
    get schedule_entry_path(@recording)
    assert_response :success

    assert_select "#row_agenda_item_#{@budget.id} [data-testid=agenda-item-has-notes]"
    assert_select "#row_agenda_item_#{@budget.id} [data-testid=agenda-item-notes]", count: 0
    assert_select "#row_agenda_item_#{@budget.id} [data-testid=agenda-item-notes-badge]", text: "Notes du point"
    # Retouche Michael (2026-09-21) : plus d'extrait sous le point.
    assert_select "#row_agenda_item_#{@budget.id} [data-testid=agenda-item-note-excerpt]", count: 0
  end

  test "une note OUVERTE mais vide ne fait ni pastille ni extrait" do
    AgendaNote.write!(agenda_item: @budget, user: @orga, html: "<div></div>")
    connecte @orga
    get schedule_entry_path(@recording)

    assert_select "#row_agenda_item_#{@budget.id} [data-testid=agenda-item-notes]"
    assert_select "#row_agenda_item_#{@budget.id} [data-testid=agenda-item-note-excerpt]", count: 0
  end

# ── ISC-1445 — le PANNEAU de la colonne de notes ────────────────────────────

test "le panneau rend l'éditeur du point demandé, les puces de tous les points, et le rappel du point en cours" do
  @entry.start_meeting!(@orga)
  tour = nil
  Current.user = @orga
  tour = @entry.agenda_items.create!(kind: "point", title: "Tour de table", position: 2)
  Current.user = nil
  @entry.move_to_agenda_item!(tour, @orga)

  connecte @participant
  get note_path, params: { panel: 1 }
  assert_response :success

  assert_select "turbo-frame##{ActionView::RecordIdentifier.dom_id(@entry, :agenda_note_panel)}" do
    assert_select "[data-testid=agenda-note-panel][data-notes-panel-item=?]", @budget.id.to_s
    assert_select "[data-testid=agenda-note-panel-title]", text: "Budget pépinière"
    assert_select "[data-testid=agenda-note-panel-editor]"
    # Les puces : les POINTS seulement, jamais la pause.
    assert_select "[data-testid=agenda-note-chip]", count: 2
    assert_select "[data-testid=agenda-note-chip][data-active=true]", text: /Budget/
    assert_select "[data-testid=agenda-note-chip][data-current=true]", text: /Tour de table/
  end
end

test "la page en réunion charge le panneau sur le point en cours, et le curseur diffusé le désigne" do
  @entry.start_meeting!(@orga)
  @entry.move_to_agenda_item!(@budget, @orga)

  connecte @orga
  get schedule_entry_path(@recording)
  assert_response :success
  assert_select "[data-testid=meeting-notes-column] [data-testid=agenda-note-panel][data-notes-panel-item=?]", @budget.id.to_s
  assert_select "[data-testid=agenda-cursor][data-item-id=?]", @budget.id.to_s
  assert_select "[data-testid=meeting-columns][data-controller~=notes-panel]"
end

test "sans point en cours, le panneau le dit et offre quand même les puces" do
  @entry.start_meeting!(@orga)
  connecte @orga
  get schedule_entry_path(@recording)
  assert_select "[data-testid=agenda-note-panel-empty]"
  assert_select "[data-testid=agenda-note-chip]", count: 1
  assert_select "[data-testid=agenda-cursor]", count: 0
end

  # ── LA RÈGLE DE L'ISA (2026-09-09), par la porte HTTP ───────────────────────
  #
  # Le contrôleur Stimulus refuse d'envoyer un corps vide en fond
  # (autosave_guard.js). S'il envoyait quand même — bug, client tiers, curl —
  # le modèle refuserait d'écrire. C'est ce que prouve ce test : la porte de
  # l'écran ne peut pas vider une note écrite avant la réunion.

  test "UNE SAUVEGARDE DE FOND NE VIDE JAMAIS LA NOTE" do
    AgendaNote.write!(agenda_item: @budget, user: @orga, html: "<div>Écrit la veille de la réunion</div>")
    connecte @orga

    patch note_path, params: { agenda_note: { body: "" }, background: "1" }

    assert_response :no_content
    assert_equal "Écrit la veille de la réunion", @budget.reload.note.plain_text
  end

  test "vider reste possible — au premier plan, c'est un geste" do
    AgendaNote.write!(agenda_item: @budget, user: @orga, html: "<div>à effacer</div>")
    connecte @orga

    patch note_path, params: { agenda_note: { body: "<div></div>" } }

    assert_response :no_content
    assert_not @budget.reload.note.content?
  end
end
