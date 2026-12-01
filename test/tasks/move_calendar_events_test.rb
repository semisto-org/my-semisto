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

  def compose(titre, starts_at, role: "standalone", recurrence: "none")
    Recording.compose!(bucket: @source, creator: @admin, parent: @schedule,
                       recordable: ScheduleEntry.new(starts_at: starts_at, ends_at: starts_at + 1.hour,
                                                     recurrence: recurrence, recurrence_role: role),
                       title: titre)
  end

  def entrees(projet) = projet.recordings.where(recordable_type: "ScheduleEntry")

  def consolide(trash: true)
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
  vrai_compte = service.method(:compte)
  appels = 0
  service.define_singleton_method(:compte) do |projet|
    appels += 1
    valeur = vrai_compte.call(projet)
    appels == 4 ? valeur - 1 : valeur   # 4ᵉ appel = le compte de la cible APRÈS
  end

  erreur = assert_raises(RuntimeError) { service.call }
  assert_match(/décompte faux/, erreur.message)
end

test "la série passe AVANT ses occurrences" do
  # L'OCCURRENCE EST CRÉÉE EN PREMIER, donc porte le plus PETIT id. C'est ce
  # qui rend ce test utile : un simple `sort_by(&:id)` la ferait partir devant
  # sa règle, et le test resterait vert si la série avait été créée d'abord.
  # (Vérifié : dans l'autre sens, la mutation ne mord pas.)
  occurrence = compose("Point hebdo", 8.days.from_now, role: "instance", recurrence: "weekly")
  serie = compose("Point hebdo", 1.day.from_now, role: "series", recurrence: "weekly")

  ordre = []
  Recording.class_eval do
    alias_method :move_to_project_sans_trace!, :move_to_project!
    define_method(:move_to_project!) do |cible, actor:|
      ordre << id
      move_to_project_sans_trace!(cible, actor: actor)
    end
  end
  begin
    consolide(trash: false)
  ensure
    Recording.class_eval do
      alias_method :move_to_project!, :move_to_project_sans_trace!
      remove_method :move_to_project_sans_trace!
    end
  end

  assert_operator ordre.index(serie.id), :<, ordre.index(occurrence.id),
    "une occurrence déplacée avant sa règle serait orpheline si le traitement s'arrêtait au milieu"
end

  # ── Le décompte ────────────────────────────────────────────────────────────

  test "tous les événements rejoignent le QG, y compris les passés" do
    compose("Atelier taille", 2.years.ago)
    compose("Réunion de rentrée", 1.day.from_now)
    compose("Chantier participatif", 3.months.from_now)

    resultat = consolide
    qg = @hub.hq_project

    assert_equal 3, resultat.avant_source
    assert_equal 3, resultat.deplaces
    assert_equal 0, resultat.restants, "aucun événement ne reste dans la source"
    assert_equal resultat.avant_source + resultat.avant_cible, resultat.apres_cible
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

    resultat = consolide
    assert_equal 1, resultat.avant_cible
    assert_equal 2, resultat.apres_cible, "l'existant n'est ni écrasé ni compté deux fois"
  end

  # ── Rien n'est perdu ───────────────────────────────────────────────────────

  test "titre, dates, participants, organisateurs, commentaires et abonnés survivent" do
    autre = users(:two)
    Membership.find_or_create_by!(user: autre, hub: @hub) { |m| m.role = "member" }
    debut = Time.use_zone("Europe/Brussels") { Time.zone.local(2026, 9, 15, 14, 30) }
    rec = compose("Atelier sécateur", debut)
    entree = rec.recordable
    entree.update!(notes: "Prévoir des gants", location: "Verger nord")
    entree.schedule_entry_participants.create!(user: autre)
    entree.schedule_entry_organizers.create!(user: @admin)
    rec.subscribe!(autre)
    Recording.compose!(bucket: @source, creator: @admin, parent: rec,
                       recordable: Comment.new(body: "Je peux amener l'échelle"), title: "Comment")

    consolide

    rec.reload
    entree.reload
    assert_equal @hub.hq_project.id, rec.bucket_id
    assert_equal "Atelier sécateur", rec.title
    assert_equal debut.to_i, entree.starts_at.to_i
    assert_equal "Prévoir des gants", entree.notes.to_plain_text
    assert_equal "Verger nord", entree.location
    assert_equal [ autre.id ], entree.participants.pluck(:id)
    assert_equal [ @admin.id ], entree.organizers.pluck(:id)
    assert rec.subscribed?(autre), "l'abonné suit son événement"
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
    debut = Time.use_zone("Europe/Brussels") { Time.zone.local(2026, 9, 15, 14, 30) }
    rec = compose("Réunion de 14 h 30", debut)

    Time.use_zone("UTC") { consolide }

    lue = Time.use_zone("Europe/Brussels") { rec.recordable.reload.starts_at.in_time_zone }
    assert_equal 14, lue.hour
    assert_equal 30, lue.min
    assert_equal debut.to_i, lue.to_i
  end

  # ── Les séries ─────────────────────────────────────────────────────────────

  test "une série et ses occurrences atterrissent dans le MÊME projet" do
    serie = compose("Comité hebdo", 1.week.from_now, role: "series", recurrence: "weekly")
    occurrences = 3.times.map do |i|
      rec = compose("Comité hebdo", (i + 1).weeks.from_now, role: "instance", recurrence: "weekly")
      rec.recordable.update!(series_id: serie.recordable.id) if rec.recordable.respond_to?(:series_id=)
      rec
    end

    consolide
    qg = @hub.hq_project

    assert_equal qg.id, serie.reload.bucket_id
    occurrences.each { |o| assert_equal qg.id, o.reload.bucket_id, "une occurrence ne reste jamais derrière" }
    assert_equal 4, entrees(qg).count
    assert_equal 0, entrees(@source).count
  end

  # ── L'idempotence ──────────────────────────────────────────────────────────

  test "rejouer ne duplique rien et ne déplace rien deux fois" do
    compose("Atelier taille", 1.day.from_now)
    compose("Chantier", 2.days.from_now)

    premier = consolide
    apres_premier = entrees(@hub.hq_project).count

    # Second passage : la source est à la corbeille et vide. La tâche doit
    # traverser sans rien créer.
    second = Calendar::HqConsolidation.new(hub: @hub, actor: @admin).call
    apres_second = entrees(@hub.hq_project).count

    assert_equal 2, premier.deplaces
    assert_equal apres_premier, apres_second, "le compte après le second passage est identique"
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
    resultat = consolide

    assert resultat.corbeille
    assert @source.reload.trashed?
    assert_not_nil @source.trashed_at, "sans date, la corbeille ne sait pas dire « jeté il y a 3 jours »"

    @source.restore!
    assert_equal "active", @source.reload.status
  end

  test "TRASH=0 déplace sans jeter" do
    compose("Atelier", 1.day.from_now)
    resultat = consolide(trash: false)

    assert_not resultat.corbeille
    assert_equal "active", @source.reload.status
    assert_equal 0, entrees(@source).count, "…mais les événements sont bien partis"
  end

  # ── Les permaliens ─────────────────────────────────────────────────────────

  test "un permalien vers un événement déplacé continue de fonctionner" do
    rec = compose("Atelier taille", 1.day.from_now)
    id_avant = rec.id
    consolide
    # L'URL d'un événement est celle de son RECORDING, et le recording ne change
    # pas d'identifiant en changeant de projet : un lien envoyé par e-mail
    # continue de mener au même endroit.
    assert_equal id_avant, rec.reload.id
    assert_equal @hub.hq_project.id, rec.bucket_id
  end
end
