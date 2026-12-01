require "test_helper"

# ISC-445 — le COMPTE-RENDU d'un événement (demande Michael, 2026-07-31).
#
# « Pour certains événements, on fait une prise de notes complète soit à la main
# soit via une retranscription IA. J'ai besoin qu'on puisse voir dans le calendrier
# directement avec une icône lorsqu'on a complété ce compte-rendu. Ça doit être un
# champ trix à part dans la fiche d'un événement, et cette donnée est très utile
# pour Nova afin de mieux connaître Semisto. »
#
# Trois exigences, trois séries de probes : le champ, l'icône, et l'accès de Nova.
class EventMinutesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    @day = Date.new(2026, 7, 1)
  end

  # ── Le champ, distinct des notes ───────────────────────────────────────────

  test "le compte-rendu est un champ à part, qui ne se confond pas avec les notes" do
    post schedule_schedule_entries_path(@schedule),
         params: { schedule_entry: { title: "Réunion de cercle", starts_at: "2026-07-01T10:00",
                                     notes: "<div>Ordre du jour : budget</div>",
                                     minutes: "<div>On a tranché : budget voté à 12 000 €.</div>" } }
    entry = ScheduleEntry.order(:created_at).last

    assert_match "Ordre du jour", entry.notes.body.to_plain_text
    assert_match "budget voté", entry.minutes.body.to_plain_text
    assert_not_equal entry.notes.body.to_plain_text, entry.minutes.body.to_plain_text
  end

  test "un compte-rendu vide ou juste ouvert ne compte pas comme rédigé" do
    entry = ScheduleEntry.new(starts_at: @day.in_time_zone.change(hour: 10))
    Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                       recordable: entry, title: "Séance")

    assert_not entry.minutes?, "sans corps, le compte-rendu n'est pas fait"

    # ActionText garde un enregistrement dès qu'on a ouvert l'éditeur sans écrire.
    entry.update!(minutes: "<div></div>")
    assert_not entry.reload.minutes?, "un éditeur ouvert mais vide n'est pas un compte-rendu"

    entry.update!(minutes: "<div>Trois personnes présentes.</div>")
    assert entry.reload.minutes?
  end

  # 2026-10-28 — « Compte-rendu — en bref » a quitté le composer (Michael :
  # l'ordre du jour et les notes l'ont remplacé). Le compte rendu se retouche
  # depuis la page de l'événement.
  test "le composer n'expose plus le volet Compte-rendu" do
    get new_schedule_schedule_entry_path(@schedule)
    assert_response :success
    assert_select "[data-testid=action-minutes]", 0
    assert_select "[data-testid=event-minutes]", 0
  end

  # ── Nova — « très utile pour mieux connaître Semisto » ─────────────────────

  test "Nova liste les événements dont le compte-rendu est rédigé, et lit leur contenu" do
    nova = User.nova
    @project.project_memberships.find_or_create_by!(user: nova)

    avec = ScheduleEntry.new(starts_at: @day.in_time_zone.change(hour: 14))
    r = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                           recordable: avec, title: "Assemblée du cercle")
    avec.update!(minutes: "<div>Décision : on ouvre la pépinière le samedi.</div>")

    sans = ScheduleEntry.new(starts_at: @day.in_time_zone.change(hour: 16))
    Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                       recordable: sans, title: "Point rapide sans notes")

    tools = NovaTools.new(hub: @hub, project: @project, actor: nova)

    listing = tools.execute("list_event_minutes", {})
    assert_match "Assemblée du cercle", listing
    assert_no_match(/Point rapide sans notes/, listing,
      "un événement sans compte-rendu n'a rien à faire dans cette liste")

    lecture = tools.execute("read_event_minutes", { recording_id: r.id })
    assert_match "on ouvre la pépinière le samedi", lecture
    assert_match "Assemblée du cercle", lecture
  end

  test "Nova ne lit pas le compte-rendu d'un projet auquel elle n'a pas accès" do
    nova = User.nova
    autre = Project.create!(hub: @hub, name: "Cercle fermé", kind: "circle",
                            creator: @user, access: "invite_only")
    sched = autre.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    entry = ScheduleEntry.new(starts_at: @day.in_time_zone.change(hour: 11))
    r = Recording.compose!(bucket: autre, creator: @user, parent: sched,
                           recordable: entry, title: "Réunion confidentielle")
    entry.update!(minutes: "<div>Salaires 2026.</div>")
    autre.project_memberships.where(user: nova).destroy_all

    tools = NovaTools.new(hub: @hub, project: @project, actor: nova)

    assert_no_match(/Réunion confidentielle/, tools.execute("list_event_minutes", {}))
    assert_no_match(/Salaires/, tools.execute("read_event_minutes", { recording_id: r.id }))
  end

  # ── L'API — déverser une retranscription sans passer par l'écran ───────────

  test "l'API écrit et rend le compte-rendu d'un événement" do
    entry = ScheduleEntry.new(starts_at: @day.in_time_zone.change(hour: 10))
    r = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                           recordable: entry, title: "Atelier")
    token = ApiToken.create!(user: @user, hub: @hub, name: "cli", scopes: %w[projecto])
    auth = { "Authorization" => "Bearer #{token.raw_token}" }

    get "/api/v1/recordings/#{r.id}", headers: auth
    assert_equal false, JSON.parse(response.body).dig("recording", "event", "minutes_written")

    patch "/api/v1/recordings/#{r.id}",
          params: { minutes: "<div>Retranscription automatique de la séance.</div>" }, headers: auth
    assert_response :success

    body = JSON.parse(response.body)["recording"]["event"]
    assert_equal true, body["minutes_written"]
    assert_match "Retranscription automatique", body["minutes"]
    assert entry.reload.minutes?
  end

  # ── ISC-446 : la page liée est la référence, le champ n'est qu'un résumé ────
  #
  # Décision Michael du 2026-07-31. Conséquence directe : le calendrier doit
  # s'allumer sur l'UNE OU L'AUTRE des deux surfaces. Un compte-rendu détaillé
  # rédigé dans la page ne doit pas laisser la grille prétendre qu'il n'y a rien.

  test "l'API distingue le résumé de la documentation d'ensemble" do
    entry = ScheduleEntry.new(starts_at: @day.in_time_zone.change(hour: 10))
    rec = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                             recordable: entry, title: "Atelier")
    Recording.compose!(bucket: @project, creator: @user, parent: rec,
                       recordable: Document.new, title: "Page de l'atelier")
    token = ApiToken.create!(user: @user, hub: @hub, name: "cli", scopes: %w[projecto])

    get "/api/v1/recordings/#{rec.id}", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    event = JSON.parse(response.body).dig("recording", "event")

    assert_equal true, event["documented"], "la page liée documente la rencontre"
    assert_equal false, event["minutes_written"], "mais le résumé, lui, n'est pas écrit"
  end

  # ── Le compte-rendu doit se LIRE, pas seulement s'écrire ───────────────────

  test "le compte-rendu s'affiche sur la fiche de l'événement" do
    entry = ScheduleEntry.new(starts_at: @day.in_time_zone.change(hour: 9))
    rec = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                             recordable: entry, title: "Assemblée")
    entry.update!(minutes: "<div>Décision : on ouvre la pépinière le samedi.</div>")

    get schedule_entry_path(rec)
    assert_response :success
    assert_select "[data-testid=event-minutes-body]", 1,
      "un compte-rendu qu'on ne peut pas lire ne sert à rien"
    assert_match "on ouvre la pépinière le samedi", response.body
  end

  test "sans compte-rendu, la fiche ne montre pas de bloc vide" do
    entry = ScheduleEntry.new(starts_at: @day.in_time_zone.change(hour: 9))
    rec = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                             recordable: entry, title: "Point rapide")

    get schedule_entry_path(rec)
    assert_select "[data-testid=event-minutes-body]", 0
  end
end
