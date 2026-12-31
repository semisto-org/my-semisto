require "test_helper"

# #880 — le déplacement des événements d'un calendrier orphelin vers le QG.
#
# La règle du dépôt s'applique : un déplacement de données de production se
# prouve par un DÉCOMPTE À DOUBLE SOURCE, pas par l'absence d'erreur. Et le test
# d'idempotence n'est pas négociable — c'est ce qui autorise à relancer.
class MoveCalendarEventsTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)
    Membership.find_or_create_by!(user: @admin, hub: @hub) { |m| m.role = "admin" }
    Current.hub = @hub

    # LE cas de Michael : un projet de calendrier SANS MEMBRE HUMAIN.
    @source = Project.create!(hub: @hub, name: "Calendrier Semisto", kind: "circle", creator: @admin)
    @source.project_memberships.where.not(user: User.nova).destroy_all
    @schedule = @source.install_tool!(kind: "schedule", name: "Calendrier", creator: @admin).root_recording
  end

  teardown { Current.hub = nil }

  def compose(title, starts_at, role: "standalone", recurrence: "none")
    Recording.compose!(bucket: @source, creator: @admin, parent: @schedule,
                       recordable: ScheduleEntry.new(starts_at: starts_at, ends_at: starts_at + 1.hour,
                                                     recurrence: recurrence, recurrence_role: role),
                       title: title)
  end

  def entrees(project) = project.recordings.where(recordable_type: "ScheduleEntry")

  def consolidated(trash: true)
    Calendar::HqConsolidation.new(hub: @hub, actor: @admin, trash_source: trash).call
  end

# ── Les garde-fous ─────────────────────────────────────────────────────────
#
# Ajoutés à la relecture : la classe porte deux filets, et AUCUN des deux
# n'était couvert. Vérifié par mutation — en retirant le `raise` du décompte,
# puis le tri série-d'abord, la suite restait verte les deux fois. Un filet que
# rien ne tient peut disparaître à la première simplification sans que personne
# ne le voie, et c'est justement celui-là qui protège les données.

test "un décompte qui ne tombe pas juste LÈVE plutôt que de rendre un résultat" do
  compose("Atelier taille", 1.day.from_now)
  compose("Réunion", 2.days.from_now)

  service = Calendar::HqConsolidation.new(hub: @hub, actor: @admin, trash_source: false)
  # On fait mentir le décompte d'APRÈS : la cible en annonce un de moins que
  # ce qu'elle devrait porter — exactement la forme qu'aurait un déplacement
  # ayant perdu un événement en route.
  true_account = service.method(:compte)
  calls = 0
  service.define_singleton_method(:compte) do |project|
    calls += 1
    value = true_account.call(project)
    calls == 4 ? value - 1 : value   # 4ᵉ appel = le compte de la cible APRÈS
  end

  error = assert_raises(RuntimeError) { service.call }
  assert_match(/décompte faux/, error.message)
end

test "la série passe AVANT ses occurrences" do
  # L'OCCURRENCE EST CRÉÉE EN PREMIER, donc porte le plus PETIT id. C'est ce
  # qui rend ce test utile : un simple `sort_by(&:id)` la ferait partir devant
  # sa règle, et le test resterait vert si la série avait été créée d'abord.
  # (Vérifié : dans l'autre sens, la mutation ne mord pas.)
  occurrence = compose("Point hebdo", 8.days.from_now, role: "instance", recurrence: "weekly")
  series = compose("Point hebdo", 1.day.from_now, role: "series", recurrence: "weekly")

  order = []
  Recording.class_eval do
    alias_method :move_to_project_sans_trace!, :move_to_project!
    define_method(:move_to_project!) do |target, actor:|
      order << id
      move_to_project_sans_trace!(target, actor: actor)
    end
  end
  begin
    consolidated(trash: false)
  ensure
    Recording.class_eval do
      alias_method :move_to_project!, :move_to_project_sans_trace!
      remove_method :move_to_project_sans_trace!
    end
  end

  assert_operator order.index(series.id), :<, order.index(occurrence.id),
    "une occurrence déplacée avant sa règle serait orpheline si le traitement s'arrêtait au milieu"
