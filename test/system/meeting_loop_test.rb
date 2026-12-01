require "application_system_test_case"

# T10 Réunions (#997) — LA BOUCLE, au navigateur.
#
# Trois gestes prouvés à la main, et pas un de plus : depuis une réunion
# terminée je PLANIFIE LA PROCHAINE et la date est bien VIDE (ISC-833), le MUR
# s'ouvre et se lit de loin (ISC-830), et une réunion tenue sans qu'on ait
# cliqué « Démarrer » se RATTRAPE (retour de vérification prod). Sert aussi de
# banc de captures pour la PR (desktop + mobile).
class MeetingLoopTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle",
                               creator: @user, access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @user).root_recording
    @type = @hub.meeting_types.create!(name: "Semisto Day", description: "un par trimestre")
    sign_in_as @user
  end

  def editer!(titre, debut, fin = nil)
    recording = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                                   recordable: ScheduleEntry.new(starts_at: debut, ends_at: fin, meeting_type: @type),
                                   title: titre)
    entry = recording.recordable
    entry.designate_organizers!([ @user.id ])
    entry
  end

  # ── ISC-833 — planifier la prochaine, sans date ─────────────────────────────

  test "depuis une réunion terminée, je planifie la prochaine — et la date est VIDE" do
    juin = editer!("Semisto Day — été", 3.hours.ago, 1.hour.ago)
    juin.start_meeting!(@user)
    juin.end_meeting!(@user)
    juin.meeting_actions.create!(body: "Signer le devis d'irrigation", created_by: @user, owner: @user)

    visit schedule_entry_path(juin.recording)
    assert_selector "[data-testid=meeting-next-edition-link]", text: "Planifier la prochaine"
    screenshot_fullpage("reunions-t10-apres-planifier")

    js_click "[data-testid=meeting-next-edition-link]"
    assert_selector "[data-testid=next-edition-form]"

    # LA décision de Michael : on ne choisit pas le jour à sa place.
    assert_equal "", find("#schedule_entry_starts_at_date").value
    # Tout le reste est déjà là : le type (donc la lignée), le titre, l'organisateur.
    assert_equal @type.id.to_s, find("select[name='schedule_entry[meeting_type_id]']").value
    assert_equal "Semisto Day", find("input[name='schedule_entry[title]']").value
    screenshot_fullpage("reunions-t10-prochaine-edition")

    # Je pose la date, et la boucle se referme : la nouvelle édition retrouve
    # l'ancienne toute seule.
    js_fill "schedule_entry_starts_at_date", 30.days.from_now.to_date.iso8601
    js_fill "schedule_entry_starts_at_time", "09:30"
    js_fill "schedule_entry[title]", "Semisto Day — automne"
    js_submit "[data-testid=event-submit]"

    suivante = attendre_en_base! { ScheduleEntry.where(meeting_type_id: @type.id).where.not(id: juin.id).first }
    assert_equal juin.id, suivante.previous_meeting(@user).id
    visit schedule_entry_path(suivante.recording)
    assert_selector "[data-testid=last-time-outstanding-body]", text: "Signer le devis d'irrigation"
    screenshot_fullpage("reunions-t10-boucle-bouclee")
  end

  # ── ISC-834 — la page du type ───────────────────────────────────────────────

  test "« voir les précédents » ouvre la page du type : ses éditions et le registre des décisions" do
    juin = editer!("Semisto Day — été", 6.hours.ago, 4.hours.ago)
    juin.meeting_actions.create!(body: "Recompter la caisse du bar", created_by: @user, owner: @user).settle!
    juin.meeting_actions.create!(body: "Signer le devis d'irrigation", created_by: @user, owner: @user)
    juin.update!(minutes: "<h2>Décisions</h2><ul><li>Un second devis d'irrigation sera demandé avant toute signature.</li>" \
                          "<li>La vieille serre est conservée comme abri de rempotage.</li></ul>")
    editer!("Semisto Day — automne", 2.hours.from_now)

    visit schedule_entry_path(juin.recording)
    js_click "[data-testid=event-meeting-type-link]"

    assert_selector "[data-testid=meeting-type-title]", text: "Semisto Day"
    assert_selector "[data-testid=meeting-type-edition]", count: 2
    assert_selector "[data-testid=meeting-type-edition-tally]", text: /1 faite sur 2/
    assert_selector "[data-testid=meeting-type-decision]", text: /second devis d'irrigation/
    screenshot_fullpage("reunions-t10-page-du-type")
  end

  # ── ISC-830 — le mur ────────────────────────────────────────────────────────

  test "le mode projection s'ouvre lisiblement, et suit le point courant" do
    entry = editer!("Semisto Day — automne", 1.hour.ago, 6.hours.from_now)
    entry.start_meeting!(@user)
    point = entry.agenda_items.create!(kind: "point", title: "Parcelle sud", position: 1,
                                       duration_minutes: 30, owner: @user)
    entry.agenda_items.create!(kind: "point", title: "Le bar en self-service", position: 2, duration_minutes: 10)
    entry.move_to_agenda_item!(point, @user)
    entry.meeting_actions.create!(body: "Demander un second devis d'irrigation", created_by: @user, owner: @user)

    visit schedule_entry_projection_path(entry.recording)
    assert_selector "[data-testid=meeting-projection]"
    assert_selector "[data-testid=projection-current-title]", text: "Parcelle sud"
    # `uppercase` en CSS : le DOM porte la casse d'origine, le rendu non.
    assert_selector "[data-testid=projection-position]", text: /point 1 sur 2/i
    assert_selector "[data-testid=projection-action]", text: /second devis/

    # Lisible de loin : le titre du point courant est le plus gros texte de
    # l'écran, et il l'est VRAIMENT — mesuré, pas supposé.
    taille = page.evaluate_script(
      "parseFloat(getComputedStyle(document.querySelector('[data-testid=projection-current-title]')).fontSize)"
    )
    assert_operator taille, :>=, 56, "le point courant doit se lire de l'autre bout de la salle"
    # Aucun chrome : un écran projeté ne se clique pas.
    assert_no_selector "[data-testid=perma-toolbar]"
    screenshot_fullpage("reunions-t10-projection")
  end

  # ── « Cette réunion a eu lieu » (retour de vérification prod) ────────────────

  test "une réunion passée jamais démarrée se rattrape, et l'après s'ouvre" do
    entry = editer!("CA du 17 août", 15.days.ago.change(hour: 18), 15.days.ago.change(hour: 20))

    visit schedule_entry_path(entry.recording)
    assert_selector "[data-testid=meeting-held-open]", text: "Cette réunion a eu lieu"
    screenshot_fullpage("reunions-t10-rattrapage")

    js_click "[data-testid=meeting-held-open]"
    assert_selector "dialog[data-testid=meeting-held-modal][open]", text: "Cette réunion a eu lieu ?"
    js_submit "[data-testid=meeting-held-confirm]"

    assert_selector "[data-testid=meeting-ended-badge]"
    assert_selector "[data-testid=meeting-minutes-section]"
    assert_eventually(true) { entry.reload.meeting_ended? }
  end

  # ── #1010 — le rattrapage sur une réunion SANS organisateur désigné ──────────
  # Le cas de 1082 événements passés sur 1084 en prod : personne n'est désigné,
  # donc — avant ce correctif — l'écran ne proposait le geste à personne, et la
  # réunion restait bloquée avant l'après pour toujours. Prouvé au navigateur
  # parce que le défaut se voyait là : une carte qui ne se rendait jamais.

  test "sans organisateur désigné, le rattrapage s'offre au créateur — et à lui seul" do
    createur = User.create!(email_address: "camille@example.com", password: "password", full_name: "Camille Créatrice")
    tiers = User.create!(email_address: "tiers@example.com", password: "password", full_name: "Tiers Sanstitre")
    [ createur, tiers ].each { |u| @hub.memberships.create!(user: u, role: "member") }

    entry = Recording.compose!(bucket: @project, creator: createur, parent: @schedule,
                               recordable: ScheduleEntry.new(starts_at: 20.days.ago.change(hour: 18),
                                                             ends_at: 20.days.ago.change(hour: 20),
                                                             meeting_type: @type),
                               title: "CA du 17 août — personne ne l'organise").recordable
    assert_empty entry.organizer_ids

    # Le tiers voit la fiche (projet all_access) mais pas le geste : le repli
    # déplace « qui organise », jamais « qui a accès ».
    sign_in_as tiers
    visit schedule_entry_path(entry.recording)
    assert_selector "[data-testid=event-title], h1"
    assert_no_selector "[data-testid=meeting-held]"

    sign_in_as createur
    visit schedule_entry_path(entry.recording)
    assert_selector "[data-testid=meeting-held-open]", text: "Cette réunion a eu lieu"
    screenshot_fullpage("reunions-1010-rattrapage-sans-organisateur")

    js_click "[data-testid=meeting-held-open]"
    assert_selector "dialog[data-testid=meeting-held-modal][open]"
    js_submit "[data-testid=meeting-held-confirm]"

    assert_selector "[data-testid=meeting-ended-badge]"
    assert_eventually(true) { entry.reload.meeting_ended? }
  end
end