end

  # ── Le décompte ────────────────────────────────────────────────────────────

  test "tous les événements rejoignent le QG, y compris les passés" do
    compose("Atelier taille", 2.years.ago)
    compose("Réunion de rentrée", 1.day.from_now)
    compose("Chantier participatif", 3.months.from_now)

    result = consolidated
    qg = @hub.hq_project

    assert_equal 3, result.avant_source
    assert_equal 3, result.deplaces
    assert_equal 0, result.restants, "aucun événement ne reste dans la source"
    assert_equal result.avant_source + result.avant_cible, result.apres_cible
    assert_equal 3, entrees(qg).count
    assert_equal %w[Atelier\ taille Chantier\ participatif Réunion\ de\ rentrée],
                 entrees(qg).map(&:title).sort
  end

  test "le décompte tombe juste même quand le QG portait DÉJÀ des événements" do
    qg = @hub.ensure_hq!(@admin)
    agenda = qg.install_tool!(kind: "schedule", name: "Calendrier", creator: @admin).root_recording
    Recording.compose!(bucket: qg, creator: @admin, parent: agenda,
                       recordable: ScheduleEntry.new(starts_at: 1.week.from_now), title: "Déjà là")
    compose("Venu de la source", 2.weeks.from_now)

    result = consolidated
    assert_equal 1, result.avant_cible
    assert_equal 2, result.apres_cible, "l'existant n'est ni écrasé ni compté deux fois"
  end

  # ── Rien n'est perdu ───────────────────────────────────────────────────────

  test "titre, dates, participants, organisateurs, commentaires et abonnés survivent" do
    other = users(:two)
    Membership.find_or_create_by!(user: other, hub: @hub) { |m| m.role = "member" }
    start = Time.use_zone("Europe/Brussels") { Time.zone.local(2026, 9, 15, 14, 30) }
    rec = compose("Atelier sécateur", start)
    entry = rec.recordable
    entry.update!(notes: "Prévoir des gants", location: "Verger nord")
    entry.schedule_entry_participants.create!(user: other)
    entry.schedule_entry_organizers.create!(user: @admin)
    rec.subscribe!(other)
    Recording.compose!(bucket: @source, creator: @admin, parent: rec,
                       recordable: Comment.new(body: "Je peux amener l'échelle"), title: "Comment")

    consolidated

    rec.reload
    entry.reload
    assert_equal @hub.hq_project.id, rec.bucket_id
    assert_equal "Atelier sécateur", rec.title
    assert_equal start.to_i, entry.starts_at.to_i
    assert_equal "Prévoir des gants", entry.notes.to_plain_text
    assert_equal "Verger nord", entry.location
    assert_equal [ other.id ], entry.participants.pluck(:id)
    assert_equal [ @admin.id ], entry.organizers.pluck(:id)
    assert rec.subscribed?(other), "l'abonné suit son événement"
    assert_equal 1, rec.comments.count
    # Le commentaire suit le bucket : sans ça il resterait visible aux membres
    # de l'ancien projet.
    assert_equal @hub.hq_project.id, rec.comments.first.bucket_id
  end

  # ── L'heure ────────────────────────────────────────────────────────────────

  test "un serveur en UTC ne décale AUCUN événement" do
    # Le conteneur de production tourne en UTC, le hub vit à Bruxelles. On
    # construit l'heure dans le fuseau du HUB, on déplace sous une horloge
    # serveur en UTC, et on la relit dans le fuseau du hub : elle doit être la
    # même. 14 h 30 à Bruxelles en septembre, c'est 12 h 30 UTC — un décalage
    # se verrait tout de suite.
    start = Time.use_zone("Europe/Brussels") { Time.zone.local(2026, 9, 15, 14, 30) }
    rec = compose("Réunion de 14 h 30", start)

    Time.use_zone("UTC") { consolidated }

    read = Time.use_zone("Europe/Brussels") { rec.recordable.reload.starts_at.in_time_zone }
    assert_equal 14, read.hour
    assert_equal 30, read.min
    assert_equal start.to_i, read.to_i
  end

  # ── Les séries ─────────────────────────────────────────────────────────────

  test "une série et ses occurrences atterrissent dans le MÊME projet" do
    series = compose("Comité hebdo", 1.week.from_now, role: "series", recurrence: "weekly")
    occurrences = 3.times.map do |i|
      rec = compose("Comité hebdo", (i + 1).weeks.from_now, role: "instance", recurrence: "weekly")
      rec.recordable.update!(series_id: series.recordable.id) if rec.recordable.respond_to?(:series_id=)
      rec
    end

    consolidated
    qg = @hub.hq_project

    assert_equal qg.id, series.reload.bucket_id
    occurrences.each { |o| assert_equal qg.id, o.reload.bucket_id, "une occurrence ne reste jamais derrière" }
    assert_equal 4, entrees(qg).count
    assert_equal 0, entrees(@source).count
  end

  # ── L'idempotence ──────────────────────────────────────────────────────────

  test "rejouer ne duplique rien et ne déplace rien deux fois" do
    compose("Atelier taille", 1.day.from_now)
    compose("Chantier", 2.days.from_now)

    first = consolidated
    after_first = entrees(@hub.hq_project).count

    # Second passage : la source est à la corbeille et vide. La tâche doit
    # traverser sans rien créer.
    second = Calendar::HqConsolidation.new(hub: @hub, actor: @admin).call
    after_second = entrees(@hub.hq_project).count

    assert_equal 2, first.deplaces
    assert_equal after_first, after_second, "le compte après le second passage est identique"
    assert_equal 0, second.deplaces, "il n'y a plus rien à déplacer"
    assert_equal 0, entrees(@source).count
  end

  test "sans projet source, l'appel ne fait rien plutôt que d'échouer" do
    @source.destroy!
    assert_nil Calendar::HqConsolidation.new(hub: @hub, actor: @admin).call
  end

  # ── La corbeille ───────────────────────────────────────────────────────────

  test "la source finit à la corbeille, et reste restaurable" do
    compose("Atelier", 1.day.from_now)
    result = consolidated

    assert result.corbeille
    assert @source.reload.trashed?
    assert_not_nil @source.trashed_at, "sans date, la corbeille ne sait pas dire « jeté il y a 3 jours »"

    @source.restore!
    assert_equal "active", @source.reload.status
  end

  test "TRASH=0 déplace sans jeter" do
    compose("Atelier", 1.day.from_now)
    result = consolidated(trash: false)

    assert_not result.corbeille
    assert_equal "active", @source.reload.status
    assert_equal 0, entrees(@source).count, "…mais les événements sont bien partis"
  end

  # ── Les permaliens ─────────────────────────────────────────────────────────

  test "un permalien vers un événement déplacé continue de fonctionner" do
    rec = compose("Atelier taille", 1.day.from_now)
    id_before = rec.id
    consolidated
    # L'URL d'un événement est celle de son RECORDING, et le recording ne change
    # pas d'identifiant en changeant de projet : un lien envoyé par e-mail
    # continue de mener au même endroit.
    assert_equal id_before, rec.reload.id
    assert_equal @hub.hq_project.id, rec.bucket_id
  end
end
